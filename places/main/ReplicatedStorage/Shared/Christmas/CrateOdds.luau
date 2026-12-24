--!strict
-- CrateOdds (Agent B, 2026-12-20, Christmas update XU-09, record B-2026-12-20-xmas-build; contracts
-- B-2026-12-18-xmas-contracts Q4): the CHRISTMAS CRATE's odds, pure and client-readable. The server rolls with Roll; the
-- odds the players see come from Odds, built from the SAME integer weights (Weights), as Shared/Classes/ClassConfig's
-- weightsAt. The numbers are Shared/Christmas/XmasEconomy's (A's), the items Shared/Skins/SkinConfig's.
--   * Stages from the stored counters (CrateSinceEpic, CrateSinceTool: crates opened since the last epic-or-better / the
--     last Christmas tool): "C" when sinceTool >= ToolPity - 1 (only the ToolPool); else "B" when sinceEpic >= EpicPity - 1
--     (only the EpicPools, at their own weights, never the tool); else "A" (every pool at its weight).
--   * After an open: the tool resets both counters; an EpicPool resets sinceEpic and adds 1 to sinceTool; anything else adds
--     1 to both. Inside a pool the item is uniform, so an item's percent = pool weight / sum of the weights x 100 / items:
--     exactly the roll's probability. Duplicates never re-roll and never change the odds.
--   * The gems pool is one row (key "gems", Gems per hit); it is never a duplicate.
--   * Valid(crateId) is checked at boot and before every open: a crate that fails is refused (BADCRATE).
--   * Saved pity: Xmas.Pity["<crate>_e"] / ["<crate>_t"] (PlayerData keeps up to 16 short keys); the Challenge's tool pity is
--     Xmas.Pity.challenge_t (ChallengeDrop).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local XmasEconomy = require(Shared:WaitForChild("Christmas"):WaitForChild("XmasEconomy")) :: any
local SkinConfig = require(Shared:WaitForChild("Skins"):WaitForChild("SkinConfig"))

export type Pity = { CrateSinceEpic: number, CrateSinceTool: number }
export type Item = { key: string, name: string }
export type OddsRow = { key: string, name: string, rarity: string, pool: string, poolName: string, percent: number, refund: number }
export type OddsPool = { id: string, name: string, rarity: string, percent: number, refund: number, count: number }
export type OddsInfo = {
	state: string, epicIn: number, toolIn: number, epicPity: number, toolPity: number, gemsPerHit: number?, pools: { OddsPool },
}

local CrateOdds = {}

local MAX_COUNT = 1e6
local ID_PATTERN = "^[%w_]+$"

local function count(v: any): number
	if type(v) ~= "number" or v ~= v or v < 0 then
		return 0
	end
	return math.min(math.floor(v), MAX_COUNT)
end

local function whole(v: any): boolean
	return type(v) == "number" and v == v and v == math.floor(v) and v > -math.huge and v < math.huge
end

local function crate(crateId: any): any?
	if type(crateId) ~= "string" or type(XmasEconomy.Crates) ~= "table" then
		return nil
	end
	return XmasEconomy.Crates[crateId]
end

function CrateOdds.Clean(p: any): Pity
	if type(p) ~= "table" then
		return { CrateSinceEpic = 0, CrateSinceTool = 0 }
	end
	return { CrateSinceEpic = count(p.CrateSinceEpic), CrateSinceTool = count(p.CrateSinceTool) }
end

-- the saved pity of a crate (Xmas.Pity), and the keys it is saved under
function CrateOdds.PityKeys(crateId: string): (string, string)
	return crateId .. "_e", crateId .. "_t"
end
function CrateOdds.FromSaved(saved: any, crateId: string): Pity
	local ke, kt = CrateOdds.PityKeys(crateId)
	local t = if type(saved) == "table" then saved else {}
	return { CrateSinceEpic = count(t[ke]), CrateSinceTool = count(t[kt]) }
end
function CrateOdds.ToSaved(saved: { [string]: number }, crateId: string, pity: Pity)
	local ke, kt = CrateOdds.PityKeys(crateId)
	saved[ke] = count(pity.CrateSinceEpic)
	saved[kt] = count(pity.CrateSinceTool)
end

-- the pool definition, or nil
function CrateOdds.Pool(crateId: string, poolId: string): any?
	local c = crate(crateId)
	if not c then
		return nil
	end
	for _, p in c.Pools do
		if p.Id == poolId then
			return p
		end
	end
	return nil
