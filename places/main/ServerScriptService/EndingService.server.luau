--!strict
-- EndingService (Agent B, 2026-11-18, record B-2026-11-18-victory-cutscene): the server side of the victory: the win reward,
-- the victory cutscene's cast and clock, its skip votes, and the two buttons of the VICTORY results screen.
-- User brief 2026-11-18 (vault note "Victory Cutscene"); numbers and texts in Shared/Ending/EndingConfig.
--   * When: ONLY LoopState's Completed (the server's own victory: every dollar of the mountain burned, so nothing is left in
--     the vault, a bag, on the floor or in a machine). It fires once; `began` guards it again. Nothing here decides a win.
--   * Reward (user: +50 gems each, once): given here, at the victory, before and whatever happens to the scene, to every
--     player who entered this heist (LifeSystem.IsStarted, also one who was knocked out); never to players still in the
--     lobby, never to the scene's extras. Gems are saved (LoopState.AddCurrency -> PlayerData). Player attribute WinBonus.
--   * Cast: the intro's seats (Systems/IntroCast.Casts). Players in the heist keep their seat; other players of the heist
--     take the free ones; the rest are the same friends' avatars as in the intro (same user ids), then default robbers.
--     A player who left is not shown. A slow or failed avatar never holds the ending back (Cast.Deadline).
--   * Scene state: the Folder ReplicatedStorage.EndingScene with Seat1..4 and the attributes WonAt, Crew (user ids), Ready,
--     StartAt (server time of the first frame, 0 = not yet), Length, SkipAt, Votes, Need, Bonus, Enabled, Dev. The clients
--     (StarterPlayerScripts/EndingCutscene) draw everything from StartAt and show the results screen after it.
--   * Remotes/Ending, client -> server: ("Skip", flag) a crew member's vote (more than half ends the scene for all, as in
--     the intro); ("PlayAgain") is ignored since 2026-11-25 (A-match; user: no PLAY AGAIN option); ("Lobby") only this
--     player goes to another server, straight into the lobby (teleport data WH_ToLobby, read by MainMenu) (user).
--     Server -> client: ("Restarting"), ("Leaving"), ("Failed", text key).
-- Studio only: ReplicatedStorage attribute DevEnding = true plays the ending now, without a victory and without the reward.
-- Difficulty (2026-11-20, record B-2026-11-20-difficulty-maps): the bonus is WinGems x the difficulty's Gems (HARD 75,
-- IMPOSSIBLE 125), and the win moves every player of the heist one difficulty on (Systems/DifficultySystem.Victory: the
-- next one opens, never further; player attribute NewUnlock for the results screen).
-- Crew (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist - Video Tips", ideas 4 and 5):
-- after the win bonus, Systems/CrewStats.Win gives the daily first-win bonus and the crew awards and returns each
-- player's stats (folder attribute CrewStats, JSON, for the results screen's CREW block); Systems/Badges gives the win
-- badges. RETURN TO LOBBY sends the gems earned in the match (teleport data WH_Banked) for the lobby's toast.
-- Christmas modes (B, 2026-12-17, XU-04, record B-2026-12-17-xmas-m1-foundations; vault Christmas Update 2026 - Master
-- Plan): the win (LoopState.DeclareWin from Systems/XmasMatch, after it paid the crate coins) gives no casino reward (no
-- win gems, no difficulty unlock, no win badges, no daily first-win or award gems: CrewStats.Win in its no-gems form) and
-- plays the ESCAPE instead of the casino scene: folder attribute Scene = "Escape", StartAt = ReplicatedStorage
-- XmasPhaseAt, Length = ModeConfig.EscapeSeconds, no cast. The CREW block's rows carry Xmas = the coins each one got.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Systems = script.Parent:WaitForChild("Systems")
local LoopState = require(Systems.LoopState)
local LifeSystem = require(Systems.LifeSystem)
local PlayerData = require(Systems.PlayerData)
local IntroCast = require(Systems.IntroCast)
local DifficultySystem = require(Systems.DifficultySystem)
local CrewStats = require(Systems:WaitForChild("CrewStats")) -- (A, 2026-11-22)
local Badges = require(Systems:WaitForChild("Badges"))
local MatchFlow = require(Systems:WaitForChild("MatchFlow")) -- (A-match, 2026-11-25) every way out goes through it
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Ending"):WaitForChild("EndingConfig"))
local ModeConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("ModeConfig")) -- (B, 2026-12-17)
local HttpService = game:GetService("HttpService")

