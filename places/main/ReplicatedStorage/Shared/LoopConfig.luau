--!strict
-- Core loop tuning for the grey-box prototype.
-- PLACEHOLDER VALUES: every number here is provisional and must be agreed with the user
-- (see vault note "Weekend Heist - Core Loop").
-- Constraint: every bag Capacity must be a multiple of BundleValue (MachineCapacity is counted in items).

local LoopConfig = {
	-- Each money bundle in the vault mountain is worth this much.
	-- Total money = the values of all the mountain's slots: TotalBundles slots worth BundleValue each, except the gold and
	-- diamond shares (Gold.Value, Diamond.Value). With 30,952 slots that is about $58,500.
	BundleValue = 1, -- $1 per banknote bundle (user, 2026-11-11)

	-- The vault money mountain (studs). Built at runtime from ReplicatedStorage.Assets.MoneyBundle.
	-- Shape: a soft bell, height(r) = Height * exp(-(r / Spread)^2), cut at Radius. Spread is solved at
	-- server start so the mountain holds exactly TotalBundles bundles.
	Mountain = {
		TotalBundles = 30_952, -- user 2026-11-13: +30% (21,172 -> 27,524), then a bit taller everywhere at the same spread (+12.5%)
		Radius = 40, -- base radius (ø80; the vault room is 104 x 112 since 2026-11-13). Was 35 (ø70) before 2026-11-13
		Height = 18, -- user 2026-11-13: was 22, then 16 (flatter), then 18 ("a bit taller everywhere"); steepest side about 33 degrees
		LayerHeight = 0.5,
		Seed = 2026, -- deterministic placement noise
		PosJitter = 0.35, -- studs, horizontal
		LiftJitter = 0.12, -- studs, vertical
		SlopeTilt = 0.7, -- 0..1: how much bundles lean with the slope
		TiltJitter = 12, -- degrees of extra random pitch/roll
		-- digging limits (user 2026-11-13: like a sand pile, no digging straight down, nothing left hanging in the air)
		MaxSlope = 60, -- degrees: steepest wall a take may leave (the bell averages 48 at its steepest; the layer edges are steeper)
		SlopeRadius = 3, -- studs around an item where that wall is checked
		SlopeTolerance = 1, -- studs of extra height allowed (layer steps and placement noise)
	},

	-- Gold bars (user, 2026-11-11): rarer and worth more. They replace some bundle slots in the mountain,
	-- so the vault total grows. Chance per slot rises with depth below the surface.
	Gold = {
		Value = 10, -- $ per gold bar (user rebalance 2026-11-12, was 25)
		Spots = 1, -- bag spots one gold bar takes (user 2026-11-13: every item takes one, like a bundle; was 3). It is still worth Value when burned
		Share = 0.05, -- fraction of all mountain slots that hold gold (exact count, seeded)
		DepthBias = 4, -- weight = 1 + DepthBias * depth (0 at the surface .. 1 at the deepest slot)
	},

	-- Diamonds (user, 2026-11-12): high-value vault money, even rarer and deeper than gold.
	-- Placed first (before gold), so the two never share a slot.
	Diamond = {
		Value = 45, -- $ per diamond (user rebalance 2026-11-12, was 50)
		Spots = 1, -- bag spots one diamond takes (user 2026-11-13: one, like a bundle; was 10). It is still worth Value when burned
		Share = 0.01, -- fraction of all mountain slots that hold a diamond (exact count, seeded)
		DepthBias = 8, -- weight = 1 + DepthBias * depth
	},

	-- Upgrades (user, 2026-11-12). PLACEHOLDER values. Every ladder starts at level 1 = the base (Cost 0).
	-- Sections of the Upgrade window: General, Tool (the equipped tool's own upgrades) and Bag (Bags below).
	-- Icon = a name on ReplicatedStorage.UiIcons. Stat = the player attribute the server keeps at the level's Value.
	Upgrades = {
		-- [Placeholder] Balance v2 2026-11-12 (user): the Hand is maxed in about 6-8 min solo (sim: ~6.9 min average,
		-- ~5.3 min skilled, ~8.8 min new player). General upgrades scale steeply and are maxed only past half the
		-- vault (Token Bonus ~63%, Hot Machines ~54% burned); Speedy Feet is the cheaper one (~20%).
		-- Tools: weekend-heist/tools/balance (econ_sim.py, general_ladders.py).
		General = {
			{ Id = "WalkSpeed", Name = "SPEEDY FEET", Desc = "Walk faster between vault and machines", Icon = "shoe", Stat = "WalkSpeed", Format = "%d",
				Levels = { { Value = 16, Cost = 0 }, { Value = 17, Cost = 60 }, { Value = 18, Cost = 95 }, { Value = 19, Cost = 145 }, { Value = 20, Cost = 220 }, { Value = 21, Cost = 350 }, { Value = 22, Cost = 540 }, { Value = 23, Cost = 830 }, { Value = 24, Cost = 1300 } } },
			{ Id = "TokenBonus", Name = "TOKEN BONUS", Desc = "More tokens from every machine payout", Icon = "tokenBonus", Stat = "TokenBonus", Format = "x%.2f",
				Levels = { { Value = 1, Cost = 0 }, { Value = 1.1, Cost = 170 }, { Value = 1.2, Cost = 260 }, { Value = 1.3, Cost = 380 }, { Value = 1.4, Cost = 570 }, { Value = 1.5, Cost = 860 }, { Value = 1.6, Cost = 1300 }, { Value = 1.7, Cost = 1950 }, { Value = 1.8, Cost = 2900 }, { Value = 1.9, Cost = 4350 }, { Value = 2, Cost = 6550 } } },
			{ Id = "BurnSpeed", Name = "HOT MACHINES", Desc = "Money you deposit burns faster", Icon = "fire", Stat = "BurnSpeed", Format = "x%.2f",
				Levels = { { Value = 1, Cost = 0 }, { Value = 1.2, Cost = 160 }, { Value = 1.4, Cost = 240 }, { Value = 1.6, Cost = 360 }, { Value = 1.8, Cost = 540 }, { Value = 2, Cost = 810 }, { Value = 2.2, Cost = 1200 }, { Value = 2.4, Cost = 1800 }, { Value = 2.6, Cost = 2750 }, { Value = 2.8, Cost = 4100 }, { Value = 3, Cost = 6150 } } },
		},
		-- Tools: the Hand is the starter tool. It starts slow (1.25 s, 8 studs, 1 bundle) and its upgrades
		-- multiply the grab rate by 5 (0.8 -> 4 bundles/s), so the jump is felt, but it stays an early-game tool.
		Tools = {
			Hand = {
				Name = "HAND", Icon = "handTool", -- Icon: UiIcons key shown in the HUD tool slot
				Upgrades = {
					{ Id = "HandGrabAmount", Name = "BIGGER GRAB", Desc = "Bundles taken per grab", Icon = "vault", Stat = "GrabBundles", Format = "%d",
						Levels = { { Value = 1, Cost = 0 }, { Value = 2, Cost = 50 } } },
					{ Id = "HandGrabSpeed", Name = "QUICK HANDS", Desc = "Less wait between grabs", Icon = "clock", Stat = "GrabCooldown", Format = "%.2fs",
						Levels = { { Value = 1.25, Cost = 0 }, { Value = 1.05, Cost = 8 }, { Value = 0.9, Cost = 16 }, { Value = 0.75, Cost = 28 }, { Value = 0.6, Cost = 45 }, { Value = 0.5, Cost = 65 } } },
					{ Id = "HandGrabRange", Name = "LONG REACH", Desc = "Grab bundles from farther away", Icon = "magnet", Stat = "GrabRange", Format = "%d studs",
						Levels = { { Value = 8, Cost = 0 }, { Value = 10, Cost = 10 }, { Value = 12, Cost = 20 }, { Value = 14, Cost = 35 } } },
				},
			},
		},
		DefaultTool = "Hand",
	},

	-- Grabbing bundles from the mountain.
	GrabBundles = 1, -- bundles taken per grab (default per player; upgrades can raise it later)
	GrabCooldown = 1.25, -- fallback only: the equipped tool's upgrade level sets the real value (Hand Lv 1)
	GrabRange = 8, -- fallback only (Hand Lv 1): max studs from the player's head to a bundle they can grab

	-- Max distance (studs) between a character and a prompt for the server to accept it.
	InteractRange = 14,

	-- Burn machines.
	BurnRate = 8, -- [Placeholder] money burned per second, per machine (user 2026-11-12: was 50, too fast for the start; matches the ~8 items/s conveyor feed). Hot Machines multiplies it (up to x3)
	MachineCapacity = 20_000, -- [Placeholder] max ITEMS queued in one machine (user 2026-11-13: counted in items, a gold bar or a diamond is one item like a bundle; was $2,000). 20,000 = the biggest bag in the game today (the Studio dev bag), so a full bag always goes in at once
	MoneyPerToken = 1, -- [Placeholder] balance v2 2026-11-12: $1 burned = 1 token; tokens per finished batch = batch / MoneyPerToken (to every player)

	-- Bags (user 2026-11-14): 7 bags, bought once and equipped like the tools (shown in the BAG zone later). Each has 3
	-- capacity levels (base, +40%, +80%) bought in the Upgrade window's Bag tab for the equipped bag; level prices are 0.3x
	-- and 0.6x the bag's price (the Pocket Pouch keeps its 20 / 50). Capacity is in item SPOTS (every item takes one).
	-- [Placeholder] Sized for about 25 s of grabbing with the tool the bag goes with (Tool), and priced just above that
	-- tool. LihFolk "Genre Playbook - Simulators": seconds to fill in a 20-60 s band, walking under a quarter of the cycle
	-- (vault edge -> dais is about 43 studs, 2.7 s at walk speed 16). The first bag still tops out at 30 (user 2026-11-12).
	Bags = {
		{ Id = "PocketPouch", Name = "POCKET POUCH", Cost = 0, Tool = "Hand", Capacity = { 15, 22, 30 }, LevelCost = { 20, 50 } },
		{ Id = "CashSatchel", Name = "CASH SATCHEL", Cost = 150, Tool = "CroupierPaddle", Capacity = { 125, 175, 225 }, LevelCost = { 45, 90 } },
		{ Id = "GymDuffel", Name = "GYM DUFFEL", Cost = 450, Tool = "CashBucket", Capacity = { 200, 280, 360 }, LevelCost = { 135, 270 } },
		{ Id = "HeistBackpack", Name = "HEIST BACKPACK", Cost = 1300, Tool = "BillRake", Capacity = { 320, 450, 575 }, LevelCost = { 390, 780 } },
		{ Id = "MoneySack", Name = "MONEY SACK", Cost = 3000, Tool = "BandMagnet", Capacity = { 450, 630, 810 }, LevelCost = { 900, 1800 } },
		{ Id = "ArmoredCase", Name = "ARMORED CASE", Cost = 5500, Tool = "IndustrialVacuum", Capacity = { 800, 1120, 1440 }, LevelCost = { 1650, 3300 } },
		{ Id = "VaultTrunk", Name = "VAULT TRUNK", Cost = 9000, Tool = "DominoChip", Capacity = { 1400, 1960, 2520 }, LevelCost = { 2700, 5400 } },
	},
	DefaultBag = "PocketPouch",

	-- How often (seconds) shared state is pushed to attributes.
	PublishInterval = 0.1,
}

-- Collection tools 2-9 (Agent B, 2026-11-13): their upgrade ladders are defined with the tools in Shared.Tools.ToolConfig
-- and merged here, so LoopState, UpgradeSystem and the Upgrade window's Tool tab treat them like the Hand's.
do
	local tools = script.Parent:WaitForChild("Tools", 10)
	local cfg = tools and tools:WaitForChild("ToolConfig", 10)
	if cfg and cfg:IsA("ModuleScript") then
		for id, entry in (require(cfg) :: any).LoopUpgrades() do
			LoopConfig.Upgrades.Tools[id] = entry
		end
	end
end

return LoopConfig