end

-- the items of a pool, in order: { key, name } (the gems pool: one "gems" row)
function CrateOdds.Items(crateId: string, poolId: string): { Item }
	local p = CrateOdds.Pool(crateId, poolId)
	if not p then
		return {}
	end
	if type(p.Gems) == "number" then
		return { { key = "gems", name = tostring(p.Gems) .. " GEMS" } }
	end
	local out: { Item } = {}
	for _, key in SkinConfig.ByPool[poolId] or {} do
		local it = SkinConfig.Items[key]
		if it and it.Pool == poolId then
			table.insert(out, { key = it.Key, name = it.Name })
		end
	end
	return out
end

function CrateOdds.Stage(crateId: string, pity: any): string
	local c = crate(crateId)
	if not c then
		return "A"
	end
	local st = CrateOdds.Clean(pity)
	if st.CrateSinceTool >= c.ToolPity - 1 then
		return "C"
	elseif st.CrateSinceEpic >= c.EpicPity - 1 then
		return "B"
	end
	return "A"
end

-- the integer weights the next roll uses, by pool id (every pool listed; 0 = cannot come out)
function CrateOdds.Weights(crateId: string, pity: any): { [string]: number }
	local c = crate(crateId)
	local w: { [string]: number } = {}
	if not c then
		return w
	end
	local stage = CrateOdds.Stage(crateId, pity)
	for _, p in c.Pools do
		local on = if stage == "C" then p.Id == c.ToolPool
			elseif stage == "B" then table.find(c.EpicPools, p.Id) ~= nil
			else true
		w[p.Id] = if on then p.Weight else 0
	end
	return w
end

