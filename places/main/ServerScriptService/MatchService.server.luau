--!strict
-- MatchService (Agent A, 2026-11-25, record A-2026-11-25-match-flow). The server side of one match per reserved server
-- (Systems/MatchFlow) and of RETURN TO SPAWN. LobbyService keeps the pads, the departures and the match server's arrival
-- barrier; this script keeps the rest:
--   * Every server: when the heist ends (LoopState Completed: the victory; LifeSystem game over) the rejoin cache is
--     emptied (user: "la partita anche se è vinta quando il player rientra per rigiocare si deve resettare la partita").
--   * A lobby (a public server, not Studio): a player who joins with a fresh rejoin record ("u_<userId>", written when they
--     dropped out of a running match less than Economy.RejoinSeconds ago) whose match server is still alive is sent back
--     to it (user: "back to their match"); RejoinCache there gives tools, bag and upgrades back. Players who came from a
--     match on purpose (teleport data WH_ToLobby) are never sent back.
--     (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; the user's OK to edit without waiting for A) with
--     ReleaseFlags.RejoinPopup on, nobody is sent back by themselves: ServerScriptService/RejoinOfferService asks first (the
--     REJOIN card, X = never back). The WH_ToLobby branch still clears the record.
--   * A match server: beats its record every MatchFlow.Beat s; a crew member who drops out mid-match gets a rejoin record
--     (not one who left on purpose); at the end the record is "Finished", the rejoin records go, and after the results
--     screen everyone still here goes back to a public lobby together (RETURN_AFTER s, with a notice NOTICE_AT s
--     before). RETURN TO LOBBY (game over and victory screens, settings) sends that player at once; there is no PLAY AGAIN
--     (user 2026-11-25). Closing early: "Closed".
--   * RETURN TO SPAWN (user: "è solo in partita, il player viene teletrasportato davanti tra la burn machine e la montagna
--     di soldi guardando la montagna di soldi"): Remotes.ReturnToSpawn, client -> server ("Go"). The server checks: in the
--     heist (LifeSystem started), not out, not downed, the heist not over, no entrance cutscene running, a COOLDOWN s
--     cooldown; then the character goes to a free slot of the SpawnLocation (between the burn machine and the mountain),
--     facing the mountain. Server -> client: ("Done", cooldown), ("Wait", seconds), ("No", reason).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local MatchFlow = require(Systems:WaitForChild("MatchFlow"))
local LoopState = require(Systems:WaitForChild("LoopState"))
local LifeSystem = require(Systems:WaitForChild("LifeSystem"))
local RejoinCache = require(Systems:WaitForChild("RejoinCache"))
local CrewStats = require(Systems:WaitForChild("CrewStats"))
local CrewReturn = require(Systems:WaitForChild("CrewReturn")) -- (B, 2026-11-29) the crew leaves together
local ReleaseFlags = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any -- (B, 2026-12-20) the REJOIN card

local COOLDOWN = 3 -- s between two RETURN TO SPAWN (user 2026-11-25: "un timer massimo di 3 secondi basti, ma non farlo visibile")
local RETURN_AFTER = 45 -- s the results screen stays before a match server sends everyone back to the lobby
local NOTICE_AT = 10 -- s before that, a notice
local GAMEOVER_SCREEN = 5 -- s from the game over to its screen (EventController)

local MATCH = MatchFlow.IsMatchServer()
local REAL_MATCH = MATCH and MatchFlow.MatchId() ~= "studio"

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local loopFolder = ReplicatedStorage:WaitForChild("LoopState", math.huge)
local eventState = ReplicatedStorage:WaitForChild("EventState", 30)

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

-- ===== the end of the heist =====
local finished = false
local finishedAt = 0
local finishedBy = ""
local function heistOver(): boolean
	return LifeSystem.IsGameOver() or loopFolder:GetAttribute("Completed") == true
end

-- when the results screen is up (server time), or nil while not known yet
local function resultsAt(): number?
	if finishedBy == "gameover" then
		local at = if eventState then eventState:GetAttribute("GameOverAt") else nil
		return (if typeof(at) == "number" then at else finishedAt) + GAMEOVER_SCREEN
	end
	local scene = ReplicatedStorage:FindFirstChild("EndingScene")
	if not scene then
		return nil
	end
	local wonAt = scene:GetAttribute("WonAt") :: number?
	if scene:GetAttribute("Enabled") ~= true or (scene:GetAttribute("Crew") :: string?) == "" then
		return wonAt
	end
	local skipAt = (scene:GetAttribute("SkipAt") :: number?) or 0
	if skipAt > 0 then
		return skipAt + 1
	end
	local startAt = (scene:GetAttribute("StartAt") :: number?) or 0
	if startAt > 0 then
		return startAt + ((scene:GetAttribute("Length") :: number?) or 0)
	end
	return nil
end

local returning = false
local function sendEveryoneBack(): boolean
	if returning then
		return false
	end
	returning = true
	-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return) through Systems/CrewReturn: PLAY AGAIN voters to a new
	-- heist together, everyone else to one lobby together (was: everyone to the lobby)
	local list = Players:GetPlayers()
	local ok = #list == 0 or CrewReturn.ResolveNow()
	if not ok then
		for _, p in Players:GetPlayers() do
			LoopState.Notify(p, if MatchFlow.CanTeleport() then "Could not reach the lobby: trying again soon" else "Studio can't teleport: stop the test to leave", "bad")
		end
	end
	returning = false
	return ok
end

local function onFinished(by: string)
	if finished then
		return
	end
	finished = true
	finishedAt = serverNow()
	finishedBy = by
	CrewReturn.Open(by == "victory", CrewStats.EarnedGems) -- (B, 2026-11-29) the end screens' buttons become crew votes
	RejoinCache.Clear() -- a finished match is never handed back (task 5)
	if not MATCH then
		return
	end
	local info = MatchFlow.Info()
	if REAL_MATCH then
		task.spawn(MatchFlow.MarkState, "Finished")
		if info then
			for _, uid in info.Members do
				if ReleaseFlags.RejoinPopup then
					-- (B, 2026-12-20, review) only a record of this match: one that points at the member's newer match stays
					-- (the REJOIN card would else offer that heist's saved copy, solo, while its crew still plays it)
					task.spawn(function()
						local r = MatchFlow.ReadRejoin(uid)
						if r and r.match == info.Id then
							MatchFlow.ClearRejoin(uid)
						end
					end)
				else
					MatchFlow.ClearRejoin(uid)
				end
			end
		end
	end
	-- after the results screen: everyone still here back to a public lobby, together
	task.spawn(function()
		local at: number? = nil
		local waitedFor = os.clock()
		while not at and os.clock() - waitedFor < 120 do
			task.wait(1)
			at = resultsAt()
		end
		local goAt = (at or serverNow()) + RETURN_AFTER
		local told = false
		for attempt = 1, 3 do
			while serverNow() < goAt do
				if not told and goAt - serverNow() <= NOTICE_AT then
					told = true
					for _, p in Players:GetPlayers() do
						LoopState.Notify(p, "Back to the lobby in " .. NOTICE_AT .. " s", "info")
					end
				end
				task.wait(0.5)
			end
			if #Players:GetPlayers() == 0 or sendEveryoneBack() then
				return
			end
			goAt = serverNow() + 30 * attempt
		end
	end)
end

LoopState.OnCompleted(function()
	onFinished("victory")
end)
LifeSystem.OnGameOver(function()
	onFinished("gameover")
end)

-- ===== match server: the record's beat and the rejoin records =====
if REAL_MATCH then
	task.spawn(function()
		while not MatchFlow.Info() and not MatchFlow.IsStale() do
			task.wait(1)
		end
		while MatchFlow.Info() and not finished do
			task.wait(MatchFlow.Beat)
			if not finished then
				MatchFlow.Refresh()
			end
		end
	end)
	Players.PlayerAdded:Connect(function(p)
		MatchFlow.ClearRejoin(p.UserId) -- back (or here for the first time): no record needed
	end)
	Players.PlayerRemoving:Connect(function(p)
		local info = MatchFlow.Info()
		if finished or heistOver() or not info or MatchFlow.LeftOnPurpose(p) then
			return
		end
		if #info.Members == 0 or table.find(info.Members, p.UserId) then
			MatchFlow.WriteRejoin(p.UserId, info.Id) -- dropped out mid-match: the lobby sends them back within RejoinSeconds
		end
	end)
	game:BindToClose(function()
		if not finished and MatchFlow.Info() then
			MatchFlow.MarkState("Closed")
		end
	end)
end

-- ===== lobby: back to a running match =====
if not MATCH and MatchFlow.CanTeleport() then
	local function check(p: Player)
		local okJ, join = pcall(function()
			return p:GetJoinData()
		end)
		local td = if okJ and typeof(join) == "table" then join.TeleportData else nil
		if typeof(td) == "table" and td.WH_ToLobby == true then
			MatchFlow.ClearRejoin(p.UserId) -- they left their match on purpose
			return
		end
		if ReleaseFlags.RejoinPopup then
			return -- (B, 2026-12-20) the REJOIN card asks first (RejoinOfferService)
		end
		local r = MatchFlow.ReadRejoin(p.UserId)
		if not r then
			return
		end
		local rec = MatchFlow.ReadMatch(r.match)
		local member = rec and typeof(rec.members) == "table" and table.find(rec.members, p.UserId) ~= nil
		if not (member and MatchFlow.IsAlive(rec)) then
			MatchFlow.ClearRejoin(p.UserId)
			return
		end
		if not p.Parent or LifeSystem.IsStarted(p) then
			return
		end
		LoopState.Notify(p, "Taking you back to your heist...", "info")
		if not MatchFlow.Rejoin(p, r.match) and p.Parent then
			LoopState.Notify(p, "Could not reach your heist: it may have ended", "bad")
			MatchFlow.ClearRejoin(p.UserId)
		end
	end
	Players.PlayerAdded:Connect(function(p)
		task.spawn(check, p)
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(check, p)
	end
	MatchFlow.OnGiveUp(function(p: Player, kind: string)
		if kind == "rejoin" and p.Parent and not ReleaseFlags.RejoinPopup then -- (B, 2026-12-20) the card keeps the record and asks again
			LoopState.Notify(p, "Could not reach your heist: it may have ended", "bad")
			MatchFlow.ClearRejoin(p.UserId)
		end
	end)
end

MatchFlow.OnGiveUp(function(p: Player, kind: string)
	if kind == "lobby" and p.Parent then
		LoopState.Notify(p, "Could not reach the lobby: try again", "bad")
	end
end)

-- ===== RETURN TO SPAWN =====
local returnRemote = Instance.new("RemoteEvent")
returnRemote.Name = "ReturnToSpawn"
returnRemote.Parent = remotes

local lastReturn: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(p)
	lastReturn[p] = nil
end)

local function spawnPart(): SpawnLocation?
	-- (B, 2026-12-17, Christmas update) the mounted map's spawn (MapRoot: the Workshop's own; the casino's root one)
	return require(game:GetService("ReplicatedStorage").Shared.MapRoot).Spawn()
end

-- why this player can't go back now, or nil
local function blocked(p: Player): string?
	if p:GetAttribute("InLobby") == true or not LifeSystem.IsStarted(p) then
		return "Only in the heist"
	elseif LifeSystem.IsOut(p) then
		return "You are out of the heist"
	elseif LifeSystem.IsDowned(p) then
		return "You are down: wait for a revive"
	elseif heistOver() or ReplicatedStorage:FindFirstChild("EndingScene") then
		return "The heist is over"
	end
	if eventState then
		local cutAt = eventState:GetAttribute("CutAt")
		local len = eventState:GetAttribute("CutLen")
		if typeof(cutAt) == "number" and cutAt > 0 and typeof(len) == "number" then
			local t = serverNow()
			if t >= cutAt - 1 and t <= cutAt + len + 0.5 then
				return "Not during a cutscene"
			end
		end
	end
	local c = p.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 or not LifeSystem.RootOf(p) then
		return "Not now"
	end
	return nil
end

-- a slot of the spawn nobody stands on (4 across, then a second row behind)
local SLOTS = { -2, 2, -6, 6 } -- the middle first
local function freeSlot(base: CFrame, me: Player): CFrame
	for row = 0, 1 do
		for _, x in SLOTS do
			local cf = base * CFrame.new(x, 0, row * 4)
			local taken = false
			for _, other in Players:GetPlayers() do
				local r = if other ~= me then LifeSystem.RootOf(other) else nil
				if r and (Vector3.new(r.Position.X, 0, r.Position.Z) - Vector3.new(cf.Position.X, 0, cf.Position.Z)).Magnitude < 2.5 then
					taken = true
					break
				end
			end
			if not taken then
				return cf
			end
		end
	end
	return base
end

-- lihfolk-ignore: remote-unvalidated-args (the only argument must equal the string "Go", checked first)
returnRemote.OnServerEvent:Connect(function(p: Player, what: unknown)
	if typeof(what) ~= "string" or what ~= "Go" then
		return
	end
	local now = os.clock()
	local left = (lastReturn[p] or -math.huge) + COOLDOWN - now
	if left > 0 then
		returnRemote:FireClient(p, "Wait", math.ceil(left))
		return
	end
	local why = blocked(p)
	local sp = spawnPart()
	if not why and not sp then
		why = "Not now"
	end
	if why then
		lastReturn[p] = now - COOLDOWN + 1 -- a refused press can be tried again in a second
		returnRemote:FireClient(p, "No", why)
		LoopState.Notify(p, why, "bad")
		return
	end
	lastReturn[p] = now
	local target = freeSlot((sp :: SpawnLocation).CFrame, p) + Vector3.new(0, 3.4, 0)
	pcall(function()
		p:RequestStreamAroundAsync(target.Position, 3)
	end)
	local c = p.Character
	local r = LifeSystem.RootOf(p)
	if not c or not r or blocked(p) then
		returnRemote:FireClient(p, "No", "Not now")
		return
	end
	c:PivotTo(target)
	r.AssemblyLinearVelocity = Vector3.zero
	r.AssemblyAngularVelocity = Vector3.zero
	returnRemote:FireClient(p, "Done", COOLDOWN)
	LoopState.Notify(p, "Back at the spawn", "good")
end)
