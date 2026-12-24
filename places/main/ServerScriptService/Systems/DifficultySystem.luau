--!strict
-- DifficultySystem (Agent B, 2026-11-20, record B-2026-11-20-difficulty-maps): the match's map and difficulty, the saved
-- unlocks and the gem multiplier. Numbers and rules in Shared/DifficultyConfig.
--   * Lock(map, difficulty): once per server, when the first crew leaves the lobby (LobbyService; a quick Studio start uses
--     DevDifficulty). Publishes the ReplicatedStorage attributes HeistMap, Difficulty, DifficultyPrice (every tracked price
--     follows it, Shared/Economy) and DifficultyLocked. A player who starts the heist without a pad (no lobby) locks the
--     defaults, so the match is never left open.
--   * Unlocks: CanPick(player, map, difficulty) for the pad's leader; Victory(players) after a win (EndingService) moves each
--     player one step (DifficultyConfig.AfterWin), saves it and sets the player attribute NewUnlock = the unlocked name
--     (the results screen shows it). Player attribute HeistCleared mirrors the save (the pad's window reads it).
--   * ScaleGems(player, n): the match's gem rewards x the difficulty's Gems, with the fraction carried per player so small
--     rewards (a vault diamond's +1) add up exactly over the match.
--   * Extra lives (2026-11-20, record B-2026-11-20-difficulty-balance): the difficulty's ExtraLives per player and match,
--     counted by UserId (leaving and coming back does not refill them). TakeLife(player) spends one (LifeSystem's revive
--     hook, set in EventService); player attribute ExtraLives = how many are left (no HUD for it: the user had the heart
--     taken off, 2026-11-20).
--   * (B, 2026-12-17, Christmas update XU-01, record B-2026-12-17-xmas-m1-foundations) Lock(map, difficulty, mode): the map
--     is the one ServerScriptService/MapBoot mounted (Shared/MapRoot) whatever was asked, the difficulty stays within the
--     map's MaxDifficulty, and the game mode (Shared/Christmas/ModeConfig.ForMap: one of that map's) is published as
--     HeistMode (only with ReleaseFlags.Update1). DifficultyPrice = the difficulty's Prices x the mode's PriceFactor
--     (Shared/Christmas/XmasEconomy; 1 for the casino).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DifficultyConfig = require(ReplicatedStorage.Shared.DifficultyConfig)
local PlayerData = require(script.Parent.PlayerData)
local MapRoot = require(ReplicatedStorage.Shared.MapRoot) -- (B, 2026-12-17) CHRISTMAS
local ModeConfig = require(ReplicatedStorage.Shared.Christmas.ModeConfig)
local XmasEconomy = require(ReplicatedStorage.Shared.Christmas.XmasEconomy)

local DifficultySystem = {}

local IS_STUDIO = RunService:IsStudio()
local locked = false
local carry: { [Player]: number } = {}
local livesUsed: { [number]: number } = {} -- by UserId, for the whole server (one match per server)
local lockListeners: { (string, string) -> () } = {}

function DifficultySystem.IsLocked(): boolean
	return locked
end

function DifficultySystem.Current(): DifficultyConfig.Difficulty
	return DifficultyConfig.Current()
end

function DifficultySystem.OnLock(fn: (string, string) -> ())
	table.insert(lockListeners, fn)
end

-- sets the match's map and difficulty, once; returns the ids in force
-- (B, 2026-12-17) modeId: the game mode asked for (optional; the map's default otherwise)
function DifficultySystem.Lock(mapId: string?, diffId: string?, modeId: string?): (string, string)
	if locked then
		return DifficultyConfig.CurrentMap().Id, DifficultyConfig.Current().Id
	end
	local map = if DifficultyConfig.IsOpenMap(mapId) then mapId :: string else DifficultyConfig.DefaultMap
	-- (B, 2026-12-17) CHRISTMAS: the match runs on the map this server mounted, whatever was asked (never yields: the
	-- match server's crew is let in only once MapBoot has mounted, LobbyService.stepMatch)
	local mounted = MapRoot.Id()
	if ModeConfig.Enabled and not mounted then
		warn("[DifficultySystem] Lock before MapBoot mounted a map: " .. tostring(mapId))
	end
	if mounted and mounted ~= map and DifficultyConfig.MapById[mounted] then
		map = mounted
	end
	local d = (if diffId then DifficultyConfig.ById[diffId] else nil) or DifficultyConfig.ById[DifficultyConfig.DefaultDifficulty]
	d = DifficultyConfig.ForMap(map, d)
	local mode = ModeConfig.ForMap(map, modeId)
	locked = true
	if ModeConfig.Enabled then
		ReplicatedStorage:SetAttribute("HeistMode", mode)
	end
	ReplicatedStorage:SetAttribute("HeistMap", map)
	ReplicatedStorage:SetAttribute("Difficulty", d.Id)
	ReplicatedStorage:SetAttribute("DifficultyPrice", d.Prices * XmasEconomy.PriceFactor(mode))
	ReplicatedStorage:SetAttribute("DifficultyLocked", true)
	for _, p in Players:GetPlayers() do
		DifficultySystem.PublishLives(p)
	end
	for _, fn in lockListeners do
		task.spawn(fn, map, d.Id)
	end
	return map, d.Id
end

-- levels of `mapId` this player has cleared (Studio's DevAllDifficulties opens all of them)
function DifficultySystem.Cleared(player: Player, mapId: string): number
	return PlayerData.GetCleared(player, mapId)
end

function DifficultySystem.CanPick(player: Player, mapId: string, diffId: string): boolean
	local d = DifficultyConfig.ById[diffId]
	if not d or not DifficultyConfig.IsOpenMap(mapId) then
		return false
	end
	return d.Index <= DifficultyConfig.TopUnlocked(DifficultySystem.Cleared(player, mapId))
end

-- the difficulty a leader may pick: the asked one, or the hardest one they have open below it
function DifficultySystem.Allowed(player: Player, mapId: string, diffId: string?): string
	local d = (if diffId then DifficultyConfig.ById[diffId] else nil) or DifficultyConfig.ById[DifficultyConfig.DefaultDifficulty]
	local top = DifficultyConfig.TopUnlocked(DifficultySystem.Cleared(player, mapId))
	return DifficultyConfig.Difficulties[math.min(d.Index, top)].Id
end

local function publish(player: Player)
	local profile = PlayerData.Get(player)
	local text = if profile then DifficultyConfig.Format(profile.Cleared or {}) else ""
	if player:GetAttribute("HeistCleared") ~= text then
		player:SetAttribute("HeistCleared", text)
	end
end
DifficultySystem.Publish = publish

-- the gems of a match reward, x the difficulty (whole gems; the fraction waits for the next reward)
function DifficultySystem.ScaleGems(player: Player, n: number): number
	if n <= 0 then
		return 0
	end
	local mult = DifficultyConfig.Current().Gems
	if mult == 1 then
		return math.floor(n)
	end
	local exact = n * mult + (carry[player] or 0)
	local whole = math.floor(exact + 1e-6)
	carry[player] = exact - whole
	return whole
end

-- extra lives left for a player (0 until the match is set)
function DifficultySystem.LivesLeft(player: Player): number
	if not locked then
		return 0
	end
	return math.max(0, DifficultyConfig.Current().ExtraLives - (livesUsed[player.UserId] or 0))
end

function DifficultySystem.PublishLives(player: Player)
	local n = DifficultySystem.LivesLeft(player)
	if player:GetAttribute("ExtraLives") ~= n then
		player:SetAttribute("ExtraLives", n)
	end
end

-- a knock-out with a life left: spend it (LifeSystem then brings the player back)
function DifficultySystem.TakeLife(player: Player): boolean
	if DifficultySystem.LivesLeft(player) <= 0 then
		return false
	end
	livesUsed[player.UserId] = (livesUsed[player.UserId] or 0) + 1
	DifficultySystem.PublishLives(player)
	return true
end

-- a whole amount for many players at once (the victory bonus, a shower): rounded, no carry
function DifficultySystem.Gems(n: number): number
	return math.floor(n * DifficultyConfig.Current().Gems + 0.5)
end

-- the heist was won: every player of the heist moves one step on this map (never past the next difficulty)
function DifficultySystem.Victory(list: { Player })
	local map = DifficultyConfig.CurrentMap().Id
	local won = DifficultyConfig.Current().Index
	for _, p in list do
		if p.Parent then
			local before = PlayerData.GetCleared(p, map)
			local after = DifficultyConfig.AfterWin(before, won)
			if after > before and PlayerData.SetCleared(p, map, after) then
				local opened = DifficultyConfig.Difficulties[after + 1]
				if opened then
					p:SetAttribute("NewUnlock", opened.Name)
				end
				publish(p)
				PlayerData.SaveSoon(p)
			end
		end
	end
end

PlayerData.OnLoaded(function(player)
	publish(player)
end)
Players.PlayerRemoving:Connect(function(p)
	carry[p] = nil
end)

-- a player in the heist without a pad (no lobby, a Studio shortcut): the match takes the defaults (or DevDifficulty)
local function watchStart(player: Player)
	local function check()
		-- (B, 2026-11-27, release review #10) never for a player still in the hideout lobby (InLobby)
		if not locked and player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true then
			local dev = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevDifficulty") else nil
			DifficultySystem.Lock(DifficultyConfig.DefaultMap, if typeof(dev) == "string" then dev else nil)
		end
		DifficultySystem.PublishLives(player)
	end
	player:GetAttributeChangedSignal("InGame"):Connect(check)
	check()
end
Players.PlayerAdded:Connect(watchStart)
for _, p in Players:GetPlayers() do
	task.spawn(watchStart, p)
end

return DifficultySystem
