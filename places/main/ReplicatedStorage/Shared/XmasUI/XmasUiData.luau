--!strict
-- XmasUiData: the ONE data facade every Christmas UI screen reads (crate shop, odds, confirm, reveal,
-- restricted shop, lobby tile, end banners). The screens never roll, never compute odds, never print a
-- number of their own.
--
-- Provider selection (re-checked on every call, so it follows XmasRemotes appearing later):
--   * ReplicatedStorage.XmasRemotes exists  -> the REAL provider: the sibling ModuleScript `XmasUiReal`
--                                              (written with Agent B's XU-09 crate server). If it does not
--                                              exist yet, the LOADING provider.
--   * no XmasRemotes AND RunService:IsStudio() -> the MOCK (XmasUiMock), for building and testing only.
--   * otherwise (a live server)              -> the LOADING provider: State.loaded = false, no odds, every
--                                              Open / BuyFixed refused with "LOADING", no packs. The UI shows
--                                              LOADING and never opens.
--
-- Contract (the mock and the later real provider share it):
--   State()              -> { loaded, policyKnown, paidAllowed, balance = {paid, free, total}, crateSinceEpic,
--                             crateSinceTool, eventPhase = 'live'|'spendOnly'|'closed', daysLeft,
--                             prices = { crate, fixed = { [poolId] = canes } } }
--   Odds(crateId, state?) -> rows, info   (see XmasUiMock.Odds; rows empty while LOADING or restricted)
--   Open(crateId, confirmToken) -> { ok, err, reward = { key, name, rarity, dup, refund, pool, gems? }, balance }
--   BuyFixed(itemKey, confirmToken) -> { ok, err, balance }   (the token comes from NewConfirmToken(nil, itemKey))
--   BuyPack(packKey)     -> { ok, err, balance } or { ok = true, pending = true } (the Robux prompt is up: no success text, the canes
--                           arrive later through Changed); optional in a provider (Packs() is {} without it). REAL provider rules:
--                           the SERVER issues and verifies the confirm token (handshake before Open), re-checks policy on
--                           every Open, pack grant and fixed buy; the client-made token of the mock proves nothing.
--   Packs()              -> 5 rows { key, robux, canes, bonusPct, crates, cratesText }; {} when no pack may be shown
--   FixedShop()          -> rows { key, name, rarity, pool, poolName, tab, price, owned, featured }
--   NewConfirmToken(crateId?, itemKey?) -> string; call it when the player presses the confirm button (inside a pcall: the real
--                           provider yields) and pass it to Open (crateId) or BuyFixed (nil, itemKey).
--                           A token works once: OPEN AGAIN needs a new confirm and a new token.
--   Banner(state?)       -> nil or { kind, title, body, urgent, daysLeft }: the end-of-event banner text
--   Changed              -> signal (BindableEvent.Event), fires when state may have changed
--   Provider()           -> "Mock" | "Real" | "Loading"
--   Config, Format       -> XmasUiMock.Config (numbers, dates), OddsFormat
-- Error strings in err: LOADING, RESTRICTED, CLOSED, NOCONFIRM, CONFIRM_USED, FUNDS, BADCRATE, BADITEM,
--   OWNED, NOT_RESTRICTED, BUSY, NOT_IN_LOBBY, UNAVAILABLE, plus whatever the real provider adds.
--
-- PROVISIONAL: item names, pools and event dates (see XmasUiMock). B's XU-09 / SkinConfig replace them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local OddsFormat = require(script.Parent.OddsFormat)
local Mock = require(script.Parent.XmasUiMock)

type Provider = { [string]: any }

local Config = Mock.Config

local changedEvent = Instance.new("BindableEvent")
local function fireChanged()
	changedEvent:Fire()
end

-- LOADING provider: used when no real data exists and the mock is not allowed (live servers). ----------
local Loading: Provider = {}
Loading.name = "Loading"
function Loading.State()
	return {
		loaded = false,
		policyKnown = false,
		paidAllowed = false,
		balance = { paid = 0, free = 0, total = 0 },
		crateSinceEpic = 0,
		crateSinceTool = 0,
		eventPhase = "closed",
		daysLeft = 0,
		prices = { crate = Config.Crate.price, fixed = {} },
	}
end
function Loading.Odds(_crateId: string, _state: any)
	return {}, { loading = true, state = "A", pityLine = "LOADING", disclaimer = "Displayed probabilities are rounded and may not total 100%." }
end
function Loading.Open(_crateId: string, _token: string?)
	return { ok = false, err = "LOADING", reward = nil, balance = { paid = 0, free = 0, total = 0 } }
end
function Loading.BuyFixed(_itemKey: string, _token: string?)
	return { ok = false, err = "LOADING", balance = { paid = 0, free = 0, total = 0 } }
end
function Loading.Packs()
	return {}
end
function Loading.FixedShop()
	return {}
end
function Loading.NewConfirmToken(_crateId: string?, _itemKey: string?): string
	return ""
end

local chosen: Provider = Loading
local chosenName = "Loading"

local function use(p: Provider, name: string)
	if chosenName == name and chosen == p then
		return
	end
	chosen, chosenName = p, name
	if p.init then
		(p.init :: (() -> ()) -> ())(fireChanged)
	end
	task.defer(fireChanged)
end

local realModule: Provider? = nil

local function provider(): Provider
	if ReplicatedStorage:FindFirstChild("XmasRemotes") then
		if realModule == nil then
			local m = script.Parent:FindFirstChild("XmasUiReal")
			if m and m:IsA("ModuleScript") then
				local ok, res = pcall(require, m)
				if ok and type(res) == "table" then
					realModule = res :: Provider
				else
					warn("[XmasUiData] XmasUiReal failed to load: " .. tostring(res))
				end
			end
		end
		if realModule then
			use(realModule, "Real")
		else
			use(Loading, "Loading")
		end
	elseif RunService:IsStudio() then
		use(Mock :: any, "Mock") -- first use calls Mock.init, which connects the Dev attribute listeners
	else
		use(Loading, "Loading")
	end
	return chosen
end

local M = {}
M.Changed = changedEvent.Event
M.Config = Config
M.Format = OddsFormat

function M.Provider(): string
	provider()
	return chosenName
end

function M.State()
	return provider().State()
end

function M.Odds(crateId: string, state: any?)
	local p = provider()
	return p.Odds(crateId, state or p.State())
end

function M.Open(crateId: string, confirmToken: string?)
	return provider().Open(crateId, confirmToken)
end

function M.BuyFixed(itemKey: string, confirmToken: string?)
	return provider().BuyFixed(itemKey, confirmToken)
end

-- A pack row is only offered when the provider can also sell it (BuyPack): a live Robux button must buy something.
function M.Packs()
	local p = provider()
	if type(p.BuyPack) ~= "function" then
		return {}
	end
	return p.Packs()
end

-- Robux cane pack (the server prompts the developer product and grants in ProcessReceipt; the server re-checks policy).
function M.BuyPack(packKey: string)
	local p = provider()
	if type(p.BuyPack) ~= "function" then
		return { ok = false, err = "UNAVAILABLE", balance = p.State().balance }
	end
	return p.BuyPack(packKey)
end

function M.FixedShop()
	return provider().FixedShop()
end

-- May yield in the real provider (a server round trip): call it inside a spawned pcall, after the player pressed YES.
function M.NewConfirmToken(crateId: string?, itemKey: string?): string
	return provider().NewConfirmToken(crateId, itemKey)
end

-- End-of-event banner. Before packsEnd it shows only in the last Config.Dates.bannerDays days; from
-- packsEnd until cratesEnd it always shows. Hidden while LOADING and when the event is closed.
function M.Banner(state: any?)
	local st = state or M.State()
	if not st.loaded or not st.policyKnown then
		return nil
	end
	local d = Config.Dates
	local days: number = st.daysLeft
	if not st.paidAllowed then
		-- a restricted account never sees pack or crate wording: only the fixed shop and when it closes
		if st.eventPhase == "spendOnly" then
			local urgent = days <= 1
			return {
				kind = "shopCloses",
				urgent = urgent,
				daysLeft = days,
				title = urgent and string.format("LAST DAY! - SHOP CLOSES %s", string.upper(d.cratesEndLabel))
					or string.format("%d DAYS LEFT - SHOP CLOSES %s", days, string.upper(d.cratesEndLabel)),
				body = string.format("Spend your canes in the shop before it closes on %s. After that, earned canes turn into gems (%d canes = 1 gem).",
					d.cratesEndLabel, Config.EarnedToGems.canesPerGem),
				bodyShort = string.format("Spend your canes before %s. Then earned canes become gems (%d = 1 gem).",
					d.cratesEndLabel, Config.EarnedToGems.canesPerGem),
			}
		end
		return nil
	end
	-- (round 5) the packs-end banner only while packs are actually on sale (the shop says CANE PACKS ARE NOT OPEN otherwise)
	if st.eventPhase == "live" and days <= d.bannerDays and #M.Packs() > 0 then
		local urgent = days <= 1
		return {
			kind = "packsEnd",
			urgent = urgent,
			daysLeft = days,
			title = urgent and string.format("LAST DAY! - PACKS END %s", string.upper(d.packsEndLabel))
				or string.format("%d DAYS LEFT - PACKS END %s", days, string.upper(d.packsEndLabel)),
			body = string.format("Spend your canes in the shop. Crates close %s, then earned canes turn into gems (%d canes = 1 gem).",
				d.cratesEndLabel, Config.EarnedToGems.canesPerGem),
			bodyShort = string.format("Crates close %s, then earned canes become gems (%d = 1 gem).",
				d.cratesEndLabel, Config.EarnedToGems.canesPerGem),
		}
	elseif st.eventPhase == "spendOnly" then
		local urgent = days <= 1
		return {
			kind = "cratesClose",
			urgent = urgent,
			daysLeft = days,
			title = urgent and string.format("LAST DAY! - CRATES CLOSE %s", string.upper(d.cratesEndLabel))
				or string.format("%d DAYS LEFT - CRATES CLOSE %s", days, string.upper(d.cratesEndLabel)),
			body = string.format("Crates close %s, then earned canes turn into gems (%d canes = 1 gem). Bought canes never expire.",
				d.cratesEndLabel, Config.EarnedToGems.canesPerGem),
			bodyShort = string.format("Crates close %s, then earned canes become gems (%d = 1 gem).",
				d.cratesEndLabel, Config.EarnedToGems.canesPerGem),
		}
	end
	return nil
end

-- Test hook, Studio only: the mock instance (for _reset / _setRandom).
function M._mock()
	if RunService:IsStudio() then
		return Mock
	end
	return nil
end

return M
