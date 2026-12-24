--!strict
-- XmasUiMock: the Christmas crate CONFIG (numbers from tools/balance/out/xmas/v3/economy_final.md, v3 with the
-- owner's DECIDED section) and the MOCK data provider used to build and test the UI.
--
-- PROVISIONAL (to be replaced by Agent B's XU-09 crate server and SkinConfig):
--   * item names and pool sizes (8 / 8 / 1 / 6 / 4 / 2 / 1) are placeholders until SkinConfig.Pools exists;
--   * the mock rolls and keeps the wallet, owned items and pity counters locally, ONLY so the UI can be tested.
--     The real server rolls; the client never does. The mock is used only in Studio (see XmasUiData);
--   * (A, 2026-12-19) every NUMBER in Config (price, weights, pity, refunds, fixed prices, packs, dates, gems rate) is read
--     from Shared/Christmas/XmasEconomy, the table the real server rolls from, so the mock cannot drift from it.
-- Config.* is plain data and stays valid for the UI after the real provider exists, unless B moves it.
--
-- Studio-only ReplicatedStorage attributes force states for tests:
--   DevXmasRestricted (bool)      paidAllowed = false: no crates, no packs, fixed-price shop only
--   DevXmasPolicyUnknown (bool)   policyKnown = false: LOADING everywhere (never the restricted screen)
--   DevXmasBalance (number)       wallet total (put in the free bucket, paid = 0); default 2,340
--   DevXmasSinceEpic (number)     opens since the last Epic or better; default 5
--   DevXmasSinceTool (number)     opens since the Christmas tool; default 57
--   DevXmasPhase (string)         'live' | 'spendOnly' | 'closed'; default from the dates in Config.Dates
--   DevXmasDaysLeft (number)      days left to show; default from the dates
--   DevXmasOwned (string)         comma-separated item keys owned, e.g. "toolCommon_2,tool"
-- Changing an attribute re-applies it (wallet, counters or owned set are reset to it) and fires Changed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local OddsFormat = require(script.Parent.OddsFormat)

export type Item = { key: string, name: string }
export type Pool = {
	id: string,
	name: string,
	rarity: string,
	weight: number,
	refund: number,
	tab: string,
	fixedPrice: number?,
	items: { Item },
}
export type Balance = { paid: number, free: number, total: number }
export type State = {
	loaded: boolean,
	policyKnown: boolean,
	paidAllowed: boolean,
	balance: Balance,
	crateSinceEpic: number,
	crateSinceTool: number,
	eventPhase: string,
	daysLeft: number,
	prices: { crate: number, fixed: { [string]: number } },
}
export type OddsRow = {
	key: string,
	name: string,
	rarity: string,
	percent: number,
	text: string,
	pool: string,
	poolName: string,
	refund: number,
}
export type OddsInfo = { [string]: any }
export type Reward = {
	key: string,
	name: string,
	rarity: string,
	dup: boolean,
	refund: number,
	pool: string,
	gems: number?,
}
export type OpenResult = { ok: boolean, err: string?, reward: Reward?, balance: Balance }
export type BuyResult = { ok: boolean, err: string?, balance: Balance }
export type PackRow = {
	key: string,
	robux: number,
	canes: number,
	bonusPct: number,
	crates: number,
	cratesText: string,
}

-- Item names are the mockup's placeholders (weekend-heist/workshop/review/ui, s2_odds).
local function items(prefix: string, names: { string }): { Item }
	local out: { Item } = {}
	for i, n in ipairs(names) do
		table.insert(out, { key = prefix .. "_" .. tostring(i), name = n })
	end
	return out
end

-- (A, 2026-12-19) the numbers come from XmasEconomy (B's contract Q5); only the item lists are the mock's own placeholders.
local XmasEconomy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("XmasEconomy")) :: any
local ECON = XmasEconomy.Crates.xmas_crate

local MOCK_ITEMS: { [string]: { Item } } = {
	toolCommon = items("toolCommon", { "Frost Die", "Mint Rake", "Holly Magnet", "Snowflake Vacuum", "Candy Chip", "Ginger Die", "Tinsel Rake", "Jingle Magnet" }),
	weaponSkin = items("weaponSkin", { "Peppermint Bat", "Icicle Pistol", "Snowball SMG", "Cocoa Shotgun", "Elf Revolver", "Frosty Rifle", "Mistletoe Bat", "Gingerbread Pistol" }),
	toolRare = items("toolRare", { "Aurora Vacuum", "Gold Foil Die", "Crystal Rake", "Starlight Magnet", "Ice Chip", "Sleigh Vacuum" }),
	exclusiveEpic = items("exclusiveEpic", { "Northern Lights Gauntlet", "Frozen Jackpot", "Santa's Gold Vacuum", "Yule Magnet" }),
	class = items("class", { "Elf Runner", "Snow Bandit" }),
	tool = { { key = "tool", name = "Candy Cane Crook" } },
}

local function poolsFromEconomy(): ({ Pool }, number)
	local out: { Pool } = {}
	local gems = 0
	for _, p in ipairs(ECON.Pools) do
		local list = MOCK_ITEMS[p.Id]
		if p.Id == "gems" then
			gems = p.Gems
			list = { { key = "gems", name = tostring(p.Gems) .. " GEMS" } }
		end
		table.insert(out, {
			id = p.Id,
			name = p.Name,
			rarity = p.Rarity,
			weight = p.Weight,
			refund = p.Refund,
			tab = p.Tab,
			fixedPrice = p.FixedPrice,
			items = list or { { key = p.Id, name = p.Name } },
		})
	end
	return out, gems
end

local function packsFromEconomy(): { { key: string, robux: number, canes: number, bonusPct: number } }
	local out = {}
	for _, p in ipairs(XmasEconomy.Packs) do
		table.insert(out, { key = p.Key, robux = p.Robux, canes = p.Canes, bonusPct = p.BonusPct })
	end
	return out
end

local function dayLabel(t: number): string
	return DateTime.fromUnixTimestamp(t):FormatUniversalTime("D MMM", "en-us")
end

local mockPools, mockGems = poolsFromEconomy()

local Config = {
	Crate = {
		id = "xmas_crate",
		name = ECON.Name,
		price = ECON.Price,
		weightTotal = ECON.WeightTotal,
		epicPity = ECON.EpicPity, -- the EpicPity-th open without an Epic or better is forced (never the tool)
		toolPity = ECON.ToolPity, -- the ToolPity-th open without the Christmas tool is the tool; overrides epic pity
		gemsPerHit = mockGems,
		pools = mockPools, -- display order = XmasEconomy's
	},
	-- Robux cane packs. canes = granted AND shown.
	Packs = packsFromEconomy(),
	-- Packs stop selling at packsEnd; crates stay open for spending only until cratesEnd; then earned canes convert to
	-- gems (canesPerGem, rounded down). Purchased canes never expire and never convert.
	Dates = {
		packsEnd = XmasEconomy.Dates.PacksEnd,
		cratesEnd = XmasEconomy.Dates.CratesEnd,
		packsEndLabel = dayLabel(XmasEconomy.Dates.PacksEnd),
		cratesEndLabel = dayLabel(XmasEconomy.Dates.CratesEnd),
		bannerDays = 3, -- the packs-end banner shows this many days before packsEnd
	},
	EarnedToGems = { canesPerGem = XmasEconomy.EarnedToGems.CanesPerGem },
	Defaults = { balance = 2340, sinceEpic = 5, sinceTool = 57 }, -- the mockup's numbers
}

local DAY = 86400
local DEV_ATTRS = {
	"DevXmasRestricted",
	"DevXmasPolicyUnknown",
	"DevXmasBalance",
	"DevXmasSinceEpic",
	"DevXmasSinceTool",
	"DevXmasPhase",
	"DevXmasDaysLeft",
	"DevXmasOwned",
}

-- Lookups
local itemByKey: { [string]: Item & { pool: Pool } } = {}
local poolById: { [string]: Pool } = {}
for _, pool in ipairs(Config.Crate.pools) do
	poolById[pool.id] = pool
	for _, it in ipairs(pool.items) do
		itemByKey[it.key] = { key = it.key, name = it.name, pool = pool }
	end
end

-- Provider state (mock wallet, counters, owned set) ------------------------------------------------
local UNSET = {}
local applied: { [string]: any } = {}
for _, a in ipairs(DEV_ATTRS) do
	applied[a] = UNSET
end
local paid, free = 0, Config.Defaults.balance
local sinceEpic, sinceTool = Config.Defaults.sinceEpic, Config.Defaults.sinceTool
local owned: { [string]: boolean } = {}
local usedTokens: { [string]: boolean } = {}
local rng = Random.new()
local fire: (() -> ())? = nil
local tokenCounter = 0

local function attrNumber(name: string, default: number): number
	local v = ReplicatedStorage:GetAttribute(name)
	if type(v) == "number" then
		return v
	end
	return default
end

-- Re-applies a Dev attribute that changed since the last call (reset to it), including back to default.
local function sync()
	local function changed(name: string): boolean
		local v = ReplicatedStorage:GetAttribute(name)
		if applied[name] ~= v then
			applied[name] = v
			return true
		end
		return false
	end
	if changed("DevXmasBalance") then
		paid = 0
		free = math.max(0, math.floor(attrNumber("DevXmasBalance", Config.Defaults.balance)))
	end
	if changed("DevXmasSinceEpic") then
		sinceEpic = math.max(0, math.floor(attrNumber("DevXmasSinceEpic", Config.Defaults.sinceEpic)))
	end
	if changed("DevXmasSinceTool") then
		sinceTool = math.max(0, math.floor(attrNumber("DevXmasSinceTool", Config.Defaults.sinceTool)))
	end
	if changed("DevXmasOwned") then
		owned = {}
		local v = ReplicatedStorage:GetAttribute("DevXmasOwned")
		if type(v) == "string" then
			for key in string.gmatch(v, "[^,%s]+") do
				owned[key] = true
			end
		end
	end
end

local function isRestricted(): boolean
	return ReplicatedStorage:GetAttribute("DevXmasRestricted") == true
end

local function isPolicyUnknown(): boolean
	return ReplicatedStorage:GetAttribute("DevXmasPolicyUnknown") == true
end

local function now(): number
	return workspace:GetServerTimeNow()
end

local function phase(): string
	local v = ReplicatedStorage:GetAttribute("DevXmasPhase")
	if v == "live" or v == "spendOnly" or v == "closed" then
		return v :: string
	end
	local t = now()
	if t < Config.Dates.packsEnd then
		return "live"
	elseif t < Config.Dates.cratesEnd then
		return "spendOnly"
	end
	return "closed"
end

local function daysLeft(ph: string): number
	local v = ReplicatedStorage:GetAttribute("DevXmasDaysLeft")
	if type(v) == "number" then
		return math.max(0, math.floor(v))
	end
	if ph == "live" then
		return math.max(0, math.ceil((Config.Dates.packsEnd - now()) / DAY))
	elseif ph == "spendOnly" then
		return math.max(0, math.ceil((Config.Dates.cratesEnd - now()) / DAY))
	end
	return 0
end

local function balance(): Balance
	return { paid = paid, free = free, total = paid + free }
end

-- Odds / roll: ONE source for the display and the roll -----------------------------------------------
-- Returns the pity state ('A' normal, 'B' epic pity due, 'C' tool pity due), each pool's weight for the
-- NEXT open, and the total.
local function nextWeights(epicCount: number, toolCount: number): (string, { [string]: number }, number)
	local c = Config.Crate
	local weights: { [string]: number } = {}
	local st = "A"
	if toolCount >= c.toolPity - 1 then
		st = "C"
		for _, p in ipairs(c.pools) do
			weights[p.id] = (p.id == "tool") and 1 or 0
		end
	elseif epicCount >= c.epicPity - 1 then
		st = "B"
		for _, p in ipairs(c.pools) do
			weights[p.id] = (p.id == "exclusiveEpic" or p.id == "class") and p.weight or 0
		end
	else
		for _, p in ipairs(c.pools) do
			weights[p.id] = p.weight
		end
	end
	local total = 0
	for _, p in ipairs(c.pools) do
		total += weights[p.id]
	end
	return st, weights, total
end

local function loadingInfo(): OddsInfo
	return {
		loading = true,
		state = "A",
		pityLine = "LOADING",
		disclaimer = OddsFormat.disclaimer(),
	}
end

local Mock = {}
Mock.Config = Config
Mock.name = "Mock"

function Mock.init(fireChanged: () -> ())
	fire = fireChanged
	for _, a in ipairs(DEV_ATTRS) do
		ReplicatedStorage:GetAttributeChangedSignal(a):Connect(function()
			sync()
			if fire then
				fire()
			end
		end)
	end
end

function Mock.State(): State
	sync()
	local unknown = isPolicyUnknown()
	local ph = phase()
	local fixed: { [string]: number } = {}
	for _, p in ipairs(Config.Crate.pools) do
		if p.fixedPrice then
			fixed[p.id] = p.fixedPrice
		end
	end
	return {
		loaded = true,
		policyKnown = not unknown,
		paidAllowed = (not unknown) and not isRestricted(), -- fail closed while the policy is unknown
		balance = balance(),
		crateSinceEpic = sinceEpic,
		crateSinceTool = sinceTool,
		eventPhase = ph,
		daysLeft = daysLeft(ph),
		prices = { crate = Config.Crate.price, fixed = fixed },
	}
end

-- Odds for the NEXT open of this player. Returns (rows, info). Restricted or unknown policy: no rows.
-- rows: { key, name, rarity, percent, text, pool, poolName, refund }, display order.
-- info: { state 'A'|'B'|'C', loading, restricted, epicIn, toolIn, epicTitle, epicText, toolTitle, toolText,
--         pityLine, refundLine, disclaimer, pools = { { id, name, rarity, percent, text, refund, count } } }
function Mock.Odds(crateId: string, state: State?): ({ OddsRow }, OddsInfo)
	local st: State = state or Mock.State()
	local c = Config.Crate
	local info: OddsInfo
	if crateId ~= c.id then
		info = loadingInfo()
		info.loading = false
		info.err = "BADCRATE"
		info.pityLine = ""
		return {}, info
	end
	if not st.policyKnown then
		return {}, loadingInfo()
	end
	if not st.paidAllowed then
		info = loadingInfo()
		info.loading = false
		info.restricted = true
		info.pityLine = ""
		return {}, info
	end

	local pityState, weights, total = nextWeights(st.crateSinceEpic, st.crateSinceTool)
	local rows: { OddsRow } = {}
	local pools = {}
	for _, p in ipairs(c.pools) do
		local poolPct = weights[p.id] / total * 100
		local each = poolPct / #p.items
		table.insert(pools, {
			id = p.id, name = p.name, rarity = p.rarity, percent = poolPct,
			refund = p.refund, count = #p.items,
		})
		for _, it in ipairs(p.items) do
			table.insert(rows, {
				key = it.key, name = it.name, rarity = p.rarity, percent = each,
				pool = p.id, poolName = p.name, refund = p.refund,
			})
		end
	end

	-- the numbers only (B's OddsInfo shape); every sentence and percentage text comes from OddsFormat (pure functions of numbers)
	info = {
		loading = false,
		restricted = false,
		state = pityState,
		epicIn = math.max(1, c.epicPity - st.crateSinceEpic),
		toolIn = math.max(1, c.toolPity - st.crateSinceTool),
		epicPity = c.epicPity,
		toolPity = c.toolPity,
		gemsPerHit = c.gemsPerHit, -- optional: the "Gems: N per open" line
		pools = pools,
	}
	OddsFormat.decorate(rows, info, st.crateSinceEpic, st.crateSinceTool)
	return rows, info
end

local function failOpen(err: string): OpenResult
	return { ok = false, err = err, reward = nil, balance = balance() }
end

-- Spends from the FREE bucket first, then PAID (economy g18). Returns the bucket spent first.
local function spend(amount: number): string
	local fromFree = math.min(free, amount)
	free -= fromFree
	paid -= amount - fromFree
	return fromFree > 0 and "free" or "paid"
end

local function pickWeighted(weights: { [string]: number }, total: number): Pool
	local r = rng:NextInteger(1, total)
	local acc = 0
	local last: Pool? = nil
	for _, p in ipairs(Config.Crate.pools) do
		local w = weights[p.id]
		if w > 0 then
			last = p
			acc += w
			if r <= acc then
				return p
			end
		end
	end
	return last :: Pool -- tail-loop fix: never fall through with nothing
end

-- Mock open. confirmToken must be a fresh non-empty string (XmasUiData.NewConfirmToken) used once, so a
-- screen that skips the confirm step (or reuses a token for OPEN AGAIN) is refused.
function Mock.Open(crateId: string, confirmToken: string?): OpenResult
	sync()
	local c = Config.Crate
	if crateId ~= c.id then
		return failOpen("BADCRATE")
	end
	if isPolicyUnknown() then
		return failOpen("LOADING")
	end
	if isRestricted() then
		return failOpen("RESTRICTED")
	end
	if phase() == "closed" then
		return failOpen("CLOSED")
	end
	if type(confirmToken) ~= "string" or confirmToken == "" then
		return failOpen("NOCONFIRM")
	end
	if usedTokens[confirmToken] then
		return failOpen("CONFIRM_USED")
	end
	if paid + free < c.price then
		return failOpen("FUNDS")
	end
	usedTokens[confirmToken] = true
	local spentFrom = spend(c.price)

	local _, weights, total = nextWeights(sinceEpic, sinceTool)
	local pool = pickWeighted(weights, total)
	local it = pool.items[rng:NextInteger(1, #pool.items)]

	-- counters
	if pool.id == "tool" then
		sinceEpic, sinceTool = 0, 0
	elseif pool.id == "exclusiveEpic" or pool.id == "class" then
		sinceEpic, sinceTool = 0, sinceTool + 1
	else
		sinceEpic, sinceTool = sinceEpic + 1, sinceTool + 1
	end

	local dup = false
	local refund = 0
	local gems: number? = nil
	if pool.id == "gems" then
		gems = c.gemsPerHit
	else
		dup = owned[it.key] == true
		owned[it.key] = true
		if dup then
			refund = pool.refund
			if spentFrom == "free" then
				free += refund
			else
				paid += refund
			end
		end
	end
	if fire then
		task.defer(fire)
	end
	return {
		ok = true,
		err = nil,
		reward = { key = it.key, name = it.name, rarity = pool.rarity, dup = dup, refund = refund, pool = pool.id, gems = gems },
		balance = balance(),
	}
end

-- Fixed-price shop (restricted players only; earned canes). Nothing is random.
-- Like Open it needs a fresh confirm token (XmasUiData.NewConfirmToken(nil, itemKey)), used once (B's contract Q3).
function Mock.BuyFixed(itemKey: string, confirmToken: string?): BuyResult
	sync()
	local function fail(err: string): BuyResult
		return { ok = false, err = err, balance = balance() }
	end
	if isPolicyUnknown() then
		return fail("LOADING")
	end
	if not isRestricted() then
		return fail("NOT_RESTRICTED")
	end
	if phase() == "closed" then
		return fail("CLOSED")
	end
	local it = itemByKey[itemKey]
	if it == nil or it.pool.fixedPrice == nil then
		return fail("BADITEM")
	end
	if owned[itemKey] then
		return fail("OWNED")
	end
	if type(confirmToken) ~= "string" or confirmToken == "" then
		return fail("NOCONFIRM")
	end
	if usedTokens[confirmToken] then
		return fail("CONFIRM_USED")
	end
	local price = it.pool.fixedPrice :: number
	if paid + free < price then
		return fail("FUNDS")
	end
	usedTokens[confirmToken] = true
	spend(price)
	owned[itemKey] = true
	if fire then
		task.defer(fire)
	end
	return { ok = true, err = nil, balance = balance() }
end

-- The 5 Robux packs. Empty when no pack may be shown or sold: restricted, policy unknown, or after the
-- packs end date (never tease what cannot be bought).
function Mock.Packs(): { PackRow }
	sync()
	local rows: { PackRow } = {}
	if isRestricted() or isPolicyUnknown() or phase() ~= "live" then
		return rows
	end
	local price = Config.Crate.price
	for _, p in ipairs(Config.Packs) do
		table.insert(rows, {
			key = p.key, robux = p.robux, canes = p.canes, bonusPct = p.bonusPct,
			crates = OddsFormat.crates(p.canes, price), cratesText = OddsFormat.cratesText(p.canes, price),
		})
	end
	return rows
end

-- Pack purchase. MOCK ONLY (UI tests, Studio): grants the canes as bought canes with no Robux prompt. The real provider
-- prompts through MarketplaceService on the SERVER (a developer product from config) and grants only in ProcessReceipt.
function Mock.BuyPack(packKey: string): BuyResult
	sync()
	local function fail(err: string): BuyResult
		return { ok = false, err = err, balance = balance() }
	end
	if isPolicyUnknown() then
		return fail("LOADING")
	end
	if isRestricted() then
		return fail("RESTRICTED")
	end
	if phase() ~= "live" then
		return fail("CLOSED")
	end
	for _, p in ipairs(Config.Packs) do
		if p.key == packKey then
			paid += p.canes
			if fire then
				task.defer(fire)
			end
			return { ok = true, err = nil, balance = balance() }
		end
	end
	return fail("BADITEM")
end

-- Fixed-shop rows for the restricted screen, grouped by `tab` ("tool", "weapon", "class"); the Christmas
-- tool has featured = true.
function Mock.FixedShop(): { { [string]: any } }
	sync()
	local rows = {}
	for _, p in ipairs(Config.Crate.pools) do
		if p.fixedPrice then
			for _, it in ipairs(p.items) do
				table.insert(rows, {
					key = it.key, name = it.name, rarity = p.rarity, pool = p.id, poolName = p.name, tab = p.tab,
					price = p.fixedPrice, owned = owned[it.key] == true, featured = p.id == "tool",
				})
			end
		end
	end
	return rows
end

-- crateId / itemKey: what the token is for (the real server binds the token to it); the mock ignores them.
function Mock.NewConfirmToken(_crateId: string?, _itemKey: string?): string
	tokenCounter += 1
	return string.format("c%d-%d", tokenCounter, math.floor(os.clock() * 1000))
end

-- Test helpers (Studio only; the facade never exposes them to the UI) ---------------------------------
function Mock._setRandom(r: Random)
	rng = r
end

function Mock._nextWeights(epicCount: number, toolCount: number): (string, { [string]: number }, number)
	return nextWeights(epicCount, toolCount)
end

function Mock._reset()
	for _, a in ipairs(DEV_ATTRS) do
		applied[a] = UNSET
	end
	owned = {}
	usedTokens = {}
	sync()
end

return Mock
