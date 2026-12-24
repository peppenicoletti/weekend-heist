--!strict
-- ClassConfig (Agent B, 2026-12-15, record B-2026-12-15-classes; design: vault "00 Projects/Weekend Heist/Classes - Design"
-- sections 2, 4 and 6): the lobby CLASSES roll. Pure and shared: no services, no requires, no side effects; the data
-- tables are frozen.
-- User 2026-12-15: the classes window is lobby only; +1 SLOT (99 R$, game pass SlotPassKey) keeps a second class, only the
-- selected slot is active and a spin rerolls only the selected slot; no Fast Rolls and no 2X LUCK.
--   * 7 classes, tier 1..7. The roll uses integer weights out of 10,000 (64.71 / 13.90 / 9.00 / 7.00 / 3.90 / 0.99 /
--     0.50%), so the odds are exact and sum to 100.00% (paid random items: gems are sold for Robux, so every gem spin is
--     one, even with earned gems).
--   * Two guarantees, two saved counters per player, shared by both slots. Every spin counts (free spins too); catalogue
--     buys do not. State = { Mythic = spins since the last ENFORCER or MASTERMIND, Secret = spins since the last MASTERMIND }.
--       - Mythic: after 74 spins in a row with no ENFORCER/MASTERMIND, spin 75 is ENFORCER 66.44% / MASTERMIND 33.56%.
--       - Secret: after 249 spins in a row with no MASTERMIND, spin 250 is MASTERMIND 100%. Both due: Secret wins.
--       - Roll adds 1 to both counters first, then resets Mythic on ENFORCER or MASTERMIND and Secret on MASTERMIND only.
--   * OddsFor(state) (the odds list on screen) and Roll(rng, state) (the server's draw) read the same weights (WeightsFor).
--   * Perks: Stat is the key the perk hooks read (ClassSystem.PerkValue). Value is a fraction (0.10 = +10%, -0.25 = 25%
--     less) [Placeholder until the balance sim]; Text is the exact sentence on screen.
--     (B, 2026-12-17, record B-2026-12-17-classes-stronger; user: "le classi fanno un po schifo, rendile piu utili e forti")
--     every perk is 2-4x bigger: a solo heist (32.5 min with no class) is about 3% (BAGMAN) to 13% (MASTERMIND) shorter,
--     was 1-8% (estimates from the economy budget, not simulated). From RARE up every class has cash per grab (no pass sells
--     it, so the class keeps its value for AUTO BURN and TOKEN LEVELS owners). The class walk is its own factor (outside
--     the talents' 15% SpeedCap), so "You run 12% faster" is always true. The user accepted that class holders finish
--     under A's 30-35 min solo window.
--     Phase 2 (same record, user: "Fase 1 + fase 2"): every class from UNCOMMON up has one SIGNATURE you can see in the
--     heist, a counter or a timer (never a chance; TalentSystem runs them, Signature below holds their timings):
--       DoubleEvery (PICKPOCKET STICKY FINGERS, Value = every Nth grab is doubled), Getaway (RUNNER, Value = the sprint's
--       speed), HotDrop (SMUGGLER, Value = extra tokens on every HotDropEvery-th deposit), SafeCrack (SAFECRACKER, Value =
--       cash per grab during the window), RaidTime (ENFORCER, Value = seconds added to the crew's raid bonus), Plan
--       (MASTERMIND THE PLAN, Value = the crew's cash per grab during the window). BAGMAN's EXTRA ROOM is client-only.
--     Estimated solo heist shorter by: BAGMAN 3%, PICKPOCKET 6%, RUNNER 8%, SMUGGLER 8%, SAFECRACKER 11%, ENFORCER 14%,
--     MASTERMIND 15.5% (all under the 16% hard limit per class).
--   * CataloguePrice: the restricted players' direct sale = average spins to first get that class (both guarantees) x
--     SpinPrice, rounded to the nearest 5 (design section 6). ExpectedSpins(id) gives that exact average.
-- Used by ServerScriptService/Systems/ClassSystem and ClassService (roll, perks), StarterPlayerScripts/ClassClient (window,
-- odds list) and Shared/Classes/ClassReveal (props, reveal lengths).

local ClassConfig = {}

export type Perk = {
	Stat: string, -- "BagCapacity" | "ItemsPerTake" | "WalkSpeed" | "StealShareSelf" | "BurnSpeed" | "TokenBonus" | "CrewStealShare" | "CrewItemsPerTake" | "Damage" | "DoubleEvery" | "Getaway" | "HotDrop" | "SafeCrack" | "RaidTime" | "Plan"
	Value: number,
	Text: string,
}

export type Class = {
	Id: string, -- lowercase, saved in PlayerData ClassSlots
	Name: string, -- display, uppercase
	Tier: number, -- 1..7
	TierName: string,
	Color: Color3, -- rarity colour (ring, title, row bar)
	Gradient: { Color3 }?, -- SECRET only: the animated prismatic colours, in order
	Weight: number, -- out of WeightTotal
	Role: string, -- what the class plays like
	Perks: { Perk },
	Prop: string, -- the existing in-game models the reveal copies (description / paths)
	RevealLength: number, -- s, the full reveal (hero pose included)
}

export type PityState = { Mythic: number, Secret: number }

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2:
-- no more bags. The perk texts and pitches that named the bag speak of the tool's CAPACITY instead (what they do is
-- unchanged: the stat BagCapacity is LoopState's carried capacity, the tool's now). Off: the texts as they were.
local RACK_V2 = (require(script.Parent.Parent:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

ClassConfig.Version = 1
ClassConfig.SpinPrice = 30 -- gems a spin (a free spin costs nothing)
ClassConfig.WeightTotal = 10000 -- every weight table below sums to this
ClassConfig.SlotPassKey = "ClassSlot" -- RobuxShopConfig pass key of +1 SLOT: slot 2 (it holds a class; only the selected slot counts)

ClassConfig.TierNames = table.freeze({ "COMMON", "UNCOMMON", "RARE", "EPIC", "LEGENDARY", "MYTHIC", "SECRET" })

local MYTHIC_TIER = 6 -- ENFORCER or better: resets the Mythic counter
local SECRET_TIER = 7 -- MASTERMIND: resets both counters

ClassConfig.Classes = {
	{
		Id = "bagman",
		Name = "BAGMAN",
		Tier = 1,
		TierName = "COMMON",
		Color = Color3.fromRGB(180, 185, 194),
		Weight = 6471,
		Role = "Hauls the loot",
		Perks = {
			{ Stat = "BagCapacity", Value = 0.25, Text = if RACK_V2 then "Your tool's CAPACITY is 25% bigger." else "Your bag holds 25% more." },
		},
		Prop = "Assets/Bags/MoneySack, Assets/MoneyBundle",
		RevealLength = 2.5,
	},
	{
		Id = "pickpocket",
		Name = "PICKPOCKET",
		Tier = 2,
		TierName = "UNCOMMON",
		Color = Color3.fromRGB(107, 211, 90),
		Weight = 1390,
		Role = "Quick hands",
		Perks = {
			{ Stat = "DoubleEvery", Value = 10, Text = "STICKY FINGERS: every 10th grab gives you a bonus grab." },
		},
		Prop = "Assets/MoneyBundle",
		RevealLength = 2.5,
	},
	{
		Id = "runner",
		Name = "GETAWAY RUNNER",
		Tier = 3,
		TierName = "RARE",
		Color = Color3.fromRGB(63, 169, 255),
		Weight = 900,
		Role = "Fast feet",
		Perks = {
			{ Stat = "WalkSpeed", Value = 0.12, Text = "You run 12% faster." },
			{ Stat = "StealShareSelf", Value = -0.50, Text = if RACK_V2 then "Guards steal 50% less from you." else "Guards steal 50% less from your bag." },
			{ Stat = "ItemsPerTake", Value = 0.04, Text = "Every grab gives you 4% more cash." },
			{ Stat = "Getaway", Value = 0.25, Text = if RACK_V2 then "GETAWAY: fill up to your CAPACITY, or burn a quarter of it or more, and you run 25% faster for 5 seconds (not 12%)."
				else "GETAWAY: fill your bag, or empty a quarter bag or more, and you run 25% faster for 5 seconds (not 12%)." },
		},
		Prop = "Assets/Bags/HeistBackpack",
		RevealLength = 3.0,
	},
	{
		Id = "smuggler",
		Name = "SMUGGLER",
		Tier = 4,
		TierName = "EPIC",
		Color = Color3.fromRGB(164, 92, 255),
		Weight = 700,
		Role = "Feeds the hot machines",
		Perks = {
			{ Stat = "BurnSpeed", Value = 0.25, Text = "Your cash burns 25% faster in the machines." },
			{ Stat = "HotDrop", Value = 0.50, Text = if RACK_V2 then "HOT DROP: every 4th deposit of a quarter of your CAPACITY or more pays you 50% more tokens."
				else "HOT DROP: every 4th deposit of a quarter bag or more pays you 50% more tokens." },
		},
		Prop = "Assets/MoneyBundle x3, Assets/Events/Token x6",
		RevealLength = 3.2,
	},
	{
		Id = "safecracker",
		Name = "SAFECRACKER",
		Tier = 5,
		TierName = "LEGENDARY",
		Color = Color3.fromRGB(255, 197, 61),
		Weight = 390,
		Role = "Cracks the vault",
		Perks = {
			{ Stat = "ItemsPerTake", Value = 0.10, Text = "Every grab gives you 10% more cash." },
			{ Stat = "BagCapacity", Value = 0.15, Text = if RACK_V2 then "Your tool's CAPACITY is 15% bigger." else "Your bag holds 15% more." },
			{ Stat = "SafeCrack", Value = 0.40, Text = "SAFE CRACKED: the safe charges in 60 seconds, then your next grab starts 10 seconds of 40% more cash." },
		},
		Prop = "Workspace/Lobby/Details/Decor/Safe (copied into ClassStage, scale ~0.6), Assets/GoldBar",
		RevealLength = 3.5,
	},
	{
		Id = "enforcer",
		Name = "ENFORCER",
		Tier = 6,
		TierName = "MYTHIC",
		Color = Color3.fromRGB(255, 59, 92),
		Weight = 99,
		Role = "Protects the crew",
		Perks = {
			{
				Stat = "CrewStealShare",
				Value = -0.50,
				Text = "BODYGUARD: guards steal 50% less from your whole crew, you too. Only one Enforcer counts.",
			},
			{ Stat = "ItemsPerTake", Value = 0.12, Text = "Every grab gives you 12% more cash." },
			{ Stat = "TokenBonus", Value = 0.10, Text = "You earn 10% more tokens." },
			{ Stat = "Damage", Value = 0.50, Text = "You hit guards 50% harder." },
			{ Stat = "RaidTime", Value = 60, Text = "RAID BREAKER: when a raid is beaten, your crew's raid bonus lasts 60 seconds longer. Only one Enforcer counts." },
		},
		Prop = "Assets/Weapons/BaseballBat",
		RevealLength = 3.8,
	},
	{
		Id = "mastermind",
		Name = "MASTERMIND",
		Tier = 7,
		TierName = "SECRET",
		Color = Color3.fromRGB(255, 255, 255),
		Gradient = {
			Color3.fromRGB(255, 255, 255),
			Color3.fromRGB(0, 229, 255),
			Color3.fromRGB(255, 92, 205),
			Color3.fromRGB(255, 197, 61),
		},
		Weight = 50,
		Role = "Planned the job",
		Perks = {
			{
				Stat = "Plan",
				Value = 0.50,
				Text = "THE PLAN: every 2 minutes your whole crew, you too, gets 50% more cash per grab for 15 seconds. Only one Mastermind counts.",
			},
			{ Stat = "ItemsPerTake", Value = 0.16, Text = "Every grab gives you 16% more cash." },
			{ Stat = "TokenBonus", Value = 0.08, Text = "You earn 8% more tokens." },
		},
		Prop = "Workspace/Lobby/Details/Decor/OfficeChair (copied into ClassStage), Assets/Diamond, Assets/GoldBar x6",
		RevealLength = 4.0,
	},
} :: { Class }

-- (B, 2026-12-17) the signatures' timings (TalentSystem; the ClassBadge shows them)
ClassConfig.Signature = table.freeze({
	GetawaySeconds = 5, -- RUNNER: the sprint's length
	GetawayGap = 6, -- s: at most one sprint start this often
	HotDropEvery = 4, -- SMUGGLER: every Nth counted deposit
	HotDropMin = 0.25, -- a deposit counts with at least this share of the bag's spots (BagCapacity), or of a machine's items
	SafeCharge = 60, -- SAFECRACKER: s of heist time to charge the safe (it waits for the next grab once charged)
	SafeWindow = 10, -- s of the cash window
	PlanPeriod = 120, -- MASTERMIND: a window starts every this many s of heist time (the clock runs during windows)
	PlanWindow = 15, -- s of the crew's cash window
	PlanWarn = 5, -- s before a window: the crew gets a "THE PLAN IN 5 s" moment
	StickyPingGap = 3, -- s between two "x2!" moments (tools take many times a second)
})

-- (B, 2026-12-17) one short line per class for the heist's "YOUR CLASS" notice (a perk Text is too long for its 2 lines)
ClassConfig.Pitch = table.freeze({
	bagman = if RACK_V2 then "YOUR CAPACITY IS 25% BIGGER" else "YOUR BAG HOLDS 25% MORE",
	pickpocket = "EVERY 10TH GRAB: A BONUS GRAB",
	runner = if RACK_V2 then "RUN FASTER, SPRINT WHEN YOU ARE FULL" else "RUN FASTER, SPRINT WHEN THE BAG IS FULL",
	smuggler = "EVERY 4TH DEPOSIT: +50% TOKENS",
	safecracker = "CRACK THE SAFE: +40% CASH FOR 10 S",
	enforcer = "GUARDS STEAL 50% LESS FROM THE CREW",
	mastermind = "THE PLAN: +50% CASH FOR THE CREW",
})

-- the guarantees (design section 4); the split is the base ratio 99:50, exact out of 10,000
ClassConfig.Pity = {
	MythicAt = 75, -- after MythicAt - 1 spins in a row with no ENFORCER/MASTERMIND, the next one is one of them
	SecretAt = 250, -- after SecretAt - 1 spins in a row with no MASTERMIND, the next one is the MASTERMIND
	MythicSplit = { enforcer = 6644, mastermind = 3356 } :: { [string]: number },
}

-- the restricted players' direct sale, gems (design section 6, from the 200k Monte Carlo). Checked in Edit 2026-12-15
-- against the exact ExpectedSpins x 30 to the nearest 5: all equal except MASTERMIND (exact 118.50 spins = 3,555 gems; kept
-- at the agreed 3,550, 5 gems in the player's favour, until B / the user decide).
ClassConfig.CataloguePrice = {
	bagman = 45,
	pickpocket = 215,
	runner = 335,
	smuggler = 430,
	safecracker = 770,
	enforcer = 2045,
	mastermind = 3550,
} :: { [string]: number }

local CLASSES = ClassConfig.Classes
local TOTAL = ClassConfig.WeightTotal
local PITY = ClassConfig.Pity

-- id -> class; frozen roster; load checks (a broken table must never reach a live roll)
local byId: { [string]: Class } = {}
do
	local sum = 0
	for i, c in CLASSES do
		assert(c.Tier == i, "[ClassConfig] Classes must be ordered tier 1..7")
		assert(ClassConfig.TierNames[i] == c.TierName, "[ClassConfig] wrong TierName for " .. c.Id)
		assert(byId[c.Id] == nil, "[ClassConfig] duplicate id " .. c.Id)
		assert(c.Weight == math.floor(c.Weight) and c.Weight >= 0, "[ClassConfig] weights must be whole numbers")
		assert((ClassConfig.CataloguePrice[c.Id] or 0) > 0, "[ClassConfig] no catalogue price for " .. c.Id)
		sum += c.Weight
		byId[c.Id] = c
		for _, p in c.Perks do
			table.freeze(p)
		end
		table.freeze(c.Perks)
		if c.Gradient then
			table.freeze(c.Gradient)
		end
		table.freeze(c)
	end
	assert(#CLASSES == 7, "[ClassConfig] the roster has 7 classes")
	assert(sum == TOTAL, "[ClassConfig] the weights sum to " .. sum .. ", not " .. TOTAL)
	local split = 0
	for id, w in PITY.MythicSplit do
		assert(byId[id] and byId[id].Tier >= MYTHIC_TIER, "[ClassConfig] MythicSplit takes MYTHIC or better only")
		split += w
	end
	assert(split == TOTAL, "[ClassConfig] MythicSplit sums to " .. split .. ", not " .. TOTAL)
	assert(CLASSES[#CLASSES].Tier == SECRET_TIER, "[ClassConfig] the last class is the SECRET")
end
ClassConfig.ById = table.freeze(byId)
table.freeze(CLASSES)
table.freeze(PITY.MythicSplit)
table.freeze(PITY)
table.freeze(ClassConfig.CataloguePrice)

local TOP_ID = CLASSES[#CLASSES].Id -- "mastermind"

-- the three weight tables (id -> weight, every id present, each sums to TOTAL)
local BASE_W: { [string]: number } = {}
local MYTHIC_W: { [string]: number } = {}
local SECRET_W: { [string]: number } = {}
for _, c in CLASSES do
	BASE_W[c.Id] = c.Weight
	MYTHIC_W[c.Id] = PITY.MythicSplit[c.Id] or 0
	SECRET_W[c.Id] = if c.Id == TOP_ID then TOTAL else 0
end
table.freeze(BASE_W)
table.freeze(MYTHIC_W)
table.freeze(SECRET_W)

-- a saved counter as a whole number >= 0 (bad save values count as 0)
local function count(v: any): number
	if typeof(v) ~= "number" or v ~= v or v < 0 then
		return 0
	end
	return math.min(math.floor(v), 1e9)
end

-- the weights of the spin after stored counters (m, s): +1 first, then the guarantees (Secret wins)
local function weightsAt(m: number, s: number): { [string]: number }
	if s + 1 >= PITY.SecretAt then
		return SECRET_W
	elseif m + 1 >= PITY.MythicAt then
		return MYTHIC_W
	end
	return BASE_W
end

-- { Mythic, Secret } as whole numbers >= 0, from anything (a save, a client echo, nil)
function ClassConfig.CleanState(state: any): PityState
	if typeof(state) ~= "table" then
		return { Mythic = 0, Secret = 0 }
	end
	return { Mythic = count(state.Mythic), Secret = count(state.Secret) }
end

-- which odds the NEXT spin uses: "Secret" (MASTERMIND 100%; also when both are due), "Mythic" (the split) or "Base"
function ClassConfig.DueFor(state: any): string
	local st = ClassConfig.CleanState(state)
	local w = weightsAt(st.Mythic, st.Secret)
	return if w == SECRET_W then "Secret" elseif w == MYTHIC_W then "Mythic" else "Base"
end

-- id -> integer weight out of WeightTotal for the NEXT spin (frozen; every id present, 0 for impossible classes)
function ClassConfig.WeightsFor(state: any): { [string]: number }
	local st = ClassConfig.CleanState(state)
	return weightsAt(st.Mythic, st.Secret)
end

-- id -> percent for the NEXT spin (every id present; they sum to 100): the odds list on screen
function ClassConfig.OddsFor(state: any): { [string]: number }
	local w = ClassConfig.WeightsFor(state)
	local out = {}
	for _, c in CLASSES do
		out[c.Id] = w[c.Id] * 100 / TOTAL
	end
	return out
end

-- one spin, server only: (id, new counters). Pure: the caller owns the Random and saves the state; the input is not changed.
function ClassConfig.Roll(rng: Random, state: any): (string, PityState)
	assert(typeof(rng) == "Random", "[ClassConfig] Roll needs a Random")
	local st = ClassConfig.CleanState(state)
	local w = weightsAt(st.Mythic, st.Secret)
	local r = rng:NextInteger(1, TOTAL)
	local pick = TOP_ID
	for _, c in CLASSES do
		local cw = w[c.Id]
		if r <= cw then
			pick = c.Id
			break
		end
		r -= cw
	end
	local tier = byId[pick].Tier
	local mythic = if tier >= MYTHIC_TIER then 0 else st.Mythic + 1
	local secret = if tier >= SECRET_TIER then 0 else st.Secret + 1
	return pick, { Mythic = mythic, Secret = secret }
end

-- Stat -> Value of a class (a new table; empty for "" or an unknown id, e.g. a saved id this build does not know)
function ClassConfig.PerksFor(id: any): { [string]: number }
	local out = {}
	local c = if typeof(id) == "string" then byId[id] else nil
	if c then
		for _, p in c.Perks do
			out[p.Stat] = (out[p.Stat] or 0) + p.Value
		end
	end
	return out
end

-- "64.71%" / "0.50%" / "100.00%": a percent as shown (two decimals, exact for weights out of 10,000)
function ClassConfig.Percent(pct: number): string
	return string.format("%.2f%%", pct)
end

-- exact average number of spins, from fresh counters (0, 0), until the first result in `hit` (both guarantees in).
-- E(m, s) = 1 + sum over misses of p * E(next); a MASTERMIND miss goes back to (0, 0), so E = a + b * E(0, 0),
-- solved column by column from s = SecretAt - 1 down to 0 (s only grows until a MASTERMIND).
local function expectedFirst(hit: { [string]: boolean }): number
	local M, S = PITY.MythicAt, PITY.SecretAt
	local nextA, nextB = table.create(M, 0), table.create(M, 0) -- column s + 1, index m + 1
	local curA, curB = table.create(M, 0), table.create(M, 0)
	for s = S - 1, 0, -1 do
		for m = 0, M - 1 do
			local w = weightsAt(m, s)
			local a, b = 1, 0
			for _, c in CLASSES do
				local p = w[c.Id] / TOTAL
				if p > 0 and not hit[c.Id] then
					if c.Tier >= SECRET_TIER then
						b += p -- back to (0, 0)
					elseif c.Tier >= MYTHIC_TIER then
						a += p * nextA[1] -- (0, s + 1)
						b += p * nextB[1]
					else
						a += p * nextA[m + 2] -- (m + 1, s + 1)
						b += p * nextB[m + 2]
					end
				end
			end
			curA[m + 1], curB[m + 1] = a, b
		end
		nextA, curA = curA, nextA
		nextB, curB = curB, nextB
	end
	if nextB[1] >= 1 - 1e-12 then
		return math.huge
	end
	return nextA[1] / (1 - nextB[1])
end

local expectedCache: { [string]: number } = {}

-- exact average spins to first get this class (fresh counters); math.huge for an unknown id. Cached.
function ClassConfig.ExpectedSpins(id: string): number
	if not byId[id] then
		return math.huge
	end
	local v = expectedCache[id]
	if not v then
		v = expectedFirst({ [id] = true })
		expectedCache[id] = v
	end
	return v
end

-- exact average spins to first get this tier or better (fresh counters), e.g. 6 = MYTHIC or better. Cached.
function ClassConfig.ExpectedSpinsAtLeast(tier: number): number
	local key = "tier" .. tostring(tier)
	local v = expectedCache[key]
	if not v then
		local hit = {}
		for _, c in CLASSES do
			if c.Tier >= tier then
				hit[c.Id] = true
			end
		end
		v = if next(hit) then expectedFirst(hit) else math.huge
		expectedCache[key] = v
	end
	return v
end

return ClassConfig
