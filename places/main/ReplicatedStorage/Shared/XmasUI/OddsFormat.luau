--!strict
-- OddsFormat: pure text helpers for the Christmas crate UI (no state, no Roblox calls).
--
-- percent()  the paid-random-item odds formatter (economy_final.md g8, vault "Regional Compliance - Paid
--            Random Items and Country Rules"): p >= 1 -> 4 decimals; below 1% -> the first non-zero digit plus
--            4 more decimals; zero -> 0.0000%. A non-zero chance is never shown as 0.
-- number()   thousands separators ("19,460").
-- crates...  crates per pack, rounded DOWN to 1 decimal with integer maths (floor(canes * 10 / price) / 10).
-- bonusLabel "+2%" (empty for 0).
-- packCanes  the pack rule from economy_final.md section d, used by tests to prove the pack table.
--
-- Odds-window text builders (A3 from Agent B, 2026-12-18; moved here out of XmasUiMock so the real provider calls the same code).
-- All of them are pure functions of NUMBERS: B's OddsInfo shape { state 'A'|'B'|'C', epicIn, toolIn, epicPity, toolPity,
-- pools = { { id, name, rarity, percent, refund, count } } } plus the player's counters crateSinceEpic / crateSinceTool where a
-- line quotes them. Nothing here rolls or computes a chance; percent() only formats the numbers the server sent.
--   disclaimer()                              the rounding note
--   epicTitle(epicIn) / toolTitle(toolIn)     the two pity card titles ("EPIC OR BETTER GUARANTEED IN 12 OPENS")
--   epicText(state, epicPity, sinceEpic)      the epic rule line (state B adds "You are at N.")
--   toolText(state, toolPity, sinceTool)      the tool rule line (state C adds "You are at N.")
--   pityLine(info, sinceEpic, sinceTool)      the one-line summary under the odds
--   refundLine(pools)                         "If you already own an item you get 60-620 Candy Canes back ..."
--   rowText(percent) / poolText(percent)      the percentage text of an item row / pool header (= percent())
--   oneItemLine()                             "One crate = one item."
--   gemsLine(gemsPerHit)                      "Gems: 20 per open." (empty when the number is missing)
--   easyLine(info)                            the kid line: "Easy version: a special item is guaranteed within N more opens."
--                                             (N = the smaller of info.epicIn / info.toolIn; "on your next open" at 1)
--   sourceLine()                              the promise line, true only while the server rolls from the odds it sends
--   describe(info, sinceEpic, sinceTool)      fills info.epicTitle, epicText, toolTitle, toolText, pityLine, refundLine, disclaimer,
--                                             oneItemLine, gemsLine (from info.gemsPerHit, optional), easyLine, sourceLine and
--                                             pools[i].text from the numbers; returns info
--   decorate(rows, info, sinceEpic, sinceTool) describe() plus rows[i].text; returns rows, info
--
-- Written by Agent A (XU-18/19). Final once the owner approves the numbers; nothing here is provisional.

local OddsFormat = {}

-- p is a percentage (0..100). Returns e.g. "5.1000%", "0.60000%", "0.0000%".
function OddsFormat.percent(p: number): string
	if p ~= p or p <= 0 then
		return "0.0000%"
	end
	if p >= 1 then
		return string.format("%.4f%%", p)
	end
	local d = 1
	while d < 12 and p < 1 / 10 ^ d do
		d += 1
	end
	return string.format("%." .. tostring(d + 4) .. "f%%", p)
end

-- Whole number with thousands separators; rounds to the nearest integer.
function OddsFormat.number(n: number): string
	local neg = n < 0
	local s = string.format("%d", math.floor(math.abs(n) + 0.5))
	local rev = string.reverse(s)
	local grouped = string.gsub(rev, "(%d%d%d)", "%1,")
	local out = string.reverse(grouped)
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return (neg and "-" or "") .. out
end

-- Tenths of a crate in `canes`, rounded down: 3270 canes at 750 -> 43 (4.3 crates).
function OddsFormat.cratesTenths(canes: number, cratePrice: number): number
	return (math.floor(canes) * 10) // cratePrice
end

-- Crates as a number, 1 decimal, rounded down (4.3).
function OddsFormat.crates(canes: number, cratePrice: number): number
	return OddsFormat.cratesTenths(canes, cratePrice) / 10
end

