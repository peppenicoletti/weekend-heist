--!strict
-- Economy v5 (Agent A, 2026-11-16; the user's deep rebalance, record A-2026-11-16-economy-rebalance): the ONE place for
-- the economy's numbers. Crew size, vault size and depth bands, item kinds (cash packs), tool prices and lifts, bags,
-- General upgrades, the Hand's ladder and weapon prices. LoopConfig, ToolConfig and WeaponConfig read from here.
-- Model and simulations: weekend-heist/tools/balance (design_v5.py, export_v5.py). ESTIMATES until measured in playtests.
--
-- User rules (2026-11-16):
--   * A slow start that speeds up a lot. Tools come in pairs that lift the same cash packs: the Hand, Paddle and Bucket
--     take single bundles; the Die and Rake packs of 5; the Bill Vacuum and Magnet packs of 25; the Industrial Vacuum and
--     Chip packs of 100. A tool's upgrades add x1.5 in all (DOUBLE CHIP x2 more: nothing comes after the Chip). The
--     second tool of a pair starts ~1.2x above the first one maxed; the first tool of a new pair starts ~1.25x above the
--     previous one maxed in money per second (its packs are worth more).
--   * Multiplayer is balanced by prices only (never weaker tools or smaller bags): the number of players at the first
--     PLAY sets the price factor and the vault size for the whole match (Crew). Every burn pays every player in full
--     (x their Token Bonus); purchases are personal. A player who leaves keeps their state for RejoinSeconds.
--   * Bags much bigger, with big jumps (the matched bag fills in ~25-40 s); the early ones never shrink.
--   * Gold bars and diamonds stay rare (1 bag spot each) and deeper. Packs take more spots, at most 20 (user 2026-11-16:
--     "not so drastic"): 3 / 8 / 20 for packs of 5 / 25 / 100 (was 5 / 25 / 100).
--
-- Economy v6 (Agent A, 2026-11-17; user's pacing sketch, record A-2026-11-16-pacing-curve; model weekend-heist/tools/balance
-- econ_v6_sim.py, design_v6.py, council/round3): solo ~90 min in three phases. 0-15 min very fast, ending with the Lucky
-- Die (~15); the first two levels of every General in that phase. 15-75 min the grind, slower and steady, ending with the
-- Domino Chip (~75). 75-90 min a few upgrades while the last stacks are collected (DOUBLE CHIP is cheap and comes first).
-- Crews: a Studio probe (2026-11-16) found that the support rules leave little money reachable before the packs of 100
-- (solo $19.7k / $81.7k / $378k at lift 1 / <=5 / <=25; the crew-3 mountain only x1.15-1.3 of that), so x3.2-4.5 on
-- every price stuck crews at the Rake or Magnet (model). Now a price's crew factor follows the money that pays for it
-- (CrewStage below): items paid with lift-1/5/25 money cost f^0.15, the Chip and the late items the full f.
-- Estimates (simulated, solo): tools at about 3, 9, 15, 25, 35, 41, 53 and 75 min; end ~92 min. Crews of 2 / 3 / 4: about
-- 68 / 56 / 41 min (user 2026-11-17: shorter crews accepted to remove the softlock). Late-tool rates are unmeasured: at
-- x0.75 / x1.25 the solo end moves to ~113 / ~82 min.
--
-- Economy v7 (Agent A, 2026-11-17; the user's playtest of v6, record A-2026-11-17-tool-gaps; model design_v7.py,
-- council/v7_round1-2): in v6 a tool's levels together cost 12.6-25x the tool for x1.5, so skipping upgrades was faster.
-- Now a tool's whole ladder costs ~1-1.5x the tool (3x / 5x for the last two), level 1 is 6-16% of the tool, and the
-- next tool is bought after its levels. Tool prices follow ratios (bigger early, x1.8 for the last); bags cost 20% of
-- their tool; late Generals cost at least the Industrial Vacuum, so the scarce early money is not spent on them. The
-- deepest bands hold fewer packs of 100 (more money reachable before the Industrial Vacuum; Studio probe 2026-11-17:
-- solo $18.4k / $86.4k / $454k at lift 1 / <=5 / <=25 of $2.08M; crew 2 $21.1k / $98.6k / $513k; crew 3 $22.6k / $109k
-- / $583k). Estimates (solo): tools at about 3.5, 9, 15, 27, 38.5, 45, 53 and 78 min; end ~88. Crews of 2 / 3 / 4: about
-- 57 / 42 / 32 min (user accepted). v6 numbers: ServerStorage/Backups/EconomyV6_2026-11-17.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = {}

----------------------------------------------------------------------------------------------------
-- Crew (set once, at the first PLAY: ReplicatedStorage attributes CrewSize, PriceFactor, VaultScale)
----------------------------------------------------------------------------------------------------
Economy.MaxCrew = 4
-- Price: x every price. Vault: x the pieces of the mountain. Height: the mountain's height in studs. The vault room's
-- ceiling went up 12 studs for this (user 2026-11-16: "even enlarging the room"; its underside is at y 37.8, the floor
-- still 84 x 84), so the crews get the agreed x1.25 / x1.5 (co-op option 1) instead of x1.12 / x1.25. The edge of the
-- mountain is about 3 studs high at heights 24 / 28.
Economy.Crew = {
	-- (A, 2026-11-22, taller mountain) heights x1.37: 19 / 24 / 28 -> 26 / 33 / 38 (the vault hall's ceiling went up 12, to y 49.8)
	{ Price = 1, Vault = 1.00, Height = 26 },
	{ Price = 3.2, Vault = 1.25, Height = 33 },
	{ Price = 4.5, Vault = 1.5, Height = 38 },
	{ Price = 6.5, Vault = 1.5, Height = 38 }, -- (A, 2026-11-23, user: a crew of 4 a little over 30 min) was 4.5, with CoopYield[4] 0.8
}
Economy.RejoinSeconds = 300 -- a player who comes back within 5 min gets their tokens, tools, bags and upgrades back

function Economy.CrewFor(players: number): { Price: number, Vault: number, Height: number }
	local n = math.clamp(math.floor(players), 1, Economy.MaxCrew)
	return Economy.Crew[n]
end

-- 0 until the crew is set at the first PLAY
function Economy.CrewSize(): number
	local v = ReplicatedStorage:GetAttribute("CrewSize")
	return if typeof(v) == "number" then v else 0
end

function Economy.PriceFactor(): number
	local v = ReplicatedStorage:GetAttribute("PriceFactor")
	return if typeof(v) == "number" and v > 0 then v else 1
end

-- Difficulty (Agent B, 2026-11-20, record B-2026-11-20-difficulty-maps; user: HARD x1.5 and IMPOSSIBLE x2.2 on every
-- token price): ReplicatedStorage attribute DifficultyPrice, set once by Systems/DifficultySystem when the first crew leaves
-- the lobby (1 = NORMAL). It multiplies every price on top of the crew factor.
function Economy.DifficultyPrice(): number
	local v = ReplicatedStorage:GetAttribute("DifficultyPrice")
	return if typeof(v) == "number" and v > 0 then v else 1
end

-- weight: the crew weight of the price's stage (Economy.CrewWeight; 1 = the full factor). x the difficulty (B, 2026-11-20).
function Economy.Price(base: number, factor: number?, weight: number?): number
	return math.floor(base * (factor or Economy.PriceFactor()) ^ (weight or 1) * Economy.DifficultyPrice() + 0.5)
end

----------------------------------------------------------------------------------------------------
-- Vault: item kinds and depth bands
----------------------------------------------------------------------------------------------------
-- Mountain x2 (Agent A, 2026-11-21, user: "la montagna molto piu grande ... 20k ... il tempo del gameplay deve essere
-- uguale"; record A-2026-11-21-mountain-x2): twice the pieces at the same values, a wider mountain in a bigger vault room.
-- Same game length: every tool collects and every bag holds 2x the items, the furnace burns 2x the items in the same time,
-- and every token price (tools, ladders, Hand, bags, Generals, weapons, Black Market) is x2. Diamonds keep their count
-- (their band shares are halved), so the gems do not change. Was 41,116; prices and capacities before: ServerStorage/
-- Backups/MountainX2_2026-11-21/Economy_before.
-- Taller mountain (Agent A, 2026-11-22, user: "maintain the same width of the mountain of cash, but make it taller";
-- answers: height 26, the crews keep their ratios, "adapt again everything the economy"; record A-2026-11-22-taller-mountain):
-- the same bell (spread 54.3, radius 57) 26 studs tall instead of 19, so x1.37 the pieces. Was 82,232 at height 19.
-- Economy x1.37 for it (design tools/balance/design_x137.py, simulated: solo 89.7 -> 90.1 min, crews within 1.5%,
-- no softlock, rusher +11%): every token price x1.37, tools collect x1.42 (x1.37 x1.04, like R1's x2.1), bags x1.37,
-- the furnace PerSqrt / sqrt(1.37), diamonds kept at ~77 (their shares / 1.37, the money to gold). The Hand still takes
-- one item per click: its cooldown 0.625 -> 0.455. Before: ServerStorage/Backups/TallerMountain_2026-11-22/Economy_before.
Economy.VaultPieces = 112_594 -- solo; a crew's mountain holds VaultPieces x Crew.Vault

-- Value: $ (burned 1:1 into tokens). Spots: bag spots one takes. Lift: the pack size a tool must lift to take it.
-- Part: the mountain part's name. Template: ReplicatedStorage.Assets child it is cloned from.
export type Kind = { Value: number, Spots: number, Lift: number, Part: string, Template: string }
Economy.Kinds = {
	Cash = { Value = 2, Spots = 1, Lift = 1, Part = "Bundle", Template = "MoneyBundle" },
	Pack5 = { Value = 10, Spots = 3, Lift = 5, Part = "Pack5", Template = "Pack5" },
	Pack25 = { Value = 50, Spots = 8, Lift = 25, Part = "Pack25", Template = "Pack25" },
	Pack100 = { Value = 200, Spots = 20, Lift = 100, Part = "Pack100", Template = "Pack100" },
	Gold = { Value = 50, Spots = 1, Lift = 1, Part = "GoldBar", Template = "GoldBar" },
	Diamond = { Value = 250, Spots = 1, Lift = 1, Part = "Diamond", Template = "Diamond" },
} :: { [string]: Kind }
-- most valuable first (theft and loot shares, deposits)
Economy.KindOrder = { "Diamond", "Gold", "Pack100", "Pack25", "Pack5", "Cash" }
Economy.KindOfPart = {} :: { [string]: string }
for name, kind in Economy.Kinds do
	Economy.KindOfPart[kind.Part] = name
end

-- Depth bands, from the surface inwards: the share of the mountain's pieces and their mix. The slots are ranked by
-- depth under the bell's surface; each band takes the next share, with exact counts per kind.
-- Economy v6: the shares follow the new phase lengths (v5: 0.0046 / 0.0194 / 0.0348 / 0.0422 / 0.0760 / 0.0637 / 0.1275 /
-- 0.1166 / 0.5152); the mixes are unchanged.
Economy.Bands = {
	{ Share = 0.0033, Mix = { Cash = 0.995, Gold = 0.005 } },
	{ Share = 0.0138, Mix = { Cash = 0.995, Gold = 0.005 } },
	{ Share = 0.0324, Mix = { Cash = 0.990461, Gold = 0.009174, Diamond = 0.000365 } },
	{ Share = 0.0491, Mix = { Cash = 0.697461, Pack5 = 0.293, Gold = 0.009174, Diamond = 0.000365 } },
	{ Share = 0.0883, Mix = { Cash = 0.294921, Pack5 = 0.69, Gold = 0.014348, Diamond = 0.00073 } },
	{ Share = 0.0659, Mix = { Cash = 0.394921, Pack5 = 0.35, Pack25 = 0.24, Gold = 0.014348, Diamond = 0.00073 } },
	{ Share = 0.1541, Mix = { Cash = 0.194921, Pack5 = 0.35, Pack25 = 0.44, Gold = 0.014348, Diamond = 0.00073 } },
	-- v7: fewer packs of 100 in the two deepest bands (v6: 0.19 here, 0.49 in the core)
	{ Share = 0.1675, Mix = { Cash = 0.194921, Pack5 = 0.27, Pack25 = 0.40, Pack100 = 0.12, Gold = 0.014348, Diamond = 0.00073 } },
	{ Share = 0.4257, Mix = { Cash = 0.074921, Pack5 = 0.20, Pack25 = 0.40, Pack100 = 0.31, Gold = 0.014348, Diamond = 0.00073 } },
}

function Economy.EmptyItems(): { [string]: number }
	local t = {}
	for name in Economy.Kinds do
		t[name] = 0
	end
	return t
end

function Economy.KindOf(partName: string): string
	return Economy.KindOfPart[partName] or "Cash"
end

-- the pack size needed to take this mountain part
function Economy.LiftOfPart(part: Instance): number
	local kind = Economy.Kinds[Economy.KindOfPart[part.Name] or "Cash"]
	return kind.Lift
end

----------------------------------------------------------------------------------------------------
-- Tools: prices (tokens, solo), lift, and the collection rates the stats in ToolConfig aim at (nominal items per second,
-- base and max; the real rate on the pile is about 0.6-1.3x that, see the vault note "Weekend Heist - Core Loop")
-- Cash (user 2026-11-17, shown over each tool on the rack): the average $ per second taken from the pile while this is
-- the player's tool. A display number only: nothing in the game reads it for balance. Measured with
-- tools/balance/tool_cash_rate.py (solo, the balanced buyer of econ_v6_sim, the tool's upgrades bought along the way,
-- collecting seconds only). Run it again after an economy change.
-- Mountain x2 (2026-11-21): Cash from the x2 sim (design_x2.py --r1, central rates, balanced solo player); the Gauntlet is
-- 1.25x the Chip (not simulated).
----------------------------------------------------------------------------------------------------
Economy.Tools = {
	-- Stronger tools (Agent A, 2026-11-23, user: solo match ~65-70 min; record A-2026-11-23-tools-lift-popups,
	-- tools/balance/yB_values.md proposal N and zA_probe_2026-11-23.md). Lift: only the Paddle and the Bucket take packs of 5
	-- sooner (1 -> 5; measured x2-3 money/s at the pile's foot, so their stats stay as they were). The user first chose "one
	-- size sooner for every tool": measured, the Rake then out-earned the Bill Vacuum, so the rest keep their lift. Rate
	-- follows ToolConfig's stats; Cash (the rack's $/s and the Earn quests' size) is an estimate. Prices unchanged.
	-- Longer match (Agent A, 2026-11-23, user: solo 70-75 min, a crew of 4 a little over 30; record A-2026-11-23-match-length,
	-- tools/balance/zA_final_length.py): every token price x1.25 (tools, ladders, Hand QUICK HANDS / LONG REACH, bags, Generals,
	-- weapons, doubles); the tutorial's Pocket Pouch 27 and BIGGER GRAB 135 stay. Old values: ServerStorage/Backups/
	-- MatchLength_2026-11-23/Economy_before. Stage = "early": the Paddle and the Bucket lift packs of 5 since 2026-11-23,
	-- but their money still counts as early for the crew prices (as before that change).
	-- Paddle and Bill Vacuum removed (Agent A, 2026-11-24, user: "rimuovi il primo tool croupier ed il primo aspira
	-- polvere dal gioco e ribilancia tutto per mantenere lo stesso tempo"; record A-2026-11-24-remove-paddle-billvac,
	-- tools/balance/zA_remove.py). Same pacing (user: a fast start that slows towards the middle for a longer stretch, with
	-- more progress in the mid game): the Bucket takes the Paddle's slot (~5 min solo), the Magnet the Bill Vacuum's
	-- (~38 min); the numbers are 2..8 (Bucket 2 ... Gauntlet 8). Prices were Bucket 1,560, Die 8,900, Rake 26,900, Magnet
	-- 213,000, Industrial 550,000, Chip 963,000, Gauntlet 1,340,000 (the Gauntlet stays 1.4x the Chip). The Industrial stays
	-- under ~700,000: dearer, a solo player who buys every level runs out of the money a lift of 25 reaches (sim: stuck).
	-- ESTIMATE: solo ~69-70 min, crews of 2 / 3 / 4 ~44.5-45 / 32-33.5 / 30-31 (was 70-71 / 44 / 33 / 31). Old entries:
	-- CroupierPaddle = { Number = 2, Price = 310, Lift = 5, Stage = "early", Rate = { 6.67, 10.4 }, Cash = 31 },
	-- BillVacuum = { Number = 6, Price = 85000, Lift = 25, Rate = { 19.6, 29.2 }, Cash = 721 },
	-- (backup: ServerStorage/Backups/RemovePaddleBillVac_2026-11-24/Economy_before)
	Hand = { Number = 1, Price = 0, Lift = 1, Rate = { 2.2, 5.18 }, Cash = 5.6 },
	-- (A, 2026-12-10, record A-2026-12-10-analytics-progression-description; user approved from the Creator Hub funnels: only
	-- 34% of tutorial finishers bought the Bucket at 400, 44% of Bucket owners the Die at 10,500, and 74% of new players had
	-- left by minute 5) Bucket 400 -> 150, Die 10,500 -> 5,000. The rest of the ladder is unchanged.
	-- Then (same record, user approved 2026-12-10): the rest of the ladder cheaper, the discount shrinking with each tool:
	-- Rake 32,000 -> 21,000 (-34%), Magnet 90,000 -> 70,000 (-22%), Industrial Vacuum 650,000 -> 560,000 (-14%), Chip
	-- 1,250,000 -> 1,150,000 (-8%), Gauntlet 1,750,000 -> 1,610,000 (-8%, still 1.4x the Chip). The levels follow each price
	-- (ToolConfig.LoopUpgrades). Bucket per scoop 14 / 17 -> 11 / 22 (BIGGER BUCKET doubles it), the Die +15% per pip so it
	-- still beats the maxed Bucket: Rate and Cash below follow (Cash an ESTIMATE, not simulated: was 47 / 120). NOT run
	-- through the balance sims (no Python here): estimated solo match ~50-55 min (was ~70).
	-- (A, 2026-12-12, record A-2026-12-12-die-price-cut; user: "puoi bilanciare per diminuire il costo del die? usa lo stesso
	-- ragionamento per il ristabilimento di prezzo sui prossimi tool ... magari abbassarlo a 2k", option A approved) Die
	-- 5,000 -> 2,000 (-60%) and the 2026-12-10 cuts x1.145 up the ladder: Rake 21,000 -> 12,700, Magnet 70,000 -> 52,000,
	-- Industrial Vacuum 560,000 -> 470,000, Chip 1,150,000 -> 1,045,000, Gauntlet 1,610,000 -> 1,460,000 (~1.4x the Chip).
	-- Bucket 150 unchanged; grabs and cooldowns unchanged. Sims (tools/balance/zA_die_cut.py, ESTIMATES; the 2026-12-10
	-- economy simulated for the first time: solo 58.8 min): solo 58.8 -> 56.0 min, crews of 2 / 3 / 4 37.1 / 28.5 / 27.3 ->
	-- 35.0 / 27.6 / 26.0; no softlock. Backup: ServerStorage/Backups/DiePrice_2026-12-12/Economy_before.
	CashBucket = { Number = 2, Price = 150, Lift = 5, Stage = "early", Rate = { 9.2, 22.2 }, Cash = 56 },
	LuckyDie = { Number = 3, Price = 2000, Lift = 5, Rate = { 22.9, 33.9 }, Cash = 138 },
	-- (A, 2026-12-20, record A-2026-12-20-tool-lift-shift; user: "si progredisce prendendo tipo pesantezza di banconote un
	-- tool prima per tutti (ex. adesso magnet prende l'ultima banconota)"; the Hand stays at bundles: "Resta alle singole")
	-- every pack one tool sooner: the Rake lifts packs of 25 (was 5), the Magnet packs of 100 (was 25). Stage = "mid": the
	-- Magnet's money still counts as mid for the crew prices (its levels, its bag and the Industrial Vacuum's price), as
	-- before. Sims (tools/balance/zA_liftshift.py, ESTIMATES): solo and crew lengths unchanged, no softlock, Blitz +0-1 pt.
	-- Old lines: D:/RobloxProjects/WH_studio_backups/2026-12-20/Economy_liftshift_before.md
	BillRake = { Number = 4, Price = 12700, Lift = 25, Rate = { 26.4, 41.4 }, Cash = 228 },
	BandMagnet = { Number = 5, Price = 52000, Lift = 100, Stage = "mid", Rate = { 35.8, 52.4 }, Cash = 1075 },
	-- (A, 2026-12-20, record A-2026-12-20-tool-lift-shift; user: "Solo il Vacuum (A)") the Magnet lifts packs of 100 now, so
	-- a base Industrial Vacuum earned ~0.67x a maxed Magnet: base Rate 40.5 -> 52, the same max (TURBO MOTOR 52/54/56/58/60.2;
	-- was 40.5/45.1/50.2/55.4/60.2). Sim (tools/balance/zA_liftshift.py iv, ESTIMATE): 0.86x, solo -0.3..-0.4 min.
	-- Old lines: D:/RobloxProjects/WH_studio_backups/2026-12-20/IV_turbo_before.md
	-- Cash 2561 -> 2850: x1.11, the mean of the TURBO MOTOR values (ESTIMATE, not simulated)
	IndustrialVacuum = { Number = 6, Price = 470000, Lift = 100, Rate = { 52, 60.2 }, Cash = 2850 },
	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length; user: a solo run in 22 min, "allungare la parte
	-- dell'aspirapolvere", 30-35 min) Price 1045000 -> 4500000: a longer Industrial Vacuum phase; its levels keep their
	-- tokens (UpgradeBudgetByTool.DominoChip 5 -> 1.16)
	-- (A, 2026-12-22, record A-2026-12-22-funnel-study; user: "rendere meno lungo il grind da aspira polvere a coin chip")
	-- Price 4500000 -> 1500000, the Vacuum's levels 7.5x -> 3.5x its price (below). Creator Hub, solo NORMAL, Dec 20-21 (the
	-- 12-17 prices live since v1605): Vacuum at 20.3 min, Chip at 41.9, won at 46.0; the step took 14.4 min before. Sims
	-- (tools/balance/zA_chipgap.py, ESTIMATES, skill 0.85 = these players): the step 19.6 -> 13.9 min, the match 45.3 -> 40.7;
	-- a veteran 26.4 -> 23.9; no softlock. Old lines: D:/RobloxProjects/WH_studio_backups/2026-12-22/Economy_chipgap_before.md
	DominoChip = { Number = 7, Price = 1500000, Lift = 100, Rate = { 68.6, 205.8 }, Cash = 9966 },
	-- Black Market (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): unlocked for good with gems, then bought
	-- here after the Chip. User: stronger "ma in modo bilanciato": ~1.25x the Chip at the same level (GOLDEN TOUCH x2 like
	-- DOUBLE CHIP); price 1.4x the Chip (the approved ratio). Cash: an estimate (1.25x the Chip), not measured.
	-- (A, 2026-12-15, record A-2026-12-15-late-bags-gauntlet; user: "guanto è peggiore delle fiche") a steeper ladder
	-- (Shared/Tools/ToolConfig): measured in Studio Play on a half-dug pile the Gauntlet takes ~1.6x the Chip at every
	-- level (was 1.57x at base but only 1.17x maxed). Rate[2] 254.7 -> 345.9 (max x GOLDEN TOUCH, scaled like before);
	-- Cash 12,458 -> 15,650 (1.57x the Chip, measured). Price unchanged.
	JackpotGauntlet = { Number = 8, Price = 1460000, Lift = 100, Rate = { 86.9, 345.9 }, Cash = 15650 },
}
-- v7 ratios 5.0 / 5.8 / 3.0 / 3.2 / 2.5 / 2.6 / 1.8. v6: 70 / 370 / 2,600 / 4,000 / 7,600 / 14,000 / 38,000 / 330,000;
-- v5: 110 / 560 / 980 / 2,400 / 7,600 / 17,000 / 59,000 / 150,000
-- a tool's upgrade levels: level n+1 costs price x UpgradeCost[n] (n = 1..4), scaled so that all of a tool's normal levels
-- together cost UpgradeBudget x its price (the ladders have 1-4 levels each)
Economy.UpgradeCost = { 0.5, 0.8, 1.2, 1.7 }
Economy.UpgradeBudget = 12.6 -- default (v5: every tool)
-- Economy v6: cheap levels in phase 1 (many quick buys), dearer ones in the grind, the Chip's spread over the last phase
-- v7: a whole ladder costs about the tool (v6: 4 / 18 / 8-25x, so skipping upgrades was faster)
Economy.UpgradeBudgetByTool = {
	-- (A, 2026-11-24) the Bucket holds the Paddle's and its own levels (~1,600 tokens; was 1.5), the Rake has more to buy
	-- before the Magnet (2.5; was 1.5); Paddle 1.5 and Bill Vacuum 1.5 are gone with their tools
	CashBucket = 4,
	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length) IndustrialVacuum 3 -> 7.5: more to buy in the longer vacuum
	-- phase (a level every ~30 s); DominoChip 5 -> 1.16 with its price x4.3, so its levels cost what they did
	-- (A, 2026-12-22, record A-2026-12-22-funnel-study) IndustrialVacuum 7.5 -> 3.5 (its levels cost far more than any other
	-- tool's against its price); DominoChip 1.16 -> 3.48 with its price / 3, so its levels cost what they did
	LuckyDie = 1.0, BillRake = 2.5, BandMagnet = 1.5, IndustrialVacuum = 3.5,
	DominoChip = 3.48, -- level 1 ~152K since the mountain x2 (0.27x the Chip's old price); the stronger Chip levels are in ToolConfig
	JackpotGauntlet = 2, -- Black Market (2026-11-20): bought with ~10 min left, so a shorter ladder (level 1 ~84K since the mountain x2)
} :: { [string]: number }

function Economy.UpgradeBudgetFor(toolId: string): number
	return Economy.UpgradeBudgetByTool[toolId] or Economy.UpgradeBudget
end
-- DOUBLE DIE stays inside the Die's x1.5: two dice, the pips add up, each pip worth PipValue (x1.24 in all). DOUBLE CHIP: x2.
Economy.DoubleDie = { Price = 525, PipValue = 0.62 } -- v7: 0.3x the Die (was 1,700); 2026-12-10: x5,000 / 10,500 with the Die (was 2,750); 2026-12-12: x0.4 with the Die (was 1,310)
Economy.DoubleChip = { Price = 172000 } -- v6: bought first, right after the Chip (v5: 300,000); 2026-12-10: -8% with the Chip (was 206,000); 2026-12-12: -9% with the Chip (was 189,500)
Economy.GoldenTouch = { Price = 241000 } -- Black Market gauntlet (2026-11-20): every grab x2, like DOUBLE CHIP (0.21x its tool); 2026-12-10: -8% with the Gauntlet (was 288,000); 2026-12-12: -9% with the Gauntlet (was 265,000)

function Economy.ToolLift(toolId: string): number
	local t = Economy.Tools[toolId]
	return if t then t.Lift else 1
end

-- The Hand (tool 1). User 2026-11-16: the upgrade that takes two bundles per grab must stay, so BIGGER GRAB (1 -> 2) is
-- back and Quick Hands is shorter (1.25 -> 1.05 s): the maxed Hand takes ~1.9 bundles/s, just under the Paddle's base
-- (2.0/s). Costs: levels 2..n.
Economy.Hand = {
	-- User 2026-11-22: after the mountain x2 only the Hand keeps its old amount per grab (1 -> 2) and halves its cooldown
	-- instead (it was 2 -> 4 a grab at 1.25 / 1.15 / 1.05 s): the same items per second, more clicks.
	BiggerGrab = { Values = { 1, 2 }, Costs = { 135 } },
	QuickHands = { Values = { 0.455, 0.42, 0.385 }, Costs = { 55, 96 } },
	LongReach = { Values = { 8, 10, 12, 14 }, Costs = { 34, 69, 120 } },
}

----------------------------------------------------------------------------------------------------
-- Bags (capacity in bag spots; Tool = the tool it is sized for). Bags 3-7 were recalibrated for the lighter packs (user
-- 2026-11-16): the matched bag fills in ~25-40 s, each bag at least 1.5x the one before and never below its old size.
-- Before: Duffel 240-430, Backpack 730-1,300, Sack 1,100-2,000, Case 3,100-5,600, Trunk 5,800-23,000.
----------------------------------------------------------------------------------------------------
Economy.Bags = {
	-- (A, 2026-12-10, record A-2026-12-10-analytics-progression-description; user: "boostare tutti i bag", +30%) every
	-- capacity x1.3, rounded (costs unchanged). Was Pouch 41 / 60 / 82, Satchel 340 / 480 / 620, Duffel 550 / 770 / 990,
	-- Backpack 1,250 / 1,750 / 2,300, Sack 1,900 / 2,700 / 3,500, Case 3,800 / 5,400 / 6,900, Trunk 7,700 / 15,500 / 31,000,
	-- Royal Vault 31,000 / 35,000 / 40,000. The biggest (52,000) still fits LoopConfig.MachineCapacity (55,000).
	-- (A, 2026-12-10, record A-2026-12-10-bag-prices; user: "fai la stessa modifica dei prezzi agli zaini ... visto che il
	-- primo bag e regalato inizia col secondo con la stessa diminuzione che ha avuto il die e continua cosi") the tool ladder's
	-- cuts, one bag later: Satchel x0.476 (the Die's), Duffel x0.656 (Rake), Backpack x0.778 (Magnet), Sack x0.862 (Vacuum),
	-- Case x0.92 (Chip), Trunk x0.92 (Gauntlet); the level costs by the same factor. Pouch (given) and Royal Vault (gems)
	-- unchanged. Was Cost 170 / 1,780 / 5,500 / 16,900 / 41,300 / 106,000; LevelCost 51,103 / 550,1060 / 1630,3250 /
	-- 5130,10300 / 12500,25000 / 31900,65000. Not run through the balance sims.
	-- (A, 2026-12-12, record A-2026-12-12-die-price-cut, user approved) the tools' new cuts, one bag later again: Satchel
	-- x0.4 (the Die's), Duffel x0.606 (Rake), Backpack x0.745 (Magnet), Sack x0.841 (Vacuum), Case and Trunk x0.908 (Chip,
	-- Gauntlet); the level costs by the same factor. Was Cost 81 / 1,170 / 4,280 / 14,600 / 38,000 / 97,500; LevelCost
	-- 24,49 / 361,696 / 1270,2530 / 4420,8870 / 11500,23000 / 29300,59800. Simulated with the tools (zA_die_cut.py).
	-- (A, 2026-12-13, record A-2026-12-13-bag-rebalance, user approved: "voglio che ci voglia meno tempo per riempire il
	-- rispettivo zaino del tool") one bag per tool, each tool's own bag filling in ~20-30 s (bagfill.py / bags2.py,
	-- ESTIMATES): Satchel 442 / 580 / 700 (was 624 / 806 at L2 / L3), Duffel 715 / 880 / 1,040 (was 1,001 / 1,287),
	-- Backpack 1,100 / 1,560 / 2,200 (was 1,625 / 2,275 / 2,990), so each bag starts at or above the one before at its
	-- top level. The Armored Case goes with the Industrial Vacuum (was the Band Magnet's second bag) and the Vault Trunk
	-- with the Domino Chip (was the Vacuum's); Shared/Advisor offers a bag only once its Tool is owned. Costs unchanged
	-- (the Case's crew price stage follows its tool: now "late").
	-- (A, 2026-12-15, record A-2026-12-15-late-bags-gauntlet; user: "capacità zaini deve aumentare esponenzialmente verso la
	-- fine") the late bags grow with their tools' speed, so each still fills in ~20-30 s (zA_latebags.py, ESTIMATES; Royal
	-- from Studio Play rates): Armored Case 4,940 / 8,000 / 12,600 (was 7,020 / 8,970 at L2 / L3), Vault Trunk 14,000 /
	-- 25,000 / 44,000 (was 10,010 / 20,150 / 40,300), Royal Vault 48,000 / 66,000 / 90,000 (was 40,300 / 45,500 / 52,000).
	-- Top levels x2.8 / x3.5 / x2.0 bag to bag. Costs unchanged. Sims: solo 57.7 -> 57.1 min, crews 35.4 / 27.7 / 26.5; no
	-- softlock. Royal L3 is ~10,000 items on a late pile (~9 spots each), under MachineCapacity 55,000 items.
	-- (A, 2026-12-15, same record, user: "aumentalo ancora, penso dovrebbe avere circa 120k l ultimo zaino comprabile gia
	-- dal primo game (non il vault da 1.2k gemme) il vault bag magari di piu ancora") Vault Trunk 20,000 / 50,000 / 120,000
	-- (was 14,000 / 25,000 / 44,000), Royal Vault 120,000 / 160,000 / 200,000 (was 48,000 / 66,000 / 90,000; starts as big
	-- as a maxed Trunk). Costs unchanged. Bigger than the 20-30 s fill now (user's choice): a maxed Chip fills the Trunk
	-- Lv 3 in ~80 s. Sims (zA_latebags.py): solo 57.0 min, crews 35.5 / 27.7 / 26.5, no softlock. A late Royal Lv 3 is
	-- ~22,000 items (~9 spots each), under MachineCapacity 55,000; an early all-cash bag deposits in parts.
	-- Cost 10 (user 2026-11-18, tutorial): a new player starts without a bag and buys the Pouch with the tokens of the
	-- first cash carried in the hands (LoopConfig.Hands); a returning player starts with it as before. Was 0.
	PocketPouch = { Cost = 27, Capacity = { 53, 78, 107 }, LevelCost = { 155, 395 }, Tool = "Hand" },
	CashSatchel = { Cost = 32, Capacity = { 442, 580, 700 }, LevelCost = { 10, 20 }, Tool = "CashBucket" }, -- (A, 2026-11-24) was the Paddle's
	GymDuffel = { Cost = 710, Capacity = { 715, 880, 1040 }, LevelCost = { 219, 422 }, Tool = "LuckyDie" },
	HeistBackpack = { Cost = 3190, Capacity = { 1100, 1560, 2200 }, LevelCost = { 945, 1890 }, Tool = "BillRake" },
	MoneySack = { Cost = 12300, Capacity = { 2470, 3510, 4550 }, LevelCost = { 3720, 7460 }, Tool = "BandMagnet" }, -- (A, 2026-11-24) was the Bill Vacuum's
	ArmoredCase = { Cost = 34500, Capacity = { 4940, 8000, 12600 }, LevelCost = { 10400, 20900 }, Tool = "IndustrialVacuum" }, -- (A, 2026-12-13) was the Magnet's
	VaultTrunk = { Cost = 88600, Capacity = { 20000, 50000, 120000 }, LevelCost = { 26600, 54300 }, Tool = "DominoChip" }, -- (A, 2026-12-13) was the Vacuum's
	-- Black Market (Agent B, 2026-11-20): after the Vault Trunk. It starts as big as a maxed Trunk (never a step down) and
	-- its levels reach +30% (29,120 since the mountain x2, under MachineCapacity 40,000); 20% of the Chip's price, levels 0.3x / 0.6x.
	RoyalVault = { Cost = 194000, Capacity = { 120000, 160000, 200000 }, LevelCost = { 58800, 116000 }, Tool = "JackpotGauntlet" },
}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no more bags. A tool's Price also holds the price
-- of the bag it went with (Tool above), so the whole ladder costs what it did; the bag's capacity and level costs become
-- the tool's CAPACITY upgrade (Shared/Tools/ToolConfig, the Hand's in LoopConfig). The Cash Satchel's 32 is dropped so
-- the tutorial's Bucket stays at 150 (the Pouch was given with it). UpgradePrice keeps the tool's own price: its upgrade
-- ladders are sized from it. Off (live today): nothing changes.
do
	local flags = script.Parent:WaitForChild("ReleaseFlags", 10)
	if flags and flags:IsA("ModuleScript") and (require(flags) :: any).RackV2 == true then
		for _, bag in Economy.Bags do
			local t = Economy.Tools[bag.Tool]
			if t and t.Price > 0 and bag.Cost > 100 then
				t.UpgradePrice = t.Price
				t.Price += bag.Cost
			end
		end
	end
end
-- v7: ~20% of their tool (levels 0.3x / 0.6x). v6: 58 / 1,300 / 2,700 / 4,900 / 11,000 / 22,000; v5: 80 / 780 / 1,700 /
-- 5,900 / 12,000 / 31,000

----------------------------------------------------------------------------------------------------
-- General upgrades: the cost of levels 2..n (values stay in LoopConfig). Two close steps, then a jump (user 2026-11-15).
----------------------------------------------------------------------------------------------------
-- Economy v6: levels 2-3 in the first 15 min (user: "affordable early, maybe the first two"), the rest spread through the
-- grind so no General waits much over 20 min. v5: 360/450/1600/2000/23000; 360/450/2000/2500/7400/9200/72000/90000;
-- 220/280/1600/2000/13000/16000/72000/90000/690000/860000.
-- v7: cheap mid levels; the late levels cost at least the Industrial Vacuum (bought after it, with packs of 100). v6:
-- 170/220/4200/5200/53000; 240/300/4200/5200/20000/25000/36000/44000; 130/160/2400/3000/12000/15000/53000/66000/110000/130000.
Economy.General = {
	WalkSpeed = { 690, 850, 9900, 12400, 550000 },
	TokenBonus = { 725, 925, 9900, 12400, 58800, 72500, 550000, 613000 },
	-- (A, 2026-11-25, record A-2026-11-25-furnace-rework; user approved) HOT MACHINES has 7 levels, +50-60% each, bought at the
	-- burn machine (tools/balance/zA_furnace.py: same match length, no softlock). Was 475, 613, 5880, 7250, 41300, 51300,
	-- 550000, 613000, 688000, 750000 (11 levels).
	-- (A, 2026-12-13, record A-2026-12-13-furnace-best-buy; user: "bilancia il prezzo degli upgrade fornace vedendo come e
	-- messa l economia del gioco al momento", then "io li abbasserei un verso la fine") one level fits each tool gap, at
	-- <= half the next tool (Advisor.FurnaceDue: HOT MACHINES is in the BEST BUY again). tools/balance/zA_furnace_price.py
	-- (today's economy, the half-the-next-tool rule): solo 55.1 min (56.0 before), crews 34.6 / 27.5 / 26.0, levels at
	-- 5.9 / 9.7 / 19.2 / 28.2 / 43.0 / 51.5 min solo, no softlock (ESTIMATES). Was 700, 7500, 55000, 260000, 480000, 720000.
	BurnSpeed = { 700, 5500, 22000, 160000, 380000, 580000 },
	-- (A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades; user: "damage multiplier che arriva fino al doppio e discount
	-- che arriva -30%", small steps, stepped prices like TOKEN BONUS) DAMAGE BOOST x1.25 .. x2: the two cheap steps after
	-- the Baseball Bat (2,630), the jump with the Card Fan (58,800). DISCOUNT -5% .. -30%: TOKEN BONUS' first four prices,
	-- -25% at its sixth, -30% at its last (a late buy). Not run through the balance sims.
	DamageMult = { 2600, 3300, 58800, 72500 },
	Discount = { 725, 925, 9900, 12400, 72500, 613000 },
}
-- the crew stage of each level's price (see CrewStage)
Economy.GeneralStage = {
	WalkSpeed = { "early", "early", "mid", "mid", "late" },
	TokenBonus = { "early", "early", "mid", "mid", "mid", "mid", "late", "late" },
	BurnSpeed = { "early", "mid", "mid", "late", "late", "late" }, -- (A, 2026-11-25) 7 levels; was early x2, mid x4, late x4
	DamageMult = { "early", "early", "mid", "mid" }, -- (A, 2026-11-26)
	Discount = { "early", "early", "mid", "mid", "mid", "late" }, -- (A, 2026-11-26)
} :: { [string]: { string } }

----------------------------------------------------------------------------------------------------
-- Furnace: burn time of a deposit (MachineSystem; DepositFx predicts with the same function)
----------------------------------------------------------------------------------------------------
-- A deposit of n items burns in (Base + PerSqrt x sqrt(n)) x sqrt(MaxRate) / HOT MACHINES x seconds. User 2026-11-17: the
-- furnace is slower at the start so that HOT MACHINES matters, and maxed (x MaxRate) it burns as before. Before (B,
-- 2026-11-15): (Base + PerSqrt x sqrt(n)) / sqrt(x), only 1.7 times faster at the top. Now 200 items take 35 s at x1 and
-- 11.6 s at x3 (were 20 s and 11.6 s).
-- Mountain x2 (2026-11-21): PerSqrt / sqrt(2) (was 1.25), so a deposit of 2n items burns as long as n did before.
-- (A, 2026-11-25, record A-2026-11-25-furnace-rework; user: "nerfare potentemente la stufa ... all'inizio piu debole, alla
-- fine piu forte", then "un po' piu lenta all'inizio e un po' piu veloce alla fine") Scale replaces sqrt(MaxRate) (sqrt 3 =
-- 1.732): HOT MACHINES x1 burns at 0.4x the old x1, the top (x12) at 1.6x the old top (x3). A full bag of 340 items: 71 s at
-- x1 .. 5.9 s at x12 (were 28 s / 9.5 s); 7,700 items: 298 s .. 25 s (were 119 s / 40 s).
Economy.Burn = { Base = 2.5, PerSqrt = 0.755, Scale = 4.3301 }

function Economy.BurnSeconds(items: number, rate: number): number
	local b = Economy.Burn
	return (b.Base + b.PerSqrt * math.sqrt(math.max(1, items))) * b.Scale / math.max(0.1, rate)
end

----------------------------------------------------------------------------------------------------
-- Weapons (tokens, solo)
----------------------------------------------------------------------------------------------------
Economy.Weapons = {
	BaseballBat = 2630,
	CardFan = 58800,
	CasinoPistol = 300000,
	RoyalFlush = 450000, -- Black Market (Agent B, 2026-11-20): after the Casino Pistol, 1.5x its price (the approved ratio)
}
Economy.WeaponStage = { BaseballBat = "early", CardFan = "mid", CasinoPistol = "late", RoyalFlush = "late" } :: { [string]: string }

----------------------------------------------------------------------------------------------------
-- Crew stages (Economy v6): a price costs base x PriceFactor ^ CrewWeight[stage]. The stage is the money that pays for
-- the item: early = while tools of lift 1 are at work, mid = lift 5 / 25, late = the packs of 100.
----------------------------------------------------------------------------------------------------
-- v7 (council): 0.1 / 0.05 / 0.3 (v6: 0.15 / 0.15 / 1), so a crew's last tool is ~2.3-2.5x the one before it, not ~23x
Economy.CrewWeight = { early = 0.1, mid = 0.05, late = 0.3 } :: { [string]: number }

function Economy.StageOfLift(lift: number): string
	return if lift <= 1 then "early" elseif lift <= 25 then "mid" else "late"
end

local toolByNumber: { [number]: string } = {}
for id, t in Economy.Tools do
	toolByNumber[t.Number] = id
end

-- a tool's own price is paid with the money of the tool before it
function Economy.ToolPriceStage(toolId: string): string
	local t = Economy.Tools[toolId]
	local prev = t and toolByNumber[t.Number - 1]
	return if prev then (Economy.Tools[prev].Stage or Economy.StageOfLift(Economy.Tools[prev].Lift)) else "early"
end

-- a tool's upgrade levels (and the bag sized for it) are paid with that tool's money
function Economy.ToolStage(toolId: string): string
	local t = Economy.Tools[toolId]
	return if t then (t.Stage or Economy.StageOfLift(t.Lift)) else "late"
end

----------------------------------------------------------------------------------------------------
-- Crew prices: every price field registered with Track holds base x PriceFactor, now and whenever the factor changes
-- (server and clients alike), so the code that reads def.Cost needs no change.
----------------------------------------------------------------------------------------------------
type Entry = { T: { [any]: any }, K: any, Base: number, W: number }
local tracked: { Entry } = {}
local seen: { [any]: { [any]: boolean } } = {}
local listeners: { (number) -> () } = {}
local applied = Economy.PriceFactor()
local appliedDifficulty = Economy.DifficultyPrice() -- (B, 2026-11-20)

-- stage: the crew stage of this price ("early" / "mid" / "late"). Without it, a table with an Id gets its tool's or
-- weapon's stage (ToolConfig and WeaponConfig track def.Cost); anything else is "late" (the full factor).
function Economy.Track(t: { [any]: any }, k: any, stage: string?)
	local base = t[k]
	if typeof(base) ~= "number" then
		return
	end
	if not stage then
		local id = t.Id
		if typeof(id) == "string" and Economy.Tools[id] then
			stage = Economy.ToolPriceStage(id)
		elseif typeof(id) == "string" and Economy.WeaponStage[id] then
			stage = Economy.WeaponStage[id]
		end
	end
	local w = Economy.CrewWeight[stage or "late"] or 1
	local keys = seen[t]
	if not keys then
		keys = {}
		seen[t] = keys
	end
	if keys[k] then
		return
	end
	keys[k] = true
	table.insert(tracked, { T = t, K = k, Base = base, W = w })
	if applied ~= 1 or appliedDifficulty ~= 1 then
		t[k] = Economy.Price(base, applied, w)
	end
end

-- the solo price of a tracked field (for texts that show both)
function Economy.BaseOf(t: { [any]: any }, k: any): number?
	for _, e in tracked do
		if e.T == t and e.K == k then
			return e.Base
		end
	end
	return nil
end

-- fn(factor) after every change of the crew prices
function Economy.OnPrices(fn: (number) -> ())
	table.insert(listeners, fn)
end

-- the crew factor or the difficulty changed (B, 2026-11-20: the difficulty too)
local function reprice()
	local f, d = Economy.PriceFactor(), Economy.DifficultyPrice()
	if f == applied and d == appliedDifficulty then
		return
	end
	applied, appliedDifficulty = f, d
	for _, e in tracked do
		e.T[e.K] = Economy.Price(e.Base, f, e.W)
	end
	for _, fn in listeners do
		task.spawn(fn, f)
	end
end
ReplicatedStorage:GetAttributeChangedSignal("PriceFactor"):Connect(reprice)
ReplicatedStorage:GetAttributeChangedSignal("DifficultyPrice"):Connect(reprice)

-- big numbers for labels: 12,500 / 1.25M
function Economy.Format(n: number): string
	n = math.floor(n + 0.5)
	if n >= 10_000_000 then
		return string.format("%.1fM", n / 1e6)
	elseif n >= 1_000_000 then
		return string.format("%.2fM", n / 1e6)
	end
	local s = tostring(n)
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

return Economy
