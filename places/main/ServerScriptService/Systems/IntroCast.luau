--!strict
-- IntroCast (Agent A, 2026-11-18): the server side of the intro story cutscene (user brief 2026-11-18; vault note
-- "Weekend Heist - Intro Story Cutscene"). LobbyService calls IntroCast.Begin(crew) when a pad's crew leaves for the heist.
--   * Cast: four seats, picked ONCE here so every client of the crew sees the same four in the same roles.
--       1. the crew's real players, in pad order (a copy of their character as it looks now);
--       2. avatars of random friends of those players, taken in turn from each player's list, never twice, never
--          somebody who is in this server. They are scene extras: nobody is invited or notified;
--       3. default robbers (ReplicatedStorage.Assets.Intro) for every seat still empty at Cast.Deadline, or at once when
--          Roblox gives no friends or no avatar. A slow or failed avatar never holds the game back.
--   * Scene state: a Folder in ReplicatedStorage.IntroScenes with the seat models (Seat1..4) and the attributes Crew
--     (user ids), Ready (the cast is complete), StartAt (server time of the first frame, 0 = not yet), Length, SkipAt
--     (server time the skip was voted, 0 = none), Votes, Need. The clients draw everything from StartAt.
--   * Clock: each client says "Ready" when its loading cover can lift; the scene starts StartLead s after the last one
--     (or ReadyWait s after the first, so one slow client can't hold the others).
--   * Skip (user 2026-11-18: majority): "Skip", true / false from a crew member; with more than half of the crew's
--     real players the scene ends for the whole crew at once. Votes are checked (crew only, scene running) and rate-limited.
--   * Nothing here touches money, tokens, upgrades or the game clock: the players are still "in the menu" for every
--     game system until MainMenu's start (their client sends "Started" as before).
-- Studio only: no scene on the test shortcuts (ReplicatedStorage attribute DevSkipMenu, the player attribute MenuPlay set
-- by a test, or DevSkipIntro), so automated tests go straight in; DevIntro = true plays it on those shortcuts too;
-- DevIntroDefaults = true casts default robbers in place of friends. DevCastRobbers = true (B, 2026-12-01, trailer filming)
-- casts four default robbers: no players, no friends (EndingService does the same).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local IntroConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Intro"):WaitForChild("IntroConfig"))
local CAST = IntroConfig.Cast
local IS_STUDIO = RunService:IsStudio()

-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue) who has seen the scene: the saved Seen flag, or a finished tutorial
-- (accounts from before the flag saw the scene at their first heist). PlayerData is required on first use.
local PlayerData: any = nil
local function seenIt(p: Player): boolean
	if PlayerData == nil then
		local mod = script.Parent:FindFirstChild("PlayerData")
		local ok, res = pcall(require, mod)
		PlayerData = if ok and res then res else false
	end
	if not PlayerData then
		return false
	end
	local ok, seen = pcall(function()
		if PlayerData.IsSeen(p, IntroConfig.SeenFlag) then
			return true
		end
		local prof = PlayerData.Get(p)
		return prof ~= nil and typeof(prof.Tutorial) == "number" and prof.Tutorial >= 1
	end)
	return ok and seen == true
end
-- "First" when somebody in the crew has not seen it, else "Repeat" (Studio: DevIntroCut forces First / Repeat / Full)
local function pickCut(crew: { Player }): string
	if IS_STUDIO then
		local dev = ReplicatedStorage:GetAttribute("DevIntroCut")
		if dev == "First" or dev == "Repeat" or dev == "Full" then
			return dev
		end
	end
	if #crew == 0 then
		return "First"
	end
	for _, p in crew do
		if not seenIt(p) then
			return "First"
		end
	end
	return "Repeat"
end

local IntroCast = {}
-- (Agent B, 2026-11-18, record B-2026-11-18-victory-cutscene) every intro's cast, in order, for the victory cutscene: the
-- ending shows the same four. { Crew = { user ids }, Seats = { [seat] = { Kind = "Player" | "Friend" | "Default", UserId } } }
IntroCast.Casts = {} :: { { Crew: { number }, Seats: { { Kind: string, UserId: number } } } }

local scenesFolder = Instance.new("Folder")
scenesFolder.Name = "IntroScenes"
scenesFolder.Parent = ReplicatedStorage

local remote = Instance.new("RemoteEvent")
remote.Name = "Intro"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local defaults = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Intro")

type Scene = {
	Folder: Folder,
	Crew: { Player },
	Ready: { [Player]: boolean },
	Votes: { [Player]: boolean },
	LastVote: { [Player]: number },
	StartAt: number,
	FirstReady: boolean,
	Done: boolean,
}
local scenes: { [string]: Scene } = {}
local count = 0
local rng = Random.new()

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

