--!strict
-- Core loop tuning for the grey-box prototype.
-- PLACEHOLDER VALUES: every number here is provisional and must be agreed with the user
-- (see vault note "Weekend Heist - Core Loop").
-- Constraint: MachineCapacity and every bag Capacity must be multiples of BundleValue.

local LoopConfig = {
	-- Each money bundle in the vault mountain is worth this much.
	-- Total money = Mountain.TotalBundles * BundleValue.
	BundleValue = 1, -- $1 per banknote bundle (user, 2026-11-11)

	-- The vault money mountain (studs). Built at runtime from ReplicatedStorage.Assets.MoneyBundle.
	-- Shape: a soft bell, height(r) = Height * exp(-(r / Spread)^2), cut at Radius. Spread is solved at
	-- server start so the mountain holds exactly TotalBundles bundles.
	Mountain = {
		TotalBundles = 21_172,
		Radius = 35, -- base radius (ø70)
		Height = 22,
		LayerHeight = 0.5,
		Seed = 2026, -- deterministic placement noise
		PosJitter = 0.35, -- studs, horizontal
		LiftJitter = 0.12, -- studs, vertical
		SlopeTilt = 0.7, -- 0..1: how much bundles lean with the slope
		TiltJitter = 12, -- degrees of extra random pitch/roll
	},

	-- Gold bars (user, 2026-11-11): rarer and worth more. They replace some bundle slots in the mountain,
	-- so the vault total grows. Chance per slot rises with depth below the surface.
	Gold = {
		Value = 25, -- $ per gold bar
		Share = 0.05, -- fraction of all mountain slots that hold gold (exact count, seeded)
		DepthBias = 4, -- weight = 1 + DepthBias * depth (0 at the surface .. 1 at the deepest slot)
	},

	-- Diamonds (user, 2026-11-12): high-value vault money, even rarer and deeper than gold.
	-- Placed first (before gold), so the two never share a slot.
	Diamond = {
		Value = 50, -- $ per diamond (user, 2026-11-12)
		Share = 0.01, -- fraction of all mountain slots that hold a diamond (exact count, seeded)
		DepthBias = 8, -- weight = 1 + DepthBias * depth
	},

	-- Grabbing bundles from the mountain.
	GrabBundles = 1, -- bundles taken per grab (default per player; upgrades can raise it later)
	GrabCooldown = 0.3, -- server-side minimum seconds between grabs
	GrabRange = 12, -- reach: max studs from the player's head to a bundle they can grab

	-- Max distance (studs) between a character and a prompt for the server to accept it.
	InteractRange = 14,

	-- Burn machines.
	BurnRate = 50, -- money burned per second, per machine
	MachineCapacity = 2_000, -- max money queued in one machine
	MoneyPerToken = 100, -- tokens paid per finished batch = batch / MoneyPerToken (to every player)

	-- Personal bag upgrade ladder. Level 1 is the starting bag.
	BagLevels = {
		{ Capacity = 500, Cost = 0 },
		{ Capacity = 800, Cost = 15 },
		{ Capacity = 1_000, Cost = 40 },
		{ Capacity = 1_300, Cost = 90 },
		{ Capacity = 1_500, Cost = 180 },
	},

	-- How often (seconds) shared state is pushed to attributes.
	PublishInterval = 0.1,
}

return LoopConfig