local IS_STUDIO = RunService:IsStudio()
local SEATS = Config.Seats

local remote = Instance.new("RemoteEvent")
remote.Name = "Ending"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local defaults = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Intro")

local began = false
local folder: Folder? = nil
local crew: { Player } = {}
local votes: { [Player]: boolean } = {}
local lastVote: { [Player]: number } = {}
local lastAsk: { [Player]: number } = {}
local rewarded: { [number]: boolean } = {}
local startAt = 0
local endsAt = math.huge -- server time from which the results screen may act
local teleporting = false
local sceneLength = Config.Length -- (B, 2026-12-17) the scene's length (the Christmas escape has its own)

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

type Seat = { Kind: string, UserId: number, Player: Player? }

local function cast(f: Folder, list: { Player }, wonAt: number)
	local seats: { [number]: Seat } = {}
	local placed: { [Player]: boolean } = {}
	local used: { [number]: boolean } = {}
	local inCrew: { [Player]: boolean } = {}
	for _, p in list do
		inCrew[p] = true
	end
	local function firstFree(): number?
		for i = 1, SEATS do
			if not seats[i] then
				return i
			end
		end
		return nil
	end
	-- Studio only (B, 2026-12-01, trailer filming): DevCastRobbers = true leaves every seat to a default robber
	local robbersOnly = IS_STUDIO and ReplicatedStorage:GetAttribute("DevCastRobbers") == true
	if not robbersOnly then
	-- 1. the players keep the seat they had in their intro
	for _, rec in IntroCast.Casts do
		for i, s in rec.Seats do
			if s.Kind == "Player" and i <= SEATS and not seats[i] then
				local p = Players:GetPlayerByUserId(s.UserId)
				if p and inCrew[p] and not placed[p] then
					seats[i] = { Kind = "Player", UserId = p.UserId, Player = p }
					placed[p] = true
					used[p.UserId] = true
				end
			end
		end
	end
	-- 2. players of the heist no intro seated (a test shortcut, a seat taken by another crew): the free seats, in order
	for _, p in list do
		if not placed[p] then
			local i = firstFree()
			if i then
				seats[i] = { Kind = "Player", UserId = p.UserId, Player = p }
				placed[p] = true
				used[p.UserId] = true
			end
		end
	end
	-- 3. the intro's extras: the same friends (never somebody who is in this server), in their own seat when it is free
	for _, rec in IntroCast.Casts do
		for i, s in rec.Seats do
			if s.Kind == "Friend" and s.UserId > 0 and not used[s.UserId] and Players:GetPlayerByUserId(s.UserId) == nil then
				local seat = if i <= SEATS and not seats[i] then i else firstFree()
				if seat then
					seats[seat] = { Kind = "Friend", UserId = s.UserId }
					used[s.UserId] = true
				end
			end
		end
	end
	end -- robbersOnly

	-- the copies (a seat still empty at the deadline gets its default robber)
	local done = false
	local function finish()
		if done then
			return
		end
		done = true
		if not f.Parent then
			return
		end
		for i = 1, SEATS do
			if not f:FindFirstChild("Seat" .. i) then
				local d = defaults:FindFirstChild("Robber" .. i) or defaults:FindFirstChildWhichIsA("Model")
				if d and d:IsA("Model") then
					local m = d:Clone()
					m.Name = "Seat" .. i
					m:SetAttribute("Kind", "Default")
					m:SetAttribute("UserId", 0)
					m.Parent = f
				end
			end
		end
		f:SetAttribute("Ready", true)
		startAt = math.max(wonAt + Config.Cast.MinLead, serverNow() + Config.Cast.StartLead)
		endsAt = startAt + Config.Length
		f:SetAttribute("StartAt", startAt)
	end
	local pending = 0
	for _ in seats do
		pending += 1
	end
	if pending == 0 then
		finish()
		return
	end
	task.delay(Config.Cast.Deadline, finish)
	for i, s in seats do
		task.spawn(function()
			local ok, m = pcall(function(): Model?
				return if s.Player then IntroCast.FromPlayer(s.Player) else IntroCast.FromUser(s.UserId)
			end)
			if ok and m then
				if done or not f.Parent then
					m:Destroy()
				else
					m.Name = "Seat" .. i
					m:SetAttribute("Kind", s.Kind)
					m:SetAttribute("UserId", s.UserId)
					m.Parent = f
				end
			end
			pending -= 1
			if pending <= 0 then
				finish()
			end
		end)
	end
