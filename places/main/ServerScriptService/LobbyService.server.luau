--!strict
-- LobbyService (Agent B, 2026-11-18): server side of the hideout lobby (Workspace.Lobby; record B-2026-11-18-hideout-lobby).
-- User 2026-11-18: a hub lobby with a HEIST gate that takes the players into the game, and a SHOP for gems.
--   * Lobby: a player who is not in the heist yet (LifeSystem: not started, not out) is put on a lobby spawn point when
--     their character loads, with the player attribute InLobby = true. In the lobby nothing can hurt them.
--   * Pads (Workspace.Lobby.HeistGate.Pads.Pad1..3): the first player on a pad is its leader and is asked how many
--     players the crew is (user 2026-11-18: "appena entra il player nel pad ... chiedi quante persone vogliono giocare"):
--     Remotes.Lobby "Choose" to the leader, "SetSize" (1..MAX_CREW) back. The answer is the pad's Capacity. Without an
--     answer in CHOICE_TIME seconds the size stays MAX_CREW.
--     Then a COUNTDOWN runs; when as many players as the chosen size stand on the pad it drops to FULL_COUNTDOWN ("se le
--     persone sono dentro al pad riduci il tempo a 3 secondi"), and it goes back to COUNTDOWN if one steps off. At zero
--     everybody on the pad (up to the size) goes into the casino together, full or not. An empty pad resets.
--     Each pad shows "n/size" and the countdown on its BillboardGui (attributes Capacity, Count and EndsAt on the Pad part).
--   * Departure: Remotes.Lobby "Depart" to the client (it fades to black), then the character is moved to the casino
--     spawn, InLobby turns false and "Arrived" is sent (the client plays the vault intro, then the old PLAY handoff:
--     InMenu false -> EventController sends "Started").
--   * Studio only: the client message "DevDepart" sends that player in at once (MainMenu's MenuPlay / DevSkipMenu).
-- Same place for now (user decision): one heist per server; a pad joins the heist that is running.
-- Since 2026-11-25 (A-match, record A-2026-11-25-match-flow): on Roblox servers a pad's crew is teleported to a reserved
-- server of its own (Systems/MatchFlow); the pad joins the local heist only in Studio or as the fallback. While a pad's
-- leader chooses, nobody else can stand on it (pushOff); a match server skips the lobby (## match server).
-- Map and difficulty (2026-11-20, record B-2026-11-20-difficulty-maps; user: at the pad, besides the players, the map and its
-- difficulty; the Casino is the only map, the others COMING SOON; difficulties unlock in order):
--   * "Choose" carries a 4th value, { Locked, Map, Difficulty, Cleared = { [mapId] = n }, Seconds }: the leader's window
--     (MainMenu/LobbyHud, WH_LobbyHeist) shows the maps, the difficulties (locked ones say what to win) and 1..4 players.
--   * "SetSize" (size, mapId, difficultyId) back. The server keeps only an open map and a difficulty the leader has
--     unlocked (else the hardest open one below it, Systems/DifficultySystem.Allowed). While a heist is running both are
--     the running ones: the leader picks only the players.
--   * The first crew that leaves sets the match (DifficultySystem.Lock); then "Match" (map, difficulty) goes to every client.
--   * Each pad shows its choice over the counter (BillboardGui ModeGui: "CASINO - HARD", "(RUNNING)" once set), so the
--     others on the pad see it while they wait. No answer in CHOICE_TIME s: the size stays 4, CASINO, NORMAL.
-- Two places (B, 2026-11-30, record B-2026-11-30-two-places; Shared/PlaceRole): the lobby place has no heist of its own
-- (its casino is parked). There a crew whose teleport fails for good stays in the lobby with a notice ("DepartCancel" to
-- the client: MainMenu brings the lobby back) instead of the local heist; in Studio (DevPlaceRole "Lobby") every pad does.
-- Release review (B, 2026-11-27, record B-2026-11-27-release-bugfixes): a match server holds its arrivals out of the game
-- until they are let in (LifeSystem.SetHeld, #10); the players who depart before the crew is set give Main its crew size
-- (attribute DepartCrew, #8); a public lobby's pads ignore the lock of a heist running here after a failed teleport (#9).
-- Save data v2 (B, 2026-11-27, vault "Save Data Design" LastPad): "Choose"'s 4th value also carries Last = the leader's saved
-- last choice { Map, Difficulty, Size }, only while it is still open to them (an open map, a difficulty they have unlocked
-- now: DifficultySystem.Allowed), for the window to preselect; a leader's own confirmed "SetSize" saves it
-- (PlayerData.SetLastPad, which only marks the profile dirty: the travel save writes it). A forced (running) mode is not saved.
-- Christmas update (B, 2026-12-17, XU-01 / XU-02, record B-2026-12-17-xmas-m1-foundations): the game mode (Shared/Christmas/
-- ModeConfig) travels with the map and the difficulty: depart(..., plan, gameMode) -> the match record and hints
-- (MatchFlow.StartMatch) -> settleMode -> localDepart -> DifficultySystem.Lock. The pad's side (where gameMode comes
-- from) is A's (XU-18). A Christmas mode never uses the heist save slots. The crew arrives at the mounted map's spawn
-- (Shared/MapRoot.Spawn: the Workshop's own on a Workshop server).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LifeSystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("LifeSystem"))
-- (A, 2026-11-18) the intro story cutscene of a departing crew: cast, scene clock and skip votes (record A-2026-11-18-intro-story-cutscene)
local IntroCast = require(script.Parent:WaitForChild("Systems"):WaitForChild("IntroCast"))
local DifficultySystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("DifficultySystem"))
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig"))
-- (A-match, 2026-11-25, record A-2026-11-25-match-flow) one heist per reserved server: a pad's crew goes to a server of its
-- own (Systems/MatchFlow); a match server has no lobby and starts its crew's heist (## match server, below)
local MatchFlow = require(script.Parent:WaitForChild("Systems"):WaitForChild("MatchFlow"))
local LoopState = require(script.Parent:WaitForChild("Systems"):WaitForChild("LoopState"))
-- (B, 2026-11-27, save data v2) the leader's last pad choice on the account (LastPad)
local PlayerData = require(script.Parent:WaitForChild("Systems"):WaitForChild("PlayerData"))
-- (B, 2026-12-17) CHRISTMAS: the mounted map and the game modes
local MapRoot = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapRoot"))
local ModeConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("ModeConfig"))
local function xmasMode(id: any): boolean
	return ModeConfig.IsMode(id) and ModeConfig.ById[id].Xmas
end
-- (B, 2026-12-20, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q1 / Q2) SANTA'S CHALLENGE's daily
-- ticket (Systems/XmasTicket), required lazily and protected: missing or broken, a Challenge has no holder (fail closed)
local function xmasTicket(): any?
	local m = script.Parent:WaitForChild("Systems"):FindFirstChild("XmasTicket")
	if not m then
		return nil
	end
	local ok, T = pcall(require, m)
	return if ok and type(T) == "table" then T else nil
end
local MATCH = MatchFlow.IsMatchServer()
-- (B, 2026-11-30, two places) the lobby place: no local heist to fall back on
local NO_HEIST = not require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlaceRole")).HasHeist()
-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) heist save slots: a pad's leader names a slot; a slot
-- that holds a heist continues it (Systems/HeistSave). Everything is off unless Shared/SaveSlotConfig.IsOn().
local HeistSave = require(game:GetService("ServerScriptService"):WaitForChild("Systems"):WaitForChild("HeistSave"))
-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup) the save ENGINE (saving and continuing a heist) can be on without
-- the slot UI: the REJOIN card's one automatic save (ReleaseFlags.RejoinPopup; HeistSave.EngineOn / PopupOnly, A's, once in).
-- Until then the engine is the slot switch, as before. The slot UI checks (AUTO CONTINUE, DeleteSave, the pad's slot) stay
-- on HeistSave.IsOn.
local function saveEngine(): boolean
	local f = (HeistSave :: any).EngineOn
	return if type(f) == "function" then f() == true else HeistSave.IsOn()
end
local function popupOnly(): boolean
	local f = (HeistSave :: any).PopupOnly
	return type(f) == "function" and f() == true
end
-- (B, 2026-12-20, go-live audit) the REJOIN card runs on this server (RejoinOfferService made its remote: a lobby server
-- with ReleaseFlags.RejoinPopup on). Its pad guard: the player attribute RejoinWait ("offer": a heist waits, not seen on the
-- card yet; "check": the join's look still runs) keeps a player off the pads and out of a trip; RejoinSeen = the card has
-- been on screen (only then does a new heist drop the waiting one)
local function rejoinGuard(): boolean
	local r = ReplicatedStorage:FindFirstChild("Remotes")
	return r ~= nil and r:FindFirstChild("RejoinOffer") ~= nil
end
local REJOIN_FIRST = "Your last heist is waiting: choose REJOIN or X first"
-- (fix review) the pads: "offer" waits for the card, "check" for the join's look (a profile still loading after a crash)
local function padBlock(p: Player): string?
	local rw = p:GetAttribute("RejoinWait")
	if rw == "offer" then
		return REJOIN_FIRST
	elseif rw == "check" then
		return "Checking your last heist: one moment"
	end
	-- (verify 2) with the card's guard on, a profile still loading never gets as far as a countdown that depart then refuses
	if rejoinGuard() then
		local mode = PlayerData.Mode(p)
		if mode == "Loading" or mode == "Released" then
			return "Your progress is still loading: one moment"
		end
	end
	return nil
end
local BARRIER = 30 -- s a match server waits for its whole crew after the first arrival (then it starts with who came)

local COUNTDOWN = 10 -- seconds from the leader's answer
local FULL_COUNTDOWN = 2 -- seconds once the chosen crew is complete on the pad (user 2026-11-22: "dopo circa 2 secondi che la squadra e piena partono subito"; was 3)
local CHOICE_TIME = 25 -- seconds the leader has to answer; then the size stays MAX_CREW (12 before the map / difficulty choice)
local MAX_CREW = 4
local FADE = 0.6 -- seconds the client has to fade to black before the move
local IS_STUDIO = RunService:IsStudio()

local lobby = workspace:WaitForChild("Lobby")
local padsFolder = lobby:WaitForChild("HeistGate"):WaitForChild("Pads")
local spawnFolder = lobby:WaitForChild("Spawns")

local remote = Instance.new("RemoteEvent")
remote.Name = "Lobby"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local spawns: { BasePart } = {}
for _, s in spawnFolder:GetChildren() do
	if s:IsA("BasePart") then
		table.insert(spawns, s)
	end
end
table.sort(spawns, function(a, b)
	return a.Name < b.Name
end)

local casinoSpawn = nil :: SpawnLocation?
for _, d in workspace:GetDescendants() do
	if d:IsA("SpawnLocation") then
		casinoSpawn = d
		break
	end
end

local departing: { [Player]: boolean } = {}
local waiting: { [Player]: boolean } = {} -- (A-match) a match server's arrivals, before they go in
local continuing: { [Player]: any } = {} -- (B, 2026-12-20, rejoin popup) a REJOIN card's continue on its way (ContinueSave): its token

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

local function alive(player: Player): boolean
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	return h ~= nil and h.Health > 0
end

-- ===== lobby spawn =====
local nextSlot = 0
local function toLobby(player: Player, char: Model)
	if MATCH or LifeSystem.IsStarted(player) or LifeSystem.IsOut(player) or #spawns == 0 then
		return
	end
	player:SetAttribute("InLobby", true)
	local root = char:WaitForChild("HumanoidRootPart", 10)
	if not root or not root:IsA("BasePart") then
		return
	end
	nextSlot = nextSlot % #spawns + 1
	local target = spawns[nextSlot].CFrame + Vector3.new(0, 3.2, 0)
	-- the lobby is streamed to this client before the character is moved into it (Agent A, 2026-11-21, record
	-- A-2026-11-21-lobby-ui-delays; vault: Instance Streaming). A character spawns at the casino's SpawnLocation first; with
	-- StreamingIntegrityMode PauseOutsideLoadedArea a player on a slow connection was paused in the lobby, and its prompts
	-- and pad counters arrived late
	pcall(function()
		player:RequestStreamAroundAsync(target.Position, 4)
	end)
	-- the engine places a new character on the SpawnLocation around this moment: place it, then check again
	for _ = 1, 4 do
		if char.Parent and player:GetAttribute("InLobby") == true and (root.Position - target.Position).Magnitude > 25 then
			char:PivotTo(target)
			root.AssemblyLinearVelocity = Vector3.zero
		end
		task.wait(0.15)
	end
end

local function added(player: Player)
	if MATCH then
		-- (B, 2026-11-27, release review #10) not in the game until localDepart lets the crew in (the arrival barrier)
		LifeSystem.SetHeld(player, true)
	end
	if not MATCH and not LifeSystem.IsStarted(player) and not LifeSystem.IsOut(player) then
		player:SetAttribute("InLobby", true)
	end
	player.CharacterAdded:Connect(function(c)
		toLobby(player, c)
	end)
	if player.Character then
		task.spawn(toLobby, player, player.Character)
	end
end
Players.PlayerAdded:Connect(added)
for _, p in Players:GetPlayers() do
	added(p)
end
-- (B, 2026-11-27, release review #8, follow-up) who added to DepartCrew: a player who leaves before the crew is set comes
-- off it again, so a crew of 4 with one disconnect during the intro is locked at 3, not 4
local departedCrew: { [Player]: boolean } = {}
Players.PlayerRemoving:Connect(function(p)
	departing[p] = nil
	waiting[p] = nil
	continuing[p] = nil
	if departedCrew[p] then
		departedCrew[p] = nil
		if LoopState.GetCrew() == 0 then
			local n = script:GetAttribute("DepartCrew")
			if typeof(n) == "number" and n > 0 then
				script:SetAttribute("DepartCrew", n - 1)
			end
		end
	end
end)

-- ===== departure =====
-- mapId / diffId: the pad's choice; the first crew that leaves sets the match (a later crew joins the running one)
-- (A-match) this server's heist is over (lost, or won: LoopState Completed): nobody goes into it any more
local function heistOver(): boolean
	local f = ReplicatedStorage:FindFirstChild("LoopState")
	return LifeSystem.IsGameOver() or (f ~= nil and f:GetAttribute("Completed") == true)
end

-- (B, 2026-11-30, two places) the lobby place has no heist: the crew stays in the lobby, with a notice; the clients that
-- were leaving bring the lobby back (MainMenu, "DepartCancel")
local function stayInLobby(list: { Player }, text: string)
	for _, p in list do
		departing[p] = nil
		if p.Parent then
			LoopState.Notify(p, text, "bad")
			remote:FireClient(p, "DepartCancel")
		end
	end
end

-- the crew goes into this server's heist (the single-server flow: Studio, a match server, or a lobby's fallback)
-- (B, 2026-12-17) gameMode: the game mode (Shared/Christmas/ModeConfig), last and optional
local function localDepart(list: { Player }, mapId: string?, diffId: string?, planArg: any?, gameMode: string?)
	local going: { Player } = {}
	local over = heistOver()
	-- (A, 2026-11-30, heist save slots) a continued heist: only into a server whose heist has not started (its crew not set yet)
	-- (B, 2026-12-17) never in a Christmas mode
	local noSlots = xmasMode(gameMode) or ModeConfig.IsXmas()
	local plan: any = if planArg and saveEngine() and not noSlots then planArg else nil -- (B, 2026-12-20: saveEngine, was IsOn)
	local resume = plan ~= nil and plan.Kind == "resume" and LoopState.GetCrew() == 0 and not over
	-- a later arrival into a heist that went on here from a save gets their own copy of it too
	local late = not resume and saveEngine() and HeistSave.IsContinued() and not noSlots -- (B, 2026-12-20: saveEngine)
	for _, p in list do
		local ready = p:GetAttribute("InLobby") == true or waiting[p] == true
		if over and p.Parent and ready then
			LoopState.Notify(p, if MatchFlow.CanTeleport() then "This server's heist is over: step on a pad again" else "The heist is over: stop the test and press Play again", "bad")
		end
		if p.Parent and not departing[p] and ready and not over then
			waiting[p] = nil
			departing[p] = true
			table.insert(going, p)
			-- (A, 2026-11-30, heist save slots) a continued heist rebuilds its mountain first: the cover of a trip (60 s, not 7)
			remote:FireClient(p, if resume then "DepartTeleport" else "Depart")
		end
	end
	if #going == 0 then
		return
	end
	if resume then
		-- (A, 2026-11-30, heist save slots) the crew is set now, so Main's prebuild and lockCrew leave the mountain to HeistSave.ApplyMatch
		LoopState.SetCrew(#going)
	end
	if saveEngine() and not noSlots then -- (B, 2026-12-20: saveEngine, was IsOn)
		pcall(HeistSave.Begin, going, if resume or (plan and plan.Kind ~= "resume") then plan else nil)
	end
	-- (B, 2026-11-27, release review #8) the crew is who goes into this heist, not everybody on the server (after a failed
	-- teleport the whole lobby is around it): the players who depart before the crew is set add up here, and Main's lockCrew
	-- takes this count at the first start (server-only attribute DepartCrew on this script)
	if LoopState.GetCrew() == 0 then
		local before = script:GetAttribute("DepartCrew")
		script:SetAttribute("DepartCrew", (if typeof(before) == "number" then before else 0) + #going)
		for _, gp in going do
			departedCrew[gp] = true
		end
	end
	if not DifficultySystem.IsLocked() then
		local dev = if IS_STUDIO and not diffId then ReplicatedStorage:GetAttribute("DevDifficulty") else nil
		DifficultySystem.Lock(mapId, diffId or (if typeof(dev) == "string" then dev else nil), gameMode)
	end
	if not resume then -- (A, 2026-11-30, heist save slots) no story intro when a heist goes on
		IntroCast.Begin(going) -- (A) the cast is picked while the loading screen is up; the clients play it before the start
	end
	-- (A, 2026-12-15, record A-2026-12-14-match-scene-light; user: "quasi istantanea la transizione dalla fine del timer del
	-- pad in lobby fino alla vista della cutscene iniziale") on a crew's match server the arrival cover is already up (the
	-- opening screen), so there is no fade to wait for: "Arrived" goes at once
	task.delay(if MATCH then 0 else FADE, function()
		if resume then -- (A, 2026-11-30, heist save slots) the mountain at the saved share, the clock, the furnace (yields: the rebuild)
			local okApply, applied = pcall(HeistSave.ApplyMatch, plan, going)
			if not okApply then
				warn("[Lobby] continuing the saved heist: " .. tostring(applied))
			end
			resume = okApply and applied == true
		end
		local spawnAt = MapRoot.Spawn() or casinoSpawn -- (B, 2026-12-17) the mounted map's spawn
		local base = if spawnAt then spawnAt.CFrame + Vector3.new(0, 3.4, 0) else CFrame.new(0, 4, 46)
		for i, p in going do
			task.spawn(function()
				if not p.Parent then
					departing[p] = nil
					return
				end
				-- (A, 2026-12-15, record A-2026-12-14-match-scene-light) a crew's match server no longer waits for its mountain before
				-- it runs, so the crew can be sent in as soon as it is here: the character (what goes to the spawn) first
				if MATCH then
					local charFrom = os.clock()
					while p.Parent and not (p.Character and p.Character:FindFirstChild("HumanoidRootPart")) and os.clock() - charFrom < 15 do
						task.wait(0.05)
					end
					if not p.Parent then
						departing[p] = nil
						return
					end
				end
				-- (A, 2026-12-15) a character already standing by the spawn (a crew's match server: its only spawn is the casino's)
				-- has that area streamed in around it: the request goes on in the background instead of holding "Arrived" (it
				-- waited for the arriving client's loading, 1.4 s measured in Studio). From the lobby it is waited for, as before.
				local near = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if near and near:IsA("BasePart") and (near.Position - base.Position).Magnitude < 40 then
					task.spawn(pcall, function()
						p:RequestStreamAroundAsync(base.Position, 4)
					end)
				else
					pcall(function()
						p:RequestStreamAroundAsync(base.Position, 4)
					end)
				end
				local char = p.Character
				if char then
					-- (A-match, 2026-11-25) the spawn's middle first, then outwards: -2, 2, -6, 6 studs across
					char:PivotTo(base * CFrame.new(({ -2, 2, -6, 6 })[(i - 1) % 4 + 1], 0, 0))
					local r = rootOf(p)
					if r then
						r.AssemblyLinearVelocity = Vector3.zero
					end
				end
				if resume or late then -- (A, 2026-11-30, heist save slots) this player's own copy of the heist, before they are let in
					local okMe, whyMe = pcall(HeistSave.ApplyPlayer, p)
					if not okMe then
						warn("[Lobby] continuing the saved heist for " .. p.Name .. ": " .. tostring(whyMe))
					end
				end
				LifeSystem.SetHeld(p, false) -- (B, 2026-11-27, release review #10) let in: "Started" counts from now
				p:SetAttribute("InLobby", false)
				remote:FireClient(p, "Arrived")
				departing[p] = nil
			end)
		end
	end)
end

-- (A-match, 2026-11-25, record A-2026-11-25-match-flow; user: "la squadra quando entra in partita dalla lobby viene
-- trasportata in un server dedicato alla partita") a public server sends a pad's crew to a reserved server of its own
-- (Systems/MatchFlow: the match record, the saves, the teleport and its retries). If that fails for good, the crew (or the
-- one player whose teleport failed late) plays here as before, with a notice. Studio can't teleport: the single-server flow.
-- (B, 2026-12-17) gameMode: the game mode (Shared/Christmas/ModeConfig), last and optional (the pad passes it: A, XU-18)
local function depart(list: { Player }, mapId: string?, diffId: string?, size: number?, plan: any?, gameMode: string?)
	if not ModeConfig.IsMode(gameMode) then
		gameMode = nil
	end
	-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; user: starting a new heist while a saved one waits counts as the
	-- REJOIN card's X) popup mode: a crew that starts a NEW heist drops each player's waiting save and rejoin record here, on
	-- the lobby, before the trip (the match server could not: nothing is collected there before the heist starts)
	if popupOnly() and not (plan and plan.Kind == "resume") then
		-- (review 2026-12-20) a player whose profile is still loading (another server's lock: a crash, a fast return) could not
		-- have their waiting heist dropped, and the new one would then not be saved: they stay for this trip
		-- (B, 2026-12-20, go-live audit) the REJOIN card's pad guard (rejoinGuard): a player whose waiting heist has not been
		-- on their card yet stays too, and a waiting heist is dropped only for a player who saw the card: never in silence
		local guard = rejoinGuard()
		local ready: { Player } = {}
		local later: { Player } = {}
		local unseen: { Player } = {}
		local checking: { Player } = {}
		-- (Loading: another server's lock, up to 150 s; Released: a failed hop's resume. Error, a DataStore outage, goes on:
		-- nothing would be saved there anyway, and a pad never waits on an outage)
		for _, p in list do
			local m = PlayerData.Mode(p)
			local rw = if guard and not departing[p] then p:GetAttribute("RejoinWait") else nil
			if rw == "offer" then
				table.insert(unseen, p)
			elseif rw == "check" then
				table.insert(checking, p)
			else
				table.insert(if (m == "Loading" or m == "Released") and not departing[p] then later else ready, p)
			end
		end
		if #later > 0 then
			stayInLobby(later, "Your progress is still loading: step on a pad again in a moment")
		end
		if #unseen > 0 then
			stayInLobby(unseen, REJOIN_FIRST)
		end
		if #checking > 0 then
			stayInLobby(checking, "Checking your last heist: step on a pad again in a moment")
		end
		list = ready
		for _, p in list do
			if p.Parent and not departing[p] and p:GetAttribute("InLobby") == true and (not guard or p:GetAttribute("RejoinSeen") == true) then
				for _ = 1, 3 do
					local okL, slot = pcall(HeistSave.Latest, p)
					if not okL or type(slot) ~= "number" then
						break
					end
					local okD, dropped = pcall(HeistSave.Delete, p, slot)
					if not (okD and dropped == true) then
						break
					end
				end
				if MatchFlow.CanTeleport() then
					MatchFlow.ClearRejoin(p.UserId)
				end
			end
		end
	end
	-- no heist save slot in a Christmas mode, nor on a map whose default is one (the pad sends no mode yet: XU-18)
	if xmasMode(gameMode) or (ModeConfig.Enabled and typeof(mapId) == "string" and xmasMode(ModeConfig.ForMap(mapId, gameMode))) then
		plan = nil
	end
	if MATCH or not MatchFlow.CanTeleport() then
		if NO_HEIST and not MATCH then
			-- Studio's lobby place (DevPlaceRole "Lobby"): the trip's cover comes up as before a teleport, then the crew
			-- stays, the way back of a teleport that failed
			local here: { Player } = {}
			for _, p in list do
				if p.Parent and not departing[p] and p:GetAttribute("InLobby") == true then
					departing[p] = true
					table.insert(here, p)
					remote:FireClient(p, "DepartTeleport")
				end
			end
			task.delay(3, stayInLobby, here, "Studio can't teleport: the heist runs in its own place on Roblox servers")
			return
		end
		localDepart(list, mapId, diffId, plan, gameMode)
		return
	end
	local going: { Player } = {}
	for _, p in list do
		if p.Parent and not departing[p] and p:GetAttribute("InLobby") == true then
			departing[p] = true
			table.insert(going, p)
			local popupTrip = plan ~= nil and plan.Popup == true -- (B, 2026-12-20) a REJOIN card's continue
			LoopState.Notify(p, if popupTrip then "Reopening your heist..." else "Opening your crew's heist...", "info")
			-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "delay nel tp quando selezionata la partita", after the
			-- countdown) the loading cover comes up now: the crew stood on the pad while the saves and the teleport got ready
			-- (B, 2026-12-20, review) a REJOIN card's continue: "RejoinTeleport", the cover with no late entry into a heist on
			-- this lobby (MainMenu): its late failure comes back with DepartCancel (OnGiveUp, continuing)
			remote:FireClient(p, if popupTrip then "RejoinTeleport" else "DepartTeleport")
		end
	end
	if #going == 0 then
		return
	end
	local map = mapId or DifficultyConfig.DefaultMap
	local diff = diffId or DifficultyConfig.DefaultDifficulty
	task.spawn(function()
		-- (A, 2026-11-30, heist save slots) the leader's slot goes with the match (its record and hints); the match server makes the plan again
		if MatchFlow.StartMatch(going, size or #going, map, diff, if plan and saveEngine() and plan.Kind ~= "unsaved" then plan.Slot else nil, gameMode) then -- (B, 2026-12-20: saveEngine)
			-- still here a minute later with no late failure either: free them for the pads again
			task.delay(60, function()
				for _, p in going do
					if p.Parent and departing[p] and p:GetAttribute("InLobby") == true then
						departing[p] = nil
					end
				end
			end)
			return
		end
		if NO_HEIST then
			stayInLobby(going, "Couldn't open a heist server: step on a pad to try again")
			return
		end
		if plan and plan.Popup == true then
			-- (B, 2026-12-20, rejoin popup) a REJOIN card's continue: back to the lobby, the card asks again (never a fresh
			-- unsaved heist here in its place)
			for _, p in going do
				continuing[p] = nil
			end
			stayInLobby(going, "Couldn't reopen your heist: try again")
			return
		end
		local here: { Player } = {}
		for _, p in going do
			departing[p] = nil
			if p.Parent then
				table.insert(here, p)
				LoopState.Notify(p, "Couldn't open a heist server: playing in this one", "bad")
			end
		end
		localDepart(here, map, diff, plan, gameMode)
	end)
end

-- a teleport that kept failing late (TeleportInitFailed after its retries): that player plays here
MatchFlow.OnGiveUp(function(p: Player, kind: string, data: any?)
	if kind ~= "match" or not p.Parent or p:GetAttribute("InLobby") ~= true then
		return
	end
	if continuing[p] then -- (B, 2026-12-20, rejoin popup) a REJOIN card's continue: back to the lobby, the card asks again
		continuing[p] = nil
		stayInLobby({ p }, "Couldn't reopen your heist: try again")
		return
	end
	if NO_HEIST then
		stayInLobby({ p }, "Couldn't reach your crew's server: step on a pad to try again")
		return
	end
	departing[p] = nil
	LoopState.Notify(p, "Couldn't reach your crew's server: playing in this one", "bad")
	localDepart({ p }, if typeof(data) == "table" then data.Map else nil, if typeof(data) == "table" then data.Diff else nil, nil,
		if typeof(data) == "table" and ModeConfig.IsMode(data.Mode) then data.Mode else nil) -- (B, 2026-12-17)
end)


-- ===== pads =====
type PadState = {
	Part: BasePart, Count: TextLabel?, Timer: TextLabel?, Mode: TextLabel?,
	EndsAt: number?, Order: { Player }, LastCount: number, LastCap: number, LastTimer: string, LastMode: string,
	Leader: Player?, Chosen: boolean, ChoiceUntil: number?, Full: boolean, Map: string?, Difficulty: string?,
}

-- the pad's choice over its counter (B, 2026-11-20): a second BillboardGui above PadGui, in its style
local function modeLabel(gui: Instance?, timer: TextLabel?): TextLabel?
	if not gui or not gui:IsA("BillboardGui") or not timer then
		return nil
	end
	local pg = gui :: BillboardGui
	local old = pg.Parent and pg.Parent:FindFirstChild("ModeGui")
	if old then
		old:Destroy()
	end
	local bb = pg:Clone()
	bb.Name = "ModeGui"
	bb:ClearAllChildren()
	bb.Size = UDim2.new(9, 0, 1.25, 0)
	bb.StudsOffset = pg.StudsOffset + Vector3.new(0, 2.85, 0)
	local t = timer:Clone()
	t.Name = "Mode"
	t.Position = UDim2.fromScale(0, 0)
	t.Size = UDim2.fromScale(1, 1)
	t.Text = ""
	t.Parent = bb
	bb.Enabled = false
	bb.Parent = pg.Parent
	return t
end

local pads: { PadState } = {}
for _, m in padsFolder:GetChildren() do
	local part = m:FindFirstChild("Pad")
	if part and part:IsA("BasePart") then
		local gui = m:FindFirstChild("PadGui", true)
		local count = gui and gui:FindFirstChild("Count")
		local timer = gui and gui:FindFirstChild("Timer")
		local timerLabel = if timer and timer:IsA("TextLabel") then timer else nil
		part:SetAttribute("Capacity", MAX_CREW)
		table.insert(pads, {
			Part = part,
			Count = if count and count:IsA("TextLabel") then count else nil,
			Timer = timerLabel,
			Mode = modeLabel(gui, timerLabel),
			EndsAt = nil, Order = {}, LastCount = -1, LastCap = -1, LastTimer = "", LastMode = "?",
			Leader = nil, Chosen = false, ChoiceUntil = nil, Full = false, Map = nil, Difficulty = nil,
		})
	end
end

-- (B, 2026-11-27, release review #9) whether the running heist's map and difficulty bind the pads: only where a pad's crew
-- joins this server's heist (Studio, a match server). A public lobby sends every crew to a reserved server of its own, so a
-- heist running here after a failed teleport (its DifficultySystem lock) must not force its mode on the next crews; a crew
-- that really joins it (its own teleport failed too) still plays the running mode (localDepart: the lock wins).
local function modeForced(): boolean
	return DifficultySystem.IsLocked() and (MATCH or not MatchFlow.CanTeleport())
end

-- (B, 2026-11-27, save data v2) the leader's saved last choice, only while it is still open to them: an open map and the
-- difficulty lowered to what they have unlocked on it now (the same check SetSize makes); nil when none or still loading
local function lastPad(player: Player): { [string]: any }?
	local ok, pad = pcall(PlayerData.GetLastPad, player)
	local last = if ok and type(pad) == "table" then pad :: any else nil
	if not last or not DifficultyConfig.IsOpenMap(last.Map) then
		return nil
	end
	local size = if typeof(last.Size) == "number" and last.Size == last.Size then math.clamp(math.floor(last.Size), 1, MAX_CREW) else 1
	return { Map = last.Map, Difficulty = DifficultySystem.Allowed(player, last.Map, last.Difficulty), Size = size }
end

-- what the leader's window needs: the running match (if any) and the leader's unlocks per map
local function chooseInfo(player: Player): { [string]: any }
	local cleared: { [string]: number } = {}
	for _, m in DifficultyConfig.Maps do
		cleared[m.Id] = DifficultySystem.Cleared(player, m.Id)
	end
	return {
		-- (B, 2026-11-27, release review #9) Locked was DifficultySystem.IsLocked()
		Locked = modeForced(), Map = DifficultyConfig.CurrentMap().Id, Difficulty = DifficultyConfig.Current().Id,
		Cleared = cleared, Seconds = CHOICE_TIME,
		Last = lastPad(player), -- (B, 2026-11-27, save data v2) preselected by the window
		Saves = HeistSave.Summary(player), -- (A, 2026-11-30, heist save slots) the slots: { On, Ready, Count, Slots = { ["1"] = { Map, Diff, Pct, ... } } }
	}
end

-- the pad's mode line: the running match, else this pad's choice
local function stepMode(pad: PadState)
	local label = pad.Mode
	local text, color = "", Color3.new(1, 1, 1)
	local mapId, diffId = "", "" -- (A, 2026-12-11, pad hold) pad attributes ModeMap / ModeDiff: the pad bar's "CASINO · HARD"
	if modeForced() then -- (B, 2026-11-27, release review #9: was IsLocked)
		local d = DifficultyConfig.Current()
		text = DifficultyConfig.CurrentMap().Name .. " - " .. d.Name .. "  (RUNNING)"
		color = d.Color
		mapId, diffId = DifficultyConfig.CurrentMap().Id, d.Id
	elseif pad.Chosen and pad.Difficulty then
		local d = DifficultyConfig.ById[pad.Difficulty]
		local m = DifficultyConfig.MapById[pad.Map or DifficultyConfig.DefaultMap]
		text = (if m then m.Name else "CASINO") .. " - " .. d.Name
		color = d.Color
		mapId, diffId = pad.Map or DifficultyConfig.DefaultMap, pad.Difficulty :: string
	end
	if pad.Part:GetAttribute("ModeDiff") ~= diffId or pad.Part:GetAttribute("ModeMap") ~= mapId then
		pad.Part:SetAttribute("ModeMap", mapId)
		pad.Part:SetAttribute("ModeDiff", diffId)
	end
	if not label then
		return
	end
	if text ~= pad.LastMode then
		pad.LastMode = text
		label.Text = text
		label.TextColor3 = color
		local bb = label.Parent
		if bb and bb:IsA("BillboardGui") then
			bb.Enabled = text ~= ""
		end
	end
end

-- (Agent A, 2026-12-18, record A-2026-12-18-pad-camera-blur; user approved the mockup) with UPDATE 1 a held player walks
-- and jumps inside the pad: StarterPlayerScripts/PadView's walls (on their client) keep them on it, and here a jump (the
-- root up to 20 studs over the pad) still counts as on it. Live for everybody since 2026-12-20 (user; it was behind
-- ReleaseFlags.Update1). false = the old hold (no walking); keep it equal to LobbyPadFade's PAD_WALK.
local PAD_WALK = true

local function onPad(pad: PadState, player: Player): boolean
	if departing[player] or player:GetAttribute("InLobby") ~= true or not alive(player) then
		return false
	end
	local r = rootOf(player)
	if not r then
		return false
	end
	local rel = pad.Part.CFrame:PointToObjectSpace(r.Position)
	local half = pad.Part.Size / 2
	local top = if PAD_WALK and pad.Part.Parent and player:GetAttribute("PadHold") == pad.Part.Parent.Name then 20 else 8
	return math.abs(rel.X) <= half.X + 0.3 and math.abs(rel.Z) <= half.Z + 0.3 and rel.Y > 0 and rel.Y < top
end

local function capacityOf(pad: PadState): number
	local c = pad.Part:GetAttribute("Capacity")
	return if typeof(c) == "number" then math.clamp(math.floor(c), 1, MAX_CREW) else MAX_CREW
end

-- the leader changes or goes: close the question on the old leader's screen
local function setLeader(pad: PadState, leader: Player?)
	local old = pad.Leader
	if old == leader then
		return
	end
	if old and old.Parent and not pad.Chosen then
		remote:FireClient(old, "ChooseCancel")
	end
	pad.Leader = leader
	if leader and not pad.Chosen then
		remote:FireClient(leader, "Choose", MAX_CREW, FULL_COUNTDOWN, chooseInfo(leader))
	end
end

local function resetPad(pad: PadState)
	setLeader(pad, nil)
	pad.EndsAt = nil
	pad.Order = {}
	pad.Chosen = false
	pad.ChoiceUntil = nil
	pad.Full = false
	pad.Map = nil
	pad.Difficulty = nil
	(pad :: any).Plan = nil -- (A, 2026-11-30, heist save slots)
	pad.Part:SetAttribute("Capacity", MAX_CREW)
end

-- (A-match, 2026-11-25; user: "quando si sceglie la modalità nessun altro player dovrebbe riuscire a entrare nell'area di
-- selezione partita") a player who may not stand on a pad now goes back just off its front edge (the side facing the
-- lobby's spawns), at the same place along the edge; a short notice says why (at most every 2.5 s).
local spawnCentre = Vector3.zero
for _, s in spawns do
	spawnCentre += s.Position
end
if #spawns > 0 then
	spawnCentre /= #spawns
end
local pushNoticeAt: { [Player]: number } = {}
local function pushOff(pad: PadState, player: Player, why: string?)
	local r = rootOf(player)
	local char = player.Character
	if not r or not char then
		return
	end
	local cf = pad.Part.CFrame
	local half = pad.Part.Size / 2
	local rel = cf:PointToObjectSpace(r.Position)
	local toward = cf:PointToObjectSpace(spawnCentre)
	local fa = pad.Part:GetAttribute("FrontAxis") if typeof(fa) == "Vector3" then toward = fa end -- (A, 2026-12-13, bigger pads) a Pad's FrontAxis attribute (pad space) picks its front side
	local out: Vector3
	if math.abs(toward.X) / half.X > math.abs(toward.Z) / half.Z then
		out = Vector3.new((if toward.X >= 0 then 1 else -1) * (half.X + 2.5), rel.Y, math.clamp(rel.Z, -half.Z, half.Z))
	else
		out = Vector3.new(math.clamp(rel.X, -half.X, half.X), rel.Y, (if toward.Z >= 0 then 1 else -1) * (half.Z + 2.5))
	end
	char:PivotTo(CFrame.new(cf:PointToWorldSpace(out)) * r.CFrame.Rotation)
	r.AssemblyLinearVelocity = Vector3.zero
	local now = os.clock()
	if why and now - (pushNoticeAt[player] or -math.huge) > 2.5 then
		pushNoticeAt[player] = now
		LoopState.Notify(player, why, "bad:locked")
	end
end

-- (Agent A, 2026-12-11, record A-2026-12-11-pad-create-game; user: "il player deve essere capace di uscire dal pad solo
-- tramite un tasto exit e non tramite movimento, quindi lo blocchiamo dentro finche preme una x") the pad hold: everyone
-- in a pad's crew (pad.Order: the leader and the members) is held there. Their player attribute PadHold = the pad's model
-- name tells their client to switch off walking and jumping (StarterPlayerScripts/LobbyPadFade) and the Reset button
-- (ResetGuard); here the server puts a held player who is off the pad anyway (pushed, an exploit, the moment before the
-- attribute arrives) back on the spot where they joined, a little inside the edge. The hold ends only with the X
-- (request "LeavePad": the player is put just off the pad's front edge, like pushOff), the departure (kept until the
-- player has left the lobby, so nobody walks off under the loading cover; ended if the trip is called off), death,
-- leaving the lobby or the game, or the pad no longer taking crews (HEIST OVER, DevPadLocked).
type Hold = { Pad: PadState, At: CFrame, Going: boolean }
local held: { [Player]: Hold } = {}
local leftAt: { [Player]: number } = {} -- when the X let a player off (they are not taken back for a moment)
local LEFT_GRACE = 1 -- s
local HOLD_IN = 1.5 -- studs: the hold spot is at least this far inside the pad's edge
local function release(p: Player)
	held[p] = nil
	if p.Parent and p:GetAttribute("PadHold") ~= nil then
		p:SetAttribute("PadHold", nil)
	end
end
local function holdSpot(pad: PadState, r: BasePart): CFrame
	local cf = pad.Part.CFrame
	local half = pad.Part.Size / 2
	local rel = cf:PointToObjectSpace(r.Position)
	local mx, mz = math.max(0, half.X - HOLD_IN), math.max(0, half.Z - HOLD_IN)
	local inside = Vector3.new(math.clamp(rel.X, -mx, mx), math.max(rel.Y, half.Y + 2.5), math.clamp(rel.Z, -mz, mz))
	return CFrame.new(cf:PointToWorldSpace(inside)) * r.CFrame.Rotation
end
-- may a held player who is off the pad be put back on it (alive, in the lobby, not leaving)?
local function holdable(p: Player): boolean
	return p.Parent ~= nil and not departing[p] and p:GetAttribute("InLobby") == true and alive(p)
end
local function putBack(p: Player, h: Hold)
	local char, r = p.Character, rootOf(p)
	if char and r then
		char:PivotTo(h.At)
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
	end
end
-- after every pad's step: a departing player's hold ends once they are out of the lobby or the trip is called off
local function stepHolds()
	for p, h in held do
		if not p.Parent then
			held[p] = nil
		elseif h.Going and (not departing[p] or p:GetAttribute("InLobby") ~= true) then
			release(p)
		elseif not h.Going and (p:GetAttribute("InLobby") ~= true or not alive(p)) then
			release(p)
		end
	end
end
Players.PlayerRemoving:Connect(function(p)
	pushNoticeAt[p] = nil
	held[p] = nil
	leftAt[p] = nil
end)

local function heldOver(_pad: PadState): boolean
	return heistOver() and not MatchFlow.CanTeleport()
end

local function stepPad(pad: PadState, now: number)
	-- keep the arrival order: the first one is the leader, the first ones on the pad are the ones who go
	local kept: { Player } = {}
	local seen: { [Player]: boolean } = {}
	for _, p in pad.Order do
		if p.Parent and padBlock(p) ~= nil then
			-- (B, 2026-12-20, go-live audit) a heist waits on their REJOIN card, not seen yet (or the join's look still runs):
			-- off the pad until it has shown
			release(p)
			if onPad(pad, p) then
				pushOff(pad, p, padBlock(p))
			end
		elseif p.Parent and onPad(pad, p) then
			table.insert(kept, p)
			seen[p] = true
		elseif p.Parent and held[p] and held[p].Pad == pad and holdable(p) and not (heldOver and heldOver(pad)) then
			-- (A, 2026-12-11, pad hold) off the pad without the X: back on it
			if PAD_WALK then
				-- (A, 2026-12-18) the held walk about the pad now: back to the nearest spot inside it, not where they joined
				local r = rootOf(p)
				if r then
					held[p].At = holdSpot(pad, r)
				end
			end
			putBack(p, held[p])
			table.insert(kept, p)
			seen[p] = true
		end
	end
	for _, p in Players:GetPlayers() do
		if not seen[p] and onPad(pad, p) and now - (leftAt[p] or -math.huge) >= LEFT_GRACE then
			local why = padBlock(p)
			if why then
				pushOff(pad, p, why) -- (B, 2026-12-20, go-live audit) the REJOIN card first
			else
				table.insert(kept, p)
			end
		end
	end
	-- (A-match) a finished heist blocks the pads only where there is no match server to go to (Studio)
	local over = heistOver() and not MatchFlow.CanTeleport()
	local text = "STEP ON TO START"
	local count = 0
	-- (A-match, 2026-11-25) the pad lock: while the leader chooses, only the leader stands here; once the heist is chosen,
	-- only as many as the crew's size. Anybody else is put back off the pad's front edge, with a notice. Studio test:
	-- ReplicatedStorage attribute DevPadLocked = a pad's name puts everybody off that pad.
	if #kept > 0 and not over then
		local limit = if pad.Chosen then capacityOf(pad) else 1
		local devLock = IS_STUDIO and pad.Part.Parent ~= nil and ReplicatedStorage:GetAttribute("DevPadLocked") == pad.Part.Parent.Name
		if devLock then
			limit = 0
		end
		if #kept > limit then
			local leaderName = kept[1].DisplayName
			for i = #kept, limit + 1, -1 do
				pushOff(pad, kept[i], if pad.Chosen and not devLock then "This crew is full: try another pad" else leaderName .. " is choosing the heist: wait for the countdown")
				table.remove(kept, i)
			end
		end
	end
	if #kept == 0 or over then
		if pad.Leader or pad.Chosen or pad.EndsAt then
			resetPad(pad)
		end
		pad.Order = kept
		if over then
			text = "HEIST OVER"
		end
	else
		pad.Order = kept
		setLeader(pad, kept[1])
		if not pad.Chosen then
			-- waiting for the leader's answer
			pad.ChoiceUntil = pad.ChoiceUntil or now + CHOICE_TIME
			count = math.min(#kept, capacityOf(pad))
			text = "CHOOSING THE HEIST"
			if now >= (pad.ChoiceUntil :: number) then
				pad.Chosen = true
				pad.Map = DifficultyConfig.DefaultMap -- no answer: the Casino on NORMAL (or the running match)
				pad.Difficulty = DifficultyConfig.DefaultDifficulty
				-- (A, 2026-11-30, heist save slots) no answer: the heist the leader played last goes on (the slot the window showed
				-- picked when it opened: HeistSave.Latest), else a new heist as before
				local padPlan: any = pad
				padPlan.Plan = nil
				local idle = pad.Leader
				if idle and idle.Parent and HeistSave.IsOn() and not modeForced() then
					local okLast, lastSlot = pcall(HeistSave.Latest, idle)
					local goOn: any = if okLast and lastSlot then HeistSave.Plan(idle, lastSlot) else nil
					if goOn and goOn.Kind == "resume" then
						padPlan.Plan = goOn
						pad.Map, pad.Difficulty = goOn.Save.Map, goOn.Save.Diff
					end
				end
				pad.EndsAt = now + COUNTDOWN
				local leader = pad.Leader
				if leader and leader.Parent then
					remote:FireClient(leader, "ChooseCancel")
				end
			end
		end
		if pad.Chosen then
			local cap = capacityOf(pad)
			count = math.min(#kept, cap)
			local full = count >= cap
			if full and not pad.Full then
				-- the crew is complete: no need to wait
				pad.EndsAt = math.min(pad.EndsAt or math.huge, now + FULL_COUNTDOWN)
			elseif not full and pad.Full then
				pad.EndsAt = now + COUNTDOWN
			end
			pad.Full = full
			pad.EndsAt = pad.EndsAt or now + COUNTDOWN
			local left = (pad.EndsAt :: number) - now
			if left <= 0 then
				local going: { Player } = {}
				for i = 1, count do
					going[i] = kept[i]
				end
				local map, diff = pad.Map, pad.Difficulty
				local plan = (pad :: any).Plan -- (A, 2026-11-30, heist save slots)
				resetPad(pad)
				count = 0
				text = "GO!"
				depart(going, map, diff, cap, plan)
			else
				text = "GO IN " .. tostring(math.ceil(left))
			end
		end
	end
	-- (Agent A, 2026-11-22, feedback cues) every player on this pad knows it: PadName = the pad's model, PadSlot = their
	-- place in the arrival order (past the capacity = not in this crew), for the client's "YOU'RE IN" / "PAD FULL" chip
	local padName = if pad.Part.Parent then pad.Part.Parent.Name else "Pad"
	local listed: { [Player]: boolean } = {}
	for i, p in pad.Order do
		listed[p] = true
		if p:GetAttribute("PadName") ~= padName then
			p:SetAttribute("PadName", padName)
		end
		if p:GetAttribute("PadSlot") ~= i then
			p:SetAttribute("PadSlot", i)
		end
	end
	for p in ((pad :: any).Shown or {}) :: { [Player]: boolean } do
		if not listed[p] and p.Parent and p:GetAttribute("PadName") == padName then
			p:SetAttribute("PadName", nil)
			p:SetAttribute("PadSlot", nil)
		end
	end
	;(pad :: any).Shown = listed
	-- (A, 2026-12-11, pad hold) the crew is held; whoever left it is let go (a departing one only once out of the lobby)
	local holding = not (heistOver() and not MatchFlow.CanTeleport())
	for _, p in pad.Order do
		local h = held[p]
		if holding and (not h or h.Pad ~= pad) then
			local r = rootOf(p)
			if r then
				held[p] = { Pad = pad, At = holdSpot(pad, r), Going = false }
				p:SetAttribute("PadHold", padName)
			end
		elseif not holding and h then
			release(p)
		end
	end
	for p, h in held do
		if h.Pad == pad and not listed[p] and not h.Going then
			if departing[p] and p:GetAttribute("InLobby") == true then
				h.Going = true
			else
				release(p)
			end
		end
	end
	local cap = capacityOf(pad)
	if count ~= pad.LastCount or cap ~= pad.LastCap then
		pad.LastCount = count
		pad.LastCap = cap
		pad.Part:SetAttribute("Count", count)
		if pad.Count then
			pad.Count.Text = tostring(count) .. "/" .. tostring(cap)
		end
	end
	if text ~= pad.LastTimer then
		pad.LastTimer = text
		pad.Part:SetAttribute("EndsAt", if pad.EndsAt then workspace:GetServerTimeNow() + (pad.EndsAt - now) else 0)
		if pad.Timer then
			pad.Timer.Text = text
		end
	end
	stepMode(pad)
end

-- the match is set: an open window switches to it (the leader then picks only the players)
DifficultySystem.OnLock(function(map: string, diff: string)
	-- (B, 2026-11-27, release review #9) only where the lock binds the pads (modeForced): a public lobby's open windows stay free
	if MATCH or not MatchFlow.CanTeleport() then
		remote:FireAllClients("Match", map, diff)
	end
end)

remote.OnServerEvent:Connect(function(player: Player, kind: unknown, arg: unknown, mapArg: unknown, diffArg: unknown, slotArg: unknown)
	if kind == "DevDepart" and IS_STUDIO then
		-- (B, 2026-12-20, rejoin fix review) the tester's shortcut (DevSkipMenu / MenuPlay) counts as the REJOIN card seen:
		-- never refused by its pad guard (the client is still in its menu state there)
		player:SetAttribute("RejoinSeen", true)
		player:SetAttribute("RejoinWait", nil)
		depart({ player })
	elseif kind == "DeleteSave" and typeof(arg) == "number" and arg == arg and HeistSave.IsOn() then
		-- (A, 2026-11-30, heist save slots) the window's DELETE SAVE (asked twice on the client): the slot empties, the window gets the slots again
		if player:GetAttribute("InLobby") == true then
			HeistSave.Delete(player, math.floor(arg))
			remote:FireClient(player, "Saves", HeistSave.Summary(player))
		end
	elseif kind == "LeavePad" then
		-- (A, 2026-12-11, pad hold) the X of the pad's window or bar: only a held player in the lobby who is not leaving
		local h = held[player]
		local now = os.clock()
		if h and not h.Going and not departing[player] and player:GetAttribute("InLobby") == true and now - (leftAt[player] or -math.huge) >= 0.5 then
			leftAt[player] = now
			local pad = h.Pad
			local i = table.find(pad.Order, player)
			if i then
				table.remove(pad.Order, i)
			end
			release(player)
			if onPad(pad, player) then
				pushOff(pad, player, nil)
			end
		end
	elseif kind == "SetSize" and typeof(arg) == "number" and arg == arg then
		-- only the leader of a pad that is still waiting for its answer
		local size = math.clamp(math.floor(arg), 1, MAX_CREW)
		for _, pad in pads do
			if pad.Leader == player and not pad.Chosen and onPad(pad, player) then
				-- the map and difficulty: the running ones, else an open map and a difficulty this leader has unlocked
				local forced = modeForced() -- (B, 2026-11-27, save data v2: kept for the LastPad save below)
				if forced then -- (B, 2026-11-27, release review #9: was IsLocked)
					pad.Map, pad.Difficulty = DifficultyConfig.CurrentMap().Id, DifficultyConfig.Current().Id
				else
					local map = if typeof(mapArg) == "string" and DifficultyConfig.IsOpenMap(mapArg) then mapArg else DifficultyConfig.DefaultMap
					pad.Map = map
					pad.Difficulty = DifficultySystem.Allowed(player, map, if typeof(diffArg) == "string" then diffArg else nil)
				end
				-- (A, 2026-11-30, heist save slots) the slot named by the leader: one that holds a heist continues it (its own map and
				-- difficulty; the crew size stays the leader's choice: the heist adapts), an empty one starts a new heist there
				;(pad :: any).Plan = nil
				if HeistSave.IsOn() and not forced then
					local plan = HeistSave.Plan(player, if typeof(slotArg) == "number" and slotArg == slotArg then slotArg else nil)
					if plan.Kind == "refuse" then
						LoopState.Notify(player, tostring(plan.Why), "bad")
						break
					end
					;(pad :: any).Plan = plan
					if plan.Kind == "resume" then
						pad.Map, pad.Difficulty = plan.Save.Map, plan.Save.Diff
					end
				end
				pad.Chosen = true
				pad.Full = false
				pad.Part:SetAttribute("Capacity", size)
				pad.EndsAt = os.clock() + COUNTDOWN
				-- (B, 2026-11-27, save data v2) the leader's own choice is remembered on the account for the next pad they lead
				-- (only marks the profile dirty; the travel save writes it); a forced (running) mode is not their choice
				if not forced and pad.Map and pad.Difficulty then
					pcall(PlayerData.SetLastPad, player, pad.Map :: string, pad.Difficulty :: string, size)
				end
				break
			end
		end
	end
end)

-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup) the REJOIN card's continue (ServerScriptService/RejoinOfferService):
-- the player's saved heist goes on, alone, as a pad would start it (depart with the save's plan: a match server of its own on
-- Roblox servers, this server's heist in Studio). Returns true, or false and why ("gone" = no saved heist to go on).
local continueFn = Instance.new("BindableFunction")
continueFn.Name = "ContinueSave"
continueFn.OnInvoke = function(player: Player): (boolean, string?)
	if MATCH or not saveEngine() then
		return false, "gone"
	end
	if not player.Parent or player:GetAttribute("InLobby") ~= true or departing[player] or held[player] ~= nil
		or player:GetAttribute("PadName") ~= nil or LifeSystem.IsStarted(player) then
		return false, "Step off the pad first"
	end
	local currentId = (HeistSave :: any).CurrentId
	if not MatchFlow.CanTeleport() and (LoopState.GetCrew() ~= 0 or heistOver() or next(departing) ~= nil
		or (type(currentId) == "function" and currentId() ~= nil)) then
		-- Studio: a save goes on only on a fresh server (review 2026-12-20: nobody else on their way into this server's heist either)
		return false, "This server's heist has started: stop the test and press Play again"
	end
	local okL, slot = pcall(HeistSave.Latest, player)
	local plan: any = if okL and type(slot) == "number" then HeistSave.Plan(player, slot) else nil
	if typeof(plan) ~= "table" or plan.Kind ~= "resume" or type(plan.Save) ~= "table" then
		return false, "gone"
	end
	local map = plan.Save.Map
	if ModeConfig.Enabled and typeof(map) == "string" and xmasMode(ModeConfig.ForMap(map, nil)) then
		return false, "gone" -- never in a Christmas mode (no save is made there either)
	end
	plan.Popup = true
	-- (review 2026-12-20) the mark is this attempt's: an older attempt's timer never clears a newer one; long enough for
	-- MatchFlow's late teleport retries (a late give-up past it would put the player in a fresh heist here)
	local token = {}
	continuing[player] = token
	task.delay(300, function()
		if continuing[player] == token then
			continuing[player] = nil
		end
	end)
	depart({ player }, map, plan.Save.Diff, 1, plan, nil)
	return true
end
continueFn.Parent = script

-- ===== match server (A-match, 2026-11-25, record A-2026-11-25-match-flow) =====
-- A crew's reserved server (Systems/MatchFlow): no lobby and no pads here. Arrivals wait under their loading cover
-- (MainMenu) at the spawn; the crew goes in together once everyone expected is here, or BARRIER s after the first
-- arrival with whoever came (vault: Parties and Group Teleports, an arrival barrier). A later member (a slow device, a
-- rejoin) goes in alone. Anybody who is not of this crew, or who arrives after the heist ended, goes back to the lobby
-- (default deny).
local released = false
local firstAt: number? = nil
local matchMap, matchDiff = DifficultyConfig.DefaultMap, DifficultyConfig.DefaultDifficulty
local matchGameMode: string? = nil -- (B, 2026-12-17) the record's game mode (nil: the map's default)

local function sendBack(p: Player, text: string)
	LoopState.Notify(p, text, "bad")
	task.spawn(function()
		if not MatchFlow.SendToLobby({ p }, nil) and p.Parent and MatchFlow.CanTeleport() then
			p:Kick(text)
		end
	end)
end

-- the mode: the record's (checked at the pad); a hint only as far as its leader has unlocked it
local function settleMode(info: any)
	local map = if DifficultyConfig.IsOpenMap(info.Map) then info.Map else DifficultyConfig.DefaultMap
	local diff = if DifficultyConfig.ById[info.Diff] then info.Diff else DifficultyConfig.DefaultDifficulty
	if info.Source == "hint" then
		local leader = Players:GetPlayerByUserId(info.Leader)
		diff = if leader then DifficultySystem.Allowed(leader, map, diff) else DifficultyConfig.DefaultDifficulty
	end
	matchMap, matchDiff = map, diff
	matchGameMode = if ModeConfig.IsMode(info.Mode) then info.Mode else nil -- (B, 2026-12-17)
end

local function arrive(p: Player)
	local info = MatchFlow.Resolve(p)
	if not p.Parent then
		return
	end
	if not info then
		sendBack(p, "This heist has ended: back to the lobby")
		return
	end
	if #info.Members > 0 and not table.find(info.Members, p.UserId) then
		sendBack(p, "This heist belongs to another crew")
		return
	end
	if heistOver() then
		sendBack(p, "This heist is over: back to the lobby")
		return
	end
	waiting[p] = true
	if released then
		localDepart({ p }, matchMap, matchDiff, nil, matchGameMode) -- a late member, or one coming back, joins the running heist
	else
		firstAt = firstAt or os.clock()
	end
end

local function stepMatch(now: number)
	local info = MatchFlow.Info()
	if released or not firstAt or not info then
		return
	end
	local here: { Player } = {}
	for p in waiting do
		if p.Parent then
			table.insert(here, p)
		end
	end
	local expected = if #info.Members > 0 then #info.Members else info.Size
	if #here < expected and now - (firstAt :: number) < BARRIER then
		return
	end
	-- (B, 2026-12-17, CHRISTMAS) MapBoot still deciding the map (MountedMap ""): the crew waits for it, since the map,
	-- the game mode and the spawn come from it (MapBoot always ends with a map; 60 s more at most, then Lock waits)
	if ModeConfig.Enabled and MapRoot.Id() == nil and now - (firstAt :: number) < BARRIER + 60 then
		return
	end
	local xmasHere = ModeConfig.IsXmas() or xmasMode(info.Mode) -- (B, 2026-12-17) no heist save slot in a Christmas mode
	-- (A, 2026-11-30, heist save slots) the slot its leader named at the pad (the record's, or the hints'): a heist that goes
	-- on needs the leader's saves, so the crew waits for them to load (20 s more at most). No leader here, or a slot that
	-- cannot go on: a new heist, as before.
	local plan: any = nil
	if saveEngine() and info.Slot and not xmasHere then -- (B, 2026-12-20, rejoin popup: saveEngine, was IsOn; the user's OK to edit without A)
		local leader = Players:GetPlayerByUserId(info.Leader)
		if leader and waiting[leader] then
			-- (B, 2026-12-20, rejoin popup review) popup mode: a slot here is always a REJOIN card's continue, which waits
			-- longer for the leader's saves (a lobby travel save retried in the background holds the lock): else a fresh,
			-- unsaved heist would start in its place
			if PlayerData.GetSaves(leader) == nil and now - (firstAt :: number) < BARRIER + (if popupOnly() then 40 else 20) then -- (go-live audit: 40, so 70 s stays under the match client's 75 s cover fallback)
				return
			end
			local okPlan, made = pcall(HeistSave.Plan, leader, info.Slot)
			plan = if okPlan and typeof(made) == "table" and made.Kind ~= "refuse" then made else nil
		end
	end
	-- (B, 2026-12-20, record B-2026-12-20-xmas-build; the user's U1 / U2) SANTA'S CHALLENGE: the daily ticket is enforced
	-- here (Systems/XmasTicket.SettleMatch): the crew waits for its saves (20 s more at most), then plays the Challenge only
	-- with a ticket holder among it, otherwise Blitz with a notice (a holder left during the hop)
	if xmasHere and info.Mode == "Challenge" then
		local Ticket = xmasTicket()
		if Ticket and not Ticket.SavesReady(here) and now - (firstAt :: number) < BARRIER + 20 then
			return
		end
	end
	released = true
	settleMode(info)
	if matchGameMode == "Challenge" then -- (B, 2026-12-20)
		local Ticket = xmasTicket()
		local okSettle, settled = pcall(function()
			return if Ticket then Ticket.SettleMatch(here) else "Blitz"
		end)
		matchGameMode = if okSettle and settled == "Challenge" then "Challenge" else "Blitz" -- fail closed
	end
	if xmasMode(matchGameMode) or ModeConfig.IsXmas() then
		plan = nil -- (B, 2026-12-17) no heist save slot in a Christmas mode
	end
	if plan and plan.Kind == "resume" then
		matchMap, matchDiff = plan.Save.Map, plan.Save.Diff -- the saved heist's own mode
	end
	table.sort(here, function(a, b) -- the record's order (its leader first) for the intro's seats
		return (table.find(info.Members, a.UserId) or 99) < (table.find(info.Members, b.UserId) or 99)
	end)
	localDepart(here, matchMap, matchDiff, plan, matchGameMode)
end

if MATCH then
	Players.PlayerAdded:Connect(function(p)
		task.spawn(arrive, p)
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(arrive, p)
	end
end

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.2 then
		return
	end
	acc = 0
	local now = os.clock()
	if MATCH then
		stepMatch(now)
		return
	end
	for _, pad in pads do
		stepPad(pad, now)
	end
	stepHolds() -- (A, 2026-12-11, pad hold)
end)
