--!strict
-- TutorialSystem (Agent A, 2026-11-18/19, records A-2026-11-18-tutorial-missions, A-2026-11-18-tutorial-highlights-trail; vault note "Weekend Heist - Tutorial"): the
-- server side of the first heist's tutorial. Numbers and texts: ReplicatedStorage.Shared.TutorialConfig.
--   * Who: an account whose saved PlayerData.Tutorial is below TutorialConfig.Version, once its save has loaded (Cloud, or
--     Memory in Studio). A save that failed to load (Error) gets no tutorial: nothing could record it. (B, 2026-11-27,
--     save data v2) When PlayerData's background retry loads it later (OnLoaded fires again), the tutorial starts then:
--     at most once per join, and, for a player already in the heist, not when out, in a finished heist or on a Studio
--     test shortcut (the character is not moved to the tutorial's spawn then). A finish the save could not take (it was
--     travelling: Released) is written once the save is this server's again (TalState).
--   * Start: the player's starter bag is taken away (LoopState.StartWithoutBag), so the hands carry LoopConfig.Hands.
--   * Steps (TutorialConfig.Steps) are checked here, from the server's own state and LoopState.OnPlayerEvent: hands full,
--     a deposit, the bag bought, the pouch full, a deposit, the tutorial's upgrade (BIGGER GRAB). A step already true is passed at once, so
--     tokens from the crew's burns or an early purchase never leave a player stuck.
--   * The second burn (the full Pocket Pouch) pays TutorialConfig.FullPouchTokens (50) in all: the machine's tokens plus
--     a bonus paid second by second (user 2026-11-19), so BIGGER GRAB (50) can be bought.
--   * Published on the player: TutStep (1..n; 0 = none), TutCount / TutNeed (the bar), TutWait (the upgrade step with too
--     few tokens: "Burning" while more are coming, "Short" when none are; "" otherwise). Remotes/Tutorial: client ->
--     server "Skip"; server -> client "Done" (the banner).
--   * End: the last step, or SKIP (the Pouch for free). Either way PlayerData.SetTutorial(Version) saves it.
--   * Leaving mid-tutorial: its step waits in RejoinCache with LoopState's part (back within Economy.RejoinSeconds).
--   * Studio: no tutorial on the test shortcuts (ReplicatedStorage DevSkipMenu, a server-set MenuPlay) or with
--     DevSkipTutorial = true. DevTutorial = true always runs it, from 0 tokens, and saves nothing. DevResetTutorial = true
--     sets this account's saved tutorial back to 0 when it joins (to see it again as a new player). STUDIO_ALWAYS_TUTORIAL
--     does the same for the accounts it lists, at every Studio join (A, 2026-11-22).
-- (A, 2026-12-10, record A-2026-12-10-analytics-progression-description) the Bucket tutorial (TutorialConfig): grab by hand,
-- burn (a bonus tops the tokens up to the CASH BUCKET's price), buy the Bucket (the Pocket Pouch is given with it), fill
-- the Pouch, burn (topped up to BIGGER BUCKET if needed), buy BIGGER BUCKET, one scoop with it ("Take" event). The bag
-- is no longer bought in the tutorial. Old version: ServerStorage/Backups/Progression_2026-12-10/TutorialSystem_before.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TutorialConfig = require(ReplicatedStorage.Shared.TutorialConfig)
-- (B, 2026-12-17, Christmas update, record B-2026-12-17-xmas-m1-foundations) the tutorial is the casino's (its targets are
-- casino places): never in a Christmas mode; it waits for the player's next casino heist
local ModeConfig = require(ReplicatedStorage.Shared.Christmas.ModeConfig)
local MapRoot = require(ReplicatedStorage.Shared.MapRoot)
local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local Economy = require(ReplicatedStorage.Shared.Economy)
local LoopState = require(script.Parent.LoopState)
local PlayerData = require(script.Parent.PlayerData)
local RejoinCache = require(script.Parent.RejoinCache)
local ToolConfig = require(ReplicatedStorage.Shared.Tools.ToolConfig)
local ShopPrice = require(ReplicatedStorage.Shared:WaitForChild("ShopPrice")) -- the VIP price, as ToolSystem charges it

local TutorialSystem = {}

local IS_STUDIO = RunService:IsStudio()
local STEPS = TutorialConfig.Steps
local LAST = #STEPS

