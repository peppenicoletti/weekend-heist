--!strict
-- CrewStats (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist - Video Tips", ideas 4
-- and 5): each player's stats in this match, the crew awards and the daily first-win bonus (Shared/CrewConfig).
--   * Grabbed: items taken from the mountain (LoopState "Take"); Carried: money put into the machines ("Deposit");
--     KOs: enemies knocked out that this player had hit (EnemySystem.OnKO, the enemy's Damagers); Revives: teammates
--     revived (LifeSystem.OnRevived).
--   * EarnedGems(player): the gems the match gave this player: every gem added in play (LoopState.OnGemsChanged, not
--     bought with Robux; B, 2026-11-27, save data v2: was Gems now - Gems at the heist start - gems bought, which a
--     rejoin started over). Also LifeSystem's banked hook (the lobby's toast).
--   * (B, 2026-11-27, save data v2) Everything here is kept by UserId for the whole match (one match per server): a player
--     who leaves and rejoins keeps his results, awards and earned gems. Career stats (PlayerData.AddStat / SetBest):
--     Eliminations (= KOs), Revives and TotalTokensBurned (= the cash burned, Carried) when they happen; at the end of the
--     match (once) HeistsPlayed for everyone in the heist, and at a victory also HeistsWon, WinsByDifficulty.<difficulty>
--     and the best time (the match's length from the first player in the heist) for <difficulty> and <map>_<difficulty>.
--     PlayerData counts GemsEarned by itself. A Studio DevEnding adds no career stats.
--   * Win(list): EndingService calls it at the victory, after the win bonus. The daily first-win bonus (once per UTC day
--     and account, saved), then the awards (a crew of AwardsMinCrew or more; the top player of each stat, ties all of
--     them), gems through LoopState.AddCurrency. Returns the summary for the results screen as JSON (one row per player:
--     Id, Name, Carried, Grabbed, KOs, Revives, Awards, AwardGems, Daily). dev = true (Studio's DevEnding): the same rows,
--     no gems given and no daily bonus.
--   * (A, 2026-12-07, record A-2026-12-07-fix-list-2; user: "mostrare stats come banconote raccolte ... e coin nella
--     classifica", then "banconote raccolte e coins per ora") the Roblox player list: leaderstats Grabbed (this match's
--     Grabbed, kept across a rejoin like the rest) and Tokens (the player attribute Tokens), in that order.
--   Started by ServerScriptService/CrewService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CrewConfig"))
local LoopState = require(script.Parent:WaitForChild("LoopState"))
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem"))
local EnemySystem = require(script.Parent:WaitForChild("EnemySystem"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local DifficultySystem = require(script.Parent:WaitForChild("DifficultySystem"))
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig")) -- (B, 2026-11-27, save data v2) the map id

local CrewStats = {}

-- (B, 2026-11-27, save data v2) Earned replaces GemsAtStart / BoughtAtStart; by UserId, kept for the whole match (a rejoin
-- is a new Player object: leaving used to drop the results and the earned gems)
export type Stats = { Grabbed: number, Carried: number, KOs: number, Revives: number, Earned: number }
local stats: { [number]: Stats } = {}
local started = false
-- (B, 2026-11-27, save data v2) career stats: the heist's clock (os.clock of the first player in the heist on this server)
-- and the end of the match, counted once (the victory or the game over)
local heistStartedAt: number? = nil
local ended = false

local function gemsOf(player: Player): number
	local v = player:GetAttribute("Gems")
	return if typeof(v) == "number" then v else 0
end

local function get(player: Player): Stats
	local s = stats[player.UserId]
	if not s then
		s = { Grabbed = 0, Carried = 0, KOs = 0, Revives = 0, Earned = 0 }
		stats[player.UserId] = s
	end
	return s
end
CrewStats.Get = get

-- (A, 2026-12-07, fix list 2) the player list's columns: Grabbed, then Tokens
local function board(player: Player): (IntValue?, IntValue?)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		local f = Instance.new("Folder")
		f.Name = "leaderstats"
		local g = Instance.new("IntValue")
		g.Name = "Grabbed"
		g.Parent = f
		local t = Instance.new("IntValue")
		t.Name = "Tokens"
		t.Parent = f
		f.Parent = player
		ls = f
	end
	local g = ls:FindFirstChild("Grabbed")
	local t = ls:FindFirstChild("Tokens")
	return if g and g:IsA("IntValue") then g else nil, if t and t:IsA("IntValue") then t else nil
end
local function whole(v: any): number
	return if typeof(v) == "number" and v == v and v > -1e15 and v < 1e15 then math.floor(v) else 0
end
local function showGrabbed(player: Player)
	if not player.Parent then
		return
	end
	local g = board(player)
	local s = stats[player.UserId]
	if g then
		g.Value = whole(if s then s.Grabbed else 0)
	end
end
local function showTokens(player: Player)
	if not player.Parent then
		return
	end
	local _, t = board(player)
	if t then
		t.Value = whole(player:GetAttribute("Tokens"))
	end
end

-- the heist starts for this player. (B, 2026-11-27, save data v2) the first one starts the match's clock (the best
-- times); the earned gems are counted as they come (Start), no longer measured from a gem count taken here
local function markStart(player: Player)
	if heistStartedAt == nil and player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true then
		heistStartedAt = os.clock()
	end
end

function CrewStats.EarnedGems(player: Player): number
	local s = stats[player.UserId] -- (B, 2026-11-27, save data v2) by UserId: the same after a rejoin
	return if s then math.max(0, math.floor(s.Earned)) else 0
end

-- (B, 2026-11-27, save data v2) career stats at the end of the match, once: HeistsPlayed for everyone in the heist; at a
-- victory also HeistsWon, WinsByDifficulty and the best time (the match's length) for the difficulty and map_difficulty.
-- Only marks the profiles dirty (kept pending while a save is loading): the caller's SaveSoon writes them.
local function countEnd(list: { Player }, won: boolean)
	if ended then
		return
	end
	ended = true
	local diff = DifficultySystem.Current().Id
	local map = DifficultyConfig.CurrentMap().Id
	local t0 = heistStartedAt
	local length = if t0 then os.clock() - t0 else 0
	for _, p in list do
		if p.Parent then
			PlayerData.AddStat(p, "HeistsPlayed", 1)
			if won then
				PlayerData.AddStat(p, "HeistsWon", 1)
				PlayerData.AddStat(p, "WinsByDifficulty." .. diff, 1)
				if length >= 1 then
					PlayerData.SetBest(p, "BestTimeByDifficulty." .. diff, length)
					PlayerData.SetBest(p, "BestTimeByDifficulty." .. map .. "_" .. diff, length)
					-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return) the best time per crew type (Solo / Crew):
					-- a new one shows NEW BEST TIME on the results (player attribute NewBestTime, s) and goes to the lobby board
					local HallOfFame = require(script.Parent:WaitForChild("HallOfFame"))
					local size = game:GetService("ReplicatedStorage"):GetAttribute("CrewSize")
					local crew = if typeof(size) == "number" and size >= 1 then size else #list
					if PlayerData.SetBest(p, "BestTimeByDifficulty." .. HallOfFame.KindFor(crew) .. "_" .. diff, length) then
						p:SetAttribute("NewBestTime", math.floor(length))
						HallOfFame.Submit(p, diff, crew, length)
					end
				end
			end
		end
	end
end

local function today(): number
	return math.floor(os.time() / 86400) -- the UTC day number
end

local function statOf(p: Player, name: string): number
	local s = stats[p.UserId]
	local v = if s then (s :: any)[name] else 0
	return if typeof(v) == "number" then v else 0
end

-- (B, 2026-12-17, Christmas update, record B-2026-12-17-xmas-m1-foundations) a Christmas end (EndingService's escape):
-- the heist counts as played (HeistsPlayed), never as won; no daily bonus, no award gems (rows: CrewStats.Win(list, true))
function CrewStats.EndPlayed(list: { Player })
	countEnd(list, false)
	for _, p in list do
		if p.Parent then
			PlayerData.SaveSoon(p)
		end
	end
end

function CrewStats.Win(list: { Player }, dev: boolean?): string
	local day = today()
	local daily: { [Player]: number } = {}
	for _, p in list do
		if p.Parent and not dev then
			local last = PlayerData.DailyWinDay(p)
			if last >= 0 and last < day then
				local n = math.clamp(math.floor(CrewStats.EarnedGems(p) * Config.DailyBonus + 0.5), Config.DailyMin, Config.DailyMax)
				local before = gemsOf(p)
				local added = LoopState.AddCurrency(p, 0, n) -- (B, 2026-11-27, release review #24a) the gems really added
				-- the day is taken only once the gems are there (AddCurrency does nothing without the player's match data)
				if gemsOf(p) > before and PlayerData.SetDailyWin(p, day) then
					daily[p] = added -- (B, 2026-11-27, #24a) was n, the base amount: 2x GEMS doubles it
				end
			end
		end
	end
	local awards: { [Player]: { string } } = {}
	local awardGems: { [Player]: number } = {}
	if #list >= Config.AwardsMinCrew then
		for _, a in Config.Awards do
			local best = 0
			for _, p in list do
				best = math.max(best, statOf(p, a.Stat))
			end
			if best > 0 then
				for _, p in list do
					if p.Parent and statOf(p, a.Stat) == best then
						local names = awards[p] or {}
						awards[p] = names
						table.insert(names, a.Name)
						awardGems[p] = (awardGems[p] or 0) + DifficultySystem.Gems(a.Gems)
					end
				end
			end
		end
		for p, g in awardGems do
			if g > 0 and p.Parent and not dev then
				-- (B, 2026-11-27, release review #24a) the results screen shows the gems really added (2x GEMS doubles them)
				awardGems[p] = LoopState.AddCurrency(p, 0, g)
			end
		end
	end
	if not dev then
		countEnd(list, true) -- (B, 2026-11-27, save data v2) career stats, in the same end-of-match save
	end
	local rows = {}
	for _, p in list do
		if p.Parent then
			PlayerData.SaveSoon(p)
		end
		table.insert(rows, {
			Id = p.UserId, Name = p.DisplayName, Carried = math.floor(statOf(p, "Carried")), Grabbed = statOf(p, "Grabbed"),
			KOs = statOf(p, "KOs"), Revives = statOf(p, "Revives"), Awards = awards[p] or {}, AwardGems = awardGems[p] or 0,
			Daily = daily[p] or 0,
		})
	end
	local ok, json = pcall(function()
		return HttpService:JSONEncode(rows)
	end)
	return if ok then json else "[]"
end

function CrewStats.Start()
	if started then
		return
	end
	started = true
	LoopState.OnPlayerEvent(function(player: Player, kind: string, a: any, b: any)
		if not player.Parent then
			return
		end
		markStart(player) -- (a no-op once measured)
		if kind == "Take" then
			get(player).Grabbed += if typeof(a) == "number" then a else 0
			showGrabbed(player) -- (A, 2026-12-07, fix list 2) the player list
		elseif kind == "Deposit" then
			get(player).Carried += if typeof(b) == "number" then b else 0
			if typeof(b) == "number" and b >= 1 then
				PlayerData.AddStat(player, "TotalTokensBurned", b) -- (B, 2026-11-27, save data v2) the cash burned
			end
		end
	end)
	-- (B, 2026-11-27, save data v2) the gems earned in play, by UserId (LoopState calls this in line: no yield, no error)
	LoopState.OnGemsChanged(function(player: Player, _gems: number, delta: number?, bought: boolean?)
		if typeof(delta) == "number" and delta >= 1 and delta < 1e12 and bought ~= true then
			get(player).Earned += math.floor(delta)
		end
	end)
	EnemySystem.OnKO(function(e: any)
		local dm = if typeof(e) == "table" then e.Damagers else nil
		if typeof(dm) == "table" then
			for p in dm do
				if typeof(p) == "Instance" and p:IsA("Player") and p.Parent then
					get(p).KOs += 1
					PlayerData.AddStat(p, "Eliminations", 1) -- (B, 2026-11-27, save data v2)
				end
			end
		end
	end)
	LifeSystem.OnRevived(function(_downed: Player, by: Player)
		if by.Parent then
			get(by).Revives += 1
			PlayerData.AddStat(by, "Revives", 1) -- (B, 2026-11-27, save data v2)
		end
	end)
	-- (B, 2026-11-27, save data v2) the game over ends the match too: HeistsPlayed for everyone in the heist, then one save
	LifeSystem.OnGameOver(function()
		local list: { Player } = {}
		for _, p in Players:GetPlayers() do
			if LifeSystem.IsStarted(p) then
				table.insert(list, p)
			end
		end
		if ended then
			return
		end
		countEnd(list, false)
		for _, p in list do
			if p.Parent then
				PlayerData.SaveSoon(p)
			end
		end
	end)
	LifeSystem.SetBankedHook(CrewStats.EarnedGems)
	local function watch(p: Player)
		local function check()
			if p:GetAttribute("InGame") == true then
				markStart(p)
			end
		end
		p:GetAttributeChangedSignal("InGame"):Connect(check)
		check()
		-- (A, 2026-12-07, fix list 2) the player list's columns
		p:GetAttributeChangedSignal("Tokens"):Connect(function()
			showTokens(p)
		end)
		showGrabbed(p)
		showTokens(p)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		task.spawn(watch, p)
	end
	-- (B, 2026-11-27, save data v2) nothing is dropped when a player leaves: the stats stay by UserId for the whole match
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only
function CrewStats.Export(userId: number): { [string]: number }?
	local s = stats[userId]
	if not s then
		return nil
	end
	return { G = s.Grabbed, C = s.Carried, K = s.KOs, R = s.Revives, E = s.Earned }
end
-- seconds since this heist's clock started on this server (0 before the first start)
function CrewStats.Elapsed(): number
	return if heistStartedAt then os.clock() - heistStartedAt else 0
end
-- a continued heist: the player's stats so far, and the heist's clock moved back by the seconds already played
function CrewStats.Seed(userId: number, t: any, elapsed: number?)
	if type(t) == "table" then
		local function n(v: any): number
			return if type(v) == "number" and v == v and v >= 0 then v else 0
		end
		stats[userId] = { Grabbed = n(t.G), Carried = n(t.C), KOs = n(t.K), Revives = n(t.R), Earned = n(t.E) }
		local p = Players:GetPlayerByUserId(userId)
		if p then
			showGrabbed(p) -- (A, 2026-12-07, fix list 2)
		end
	end
	if heistStartedAt == nil and type(elapsed) == "number" and elapsed == elapsed and elapsed > 0 then
		heistStartedAt = os.clock() - math.min(elapsed, 1e7)
	end
end

return CrewStats
