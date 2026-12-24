--!strict
-- XmasUiReal (Agent B, 2026-12-20, Christmas update XU-09, record B-2026-12-20-xmas-build; contracts
-- B-2026-12-18-xmas-contracts Q3): the REAL provider behind Shared/XmasUI/XmasUiData (A's facade picks it once
-- ReplicatedStorage.XmasRemotes exists). It only carries what the server says: it never rolls, never prices, never decides.
--   * State(): the last state the server sent (ServerScriptService/Systems/XmasCrates: "State" replies and CrateState
--     pushes), in the facade's shape; daysLeft is counted again from phaseEndsAt with the server clock. Before the first
--     reply: a LOADING state (loaded = false).
--   * Odds(): the server's rows and numbers for the next open, worded by OddsFormat.decorate (on copies). No rows while
--     loading, restricted, or when the server sent none for that crate (info.err = "BADCRATE").
--   * NewConfirmToken(): asks the SERVER for a token ("Confirm"; yields): "" when refused. Open / BuyFixed send it back.
--   * BuyPack(): asks RobuxShopService for the Robux window (Remotes.RobuxShop "Buy"); the server checks again and the
--     canes arrive later through ProcessReceipt (a State push). Returns { ok = true, pending = true }.
--   * (Review fixes, 2026-12-20) State() asks the server again (in its own thread) while no state came, the save is
--     loading or the policy has no answer: one lost reply or a slow policy check no longer leaves the shop on LOADING for
--     the session. The gap starts at RETRY_STATE s and doubles up to RETRY_MAX s while it stays incomplete (a save that
--     never loads costs one small request a minute), back to RETRY_STATE once complete (second review pass). A server that cannot sell crates (`sellable` false: placeholder items
--     or unapproved numbers on a live server) is shown as LOADING, like A's Loading provider: no odds, no packs, no shop.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local OddsFormat = require(script.Parent:WaitForChild("OddsFormat")) :: any
local Mock = require(script.Parent:WaitForChild("XmasUiMock")) :: any -- Config only (the crate price before the first state)

local STATE_V = 1
local DAY = 86400
local RETRY_STATE = 5 -- s before the first re-ask while the state is not complete (the server allows one every 0.5 s)
local RETRY_MAX = 60 -- s: the longest gap between two re-asks

local Real = {}
Real.name = "Real"

local cache: { [string]: any }? = nil
local fire: (() -> ())? = nil
local listening = false
local askedAt = -math.huge -- os.clock() of the last "State" request
local asking = false
local retryGap = RETRY_STATE -- doubles after each re-ask, up to RETRY_MAX; back to RETRY_STATE once complete

local function crateRemote(): RemoteFunction?
	local f = ReplicatedStorage:FindFirstChild("XmasRemotes")
	local r = f and f:FindFirstChild("Crate")
	return if r and r:IsA("RemoteFunction") then r else nil
end

local function loadingState(): { [string]: any }
	return {
		loaded = false, policyKnown = false, paidAllowed = false, balance = { paid = 0, free = 0, total = 0 },
		crateSinceEpic = 0, crateSinceTool = 0, eventPhase = "closed", daysLeft = 0,
		prices = { crate = Mock.Config.Crate.price, fixed = {} },
	}
end

local function loadingInfo(): { [string]: any }
	return { loading = true, state = "A", pityLine = "LOADING", disclaimer = OddsFormat.disclaimer() }
end

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return out
end

local function take(st: any)
	if type(st) == "table" and st.v == STATE_V then
		cache = st
		local f = fire
		if f then
			task.defer(f)
		end
	end
end

local function invoke(action: string, args: { [string]: any }?): { [string]: any }
	local fn = crateRemote()
	if not fn then
		return { ok = false, err = "LOADING" }
	end
	local ok, res = pcall(fn.InvokeServer, fn, action, args)
	if not ok or type(res) ~= "table" then
		return { ok = false, err = "BUSY" }
	end
	if res.state ~= nil then
		take(res.state)
	end
	return res
end

local function balance(): { [string]: number }
	local b = cache and cache.balance
	if type(b) == "table" then
		return { paid = b.paid or 0, free = b.free or 0, total = b.total or 0 }
	end
	return { paid = 0, free = 0, total = 0 }
end

-- one "State" request in its own thread, at most every retryGap s (never two at once); the gap then doubles
local function askState()
	local now = os.clock()
	if asking or now - askedAt < retryGap then
		return
	end
	if askedAt > -math.huge then
		retryGap = math.min(retryGap * 2, RETRY_MAX)
	end
	askedAt = now
	asking = true
	task.spawn(function()
		invoke("State", nil)
		asking = false
	end)
end

