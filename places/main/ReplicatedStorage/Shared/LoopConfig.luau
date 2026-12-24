--!strict
-- Core loop tuning for the grey-box prototype.
-- PLACEHOLDER VALUES: every number here is provisional and must be agreed with the user
-- (see vault note "Weekend Heist - Core Loop").
-- Bag capacities and MachineCapacity are counted in items (every item takes one spot), so they need not match BundleValue.

-- Economy v5 (Agent A, 2026-11-16, user's deep rebalance): prices, bag sizes, the vault's size and its item kinds come from
-- Shared.Economy (the one place for the economy's numbers); every price here follows the crew's price factor.
local Economy = require(script.Parent:WaitForChild("Economy"))

-- a ladder from its values and the costs of levels 2..n
local function ladder(values: { number }, costs: { number }): { { Value: number, Cost: number } }
	local levels = {}
	for i, v in values do
		levels[i] = { Value = v, Cost = if i == 1 then 0 else costs[i - 1] or 0 }
	end
	return levels
end

local LoopConfig = {
	-- Each money bundle in the vault mountain is worth this much.
	-- Total money = the values of all the mountain's slots: TotalBundles slots worth BundleValue each, except the gold and
	-- diamond shares (Gold.Value, Diamond.Value). With 30,952 slots (29,094 bundles, 1,548 gold bars, 310 diamonds) that is
	-- $87,618 (it was $58,524 with $1 bundles).
	BundleValue = Economy.Kinds.Cash.Value, -- $2 per banknote bundle (user 2026-11-15; was $1). Since Economy v5 the mountain also holds packs of 5 / 25 / 100 bundles

	-- The vault money mountain (studs). Built at runtime from ReplicatedStorage.Assets.MoneyBundle.
	-- Shape: a soft bell, height(r) = Height * exp(-(r / Spread)^2), lowered by its value at Radius so it reaches the floor
	-- there (2026-11-16, no step at the foot). Spread is solved at server start so the mountain holds exactly TotalBundles.
	Mountain = {
		TotalBundles = Economy.VaultPieces, -- pieces (Economy v5 2026-11-16: 41,116 solo, x the crew's Vault at the first PLAY; was 30,952)
		Radius = 57, -- base radius (ø114; mountain x2, 2026-11-21: the vault room is 104 wide at its door and 144 x 116 behind, centre z -79). Was 40 (ø80) since 2026-11-13, 35 before
		Height = Economy.Crew[1].Height, -- 26 solo, 33 / 38 for crews since 2026-11-22 (taller mountain; the vault ceiling is at y 49.8). Was 19 / 24 / 28, before that 22, 16, 18
		LayerHeight = 0.5,
		Seed = 2026, -- deterministic placement noise
		PosJitter = 0.35, -- studs, horizontal
		LiftJitter = 0.12, -- studs, vertical
		SlopeTilt = 0.7, -- 0..1: how much bundles lean with the slope
		TiltJitter = 12, -- degrees of extra random pitch/roll
		-- digging limits (user 2026-11-13: like a sand pile, no digging straight down, nothing left hanging in the air)
		-- (A, 2026-11-22, user: "be more tolerant on the rule that doesnt permit the player to always take cash in the same
		-- position") 70 and 2, were 60 and 1: a hole can be about twice as deep before the rule stops it, and the taller
		-- crew mountains (up to 38) have no item held back by it at the start. When it does stop a take, the player is told
		-- to dig from another spot (part attribute Steep, MountainGrab / ToolController).
		-- (A, 2026-11-22, user: "lo voglio molto meno severo rispetto ad adesso") 80 and 3, were 70 and 2; and SupportTouch
		MaxSlope = 80, -- degrees: steepest wall a take may leave
		SlopeRadius = 3, -- studs around an item where that wall is checked
		SlopeTolerance = 3, -- studs of extra height allowed (layer steps and placement noise)
		SupportTouch = true, -- an item stays up while any point of its footprint rests on something (VaultSystem.isSupported)
		-- (A, 2026-11-23, user) a group of at most this many items cut off from the mountain by a take goes to the taker's bag
		-- (sold if it does not fit); one that no take saw is sold by the slow sweep; 0 = off. VaultSystem takeCutOff / sweepLoose.
		-- 20 since 2026-11-23 (user: "Yes, up to 20"; was 9: a group of 11 packs was left in a test).
		LooseMax = 20,
		-- (A, 2026-11-23, user) landslides: a column top steeper than ReposeAngle over a dug spot next to it slides into it
		-- (VaultSystem slideAround). On since 2026-11-23 (user, after trying it: "this system works wonderfully").
		Landslide = true,
		ReposeAngle = 60, -- degrees: a spire's top slides when 5 of its 8 neighbour columns are lower than this angle allows
	},

	-- Gold bars (user, 2026-11-11): rarer and worth more. They replace some bundle slots in the mountain,
	-- so the vault total grows. Chance per slot rises with depth below the surface.
	Gold = {
		Value = Economy.Kinds.Gold.Value, -- $ per gold bar (Economy v5 2026-11-16: $50, rarer and deeper; was 10). Since v5 Share and DepthBias are unused: Economy's depth bands place every kind
		Spots = 1, -- bag spots one gold bar takes (user 2026-11-13: every item takes one, like a bundle; was 3). It is still worth Value when burned
		Share = 0.05, -- fraction of all mountain slots that hold gold (exact count, seeded)
		DepthBias = 4, -- weight = 1 + DepthBias * depth (0 at the surface .. 1 at the deepest slot)
	},

	-- Diamonds (user, 2026-11-12): high-value vault money, even rarer and deeper than gold.
	-- Placed first (before gold), so the two never share a slot.
	Diamond = {
		Value = Economy.Kinds.Diamond.Value, -- $ per diamond (Economy v5 2026-11-16: $250; was 45)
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
				Levels = ladder({ 16, 18, 20, 22, 24, 26 }, Economy.General.WalkSpeed) },
			{ Id = "TokenBonus", Name = "TOKEN BONUS", Desc = "More tokens from every machine payout", Icon = "tokenBonus", Stat = "TokenBonus", Format = "x%.2f",
				Levels = ladder({ 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3 }, Economy.General.TokenBonus) },
			-- (A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades; user) DAMAGE BOOST: every weapon hit deals x DamageMult
			-- (EnemySystem.Damage). DISCOUNT: every token price, percent off (ShopPrice.For / ShopPrice.Upgrade).
			{ Id = "DamageMult", Name = "DAMAGE BOOST", Desc = "Your weapons hit harder", Icon = "skull", Stat = "DamageMult", Format = "x%.2f",
				Levels = ladder({ 1, 1.25, 1.5, 1.75, 2 }, Economy.General.DamageMult) },
			{ Id = "Discount", Name = "DISCOUNT", Desc = "Everything you buy with tokens costs less", Icon = "nameTag", Stat = "Discount", Format = "-%d%%",
				Levels = ladder({ 0, 5, 10, 15, 20, 25, 30 }, Economy.General.Discount) },
			-- (A, 2026-11-25, record A-2026-11-25-furnace-rework; user approved) 7 levels, +50-60% each (was 11: x1 .. x3 by +0.2).
			-- x1 = 0.4x the old x1 and x12 = 1.6x the old x3 (Economy.Burn.Scale). BuyAt: bought only at the burn machine (the part
			-- tagged BuyAtSpot with BuyAt = "Furnace", Workspace.Casino.Map.MoneyBurn.HotMachinesPrompt, opens WH_FurnaceUpgrade);
			-- UpgradeSystem refuses it anywhere else and the Upgrade window has no row for it.
			{ Id = "BurnSpeed", Name = "HOT MACHINES", Desc = "Money you deposit burns faster", Icon = "fire", Stat = "BurnSpeed", Format = "x%g", BuyAt = "Furnace",
				Levels = ladder({ 1, 1.5, 2.2, 3.3, 5, 8, 12 }, Economy.General.BurnSpeed) },
		},
		-- Tools: the Hand is the starter tool. It starts slow (1.25 s, 8 studs, 1 bundle). Economy v5 (2026-11-16): BIGGER GRAB
		-- (1 -> 2 per grab, the user wants it) and Quick Hands 1.25 -> 1.05 s: x2.4 (0.8 -> 1.9 bundles/s), under the Paddle.
		Tools = {
			Hand = {
				Name = "HAND", Icon = "handTool", -- Icon: UiIcons key shown in the HUD tool slot
				Upgrades = {
					{ Id = "HandGrabAmount", Name = "BIGGER GRAB", Desc = "Bundles taken per grab", Icon = "vault", Stat = "GrabBundles", Format = "%d",
						Levels = ladder(Economy.Hand.BiggerGrab.Values, Economy.Hand.BiggerGrab.Costs) },
					{ Id = "HandGrabSpeed", Name = "QUICK HANDS", Desc = "Less wait between grabs", Icon = "clock", Stat = "GrabCooldown", Format = "%.2fs",
						Levels = ladder(Economy.Hand.QuickHands.Values, Economy.Hand.QuickHands.Costs) },
					{ Id = "HandGrabRange", Name = "LONG REACH", Desc = "Grab bundles from farther away", Icon = "magnet", Stat = "GrabRange", Format = "%d studs",
						Levels = ladder(Economy.Hand.LongReach.Values, Economy.Hand.LongReach.Costs) },
				},
			},
		},
		DefaultTool = "Hand",
	},

	-- Grabbing bundles from the mountain.
	GrabBundles = 1, -- user 2026-11-22: 1 again, at half the cooldown (the mountain x2 had made it 2); -- bundles taken per grab (default per player; upgrades can raise it later)
	GrabCooldown = 0.455, -- fallback only: the equipped tool's upgrade level sets the real value (Hand Lv 1: 0.455 since the taller mountain 2026-11-22, still one item per click; was 0.625, before that 1.25)
	GrabRange = 8, -- fallback only (Hand Lv 1): max studs from the player's head to a bundle they can grab

	-- Max distance (studs) between a character and a prompt for the server to accept it.
	InteractRange = 14,
	RackReach = 16, -- (Agent A, 2026-12-24, user: "interagire da piu lontano") the tool and weapon stands: their VIEW prompt shows from here (it was 9, about 7 from the counter); RackShopService accepts 5 more

	-- Burn machines.
	BurnRate = 22, -- taller mountain (2026-11-22): x1.37, was 16; mountain x2 (2026-11-21): was 8; -- [Placeholder] money burned per second, per machine (user 2026-11-12: was 50, too fast for the start; matches the ~8 items/s conveyor feed). Hot Machines multiplies it (up to x3)
	MachineCapacity = 55_000, -- taller mountain (2026-11-22): x1.37, was 40,000; mountain x2 (2026-11-21): was 20,000; -- [Placeholder] max ITEMS queued in one machine (user 2026-11-13: counted in items, a gold bar or a diamond is one item like a bundle; was $2,000). 20,000 = the biggest bag in the game today (the Studio dev bag), so a full bag always goes in at once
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
	-- Economy v5 (2026-11-16): Cost, Tool, Capacity and LevelCost come from Shared.Economy.Bags (filled in below). Before:
	-- Cost 0 / 300 / 750 / 1800 / 3500 / 5500 / 7500; Capacity 15-30 / 125-225 / 200-360 / 320-575 / 450-810 / 800-1440 / 1400-2520.
	-- Desc (user 2026-11-17): the short line shown in the BAGS window, also while the bag is still locked.
	Bags = {
		{ Id = "PocketPouch", Name = "POCKET POUCH", Desc = "The little pouch every thief starts with" },
		{ Id = "CashSatchel", Name = "CASH SATCHEL", Desc = "A shoulder satchel stuffed with banknotes" },
		{ Id = "GymDuffel", Name = "GYM DUFFEL", Desc = "A gym bag with room for a real haul" },
		{ Id = "HeistBackpack", Name = "HEIST BACKPACK", Desc = "The pro's backpack: zipped up, hands free" },
		{ Id = "MoneySack", Name = "MONEY SACK", Desc = "A big burlap sack with a $ on it" },
		{ Id = "ArmoredCase", Name = "ARMORED CASE", Desc = "A steel case built for heavy loads" },
		{ Id = "VaultTrunk", Name = "VAULT TRUNK", Desc = "A trunk that carries half the vault" },
		-- Black Market (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): needs its unlock (Shared/GearConfig)
		{ Id = "RoyalVault", Name = "ROYAL VAULT", Desc = "A royal safe that compresses the loot as it fills", BlackMarket = true },
	} :: { any },
	DefaultBag = "PocketPouch",
	-- No bag (user 2026-11-18, tutorial): a player in the tutorial starts without one (BagId "") and carries this many item
	-- spots in the hands until the first bag is bought. Talents do not add to it.
	Hands = { Capacity = 16, Name = "HANDS" }, -- taller mountain (2026-11-22): was 12; mountain x2 (2026-11-21): was 6;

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

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no more bags; the Hand gets a CAPACITY upgrade with
-- the Pocket Pouch's ladder (the other tools' come from Shared/Tools/ToolConfig). Stat ToolCapacity = the equipped tool's
-- (Systems/LoopState reads it as the carry capacity). Off (live today): nothing changes.
do
	local flags = script.Parent:WaitForChild("ReleaseFlags", 10)
	if flags and flags:IsA("ModuleScript") and (require(flags) :: any).RackV2 == true then
		local pouch = Economy.Bags.PocketPouch
		table.insert(LoopConfig.Upgrades.Tools.Hand.Upgrades, { Id = "HandCapacity", Name = "CAPACITY", Desc = "Carry more loot in your hands",
			Icon = "bag", Stat = "ToolCapacity", Format = "%d items", Capacity = true, Levels = ladder(pouch.Capacity, pouch.LevelCost) })
	end
end

-- bags from Shared.Economy (Economy v5, Agent A 2026-11-16)
for _, bag in LoopConfig.Bags do
	local e = Economy.Bags[bag.Id]
	bag.Cost = e.Cost
	bag.Tool = e.Tool
	bag.Capacity = table.clone(e.Capacity)
	bag.LevelCost = table.clone(e.LevelCost)
end

-- crew prices: every price above follows the crew's price factor (Economy.Track; server and clients alike). Economy v6
-- (2026-11-17): each price passes its crew stage (the money that pays for it, Economy.CrewWeight), so crews pay nearly
-- solo prices until the packs of 100 and the full factor after.
for _, def in LoopConfig.Upgrades.General do
	local stages = Economy.GeneralStage[def.Id] or {}
	for i, level in def.Levels do
		if i > 1 then
			Economy.Track(level, "Cost", stages[i - 1] or "late")
		end
	end
end
for toolId, tool in LoopConfig.Upgrades.Tools do
	local stage = Economy.ToolStage(toolId)
	for _, def in tool.Upgrades do
		for i, level in def.Levels do
			if i > 1 then
				Economy.Track(level, "Cost", stage)
			end
		end
	end
end
for _, bag in LoopConfig.Bags do
	local stage = Economy.ToolStage(bag.Tool)
	Economy.Track(bag, "Cost", stage)
	for i in bag.LevelCost do
		Economy.Track(bag.LevelCost, i, stage)
	end
end

return LoopConfig