-- ===== avatars =====
local function tidy(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("ForceField") or d:IsA("Tool") then
			d:Destroy()
		end
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Anchored = true
		model.PrimaryPart = root
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		hum.RequiresNeck = false
		hum.BreakJointsOnDeath = false
	end
end

local function isR15(model: Model?): boolean
	local hum = model and model:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.RigType == Enum.HumanoidRigType.R15 and (model :: Model):FindFirstChild("HumanoidRootPart") ~= nil
end

-- a friend's (or an R6 player's) avatar as an R15 model; nil when Roblox does not give it
local function fromUser(userId: number): Model?
	if userId <= 0 then
		return nil
	end
	local ok, model = pcall(function()
		local desc = Players:GetHumanoidDescriptionFromUserIdAsync(userId)
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	if ok and typeof(model) == "Instance" and model:IsA("Model") and isR15(model) then
		tidy(model)
		return model
	end
	return nil
end

-- a real player: a copy of the character as it looks now (nothing of the real one changes)
local function fromPlayer(player: Player): Model?
	local char = player.Character
	if char and isR15(char) then
		local was = char.Archivable
		char.Archivable = true
		local ok, copy = pcall(function()
			return char:Clone()
		end)
		char.Archivable = was
		if ok and copy then
			tidy(copy)
			return copy
		end
	end
	return fromUser(player.UserId)
end

local function friendsOf(userId: number): { number }
	local ids: { number } = {}
	if userId <= 0 then
		return ids
	end
	pcall(function()
		local pages = Players:GetFriendsAsync(userId)
		for page = 1, CAST.FriendPages do
			for _, item in pages:GetCurrentPage() do
				if typeof(item) == "table" and typeof(item.Id) == "number" then
					table.insert(ids, item.Id)
				end
			end
			if pages.IsFinished or page == CAST.FriendPages then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	return ids
end

-- (Agent B, 2026-11-18) the ending builds its copies the same way
IntroCast.FromPlayer = fromPlayer
IntroCast.FromUser = fromUser

-- ===== the scene's life =====
local function close(scene: Scene)
	if scene.Done then
		return
	end
	scene.Done = true
	scenes[scene.Folder.Name] = nil
	scene.Folder:Destroy()
end

-- (A, 2026-12-15, record A-2026-12-14-match-scene-light) Main builds the mountain in the background since 2026-12-15 (its
-- server-only attribute MountainBuilt): the scene's clock waits for it, so the scene shows the whole mountain from its first
-- shot (the clients' loading cover stays up meanwhile: "Go" waits for StartAt)
local buildWait: { [any]: boolean } = {}
local function mountainBuilt(): boolean
	local main = game:GetService("ServerScriptService"):FindFirstChild("Main")
	return main == nil or main:GetAttribute("MountainBuilt") ~= false
end

local function start(scene: Scene)
	if scene.Done or scene.StartAt > 0 then
		return
	end
	if not mountainBuilt() then
		if not buildWait[scene] then
			buildWait[scene] = true
			task.spawn(function()
				local t0 = os.clock()
				while not mountainBuilt() and os.clock() - t0 < 30 do
					task.wait(0.05)
				end
				buildWait[scene] = nil
				start(scene)
			end)
		end
		return
	end
	-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue) the cut, set before StartAt (the clients read it with StartAt);
	-- from now on the crew has seen the scene
	local cutName = pickCut(scene.Crew)
	local cut = (IntroConfig.Cuts :: any)[cutName]
	local length = if cut then cut.Length else IntroConfig.Length
	scene.Folder:SetAttribute("Cut", if cut then cutName else "")
	scene.Folder:SetAttribute("Length", length)
	if PlayerData then
		for _, p in scene.Crew do
			pcall(PlayerData.MarkSeen, p, IntroConfig.SeenFlag)
		end
	end
	scene.StartAt = serverNow() + CAST.StartLead
	scene.Folder:SetAttribute("StartAt", scene.StartAt)
	-- (A, 2026-12-11) the skip's need for the crew as it is now (somebody may have left during the wait)
	scene.Folder:SetAttribute("Need", IntroConfig.VotesNeeded(#scene.Crew))
	task.delay(CAST.StartLead + length + CAST.Keep, close, scene)
end

-- (A, 2026-12-11, record A-2026-12-11-double-loading-trailer) ReadyWait s after the first "Ready": the scene starts if one of
-- the crew still here is ready. If the ready ones have left meanwhile, nobody is waiting: the next "Ready" arms it again
-- (and checkStart starts it as soon as everybody still here is ready).
local function readyTimer(scene: Scene)
	if scene.Done or scene.StartAt > 0 then
		return
	end
	for _, p in scene.Crew do
		if scene.Ready[p] then
			start(scene)
			return
		end
	end
	scene.FirstReady = false
end

local function checkStart(scene: Scene)
	if scene.Done or scene.StartAt > 0 or scene.Folder:GetAttribute("Ready") ~= true then
		return
	end
	-- everybody still here is ready: go (a slow client is covered by the ReadyWait timer of the first "Ready")
	if #scene.Crew == 0 then
		return
	end
	for _, p in scene.Crew do
		if not scene.Ready[p] then
			return
		end
	end
	start(scene)
end

local function tally(scene: Scene)
	if scene.Done or scene.StartAt <= 0 or (scene.Folder:GetAttribute("SkipAt") :: number) > 0 then
		return
	end
	local votes = 0
	for _, p in scene.Crew do
		if scene.Votes[p] then
			votes += 1
		end
	end
	local need = IntroConfig.VotesNeeded(#scene.Crew)
	scene.Folder:SetAttribute("Votes", votes)
	scene.Folder:SetAttribute("Need", need)
	if votes >= need then
		scene.Folder:SetAttribute("SkipAt", serverNow() + 0.15)
	end
end

local function cast(scene: Scene)
	local folder = scene.Folder
	local crew = table.clone(scene.Crew)
	local seats: { [number]: Model } = {}
	local filled = 0
	local finished = false
	local function finish()
		if finished then
			return
		end
		finished = true
		if not folder.Parent then
			return
		end
		for i = 1, IntroConfig.Seats do
			if not seats[i] then
				local d = defaults:FindFirstChild("Robber" .. i) or defaults:FindFirstChildWhichIsA("Model")
				if d and d:IsA("Model") then
					local m = d:Clone()
					m.Name = "Seat" .. i
					m:SetAttribute("Kind", "Default")
					m:SetAttribute("UserId", 0)
					seats[i] = m
					m.Parent = folder
				end
			end
		end
		-- (Agent B, 2026-11-18) remembered for the ending (EndingService reads IntroCast.Casts)
		local rec = { Crew = {} :: { number }, Seats = {} :: { { Kind: string, UserId: number } } }
		for _, p in crew do
			table.insert(rec.Crew, p.UserId)
		end
		for i = 1, IntroConfig.Seats do
			local m = seats[i]
			local kind, uid = if m then m:GetAttribute("Kind") else nil, if m then m:GetAttribute("UserId") else nil
			rec.Seats[i] = { Kind = if typeof(kind) == "string" then kind else "Default", UserId = if typeof(uid) == "number" then uid else 0 }
		end
		table.insert(IntroCast.Casts, rec)
		folder:SetAttribute("Ready", true)
		checkStart(scene)
	end
	local function put(i: number, model: Model, kind: string, userId: number)
		if finished or seats[i] or not folder.Parent then
			model:Destroy()
			return
		end
		model.Name = "Seat" .. i
		model:SetAttribute("Kind", kind)
		model:SetAttribute("UserId", userId)
		seats[i] = model
		model.Parent = folder
		filled += 1
		if filled >= IntroConfig.Seats then
			finish()
		end
	end
	task.delay(CAST.Deadline, finish)

	-- Studio only (B, 2026-12-01, record B-2026-12-01-trailer-v2-intro-crew-fix): four default robbers, nobody's avatar
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevCastRobbers") == true then
		finish()
		return
	end

	-- 1. the real players
	for i, p in crew do
		task.spawn(function()
			local m = fromPlayer(p)
			if m then
				put(i, m, "Player", p.UserId)
			end
		end)
	end
	if #crew >= IntroConfig.Seats then
		return
	end
	-- Studio only: DevIntroDefaults = true leaves the friends out, to see the default robbers
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevIntroDefaults") == true then
		finish()
		return
	end

	-- 2. friends of the crew, in turn from each player's list
	local lists: { { number } } = {}
	local pending = #crew
	for idx, p in crew do
		lists[idx] = {}
		task.spawn(function()
			local l = friendsOf(p.UserId)
			rng:Shuffle(l)
			lists[idx] = l
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < CAST.FriendsTimeout do
		task.wait(0.05)
	end
	local used: { [number]: boolean } = {}
	for _, p in crew do
		used[p.UserId] = true
	end
	local function candidate(from: number): number?
		for k = 0, #crew - 1 do
			local l = lists[(from + k - 1) % #crew + 1]
			while #l > 0 do
				local id = table.remove(l) :: number
				if not used[id] and Players:GetPlayerByUserId(id) == nil then
					used[id] = true -- never twice, also when two players share the friend
					return id
				end
			end
		end
		return nil
	end
	for seat = #crew + 1, IntroConfig.Seats do
		task.spawn(function()
			for _ = 1, CAST.TriesPerSeat do
				if finished or seats[seat] then
					return
				end
				local id = candidate((seat - #crew - 1) % #crew + 1)
				if not id then
					break
				end
				local m = fromUser(id)
				if m then
					put(seat, m, "Friend", id)
					return
				end
			end
			-- no friend for this seat: when every other seat is settled too, don't wait for the deadline
			filled += 1
			if filled >= IntroConfig.Seats then
				finish()
			end
		end)
	end
end

-- crew: the players of one pad, in pad order (at most IntroConfig.Seats are used)
function IntroCast.Begin(crew: { Player })
	if not IntroConfig.Enabled or #crew == 0 then
		return
	end
	-- (B, 2026-12-17, Christmas update, record B-2026-12-17-xmas-m1-foundations) the casino's story intro: not in a
	-- Christmas mode (Shared/Christmas/ModeConfig StoryIntro)
	local ModeConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("ModeConfig"))
	if ModeConfig.Enabled and not ModeConfig.Current().StoryIntro then
		return
	end
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevIntro") ~= true then
		if ReplicatedStorage:GetAttribute("DevSkipIntro") == true or ReplicatedStorage:GetAttribute("DevSkipMenu") == true then
			return
		end
		for _, p in crew do
			if p:GetAttribute("MenuPlay") == true then
				return
			end
		end
	end
	local list: { Player } = {}
	local ids: { string } = {}
	for i, p in crew do
		if i <= IntroConfig.Seats and p.Parent then
			table.insert(list, p)
			table.insert(ids, tostring(p.UserId))
		end
	end
	if #list == 0 then
		return
	end
	count += 1
	local folder = Instance.new("Folder")
	folder.Name = "Scene" .. count
	folder:SetAttribute("Crew", table.concat(ids, ","))
	folder:SetAttribute("Length", IntroConfig.Length)
	folder:SetAttribute("Ready", false)
	folder:SetAttribute("StartAt", 0)
	folder:SetAttribute("SkipAt", 0)
	folder:SetAttribute("Votes", 0)
	folder:SetAttribute("Need", IntroConfig.VotesNeeded(#list))
	folder.Parent = scenesFolder
	local scene: Scene = { Folder = folder, Crew = list, Ready = {}, Votes = {}, LastVote = {}, StartAt = 0, FirstReady = false, Done = false }
	scenes[folder.Name] = scene
	task.spawn(cast, scene)
	-- no client ever got ready (all of them failed or left): the scene goes. (A, 2026-12-11, record
	-- A-2026-12-11-double-loading-trailer) 130 s, was 40: a client now says "Ready" only once its map and light are in under
	-- the cover (MainMenu.enterHeist: about 116 s at worst on a slow device), not before that wait. A scene somebody is
	-- ready for is left to its ReadyWait timer (readyTimer), which starts it or clears FirstReady.
	task.delay(130, function()
		while not scene.Done and scene.StartAt <= 0 and scene.FirstReady do
			task.wait(1)
		end
		if not scene.Done and scene.StartAt <= 0 then
			close(scene)
		end
	end)
end

remote.OnServerEvent:Connect(function(player: Player, what: unknown, name: unknown, flag: unknown)
	if typeof(what) ~= "string" or typeof(name) ~= "string" then
		return
	end
	local scene = scenes[name]
	if not scene or scene.Done or not table.find(scene.Crew, player) then
		return
	end
	if what == "Ready" then
		if scene.StartAt > 0 or scene.Ready[player] then
			return
		end
		scene.Ready[player] = true
		if not scene.FirstReady then
			scene.FirstReady = true
			task.delay(CAST.ReadyWait, readyTimer, scene)
		end
		checkStart(scene)
	elseif what == "Skip" then
		if scene.StartAt <= 0 or serverNow() < scene.StartAt + (if #scene.Crew <= 1 then 0 else IntroConfig.Skip.After) - 0.5 then -- (A, 2026-12-16) solo: from the first frame
			return
		end
		local now = os.clock()
		if now - (scene.LastVote[player] or 0) < IntroConfig.Skip.VoteGap then
			return
		end
		scene.LastVote[player] = now
		scene.Votes[player] = flag == true
		tally(scene)
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	for _, scene in scenes do
		local i = table.find(scene.Crew, player)
		if i then
			-- the robber stays in the scene; the player no longer counts for the start or the vote
			table.remove(scene.Crew, i)
			scene.Ready[player] = nil
			scene.Votes[player] = nil
			scene.LastVote[player] = nil
			if #scene.Crew == 0 then
				close(scene)
			elseif scene.StartAt <= 0 then
				checkStart(scene)
			else
				tally(scene)
			end
		end
	end
end)

return IntroCast
