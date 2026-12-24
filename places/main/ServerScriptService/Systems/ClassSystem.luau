--!strict
-- ClassSystem (Agent B, 2026-12-15, record B-2026-12-15-classes; vault "00 Projects/Weekend Heist/Classes - Design",
-- sections 4-7): the lobby CLASSES on the server. Roll, odds, prices and perks: Shared/Classes/ClassConfig. Remotes and
-- wiring: ServerScriptService/ClassService. Saved fields: Systems/PlayerData (ClassSlots, ClassSlot, ClassPity, ClassFree,
-- ClassStats, ClassSeen, ClassLog), changed only through PlayerData.ApplyClass.
-- User 2026-12-15: the classes UI only in the lobby; +1 SLOT (99 R$, pass "ClassSlot") keeps a second class, only the
-- selected slot is active, a spin rerolls only the selected slot; no Fast Rolls, no 2X LUCK.
--   * Request(player, action, args) -> { ok, err?, state?, result? } (RemoteFunction ReplicatedStorage.ClassRemotes
--     .ClassRequest). Actions: "State" {}, "Spin" { slot }, "Select" { slot }, "AutoStart" { stopTier, max, floor },
--     "AutoStop" {}, "Buy" { id } (restricted players), "Actor" {}. Everything is checked here; the client only shows
--     what comes back. err: NotInLobby | Busy | RateLimited | NotLoaded | Restricted | NoPass | NoGems | BadArgs | AutoRule.
--   * Pushes (RemoteEvent ClassRemotes.ClassState): ("State", State) and ("Result", Result), manual and auto spins alike.
--   * One spin is one step with no yield between the gem spend and the profile write (design section 7): in the lobby;
--     SPIN_GAP s since the last spin; no auto run (Busy); the save loaded and this server's (PlayerData.CanSpend); a gem
--     spin only when Systems/PaidRandomPolicy allows paid random items (a free spin skips it); slot 2 only with the pass,
--     and only the selected slot; the gems in the profile and in LoopState; ClassConfig.Roll with the server's Random;
--     PlayerData.ApplyClass (slot, counters, free spins, stats, seen, log), whose last step is LoopState.TrySpendGems: the
--     class changes only when the gems were taken, and the gems are taken only with the class (no refund path); the
--     save; Result + State.
--   * Free spins (earned, never sold): the first once the player has played a heist (Stats.HeistsPlayed >= 1), then one
--     a UTC day, at most FREE_BANK waiting. A manual spin uses a waiting free spin first; auto spins are always gem spins
--     and AUTO does not start while a free spin waits.
--   * AUTO: stopTier above the slot's class (1..7), max 10 / 25 / 50, a gem floor (0..1e6). Paced here (AUTO_GAP s), each
--     spin a full spin with every check. Stops on the target tier, the max, the floor, no gems, a refused spin, leaving
--     the lobby, a pad (PadName), AutoStop, leaving the game. Saves at most every AUTO_SAVE s, at once on MYTHIC or better
--     and on the stop. Never prompts a purchase. Off at every join (never saved).
--   * Restricted players (PolicyService, fail closed): no gem spin, no AUTO; their free spins work; "Buy" puts a class in
--     the selected slot at ClassConfig.CataloguePrice (not a spin: the guarantee counters do not move).
--   * "Actor": a copy of the player's avatar (Systems/IntroCast.FromPlayer: an R15 copy, else built from the avatar) as the
--     Model "ClassActor" in that player's PlayerGui only (it replaces the old one), for the client's stage.
--   * Player attributes: Class (the active class id; "" for none, while the save loads or failed, or an id this build does
--     not know) and ClassTier (0-7), set when the save loads (OnLoaded may fire twice: the same values again) and at every
--     change; ClassFreeSpins (free spins waiting, for the HUD badge). ActiveClass(player) / PerkValue(player, stat) for
--     the perk hooks.
--   * Analytics: economy sink "ClassSpin" / "ClassBuy" (Gems; an auto run logs its total once, at the stop), custom event
--     "ClassRoll" (tier, source) while the analytics budget has room; nothing for the owner's test accounts
--     (Systems/TestAccounts) or a test heist.
--   * A MYTHIC or SECRET roll is told to the rest of the lobby (LoopState.Notify, as the PRIZE WHEEL's big prizes).
--   * (B, 2026-12-15, review fixes) State never waits for PolicyService: it says policyKnown (false until the player's
--     first check has finished; the window shows LOADING, never the restricted screen, meanwhile) and every finished
--     check pushes State. Buy needs a finished check (Busy before). No spin while the player stands on a heist pad
--     (NotInLobby). Saves: a manual spin at most every MANUAL_SAVE s, the "at once" saves (MYTHIC or better, Buy, an auto
--     stop) at most every QUICK_SAVE s (DataStore's 6 s per key). An auto run cut by leaving logs its gem sink.
--   * (B, 2026-12-17, record B-2026-12-17-classes-stronger) Studio test hook: the ReplicatedStorage attribute DevClass (a
--     class id) makes every player play that class (the Class attribute and the perks), without touching the save; a
--     change applies at once. Ignored on live servers.

local AnalyticsService = game:GetService("AnalyticsService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ClassConfig = require(Shared:WaitForChild("Classes"):WaitForChild("ClassConfig"))
local ShopPrice = require(Shared:WaitForChild("ShopPrice"))
local RobuxShopConfig = require(Shared:WaitForChild("RobuxShopConfig"))
local PlaceRole = require(Shared:WaitForChild("PlaceRole"))
local Systems = script.Parent :: Instance
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local LoopState = require(Systems:WaitForChild("LoopState"))
local PaidRandomPolicy = require(Systems:WaitForChild("PaidRandomPolicy"))
local Analytics = require(Systems:WaitForChild("Analytics"))
local TestAccounts = require(Systems:WaitForChild("TestAccounts"))

local IS_STUDIO = RunService:IsStudio()
-- (B, 2026-12-17, record B-2026-12-17-update1-gate) UPDATE 1 not released (Shared/ReleaseFlags): ClassService wires
-- nothing; the perks stay 0 and no class is published even if something asks (TalentSystem, the Studio DevClass hook)
local RELEASED = (require(Shared:WaitForChild("ReleaseFlags")) :: any).Update1 == true
local SLOT_KEY = ClassConfig.SlotPassKey -- "ClassSlot"
local SPIN_GAP = 1.0 -- s between two spins of one player (manual and auto)
local AUTO_GAP = 1.25 -- s between two auto spins (the client shows a short hero pose for each)
local AUTO_MAXES: { [number]: boolean } = { [10] = true, [25] = true, [50] = true }
local FLOOR_MAX = 1e6
local AUTO_SAVE = 10 -- s: an auto run saves at most this often (at once on MYTHIC or better and on the stop)
local MANUAL_SAVE = 10 -- s: a manual spin saves at once, at most this often (a quicker one shares the next save)
local QUICK_SAVE = 6 -- s: the "at once" saves (MYTHIC or better, Buy, an auto stop) still keep DataStore's 6 s per key
local FREE_BANK = 1 -- free spins that may wait
local DAY = 86400
local MYTHIC_TIER = 6
local PASS_RECHECK = 30 -- s between two ownership checks of the +1 SLOT pass for one player
local WINDOW, WINDOW_MAX = 4, 16 -- at most WINDOW_MAX requests of one player in WINDOW s
local ANALYTICS_ROOM = 30 -- the ClassRoll event only while Systems/Analytics' budget has this much room
-- s between two requests of the same action (a spin also needs SPIN_GAP since the last spin)
local GAP: { [string]: number } = { State = 0.3, Spin = 0.25, Select = 0.3, AutoStart = 1, AutoStop = 0.2, Buy = 1, Actor = 2 }

type Run = { Slot: number, StopTier: number, Max: number, Floor: number, Done: number, Spent: number, Reason: string? }

local ClassSystem = {}

local rng = Random.new()
local ROLE = PlaceRole.Get()
local requestRemote: RemoteFunction? = nil
local pushRemote: RemoteEvent? = nil
local pushHook: ((Player, string, any) -> ())? = nil -- Edit tests only
local runs: { [Player]: Run } = {} -- the auto run going on
local lastRun: { [Player]: Run } = {} -- the last auto run, once stopped (its count and why it stopped)
local lastSpin: { [Player]: number } = {}
local lastAct: { [Player]: { [string]: number } } = {}
local recent: { [Player]: { number } } = {}
local building: { [Player]: boolean } = {} -- an "Actor" copy being built
local active: { [Player]: string } = {} -- the active class id ("" = none)
local hadPass: { [Player]: boolean } = {}
local saveAt: { [Player]: number } = {}
local saveQueued: { [Player]: boolean } = {}
local passCheckAt: { [Player]: number } = {}
local conns: { [Player]: { RBXScriptConnection } } = {}
local passPrice: number? = nil -- the +1 SLOT pass's live price, once it is on sale
local IntroCast: any = nil -- required on the first "Actor" (it makes its remotes when first required)
local started = false

local PERKS: { [string]: { [string]: number } } = {}
for _, c in ClassConfig.Classes do
	PERKS[c.Id] = table.freeze(ClassConfig.PerksFor(c.Id))
end
local BASE_ODDS = ClassConfig.OddsFor({ Mythic = 0, Secret = 0 })

-- ===== helpers =====
local function wholeIn(v: any, lo: number, hi: number): boolean
	return type(v) == "number" and v == v and v % 1 == 0 and v >= lo and v <= hi
end

local function inLobby(player: Player): boolean
	return ROLE ~= "Heist" and player:GetAttribute("InLobby") == true
end

local function hasPass(player: Player): boolean
	return ShopPrice.HasPass(player, SLOT_KEY)
end

-- a class id this build knows, else ""
local function knownId(id: any): string
	return if type(id) == "string" and ClassConfig.ById[id] ~= nil then id else ""
end

local function tierOf(id: string): number
	local c = ClassConfig.ById[id]
	return if c then c.Tier else 0
end

local function today(): number
	return os.time() // DAY
end

-- the profile while the save is this server's (Cloud / Memory), else nil
local function profileOf(player: Player): any
	if not PlayerData.CanSpend(player) then
		return nil
	end
	return PlayerData.Get(player)
end

-- the selected slot that counts: slot 2 only with the pass (without it slot 2 stays saved, locked, and slot 1 is used)
local function selectedOf(player: Player, p: any): number
	return if p.ClassSlot == 2 and hasPass(player) then 2 else 1
end

-- free spins waiting now (see the header)
local function freeOf(p: any): number
	local f = p.ClassFree
	if type(f) ~= "table" then
		return 0
	end
	if f.FirstUsed ~= true then
		local st = p.Stats
		return if type(st) == "table" and type(st.HeistsPlayed) == "number" and st.HeistsPlayed >= 1 then 1 else 0
	end
	local add = if today() > (f.LastDay or 0) then 1 else 0
	return math.clamp((f.Banked or 0) + add, 0, FREE_BANK)
end

local function push(player: Player, kind: string, data: any)
	local hook = pushHook
	if hook then
		hook(player, kind, data)
		return
	end
	local r = pushRemote
	if r and player.Parent then
		r:FireClient(player, kind, data)
	end
end

-- the player attributes and the active class (perks stay off while the save loads or failed)
local function publish(player: Player)
	local p: any = PlayerData.Get(player)
	local mode = PlayerData.Mode(player)
	local id = ""
	if p and mode ~= "Loading" and mode ~= "Error" and type(p.ClassSlots) == "table" then
		id = knownId(p.ClassSlots[selectedOf(player, p)])
	end
	local dev = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevClass") else nil
	if typeof(dev) == "string" and ClassConfig.ById[dev] then
		id = dev -- (B, 2026-12-17) Studio test hook, never saved
	end
	if not player.Parent then
		return -- (a player who left is never written back into the tables Forget cleared)
	end
	active[player] = id
	local tier = tierOf(id)
	if player:GetAttribute("Class") ~= id then
		player:SetAttribute("Class", id)
	end
	if player:GetAttribute("ClassTier") ~= tier then
		player:SetAttribute("ClassTier", tier)
	end
	local free = if p and PlayerData.CanSpend(player) then freeOf(p) else 0
	if player:GetAttribute("ClassFreeSpins") ~= free then
		player:SetAttribute("ClassFreeSpins", free)
	end
end

local function autoOf(player: Player): { [string]: any }
	local r = runs[player]
	if r then
		return { on = true, stopTier = r.StopTier, max = r.Max, floor = r.Floor, done = r.Done }
	end
	local l = lastRun[player]
	if l then
		return { on = false, stopTier = l.StopTier, max = l.Max, floor = l.Floor, done = l.Done, stop = l.Reason }
	end
	return { on = false }
end

-- State (contract item 2): what the window shows; the odds are the NEXT spin's (ClassConfig.OddsFor, the roll's weights)
-- (B, 2026-12-16, user: "fammi vedere già da Studio i gamepass nuovi") Studio only: while the +1 SLOT pass is off sale
-- on Roblox (no live price), the ReplicatedStorage attribute DevSlotPassPrice (a number) shows its BUY button in a
-- Studio test. Never on a live server. Roblox's own prompt still answers for the real pass (off sale: not for sale).
local function previewPrice(): number?
	if not IS_STUDIO then
		return nil
	end
	local v = ReplicatedStorage:GetAttribute("DevSlotPassPrice")
	return if type(v) == "number" and v > 0 then v else nil
end

local function stateOf(player: Player): { [string]: any }
	local p = profileOf(player)
	local loaded = p ~= nil
	local pity = ClassConfig.CleanState(if p then p.ClassPity else nil)
	local slots = { "", "" }
	local selected = 1
	local seen: { [string]: number } = {}
	local free = 0
	local gems = LoopState.GetGems(player)
	if p then
		slots = { knownId(p.ClassSlots[1]), knownId(p.ClassSlots[2]) }
		selected = selectedOf(player, p)
		for id, n in p.ClassSeen do
			if ClassConfig.ById[id] then
				seen[id] = n
			end
		end
		free = freeOf(p)
		gems = math.min(gems, p.Gems)
	end
	return {
		gems = math.max(0, gems), slots = slots, selected = selected, hasSlotPass = hasPass(player), slotPassPrice = passPrice or previewPrice(),
		pity = pity, odds = ClassConfig.OddsFor(pity), price = ClassConfig.SpinPrice, freeSpins = free,
		paidAllowed = PaidRandomPolicy.Allowed(player), inLobby = inLobby(player), auto = autoOf(player), seen = seen,
		loaded = loaded, policyKnown = PaidRandomPolicy.Known(player),
	}
end

local function pushState(player: Player)
	push(player, "State", stateOf(player))
end

-- a save now, or (when one started less than gap s ago) one shared save gap s after it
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

-- ===== analytics =====
local function noAnalytics(player: Player): boolean
	return TestAccounts.NoAnalytics(player.UserId) or ServerStorage:GetAttribute("WH_TestHeist") == true
end

-- leaving = the player is leaving (Forget): logged anyway, with the profile's gems as the balance when it is still there
local function logSink(player: Player, amount: number, sku: string, leaving: boolean?)
	if amount <= 0 or (not leaving and not player.Parent) or noAnalytics(player) then
		return
	end
	local balance = LoopState.GetGems(player)
	if leaving then
		local p: any = PlayerData.Get(player)
		if p and type(p.Gems) == "number" then
			balance = p.Gems
		end
	end
	balance = math.max(0, balance)
	local ok, err = pcall(function()
		AnalyticsService:LogEconomyEvent(player, Enum.AnalyticsEconomyFlowType.Sink, "Gems", amount, balance,
			Enum.AnalyticsEconomyTransactionType.Shop.Name, sku)
	end)
	if not ok then
		warn("[ClassSystem] economy event: " .. tostring(err))
	end
end

local function logRoll(player: Player, tierName: string, src: string)
	if Analytics.Room() > ANALYTICS_ROOM then
		Analytics.Custom(player, "ClassRoll", { tierName, src })
	end
end

-- a MYTHIC or SECRET roll, told to the rest of the lobby once its reveal is over (text only)
local function announce(player: Player, id: string)
	local c = ClassConfig.ById[id]
	if not c or c.Tier < MYTHIC_TIER then
		return
	end
	local article = if string.find(c.Name, "^[AEIOU]") then "an " else "a "
	local text = string.format("%s became %s%s (%s)", player.DisplayName, article, c.Name, ClassConfig.Percent(BASE_ODDS[id] or 0))
	task.delay(1.2 + c.RevealLength + 0.3, function()
		for _, p in Players:GetPlayers() do
			if p ~= player and inLobby(p) then
				LoopState.Notify(p, text, "good")
			end
		end
	end)
end

-- ===== one spin =====
-- run = the auto run this spin belongs to (nil: a manual spin). Returns nil, Result or an err string.
local function spin(player: Player, slot: number, run: Run?): (string?, { [string]: any }?)
	if not inLobby(player) or player:GetAttribute("PadName") ~= nil then
		return "NotInLobby", nil -- (on a heist pad the player is on the way out, as for AUTO)
	end
	if run == nil and runs[player] ~= nil then
		return "Busy", nil -- an auto run is on
	end
	if run ~= nil and runs[player] ~= run then
		return "AutoRule", nil
	end
	local now = os.clock()
	if now - (lastSpin[player] or -math.huge) < SPIN_GAP then
		return "RateLimited", nil
	end
	local p = profileOf(player)
	if not p or not LoopState.GetPlayer(player) then
		return "NotLoaded", nil
	end
	if slot == 2 and not hasPass(player) then
		return "NoPass", nil
	end
	if slot ~= selectedOf(player, p) then
		return "BadArgs", nil -- only the selected slot is spun
	end
	local freeNow = freeOf(p)
	local free = run == nil and freeNow > 0
	if not free and not PaidRandomPolicy.Allowed(player) then
		return if PaidRandomPolicy.Known(player) then "Restricted" else "Busy", nil -- (Busy: the first check still runs)
	end
	local cost = if free then 0 else ClassConfig.SpinPrice
	local gems = math.min(p.Gems, LoopState.GetGems(player))
	if gems < cost then
		return "NoGems", nil
	end
	if run and (run.Slot ~= slot or run.Done >= run.Max or gems - cost < run.Floor) then
		return "AutoRule", nil
	end

	-- from here nothing yields: the roll, the profile change and the gems are one step (PlayerData.SetGems records the
	-- spend at once, so the save's gem-drop guard holds)
	local prev = if type(p.ClassSlots[slot]) == "string" then p.ClassSlots[slot] else ""
	local id, pity = ClassConfig.Roll(rng, p.ClassPity)
	local isNew = (p.ClassSeen[id] or 0) == 0
	local spent = false
	local src = if free then "Free" elseif run then "Auto" else "Gems"
	local day = today()
	local at = os.time()
	local applied = PlayerData.ApplyClass(player, function(cd: any): boolean
		cd.ClassSlots[slot] = id
		cd.ClassPity = pity
		if free then
			local f = cd.ClassFree
			if f.FirstUsed then
				f.Banked = math.max(0, freeNow - 1)
			else
				f.FirstUsed = true
				f.Banked = 0
			end
			f.LastDay = day
		end
		local s = cd.ClassStats
		s.Spins += 1
		s.Gems += cost
		if free then
			s.Free += 1
		end
		cd.ClassSeen[id] = (cd.ClassSeen[id] or 0) + 1
		table.insert(cd.ClassLog, { At = at, Id = id, Slot = slot, Cost = cost, Src = src })
		-- the last step: the change is kept only when the gems were taken
		spent = cost == 0 or LoopState.TrySpendGems(player, cost)
		return spent
	end)
	if not applied then
		return if spent then "NotLoaded" else "NoGems", nil -- (spent and not applied cannot happen: nothing yields)
	end
	lastSpin[player] = now
	local c = ClassConfig.ById[id]
	local result = {
		id = id, tier = c.Tier, slot = slot, isNew = isNew, duplicate = prev == id, free = free, auto = run ~= nil,
		replaced = if prev == id then "" else knownId(prev),
	}
	publish(player)
	if c.Tier >= MYTHIC_TIER then
		save(player, QUICK_SAVE)
	else
		save(player, if run then AUTO_SAVE else MANUAL_SAVE)
	end
	if run then
		run.Spent += cost
	else
		logSink(player, cost, "ClassSpin")
	end
	logRoll(player, c.TierName, src)
	announce(player, id)
	push(player, "Result", result)
	pushState(player)
	return nil, result
end

-- ===== auto =====
local function stopRun(player: Player, run: Run, reason: string)
	if runs[player] ~= run then
		return
	end
	runs[player] = nil
	run.Reason = reason
	lastRun[player] = run
	if run.Done > 0 and player.Parent then
		save(player, QUICK_SAVE)
		logSink(player, run.Spent, "ClassSpin")
	end
	pushState(player)
end

local function autoLoop(player: Player, run: Run)
	while runs[player] == run do
		local wait = AUTO_GAP - (os.clock() - (lastSpin[player] or -math.huge))
		if wait > 0 then
			task.wait(wait)
		end
		if runs[player] ~= run then
			return
		end
		if not player.Parent then
			stopRun(player, run, "Left")
			return
		end
		if not inLobby(player) then
			stopRun(player, run, "Lobby")
			return
		end
		if player:GetAttribute("PadName") ~= nil then
			stopRun(player, run, "Pad")
			return
		end
		local p = profileOf(player)
		if p then
			local gems = math.min(p.Gems, LoopState.GetGems(player))
			if gems < ClassConfig.SpinPrice then
				stopRun(player, run, "NoGems")
				return
			elseif gems - ClassConfig.SpinPrice < run.Floor then
				stopRun(player, run, "Floor")
				return
			end
		end
		local err, result = spin(player, run.Slot, run)
		if err or not result then
			stopRun(player, run, err or "NotLoaded")
			return
		end
		run.Done += 1
		if result.tier >= run.StopTier then
			stopRun(player, run, "Target")
			return
		end
		if run.Done >= run.Max then
			stopRun(player, run, "Max")
			return
		end
	end
end

local function autoStart(player: Player, a: any): string?
	local stopTier, max, floor = a.stopTier, a.max, a.floor
	if not wholeIn(stopTier, 1, #ClassConfig.Classes) or not wholeIn(max, 1, 50) or not AUTO_MAXES[max]
		or not wholeIn(floor, 0, FLOOR_MAX)
	then
		return "BadArgs"
	end
	if not inLobby(player) then
		return "NotInLobby"
	end
	if runs[player] then
		return "Busy"
	end
	local p = profileOf(player)
	if not p or not LoopState.GetPlayer(player) then
		return "NotLoaded"
	end
	if not PaidRandomPolicy.Allowed(player) then
		return if PaidRandomPolicy.Known(player) then "Restricted" else "Busy"
	end
	local slot = selectedOf(player, p)
	if freeOf(p) > 0 or player:GetAttribute("PadName") ~= nil or stopTier <= tierOf(knownId(p.ClassSlots[slot])) then
		return "AutoRule" -- a free spin is used by hand first; the target must be above the class in the slot
	end
	local gems = math.min(p.Gems, LoopState.GetGems(player))
	if gems < ClassConfig.SpinPrice then
		return "NoGems"
	end
	if gems - ClassConfig.SpinPrice < floor then
		return "AutoRule"
	end
	local run: Run = { Slot = slot, StopTier = stopTier, Max = max, Floor = floor, Done = 0, Spent = 0, Reason = nil }
	runs[player] = run
	lastRun[player] = nil
	task.spawn(autoLoop, player, run)
	return nil
end

-- ===== the other actions =====
local function selectSlot(player: Player, slot: number): string?
	if not inLobby(player) then
		return "NotInLobby"
	end
	if runs[player] then
		return "Busy"
	end
	local p = profileOf(player)
	if not p then
		return "NotLoaded"
	end
	if slot == 2 and not hasPass(player) then
		return "NoPass"
	end
	if p.ClassSlot ~= slot then
		if not PlayerData.ApplyClass(player, function(cd: any): boolean
			cd.ClassSlot = slot
			return true
		end) then
			return "NotLoaded"
		end
		PlayerData.SaveSoon(player)
	end
	publish(player)
	return nil
end

-- the restricted players' catalogue: a chosen class into the selected slot at its fixed gem price (not a spin)
local function buy(player: Player, id: any): (string?, { [string]: any }?)
	if type(id) ~= "string" or ClassConfig.ById[id] == nil then
		return "BadArgs", nil
	end
	if not inLobby(player) then
		return "NotInLobby", nil
	end
	if runs[player] then
		return "Busy", nil
	end
	local p = profileOf(player)
	if not p or not LoopState.GetPlayer(player) then
		return "NotLoaded", nil
	end
	if not PaidRandomPolicy.Known(player) then
		return "Busy", nil -- (review fix) no answer yet: Allowed is false then for everyone, so it cannot tell who is restricted
	end
	if PaidRandomPolicy.Allowed(player) then
		return "Restricted", nil -- the catalogue is the restricted players' way; the others spin
	end
	local slot = selectedOf(player, p)
	local prev = if type(p.ClassSlots[slot]) == "string" then p.ClassSlots[slot] else ""
	if prev == id then
		return "BadArgs", nil -- already in the slot
	end
	local price = ClassConfig.CataloguePrice[id]
	local gems = math.min(p.Gems, LoopState.GetGems(player))
	if type(price) ~= "number" or price <= 0 or gems < price then
		return "NoGems", nil
	end
	-- one step, as a spin: the class is kept only when the gems were taken
	local isNew = (p.ClassSeen[id] or 0) == 0
	local at = os.time()
	local applied = PlayerData.ApplyClass(player, function(cd: any): boolean
		cd.ClassSlots[slot] = id
		cd.ClassStats.Bought += 1
		cd.ClassStats.Gems += price
		cd.ClassSeen[id] = (cd.ClassSeen[id] or 0) + 1
		table.insert(cd.ClassLog, { At = at, Id = id, Slot = slot, Cost = price, Src = "Buy" })
		return LoopState.TrySpendGems(player, price)
	end)
	if not applied then
		return "NoGems", nil
	end
	local c = ClassConfig.ById[id]
	local result = {
		id = id, tier = c.Tier, slot = slot, isNew = isNew, duplicate = false, free = false, auto = false,
		replaced = knownId(prev), bought = true,
	}
	publish(player)
	save(player, QUICK_SAVE)
	logSink(player, price, "ClassBuy")
	push(player, "Result", result)
	pushState(player)
	return nil, result
end

-- a copy of the avatar for the client's stage, in this player's PlayerGui only
local function buildActor(player: Player): string?
	if not inLobby(player) then
		return "NotInLobby"
	end
	if building[player] then
		return "Busy"
	end
	building[player] = true
	local ok, model = pcall(function(): any
		if not IntroCast then
			IntroCast = require(Systems:WaitForChild("IntroCast") :: ModuleScript)
		end
		return IntroCast.FromPlayer(player)
	end)
	building[player] = nil
	if not ok then
		warn("[ClassSystem] the avatar copy failed: " .. tostring(model))
		return "NotLoaded"
	end
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return "NotLoaded" -- the client uses a default robber
	end
	local gui = player:FindFirstChildOfClass("PlayerGui")
	if not player.Parent or not gui then
		model:Destroy()
		return "NotLoaded"
	end
	local old = gui:FindFirstChild("ClassActor")
	if old then
		old:Destroy()
	end
	model.Name = "ClassActor"
	model.Parent = gui
	return nil
end

-- the +1 SLOT pass bought on the game's page during the session: checked again when the window opens (RobuxShopService
-- checks every pass at join). Only once the pass exists (Id > 0); never in Studio (DevPasses there) or for an account in
-- new-player mode (it reads no pass ownership). (B, 2026-12-16, review) also every pass that includes or gives the slot
-- (HIGH ROLLER): a HIGH ROLLER owner whose join check failed is not shown BUY 99 for a slot they already have.
local function recheckPass(player: Player)
	local item = RobuxShopConfig.ByKey[SLOT_KEY]
	if not player.Parent or not item or not RobuxShopConfig.Owned(item) or IS_STUDIO or TestAccounts.FirstTime(player.UserId) then
		return
	end
	if hasPass(player) then
		return
	end
	local now = os.clock()
	if now - (passCheckAt[player] or -math.huge) < PASS_RECHECK then
		return
	end
	passCheckAt[player] = now
	local keys = { SLOT_KEY }
	for _, it in RobuxShopConfig.Items do
		if it.Key ~= SLOT_KEY and RobuxShopConfig.Owned(it)
			and (table.find(it.Includes or {}, SLOT_KEY) ~= nil or table.find(it.Gives or {}, SLOT_KEY) ~= nil) then
			table.insert(keys, it.Key)
		end
	end
	for _, key in keys do
		local it = RobuxShopConfig.ByKey[key]
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, it.Id)
		if not player.Parent then
			return
		end
		if ok and owns == true then
			-- the pass found and every pass it includes or gives, as RobuxShopService.applyBundles sets them after its
			-- join check (a bundle half set would sell its included passes again: shop cards and Buy read Pass_<Key>)
			player:SetAttribute("Pass_" .. key, true)
			for _, list in { it.Includes or {}, it.Gives or {} } do
				for _, k in list do
					if player:GetAttribute("Pass_" .. k) ~= true then
						player:SetAttribute("Pass_" .. k, true)
					end
				end
			end
			player:SetAttribute("Pass_" .. SLOT_KEY, true)
			return
		end
	end
end

-- the +1 SLOT pass's live price (B, 2026-12-16, review): read at start, and again while unknown (at most every
-- PRICE_RECHECK s, when a window asks for State): a server that started while the pass was still off sale on Roblox
-- sells it once it is on sale. A price found reaches the open windows (State's slotPassPrice).
local PRICE_RECHECK = 60
local priceReadAt = -math.huge
local priceReading = false
local function readPassPrice()
	local item = RobuxShopConfig.ByKey[SLOT_KEY]
	if passPrice ~= nil or priceReading or not item or not RobuxShopConfig.OnSale(item) then
		return -- known, being read, or not on sale in this build (Id 0): the window shows no price
	end
	local now = os.clock()
	if now - priceReadAt < PRICE_RECHECK then
		return
	end
	priceReadAt = now
	priceReading = true
	for try = 1, 3 do
		local ok, info = pcall(function(): any
			return MarketplaceService:GetProductInfoAsync(item.Id, Enum.InfoType.GamePass)
		end)
		if ok and type(info) == "table" and typeof(info.PriceInRobux) == "number" then
			passPrice = info.PriceInRobux
			break
		elseif ok then
			break -- read, but not for sale (yet): read again later
		end
		task.wait(try * 2)
	end
	priceReading = false
	if passPrice ~= nil then
		for _, p in Players:GetPlayers() do
			if conns[p] and p.Parent and inLobby(p) then
				pushState(p)
			end
		end
	end
end

-- the paid-random-items policy, checked again as the window opens (at most every 30 s; the first check is shared with
-- WheelService's join check). Never waited for by a request: every finished check pushes State (Init's OnResult).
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

-- rate limits: WINDOW_MAX requests in WINDOW s, and GAP[action] s between two of the same action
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

local function reply(player: Player, err: string?, result: any?): { [string]: any }
	return { ok = err == nil, err = err, result = result, state = stateOf(player) }
end

-- one checked request (args is a table here)
local function handle(player: Player, action: string, a: any): { [string]: any }
	if action == "State" then
		if inLobby(player) then
			-- the window opens: the policy and the pass are checked again (at most every 30 s each), behind the reply (a
			-- failing PolicyService read takes many seconds; the reply says policyKnown instead of guessing). A finished
			-- policy check pushes State (Init); a pass found sets Pass_ClassSlot (Added's listener pushes State).
			task.spawn(policyCheck, player)
			task.spawn(recheckPass, player)
			task.spawn(readPassPrice)
			publish(player)
		end
		return reply(player, if PlayerData.CanSpend(player) then nil else "NotLoaded")
	elseif action == "Spin" then
		if not wholeIn(a.slot, 1, 2) then
			return reply(player, "BadArgs")
		end
		local err, result = spin(player, a.slot, nil)
		return reply(player, err, result)
	elseif action == "Select" then
		if not wholeIn(a.slot, 1, 2) then
			return reply(player, "BadArgs")
		end
		return reply(player, selectSlot(player, a.slot))
	elseif action == "AutoStart" then
		local err = autoStart(player, a)
		return reply(player, err)
	elseif action == "AutoStop" then
		local run = runs[player]
		if run then
			stopRun(player, run, "Stopped")
		end
		return reply(player, nil)
	elseif action == "Buy" then
		local err, result = buy(player, a.id)
		return reply(player, err, result)
	elseif action == "Actor" then
		return reply(player, buildActor(player))
	end
	return { ok = false, err = "BadArgs" }
end

-- ===== the API =====
-- the RemoteFunction's handler: always returns a reply table, never errors to the client
function ClassSystem.Request(player: Player, action: unknown, args: unknown): { [string]: any }
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return { ok = false, err = "BadArgs" }
	end
	if type(action) ~= "string" or GAP[action] == nil or (args ~= nil and type(args) ~= "table") then
		return { ok = false, err = "BadArgs" }
	end
	if not allow(player, action) then
		return { ok = false, err = "RateLimited" }
	end
	local ok, res = pcall(handle, player, action, args or {})
	if not ok then
		warn("[ClassSystem] " .. action .. " stopped: " .. tostring(res))
		return { ok = false, err = "Busy" }
	end
	return res
end

-- PlayerData.OnLoaded's listener (it may fire twice: Error -> Cloud, a resumed teleport): the attributes are set again
-- from the profile, nothing is added
-- (B, 2026-12-17) Studio: DevClass changed -> every player's class again
if IS_STUDIO and RELEASED then
	ReplicatedStorage:GetAttributeChangedSignal("DevClass"):Connect(function()
		for _, p in Players:GetPlayers() do
			publish(p)
		end
	end)
end

function ClassSystem.Loaded(player: Player, _profile: any, _mode: string)
	if not player.Parent or not RELEASED then
		return
	end
	publish(player)
	pushState(player)
	-- (B, 2026-12-16, review) slot 2 selected but its pass not known yet: ask Roblox now on any server (the heist too),
	-- not only after RobuxShopService's join check of every pass (or never, if that check failed)
	local p: any = PlayerData.Get(player)
	if type(p) == "table" and p.ClassSlot == 2 and not hasPass(player) then
		task.spawn(recheckPass, player)
	end
end

-- the active class id ("" = none) and a perk's value (0 = none) for the perk hooks; only the selected slot counts
function ClassSystem.ActiveClass(player: Player): string
	return if RELEASED then (active[player] or "") else ""
end

function ClassSystem.PerkValue(player: Player, stat: string): number
	if not RELEASED then
		return 0
	end
	local perks = PERKS[active[player] or ""]
	return if perks then (perks[stat] or 0) else 0
end

function ClassSystem.State(player: Player): { [string]: any }
	return stateOf(player)
end

function ClassSystem.Added(player: Player)
	if conns[player] or not RELEASED then
		return
	end
	local list: { RBXScriptConnection } = {}
	table.insert(list, player:GetAttributeChangedSignal("InLobby"):Connect(function()
		local run = runs[player]
		if run and not inLobby(player) then
			stopRun(player, run, "Lobby")
		end
	end))
	table.insert(list, player:GetAttributeChangedSignal("PadName"):Connect(function()
		local run = runs[player]
		if run and player:GetAttribute("PadName") ~= nil then
			stopRun(player, run, "Pad")
		end
	end))
	-- the +1 SLOT pass (or HIGH ROLLER, DevPasses) known later than the save: the active slot may change
	table.insert(list, player.AttributeChanged:Connect(function(name: string)
		if string.sub(name, 1, 5) == "Pass_" then
			local has = hasPass(player)
			if has ~= hadPass[player] then
				hadPass[player] = has
				publish(player)
				pushState(player)
			end
		end
	end))
	conns[player] = list
	hadPass[player] = hasPass(player)
	publish(player)
end

function ClassSystem.Forget(player: Player)
	local run = runs[player]
	runs[player] = nil -- an auto run stops (the leave save writes what it did)
	if run and run.Spent > 0 then
		logSink(player, run.Spent, "ClassSpin", true) -- its gem sink, logged once as at a stop (stopRun never runs now)
	end
	lastRun[player] = nil
	for _, c in conns[player] or {} do
		c:Disconnect()
	end
	conns[player] = nil
	lastSpin[player] = nil
	lastAct[player] = nil
	recent[player] = nil
	building[player] = nil
	active[player] = nil
	hadPass[player] = nil
	saveAt[player] = nil
	saveQueued[player] = nil
	passCheckAt[player] = nil
end

-- ClassService gives the remotes; starts the free-spin clock and the +1 SLOT price read
function ClassSystem.Init(request: RemoteFunction, statePush: RemoteEvent)
	requestRemote = request
	pushRemote = statePush
	if started then
		return
	end
	started = true
	-- every finished policy check (the join check, a window's recheck) reaches the window: paidAllowed / policyKnown
	PaidRandomPolicy.OnResult(function(p: Player, _allowed: boolean)
		if conns[p] and p.Parent then
			pushState(p)
		end
	end)
	-- a free spin that comes with the UTC day: the badge attribute and an open window follow
	task.spawn(function()
		while true do
			task.wait(30)
			for _, p in Players:GetPlayers() do
				if inLobby(p) and PlayerData.CanSpend(p) then
					local before = p:GetAttribute("ClassFreeSpins")
					publish(p)
					if p:GetAttribute("ClassFreeSpins") ~= before then
						pushState(p)
					end
				end
			end
		end
	end)
	task.spawn(readPassPrice) -- read again while unknown (State, at most every PRICE_RECHECK s)
end

-- Edit tests only (execute_luau loads this source with stubs; nothing here runs in a game)
ClassSystem._Test = {
	freeOf = freeOf, wholeIn = wholeIn, stateOf = stateOf, handle = handle, allow = allow,
	setPush = function(fn: ((Player, string, any) -> ())?)
		pushHook = fn
	end,
	runs = runs, lastSpin = lastSpin,
}

return ClassSystem
