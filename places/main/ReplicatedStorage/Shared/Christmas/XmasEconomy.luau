--!strict
-- XmasEconomy: every number of the Christmas modes (master plan section 4.2 contract 5: code reads numbers only from here).
-- Skeleton by Agent B (2026-12-17, record B-2026-12-17-xmas-m1-foundations). Numbers by Agent A from 2026-12-19 (record
-- A-2026-12-17-xu16-xmas-economy; sheet weekend-heist/tools/balance/out/xmas/v3/economy_final.md), in the shape of B's
-- contract (record B-2026-12-18-xmas-contracts, Q5). Every value is the user's decision (2026-12-18 and 2026-12-19).
--
-- CASINO SAFETY: the live casino requires this module with Update 1 off (Main, DifficultySystem, RackViewer). For a mode that
-- is not in Modes (the casino): PriceFactor = 1, VaultScale = 1, Bands = Economy.Bands, TopLift = 100, Seconds = nil, and
-- Reward / BurnPay / RunCap = 0. Keep it that way, and keep this module free of side effects at require time.
--
-- Paid random items: CrateOdds (B) rolls AND builds the shown odds from Crates below, so display and roll share one table.
-- The UI shows only the server's odds. Any change to Crates, Packs or Dates is a policy change: bump OddsRevision, log the
-- change with its date (record A-2026-12-17-xu16-xmas-economy) and announce it.

local Economy = require(script.Parent.Parent:WaitForChild("Economy")) :: any

local XmasEconomy = {}

-- the user's approval of every number below (economy 2026-12-18; helper cap, cut hours and fixed prices 2026-12-19)
XmasEconomy.Approved = true
XmasEconomy.OddsRevision = "2026-12-19"

-- K: the canes a burn pays per $1,000 burned, shared equally by the crew (user 2026-12-18; re-tune after the first real Play)
local BLITZ_CANES_PER_1000 = 7

