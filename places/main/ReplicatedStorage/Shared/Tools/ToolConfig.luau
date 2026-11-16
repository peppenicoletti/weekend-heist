--!strict
-- ToolConfig (Agent B, 2026-11-12; upgrades 2026-11-13): the collection tools 2-9. Tool 1 is the Hand
-- (LoopConfig.Upgrades.Tools.Hand). [Placeholder] every number here is provisional and must be balanced with the user.
--
-- Balance 2026-11-15 (user: "the whole game lasts about 1.5 hours", almost everything bought by the end; record
-- B-2026-11-15-balance-90min, simulator WeekendHeist/tools/balance_sim.py + balance_final.py): the tools yield about
-- half of before at the same tempo (Count / Rate / MaxChain halved, the die rolls every second), prices x0.5-0.6 and
-- upgrades dearer (UpgradeCost was 0.15 / 0.3 / 0.5 / 0.8). Sim solo ~88-91 min, tools at ~4, 8, 16, 26, 34, 46, 59,
-- 66 min. Old values: tool Cost 120 / 300 / 600 / 1100 / 1900 / 3200 / 5200 / 8000, DOUBLE DIE 600, DOUBLE CHIP 8000.
--
-- (2026-11-13) The die and the chip have a 4th, one-level upgrade: DOUBLE DIE (two dice, pips add up) and DOUBLE CHIP
-- (two chips, two full chains); they set the stats Dice / Chips to 2.
--
-- How a tool scales:
--   * its NUMBER sets its place in the ladder: a higher number has bigger base Stats and a higher Cost;
--   * its UPGRADES (user 2026-11-13: "every tool can be upgraded"): three per tool, like the Hand's (Power / Speed /
--     Range). Each upgrade drives one stat; Values[1] is the base, then one value per level (5 levels). The cost of
--     level n+1 is the tool's Cost * UpgradeCost[n]. They are merged into LoopConfig.Upgrades.Tools (see LoopUpgrades),
--     so A's UpgradeSystem sells them, LoopState keeps the levels (player attributes Up_<Id>) and the Upgrade window
--     shows them in its Tool tab while that tool is equipped.
--   * ToolConfig.StatsFor(id, levelOf) gives the resolved numbers (server ToolSystem and client ToolController).
--   * Multiplier is the yield: items per pulse = Count * Multiplier (Rate * Multiplier per second for streams,
--     MaxChain * Multiplier for the chain, Roll * PerPip * Multiplier for the die).
--
-- Modes: "Pulse"  one collection per Cooldown while the button is held (a tap = one pulse)
--        "Stream" continuous: Rate items per second while held
--        "Dice"   a 1-6 roll every Interval while held, Roll * PerPip * Multiplier items
--        "Chain"  throws a chip (Cooldown); the hit items chain to their neighbours wave after wave
-- Shapes (all measured from the player's head, along the aim): see ToolSystem for the exact tests.
--        "Box"    Reach deep, Width wide, Height tall, in front of the aim
--        "Scoop"  a sphere of Radius around the aimed point on the pile (aim ray up to Reach)
--        "Strip"  Reach long, Width wide, straight ahead on the flat (Down/Up: vertical band from the head)
--        "Cone"   Reach long, Angle = half-angle in degrees around the aim
--        "Around" a sphere of Radius around the player
--        "Chain"  throw up to Reach; SeedRadius/SeedCount at the hit, then ChainRadius/Branch per item and wave

export type ToolUpgrade = {
	Id: string, -- unique over all upgrades (LoopState level key)
	Name: string,
	Desc: string,
	Kind: string, -- "Power" | "Speed" | "Range": the row icon, same as the Hand's three
	Stat: string, -- the Stats key it sets
	Format: string, -- value text in the Upgrade window
	Values: { number }, -- level 1 (base) .. 5
	Costs: { number }?, -- optional: exact price of each next level (else the tool's Cost * UpgradeCost)
}
export type ToolDef = {
	Id: string,
	Number: number, -- 2..9: key to equip it and place in the ladder
	Name: string,
	Desc: string,
	Cost: number, -- tokens
	Mode: string,
	Shape: string,
	Color: Color3, -- effects tint
	Stats: { [string]: number }, -- base values
	Upgrades: { ToolUpgrade },
}

local ToolConfig = {}

-- cost of each next level, as a fraction of the tool's price (levels 2..5) [Placeholder]
ToolConfig.UpgradeCost = { 0.3, 0.55, 0.95, 1.5 }

-- Co-op (user 2026-11-15: "co-op shorter, but not by much: 2 players ~10 min less, 3 ~15, 4 ~17-18"). The vault is
-- one for everybody, so with more players every tool grab takes a share of its items (the Hand is never cut): index =
-- players in the server. Tokens stay whole for everyone. Past the table: the last entry x its size / players (the
-- group keeps the same pace). Sim: 2 / 3 / 4 players ~80 / ~76 / ~75 min (solo ~90).
ToolConfig.CoopYield = { 1, 0.5, 0.36, 0.28 }
function ToolConfig.CoopYieldFor(players: number): number
	local n = math.max(1, math.floor(players))
	local t = ToolConfig.CoopYield
	return t[n] or (t[#t] * #t / n)
end
-- the live share, published by the server (ToolSystem) as the ReplicatedStorage attribute CoopYield, so the server and
-- every client compute the same items (the client predicts its picks)
function ToolConfig.CurrentYield(): number
	local v = game:GetService("ReplicatedStorage"):GetAttribute("CoopYield")
	return if typeof(v) == "number" and v > 0 then v else 1
end
local KIND_ICON = { Power = "vault", Speed = "clock", Range = "magnet" } -- UiIcons keys, as the Hand's rows

ToolConfig.Tools = {
	{
		Id = "CroupierPaddle", Number = 2, Name = "CROUPIER PADDLE", Cost = 60,
		Desc = "One wide sweep pulls the bundles in front of you",
		Mode = "Pulse", Shape = "Box", Color = Color3.fromRGB(150, 98, 58),
		Stats = { Cooldown = 1.2, Reach = 7, Width = 6, Height = 4, Count = 4, Multiplier = 1 },
		Upgrades = {
			{ Id = "PaddleCount", Name = "WIDER SWEEP", Desc = "More bundles in every sweep", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 4, 5, 6, 7, 8 } },
			{ Id = "PaddleSpeed", Name = "QUICK SWEEP", Desc = "Less wait between sweeps", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 1.2, 1.05, 0.9, 0.78, 0.66 } },
			{ Id = "PaddleReach", Name = "LONG PADDLE", Desc = "Sweep bundles from farther away", Kind = "Range", Stat = "Reach", Format = "%d studs", Values = { 7, 8, 9, 10, 11 } },
		},
	},
	{
		Id = "CashBucket", Number = 3, Name = "CASH BUCKET", Cost = 160,
		Desc = "Scoops a bucketful where you aim",
		Mode = "Pulse", Shape = "Scoop", Color = Color3.fromRGB(205, 40, 50),
		Stats = { Cooldown = 1.3, Reach = 10, Radius = 3.2, Count = 5, Multiplier = 1 },
		Upgrades = {
			{ Id = "BucketCount", Name = "BIGGER BUCKET", Desc = "More bundles in every scoop", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 5, 6, 7, 8, 10 } },
			{ Id = "BucketSpeed", Name = "QUICK SCOOP", Desc = "Less wait between scoops", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 1.3, 1.15, 1.0, 0.88, 0.76 } },
			{ Id = "BucketRadius", Name = "WIDE SCOOP", Desc = "Scoop a wider spot", Kind = "Range", Stat = "Radius", Format = "%.1f studs", Values = { 3.2, 3.6, 4.0, 4.4, 4.8 } },
		},
	},
	{
		Id = "LuckyDie", Number = 4, Name = "LUCKY DIE", Cost = 330,
		Desc = "Rolls every second: the number is how much you grab",
		Mode = "Dice", Shape = "Scoop", Color = Color3.fromRGB(225, 35, 45),
		Stats = { Interval = 1.0, Reach = 10, Radius = 3.6, PerPip = 1, Multiplier = 1.25, Dice = 1 },
		Upgrades = {
			{ Id = "DieLuck", Name = "LOADED DIE", Desc = "More bundles for every pip", Kind = "Power", Stat = "Multiplier", Format = "x%.2f", Values = { 1.25, 1.4, 1.6, 1.8, 2.0 } },
			{ Id = "DieSpeed", Name = "FAST ROLLS", Desc = "Roll more often", Kind = "Speed", Stat = "Interval", Format = "%.2fs", Values = { 1.0, 0.9, 0.8, 0.7, 0.6 } },
			{ Id = "DieRadius", Name = "WIDE SCOOP", Desc = "Each roll grabs a wider spot", Kind = "Range", Stat = "Radius", Format = "%.1f studs", Values = { 3.6, 4.0, 4.4, 4.8, 5.2 } },
			-- user 2026-11-13: an upgrade of its own unlocks a second die; both roll together and the pips add up (2-12)
			{ Id = "DieDouble", Name = "DOUBLE DIE", Desc = "Roll two dice at once: the pips add up", Kind = "Power", Stat = "Dice", Format = "%d dice", Values = { 1, 2 }, Costs = { 650 } },
		},
	},
	{
		Id = "BillRake", Number = 5, Name = "BILL RAKE", Cost = 620,
		Desc = "Rakes a long strip straight ahead",
		Mode = "Pulse", Shape = "Strip", Color = Color3.fromRGB(60, 170, 90),
		Stats = { Cooldown = 1.4, Reach = 16, Width = 3, Down = 10, Up = 4, Count = 8, Multiplier = 1 },
		Upgrades = {
			{ Id = "RakeCount", Name = "MORE TINES", Desc = "More bundles in every pull", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 8, 10, 11, 13, 15 } },
			{ Id = "RakeSpeed", Name = "QUICK RAKE", Desc = "Less wait between pulls", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 1.4, 1.25, 1.1, 0.95, 0.8 } },
			{ Id = "RakeReach", Name = "LONG RAKE", Desc = "Rake a longer strip", Kind = "Range", Stat = "Reach", Format = "%d studs", Values = { 16, 18, 20, 22, 24 } },
		},
	},
	{
		Id = "BillVacuum", Number = 6, Name = "BILL VACUUM", Cost = 1100,
		Desc = "Hold to suck cash in a narrow cone",
		Mode = "Stream", Shape = "Cone", Color = Color3.fromRGB(240, 130, 30),
		Stats = { Rate = 7, Reach = 11, Angle = 12, Multiplier = 1 },
		Upgrades = {
			{ Id = "VacuumRate", Name = "MORE SUCTION", Desc = "More bundles every second", Kind = "Power", Stat = "Rate", Format = "%d/s", Values = { 7, 9, 10, 12, 14 } },
			{ Id = "VacuumAngle", Name = "WIDE NOZZLE", Desc = "A wider suction cone", Kind = "Speed", Stat = "Angle", Format = "%d deg", Values = { 12, 14, 16, 18, 20 } },
			{ Id = "VacuumReach", Name = "LONG TUBE", Desc = "Suck from farther away", Kind = "Range", Stat = "Reach", Format = "%.1f studs", Values = { 11, 12.5, 14, 15.5, 17 } },
		},
	},
	{
		Id = "BandMagnet", Number = 7, Name = "BAND MAGNET", Cost = 1900,
		Desc = "Pulses pull every bundle around you by its metal band",
		Mode = "Pulse", Shape = "Around", Color = Color3.fromRGB(60, 150, 255),
		Stats = { Cooldown = 1.6, Radius = 9, Count = 13, Multiplier = 1 },
		Upgrades = {
			{ Id = "MagnetCount", Name = "STRONGER PULL", Desc = "More bundles in every pulse", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 13, 15, 18, 20, 23 } },
			{ Id = "MagnetSpeed", Name = "FAST CHARGE", Desc = "Less wait between pulses", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 1.6, 1.45, 1.3, 1.15, 1.0 } },
			{ Id = "MagnetRadius", Name = "BIG FIELD", Desc = "Pull from a wider circle", Kind = "Range", Stat = "Radius", Format = "%d studs", Values = { 9, 10, 11, 12, 13 } },
		},
	},
	{
		Id = "IndustrialVacuum", Number = 8, Name = "INDUSTRIAL VACUUM", Cost = 3200,
		Desc = "Backpack vacuum: a wide, fast, nonstop stream",
		Mode = "Stream", Shape = "Cone", Color = Color3.fromRGB(250, 200, 40),
		Stats = { Rate = 13, Reach = 15, Angle = 26, Multiplier = 1 },
		Upgrades = {
			{ Id = "IndustrialRate", Name = "TURBO MOTOR", Desc = "More bundles every second", Kind = "Power", Stat = "Rate", Format = "%d/s", Values = { 13, 16, 18, 21, 24 } },
			{ Id = "IndustrialAngle", Name = "WIDE MOUTH", Desc = "A wider suction cone", Kind = "Speed", Stat = "Angle", Format = "%d deg", Values = { 26, 29, 32, 35, 38 } },
			{ Id = "IndustrialReach", Name = "LONG HOSE", Desc = "Suck from farther away", Kind = "Range", Stat = "Reach", Format = "%.1f studs", Values = { 15, 16.5, 18, 19.5, 21 } },
		},
	},
	{
		Id = "DominoChip", Number = 9, Name = "DOMINO CHIP", Cost = 5000,
		Desc = "Throw it at the pile: the cash it hits sets off a chain",
		Mode = "Chain", Shape = "Chain", Color = Color3.fromRGB(200, 25, 40),
		Stats = {
			Cooldown = 2.6, Reach = 40, Speed = 75, -- throw range (studs) and chip speed (studs/s)
			SeedRadius = 3, SeedCount = 4, -- first items around the hit
			ChainRadius = 2.6, Branch = 2, MaxFront = 7, -- each item sets off up to Branch neighbours; at most MaxFront per wave
			WaveDelay = 0.09, MaxWaves = 14, MaxChain = 30, Multiplier = 1,
			Chips = 1, ChipSpread = 8, -- chips per throw; with two, each flies this many degrees left / right of the aim
		},
		Upgrades = {
			{ Id = "ChipChain", Name = "LONGER CHAIN", Desc = "More bundles in every chain", Kind = "Power", Stat = "MaxChain", Format = "%d items", Values = { 30, 35, 41, 48, 55 } },
			{ Id = "ChipSpeed", Name = "QUICK THROW", Desc = "Less wait between throws", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 2.6, 2.35, 2.1, 1.85, 1.6 } },
			{ Id = "ChipJump", Name = "CHAIN JUMP", Desc = "The chain jumps farther", Kind = "Range", Stat = "ChainRadius", Format = "%.1f studs", Values = { 2.6, 2.9, 3.2, 3.5, 3.8 } },
			-- user 2026-11-13: an upgrade of its own throws two chips together, each with its own full chain
			{ Id = "ChipDouble", Name = "DOUBLE CHIP", Desc = "Throw two chips at once: two full chains", Kind = "Power", Stat = "Chips", Format = "%d chips", Values = { 1, 2 }, Costs = { 9500 } },
		},
	},
} :: { ToolDef }

