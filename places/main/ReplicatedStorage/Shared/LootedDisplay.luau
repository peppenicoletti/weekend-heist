--!strict
-- LootedDisplay (Agent A, 2026-12-03, record A-2026-12-03-four-adjustments; user: "make looted percentage tricked so
-- some progress seems more and other seems less (make it a bit mr beast loading bar style progression, but not so
-- much)"; curve B chosen on the chart `weekend-heist/tools/mockups/2026-12-03/looted_curve.png`).
-- DISPLAY ONLY. The real share (LoopState: 1 - VaultSpots / TotalSpots) still drives the win, the quests, the music and
-- the save; only the number players read goes through here.
--   LootedDisplay.Percent(real)  real share 0..1 -> whole percent shown (the curve below), 100 only when
--                                real >= 1 (the vault is really empty), never 100 before.
-- Why: the real share is back-loaded (econ_v6_sim: about 2% at a quarter of a solo heist, 9% at half, 30% at three
-- quarters), so the old number sat under 10% for half the match. With real ^ 0.4: about 20% / 36% / 61%, then a quick
-- finish. The HUD keeps the highest value shown this heist, so the number never goes back.
-- (A, 2026-12-04, record A-2026-12-04-looted-slower; user: "puoi rendere la looted un po piu lenta, diciamo che l inizio
-- veloce si deve notare di piu quando si comprano i primi tool"; option B on `tools/mockups/2026-12-04/looted_slower.png`)
-- shifted curve: shown = floor(100 * ((real + SHIFT) ^ EXPONENT - SHIFT ^ EXPONENT) / ((1 + SHIFT) ^ EXPONENT - SHIFT ^ EXPONENT)),
-- at least 1 once anything is looted. The shift flattens the Hand phase (real ^ 0.4 raced there: 0.1% real showed 6%),
-- so the number sits near 1% by hand and starts climbing with the CASH BUCKET. Sim, solo, shown at each tool buy
-- (was): LUCKY DIE 10 (17), BAND MAGNET 32 (38), IND. VACUUM 46 (51), DOMINO CHIP 74 (76); the end burst stays.

local LootedDisplay = {}

LootedDisplay.EXPONENT = 0.4
LootedDisplay.SHIFT = 0.002

function LootedDisplay.Percent(real: number): number
	if real ~= real or real <= 0 then
		return 0
	end
	if real >= 1 then
		return 100
	end
	local e, c = LootedDisplay.EXPONENT, LootedDisplay.SHIFT
	local base = c ^ e
	return math.clamp(math.floor(100 * ((real + c) ^ e - base) / ((1 + c) ^ e - base)), 1, 99)
end

return LootedDisplay
