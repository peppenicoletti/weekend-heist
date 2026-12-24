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
-- Economy v5 (Agent A, 2026-11-16, user's deep rebalance; record A-2026-11-16-economy-rebalance): prices come from
-- Shared.Economy (x the crew's price factor), and the stats aim at Economy.Tools[id].Rate (items per second, base -> max).
-- Tools come in pairs that lift the same cash packs (Economy.Tools[id].Lift, the stat Lift): a tool takes only the items
-- its lift allows. Upgrades add x1.5 in all; the ladders have 1-4 levels; all of a tool's normal levels together cost
-- Economy.UpgradeBudget x its price. DOUBLE DIE stays inside the Die's x1.5 (two dice, each pip worth
-- Economy.DoubleDie.PipValue); DOUBLE CHIP keeps x2. No co-op yield cut any more (user: co-op is balanced by prices only).
-- Before v5: Cost 60 / 160 / 330 / 620 / 1100 / 1900 / 3200 / 5000, UpgradeCost 0.3 / 0.55 / 0.95 / 1.5, CoopYield
-- 1 / 0.5 / 0.36 / 0.28, and bigger upgrade ladders (Paddle 4-8 per 1.2-0.66 s, Chip 30-55 per 2.6-1.6 s, ...).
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
	BlackMarket: boolean?, -- Agent B 2026-11-20: needs its Black Market unlock (Shared/GearConfig) to be bought
	-- (Agent A, 2026-11-27, user) the tool pulls the money in: the own cash flies into the tool; with every other tool
	-- (and the Hand) it comes towards the player instead (MountainGrab, MoneyRush)
	PullsCash: boolean?,
}

local Economy = require(script.Parent.Parent:WaitForChild("Economy"))

local ToolConfig = {}

-- cost of each next level, as a fraction of the tool's price (levels 2..5), scaled per tool to Economy.UpgradeBudget
ToolConfig.UpgradeCost = Economy.UpgradeCost

-- Co-op (user 2026-11-15: "co-op shorter, but not by much: 2 players ~10 min less, 3 ~15, 4 ~17-18"). The vault is
-- one for everybody, so with more players every tool grab takes a share of its items (the Hand is never cut): index =
-- players in the server. Tokens stay whole for everyone. Past the table: the last entry x its size / players (the
-- group keeps the same pace). Sim: 2 / 3 / 4 players ~80 / ~76 / ~75 min (solo ~90).
-- Economy v5 (user 2026-11-16): co-op never weakens the tools any more, so every share is 1 (kept for the attribute).
-- (Agent A, 2026-11-23, user: a crew of 4 a little over 30 min; the user chose this over the 2026-11-16 rule, for 4
-- players only; record A-2026-11-23-match-length): with 4 players every tool grab takes 80%. The Hand is never cut.
ToolConfig.CoopYield = { 1, 1, 1, 0.8 }
function ToolConfig.CoopYieldFor(players: number): number
	local n = math.max(1, math.floor(players))
	return ToolConfig.CoopYield[n] or 1
end
-- the live share, published by the server (ToolSystem) as the ReplicatedStorage attribute CoopYield, so the server and
-- every client compute the same items (the client predicts its picks)
function ToolConfig.CurrentYield(): number
	local v = game:GetService("ReplicatedStorage"):GetAttribute("CoopYield")
	return if typeof(v) == "number" and v > 0 then v else 1
end
local KIND_ICON = { Power = "vault", Speed = "clock", Range = "magnet", Capacity = "bag" } -- UiIcons keys, as the Hand's rows (Capacity: B, 2026-12-18, RackV2)