-- per mode (the shape A asked for, record A-2026-12-17-xmas-master-plan requests 9-10; B's contract Q5)
XmasEconomy.Modes = {
	Blitz = {
		Seconds = 720, -- the Blitz timer: 12 minutes (user 2026-12-18)
		PriceFactor = 0.18, -- every tracked token price x this (A sim window 0.16-0.20; user 2026-12-18)
		VaultScale = 1, -- the full normal mountain (user 2026-12-18)
		-- (user 2026-12-18, A's XU-16 record; B, XU-31) no packs of 100 in the Blitz mountain: in every depth band the
		-- Pack100 share goes to Pack25 (1:1 pieces; every other kind and band share unchanged). See XmasEconomy.Bands.
		Fold = { Pack100 = "Pack25" },
		CanesPerThousand = BLITZ_CANES_PER_1000, -- the per-burn pay (BurnPay)
		RunCap = 6000, -- the most canes one player can earn in one Blitz (an anti-exploit net; the sim's best run is about 3,000)
		StartTokensFrom = "CashBucket", -- start tokens = this item's live token price for the crew (user 2026-12-18)
	},
	Challenge = {
		PriceFactor = 1, -- the casino ladder prices (assumed: B's skeleton value, not a separate user decision)
		VaultScale = 1, -- assumed: the casino mountain (not a separate user decision)
		-- a ticket holder's pay by the match outcome (user 2026-12-18)
		Beaten = 20000, -- the boss was beaten
		Wipe = 13600, -- the crew wiped while the boss fight was running
		NotReached = 0, -- wiped, quit or timed out before the boss
		-- the Christmas tool drop, rolled only when the boss is beaten (user 2026-12-18): 5% per boss kill; the ToolPity-th
		-- boss kill without the tool drops it. The counter counts boss kills only, resets on the tool and is not shared with
		-- the crate counters.
		ToolDrop = 0.05,
		ToolPity = 10,
		-- a helper (a crewmate without a ticket) earns by the Blitz per-burn rule, capped (user 2026-12-19); no drops.
		-- K is the Blitz K (assumed: the user decided the rule and the cap, not a separate helper K); re-tune after Play.
		-- RunCap("Challenge") returns HelperCap: it applies to helpers only, never to ticket holders.
		CanesPerThousand = BLITZ_CANES_PER_1000,
		HelperCap = 3000,
	},
} :: { [string]: { [string]: any } }

local function modeOf(modeId: string): { [string]: any }?
	return XmasEconomy.Modes[modeId]
end

-- the mode's factor on every tracked token price (DifficultySystem.Lock: DifficultyPrice = difficulty x this); 1 = the casino
function XmasEconomy.PriceFactor(modeId: string): number
	local m = modeOf(modeId)
	return if m and m.PriceFactor then m.PriceFactor else 1
end

function XmasEconomy.VaultScale(modeId: string): number
	local m = modeOf(modeId)
	return if m and m.VaultScale then m.VaultScale else 1
end

-- (B, 2026-12-18, XU-31, record B-2026-12-18-xu31-blitz-pile-mix) the mountain's depth bands in a mode: Shared/Economy's
-- Bands with the mode's Fold applied (each `from = to` moves that kind's share to `to`). Built once per mode from the live
-- Economy.Bands, so a later change there carries over; the same table on every call (Main compares it with the mountain's).
local bandsCache: { [string]: { any } } = {}
function XmasEconomy.Bands(modeId: string): { any }
	local m = modeOf(modeId)
	local fold = if m then m.Fold else nil
	if typeof(fold) ~= "table" or next(fold) == nil then
		return Economy.Bands
	end
	local cached = bandsCache[modeId]
	if cached then
		return cached
	end
	local out = table.create(#Economy.Bands)
	for i, band in Economy.Bands do
		local mix = table.clone(band.Mix)
		for from, to in fold do
			local share = mix[from]
			if share then
				mix[from] = nil
				mix[to] = (mix[to] or 0) + share
			end
		end
		out[i] = table.freeze({ Share = band.Share, Mix = table.freeze(mix) })
	end
	table.freeze(out)
	bandsCache[modeId] = out
	return out
end

-- (B, 2026-12-18, XU-31) the highest Lift any piece of the mode's mountain needs (Economy.Kinds[kind].Lift over the kinds
-- with a share > 0 in XmasEconomy.Bands(mode)): 25 in the Blitz, 100 in the casino. A tool lifting more than this takes
-- nothing more there, so mode-aware tool texts and values (the rack's LIFTS line, the Advisor) can use min(tool Lift, this).
function XmasEconomy.TopLift(modeId: string): number
	local top = 1
	for _, band in XmasEconomy.Bands(modeId) do
		for kind, share in band.Mix do
			local k = Economy.Kinds[kind]
			if k and share > 0 and k.Lift > top then
				top = k.Lift
			end
		end
	end
	return top
end

-- the collection's length (s) in a timed mode, nil = no timer
function XmasEconomy.Seconds(modeId: string): number?
	local m = modeOf(modeId)
	return if m then m.Seconds else nil
end

-- the most canes one player can earn from burns in one match of the mode: the Blitz cap, or the Challenge helper cap
-- (ticket holders in the Challenge are paid by outcome, Modes.Challenge.Beaten / Wipe / NotReached). 0 = no burn pay.
function XmasEconomy.RunCap(modeId: string): number
	local m = modeOf(modeId)
	if not m then
		return 0
	end
	local cap = m.RunCap or m.HelperCap
	return if typeof(cap) == "number" then cap else 0
end

-- (B's per-burn runtime) the canes ONE crew member earns from ONE burn event: K x the dollars the crew burned in that event
-- (raw, no paid multiplier) / 1000 / the crew size. Fractional on purpose: keep a running total per player, award
-- floor(running total) - already awarded, and stop at RunCap(mode). 0 for the casino and for bad input.
function XmasEconomy.BurnPay(modeId: string, burned: number, crew: number): number
	local m = modeOf(modeId)
	local k = if m then m.CanesPerThousand else nil
	if typeof(k) ~= "number" or typeof(burned) ~= "number" or burned ~= burned or burned <= 0 or burned == math.huge then
		return 0
	end
	local size = if typeof(crew) == "number" and crew >= 1 and crew < math.huge then math.floor(crew) else 1
	return k * burned / 1000 / size
end

-- one player's burn canes for a whole match, as one end-of-match amount (Systems/XmasMatch -> XmasRewards), capped by
-- RunCap. stats: Carried = the dollars this player moved into the machines (CrewStats, raw), Total = the mountain's money
-- (unused now), Crew = 1..4, CrewBurned = the dollars the whole crew burned (optional).
--   * With CrewBurned: K x CrewBurned / 1000 / Crew, the same for every member. This is the decided rule summed over the
--     match (each burn pays every member an equal share).
--   * Without it: K x Carried / 1000. The crew total is the same, but it is split by what each member carried. Use it only
--     until B's per-burn runtime (BurnPay) replaces this end-of-match call.
-- 0 = nothing (the casino, or nothing burned).
function XmasEconomy.Reward(
	modeId: string,
	stats: { Carried: number, Total: number, Crew: number, CrewBurned: number? }
): number
	local m = modeOf(modeId)
	local k = if m then m.CanesPerThousand else nil
	if typeof(k) ~= "number" then
		return 0
	end
	local raw = 0
	local crewBurned = stats.CrewBurned
	if typeof(crewBurned) == "number" and crewBurned > 0 and crewBurned < math.huge then
		raw = XmasEconomy.BurnPay(modeId, crewBurned, stats.Crew)
	elseif typeof(stats.Carried) == "number" and stats.Carried > 0 and stats.Carried < math.huge then
		raw = XmasEconomy.BurnPay(modeId, stats.Carried, 1)
	end
	return math.min(math.floor(raw), XmasEconomy.RunCap(modeId))
end

local function freeze(t: any): any
	for _, v in t do
		if type(v) == "table" and not table.isfrozen(v) then
			freeze(v)
		end
	end
	return table.freeze(t)
end

-- CRATES (B's contract Q5; user 2026-12-18 and 2026-12-19). Weights are whole numbers out of WeightTotal; inside a pool every
-- item is equally likely (the items are in Shared/Skins/SkinConfig, B). Pity (CrateOdds, B): the EpicPity-th open without an
-- exclusiveEpic, class or tool is one of EpicPools by their weights, never the tool; the ToolPity-th open without the tool is
-- the tool, and that overrides epic pity. Both counters are saved, never reset on rejoin. Owned items stay in the table: a
-- duplicate refunds Refund canes (gems never duplicate). FixedPrice = the fixed shop for players whose paid random items are
-- restricted (no crates, no packs for them); each one is at least the crate path's expected cost for that single item.
XmasEconomy.Crates = freeze({
	xmas_crate = {
		Name = "CHRISTMAS CRATE",
		Price = 750,
		WeightTotal = 10000,
		EpicPity = 12,
		ToolPity = 200,
		EpicPools = { "exclusiveEpic", "class" },
		ToolPool = "tool",
		Pools = { -- display order
			{ Id = "toolCommon", Name = "TOOL SKINS", Rarity = "common", Weight = 4080, Refund = 60, Tab = "tool", FixedPrice = 16000 },
			{ Id = "weaponSkin", Name = "WEAPON SKINS", Rarity = "rare", Weight = 2500, Refund = 60, Tab = "weapon", FixedPrice = 26000 },
			{ Id = "gems", Name = "GEMS", Rarity = "common", Weight = 1800, Refund = 0, Tab = "gems", Gems = 20 },
			{ Id = "toolRare", Name = "RARE TOOLS", Rarity = "rare", Weight = 1000, Refund = 160, Tab = "tool", FixedPrice = 48000 },
			{ Id = "exclusiveEpic", Name = "EPIC EXCLUSIVE", Rarity = "epic", Weight = 450, Refund = 310, Tab = "tool", FixedPrice = 35000 },
			{ Id = "class", Name = "CLASS", Rarity = "legendary", Weight = 120, Refund = 310, Tab = "class", FixedPrice = 65500 },
			{ Id = "tool", Name = "XMAS TOOL", Rarity = "legendary", Weight = 50, Refund = 620, Tab = "tool", FixedPrice = 97500 },
		},
	},
})

-- Robux cane packs (user 2026-12-18): 25 R$ = 1 crate = 750 canes (30 canes per R$), plus the bonus, rounded to the nearest 10.
-- Robux is for display only: the real price is the developer product's (RobuxShopConfig). Canes = what is granted AND shown.
XmasEconomy.Packs = freeze({
	{ Key = "CanePack1", Robux = 25, Canes = 750, BonusPct = 0 },
	{ Key = "CanePack2", Robux = 49, Canes = 1500, BonusPct = 2 },
	{ Key = "CanePack3", Robux = 99, Canes = 3270, BonusPct = 10 },
	{ Key = "CanePack4", Robux = 199, Canes = 7160, BonusPct = 20 },
	{ Key = "CanePack5", Robux = 499, Canes = 19460, BonusPct = 30 },
})

-- (user: days 2026-12-18, hour 2026-12-19 = 23:00 Italy, 22:00 UTC in January) packs stop selling at PacksEnd; crates stay
-- open for spending only until CratesEnd; then earned canes convert to gems (EarnedToGems). Purchased canes never expire
-- and never convert. Unix seconds, UTC.
XmasEconomy.Dates = freeze({
	PacksEnd = 1799272800, -- 2027-01-06 22:00 UTC
	CratesEnd = 1799877600, -- 2027-01-13 22:00 UTC
})

-- at CratesEnd: gems = floor(earned canes / CanesPerGem); purchased canes are untouched (user 2026-12-18)
XmasEconomy.EarnedToGems = freeze({ CanesPerGem = 100 })

return XmasEconomy