end

-- (B, 2026-12-17) CHRISTMAS: the escape's folder (see the header); the coins were paid by Systems/XmasMatch
local function beginEscape(list: { Player }, ids: { string }, now: number)
	local rows: any = {}
	-- the rows only (Win's no-rewards form: no daily bonus, no award gems); the heist counts as played, not won
	local okJ, decoded = pcall(function()
		return HttpService:JSONDecode(CrewStats.Win(list, true))
	end)
	local okE, errE = pcall(CrewStats.EndPlayed, list)
	if not okE then
		warn("[EndingService] career stats: " .. tostring(errE))
	end
	if okJ and typeof(decoded) == "table" then
		rows = decoded
	end
	for _, row in rows do
		if typeof(row) == "table" then
			row.AwardGems = 0 -- none given in a Christmas mode
			row.Daily = 0
			local p = if typeof(row.Id) == "number" then Players:GetPlayerByUserId(row.Id) else nil
			local x = if p then p:GetAttribute("XmasEarned") else nil
			row.Xmas = if typeof(x) == "number" then x else 0
		end
	end
	local okE, crewJson = pcall(function()
		return HttpService:JSONEncode(rows)
	end)
	crew = list
	sceneLength = ModeConfig.EscapeSeconds
	local phaseAt = ReplicatedStorage:GetAttribute("XmasPhaseAt")
	startAt = if typeof(phaseAt) == "number" and phaseAt > 0 then phaseAt else now + ModeConfig.EscapeLead
	endsAt = startAt + sceneLength
	local f = Instance.new("Folder")
	f.Name = "EndingScene"
	f:SetAttribute("WonAt", now)
	f:SetAttribute("Crew", table.concat(ids, ","))
	f:SetAttribute("Scene", "Escape")
	f:SetAttribute("Mode", ModeConfig.CurrentId())
	f:SetAttribute("Length", sceneLength)
	f:SetAttribute("Enabled", true)
	f:SetAttribute("Ready", true)
	f:SetAttribute("StartAt", startAt)
	f:SetAttribute("SkipAt", 0)
	f:SetAttribute("Votes", 0)
	f:SetAttribute("Need", Config.VotesNeeded(math.max(1, #list)))
	f:SetAttribute("Bonus", 0)
	f:SetAttribute("CrewStats", if okE then crewJson else "[]")
	f:SetAttribute("Dev", false)
	folder = f
	f.Parent = ReplicatedStorage
end

-- dev: Studio's test hook (no victory, so no reward)
local function begin(dev: boolean)
	if began then
		return
	end
	began = true
	local now = serverNow()
	local list: { Player } = {}
	local ids: { string } = {}
	for _, p in Players:GetPlayers() do
		if LifeSystem.IsStarted(p) then
			table.insert(list, p)
			table.insert(ids, tostring(p.UserId))
		end
	end
	if not dev and ModeConfig.IsXmas() then
		beginEscape(list, ids, now) -- (B, 2026-12-17) CHRISTMAS
		return
	end
	-- the reward first: it never depends on the scene (x the difficulty's Gems, B 2026-11-20)
	local bonus = DifficultySystem.Gems(Config.WinGems)
	if not dev then
		for _, p in list do
			if not rewarded[p.UserId] then
				rewarded[p.UserId] = true
				-- (B, 2026-11-27, release review #24a) WinBonus = the gems really added (2x GEMS doubles them); the results
				-- screen (EndingCutscene) shows it. The folder's Bonus below stays the base amount, the same for everyone.
				local added = LoopState.AddCurrency(p, 0, bonus)
				p:SetAttribute("WinBonus", added)
				PlayerData.SaveSoon(p)
			end
		end
		-- the next difficulty of this map opens for each of them (saved soon)
		DifficultySystem.Victory(list)
		Badges.Win(list, DifficultySystem.Current().Id) -- (A, 2026-11-22)
	end
	-- (A, 2026-11-22) the daily first-win bonus and the crew awards (none in a Studio DevEnding), and everyone's stats
	local crewJson = CrewStats.Win(list, dev)
	crew = list
	local f = Instance.new("Folder")
	f.Name = "EndingScene"
	f:SetAttribute("WonAt", now)
	f:SetAttribute("Crew", table.concat(ids, ","))
	f:SetAttribute("Length", Config.Length)
	f:SetAttribute("Enabled", Config.Enabled)
	f:SetAttribute("Ready", false)
	f:SetAttribute("StartAt", 0)
	f:SetAttribute("SkipAt", 0)
	f:SetAttribute("Votes", 0)
	f:SetAttribute("Need", Config.VotesNeeded(math.max(1, #list)))
	f:SetAttribute("Bonus", if dev then 0 else bonus)
	f:SetAttribute("CrewStats", crewJson) -- (A, 2026-11-22) the results screen's CREW block
	f:SetAttribute("Dev", dev)
	folder = f
	f.Parent = ReplicatedStorage
	if #list == 0 or not Config.Enabled then
		endsAt = now -- no scene: the results screen comes right after the banner
		return
	end
	endsAt = now + Config.Cast.Deadline + Config.Cast.MinLead + Config.Length + 2 -- until the cast sets the real time
	task.spawn(cast, f, table.clone(list), now)
end

local function tally()
	local f = folder
	if not f or startAt <= 0 or ((f:GetAttribute("SkipAt") :: number?) or 0) > 0 then
		return
	end
	local n = 0
	for _, p in crew do
		if votes[p] then
			n += 1
		end
	end
	local need = Config.VotesNeeded(math.max(1, #crew))
	f:SetAttribute("Votes", n)
	f:SetAttribute("Need", need)
	if n >= need then
		local at = serverNow() + 0.15
		f:SetAttribute("SkipAt", at)
		endsAt = math.min(endsAt, at + Config.Skip.Fade)
	end
end

-- (A-match, 2026-11-25, record A-2026-11-25-match-flow; user: "everyone returns to the lobby") both buttons send players to a
-- public lobby server through Systems/MatchFlow (data saved first, retries, each player's banked gems). PLAY AGAIN takes
-- everybody here together; a new heist then starts from a pad, in a fresh server of its own (it used to reserve a server).
local function teleport(list: { Player }): boolean
	return MatchFlow.SendToLobby(list, CrewStats.EarnedGems)
end

remote.OnServerEvent:Connect(function(player: Player, what: unknown, flag: unknown)
	if not began or typeof(what) ~= "string" or not table.find(crew, player) then
		return
	end
	local now = os.clock()
	if what == "Skip" then
		local t = serverNow()
		if startAt <= 0 or t < startAt + Config.Skip.After - 0.5 or t > startAt + sceneLength then
			return
		end
		if now - (lastVote[player] or 0) < Config.Skip.VoteGap then
			return
		end
		lastVote[player] = now
		votes[player] = flag == true
		tally()
	elseif what == "Lobby" or what == "PlayAgain" then
		-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return; user: the crew leaves together, and PLAY AGAIN for
		-- wins) both buttons are votes (Systems/CrewReturn): when everyone still here has voted, or at the auto-return, PLAY
		-- AGAIN voters go to a new heist together and the others to one lobby together. Was (A-match, 2026-11-25): only this
		-- player to the lobby at once, and no PLAY AGAIN.
		if now - (lastAsk[player] or 0) < 1 then
			return
		end
		lastAsk[player] = now
		if serverNow() < endsAt - 1 or teleporting then
			return -- the results screen is not up yet, or everybody is leaving already
		end
		local CrewReturn = require(Systems:WaitForChild("CrewReturn"))
		if not CrewReturn.IsOpen() then
			CrewReturn.Open(true, CrewStats.EarnedGems) -- (a Studio DevEnding has no MatchService end)
		end
		CrewReturn.Vote(player, if what == "PlayAgain" then "again" else "lobby")
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	local i = table.find(crew, player)
	if i then
		table.remove(crew, i)
		votes[player] = nil
		lastVote[player] = nil
		lastAsk[player] = nil
		if #crew > 0 then
			tally()
		end
	end
end)

LoopState.OnCompleted(function()
	begin(false)
end)

if IS_STUDIO then
	ReplicatedStorage:GetAttributeChangedSignal("DevEnding"):Connect(function()
		if ReplicatedStorage:GetAttribute("DevEnding") == true then
			begin(true)
		end
	end)
end
