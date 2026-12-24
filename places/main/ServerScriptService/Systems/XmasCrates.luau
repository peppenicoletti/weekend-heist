--!strict
-- XmasCrates (Agent B, 2026-12-20, Christmas update XU-09, record B-2026-12-20-xmas-build; contracts
-- B-2026-12-18-xmas-contracts Q3 / Q4 / Q9; the user's U4 of 2026-12-20; vault 00 Projects/Weekend Heist/Christmas Update
-- 2026 - Master Plan): the CHRISTMAS CRATE server. Started by ServerScriptService/XmasService on every server with
-- ReleaseFlags.Update1 (nothing at all without it).
--   * ReplicatedStorage.XmasRemotes (made here, parented last): Crate (RemoteFunction) InvokeServer(action, args?) ->
--     { ok, err, result, state }; CrateState (RemoteEvent, server -> client only): ("State", state). Actions: "State";
--     "Confirm" { crate } or { item } -> { token } (16 hex); "Open" { crate, token } -> { reward, spent, opened };
--     "BuyFixed" { item, token } -> { item, spent }. A's facade (Shared/XmasUI/XmasUiData) reaches them through
--     Shared/XmasUI/XmasUiReal.
--   * Balance: paid = CanesPaid (Robux cane packs; never expire), free = Xmas.Coins (earned in the Workshop modes). A spend
--     takes the earned canes first (U4); a duplicate's refund goes back to paid canes up to the paid part of that open, the
--     rest to earned (it never turns paid canes into canes that convert). Gems are never a duplicate.
--   * Each open and fixed buy is ONE PlayerData.ApplyXmas step (spend, roll, duplicate check, grant, refund, pity, Opened,
--     Spent, Log), saved within QUICK_SAVE s: a crash before the write rolls the spend and the grant back together.
--   * Checks, in order. Open: BADARGS, BUSY (rate limits), NOT_IN_LOBBY, LOADING (the save), BADCRATE (unknown, not
--     CrateOdds.Valid, or on a live server placeholder items / XmasEconomy.Approved false), LOADING (the policy not
--     Answered: a check starts; a PolicyService outage is "unknown", never "restricted"), RESTRICTED, CLOSED, NOCONFIRM,
--     CONFIRM_USED, FUNDS. BuyFixed (restricted players only): BADARGS, BUSY, NOT_IN_LOBBY, LOADING, LOADING (policy),
--     NOT_RESTRICTED, CLOSED, BADITEM, OWNED, NOCONFIRM, CONFIRM_USED, FUNDS. A step that fails changes nothing: BUSY.
--   * Confirm token: made here, one live per player (a new Confirm replaces it), TOKEN_LIFE s, bound to the crate or item,
--     its price, Opened and the pity stage at issue; a success voids it. One confirm = exactly one open, rolled from the
--     odds that were shown. (It does not prove a human saw the dialog: that stays the client's confirm on every open.)
--   * Rate limits: WINDOW_MAX requests in WINDOW s per player, and GAP s between two of the same action: BUSY.
--   * Policy "on every open": each Open reads the cached PaidRandomPolicy.Allowed and starts a Recheck (30 s throttle).
--   * State pushes (CrateState, to players who asked for State once): the save loaded, a policy result, an open or fixed
--     buy, XmasCoins / XmasCanesPaid / InLobby changed (PUSH_DEBOUNCE), an event phase boundary.
--   * Event phase (server clock vs XmasEconomy.Dates): "live" before PacksEnd, "spendOnly" before CratesEnd, then
--     "closed" (opens are allowed in spendOnly). Studio only: ReplicatedStorage attribute DevXmasPhase ("live" |
--     "spendOnly" | "closed", the name A's mock reads) overrides it.
--   * PackRefusal(player): the cane pack prompt's gate (RobuxShopService): nil, or the refusal text (not sellable, policy
--     not answered or restricted, phase not "live"). Only the game's own prompt goes through it: a pack bought around it
--     (a receipt re-sent after the event, a purchase from outside the game) is still granted into CanesPaid by ShopPerks.
--     Paid canes never expire, so they wait for the next crate event; take the CanePack products off sale on Roblox at
--     PacksEnd so that this stays rare. (Review fix, 2026-12-20: was described as "safe".)
--   * (Review fixes, 2026-12-20) Cane packs are offered and prompted only when this server can sell crates (sellable():
--     never with placeholder items or unapproved numbers), all five or none (A's window has five cards), each with the
--     developer product's real Robux price (read here: a price not read yet is tried again every PRICE_RETRY s, all of
--     them every PRICE_REFRESH s while packs are sold, so a Creator Dashboard price change shows within minutes;
--     XmasEconomy's Robux is never sent).
--     State carries `sellable`; XmasUiReal shows LOADING when it is false. A player entering the lobby whose policy has
--     no answer yet gets a new check.
--   * The 13 Jan conversion (PlayerData.ConvertXmas, real clock only) runs at each load once the crates closed.
--   * Studio only, Studio store only: ServerStorage.XmasCratesTest (BindableFunction) sets canes, pity and owned items for
--     the tests ("give", "set"), like ShopTestGrant.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")
local MarketplaceService = game:GetService("MarketplaceService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ReleaseFlags = require(Shared:WaitForChild("ReleaseFlags")) :: any
local XmasEconomy = require(Shared:WaitForChild("Christmas"):WaitForChild("XmasEconomy")) :: any
local CrateOdds = require(Shared:WaitForChild("Christmas"):WaitForChild("CrateOdds"))
local SkinConfig = require(Shared:WaitForChild("Skins"):WaitForChild("SkinConfig"))
local RobuxShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local PaidRandomPolicy = require(script.Parent:WaitForChild("PaidRandomPolicy"))
local LoopState = require(script.Parent:WaitForChild("LoopState"))

local XmasCrates = {}

local ON = ReleaseFlags.Update1 == true
local IS_STUDIO = RunService:IsStudio()
local STATE_V = 1
local TOKEN_LIFE = 60 -- s
local WINDOW, WINDOW_MAX = 4, 12
local GAP: { [string]: number } = { State = 0.5, Confirm = 0.3, Open = 0.5, BuyFixed = 1 }
local QUICK_SAVE = 6 -- s: the saves after opens are coalesced, one at most this often
local PUSH_DEBOUNCE = 0.2
local PHASE_CHECK = 5 -- s
local PRICE_RETRY = 30 -- s: a cane pack price not read yet (second review pass)
local PRICE_REFRESH = 600 -- s: every cane pack price read again while packs are sold
local DAY = 86400

type Token = { token: string, kind: string, id: string, price: number, opened: number, stage: string, expires: number }
type Fixed = { key: string, name: string, rarity: string, pool: string, poolName: string, tab: string, price: number, featured: boolean }

local rng = Random.new()
local started = false
local crateEvent: RemoteEvent? = nil
local crateList: { string } = {}
local mainCrate = "xmas_crate"
local validCrate: { [string]: boolean } = {}
local fixedList: { Fixed } = {}
local fixedByKey: { [string]: Fixed } = {}
local fixedPrices: { [string]: number } = {} -- by pool id (A's facade: State.prices.fixed = { [poolId] = canes })
local packPrice: { [string]: number } = {} -- (review fix) each cane pack product's real Robux price, read at start

local recent: { [Player]: { number } } = {}
local lastAct: { [Player]: { [string]: number } } = {}
local busy: { [Player]: boolean } = {}
local tokens: { [Player]: Token } = {}
local saveAt: { [Player]: number } = {}
local saveQueued: { [Player]: boolean } = {}
local pushQueued: { [Player]: boolean } = {}
local seen: { [Player]: boolean } = {}

-- ===== rules =====
-- live servers sell only approved numbers and final items (Studio sells the placeholders, for tests)
local function sellable(): boolean
	return IS_STUDIO or (SkinConfig.Placeholder ~= true and XmasEconomy.Approved == true)
end

local function crateUsable(crateId: any): boolean
	return type(crateId) == "string" and validCrate[crateId] == true and sellable()
end

-- the event phase and when it ends (see the header)
local function phaseOf(now: number): (string, number)
	local d = XmasEconomy.Dates
	if IS_STUDIO then
		local dev = ReplicatedStorage:GetAttribute("DevXmasPhase")
		if dev == "live" then
			return "live", d.PacksEnd
		elseif dev == "spendOnly" then
			return "spendOnly", d.CratesEnd
		elseif dev == "closed" then
			return "closed", now
		end
	end
	if now < d.PacksEnd then
		return "live", d.PacksEnd
	elseif now < d.CratesEnd then
		return "spendOnly", d.CratesEnd
	end
	return "closed", d.CratesEnd
end

local function inLobby(player: Player): boolean
	return player:GetAttribute("InLobby") == true
end

local function policyCheck(player: Player)
	if not player.Parent then
		return
	end
	if PaidRandomPolicy.Known(player) then
		PaidRandomPolicy.Recheck(player)
	else
		PaidRandomPolicy.Check(player)
	end
end

-- (review fixes) the five pack rows, or none: only when crates can be sold here, every pack's product is on sale and its
-- real price was read (robux = that price, never XmasEconomy's label)
local function packRows(): { { [string]: any } }
	if not sellable() then
		return {}
	end
	local out = {}
	for _, p in (XmasEconomy.Packs or {}) :: { any } do
		local row = RobuxShopConfig.ByKey[p.Key]
		local price = packPrice[p.Key]
		if not (row and RobuxShopConfig.OnSale(row) and price) then
			return {}
		end
		table.insert(out, { key = p.Key, robux = price, canes = p.Canes, bonusPct = p.BonusPct })
	end
	return out
end

-- the State a client sees (camelCase, A's mock's names; contracts Q3)
local function stateOf(player: Player): { [string]: any }
	local x, paid, skins = PlayerData.GetCrates(player)
	local loaded = x ~= nil
	local known = PaidRandomPolicy.Answered(player)
	local allowed = known and PaidRandomPolicy.Allowed(player)
	local now = os.time()
	local phase, endsAt = phaseOf(now)
	local free = if x then x.Coins else 0
	local pityT: { [string]: number } = if x then x.Pity else {}
	local cst = math.floor(tonumber(pityT.challenge_t) or 0)
	local ch = if type(XmasEconomy.Modes) == "table" then XmasEconomy.Modes.Challenge else nil
	local main = XmasEconomy.Crates[mainCrate]
	local st: { [string]: any } = {
		v = STATE_V, loaded = loaded, policyKnown = known, paidAllowed = allowed, inLobby = inLobby(player), sellable = sellable(),
		eventPhase = phase, phaseEndsAt = endsAt,
		daysLeft = if phase == "closed" then 0 else math.max(0, math.ceil((endsAt - now) / DAY)),
		balance = { paid = paid, free = free, total = paid + free },
		crateSinceEpic = 0, crateSinceTool = 0, challengeSinceTool = cst, opened = if x then x.Opened else 0,
		prices = { crate = if main then main.Price else 0, fixed = if sellable() then fixedPrices else {} },
		odds = {},
		challengeDrop = { percent = CrateOdds.ChallengeDrop(cst) * 100, sinceTool = cst, pity = if ch then ch.ToolPity else 0 },
	}
	for _, id in crateList do
		local pity = CrateOdds.FromSaved(pityT, id)
		if id == mainCrate then
			st.crateSinceEpic, st.crateSinceTool = pity.CrateSinceEpic, pity.CrateSinceTool
		end
		if loaded and known and allowed and crateUsable(id) then
			local rows, info = CrateOdds.Odds(id, pity)
			st.odds[id] = { rows = rows, info = info }
		end
	end
	if loaded and known and not allowed and sellable() then
		local rows = {}
		for _, f in fixedList do
			table.insert(rows, {
				key = f.key, name = f.name, rarity = f.rarity, pool = f.pool, poolName = f.poolName, tab = f.tab, price = f.price,
				owned = skins ~= nil and skins[f.key] == true, featured = f.featured,
			})
		end
		st.fixed = rows
	end
	if known and allowed and phase == "live" then
		st.packs = packRows()
	end
	return st
end

-- ===== saves and pushes =====
-- a save now, or (when one started less than gap s ago) one shared save gap s after it (Systems/ClassSystem's)
local function save(player: Player, gap: number)
	local now = os.clock()
	local last = saveAt[player] or -math.huge
	if now - last >= gap then
		saveAt[player] = now
		task.spawn(PlayerData.SaveNow, player)
	elseif not saveQueued[player] then
		saveQueued[player] = true
		task.delay(last + gap - now, function()
			saveQueued[player] = nil
			if player.Parent then
				saveAt[player] = os.clock()
				PlayerData.SaveNow(player)
			end
		end)
	end
end

local function push(player: Player)
	local ev = crateEvent
	if ev and seen[player] and player.Parent then
		local ok, st = pcall(stateOf, player)
		if ok then
			ev:FireClient(player, "State", st)
		else
			warn("[XmasCrates] State failed: " .. tostring(st))
		end
	end
end

local function pushSoon(player: Player)
	if pushQueued[player] then
		return
	end
	pushQueued[player] = true
	task.delay(PUSH_DEBOUNCE, function()
		pushQueued[player] = nil
		push(player)
	end)
end

-- ===== requests =====
local function allow(player: Player, action: string): boolean
	local now = os.clock()
	local list = recent[player]
	if not list then
		list = {}
		recent[player] = list
	end
	while #list > 0 and now - list[1] > WINDOW do
		table.remove(list, 1)
	end
	if #list >= WINDOW_MAX then
		return false
	end
	table.insert(list, now)
	local acts = lastAct[player]
	if not acts then
		acts = {}
		lastAct[player] = acts
	end
	if now - (acts[action] or -math.huge) < (GAP[action] or 1) then
		return false
	end
	acts[action] = now
	return true
end

local function id32(v: any): boolean
	return type(v) == "string" and #v >= 1 and #v <= 32
end
local function tokenArg(v: any): boolean -- nil / "" = no token (NOCONFIRM later); otherwise exactly 16 hex
	return v == nil or v == "" or (type(v) == "string" and #v == 16 and string.find(v, "^[0-9a-f]+$") ~= nil)
end
local function argsOk(action: string, a: { [string]: any }): boolean
	if action == "State" then
		return true
	elseif action == "Confirm" then
		return (id32(a.crate) and a.item == nil) or (id32(a.item) and a.crate == nil)
	elseif action == "Open" then
		return id32(a.crate) and tokenArg(a.token)
	elseif action == "BuyFixed" then
		return id32(a.item) and tokenArg(a.token)
	end
	return false
end

local function newToken(): string
	return string.lower(string.sub((string.gsub(HttpService:GenerateGUID(false), "-", "")), 1, 16))
end

local function confirm(player: Player, a: { [string]: any }): (string?, any?)
	local x = PlayerData.GetCrates(player)
	if not x then
		return "LOADING", nil
	end
	local token = newToken()
	if a.crate ~= nil then
		local id = a.crate :: string
		if not crateUsable(id) then
			return "BADCRATE", nil
		end
		local c = XmasEconomy.Crates[id]
		tokens[player] = {
			token = token, kind = "crate", id = id, price = c.Price, opened = x.Opened,
			stage = CrateOdds.Stage(id, CrateOdds.FromSaved(x.Pity, id)), expires = os.clock() + TOKEN_LIFE,
		}
	else
		local f = fixedByKey[a.item]
		if not f or not sellable() then
			return "BADITEM", nil
		end
		tokens[player] = { token = token, kind = "item", id = f.key, price = f.price, opened = x.Opened, stage = "", expires = os.clock() + TOKEN_LIFE }
	end
	return nil, { token = token }
end

local function tokenOk(player: Player, given: any, kind: string, id: string, price: number, opened: number, stage: string): boolean
	local t = tokens[player]
	return t ~= nil and t.token == given and t.kind == kind and t.id == id and t.price == price and t.opened == opened
		and t.stage == stage and os.clock() <= t.expires
end

local function open(player: Player, a: { [string]: any }): (string?, any?)
	if not inLobby(player) then
		return "NOT_IN_LOBBY", nil
	end
	if not PlayerData.CanSpend(player) then
		return "LOADING", nil
	end
	local crateId = a.crate :: string
	if not crateUsable(crateId) then
		return "BADCRATE", nil
	end
	if not PaidRandomPolicy.Answered(player) then
		task.spawn(policyCheck, player)
		return "LOADING", nil
	end
	task.spawn(PaidRandomPolicy.Recheck, player) -- "on every open" (30 s throttle; an OnResult change pushes State)
	if not PaidRandomPolicy.Allowed(player) then
		return "RESTRICTED", nil
	end
	if (phaseOf(os.time())) == "closed" then
		return "CLOSED", nil
	end
	if a.token == nil or a.token == "" then
		return "NOCONFIRM", nil
	end
	local x, paid = PlayerData.GetCrates(player)
	if not x then
		return "LOADING", nil
	end
	local c = XmasEconomy.Crates[crateId]
	local price: number = c.Price
	local stage = CrateOdds.Stage(crateId, CrateOdds.FromSaved(x.Pity, crateId))
	if not tokenOk(player, a.token, "crate", crateId, price, x.Opened, stage) then
		return "CONFIRM_USED", nil
	end
	if x.Coins + paid < price then
		return "FUNDS", nil
	end
	local reward: { [string]: any }? = nil
	local spent = { paid = 0, free = 0 }
	local opened = 0
	local done = PlayerData.ApplyXmas(player, function(d: any): boolean
		local dx = d.Xmas
		local spendFree = math.min(dx.Coins, price)
		local spendPaid = price - spendFree
		if spendPaid > d.CanesPaid then
			return false
		end
		dx.Coins -= spendFree
		d.CanesPaid -= spendPaid
		local before = CrateOdds.FromSaved(dx.Pity, crateId)
		local poolId, key, after = CrateOdds.Roll(rng, crateId, before)
		local pool = CrateOdds.Pool(crateId, poolId)
		assert(pool, "no pool " .. poolId)
		local name = key
		for _, it in CrateOdds.Items(crateId, poolId) do
			if it.key == key then
				name = it.name
			end
		end
		local dup, refund, refundPaid, refundFree = false, 0, 0, 0
		local gems: number? = nil
		if type(pool.Gems) == "number" then
			gems = pool.Gems
			d.GemsAdd = pool.Gems
		elseif d.Skins[key] == true then
			dup = true
			refund = pool.Refund
			refundPaid = math.min(refund, spendPaid)
			refundFree = refund - refundPaid
			d.CanesPaid += refundPaid
			dx.Coins += refundFree
		else
			d.Skins[key] = true
		end
		CrateOdds.ToSaved(dx.Pity, crateId, after)
		dx.Opened += 1
		dx.Spent += price - refund
		table.insert(dx.Log, { At = os.time(), K = "open", Id = key, C = crateId, P = spendPaid, F = spendFree, R = refund })
		reward = {
			key = key, name = name, rarity = pool.Rarity, pool = poolId, dup = dup, refund = refund,
			refundTo = { paid = refundPaid, free = refundFree }, gems = gems,
		}
		spent = { paid = spendPaid, free = spendFree }
		opened = dx.Opened
		return true
	end)
	if not done or not reward then
		return "BUSY", nil
	end
	tokens[player] = nil
	save(player, QUICK_SAVE)
	pushSoon(player)
	return nil, { reward = reward, spent = spent, opened = opened }
end

local function buyFixed(player: Player, a: { [string]: any }): (string?, any?)
	if not inLobby(player) then
		return "NOT_IN_LOBBY", nil
	end
	if not PlayerData.CanSpend(player) then
		return "LOADING", nil
	end
	if not PaidRandomPolicy.Answered(player) then
		task.spawn(policyCheck, player)
		return "LOADING", nil
	end
	task.spawn(PaidRandomPolicy.Recheck, player)
	if PaidRandomPolicy.Allowed(player) then
		return "NOT_RESTRICTED", nil
	end
	if (phaseOf(os.time())) == "closed" then
		return "CLOSED", nil
	end
	local f = fixedByKey[a.item]
	if not f or not sellable() then
		return "BADITEM", nil
	end
	local x, paid, skins = PlayerData.GetCrates(player)
	if not x or not skins then
		return "LOADING", nil
	end
	if skins[f.key] == true then
		return "OWNED", nil
	end
	if a.token == nil or a.token == "" then
		return "NOCONFIRM", nil
	end
	if not tokenOk(player, a.token, "item", f.key, f.price, x.Opened, "") then
		return "CONFIRM_USED", nil
	end
	if x.Coins + paid < f.price then
		return "FUNDS", nil
	end
	local spent = { paid = 0, free = 0 }
	local done = PlayerData.ApplyXmas(player, function(d: any): boolean
		local dx = d.Xmas
		if d.Skins[f.key] == true then
			return false
		end
		local spendFree = math.min(dx.Coins, f.price)
		local spendPaid = f.price - spendFree
		if spendPaid > d.CanesPaid then
			return false
		end
		dx.Coins -= spendFree
		d.CanesPaid -= spendPaid
		d.Skins[f.key] = true
		dx.Spent += f.price
		table.insert(dx.Log, { At = os.time(), K = "fixed", Id = f.key, C = "", P = spendPaid, F = spendFree, R = 0 })
		spent = { paid = spendPaid, free = spendFree }
		return true
	end)
	if not done then
		return "BUSY", nil
	end
	tokens[player] = nil
	PlayerData.AddAudit(player, "xmasfixed", string.format("%s for %d canes (%d paid), paid random items restricted", f.key, f.price, spent.paid))
	save(player, QUICK_SAVE)
	pushSoon(player)
	return nil, { item = f.key, spent = spent }
end

local function handle(player: Player, action: string, a: { [string]: any }): (string?, any?)
	if action == "State" then
		seen[player] = true
		if inLobby(player) and not PaidRandomPolicy.Answered(player) then
			task.spawn(policyCheck, player) -- no answer yet: asked again; a result pushes State. (Second review pass: an
			-- answered policy is rechecked at every open and fixed buy, not by the client's State re-asks.)
		end
		return nil, nil
	elseif action == "Confirm" then
		return confirm(player, a)
	elseif action == "Open" then
		return open(player, a)
	elseif action == "BuyFixed" then
		return buyFixed(player, a)
	end
	return "BADARGS", nil
end

local function request(player: Player, action: any, args: any): { [string]: any }
	if type(action) ~= "string" or (args ~= nil and type(args) ~= "table") then
		return { ok = false, err = "BADARGS" }
	end
	local a: { [string]: any } = args or {}
	if GAP[action] == nil or not argsOk(action, a) then
		return { ok = false, err = "BADARGS" }
	end
	if busy[player] or not allow(player, action) then
		return { ok = false, err = "BUSY" }
	end
	busy[player] = true
	local ok, err, result = pcall(handle, player, action, a)
	busy[player] = nil
	if not ok then
		warn("[XmasCrates] " .. action .. " stopped: " .. tostring(err))
		err, result = "BUSY", nil
	end
	local okState, st = pcall(stateOf, player)
	return { ok = err == nil, err = err, result = result, state = if okState then st else nil }
end

-- ===== public =====
-- the cane pack prompt's gate: nil = may prompt, else the refusal text (see the header)
function XmasCrates.PackRefusal(player: Player): string?
	if not ON then
		return "Not available yet"
	end
	if not sellable() then
		return "Candy cane packs are not on sale yet" -- (review fix) never while the crates refuse every open
	end
	if not PaidRandomPolicy.Answered(player) then
		task.spawn(policyCheck, player)
		return "Checking your account: try again in a moment"
	end
	task.spawn(policyCheck, player) -- (third review pass) an answered policy is rechecked too (30 s throttle), as at an open
	if not PaidRandomPolicy.Allowed(player) then
		return "Candy cane packs can't be bought on this account"
	end
	if (phaseOf(os.time())) ~= "live" then
		return "Candy cane packs are no longer sold"
	end
	return nil
end

local function onLoaded(player: Player)
	if not player.Parent then
		return
	end
	local d = XmasEconomy.Dates
	local e2g = XmasEconomy.EarnedToGems
	if type(d) == "table" and type(e2g) == "table" then
		local gems = PlayerData.ConvertXmas(player, os.time(), d.CratesEnd, e2g.CanesPerGem)
		if gems > 0 then
			save(player, 0)
			LoopState.Notify(player, string.format("THE CHRISTMAS CRATES CLOSED: YOUR CANDY CANES BECAME %d GEMS", gems), "good")
		end
	end
	pushSoon(player)
end

-- once, from ServerScriptService/XmasService (every server, Update1 on)
function XmasCrates.Start()
	if started or not ON then
		return
	end
	started = true
	for id in XmasEconomy.Crates :: { [string]: any } do
		table.insert(crateList, id)
		local ok, bad = CrateOdds.Valid(id)
		validCrate[id] = ok
		if not ok then
			warn("[XmasCrates] the crate " .. id .. " is refused (BADCRATE): " .. table.concat(bad, "; "))
		end
	end
	table.sort(crateList)
	if not XmasEconomy.Crates[mainCrate] then
		mainCrate = crateList[1] or mainCrate
	end
	for _, id in crateList do
		for _, p in XmasEconomy.Crates[id].Pools do
			if type(p.FixedPrice) == "number" and p.Gems == nil then
				for _, it in CrateOdds.Items(id, p.Id) do
					if not fixedByKey[it.key] then
						local f: Fixed = {
							key = it.key, name = it.name, rarity = p.Rarity, pool = p.Id, poolName = p.Name, tab = p.Tab,
							price = p.FixedPrice, featured = p.Id == XmasEconomy.Crates[id].ToolPool,
						}
						table.insert(fixedList, f)
						fixedByKey[it.key] = f
						fixedPrices[p.Id] = f.price
					end
				end
			end
		end
	end
	if not sellable() then
		warn("[XmasCrates] placeholder items or numbers not approved: this live server refuses every open and fixed buy and offers no cane pack")
	end
	-- (review fix) the cane packs' real Robux prices (RobuxShopService reads the same; a pack without one is never offered)
	-- (second review pass) missing prices are tried again every PRICE_RETRY s, all of them every PRICE_REFRESH s; the loop
	-- ends once packs are no longer sold (phase past "live")
	task.spawn(function()
		local nextFull = 0
		while true do
			local full = os.clock() >= nextFull
			local changed, missing = false, false
			for _, p in (XmasEconomy.Packs or {}) :: { any } do
				local row = RobuxShopConfig.ByKey[p.Key]
				if row and RobuxShopConfig.OnSale(row) and (full or packPrice[p.Key] == nil) then
					local ok, info = pcall(function()
						return MarketplaceService:GetProductInfoAsync(row.Id, Enum.InfoType.Product)
					end)
					if ok and type(info) == "table" and typeof(info.PriceInRobux) == "number" then
						if packPrice[p.Key] ~= info.PriceInRobux then
							packPrice[p.Key] = info.PriceInRobux
							changed = true
						end
					elseif packPrice[p.Key] == nil then
						missing = true
					end
				end
			end
			if full then
				nextFull = os.clock() + PRICE_REFRESH
			end
			if changed then
				for pl in seen do
					pushSoon(pl)
				end
			end
			if os.time() >= XmasEconomy.Dates.PacksEnd then
				break -- (third review pass) the real clock only: a Studio DevXmasPhase test never ends the loop
			end
			task.wait(if missing then PRICE_RETRY else PRICE_REFRESH)
		end
	end)
	-- the remotes, parented last (XmasUiData switches to the real provider when XmasRemotes appears)
	local old = ReplicatedStorage:FindFirstChild("XmasRemotes")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "XmasRemotes"
	local fn = Instance.new("RemoteFunction")
	fn.Name = "Crate"
	fn.Parent = folder
	local ev = Instance.new("RemoteEvent")
	ev.Name = "CrateState"
	ev.Parent = folder
	fn.OnServerInvoke = function(player: Player, action: any, args: any)
		return request(player, action, args)
	end
	ev.OnServerEvent:Connect(function() end) -- server -> client only: client messages are dropped
	crateEvent = ev
	PlayerData.OnLoaded(function(player: Player)
		onLoaded(player)
	end)
	PaidRandomPolicy.OnResult(function(player: Player)
		pushSoon(player)
	end)
	local function watch(p: Player)
		for _, attr in { "XmasCoins", "XmasCanesPaid", "InLobby" } do
			p:GetAttributeChangedSignal(attr):Connect(function()
				if attr == "InLobby" and inLobby(p) and not PaidRandomPolicy.Answered(p) then
					task.spawn(policyCheck, p) -- (review fix) no answer yet: checked again on entering the lobby
				end
				pushSoon(p)
			end)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	Players.PlayerRemoving:Connect(function(p: Player)
		recent[p] = nil
		lastAct[p] = nil
		busy[p] = nil
		tokens[p] = nil
		saveAt[p] = nil
		saveQueued[p] = nil
		pushQueued[p] = nil
		seen[p] = nil
	end)
	task.spawn(function()
		local last = (phaseOf(os.time()))
		while true do
			task.wait(PHASE_CHECK)
			local now = (phaseOf(os.time()))
			if now ~= last then
				last = now
				for p in seen do
					pushSoon(p)
				end
			end
		end
	end)
	if IS_STUDIO then
		-- (third review pass) the Studio policy switches change the answer without a PolicyService result: push State now
		for _, attr in { "DevPaidRandomUnknown", "DevPaidRandomRestricted" } do
			ServerStorage:GetAttributeChangedSignal(attr):Connect(function()
				for pl in seen do
					pushSoon(pl)
				end
			end)
		end
		local test = Instance.new("BindableFunction")
		test.Name = "XmasCratesTest"
		test.OnInvoke = function(player: Player, op: string, v: any): any
			if not PlayerData.UsingStudioStore then
				return "live store: refused"
			end
			if op == "state" then
				return stateOf(player)
			elseif op == "give" then -- earned canes, as a payout
				return PlayerData.AddXmasCoins(player, v, "studio:" .. string.sub(HttpService:GenerateGUID(false), 1, 20))
			elseif op == "set" then -- { coins?, paid?, epic?, tool?, own = "all" | "none"? }
				local okSet = PlayerData.ApplyXmas(player, function(d: any): boolean
					if type(v.coins) == "number" then
						d.Xmas.Coins = v.coins
					end
					if type(v.paid) == "number" then
						d.CanesPaid = v.paid
					end
					if type(v.epic) == "number" or type(v.tool) == "number" then
						local pity = CrateOdds.FromSaved(d.Xmas.Pity, mainCrate)
						CrateOdds.ToSaved(d.Xmas.Pity, mainCrate, {
							CrateSinceEpic = if type(v.epic) == "number" then v.epic else pity.CrateSinceEpic,
							CrateSinceTool = if type(v.tool) == "number" then v.tool else pity.CrateSinceTool,
						})
					end
					if v.own == "none" then
						table.clear(d.Skins)
						table.clear(d.SkinOn)
					elseif v.own == "all" then
						for key in SkinConfig.Items do
							d.Skins[key] = true
						end
					end
					return true
				end)
				-- ApplyXmas counts a lower count as a spend, so the next write keeps the test values
				return okSet
			end
			return "unknown op"
		end
		test.Parent = ServerStorage
	end
	folder.Parent = ReplicatedStorage
	print(string.format("[XmasCrates] ready: %d crate(s), %d fixed items, sellable=%s", #crateList, #fixedList, tostring(sellable())))
end

return XmasCrates
