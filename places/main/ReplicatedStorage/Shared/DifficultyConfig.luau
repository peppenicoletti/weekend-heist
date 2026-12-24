--!strict
-- DifficultyConfig (Agent B, 2026-11-20, record B-2026-11-20-difficulty-maps): the heist's maps and difficulties, read by
-- the server and the clients.
-- User 2026-11-20: "3 difficolta normal hard e impossibile"; at the lobby pad the first player picks the map and its
-- difficulty (besides the crew size); the Casino is the only map, the others COMING SOON; "il player deve fare prima la
-- normal poi sblocca la hard e cosi via".
--   * Effects (multipliers on the NORMAL game): Prices = every token price (Shared/Economy, attribute DifficultyPrice);
--     Guards = guards per raid (raid frequency unchanged); GuardHealth / JuggernautHealth = their HP; Gems = the gems earned
--     in the match (rains, the juggernaut's shower, vault diamonds) and the victory bonus.
--   * Match: set once, when the first crew leaves the lobby (Systems/DifficultySystem): ReplicatedStorage attributes HeistMap,
--     Difficulty, DifficultyPrice, DifficultyLocked. Until then Current() is NORMAL.
--   * Unlocks (saved, per map; PlayerData profile Cleared = { [mapId] = levels cleared, 0..3 }): a WIN unlocks the next
--     difficulty of the player's own progress, never skipping ahead (user: a friend's IMPOSSIBLE win unlocks only HARD for a
--     newcomer). Player attribute HeistCleared = "Casino:1" (Format / Parse).
--   * Balance fixes (2026-11-20, record B-2026-11-20-difficulty-balance; the user's choices after the analysis):
--     IMPOSSIBLE prices x1.8 (was x2.2: the Domino Chip's upgrades did not fit in a match); ExtraLives = knock-outs a
--     player survives per match (the bag drops, the player comes back at the spawn: Systems/LifeSystem); JuggernautPace =
--     the Juggernaut's level minutes x this (its level follows progress, as the matches are longer); FreeBat = everyone
--     starts with the Baseball Bat and the raids / Juggernaut come even if nobody bought a weapon.
--   * Studio only: ReplicatedStorage attribute DevAllDifficulties = true unlocks every difficulty for everyone;
--     DevDifficulty = "Hard" is the difficulty of a quick Studio start (MainMenu's DevDepart, no pad).
--   * (B, 2026-12-17, Christmas update XU-01, record B-2026-12-17-xmas-m1-foundations) the Christmas map Workshop is in
--     MapById only (not in Maps: the pad's map cards stay as they are until A's pad work, XU-18), open only with
--     ReleaseFlags.Update1. MaxDifficulty: the hardest difficulty index a match on that map runs (the Christmas modes
--     have their own numbers, Shared/Christmas/XmasEconomy).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ReleaseFlags = require(script.Parent:WaitForChild("ReleaseFlags")) -- (B, 2026-12-17) CHRISTMAS

local DifficultyConfig = {}

export type Difficulty = {
	Id: string, Index: number, Name: string, Color: Color3, Dark: Color3,
	Prices: number, Guards: number, GuardHealth: number, JuggernautHealth: number, Gems: number,
	ExtraLives: number, JuggernautPace: number, FreeBat: boolean,
	Lines: { string },
}
-- Image: the map card's picture on the pad's window (user 2026-11-20: "un'immagine del casino" instead of the blue face)
export type Map = { Id: string, Name: string, Desc: string, Open: boolean, Image: string?, MaxDifficulty: number? }

local hex = Color3.fromHex
DifficultyConfig.Difficulties = {
	{ Id = "Normal", Index = 1, Name = "NORMAL", Color = hex("8CFF00"), Dark = hex("129E00"),
		Prices = 1, Guards = 1, GuardHealth = 1, JuggernautHealth = 1, Gems = 1,
		ExtraLives = 0, JuggernautPace = 1, FreeBat = false,
		Lines = { "The heist as it is", "Normal prices and guards", "Gems x1" } },
	{ Id = "Hard", Index = 2, Name = "HARD", Color = hex("FFA200"), Dark = hex("B85A00"),
		Prices = 1.5, Guards = 2, GuardHealth = 1.5, JuggernautHealth = 2, Gems = 1.5,
		ExtraLives = 0, JuggernautPace = 1.4, FreeBat = true, -- (pace: a HARD match is ~1.4x a NORMAL one, simulated) (A, 2026-11-29: no extra life, user "togli la vita extra" with the Robux REVIVE; was 1)
		Lines = { "Prices x1.5", "Guards x2, their HP x1.5", "Juggernaut HP x2", "Gems x1.5", "Free bat" } },
	{ Id = "Impossible", Index = 3, Name = "IMPOSSIBLE", Color = hex("FF2A2A"), Dark = hex("9E0008"),
		Prices = 1.8, Guards = 2, GuardHealth = 2, JuggernautHealth = 3.5, Gems = 2.5, -- prices x1.8 (was 2.2, user 2026-11-20)
		ExtraLives = 0, JuggernautPace = 1.6, FreeBat = true, -- (pace: ~1.6x a NORMAL match at x1.8 prices, simulated) (A, 2026-11-29: no extra life; was 1)
		Lines = { "Prices x1.8", "Guards x2, their HP x2", "Juggernaut HP x3.5", "Gems x2.5", "Free bat" } },
} :: { Difficulty }

DifficultyConfig.Maps = {
	-- picture: the main hall from the slot machines' corner (Studio capture, WeekendHeist/assets/ui/map_casino_card.png;
	-- uploaded by 3589751967, "Use" granted to the universe on the user's OK)
	{ Id = "Casino", Name = "CASINO", Desc = "Burn the casino's vault", Open = true, Image = "rbxassetid://72754752427565" },
	{ Id = "Soon1", Name = "COMING SOON", Desc = "A new heist is on its way", Open = false },
	{ Id = "Soon2", Name = "COMING SOON", Desc = "A new heist is on its way", Open = false },
} :: { Map }

DifficultyConfig.DefaultMap = "Casino"
DifficultyConfig.DefaultDifficulty = "Normal"

DifficultyConfig.ById = {} :: { [string]: Difficulty }
for _, d in DifficultyConfig.Difficulties do
	DifficultyConfig.ById[d.Id] = d
end
DifficultyConfig.MapById = {} :: { [string]: Map }
for _, m in DifficultyConfig.Maps do
	DifficultyConfig.MapById[m.Id] = m
end
-- (B, 2026-12-17) CHRISTMAS: the Workshop (A's map, XU-15; ServerScriptService/MapBoot mounts it). Name / Desc / Image are
-- the pad's to set (A, XU-18).
DifficultyConfig.MapById.Workshop = { Id = "Workshop", Name = "WORKSHOP", Desc = "Santa's workshop", Open = ReleaseFlags.Update1,
	MaxDifficulty = 1 }

-- (B, 2026-12-17) a difficulty within what a map allows (its MaxDifficulty)
function DifficultyConfig.ForMap(mapId: string, d: Difficulty): Difficulty
	local m = DifficultyConfig.MapById[mapId]
	local cap = if m and m.MaxDifficulty then math.clamp(m.MaxDifficulty, 1, #DifficultyConfig.Difficulties) else nil
	if cap and d.Index > cap then
		return DifficultyConfig.Difficulties[cap]
	end
	return d
end

function DifficultyConfig.IsOpenMap(id: any): boolean
	local m = if typeof(id) == "string" then DifficultyConfig.MapById[id] else nil
	return m ~= nil and m.Open
end

-- the match's difficulty (NORMAL until the first crew leaves the lobby)
function DifficultyConfig.Current(): Difficulty
	local id = ReplicatedStorage:GetAttribute("Difficulty")
	return (if typeof(id) == "string" then DifficultyConfig.ById[id] else nil) or DifficultyConfig.ById[DifficultyConfig.DefaultDifficulty]
end

function DifficultyConfig.CurrentMap(): Map
	local id = ReplicatedStorage:GetAttribute("HeistMap")
	return (if typeof(id) == "string" then DifficultyConfig.MapById[id] else nil) or DifficultyConfig.MapById[DifficultyConfig.DefaultMap]
end

function DifficultyConfig.IsLocked(): boolean
	return ReplicatedStorage:GetAttribute("DifficultyLocked") == true
end

-- Studio: every difficulty open (test flag)
function DifficultyConfig.DevAll(): boolean
	return RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevAllDifficulties") == true
end

-- the highest difficulty index open to a player who cleared `cleared` levels of a map
function DifficultyConfig.TopUnlocked(cleared: number): number
	if DifficultyConfig.DevAll() then
		return #DifficultyConfig.Difficulties
	end
	return math.clamp(math.floor(cleared) + 1, 1, #DifficultyConfig.Difficulties)
end

-- a win at difficulty index `won`: the player's cleared count after it. Only the next step of the player's own progress
-- (a win at or above the top difficulty they have open); a win below it changes nothing.
function DifficultyConfig.AfterWin(cleared: number, won: number): number
	cleared = math.clamp(math.floor(cleared), 0, #DifficultyConfig.Difficulties)
	if won >= cleared + 1 then
		return math.min(cleared + 1, #DifficultyConfig.Difficulties)
	end
	return cleared
end

-- player attribute HeistCleared: "Casino:1,Other:0"
function DifficultyConfig.Format(cleared: { [string]: number }): string
	local parts = {}
	for _, m in DifficultyConfig.Maps do
		local n = cleared[m.Id]
		if n and n > 0 then
			table.insert(parts, m.Id .. ":" .. tostring(n))
		end
	end
	return table.concat(parts, ",")
end

function DifficultyConfig.Parse(text: any): { [string]: number }
	local out: { [string]: number } = {}
	if typeof(text) == "string" then
		for id, n in text:gmatch("(%w+):(%d+)") do
			if DifficultyConfig.MapById[id] then
				out[id] = math.clamp(tonumber(n) or 0, 0, #DifficultyConfig.Difficulties)
			end
		end
	end
	return out
end

-- what a locked difficulty card says
function DifficultyConfig.LockText(index: number): string
	local prev = DifficultyConfig.Difficulties[index - 1]
	return if prev then "WIN " .. prev.Name .. " TO UNLOCK" else ""
end

return DifficultyConfig