-- Stronger tools (Agent A, 2026-11-23, user: shorter match, solo ~65-70 min, the last tools boosted most; record
-- A-2026-11-23-tools-lift-popups, tools/balance/yB_values.md proposal N). Count / rate stats and their Power upgrade
-- Values x1.65 Die (PerPip; the user's pick of proposal N was x1.47, raised so the Die still beats the Bucket that now
-- lifts packs of 5), x1.27 Rake, x1.30 Bill Vacuum, x1.32 Magnet, x1.80 Industrial
-- Vacuum, x1.70 Chip (MaxChain) and Gauntlet; shapes widened so they hold the extra items (Rake Width, Die Radius, vacuum
-- Angles, Chip SeedCount/MaxFront). The Paddle and the Bucket keep their stats: lifting packs of 5 is their boost. Old values: ServerStorage/Backups/ToolsLift_2026-11-23/ToolConfig_before.
-- (Agent A, 2026-11-24, user) the Croupier Paddle and the Bill Vacuum are out of the game: their entries left this list
-- and the numbers are 2..8 (Bucket 2 ... Gauntlet 8). Their models (Assets/Tools), animations (Shared/Tools/Data) and the
-- per-tool tables in the clients stay; the entries are in ServerStorage/Backups/RemovePaddleBillVac_2026-11-24/
-- ToolConfig_before (record A-2026-11-24-remove-paddle-billvac).
-- (Agent A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments; user: "rendi i cooldown piu veloci e aggiusti la
-- quantita di presa quanto ha ridotto il cooldown per presa", answers: -40%, same money per second, the Hand unchanged)
-- every Pulse / Dice / Chain tool waits about 40% less and takes the same share less per grab: the count is the old one
-- x0.6 rounded, and the cooldowns follow that rounded count (old x count/old count), so items per second and the upgrade
-- gains stay as they were. Chip: SeedCount and MaxFront x0.6 too (the chain keeps its waves). The Industrial Vacuum is a
-- stream (no cooldown). Was: Bucket 11 / 22 at 1.19 / 1.12 / 1.05 / 0.99 s; Die every 1.0 / 0.95 / 0.91 s, PerPip 6.44;
-- Rake 33 / 39 / 43 at 1.25 / 1.18 / 1.11 / 1.04; Magnet 54 / 57 / 61 / 65 at 1.51 / 1.42 / 1.33 / 1.24; Chip 177 / 203 /
-- 230 / 257 at 2.56 / 2.3 / 2.08 / 1.9 (SeedCount 19, MaxFront 32); Gauntlet 75 / 80 / 85 / 90 at 1.2 / 1.13 / 1.06 / 1.0.
-- Before: ServerStorage/Backups/GrabFeel_2026-12-11/ToolConfig_before.
ToolConfig.Tools = {
	{
		Id = "CashBucket", Number = 2, Name = "CASH BUCKET", Cost = Economy.Tools.CashBucket.Price, PullsCash = true,
		Desc = "Scoops a bucketful where you aim",
		Mode = "Pulse", Shape = "Scoop", Color = Color3.fromRGB(205, 40, 50),
		Stats = { Cooldown = 0.757, Reach = 10, Radius = 4.8, Count = 7, Multiplier = 1 }, -- 8.4 -> 12.1 items/s (mountain x2, sim R1; was Radius 3.2, Count 4)
		-- (A, 2026-12-10, record A-2026-12-10-analytics-progression-description; user: the tutorial's last upgrade must show
		-- the jump, "diminuisci un po i soldi presi ... quando non e maxato e aumentali da maxato") BIGGER BUCKET 14 -> 17 became
		-- 11 -> 22. The user will test it and may ask for 12 -> 19 instead. (2026-12-11: 7 -> 14 with the -40% cooldowns, above.)
		Upgrades = {
			{ Id = "BucketCount", Name = "BIGGER BUCKET", Desc = "More bundles in every scoop", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 7, 14 } },
			{ Id = "BucketSpeed", Name = "QUICK SCOOP", Desc = "Less wait between scoops", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 0.757, 0.713, 0.668, 0.63 } },
			{ Id = "BucketRadius", Name = "WIDE SCOOP", Desc = "Scoop a wider spot", Kind = "Range", Stat = "Radius", Format = "%.1f studs", Values = { 4.8, 5.3, 5.9, 6.4, 7 } },
		},
	},
	{
		Id = "LuckyDie", Number = 3, Name = "LUCKY DIE", Cost = Economy.Tools.LuckyDie.Price,
		Desc = "Rolls nonstop: the number is how much you grab",
		Mode = "Dice", Shape = "Scoop", Color = Color3.fromRGB(225, 35, 45),
		Stats = { Interval = 0.6, Reach = 10, Radius = 6.1, PerPip = 3.864, Multiplier = 1.0, Dice = 1 }, -- (A, 2026-12-10) PerPip 5.6 -> 6.44 (+15%), so the Die still beats the Bucket maxed at 22 a scoop (2026-12-11: both -40%, 3.864 a pip against 14); -- 8.4 -> 12.6 items/s (mountain x2, sim R1; was Radius 3.6, PerPip 1; a roll rounds pips x PerPip)
		Upgrades = {
			{ Id = "DieLuck", Name = "LOADED DIE", Desc = "More bundles for every pip", Kind = "Power", Stat = "Multiplier", Format = "x%.2f", Values = { 1.0, 1.05, 1.1 } },
			{ Id = "DieSpeed", Name = "FAST ROLLS", Desc = "Roll more often", Kind = "Speed", Stat = "Interval", Format = "%.2fs", Values = { 0.6, 0.57, 0.546 } },
			{ Id = "DieRadius", Name = "WIDE SCOOP", Desc = "Each roll grabs a wider spot", Kind = "Range", Stat = "Radius", Format = "%.1f studs", Values = { 6.1, 6.8, 7.4, 8.1, 8.7 } },
			-- user 2026-11-13: an upgrade of its own unlocks a second die; both roll together and the pips add up (2-12)
			-- Economy v5: inside the Die's x1.5, each pip of two dice is worth Economy.DoubleDie.PipValue (StatsFor)
			{ Id = "DieDouble", Name = "DOUBLE DIE", Desc = "Roll two dice at once: the pips add up", Kind = "Power", Stat = "Dice", Format = "%d dice", Values = { 1, 2 }, Costs = { Economy.DoubleDie.Price } },
		},
	},
	{
		Id = "BillRake", Number = 4, Name = "BILL RAKE", Cost = Economy.Tools.BillRake.Price,
		Desc = "Rakes a long strip straight ahead",
		Mode = "Pulse", Shape = "Strip", Color = Color3.fromRGB(60, 170, 90),
		Stats = { Cooldown = 0.758, Reach = 16, Width = 6.3, Down = 10, Up = 4, Count = 20, Multiplier = 1 }, -- 14.4 -> 22.1 items/s (mountain x2, sim R1: measured x1.83 at Count 16; was Width 3, Count 8)
		Upgrades = {
			{ Id = "RakeCount", Name = "MORE TINES", Desc = "More bundles in every pull", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 20, 24, 26 } },
			{ Id = "RakeSpeed", Name = "QUICK RAKE", Desc = "Less wait between pulls", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 0.758, 0.715, 0.673, 0.63 } },
			{ Id = "RakeReach", Name = "LONG RAKE", Desc = "Rake a longer strip", Kind = "Range", Stat = "Reach", Format = "%d studs", Values = { 16, 18, 20, 22, 24 } },
		},
	},
	{
		Id = "BandMagnet", Number = 5, Name = "BAND MAGNET", Cost = Economy.Tools.BandMagnet.Price, PullsCash = true,
		Desc = "Aim at the pile: pulls the bundles there from afar",
		-- (A, 2026-12-22, record A-2026-12-22-magnet-aimed-pull; user: "invece di prendere tutti i soldi in torno al
		-- personaggio ... vengono presi i soldi da una distanza con la stessa area di grandezza") the same sphere, now round
		-- the aimed point up to Reach studs from the head (was Shape "Around", centred on the player: no tool uses it now).
		-- Radius, Count and Cooldown unchanged. Before: D:/RobloxProjects/WH_studio_backups/magnet-aimed-pull_2026-12-22
		Mode = "Pulse", Shape = "Scoop", Color = Color3.fromRGB(60, 150, 255),
		Stats = { Cooldown = 0.895, Reach = 22, Radius = 9, Count = 32, Multiplier = 1 }, -- 19.2 -> 28.2 items/s (mountain x2, sim R1; was Count 13)
		Upgrades = {
			{ Id = "MagnetCount", Name = "STRONGER PULL", Desc = "More bundles in every pulse", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 32, 34, 36, 39 } },
			{ Id = "MagnetSpeed", Name = "FAST CHARGE", Desc = "Less wait between pulses", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 0.895, 0.841, 0.788, 0.735 } },
			{ Id = "MagnetRadius", Name = "BIG FIELD", Desc = "Pull a wider circle where you aim", Kind = "Range", Stat = "Radius", Format = "%d studs", Values = { 9, 10, 11, 12, 13 } },
		},
	},
	{
		Id = "IndustrialVacuum", Number = 6, Name = "INDUSTRIAL VACUUM", Cost = Economy.Tools.IndustrialVacuum.Price, PullsCash = true,
		Desc = "Backpack vacuum: a wide, fast, nonstop stream",
		Mode = "Stream", Shape = "Cone", Color = Color3.fromRGB(250, 200, 40),
		-- (A, 2026-12-20, record A-2026-12-20-tool-lift-shift; user: "Solo il Vacuum (A)") the Magnet lifts packs of 100 now, so
		-- a base Industrial Vacuum earned ~0.67x a maxed Magnet: base Rate 40.5 -> 52, the same max (TURBO MOTOR 52/54/56/58/60.2;
		-- was 40.5/45.1/50.2/55.4/60.2). Sim (tools/balance/zA_liftshift.py iv, ESTIMATE): 0.86x, solo -0.3..-0.4 min.
		-- Old lines: D:/RobloxProjects/WH_studio_backups/2026-12-20/IV_turbo_before.md
		Stats = { Rate = 52, Reach = 15, Angle = 36, Multiplier = 1 }, -- 15.8 -> 23.5 items/s (mountain x2, sim R1; was Rate 7.2, Angle 26)
		Upgrades = {
			{ Id = "IndustrialRate", Name = "TURBO MOTOR", Desc = "More bundles every second", Kind = "Power", Stat = "Rate", Format = "%.1f/s", Values = { 52, 54, 56, 58, 60.2 } },
			{ Id = "IndustrialAngle", Name = "WIDE MOUTH", Desc = "A wider suction cone", Kind = "Speed", Stat = "Angle", Format = "%d deg", Values = { 36, 40, 44, 49, 53 } },
			{ Id = "IndustrialReach", Name = "LONG HOSE", Desc = "Suck from farther away", Kind = "Range", Stat = "Reach", Format = "%.1f studs", Values = { 15, 16.5, 18, 19.5, 21 } },
		},
	},
	{
		Id = "DominoChip", Number = 7, Name = "DOMINO CHIP", Cost = Economy.Tools.DominoChip.Price, -- 12.9 -> 19.3 items/s, x2 with DOUBLE CHIP
		Desc = "Throw it at the pile: the cash it hits sets off a chain",
		Mode = "Chain", Shape = "Chain", Color = Color3.fromRGB(200, 25, 40),
		Stats = {
			Cooldown = 1.533, Reach = 40, Speed = 75, -- throw range (studs) and chip speed (studs/s)
			SeedRadius = 3, SeedCount = 11, -- first items around the hit (mountain x2: was 4)
			ChainRadius = 2.6, Branch = 2, MaxFront = 19, -- mountain x2: was 7; -- each item sets off up to Branch neighbours; at most MaxFront per wave
			WaveDelay = 0.09, MaxWaves = 14, MaxChain = 106, Multiplier = 1, -- mountain x2 (sim R1): MaxChain was 33
			Chips = 1, ChipSpread = 8, -- chips per throw; with two, each flies this many degrees left / right of the aim
		},
		-- Economy v6 follow-up (Agent A, 2026-11-17, user: the Chip's levels felt too weak for their price): bigger steps.
		-- Was Chain 33/36/38/41, Speed 2.56/2.4/2.25/2.12, Jump 2.6/2.9/3.2/3.5/3.8 (x1.5 in all; now ~x1.95 before DOUBLE CHIP).
		Upgrades = {
			{ Id = "ChipChain", Name = "LONGER CHAIN", Desc = "More bundles in every chain", Kind = "Power", Stat = "MaxChain", Format = "%d items", Values = { 106, 122, 138, 154 } },
			{ Id = "ChipSpeed", Name = "QUICK THROW", Desc = "Less wait between throws", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 1.533, 1.377, 1.246, 1.138 } },
			{ Id = "ChipJump", Name = "CHAIN JUMP", Desc = "The chain jumps farther", Kind = "Range", Stat = "ChainRadius", Format = "%.1f studs", Values = { 2.6, 3.1, 3.6, 4.1, 4.6 } },
			-- user 2026-11-13: an upgrade of its own throws two chips together, each with its own full chain
			{ Id = "ChipDouble", Name = "DOUBLE CHIP", Desc = "Throw two chips at once: two full chains", Kind = "Power", Stat = "Chips", Format = "%d chips", Values = { 1, 2 }, Costs = { Economy.DoubleChip.Price } },
		},
	},
	{
		-- Black Market (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): unlocked for good with gems
		-- (Shared/GearConfig), then the last rung of the rack, after the Chip. A golden gauntlet: one grab of Count items
		-- at the aimed point every Cooldown; every JackpotEvery-th grab is a 777 JACKPOT (JackpotMult x the items in
		-- JackpotRadius). Average x1.4 per grab: 14 x 1.4 / 1.2 s = 16.3 items/s -> 23.8 maxed, x2 with GOLDEN TOUCH (47.6),
		-- about 1.25x the Chip at every level (user: "piu forti ma in modo bilanciato").
		-- (A, 2026-12-15, record A-2026-12-15-late-bags-gauntlet; user: "guanto è peggiore delle fiche") a steeper ladder:
		-- GauntletCount 45/48/51/54 -> 45/52/59/66, GauntletSpeed 0.72/0.678/0.636/0.6 -> 0.72/0.65/0.59/0.54 (base and
		-- costs unchanged). Measured in Studio Play on a half-dug pile: maxed 129 -> 192 items/s against the maxed Chip's
		-- 110-122 (1.6x); 341 with GOLDEN TOUCH (DOUBLE CHIP: 135-196).
		Id = "JackpotGauntlet", Number = 8, Name = "JACKPOT GAUNTLET", Cost = Economy.Tools.JackpotGauntlet.Price, BlackMarket = true,
		Desc = "Grabs a cluster where you aim; every 10th grab hits the 777 JACKPOT",
		Mode = "Pulse", Shape = "Scoop", Color = Color3.fromRGB(25, 255, 115),
		Stats = { Cooldown = 0.72, Reach = 30, Radius = 9, Count = 45, Multiplier = 1, JackpotEvery = 10, JackpotMult = 5, JackpotRadius = 18 }, -- mountain x2 (+10% like the Chip): Count was 14
		Upgrades = {
			{ Id = "GauntletCount", Name = "BIGGER GRIP", Desc = "More bundles in every grab", Kind = "Power", Stat = "Count", Format = "%d items", Values = { 45, 52, 59, 66 } },
			{ Id = "GauntletSpeed", Name = "QUICK FINGERS", Desc = "Less wait between grabs", Kind = "Speed", Stat = "Cooldown", Format = "%.2fs", Values = { 0.72, 0.65, 0.59, 0.54 } },
			{ Id = "GauntletRadius", Name = "LONG REACH", Desc = "Grab a wider cluster", Kind = "Range", Stat = "Radius", Format = "%d studs", Values = { 9, 10, 11, 12, 13 } },
			{ Id = "GoldenTouch", Name = "GOLDEN TOUCH", Desc = "Every grab takes twice as much", Kind = "Power", Stat = "Multiplier", Format = "x%d", Values = { 1, 2 }, Costs = { Economy.GoldenTouch.Price } },
		},
	},
} :: { ToolDef }

