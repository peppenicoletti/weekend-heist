--!strict
-- FunnelService (Agent A, 2026-11-28, records A-2026-11-28-analytics-funnels and A-2026-11-28-detailed-funnels-light-first;
-- user: "Sì, aggiungili", then "puoi rendere i funnel molto piu specifici, aggiungilo per ogni tool acquisito, e per ogni
-- singolo passo da quando entri in lobby"; vault note "Weekend Heist - Analytics"): every funnel of the game. It only listens
-- to the game (no game system calls it) and logs through Systems/Analytics. The moments only a client sees come from
-- StarterPlayerScripts/FunnelClient through Remotes/Funnel and are checked here.
--   * Onboarding (LogOnboardingFunnelStepEvent: once per user for life; 24 steps in the order a new player meets them):
--       lobby: 1 Joined, 2 Loaded (client: the game finished loading), 3 LobbyReached (client: the lobby HUD is on and the
--       camera follows the character; InLobby checked here), 4 FirstMove (8 studs walked after LobbyReached), 5 EnteredPad
--       (PadName), 6 ChooseShown (client: the pad leader's choice window opened; PadName checked), 7 CrewChosen (a SetSize
--       from someone on the pad, then its countdown runs: logged for everyone on that pad), 8 Countdown (the pad's EndsAt);
--       match: 9 Departed (arriving on a match server; in Studio and the lobby's fallback heist: InLobby true -> false),
--       10 StoryIntro (the crew's IntroScenes scene starts: StartAt), 11 IntroDone (InGame), 12-17 the tutorial (TutStep
--       moving on: TutGrab, TutBurn, TutBucket (TutBag before 2026-12-10), TutFill, TutBurn2, TutorialDone = its last
--       mission, or SKIP), 18-24 the tools in the order they must be bought (TOOLS); 18 waits for TutorialDone.
--   * Lobby_v1 (LogFunnelStepEvent; every visit to a lobby server, returning players too; a session id per join):
--       1 Joined, 2 Loaded, 3 LobbyReached, 4 EnteredPad, 5 CrewChosen, 6 Countdown.
--   * Match_v1 (one session id per player and match, kept over a rejoin): 1 Started (InGame), 2 Vault25, 3 Vault50,
--       4 Vault75 (money burned: the LoopState folder's Burned / Total), 5 Won (LoopState.OnCompleted).
--       Fields: difficulty (Normal, Hard, Impossible), crew size (1-4), map.
--   * Tools_v1 (the match's session id): 1 Started, 2-8 the tools in buy order. Fields: difficulty, crew size, and AtStart
--       (owned when the match started or in its first AT_START s: the VIP gift, a rejoin) or Bought.
--   * Match_v2 (A, 2026-12-13, record A-2026-12-13-play-stats-ideal-match; the match's session id): how long a player stays
--       in the heist: 1 Started, then Min1, Min2, Min3, Min5, Min7, Min10, Min15, Min20, Min30, Min45 (minutes since
--       Started, while InGame; none after the victory or the game over). Fields as Match_v1. Match_v1 goes on as before.
--       The per-player action counts are in ServerScriptService/PlayStatsService.
--   * Custom events: TutorialSkipped (the open step), Minute10 (10 min in this server), MatchEventSurvived (the first bad
--       event won while in: event id, difficulty, crew), MatchGameOver (the last vault mark 0/25/50/75, difficulty, crew).
--     The first bad event, Minute10 and the vault marks come in any order, so they are not steps (Roblox counts a skipped
--     step as done).
--   * Renaming or reordering a step needs a new funnel name (Match_v2, Tools_v2, Lobby_v2). The onboarding funnel has no
--     name: change its steps only before the release. The step lists below are fixed on purpose (not read from
--     TutorialConfig / ToolConfig), so a config change can't reorder a live funnel; a mismatch is warned at start.
--   * Studio: Roblox sends nothing; the ReplicatedStorage attribute DevAnalyticsLog = true prints every call.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local Analytics = require(Systems:WaitForChild("Analytics"))
local LoopState = require(Systems:WaitForChild("LoopState")) :: any
local LifeSystem = require(Systems:WaitForChild("LifeSystem")) :: any
local EventSystem = require(Systems:WaitForChild("EventSystem")) :: any
local DifficultySystem = require(Systems:WaitForChild("DifficultySystem")) :: any
local Shared = ReplicatedStorage:WaitForChild("Shared")
local TutorialConfig = require(Shared:WaitForChild("TutorialConfig")) :: any
local EventConfig = require(Shared:WaitForChild("Events"):WaitForChild("EventConfig")) :: any
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
local ModeConfig = require(Shared:WaitForChild("Christmas"):WaitForChild("ModeConfig")) :: any -- (B, 2026-12-17)

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)

-- ===== step lists =====
-- (A, 2026-12-10, record A-2026-12-10-analytics-progression-description) the Bucket tutorial has 7 missions; the onboarding
-- funnel keeps its 6 tutorial slots so the tool steps keep their numbers: 14 is the Bucket bought (was TutBag, the Pouch),
-- and missions 6-7 (BIGGER BUCKET, one scoop) both end in TutorialDone. Data before 2026-12-10: 14 = the Pouch bought.
local TUT_STEPS = { "TutGrab", "TutBurn", "TutBucket", "TutFill", "TutBurn2", "TutorialDone" } -- TutorialConfig.Steps 1-5, then the end
local TUT_CONFIG_STEPS = 7
local TOOLS = { "CashBucket", "LuckyDie", "BillRake", "BandMagnet", "IndustrialVacuum", "DominoChip", "JackpotGauntlet" }
local ONBOARDING = {
	"Joined", "Loaded", "LobbyReached", "FirstMove", "EnteredPad", "ChooseShown", "CrewChosen", "Countdown",
	"Departed", "StoryIntro", "IntroDone",
}
for _, name in TUT_STEPS do
	table.insert(ONBOARDING, name)
end
for _, id in TOOLS do
	table.insert(ONBOARDING, id)
end
local ONB: { [string]: number } = {}
for i, name in ONBOARDING do
	ONB[name] = i
end
local LOBBY: { [string]: number } = { Joined = 1, Loaded = 2, LobbyReached = 3, EnteredPad = 4, CrewChosen = 5, Countdown = 6 }
local MINUTE10 = 600 -- s in this server
local FIRST_MOVE = 8 -- studs walked after the lobby shows
local AT_START = 10 -- s after Started: a tool owned by then was not bought in this match
local CLIENT_BUDGET = 12 -- messages per player and server (FunnelClient sends each of its three steps once)

-- the fixed lists still match the game's config (a warning only: the funnels keep their order)
do
	if #TutorialConfig.Steps ~= TUT_CONFIG_STEPS then
		warn("[FunnelService] TutorialConfig has " .. #TutorialConfig.Steps .. " steps, the onboarding funnel expects " .. TUT_CONFIG_STEPS)
	end
	for i, id in TOOLS do
		local def = ToolConfig.ByNumber[i + 1]
		if not def or def.Id ~= id then
			warn("[FunnelService] tool " .. (i + 1) .. " is " .. tostring(def and def.Id) .. ", the funnels expect " .. id)
		end
	end
end

local function isMatchServer(): boolean
	return ReplicatedStorage:GetAttribute("ServerKind") == "Match"
end

local function onboard(p: Player, name: string)
	local n = ONB[name]
	if n then
		Analytics.Onboarding(p, n, name)
	end
end

local visits: { [Player]: string } = {} -- Lobby_v1 session per join (lobby servers)
local function lobbyStep(p: Player, name: string)
	local id, n = visits[p], LOBBY[name]
	if id and n then
		Analytics.Funnel(p, "Lobby_v1", id, n, name)
	end
end
local function both(p: Player, name: string)
	onboard(p, name)
	lobbyStep(p, name)
end

-- ===== match and tools funnels =====
local MARKS = { { 25, 2, "Vault25" }, { 50, 3, "Vault50" }, { 75, 4, "Vault75" } }
local sessions: { [number]: string } = {} -- UserId -> session id (one match per server; a rejoin keeps it)
local startedAt: { [number]: number } = {}
local survived: { [number]: boolean } = {} -- UserId -> its first bad event is logged
local reached = 0 -- the last vault mark passed (0, 25, 50, 75, 100)
-- (A, 2026-12-13, record A-2026-12-13-play-stats-ideal-match) Match_v2: minutes in the heist (steps 2-11)
local V2_MINUTES = { 1, 2, 3, 5, 7, 10, 15, 20, 30, 45 }
local v2Next: { [number]: number } = {} -- UserId -> index in V2_MINUTES of its next step
local matchOver = false -- the victory or the game over: no more Match_v2 steps

local function crewSize(): string
	local n = LoopState.GetCrew()
	if typeof(n) ~= "number" or n <= 0 then
		n = 0
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("InGame") == true then
				n += 1
			end
		end
	end
	return tostring(math.clamp(n, 1, 4))
end

local function fields(): { string }
	local map = ReplicatedStorage:GetAttribute("HeistMap")
	return { tostring(DifficultySystem.Current().Id), crewSize(), if typeof(map) == "string" then map else "Casino" }
end

local function inMatch(p: Player): boolean
	return p.Parent ~= nil and sessions[p.UserId] ~= nil
end

local function step(p: Player, n: number, name: string)
	local id = sessions[p.UserId]
	if id then
		Analytics.Funnel(p, "Match_v1", id, n, name, fields())
	end
end

local function owned(p: Player): { [string]: boolean }
	local set: { [string]: boolean } = {}
	local list = p:GetAttribute("ToolsOwned")
	if typeof(list) == "string" then
		for _, entry in list:split(",") do
			local name = (entry:split(":")[1] or ""):match("^%s*(.-)%s*$") -- "BillRake" or "BillRake:2"
			if name and name ~= "" then
				set[name] = true
			end
		end
	end
	return set
end

-- (2026-12-10) the Bucket is bought inside the tutorial now: its onboarding step waits for the tutorial's end (Roblox
-- counts the steps before a logged one as done, so logging it early would count the rest of the tutorial as done)
local function inTutorial(p: Player): boolean
	local s = p:GetAttribute("TutStep")
	return typeof(s) == "number" and s > 0
end
-- (A, 2026-12-11, record A-2026-12-11-maxtool-unlimited-bag-funnels) a rejoin gets its tools back at once (ToolSystem),
-- but the tutorial (TutStep) starts only once the save has loaded (TutorialSystem: PlayerData.OnLoaded): until the save
-- state (TalState) is known the onboarding tool steps wait too, and watch() checks again after it changes. On purpose
-- also in Error (the save did not load, so no tutorial runs and it is unknown whether this is a new player): the steps
-- come after a later load in the same visit or on a return visit, so steps 12-17 are not counted as done for a tutorial
-- the player never had.
local function tutorialUnknown(p: Player): boolean
	local mode = p:GetAttribute("TalState")
	return mode == nil or mode == "Loading" or mode == "Error"
end
local function checkTools(p: Player)
	local have = owned(p)
	local id = sessions[p.UserId]
	local f = if id then fields() else nil
	local how = if os.clock() - (startedAt[p.UserId] or 0) <= AT_START then "AtStart" else "Bought"
	local tut = inTutorial(p) or tutorialUnknown(p)
	for i, tool in TOOLS do
		if have[tool] then
			if not tut then
				onboard(p, tool)
			end
			if id and f then
				Analytics.Funnel(p, "Tools_v1", id, i + 1, tool, { f[1], f[2], how })
			end
		end
	end
end

local function started(p: Player)
	if sessions[p.UserId] then
		return -- a rejoin: its session and steps are already there
	end
	local t0 = os.clock()
	while not DifficultySystem.IsLocked() and os.clock() - t0 < 5 do
		task.wait(0.5) -- the match's difficulty is locked when the crew leaves the lobby
	end
	if not p.Parent or sessions[p.UserId] then
		return
	end
	local id = HttpService:GenerateGUID(false)
	sessions[p.UserId] = id
	startedAt[p.UserId] = os.clock()
	step(p, 1, "Started")
	local f = fields()
	Analytics.Funnel(p, "Match_v2", id, 1, "Started", f) -- (A, 2026-12-13)
	v2Next[p.UserId] = 1
	Analytics.Funnel(p, "Tools_v1", id, 1, "Started", { f[1], f[2] })
	checkTools(p)
end

local function checkVault()
	local folder = ReplicatedStorage:FindFirstChild("LoopState")
	if not folder or not folder:IsA("Folder") then
		return
	end
	local total = folder:GetAttribute("Total")
	local burned = folder:GetAttribute("Burned")
	if typeof(total) ~= "number" or typeof(burned) ~= "number" or total <= 0 then
		return
	end
	local pct = burned / total * 100
	for _, m in MARKS do
		if pct >= m[1] and reached < m[1] then
			reached = m[1]
			for _, p in Players:GetPlayers() do
				if inMatch(p) then
					step(p, m[2], m[3])
				end
			end
		end
	end
end

task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild("LoopState", math.huge)
	if folder:IsA("Folder") then
		folder:GetAttributeChangedSignal("Burned"):Connect(checkVault)
		checkVault()
	end
end)

LoopState.OnCompleted(function()
	matchOver = true -- (A, 2026-12-13) Match_v2 stops
	if ModeConfig.IsXmas() then
		return -- (B, 2026-12-17) a Christmas end (the Blitz timer) is no casino win: the casino funnel skips it
	end
	checkVault() -- any mark the last burn jumped over comes first
	reached = 100
	for _, p in Players:GetPlayers() do
		if inMatch(p) then
			step(p, 5, "Won")
		end
	end
end)

LifeSystem.OnGameOver(function()
	matchOver = true -- (A, 2026-12-13) Match_v2 stops
	local f = fields()
	for _, p in Players:GetPlayers() do
		if inMatch(p) then
			Analytics.Custom(p, "MatchGameOver", { tostring(math.min(reached, 75)), f[1], f[2] })
		end
	end
end)

-- (A, 2026-12-13) Match_v2's minute steps, by UserId: a rejoin goes on from its next step, on the first Started's clock
local v2Warned = false
local function v2Step(userId: number, id: string)
	local p = Players:GetPlayerByUserId(userId)
	local at = startedAt[userId]
	local k = v2Next[userId]
	if p and at and k and V2_MINUTES[k] and p:GetAttribute("InGame") == true then
		local played = (os.clock() - at) / 60
		if played >= V2_MINUTES[k] then
			local f = fields()
			while V2_MINUTES[k] and played >= V2_MINUTES[k] do
				Analytics.Funnel(p, "Match_v2", id, k + 1, "Min" .. V2_MINUTES[k], f)
				k += 1
			end
			v2Next[userId] = k
		end
	end
end
task.spawn(function()
	while true do
		task.wait(1)
		if not matchOver then
			for userId, id in sessions do
				local ok, err = pcall(v2Step, userId, id) -- one player's error never stops the others' steps
				if not ok and not v2Warned then
					v2Warned = true
					warn("[FunnelService] Match_v2: " .. tostring(err))
				end
			end
		end
	end
end)

EventSystem.OnEventEnd(function(id: string, result: string?)
	local def = EventConfig.Events[id]
	if result ~= "won" or not def or def.Good then
		return
	end
	local f = fields()
	for _, p in Players:GetPlayers() do
		if inMatch(p) and not survived[p.UserId] and LifeSystem.IsStarted(p) and not LifeSystem.IsOut(p) then
			survived[p.UserId] = true
			Analytics.Custom(p, "MatchEventSurvived", { id, f[1], f[2] })
		end
	end
end)

-- ===== lobby: pads, the leader's choice, the client's moments =====
local function padPart(name: string): BasePart?
	local lobby = workspace:FindFirstChild("Lobby")
	local gate = lobby and lobby:FindFirstChild("HeistGate")
	local pads = gate and gate:FindFirstChild("Pads")
	local model = pads and pads:FindFirstChild(name)
	local part = model and model:FindFirstChild("Pad")
	return if part and part:IsA("BasePart") then part else nil
end

local function onPad(name: string): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("PadName") == name then
			table.insert(list, p)
		end
	end
	return list
end

local function countdownOn(part: BasePart?): boolean
	local e = part and part:GetAttribute("EndsAt")
	return typeof(e) == "number" and e > 0
end

-- a pad's countdown runs (EndsAt): after a moment, so CrewChosen (checked 1.2 s after the SetSize) comes first
task.spawn(function()
	local lobby = workspace:WaitForChild("Lobby", 60)
	local gate = lobby and lobby:WaitForChild("HeistGate", 30)
	local pads = gate and gate:WaitForChild("Pads", 30)
	if not pads then
		return
	end
	local function watchPad(model: Instance)
		local part = model:WaitForChild("Pad", 30)
		if not part or not part:IsA("BasePart") then
			return
		end
		local pending = false
		part:GetAttributeChangedSignal("EndsAt"):Connect(function()
			if pending or not countdownOn(part) then
				return
			end
			pending = true
			task.delay(1.5, function()
				pending = false
				if countdownOn(part) then
					for _, p in onPad(model.Name) do
						both(p, "Countdown")
					end
				end
			end)
		end)
	end
	pads.ChildAdded:Connect(watchPad)
	for _, model in pads:GetChildren() do
		task.spawn(watchPad, model)
	end
end)

-- the pad leader's choice (LobbyService checks it; counted when that pad's countdown then runs)
task.spawn(function()
	local lobbyRemote = remotes:WaitForChild("Lobby", math.huge)
	if not lobbyRemote:IsA("RemoteEvent") then
		return
	end
	lobbyRemote.OnServerEvent:Connect(function(p: Player, kind: unknown)
		if typeof(kind) ~= "string" or kind ~= "SetSize" then
			return
		end
		local name = p:GetAttribute("PadName")
		if typeof(name) ~= "string" then
			return
		end
		task.delay(1.2, function()
			if countdownOn(padPart(name)) then
				for _, q in onPad(name) do
					both(q, "CrewChosen")
				end
			end
		end)
	end)
end)

-- the moments only the client sees (FunnelClient), each checked against the server's own state
local anchors: { [Player]: Vector3 } = {} -- where the character stood when the lobby showed (FirstMove)
local budget: { [Player]: number } = {}
local CLIENT_STEPS = { Loaded = true, LobbyReached = true, ChooseShown = true }
local funnelRemote = Instance.new("RemoteEvent")
funnelRemote.Name = "Funnel"
funnelRemote.Parent = remotes
funnelRemote.OnServerEvent:Connect(function(p: Player, stepName: unknown)
	if typeof(stepName) ~= "string" or not CLIENT_STEPS[stepName] then
		return
	end
	local n = (budget[p] or 0) + 1
	budget[p] = n
	if n > CLIENT_BUDGET or isMatchServer() then
		return
	end
	if stepName == "Loaded" then
		both(p, "Loaded")
	elseif stepName == "LobbyReached" then
		if p:GetAttribute("InLobby") ~= true then
			return
		end
		both(p, "LobbyReached")
		local c = p.Character
		local root = c and c:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			anchors[p] = root.Position
		end
	elseif stepName == "ChooseShown" then
		if typeof(p:GetAttribute("PadName")) == "string" then
			onboard(p, "ChooseShown")
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(0.5)
		for p, at in anchors do
			local c = p.Character
			local root = c and c:FindFirstChild("HumanoidRootPart")
			if not p.Parent then
				anchors[p] = nil
			elseif root and root:IsA("BasePart") and ((root.Position - at) * Vector3.new(1, 0, 1)).Magnitude >= FIRST_MOVE then
				anchors[p] = nil
				onboard(p, "FirstMove")
			end
		end
	end
end)

-- the crew's story intro starts (ReplicatedStorage.IntroScenes, IntroCast)
task.spawn(function()
	local scenes = ReplicatedStorage:WaitForChild("IntroScenes", math.huge)
	local function watchScene(f: Instance)
		local function check()
			local at = f:GetAttribute("StartAt")
			local crew = f:GetAttribute("Crew")
			if typeof(at) == "number" and at > 0 and typeof(crew) == "string" then
				for _, s in crew:split(",") do
					local userId = tonumber(s)
					local p = if userId then Players:GetPlayerByUserId(userId) else nil
					if p then
						onboard(p, "StoryIntro")
					end
				end
			end
		end
		f:GetAttributeChangedSignal("StartAt"):Connect(check)
		check()
	end
	scenes.ChildAdded:Connect(watchScene)
	for _, f in scenes:GetChildren() do
		watchScene(f)
	end
end)

-- ===== per player =====
local skipAt: { [Player]: number } = {} -- when the player last asked to skip the tutorial
task.spawn(function()
	local remote = remotes:WaitForChild("Tutorial", math.huge)
	if remote:IsA("RemoteEvent") then
		remote.OnServerEvent:Connect(function(p: Player, what: unknown)
			if typeof(what) ~= "string" or what ~= "Skip" then
				return
			end
			skipAt[p] = os.clock() -- only labels a tutorial end seen on TutStep (TutorialSystem checks the skip itself)
		end)
	end
end)

local function watch(p: Player)
	local matchServer = isMatchServer()
	if matchServer then
		onboard(p, "Departed") -- arrived from a lobby pad
	else
		visits[p] = HttpService:GenerateGUID(false)
		both(p, "Joined")
	end

	local function pad()
		local name = p:GetAttribute("PadName")
		if not matchServer and typeof(name) == "string" then
			both(p, "EnteredPad")
			if countdownOn(padPart(name)) then
				both(p, "Countdown") -- stepped onto a pad that was already counting down
			end
		end
	end
	p:GetAttributeChangedSignal("PadName"):Connect(pad)
	pad()

	local wasLobby = p:GetAttribute("InLobby") == true
	p:GetAttributeChangedSignal("InLobby"):Connect(function()
		local now = p:GetAttribute("InLobby") == true
		if wasLobby and not now then
			onboard(p, "Departed") -- this server's own heist (Studio, or the fallback when the teleport fails)
		end
		wasLobby = now
	end)

	local function inGame()
		if p:GetAttribute("InGame") == true then
			onboard(p, "IntroDone")
			task.spawn(started, p)
		end
	end
	p:GetAttributeChangedSignal("InGame"):Connect(inGame)
	inGame()

	local lastStep = p:GetAttribute("TutStep")
	p:GetAttributeChangedSignal("TutStep"):Connect(function()
		local now = p:GetAttribute("TutStep")
		local was = lastStep
		lastStep = now
		if typeof(was) ~= "number" or was <= 0 then
			return
		end
		if typeof(now) == "number" and now > was then
			for k = was, math.min(now - 1, #TUT_STEPS - 1) do
				onboard(p, TUT_STEPS[k]) -- a step already true is passed at once, so several can go together
			end
		elseif now == nil or now == 0 then
			task.delay(0.5, function()
				if not p.Parent then
					return
				end
				if os.clock() - (skipAt[p] or -math.huge) < 3 then
					local def = TutorialConfig.Steps[was]
					Analytics.Custom(p, "TutorialSkipped", { tostring(def and def.Id or was) })
				else
					for k = was, #TUT_STEPS - 1 do
						onboard(p, TUT_STEPS[k])
					end
				end
				onboard(p, "TutorialDone")
				checkTools(p) -- (2026-12-10) the tools bought in the tutorial (the Bucket), after its end
			end)
		end
	end)

	task.delay(MINUTE10, function()
		if p.Parent then
			Analytics.Custom(p, "Minute10")
		end
	end)

	p:GetAttributeChangedSignal("ToolsOwned"):Connect(function()
		checkTools(p)
	end)
	p:GetAttributeChangedSignal("TalState"):Connect(function() -- (2026-12-11) the save loaded: TutStep is known by then
		task.delay(0.5, function()
			if p.Parent then
				checkTools(p)
			end
		end)
	end)
	checkTools(p)
end

Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	task.spawn(watch, p)
end
Players.PlayerRemoving:Connect(function(p)
	skipAt[p] = nil
	visits[p] = nil
	anchors[p] = nil
	budget[p] = nil
end)