-- once per provider switch (XmasUiData.use): listens to the pushes and asks for the first state
function Real.init(fireChanged: () -> ())
	fire = fireChanged
	if not listening then
		local f = ReplicatedStorage:FindFirstChild("XmasRemotes")
		local ev = f and f:FindFirstChild("CrateState")
		if ev and ev:IsA("RemoteEvent") then
			listening = true
			ev.OnClientEvent:Connect(function(kind: any, st: any)
				if kind == "State" then
					take(st)
				end
			end)
		end
	end
	askedAt = -math.huge
	retryGap = RETRY_STATE
	askState()
end

function Real.State(): { [string]: any }
	local c = cache
	if not c or c.loaded ~= true or c.policyKnown ~= true then
		askState() -- (review fix) not complete yet: asked again (throttled, with a growing gap)
	else
		retryGap = RETRY_STATE
	end
	if not c or c.sellable == false then
		return loadingState() -- (review fix) no state yet, or a server that cannot sell crates
	end
	local st = table.clone(c)
	if st.eventPhase ~= "closed" and type(st.phaseEndsAt) == "number" then
		st.daysLeft = math.max(0, math.ceil((st.phaseEndsAt - workspace:GetServerTimeNow()) / DAY))
	end
	st.balance = balance()
	return st
end

function Real.Odds(crateId: string, state: any?): ({ any }, { [string]: any })
	local st = state or Real.State()
	if not st.loaded or not st.policyKnown then
		return {}, loadingInfo()
	end
	if not st.paidAllowed then
		local info = loadingInfo()
		info.loading, info.restricted, info.pityLine = false, true, ""
		return {}, info
	end
	local o = cache and cache.odds and cache.odds[crateId]
	if type(o) ~= "table" or type(o.rows) ~= "table" or type(o.info) ~= "table" then
		local info = loadingInfo()
		info.loading, info.err, info.pityLine = false, "BADCRATE", ""
		return {}, info
	end
	local rows, info = deepCopy(o.rows), deepCopy(o.info)
	info.loading, info.restricted = false, false
	local sinceEpic = if crateId == "xmas_crate" then st.crateSinceEpic else 0
	local sinceTool = if crateId == "xmas_crate" then st.crateSinceTool else 0
	OddsFormat.decorate(rows, info, sinceEpic or 0, sinceTool or 0)
	return rows, info
end

function Real.NewConfirmToken(crateId: string?, itemKey: string?): string
	local args = if crateId ~= nil then { crate = crateId } elseif itemKey ~= nil then { item = itemKey } else nil
	if not args then
		return ""
	end
	local res = invoke("Confirm", args)
	local t = res.ok and type(res.result) == "table" and res.result.token
	return if type(t) == "string" then t else ""
end

function Real.Open(crateId: string, confirmToken: string?): { [string]: any }
	local res = invoke("Open", { crate = crateId, token = confirmToken or "" })
	local reward = if res.ok and type(res.result) == "table" then res.result.reward else nil
	return { ok = res.ok == true and reward ~= nil, err = if res.ok and reward then nil else (res.err or "BUSY"), reward = reward, balance = balance() }
end

function Real.BuyFixed(itemKey: string, confirmToken: string?): { [string]: any }
	local res = invoke("BuyFixed", { item = itemKey, token = confirmToken or "" })
	return { ok = res.ok == true, err = if res.ok then nil else (res.err or "BUSY"), balance = balance() }
end

function Real.Packs(): { any }
	if cache and cache.sellable == false then
		return {}
	end
	local list = cache and cache.packs
	if type(list) ~= "table" then
		return {}
	end
	local price = (cache and cache.prices and cache.prices.crate) or Mock.Config.Crate.price
	local rows = {}
	for _, p in list do
		table.insert(rows, {
			key = p.key, robux = p.robux, canes = p.canes, bonusPct = p.bonusPct,
			crates = OddsFormat.crates(p.canes, price), cratesText = OddsFormat.cratesText(p.canes, price),
		})
	end
	return rows
end

function Real.BuyPack(packKey: string): { [string]: any }
	local f = ReplicatedStorage:FindFirstChild("Remotes")
	local r = f and f:FindFirstChild("RobuxShop")
	if not (r and r:IsA("RemoteEvent")) or type(packKey) ~= "string" then
		return { ok = false, err = "UNAVAILABLE", balance = balance() }
	end
	r:FireServer("Buy", packKey)
	return { ok = true, pending = true, balance = balance() }
end

function Real.FixedShop(): { any }
	if cache and cache.sellable == false then
		return {}
	end
	local list = cache and cache.fixed
	return if type(list) == "table" then deepCopy(list) else {}
end

return Real