ToolConfig.ById = {} :: { [string]: ToolDef }
ToolConfig.ByNumber = {} :: { [number]: ToolDef }
for _, def in ToolConfig.Tools do
	ToolConfig.ById[def.Id] = def
	ToolConfig.ByNumber[def.Number] = def
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user: "rimuovere zona bag e i bag stessi e incorporarli negli item")
-- ReleaseFlags.RackV2: no more bags. Every tool gets a CAPACITY upgrade (Kind "Capacity", stat Capacity): the 3 capacities
-- of the bag it went with (Economy.Bags[*].Tool) and that bag's 2 level costs (fixed Costs, so the other ladders keep
-- their prices). A tool with no bag of its own (the Christmas tool) takes the biggest bag's. The bag's price is added to
-- the tool's (Shared/Economy, same flag). The Hand's is in LoopConfig. Off (live today): nothing changes.
ToolConfig.RackV2 = (require(script.Parent.Parent:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
function ToolConfig.CapacityLadder(toolId: string): ({ number }, { number })
	local best: any = nil
	for _, bag in Economy.Bags do
		if bag.Tool == toolId then
			return bag.Capacity, bag.LevelCost
		end
		if not best or bag.Capacity[1] > best.Capacity[1] then
			best = bag
		end
	end
	return best.Capacity, best.LevelCost
end
if ToolConfig.RackV2 then
	for _, def in ToolConfig.Tools do
		local values, costs = ToolConfig.CapacityLadder(def.Id)
		table.insert(def.Upgrades, { Id = def.Id .. "Capacity", Name = "CAPACITY", Desc = "Carry more loot with this tool", Kind = "Capacity",
			Stat = "Capacity", Format = "%d items", Values = table.clone(values), Costs = table.clone(costs) })
	end
end

-- Studio-only testing (user 2026-11-12): these accounts own every tool in Studio. Live players are never affected.
-- ReplicatedStorage attribute DevAllTools = true does the same for everyone in a Studio playtest (agents' test accounts).
-- Economy v5 (user 2026-11-16): the Studio dev overrides for pep_penicoletti are OFF (kept here, commented out).
ToolConfig.DevOwners = {
	-- [3589758511] = true, -- pep_penicoletti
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
	-- Economy v5: the largest cash pack the tool lifts; with two dice each pip is worth DoubleDie.PipValue
	out.Lift = Economy.ToolLift(id)
	if out.Dice and out.Dice >= 2 and out.PerPip then
		out.PerPip *= Economy.DoubleDie.PipValue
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
		-- the solo price (Economy), never def.Cost: that one may already hold the crew's price (Economy.Track)
		local e = Economy.Tools[def.Id]
		local price = if e then (e.UpgradePrice or e.Price) else def.Cost -- (B, 2026-12-18) RackV2: without the bag's price (Economy)
		-- Economy v5: the normal levels' fractions are scaled so they add up to UpgradeBudget x the price
		local raw = 0
		for _, up in def.Upgrades do
			if not up.Costs then
				for i = 2, #up.Values do
					raw += ToolConfig.UpgradeCost[i - 1] or ToolConfig.UpgradeCost[#ToolConfig.UpgradeCost]
				end
			end
		end
		-- Economy v6 (Agent A, 2026-11-17, record A-2026-11-16-pacing-curve): each tool may have its own budget
		local scale = if raw > 0 then Economy.UpgradeBudgetFor(def.Id) / raw else 1
		local ups = {}
		for _, up in def.Upgrades do
			local levels = {}
			for i, v in up.Values do
				local cost = 0
				if i > 1 then
					local fixed = up.Costs and up.Costs[i - 1]
					local frac = ToolConfig.UpgradeCost[i - 1] or ToolConfig.UpgradeCost[#ToolConfig.UpgradeCost]
					cost = if fixed then fixed else math.max(5, math.floor(price * frac * scale / 5 + 0.5) * 5)
				end
				levels[i] = { Value = v, Cost = cost }
			end
			-- (B, 2026-12-18, RackV2) a CAPACITY upgrade publishes ToolCapacity (the equipped tool's) and is marked Capacity
			local isCap = up.Kind == "Capacity"
			table.insert(ups, { Id = up.Id, Name = up.Name, Desc = up.Desc, Icon = KIND_ICON[up.Kind] or "upgrade", Stat = if isCap then "ToolCapacity" else "Tool_" .. up.Id,
				Format = up.Format, Levels = levels, Capacity = if isCap then true else nil })
		end
		out[def.Id] = { Name = def.Name, Icon = "handTool", Upgrades = ups }
	end
	return out
end

-- crew prices (Economy v5): def.Cost follows the crew's price factor on the server and every client; the upgrade levels
-- are tracked where they are merged (LoopConfig)
for _, def in ToolConfig.Tools do
	Economy.Track(def, "Cost")
end

return ToolConfig
