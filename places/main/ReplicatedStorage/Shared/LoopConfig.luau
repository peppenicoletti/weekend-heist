--!strict
-- Core loop tuning for the grey-box prototype.
-- PLACEHOLDER VALUES: every number here is provisional and must be agreed with the user
-- (see vault note "Weekend Heist - Core Loop").
-- Bag capacities and MachineCapacity are counted in items (every item takes one spot), so they need not match BundleValue.

local LoopConfig = {
	-- Each money bundle in the vault mountain is worth this much.
	-- Total money = the values of all the mountain's slots: TotalBundles slots worth BundleValue each, except the gold and
	-- diamond shares (Gold.Value, Diamond.Value). With 30,952 slots (29,094 bundles, 1,548 gold bars, 310 diamonds) that is
	-- $87,618 (it was $58,524 with $1 bundles).
	BundleValue = 2, -- $2 per banknote bundle (user 2026-11-15: doubled so the mountain holds about 80-90k; was $1)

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
		-- Balance 2026-11-15 (Agent B, user "the whole game lasts about 1.5 hours", record B-2026-11-15-balance-90min):
		-- only the Costs below changed. Speedy Feet ~x1.08, Token Bonus x0.3, Hot Machines x0.6 (sim solo: Hot Machines
		-- Lv 6 ~40 min, Lv 11 ~80 min). Old costs: Speedy Feet 60..1300, Token Bonus 170..6550, Hot Machines 160..6150.
		-- General v3 2026-11-15 (user, Agent A, record A-2026-11-15-general-upgrades-balance; model
		-- weekend-heist/tools/balance/general_ladders_v3.py). Prices go in steps: two close prices (+20-33%), then a jump
		-- (x1.7-2.25), repeated, so General upgrades never feel as cheap as a tool's and are maxed only late. Speedy Feet:
		-- fewer, bigger steps (+2) and gentler prices; Token Bonus up to x3 in 8 steps of +0.25; Hot Machines: costs only.
		-- Model (% of the vault burned, $2 bundles): Speedy Feet maxed ~25%, Token Bonus ~62%, Hot Machines ~88%; by the end
		-- every tool, bag and weapon is bought and the last tool and bag are maxed. B's General costs before this:
		-- Speedy Feet 65..1400 (16->24 in 8), Token Bonus 50..1950 (x1->x2 in 10), Hot Machines 100..3700.
		General = {
			{ Id = "WalkSpeed", Name = "SPEEDY FEET", Desc = "Walk faster between vault and machines", Icon = "shoe", Stat = "WalkSpeed", Format = "%d",
				Levels = { { Value = 16, Cost = 0 }, { Value = 18, Cost = 300 }, { Value = 20, Cost = 400 }, { Value = 22, Cost = 800 }, { Value = 24, Cost = 1000 }, { Value = 26, Cost = 2000 } } },
			{ Id = "TokenBonus", Name = "TOKEN BONUS", Desc = "More tokens from every machine payout", Icon = "tokenBonus", Stat = "TokenBonus", Format = "x%.2f",
				Levels = { { Value = 1, Cost = 0 }, { Value = 1.25, Cost = 400 }, { Value = 1.5, Cost = 500 }, { Value = 1.75, Cost = 1000 }, { Value = 2, Cost = 1250 }, { Value = 2.25, Cost = 2400 }, { Value = 2.5, Cost = 3000 }, { Value = 2.75, Cost = 5000 }, { Value = 3, Cost = 6200 } } },
			{ Id = "BurnSpeed", Name = "HOT MACHINES", Desc = "Money you deposit burns faster", Icon = "fire", Stat = "BurnSpeed", Format = "x%.2f",
				Levels = { { Value = 1, Cost = 0 }, { Value = 1.2, Cost = 500 }, { Value = 1.4, Cost = 600 }, { Value = 1.6, Cost = 1100 }, { Value = 1.8, Cost = 1300 }, { Value = 2, Cost = 2400 }, { Value = 2.2, Cost = 2900 }, { Value = 2.4, Cost = 5000 }, { Value = 2.6, Cost = 6000 }, { Value = 2.8, Cost = 10500 }, { Value = 3, Cost = 12500 } } },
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
	-- Balance 2026-11-15 (Agent B, record B-2026-11-15-balance-90min): only Cost / LevelCost changed, capacities as before.
	-- Old: Cost 0 / 150 / 450 / 1300 / 3000 / 5500 / 9000; LevelCost 20,50 / 45,90 / 135,270 / 390,780 / 900,1800 /
	-- 1650,3300 / 2700,5400.
	Bags = {
		{ Id = "PocketPouch", Name = "POCKET POUCH", Cost = 0, Tool = "Hand", Capacity = { 15, 22, 30 }, LevelCost = { 45, 115 } },
		{ Id = "CashSatchel", Name = "CASH SATCHEL", Cost = 300, Tool = "CroupierPaddle", Capacity = { 125, 175, 225 }, LevelCost = { 90, 175 } },
		{ Id = "GymDuffel", Name = "GYM DUFFEL", Cost = 750, Tool = "CashBucket", Capacity = { 200, 280, 360 }, LevelCost = { 220, 450 } },
		{ Id = "HeistBackpack", Name = "HEIST BACKPACK", Cost = 1800, Tool = "BillRake", Capacity = { 320, 450, 575 }, LevelCost = { 550, 1100 } },
		{ Id = "MoneySack", Name = "MONEY SACK", Cost = 3500, Tool = "BandMagnet", Capacity = { 450, 630, 810 }, LevelCost = { 1050, 2100 } },
		{ Id = "ArmoredCase", Name = "ARMORED CASE", Cost = 5500, Tool = "IndustrialVacuum", Capacity = { 800, 1120, 1440 }, LevelCost = { 1650, 3300 } },
		{ Id = "VaultTrunk", Name = "VAULT TRUNK", Cost = 7500, Tool = "DominoChip", Capacity = { 1400, 1960, 2520 }, LevelCost = { 2250, 4500 } },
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
