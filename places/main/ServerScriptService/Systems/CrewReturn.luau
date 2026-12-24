--!strict
-- CrewReturn (Agent B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return): how a crew leaves a finished heist.
-- User 2026-11-29: the crew must not split ("un pronti? e il ritorno tutti insieme") and a PLAY AGAIN for wins.
--   * Open(again, banked): MatchService, when the heist ends (again = true on a victory). From then on each player still
--     here votes: Vote(player, "again" | "lobby"). The end screens' buttons are these votes (EndingService "PlayAgain" /
--     "Lobby"; LifeSystem.ToLobby after the end).
--   * When every player still here has voted, or at MatchService's auto-return (ResolveNow), the PLAY AGAIN voters go
--     together to a new heist (same map and difficulty, crew size = their number, MatchFlow.StartMatch) and everyone else
--     together to one lobby (one MatchFlow.SendToLobby call). If a teleport fails, those players can vote again.
--   * (B, 2026-12-20, record B-2026-12-20-xmas-build; the user's U2 of 2026-12-20) PLAY AGAIN after SANTA'S CHALLENGE needs a
--     daily ticket among its voters (Systems/XmasTicket.HasHolder; a missing module counts as none): otherwise they go to
--     the lobby with the others, with the notice, to pick Blitz there.
--   * ReplicatedStorage attribute CrewVote (JSON { a = again votes, l = lobby votes, n = players here, go = leaving }) for
--     the results screen's counts (Shared/ResultsPanel).

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MatchFlow = require(script.Parent:WaitForChild("MatchFlow"))

local CrewReturn = {}

local open = false
local allowAgain = false
local banked: ((Player) -> number)? = nil
local choices: { [Player]: string } = {}
local resolving = false
local done = false
-- (A, 2026-12-16, record A-2026-12-16-fix-mechanics, LOBBY-1) players whose teleport call worked (on their way): left out of
-- the counts and of a new resolve, so a reopened vote never sends them twice
local sent: { [Player]: boolean } = {}

local function stayers(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if not sent[p] then
			table.insert(list, p)
		end
	end
	return list
end

local function publish()
	local a, l = 0, 0
	for p, c in choices do
		if p.Parent and not sent[p] then
			if c == "again" then
				a += 1
			else
				l += 1
			end
		end
	end
	ReplicatedStorage:SetAttribute("CrewVote", HttpService:JSONEncode({ a = a, l = l, n = #stayers(), go = resolving or done, again = allowAgain }))
end

local function notify(list: { Player }, text: string)
	local ok, LoopState = pcall(require, script.Parent:WaitForChild("LoopState"))
	if ok then
		for _, p in list do
			if p.Parent then
				LoopState.Notify(p, text, "bad")
			end
		end
	end
end

-- force = false: only when everyone here has voted. Returns true when everybody's teleport call worked.
local function resolve(force: boolean): boolean
	if not open or resolving or done then
		return false
	end
	local present = stayers()
	if #present == 0 then
		return true
	end
	if not force then
		for _, p in present do
			if not choices[p] then
				return false
			end
		end
	end
	resolving = true
	publish()
	local againList, lobbyList = {}, {}
	for _, p in present do
		if allowAgain and choices[p] == "again" then
			table.insert(againList, p)
		else
			table.insert(lobbyList, p)
		end
	end
	-- (B, 2026-12-20, U2) PLAY AGAIN after Santa's Challenge: a ticket holder among the voters, else the lobby
	if #againList > 0 then
		local okMode, ModeConfig = pcall(require, ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("ModeConfig"))
		if okMode and ModeConfig.Enabled and ModeConfig.CurrentId() == "Challenge" then
			local m = script.Parent:FindFirstChild("XmasTicket")
			local okT, Ticket = false, nil
			if m then
				okT, Ticket = pcall(require, m) -- (an if-expression would keep only pcall's first value)
			end
			local okHas, has = false, false
			if okT and type(Ticket) == "table" then
				okHas, has = pcall(Ticket.HasHolder, againList)
			end
			if not (okHas and has == true) then
				notify(againList, if okT and type(Ticket) == "table" then Ticket.NoticePad else "NO CHALLENGE LEFT IN THE CREW: PICK BLITZ")
				for _, p in againList do
					table.insert(lobbyList, p)
				end
				againList = {}
			end
		end
	end
	local okAgain, okLobby = true, true
	local pending = 0
	if #againList > 0 then
		pending += 1
		task.spawn(function()
			local DifficultySystem = require(script.Parent:WaitForChild("DifficultySystem"))
			local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig"))
			-- (B, 2026-12-17, Christmas update XU-01) PLAY AGAIN keeps the game mode too (only with ReleaseFlags.Update1)
			local ModeConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("ModeConfig"))
			okAgain = MatchFlow.StartMatch(againList, #againList, DifficultyConfig.CurrentMap().Id, DifficultySystem.Current().Id, nil,
				if ModeConfig.Enabled then ModeConfig.CurrentId() else nil)
			if okAgain then -- (A, 2026-12-16, LOBBY-1) marked at once: a late failure may come before the other group's call ends
				for _, p in againList do
					sent[p] = true
				end
			end
			pending -= 1
		end)
	end
	if #lobbyList > 0 then
		pending += 1
		task.spawn(function()
			okLobby = MatchFlow.SendToLobby(lobbyList, banked)
			if okLobby then
				for _, p in lobbyList do
					sent[p] = true
				end
			end
			pending -= 1
		end)
	end
	while pending > 0 do
		task.wait(0.1)
	end
	local why = if MatchFlow.CanTeleport() then "Could not leave: try again" else "Studio can't teleport: stop the test to leave"
	if not okAgain then
		for _, p in againList do
			choices[p] = nil
		end
		notify(againList, why)
	end
	if not okLobby then
		for _, p in lobbyList do
			choices[p] = nil
		end
		notify(lobbyList, why)
	end
	resolving = false
	done = okAgain and okLobby
	publish()
	return done
end

function CrewReturn.Open(again: boolean, bankedFn: ((Player) -> number)?)
	if open then
		return
	end
	open = true
	allowAgain = again
	banked = bankedFn
	publish()
end

function CrewReturn.IsOpen(): boolean
	return open
end

function CrewReturn.Vote(player: Player, choice: string): boolean
	if not open or done or resolving or sent[player] or player.Parent ~= Players then
		return false
	end
	if choice ~= "lobby" and not (choice == "again" and allowAgain) then
		return false
	end
	choices[player] = choice
	publish()
	task.spawn(resolve, false)
	return true
end

-- the auto-return: everyone here goes now, by their votes (no vote = the lobby)
function CrewReturn.ResolveNow(): boolean
	if done then
		return true
	end
	return resolve(true)
end

Players.PlayerRemoving:Connect(function(player: Player)
	choices[player] = nil
	sent[player] = nil
	if open and not done then
		task.defer(function()
			publish()
			resolve(false)
		end)
	end
end)

-- (A, 2026-12-16, record A-2026-12-16-fix-mechanics, LOBBY-1) a teleport that failed after its call had worked (MatchFlow gave
-- up after its late retries): the player is still here, so their vote opens again and PLAY AGAIN / RETURN TO LOBBY work
-- again (before, `done` stayed true and every vote was refused: the results screen was stuck)
local REOPEN_WAIT = 45
MatchFlow.OnGiveUp(function(player: Player, kind: string)
	if not open or (kind ~= "lobby" and kind ~= "match") or not sent[player] then
		return
	end
	task.spawn(function()
		while resolving do
			task.wait(0.1)
		end
		if not player.Parent then
			return
		end
		sent[player] = nil
		choices[player] = nil
		done = false
		publish()
		if kind == "match" then -- (MatchService already says it for the lobby)
			notify({ player }, "Could not reach the new heist: try again")
		end
		-- MatchService's auto-return is over by now: if somebody here never votes again (away from the keyboard), everyone
		-- still here goes by their votes after REOPEN_WAIT s (no vote = the lobby), as the auto-return does
		task.delay(REOPEN_WAIT, function()
			if open and not done and not resolving then
				resolve(true)
			end
		end)
	end)
end)

return CrewReturn