type State = { Step: number, Burned1: boolean, Burned2: boolean, BigGrab: boolean, Forced: boolean }
local states: { [Player]: State } = {}
local remote: RemoteEvent? = nil
local lastSkip: { [Player]: number } = {}
local pending: { [Player]: number } = {} -- the second burn's bonus tokens still to pay
local coming: { [Player]: number } = {} -- when tokens were last seen on their way (a burn, the bonus)
local COMING_GRACE = 2.5 -- s after that before the upgrade step calls the tokens "Short"
-- (B, 2026-11-27, save data v2) PlayerData.OnLoaded can fire more than once in one join (a failed load that works later;
-- a save taken back after a failed teleport): a tutorial started here never starts again in this join
local begun: { [Player]: boolean } = {}
local unsaved: { [Player]: boolean } = {} -- finished while the save was not this server's to write

local function dev(name: string): boolean
	return IS_STUDIO and ReplicatedStorage:GetAttribute(name) == true
end
-- Studio only (user 2026-11-22: "make it so i have the tutorial everytime"): these accounts get DevResetTutorial at
-- every join, so their playtests always start with the tutorial; the rest of their save works as usual.
-- (A, 2026-12-07, record A-2026-12-07-fix-list-2; user: "assicurati che il player quando rientra e uguale a come e
-- uscito ... ti ho detto tempo fa di farci sempre fare il tutorial") off: a Studio Play keeps the test save's tutorial
-- state. ReplicatedStorage DevResetTutorial = true still shows it once.
-- (A, 2026-12-10, record A-2026-12-10-tutorial-every-entry; user: "puoi attivare che devo fare il tutorial ogni volta che
-- entro?", to test the Bucket tutorial) on again for pep_penicoletti. Comment the id out to keep the tutorial state again.
local STUDIO_ALWAYS_TUTORIAL: { [number]: boolean } = {
	[3589758511] = true, -- pep_penicoletti
}
-- the Studio test shortcuts that also skip the intro (IntroCast)
local function testShortcut(player: Player): boolean
	return IS_STUDIO and (ReplicatedStorage:GetAttribute("DevSkipMenu") == true or player:GetAttribute("MenuPlay") == true)
end

-- (B, 2026-11-27, save data v2) the heist is over: GAME OVER (EventState) or the win (the LoopState folder's Completed)
local function heistOver(): boolean
	local ev = ReplicatedStorage:FindFirstChild("EventState")
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	return (ev ~= nil and ev:GetAttribute("GameOver") == true) or (loop ~= nil and loop:GetAttribute("Completed") == true)
end

local function bagDef(): any
	for _, def in LoopConfig.Bags do
		if def.Id == TutorialConfig.Bag then
			return def
		end
	end
	return LoopConfig.Bags[1]
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2: no
-- more bags. The Pouch still comes with the Bucket, as the BagId marker (LoopState: "" = the empty hands), but what is
-- carried is the Bucket's CAPACITY (442 at level 1), far more than the Pouch's 53. So the Fill mission counts to the old
-- Pouch's size (its first capacity, the Hand's CAPACITY level 1) instead of "full", and Burn2 shows that load (it still
-- passes on the deposit, which burns all that was filled); the "your first bag" notices go. Off: as before.
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
local function fillNeed(player: Player): number
	local cap = LoopState.GetBagCapacity(player)
	local caps = bagDef().Capacity
	local pouch = if type(caps) == "table" and typeof(caps[1]) == "number" then caps[1] else cap
	return math.min(cap, pouch)
end

-- (2026-12-10) the tutorial's tool (the Cash Bucket): owned (ToolSystem's ToolsOwned, "Id" or "Id:n"), and its price for
-- this player (crew factor, difficulty and VIP, as ToolSystem charges it)
local function ownsTool(player: Player): boolean
	local list = player:GetAttribute("ToolsOwned")
	if typeof(list) ~= "string" then
		return false
	end
	for _, entry in list:split(",") do
		if (entry:split(":")[1] or ""):match("^%s*(.-)%s*$") == TutorialConfig.Tool then
			return true
		end
	end
	return false
end
local function toolPrice(player: Player): number
	local def = ToolConfig.ById[TutorialConfig.Tool]
	return if def then ShopPrice.For(player, def.Cost) else 0
end

-- an upgrade of a tool the player does not carry cannot be bought (one tool is carried since 2026-11-19, and the
-- tutorial's upgrade is the Hand's): it counts as done, so nobody is stuck on it
local function applies(player: Player, id: string): boolean
	local _, tool = LoopState.FindUpgrade(id)
	return tool == nil or tool == LoopState.GetTool(player)
end

local function upgradesDone(player: Player): number
	local n = 0
	for _, id in TutorialConfig.Upgrades do
		if LoopState.GetUpgradeLevel(player, id) >= 2 or not applies(player, id) then
			n += 1
		end
	end
	return n
end

-- the tutorial's next upgrade still to buy and its price (nil: all bought)
local function nextUpgrade(player: Player): (string?, number)
	for _, id in TutorialConfig.Upgrades do
		local level = LoopState.GetUpgradeLevel(player, id)
		if level < 2 and applies(player, id) then
			local def = LoopState.FindUpgrade(id)
			local nextLevel = if def then def.Levels[level + 1] else nil
			return id, if nextLevel then nextLevel.Cost else 0
		end
	end
	return nil, 0
end

-- is anything still burning (its tokens are on their way to everybody)?
local function machinesBurning(): boolean
	local casino = workspace:FindFirstChild("Casino")
	local machines = casino and casino:FindFirstChild("BurnMachines")
	if machines then
		for _, m in machines:GetChildren() do
			local left = m:GetAttribute("ItemsLeft")
			if typeof(left) == "number" and left > 0 then
				return true
			end
		end
	end
	return false
end

-- the upgrade step with too few tokens: "Burning" while more are coming (a burn, the bonus), "Short" when nothing is
-- (the client then leads back to the cash); "" when the upgrade can be bought
local function waitState(player: Player, tokens: number, cost: number): string
	if tokens >= cost then
		return ""
	end
	local now = os.clock()
	if (pending[player] or 0) > 0 or machinesBurning() then
		coming[player] = now
	end
	return if now - (coming[player] or -math.huge) < COMING_GRACE then "Burning" else "Short"
end

-- the second burn (the full Pocket Pouch) pays TutorialConfig.FullPouchTokens in all (user 2026-11-19: "the items
-- should sell for 50", BIGGER GRAB's price): the machine's normal tokens plus this bonus, a part every second for as
-- long as the burn lasts. With dearer crew prices it grows so that the tutorial's upgrade can still be bought.
-- (2026-12-10) the same bonus on the first burn too: `want` = the tokens the player must have once the burn is paid (the
-- Bucket's price after the first burn; the tutorial upgrade's after the second, at least FullPouchTokens from that burn)
local function payBonus(player: Player, items: number, money: number, want: number, floor: number)
	local data = LoopState.GetPlayer(player)
	if not data then
		return
	end
	local normal = math.floor(money / LoopConfig.MoneyPerToken * LoopState.GetStat(player, "TokenBonus", 1))
	local bonus = math.max(floor, want - data.Tokens) - normal
	if bonus <= 0 then
		return
	end
	pending[player] = (pending[player] or 0) + bonus
	-- (A, 2026-11-22) the tutorial's burns are TutorialConfig.BurnSpeed times faster (MachineSystem): the bonus follows
	local seconds = math.max(1, math.floor(Economy.BurnSeconds(items, LoopState.GetStat(player, "BurnSpeed", 1) * (TutorialConfig.BurnSpeed or 1)) + 0.5))
	task.spawn(function()
		local paid = 0
		for i = 1, seconds do
			task.wait(1)
			if not player.Parent then
				return
			end
			local due = math.floor(bonus * i / seconds + 0.5) - paid
			if due > 0 then
				paid += due
				pending[player] = math.max(0, (pending[player] or 0) - due)
				LoopState.AddCurrency(player, due, 0)
			end
		end
	end)
end

-- is the step `i` already true?
local function passed(player: Player, st: State, i: number): boolean
	local data = LoopState.GetPlayer(player)
	if not data then
		return false
	end
	local hasBag = data.BagId ~= ""
	local full = data.Space >= LoopState.GetBagCapacity(player)
	local owned = ownsTool(player)
	local id = STEPS[i] and STEPS[i].Id
	if id == "Grab" then
		return hasBag or owned or st.Burned1 or full
	elseif id == "Burn" then
		return hasBag or owned or st.Burned1
	elseif id == "Bucket" then
		return owned
	elseif id == "Bag" then
		return hasBag
	elseif id == "Fill" then
		if RACK_V2 then -- (B, 2026-12-18) the old Pouch's load, not a full Bucket (fillNeed)
			return (hasBag and data.Space >= fillNeed(player)) or st.Burned2
		end
		return (hasBag and full) or st.Burned2
	elseif id == "Burn2" then
		return st.Burned2
	elseif id == "Upgrade" then
		return upgradesDone(player) >= #TutorialConfig.Upgrades
	elseif id == "BigGrab" then
		return st.BigGrab or full -- a full bag can take no scoop: passed, never a dead end
	end
	return true
end

local function publish(player: Player, st: State?)
	local step = if st then st.Step else 0
	local count, need = 0, 0
	local wait = ""
	local data = LoopState.GetPlayer(player)
	local def = STEPS[step]
	if def and data then
		if def.Count == "Space" or def.Count == "Carry" then
			count, need = data.Space, LoopState.GetBagCapacity(player)
			if RACK_V2 and (def.Id == "Fill" or def.Id == "Burn2") then -- (B, 2026-12-18) the Pouch's load (fillNeed)
				need = fillNeed(player)
				count = math.min(count, need)
			end
		elseif def.Count == "Tokens" then
			count, need = data.Tokens, if def.Id == "Bucket" then toolPrice(player) else bagDef().Cost
		elseif def.Count == "Scoops" then
			count, need = if st and st.BigGrab then 1 else 0, 1
		elseif def.Count == "Upgrades" then
			-- the bar counts the tokens toward the upgrade's price
			local _, cost = nextUpgrade(player)
			count, need = math.min(data.Tokens, cost), cost
			wait = waitState(player, data.Tokens, cost)
		end
	end
	if player:GetAttribute("TutStep") ~= step then
		player:SetAttribute("TutStep", step)
	end
	if player:GetAttribute("TutCount") ~= count then
		player:SetAttribute("TutCount", count)
	end
	if player:GetAttribute("TutNeed") ~= need then
		player:SetAttribute("TutNeed", need)
	end
	if player:GetAttribute("TutWait") ~= wait then
		player:SetAttribute("TutWait", wait)
	end
end

local function finish(player: Player, st: State, completed: boolean)
	if states[player] ~= st then
		return
	end
	states[player] = nil
	publish(player, nil)
	if not st.Forced then
		PlayerData.SetTutorial(player, TutorialConfig.Version)
		if not PlayerData.CanSpend(player) then
			unsaved[player] = true -- (B, 2026-11-27, save data v2) refused now (the save travels): written when it is back
		end
	end
	local r = remote
	if completed and r then
		r:FireClient(player, "Done")
	end
end

-- moves on over every step that is already true
local function advance(player: Player)
	local st = states[player]
	if not st then
		return
	end
	-- (2026-12-10, user: "viene data la borsa predefinita al player appena compra il bucket") the Pouch comes with the Bucket
	local data = LoopState.GetPlayer(player)
	if data and data.BagId == "" and ownsTool(player) then
		LoopState.GrantBag(player, TutorialConfig.Bag)
		if not RACK_V2 then -- (B, 2026-12-18) RackV2: the Pouch is only the marker now, no bag to announce
			LoopState.Notify(player, "+ " .. string.upper(bagDef().Name) .. ": your first bag!", "good")
		end
	end
	while st.Step <= LAST and passed(player, st, st.Step) do
		st.Step += 1
	end
	if st.Step > LAST then
		finish(player, st, true)
		return
	end
	publish(player, st)
end

local function begin(player: Player, profile: any, mode: string)
	if ModeConfig.Enabled then -- (B, 2026-12-17) CHRISTMAS: see the require above
		if not MapRoot.Id() then
			task.spawn(function()
				MapRoot.Await()
				begin(player, profile, mode)
			end)
			return
		end
		if not ModeConfig.Current().Tutorial then
			return
		end
	end
	if not TutorialConfig.Enabled or dev("DevSkipTutorial") or states[player] or not player.Parent then
		return
	end
	if begun[player] then
		return -- (B, 2026-11-27, save data v2) a later OnLoaded of this join: the tutorial already ran here
	end
	-- (B, 2026-11-27) the reset writes only to the Studio test store (or Memory), never to WH_Player_v1
	if (dev("DevResetTutorial") or (IS_STUDIO and STUDIO_ALWAYS_TUTORIAL[player.UserId]))
		and ((mode == "Cloud" and PlayerData.UsingStudioStore) or mode == "Memory") then
		PlayerData.SetTutorial(player, 0)
		if type(profile) == "table" then
			profile.Tutorial = 0
		end
	end
	local forced = dev("DevTutorial")
	if not forced then
		if mode ~= "Cloud" and mode ~= "Memory" then
			return -- (B, 2026-11-27, save data v2) Error: OnLoaded fires again when the background retry loads the save
		end
		local done = if type(profile) == "table" and type(profile.Tutorial) == "number" then profile.Tutorial else 0
		if done >= TutorialConfig.Version then
			return
		end
	end
	-- (B, 2026-11-27, save data v2) a late load, the player already in the heist: not when out, in a heist that is over,
	-- or on a Studio test shortcut (watchStart's check ran before the tutorial existed)
	if player:GetAttribute("InGame") == true
		and (player:GetAttribute("Eliminated") == true or heistOver() or (not forced and testShortcut(player)))
	then
		return
	end
	local st: State = { Step = 1, Burned1 = false, Burned2 = false, BigGrab = false, Forced = forced }
	local cached = RejoinCache.Take(player.UserId, "Tutorial")
	if type(cached) == "table" and type(cached.Step) == "number" then
		-- back within RejoinSeconds: LoopState gave the bag state back, the step goes on from here
		st.Step = math.clamp(math.floor(cached.Step), 1, LAST)
		st.Burned1 = cached.Burned1 == true
		st.Burned2 = cached.Burned2 == true
		st.BigGrab = cached.BigGrab == true
	else
		-- the starter bag goes (if the player already played with it, the steps it covers are passed at once)
		LoopState.StartWithoutBag(player)
		if forced then
			LoopState.DevSetTokens(player, 0)
		end
	end
	states[player] = st
	begun[player] = true
	advance(player)
end

local function skip(player: Player)
	local st = states[player]
	if not st then
		return
	end
	LoopState.GrantBag(player, TutorialConfig.Bag)
	finish(player, st, false)
	-- (B, 2026-12-18) RackV2: no bag to name
	LoopState.Notify(player, if RACK_V2 then "Tutorial skipped" else "Tutorial skipped: your " .. bagDef().Name .. " is ready")
end

local function onEvent(player: Player, kind: string, a: any, b: any)
	local st = states[player]
	if not st then
		return
	end
	if kind == "Deposit" and typeof(a) == "number" and a > 0 then
		local id = STEPS[st.Step] and STEPS[st.Step].Id
		if id == "Burn" then
			st.Burned1 = true
			if not ownsTool(player) then -- (2026-12-10) topped up to the Bucket's price
				payBonus(player, a, if typeof(b) == "number" then b else 0, toolPrice(player), 0)
			end
		elseif id == "Burn2" then
			st.Burned2 = true
			local _, cost = nextUpgrade(player)
			payBonus(player, a, if typeof(b) == "number" then b else 0, cost, TutorialConfig.FullPouchTokens or 0)
		end
	elseif kind == "Take" and STEPS[st.Step] and STEPS[st.Step].Id == "BigGrab" then
		st.BigGrab = true -- (2026-12-10) a scoop with BIGGER BUCKET
	end
	advance(player)
end

-- (Agent A, 2026-11-22, user: "the player should spawn in front of the furnace facing the pile of cash") the first
-- mission starts at TutorialConfig.Spawn, facing the pile, once per tutorial; new players arriving together side by side
local spawned: { [Player]: boolean } = {}
local SPAWN_SLOTS = { 0, -1, 1, -2, 2 }
local function placeAtSpawn(player: Player)
	local cfg = TutorialConfig.Spawn
	local character = player.Character
	if not (cfg and character and character.PrimaryPart) then
		return
	end
	local others = 0
	for other in spawned do
		if other ~= player and other.Parent then
			others += 1
		end
	end
	local slot = SPAWN_SLOTS[others % #SPAWN_SLOTS + 1]
	local at = cfg.At + Vector3.new(slot * cfg.Spread, 0, 0)
	character:PivotTo(CFrame.lookAt(at, Vector3.new(cfg.Look.X + slot * cfg.Spread, at.Y, cfg.Look.Z)))
end

-- the start in the game (after the intro): a Studio test shortcut gets the starter bag back and no tutorial
local function watchStart(player: Player)
	local function check()
		if player:GetAttribute("InGame") ~= true then
			return
		end
		local st = states[player]
		if st and not st.Forced and testShortcut(player) then
			LoopState.GrantBag(player, TutorialConfig.Bag)
			states[player] = nil
			publish(player, nil)
		end
		st = states[player]
		if st and st.Step == 1 and not spawned[player] then
			spawned[player] = true
			placeAtSpawn(player)
		end
	end
	player:GetAttributeChangedSignal("InGame"):Connect(check)
	check()
	-- (B, 2026-11-27, save data v2) a finish the save could not take is written once the save is this server's again
	player:GetAttributeChangedSignal("TalState"):Connect(function()
		if unsaved[player] and PlayerData.CanSpend(player) then
			unsaved[player] = nil
			PlayerData.SetTutorial(player, TutorialConfig.Version)
		end
	end)
end

-- (Agent A, 2026-11-22, user: "force the player to buy the items and upgrades that it requires you to buy"; answer: only the
-- required item) while the tutorial runs, tokens buy only the current step's item: the Pouch in the Bag step, the
-- tutorial's upgrade in the Upgrade step. Everything else gets TutorialConfig.Locked. Robux and gems are not touched.
local function purchaseGate(player: Player, what: string, id: string): string?
	local st = states[player]
	if not st then
		return nil
	end
	local stepId = STEPS[st.Step] and STEPS[st.Step].Id
	if stepId == "Bucket" then -- (2026-12-10)
		if what == "Tool" and id == TutorialConfig.Tool then
			return nil
		end
		local def = ToolConfig.ById[TutorialConfig.Tool]
		return string.format(TutorialConfig.Locked.Tool, if def then def.Name else TutorialConfig.Tool)
	elseif stepId == "Bag" then
		if what == "Bag" and id == TutorialConfig.Bag then
			return nil
		end
		return string.format(TutorialConfig.Locked.Bag, string.upper(bagDef().Name))
	elseif stepId == "Upgrade" then
		local want = nextUpgrade(player)
		if want == nil or (what == "Upgrade" and id == want) then
			return nil
		end
		local def = LoopState.FindUpgrade(want)
		return string.format(TutorialConfig.Locked.Upgrade, string.upper(if def then def.Name else want))
	end
	return TutorialConfig.Locked.Other
end

function TutorialSystem.Start(tutorialRemote: RemoteEvent)
	remote = tutorialRemote
	LoopState.SetPurchaseGate(purchaseGate)
	LoopState.OnPlayerEvent(onEvent)
	PlayerData.OnLoaded(function(player, profile, mode)
		begin(player, profile, mode)
	end)
	Players.PlayerAdded:Connect(watchStart)
	-- (2026-12-10) the Bucket bought: the Pouch and the next mission at once (not at the next 0.25 s check)
	local function watchTools(p: Player)
		p:GetAttributeChangedSignal("ToolsOwned"):Connect(function()
			advance(p)
		end)
	end
	Players.PlayerAdded:Connect(watchTools)
	for _, p in Players:GetPlayers() do
		watchTools(p)
	end
	for _, p in Players:GetPlayers() do
		watchStart(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		local st = states[player]
		if st then
			RejoinCache.Put(player.UserId, "Tutorial", { Step = st.Step, Burned1 = st.Burned1, Burned2 = st.Burned2, BigGrab = st.BigGrab })
		end
		states[player] = nil
		lastSkip[player] = nil
		pending[player] = nil
		spawned[player] = nil
		coming[player] = nil
		begun[player] = nil
		unsaved[player] = nil
	end)
	tutorialRemote.OnServerEvent:Connect(function(player: Player, what: unknown)
		if what ~= "Skip" then
			return
		end
		local now = os.clock()
		if now - (lastSkip[player] or 0) < 1 then
			return
		end
		lastSkip[player] = now
		skip(player)
	end)
	-- the bar's numbers (tokens from a burn, a crew mate's burn, a price change) and anything not seen as an event
	task.spawn(function()
		while true do
			task.wait(0.25)
			for player in states do
				advance(player)
			end
		end
	end)
end

-- is this player in the tutorial now (other systems may ask)
function TutorialSystem.IsActive(player: Player): boolean
	return states[player] ~= nil
end

-- (A, 2026-11-28, record A-2026-11-28-test-heist) the same as the player's SKIP (the test heist skips it for its testers)
function TutorialSystem.Skip(player: Player)
	skip(player)
end

return TutorialSystem