-- one row per item (every pool, in display order; the percents sum to 100) and the pity info A's window reads
-- (OddsFormat.decorate adds the texts)
function CrateOdds.Odds(crateId: string, pity: any): ({ OddsRow }, OddsInfo?)
	local c = crate(crateId)
	if not c then
		return {}, nil
	end
	local st = CrateOdds.Clean(pity)
	local w = CrateOdds.Weights(crateId, st)
	local total = 0
	for _, p in c.Pools do
		total += w[p.Id]
	end
	local rows: { OddsRow } = {}
	local pools: { OddsPool } = {}
	local gemsPerHit: number? = nil
	for _, p in c.Pools do
		local list = CrateOdds.Items(crateId, p.Id)
		local poolPct = if total > 0 then w[p.Id] / total * 100 else 0
		if type(p.Gems) == "number" then
			gemsPerHit = p.Gems
		end
		table.insert(pools, { id = p.Id, name = p.Name, rarity = p.Rarity, percent = poolPct, refund = p.Refund, count = #list })
		local each = if #list > 0 then poolPct / #list else 0
		for _, it in list do
			table.insert(rows, { key = it.key, name = it.name, rarity = p.Rarity, pool = p.Id, poolName = p.Name, percent = each, refund = p.Refund })
		end
	end
	local info: OddsInfo = {
		state = CrateOdds.Stage(crateId, st),
		epicIn = math.max(1, c.EpicPity - st.CrateSinceEpic),
		toolIn = math.max(1, c.ToolPity - st.CrateSinceTool),
		epicPity = c.EpicPity, toolPity = c.ToolPity, gemsPerHit = gemsPerHit, pools = pools,
	}
	return rows, info
end

-- the counters after an open that gave `poolId`
function CrateOdds.After(crateId: string, pity: any, poolId: string): Pity
	local c = crate(crateId)
	local st = CrateOdds.Clean(pity)
	if not c then
		return st
	end
	if poolId == c.ToolPool then
		return { CrateSinceEpic = 0, CrateSinceTool = 0 }
	elseif table.find(c.EpicPools, poolId) then
		return { CrateSinceEpic = 0, CrateSinceTool = math.min(st.CrateSinceTool + 1, MAX_COUNT) }
	end
	return { CrateSinceEpic = math.min(st.CrateSinceEpic + 1, MAX_COUNT), CrateSinceTool = math.min(st.CrateSinceTool + 1, MAX_COUNT) }
end

-- one open: the pool, the item and the counters after it. The caller checked Valid.
function CrateOdds.Roll(rng: Random, crateId: string, pity: any): (string, string, Pity)
	assert(typeof(rng) == "Random", "[CrateOdds] Roll needs a Random")
	local c = crate(crateId)
	assert(c, "[CrateOdds] unknown crate")
	local w = CrateOdds.Weights(crateId, pity)
	local total = 0
	for _, p in c.Pools do
		total += w[p.Id]
	end
	assert(total >= 1, "[CrateOdds] no weight to roll")
	local r = rng:NextInteger(1, total)
	local pick: any = nil
	for _, p in c.Pools do
		local pw = w[p.Id]
		if pw > 0 then
			if r <= pw then
				pick = p
				break
			end
			r -= pw
		end
	end
	assert(pick, "[CrateOdds] the roll found no pool")
	local list = CrateOdds.Items(crateId, pick.Id)
	assert(#list > 0, "[CrateOdds] an empty pool")
	local it = list[rng:NextInteger(1, #list)]
	return pick.Id, it.key, CrateOdds.After(crateId, pity, pick.Id)
end

-- (true, {}) or (false, the problems): see the header
function CrateOdds.Valid(crateId: string): (boolean, { string })
	local bad: { string } = {}
	local c = crate(crateId)
	if not c then
		return false, { "no such crate" }
	end
	if not (whole(c.Price) and c.Price > 0) then
		table.insert(bad, "Price")
	end
	if not (whole(c.EpicPity) and c.EpicPity >= 1) or not (whole(c.ToolPity) and c.ToolPity >= 1) then
		table.insert(bad, "pity")
	end
	if type(c.Pools) ~= "table" or #c.Pools == 0 then
		return false, { "no pools" }
	end
	local sum = 0
	local ids: { [string]: boolean } = {}
	local keys: { [string]: boolean } = {}
	for _, p in c.Pools do
		local id = tostring(p.Id)
		if type(p.Id) ~= "string" or ids[p.Id] then
			table.insert(bad, "pool id " .. id)
		end
		ids[id] = true
		if not (whole(p.Weight) and p.Weight >= 0) then
			table.insert(bad, id .. " weight")
		else
			sum += p.Weight
		end
		if not (whole(p.Refund) and p.Refund >= 0 and type(c.Price) == "number" and p.Refund < c.Price) then
			table.insert(bad, id .. " refund")
		end
		if p.FixedPrice ~= nil and not (whole(p.FixedPrice) and p.FixedPrice > 0) then
			table.insert(bad, id .. " fixed price")
		end
		if p.Gems ~= nil then
			if not (whole(p.Gems) and p.Gems > 0) then
				table.insert(bad, id .. " gems")
			end
			if p.Refund ~= 0 then
				table.insert(bad, id .. " gems refund")
			end
		end
		local list = CrateOdds.Items(crateId, id)
		if #list == 0 then
			table.insert(bad, id .. " has no items")
		end
		for _, it in list do
			if #it.key > 32 or not string.find(it.key, ID_PATTERN) or keys[it.key] then
				table.insert(bad, "item key " .. it.key)
			end
			keys[it.key] = true
		end
	end
	if sum ~= c.WeightTotal then
		table.insert(bad, string.format("weights sum to %d, not %s", sum, tostring(c.WeightTotal)))
	end
	if type(c.EpicPools) ~= "table" or #c.EpicPools == 0 then
		table.insert(bad, "EpicPools")
	else
		for _, id in c.EpicPools do
			local p = CrateOdds.Pool(crateId, id)
			if not p or not (whole(p.Weight) and p.Weight > 0) then
				table.insert(bad, "EpicPool " .. tostring(id))
			end
		end
	end
	local tp = CrateOdds.Pool(crateId, c.ToolPool)
	if not tp or not (whole(tp.Weight) and tp.Weight > 0) then
		table.insert(bad, "ToolPool")
	end
	return #bad == 0, bad
end

-- the chance (0..1) that the next Santa kill drops the Christmas tool, from the boss kills since the last drop: 1 at the
-- pity (XmasEconomy.Modes.Challenge.ToolPity; the same "+1 reaches it" rule as the crate)
function CrateOdds.ChallengeDrop(sinceTool: number): number
	local ch = if type(XmasEconomy.Modes) == "table" then XmasEconomy.Modes.Challenge else nil
	if type(ch) ~= "table" then
		return 0
	end
	local pity = if whole(ch.ToolPity) and ch.ToolPity >= 1 then ch.ToolPity else math.huge
	if count(sinceTool) >= pity - 1 then
		return 1
	end
	local p = ch.ToolDrop
	return if type(p) == "number" and p == p then math.clamp(p, 0, 1) else 0
end

return CrateOdds
