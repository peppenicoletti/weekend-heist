--!strict
-- ModeConfig (Agent B, 2026-12-17, Christmas update XU-01, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/
-- Weekend Heist/Christmas Update 2026 - Master Plan, section 4.2 contract 1): the game modes, their map, and which systems
-- each one turns on. Structure only: every number A tunes (timer, prices, payouts, odds) is in XmasEconomy.
--   * Casino: today's heist, unchanged. Blitz and Challenge (Santa's Challenge) run on the Workshop map.
--   * Gate: the Christmas modes exist only with ReleaseFlags.Update1 (off on live servers until the update's publish);
--     with it off, every reader sees "Casino".
--   * The match's mode: ReplicatedStorage attribute HeistMode, published by ServerScriptService/MapBoot when it mounts the
--     map and again by Systems/DifficultySystem.Lock, always one that belongs to the mounted map (MountedMap). Current()
--     is the only reader API (server and client).
--   * Phases (Systems/XmasMatch): ReplicatedStorage attributes XmasPhase ("Collect" | "Boss" | "Escape" | "Results"),
--     XmasPhaseAt and XmasEndsAt (Blitz), server time (workspace:GetServerTimeNow()). Clients only react to them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReleaseFlags = require(script.Parent.Parent:WaitForChild("ReleaseFlags"))

export type Mode = {
	Id: string, Map: string, Name: string,
	Xmas: boolean, -- a Christmas mode: its own rewards (XmasRewards), no casino win gems / unlocks / scene
	Timer: boolean, -- the collection ends at XmasEndsAt (Blitz)
	Boss: boolean, -- the looted mountain is not the win: Santa comes first (LoopState.SetHoldWin)
	Ticket: boolean, -- one start per UTC day (Santa's Challenge)
	Juggernaut: boolean, -- the casino's Juggernaut event may come
	Raids: boolean, -- the casino's guard raids may come (the Workshop has no RaidArea: A's map, request 4)
	Tutorial: boolean, -- the casino tutorial may run (its targets are casino coordinates)
	StoryIntro: boolean, -- the casino story intro plays at the start
}

local ModeConfig = {}

ModeConfig.Enabled = ReleaseFlags.Update1
ModeConfig.Season = "Xmas2026"

ModeConfig.Modes = {
	{ Id = "Casino", Map = "Casino", Name = "CASINO HEIST", Xmas = false, Timer = false, Boss = false, Ticket = false,
		Juggernaut = true, Raids = true, Tutorial = true, StoryIntro = true },
	{ Id = "Blitz", Map = "Workshop", Name = "BLITZ", Xmas = true, Timer = true, Boss = false, Ticket = false,
		Juggernaut = false, Raids = false, Tutorial = false, StoryIntro = false },
	{ Id = "Challenge", Map = "Workshop", Name = "SANTA'S CHALLENGE", Xmas = true, Timer = false, Boss = true, Ticket = true,
		Juggernaut = false, Raids = false, Tutorial = false, StoryIntro = false },
} :: { Mode }

-- the mode a map runs when none (or a wrong one) was asked for
ModeConfig.DefaultForMap = { Casino = "Casino", Workshop = "Blitz" } :: { [string]: string }

ModeConfig.Phases = { "Collect", "Boss", "Escape", "Results" }

-- the escape cutscene's length on the server (s): the results open after it. A's XmasEscape (XU-20) fits in it.
-- [Placeholder until XU-20 sets the cut's real length]
ModeConfig.EscapeSeconds = 12
-- from the end of the collection to the escape's first frame (s): the "TIME'S UP" moment and the fade (EndingCutscene)
ModeConfig.EscapeLead = 2.5

ModeConfig.ById = {} :: { [string]: Mode }
for _, m in ModeConfig.Modes do
	ModeConfig.ById[m.Id] = m
end

-- a mode that exists in this build (the Christmas ones only with the release switch on)
function ModeConfig.IsMode(id: any): boolean
	local m = if typeof(id) == "string" then ModeConfig.ById[id] else nil
	return m ~= nil and (ModeConfig.Enabled or not m.Xmas)
end

-- the mode a match on mapId runs: the asked one if it belongs to that map, else the published one if it does, else the
-- map's default (server: MapBoot and DifficultySystem.Lock)
function ModeConfig.ForMap(mapId: string, modeId: string?): string
	if not ModeConfig.Enabled then
		return "Casino"
	end
	if modeId and ModeConfig.IsMode(modeId) and ModeConfig.ById[modeId].Map == mapId then
		return modeId
	end
	local now = ReplicatedStorage:GetAttribute("HeistMode")
	if typeof(now) == "string" and ModeConfig.IsMode(now) and ModeConfig.ById[now].Map == mapId then
		return now
	end
	return ModeConfig.DefaultForMap[mapId] or "Casino"
end

function ModeConfig.CurrentId(): string
	local id = ReplicatedStorage:GetAttribute("HeistMode")
	return if ModeConfig.IsMode(id) then id :: string else "Casino"
end

-- the match's mode (Casino until MapBoot or the lock says otherwise)
function ModeConfig.Current(): Mode
	return ModeConfig.ById[ModeConfig.CurrentId()]
end

function ModeConfig.IsXmas(): boolean
	return ModeConfig.Current().Xmas
end

-- the Christmas phase (nil outside a Christmas match, or before its collection starts)
function ModeConfig.Phase(): string?
	local p = ReplicatedStorage:GetAttribute("XmasPhase")
	return if typeof(p) == "string" and p ~= "" then p else nil
end

return table.freeze(ModeConfig)