ToolConfig.ById = {} :: { [string]: ToolDef }
ToolConfig.ByNumber = {} :: { [number]: ToolDef }
for _, def in ToolConfig.Tools do
	ToolConfig.ById[def.Id] = def
	ToolConfig.ByNumber[def.Number] = def
end

-- Studio-only testing (user 2026-11-12): these accounts own every tool in Studio. Live players are never affected.
-- ReplicatedStorage attribute DevAllTools = true does the same for everyone in a Studio playtest (agents' test accounts).
ToolConfig.DevOwners = {
	[3589758511] = true, -- pep_penicoletti
} :: { [number]: boolean }

-- Resolved stats of a tool. levelOf(upgradeId) -> level (1 = base); nil = every upgrade at level 1.
-- yield: the co-op share of every grab (ToolConfig.CurrentYield()); nil = 1. It scales Items, ItemsPerSecond and
-- ChainItems and is kept as Yield for the die (its count is computed per roll).
function ToolConfig.StatsFor(id: string, levelOf: ((string) -> number)?, yield: number?): { [string]: number }
	local def = ToolConfig.ById[id]
	local out: { [string]: number } = {}
	if not def then
		return out
	end
	for stat, base in def.Stats do
		out[stat] = base
	end
	for _, up in def.Upgrades do
		local lv = if levelOf then levelOf(up.Id) else 1
		lv = math.clamp(math.floor(if typeof(lv) == "number" then lv else 1), 1, #up.Values)
		out[up.Stat] = up.Values[lv]
	end
	-- derived: items one pulse may take (Pulse), items per second (Stream), chain cap (Chain)
	local y = if typeof(yield) == "number" and yield > 0 then yield else 1
	out.Yield = y
	if out.Count then
		out.Items = math.max(1, math.floor(out.Count * (out.Multiplier or 1) * y + 0.5))
	end
	if out.Rate then
		out.ItemsPerSecond = out.Rate * (out.Multiplier or 1) * y
	end
	if out.MaxChain then
		out.ChainItems = math.max(1, math.floor(out.MaxChain * (out.Multiplier or 1) * y + 0.5))
	end
	return out
end

-- base stats (every upgrade at level 1)
function ToolConfig.Stats(id: string): { [string]: number }
	return ToolConfig.StatsFor(id, nil)
end

-- The upgrade ladders in LoopConfig.Upgrades.Tools format ({ [toolId] = { Name, Icon, Upgrades = { def... } } }).
-- def = { Id, Name, Desc, Icon, Stat, Format, Levels = { { Value, Cost } } }; Stat is a player attribute LoopState sets
-- for the equipped tool ("Tool_<UpgradeId>").
function ToolConfig.LoopUpgrades(): { [string]: any }
	local out = {}
	for _, def in ToolConfig.Tools do
		local ups = {}
		for _, up in def.Upgrades do
			local levels = {}
			for i, v in up.Values do
				local cost = 0
				if i > 1 then
					local fixed = up.Costs and up.Costs[i - 1]
					cost = if fixed then fixed else math.max(5, math.floor(def.Cost * ToolConfig.UpgradeCost[i - 1] / 5 + 0.5) * 5)
				end
				levels[i] = { Value = v, Cost = cost }
			end
			table.insert(ups, { Id = up.Id, Name = up.Name, Desc = up.Desc, Icon = KIND_ICON[up.Kind] or "upgrade", Stat = "Tool_" .. up.Id, Format = up.Format, Levels = levels })
		end
		out[def.Id] = { Name = def.Name, Icon = "handTool", Upgrades = ups }
	end
	return out
end

return ToolConfig