-- "2", "4.3" (no trailing .0).
function OddsFormat.cratesText(canes: number, cratePrice: number): string
	local t = OddsFormat.cratesTenths(canes, cratePrice)
	if t % 10 == 0 then
		return tostring(t // 10)
	end
	return string.format("%d.%d", t // 10, t % 10)
end

-- "= 1 CRATE", "= 2 CRATES", "= 4.3 CRATES".
function OddsFormat.cratesLabel(canes: number, cratePrice: number): string
	local txt = OddsFormat.cratesText(canes, cratePrice)
	return "= " .. txt .. (txt == "1" and " CRATE" or " CRATES")
end

-- "+10%" or "" when there is no bonus.
function OddsFormat.bonusLabel(bonusPct: number): string
	if bonusPct > 0 then
		return "+" .. tostring(bonusPct) .. "%"
	end
	return ""
end

-- Canes granted by a pack: robux / 25 * 750 * (1 + bonus), rounded to the nearest 10 (half up).
-- 25 R$ = one crate. Integer maths so the half-up rounding is exact.
function OddsFormat.packCanes(robux: number, bonusPct: number, cratePrice: number): number
	-- exact = robux * cratePrice * (100 + bonusPct) / (25 * 100); round to 10 -> divide by 10 first
	local num = robux * cratePrice * (100 + bonusPct)
	local den = 25 * 100 * 10
	local tens = (num * 2 + den) // (den * 2) -- round half up
	return tens * 10
end

-- "12th", "200th", "21st".
function OddsFormat.ordinal(n: number): string
	local last2 = n % 100
	local last = n % 10
	local suffix = "th"
	if last2 < 11 or last2 > 13 then
		if last == 1 then
			suffix = "st"
		elseif last == 2 then
			suffix = "nd"
		elseif last == 3 then
			suffix = "rd"
		end
	end
	return string.format("%d%s", n, suffix)
end

------------------------------------------------------------------ odds-window text builders (pure functions of numbers)
function OddsFormat.disclaimer(): string
	return "Displayed probabilities are rounded and may not total 100%."
end

function OddsFormat.epicTitle(epicIn: number): string
	if epicIn <= 1 then
		return "NEXT OPEN: EPIC OR BETTER IS GUARANTEED"
	end
	return string.format("EPIC OR BETTER GUARANTEED IN %d OPENS", epicIn)
end

function OddsFormat.toolTitle(toolIn: number): string
	if toolIn <= 1 then
		return "NEXT OPEN: CHRISTMAS TOOL IS GUARANTEED"
	end
	return string.format("CHRISTMAS TOOL GUARANTEED IN %d OPENS", toolIn)
end

local function epicRule(epicPity: number): string
	return string.format("Guaranteed Exclusive Epic or Class on the %s open without an Epic or better.", OddsFormat.ordinal(epicPity))
end

function OddsFormat.epicText(state: string, epicPity: number, sinceEpic: number): string
	if state == "B" then
		return epicRule(epicPity) .. string.format(" You are at %d.", sinceEpic)
	end
	return epicRule(epicPity)
end

function OddsFormat.toolText(state: string, toolPity: number, sinceTool: number): string
	if state == "C" then
		return string.format("Guaranteed Christmas tool on the %s open without it. You are at %d.", OddsFormat.ordinal(toolPity), sinceTool)
	end
	return string.format("The %s open without it is the Christmas Tool.", OddsFormat.ordinal(toolPity))
end

function OddsFormat.pityLine(info: { [string]: any }, sinceEpic: number, sinceTool: number): string
	if info.state == "C" then
		return OddsFormat.toolText("C", info.toolPity, sinceTool)
	elseif info.state == "B" then
		return OddsFormat.epicText("B", info.epicPity, sinceEpic)
	end
	return string.format("Epic or better guaranteed in %d %s. Christmas tool guaranteed in %d %s.",
		info.epicIn, info.epicIn == 1 and "open" or "opens", info.toolIn, info.toolIn == 1 and "open" or "opens")
end

function OddsFormat.refundLine(pools: { { [string]: any } }): string
	local lo, hi = math.huge, 0
	for _, p in ipairs(pools) do
		if p.refund > 0 then
			lo = math.min(lo, p.refund)
			hi = math.max(hi, p.refund)
		end
	end
	if lo == math.huge then
		lo = 0
	end
	return string.format("If you already own an item you get %s-%s Candy Canes back (shown per group).", OddsFormat.number(lo), OddsFormat.number(hi))
end

function OddsFormat.oneItemLine(): string
	return "One crate = one item."
end

function OddsFormat.gemsLine(gemsPerHit: number?): string
	if type(gemsPerHit) ~= "number" or gemsPerHit <= 0 then
		return ""
	end
	return string.format("Gems: %s per open.", OddsFormat.number(gemsPerHit))
end

function OddsFormat.easyLine(info: { [string]: any }): string
	local n = math.min(info.epicIn or math.huge, info.toolIn or math.huge)
	if n == math.huge then
		return ""
	end
	if n <= 1 then
		return "Easy version: a special item is guaranteed on your next open."
	end
	return string.format("Easy version: a special item is guaranteed within %d more opens.", n)
end

function OddsFormat.sourceLine(): string
	return "Odds come from the same table the game rolls and change only with an update."
end

function OddsFormat.rowText(percent: number): string
	return OddsFormat.percent(percent)
end

function OddsFormat.poolText(percent: number): string
	return OddsFormat.percent(percent)
end

-- Fills the text fields of an OddsInfo (B's numeric shape) in place and returns it.
function OddsFormat.describe(info: { [string]: any }, sinceEpic: number, sinceTool: number): { [string]: any }
	info.epicTitle = OddsFormat.epicTitle(info.epicIn)
	info.toolTitle = OddsFormat.toolTitle(info.toolIn)
	info.epicText = OddsFormat.epicText(info.state, info.epicPity, sinceEpic)
	info.toolText = OddsFormat.toolText(info.state, info.toolPity, sinceTool)
	info.pityLine = OddsFormat.pityLine(info, sinceEpic, sinceTool)
	info.refundLine = OddsFormat.refundLine(info.pools)
	info.disclaimer = OddsFormat.disclaimer()
	info.oneItemLine = OddsFormat.oneItemLine()
	info.gemsLine = OddsFormat.gemsLine(info.gemsPerHit)
	info.easyLine = OddsFormat.easyLine(info)
	info.sourceLine = OddsFormat.sourceLine()
	for _, p in ipairs(info.pools) do
		p.text = OddsFormat.poolText(p.percent)
	end
	return info
end

function OddsFormat.decorate(rows: { { [string]: any } }, info: { [string]: any }, sinceEpic: number, sinceTool: number)
	OddsFormat.describe(info, sinceEpic, sinceTool)
	for _, r in ipairs(rows) do
		r.text = OddsFormat.rowText(r.percent)
	end
	return rows, info
end

return OddsFormat
