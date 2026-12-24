--!strict
-- Advisor (Agent A, 2026-11-22, record A-2026-11-22-quests; vault note "Weekend Heist - Crew and Rewards", Quests): the
-- recommended next purchase, shared by the server (Systems/QuestSystem: the "next purchase" quest) and the clients (the
-- quest panel, the Upgrade window's NEXT BEST tag). User 2026-11-22: not the cheapest thing, but the nearest purchase that
-- moves the run forward the most ("se ho gia i soldi per il prossimo tool non voglio essere rallentato dagli upgrade del
-- tool che ho").
-- The rule is the "balanced player" the economy was tuned with (tools/balance/econ_v6_sim.py Sim.shop, BALANCED of
-- design_x2.py):
--   * options: the next tool (priority 0), the next bag (1), and, at priority 2 and only when cheap next to them, the
--     cheapest next level of the equipped tool's upgrades and the equipped bag's next level (<= SKIP x the next tool, or
--     the next bag for the bag level), each General upgrade's next level (<= GSKIP x the next tool) and the next weapon
--     (<= WSKIP x the next tool); with no next tool left, those limits fall away;
--   * the recommendation: the first option, in (priority, cost) order, the player can pay now; else the cheapest one (the
--     one the tokens reach first).
-- Reads only replicated player attributes (ToolsOwned, Tool, BagsOwned, BagId, BagLevel, Up_<id>, WeaponsOwned, Gear,
-- Tokens) and the shared configs, so both sides agree. Prices: ShopPrice.For for tools, bags and weapons (the VIP's
-- discount, as on the rack labels); the upgrade windows' own costs for levels.
-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 3; user: "one best next buy at a time ... tailored for the
-- fastest progression possible but not so much, maybe like 80% fastest progression possible and 20% upgrade some other
-- stuff too or just the second or third best one"; chose "value score + every 5th varied") Recommend ranks the options
-- by VALUE: the share of income an option adds for each token it costs (Advisor.Gain / Cost; GAIN below). The pick is
-- the best-valued option the tokens pay now, else the best-valued one (saving for it). Every 5th purchase
-- (Advisor.Purchases % 5 == 4) the 2nd or 3rd best comes first instead, one of another group if there is one.
-- Simulated (econ_v6_sim through zA_furnace's economy, ESTIMATES, scratch zA_advisor.py): solo 65.9 min, crews
-- 41.8 / 31.3 / 28.8, against 69.6 / 45.2 / 33.6 / 30.8 with the old order; saving for the top pick instead was far
-- slower (178 min solo). The tool's upgrades now offer each ladder's next level (was the cheapest only).
-- During a MAX TOOL lend (Systems/MaxToolShop) the player's own tool (attribute OwnTool) stands for Tool.
-- (A, 2026-12-13, record A-2026-12-13-varied-quests-timed-boosts; user: "maxare il tool che si ha comprato (e che il next
-- buy ascolti anche questa quest)") while Systems/QuestSystem runs a MAX YOUR TOOL quest it publishes the player attribute
-- QuestMaxTool ("ToolId" = every upgrade line of that tool, "ToolId:LineId" = that line only). Options then lists those
-- lines' next levels without the SKIP limit, so the quest's upgrade (QuestSystem makes it the pick) is an option on both
-- sides and the Upgrade window marks it as the BEST BUY.
-- (A, 2026-12-13, record A-2026-12-13-bag-rebalance; user: "che sia meno consigliato nel next buy in modo che quando si
-- ha un determinato tool non si abbia uno zaino troppo grande") the next bag is offered only once its tool (Economy.Bags
-- Tool; the Hand always) is owned, and a bag's or bag level's gain counts BAG_WEIGHT (half): before, the next bag came
-- one tool early and KeepPick switched to it as soon as the tokens paid it.
-- (A, 2026-12-13, record A-2026-12-13-furnace-best-buy; user: "uno potrebbe giocare anche tutta la partita senza neanche
-- accorgersi che si puo upgradare la fornace, quindi aggiungila nel best buy consigli") HOT MACHINES is in the advice
-- again: its next level is due (FurnaceDue) once the tool's bag is bought and it costs <= FURNACE_SHARE x the next tool.
-- A due level is the pick before the next tool (one level per tool gap with the 2026-12-13 prices), marked at the burn
-- machine (StarterPlayerScripts/FurnaceUpgrade: a BEST BUY card over it, its walk-on card breathes).
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys) two picks now, the BEST BUY (racks) and the BEST UPGRADE: see "Two
-- BEST BUYs" below. Bug Hunt CORE-3: a bag's gain compares bare capacities (BagCapacity carries BIG BAG x2 and the talent).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
local WeaponConfig = require(Shared:WaitForChild("Weapons"):WaitForChild("WeaponConfig")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2:
-- no more bags. Options offers no Bag / BagLevel (each tool's CAPACITY upgrade, an Upgrade of the equipped tool, takes
-- their place); a CAPACITY level is valued like a bag level was (the walking share x BAG_WEIGHT, never as "range");
-- FurnaceDue no longer waits for the tool's bag (it comes with the tool); Where never says "BagRack". Off: as before.
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local Advisor = {}

Advisor.SKIP = 0.6 -- a tool upgrade / bag level only if <= SKIP x the next tool (bag level: x the next bag) price
Advisor.GSKIP = 0.75 -- a General upgrade only if <= GSKIP x the next tool price
Advisor.WSKIP = 0.5 -- a weapon only if <= WSKIP x the next tool price
Advisor.BAG_WEIGHT = 0.5 -- (A, 2026-12-13) a bag's / bag level's gain x this: bags recommended less
Advisor.FURNACE_SHARE = 0.5 -- (A, 2026-12-13) the next HOT MACHINES level is due at <= this x the next tool (FurnaceDue)

-- Kind: "Tool" | "Bag" | "Weapon" | "Upgrade" | "BagLevel". Level: the level it brings (Upgrade, BagLevel).
export type Option = { Kind: string, Id: string, Name: string, Cost: number, Prio: number, Level: number? }

local function ids(player: Player, attr: string): { [string]: number }
	local set: { [string]: number } = {}
	local raw = player:GetAttribute(attr)
	if typeof(raw) == "string" then
		for part in raw:gmatch("[^,]+") do
			local id, lv = part:match("^%s*([^:]-)%s*:%s*(%d+)%s*$")
			if id then
				set[id] = tonumber(lv) or 1
			else
				local only = part:match("^%s*(.-)%s*$")
				if only and only ~= "" then
					set[only] = 1
				end
			end
		end
	end
	return set
end

local function num(player: Player, attr: string, default: number): number
	local v = player:GetAttribute(attr)
	return if typeof(v) == "number" then v else default
end

local function gearOwned(player: Player, id: string): boolean
	local text = player:GetAttribute("Gear")
	return typeof(text) == "string" and table.find(string.split(text, ","), id) ~= nil
end

-- the tool whose upgrades count: the equipped one, or the player's own while a MAX TOOL lend is on
local function ownTool(player: Player): string?
	local lent = player:GetAttribute("LentTool")
	local own = player:GetAttribute("OwnTool")
	if typeof(lent) == "string" and lent ~= "" and typeof(own) == "string" and own ~= "" then
		return own
	end
	local tool = player:GetAttribute("Tool")
	return if typeof(tool) == "string" then tool else nil
end

local function priceOf(player: Player, cost: any): number?
	if typeof(cost) ~= "number" then
		return nil
	end
	local ok, v = pcall(ShopPrice.For, player, cost)
	return if ok and typeof(v) == "number" then v else cost
end
-- (A, 2026-11-26) an upgrade's or a bag level's price with the General upgrade DISCOUNT (ShopPrice.Upgrade)
local function upPriceOf(player: Player, cost: number): number
	local ok, v = pcall(ShopPrice.Upgrade, player, cost)
	return if ok and typeof(v) == "number" then v else cost
end

-- the next item of a ladder bought in order (the first one not owned), unless it is Black Market gear still locked
local function nextInLadder(player: Player, list: { any }, owned: { [string]: number }): any?
	for _, def in list do
		if not owned[def.Id] then
			if def.BlackMarket and not gearOwned(player, def.Id) then
				return nil
			end
			return def
		end
	end
	return nil
end

function Advisor.Options(player: Player, unlimited: boolean?): { Option }
	local opts: { Option } = {}
	-- the next tool (tools 2..N in number order; the Hand is tool 1)
	local tools = ids(player, "ToolsOwned")
	local toolList = {}
	for number = 2, #ToolConfig.Tools + 1 do
		local def = ToolConfig.ByNumber[number]
		if def then
			table.insert(toolList, def)
		end
	end
	local nt: number? = nil
	local tdef = nextInLadder(player, toolList, tools)
	if tdef then
		nt = priceOf(player, tdef.Cost)
		if nt then
			table.insert(opts, { Kind = "Tool", Id = tdef.Id, Name = tdef.Name or tdef.Id, Cost = nt, Prio = 0 })
		end
	end
	-- the next bag
	local bags = ids(player, "BagsOwned")
	local nb: number? = nil
	local bdef = nextInLadder(player, LoopConfig.Bags, bags)
	if RACK_V2 then
		bdef = nil -- (B, 2026-12-18) RackV2: no bag rack (the tool's CAPACITY upgrade instead)
	end
	if bdef and bdef.Tool and bdef.Tool ~= "Hand" and not tools[bdef.Tool] then
		bdef = nil -- (A, 2026-12-13) never a bag sized for a tool the player does not own yet
	end
	if bdef then
		nb = priceOf(player, bdef.Cost)
		if nb then
			table.insert(opts, { Kind = "Bag", Id = bdef.Id, Name = bdef.Name or bdef.Id, Cost = nb, Prio = 1 })
		end
	end
	-- (A, 2026-12-15) unlimited: every next level, with no SKIP limit (the BEST UPGRADE's list, RankedOf "Upgrade")
	local function cheapEnough(cost: number, limitPrice: number?, k: number): boolean
		return unlimited == true or limitPrice == nil or cost <= k * limitPrice
	end
	-- the equipped tool's upgrades: each ladder's next level (A, 2026-12-04: was the cheapest one only)
	local Upgrades = LoopConfig.Upgrades
	local tool = ownTool(player)
	local info = Upgrades.Tools[tool or Upgrades.DefaultTool]
	-- (A, 2026-12-13) the MAX YOUR TOOL quest's lines: no SKIP limit
	local mq = player:GetAttribute("QuestMaxTool")
	local mTool, mLine = nil, nil
	if typeof(mq) == "string" and mq ~= "" then
		mTool, mLine = string.match(mq, "^([^:]+):?(.*)$")
	end
	local questTool = mTool ~= nil and mTool == tool
	if info then
		for _, def in info.Upgrades do
			local level = num(player, "Up_" .. def.Id, 1)
			local nxt = def.Levels[level + 1]
			local c = if nxt and typeof(nxt.Cost) == "number" then upPriceOf(player, nxt.Cost) else nil
			local free = questTool and (mLine == nil or mLine == "" or mLine == def.Id)
			if c and (free or cheapEnough(c, nt, Advisor.SKIP)) then
				table.insert(opts, { Kind = "Upgrade", Id = def.Id, Name = def.Name or def.Id, Cost = c, Prio = 2, Level = level + 1 })
			end
		end
	end
	-- the equipped bag's next level (B, 2026-12-18: none with RackV2: the tool's CAPACITY upgrade above is its bag level)
	local bagId = player:GetAttribute("BagId")
	if not RACK_V2 and typeof(bagId) == "string" and bagId ~= "" then
		for _, def in LoopConfig.Bags do
			if def.Id == bagId and def.Capacity and def.LevelCost then
				local level = num(player, "BagLevel", 1)
				local cost = if typeof(def.LevelCost[level]) == "number" then upPriceOf(player, def.LevelCost[level]) else nil
				if def.Capacity[level + 1] and typeof(cost) == "number" and cheapEnough(cost, nb or nt, Advisor.SKIP) then
					table.insert(opts, { Kind = "BagLevel", Id = def.Id, Name = def.Name or def.Id, Cost = cost, Prio = 2, Level = level + 1 })
				end
			end
		end
	end
	-- each General upgrade's next level
	for _, def in Upgrades.General do
		local level = num(player, "Up_" .. def.Id, 1)
		local nxt = def.Levels[level + 1]
		local gc = if nxt and typeof(nxt.Cost) == "number" then upPriceOf(player, nxt.Cost) else nil
		if gc and cheapEnough(gc, nt, Advisor.GSKIP) then
			-- (A, 2026-11-25, furnace rework) an upgrade bought at a place says where (the quest strip: "Upgrade HOT MACHINES at the BURN MACHINE")
			local where = if def.BuyAt == "Furnace" then " at the BURN MACHINE" else ""
			table.insert(opts, { Kind = "Upgrade", Id = def.Id, Name = (def.Name or def.Id) .. where, Cost = gc, Prio = 2, Level = level + 1 })
		end
	end
	-- the next weapon
	local weapons = ids(player, "WeaponsOwned")
	local wdef = nextInLadder(player, WeaponConfig.Weapons, weapons)
	if wdef then
		local wp = priceOf(player, wdef.Cost)
		if wp and wp > 0 and cheapEnough(wp, nt, Advisor.WSKIP) then
			table.insert(opts, { Kind = "Weapon", Id = wdef.Id, Name = wdef.Name or wdef.Id, Cost = wp, Prio = 2 })
		end
	end
	table.sort(opts, function(a, b)
		if a.Prio ~= b.Prio then
			return a.Prio < b.Prio
		end
		return a.Cost < b.Cost
	end)
	return opts
end

-- VALUE (A, 2026-12-04): an option's income gain, as a share of today's income. The weights are the simulator's
-- (zA_advisor.py): collecting is ~80% of a trip, walking and depositing ~20%.
local GAIN = {
	Collect = 0.8, -- a tool upgrade's rate gain counts while collecting
	Trip = 0.2, -- a bigger bag / faster legs cut the walking share
	Burn = 0.03, -- a HOT MACHINES level (the burn is a delay, not a rate)
	Damage = 0.03, -- a DAMAGE BOOST level (no income; raids)
	Weapon = 0.08, -- the next weapon (no income; raids)
	Range = 1.025, -- reach / radius / angle / jump levels (the simulator's small practical gain)
	MultPow = 0.5, -- how much of the current tool's upgrades the next tool's measured cash rate already covers
}
Advisor.GAIN = GAIN
-- the one-off doubles (Economy: DoubleDie's measured mean, DoubleChip x2; GoldenTouch is not in the model: assumed x1.5)
local DOUBLE = { DieDouble = 1.24, ChipDouble = 2.0, GoldenTouch = 1.5 }

local Economy: any = nil
do
	local ok, m = pcall(function()
		return require(Shared:WaitForChild("Economy")) :: any
	end)
	Economy = if ok then m else nil
end

local function cashOf(id: string): number?
	local t = Economy and Economy.Tools and Economy.Tools[id]
	return if t and typeof(t.Cash) == "number" and t.Cash > 0 then t.Cash else nil
end

-- a tool ladder's kind: count (more per go), cooldown (a shorter wait), double, or range (reach and the like)
local function ladderKind(id: string): string
	if DOUBLE[id] then
		return "double"
	elseif RACK_V2 and id:match("Capacity$") then
		return "capacity" -- (B, 2026-12-18) RackV2: a tool's CAPACITY carries more, it collects no faster (Gain values it)
	elseif id:match("Speed$") then
		return "cooldown"
	elseif id:match("Count$") or id:match("Chain$") or id:match("Rate$") or id:match("Amount$") or id == "DieLuck" then
		return "count"
	end
	return "range"
end

-- the rate gain of one level step (level a -> b) of a tool ladder
local function stepGain(def: any, a: number, b: number): number
	local kind = ladderKind(def.Id)
	if kind == "double" then
		return DOUBLE[def.Id]
	elseif kind == "range" then
		return GAIN.Range
	elseif kind == "capacity" then
		return 1 -- (B, 2026-12-18) RackV2: no rate gain, so toolMult leaves the CAPACITY levels out
	end
	local va = def.Levels[a] and def.Levels[a].Value
	local vb = def.Levels[b] and def.Levels[b].Value
	if typeof(va) ~= "number" or typeof(vb) ~= "number" or va <= 0 or vb <= 0 then
		return 1
	end
	return if kind == "cooldown" then va / vb else vb / va
end

-- the rate multiplier of the upgrades bought on a tool
local function toolMult(player: Player, toolId: string): number
	local info = LoopConfig.Upgrades.Tools[toolId]
	local m = 1
	if info then
		for _, def in info.Upgrades do
			local level = num(player, "Up_" .. def.Id, 1)
			for l = 2, level do
				m *= stepGain(def, l - 1, l)
			end
		end
	end
	return m
end

local function generalDef(id: string): any?
	for _, def in LoopConfig.Upgrades.General do
		if def.Id == id then
			return def
		end
	end
	return nil
end

local function bagDef(id: string): any?
	for _, def in LoopConfig.Bags do
		if def.Id == id then
			return def
		end
	end
	return nil
end

-- an option's income gain (0.25 = +25% income); 0 when unknown
function Advisor.Gain(player: Player, o: Option): number
	if o.Kind == "Tool" then
		-- the measured cash rates (Economy.Tools[id].Cash) of the next tool against the newest one owned
		local def = ToolConfig.ById and ToolConfig.ById[o.Id]
		local number = def and def.Number
		local prev = if typeof(number) == "number" and ToolConfig.ByNumber[number - 1] then ToolConfig.ByNumber[number - 1].Id else "Hand"
		local a, b = cashOf(prev), cashOf(o.Id)
		if a and b then
			return math.max(0, b / (a * toolMult(player, prev) ^ GAIN.MultPow) - 1)
		end
		return 0.5
	elseif o.Kind == "Upgrade" then
		local tool = ownTool(player)
		local info = LoopConfig.Upgrades.Tools[tool or LoopConfig.Upgrades.DefaultTool]
		if info then
			for _, def in info.Upgrades do
				if def.Id == o.Id then
					local lv = o.Level or 2
					if ladderKind(def.Id) == "capacity" then
						-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RackV2: a CAPACITY level is the old bag level, valued
						-- the same way (bare capacities, the walking share, BAG_WEIGHT), not as a "range" level
						local ca = def.Levels[lv - 1] and def.Levels[lv - 1].Value
						local cb = def.Levels[lv] and def.Levels[lv].Value
						if typeof(ca) == "number" and typeof(cb) == "number" and ca > 0 and cb > 0 then
							return GAIN.Trip * Advisor.BAG_WEIGHT * math.max(0, 1 - ca / cb)
						end
						return 0
					end
					return (stepGain(def, lv - 1, lv) - 1) * GAIN.Collect
				end
			end
		end
		local g = generalDef(o.Id)
		if g then
			local lv = o.Level or 2
			local va = g.Levels[lv - 1] and g.Levels[lv - 1].Value
			local vb = g.Levels[lv] and g.Levels[lv].Value
			if typeof(va) ~= "number" or typeof(vb) ~= "number" then
				return 0
			end
			if o.Id == "WalkSpeed" then
				return if vb > 0 then GAIN.Trip * math.max(0, 1 - va / vb) else 0
			elseif o.Id == "TokenBonus" then
				return if va > 0 then vb / va - 1 else 0
			elseif o.Id == "Discount" then
				-- prices x (1 - d): the tokens go (1 - a) / (1 - b) times as far
				return if vb < 100 then (100 - va) / (100 - vb) - 1 else 0
			elseif o.Id == "BurnSpeed" then
				return GAIN.Burn
			elseif o.Id == "DamageMult" then
				return GAIN.Damage
			end
		end
		return 0
	elseif o.Kind == "Bag" or o.Kind == "BagLevel" then
		-- (A, 2026-12-15, Bug Hunt CORE-3) the equipped bag's bare capacity at its level, like the new one's: BagCapacity
		-- carries BIG BAG x2 and the talent, so against it a bigger bag looked no bigger and gained nothing
		local now = 0
		local eq = player:GetAttribute("BagId")
		local edef = if typeof(eq) == "string" and eq ~= "" then bagDef(eq) else nil
		if edef and edef.Capacity then
			local c = edef.Capacity[math.floor(num(player, "BagLevel", 1))] or edef.Capacity[1]
			now = if typeof(c) == "number" then c else 0
		elseif LoopConfig.Hands and typeof(LoopConfig.Hands.Capacity) == "number" then
			now = LoopConfig.Hands.Capacity -- no bag yet: the hands
		end
		local def = bagDef(o.Id)
		local new = if def and def.Capacity then (if o.Kind == "Bag" then def.Capacity[1] else def.Capacity[o.Level or 2]) else nil
		if typeof(new) == "number" and new > 0 and now > 0 then
			return GAIN.Trip * Advisor.BAG_WEIGHT * math.max(0, 1 - now / new)
		end
		return if typeof(new) == "number" and new > 0 then GAIN.Trip else 0
	elseif o.Kind == "Weapon" then
		return GAIN.Weapon
	end
	return 0
end

-- the value of an option: income gain per token
function Advisor.Value(player: Player, o: Option): number
	return Advisor.Gain(player, o) / math.max(1, o.Cost)
end

-- purchases made so far in this heist, read from the attributes (tools, bags, weapons, upgrade levels): every 5th
-- pick is a varied one
function Advisor.Purchases(player: Player): number
	local n = 0
	for id in ids(player, "ToolsOwned") do
		if id ~= "Hand" then
			n += 1
		end
	end
	for _ in ids(player, "BagsOwned") do
		n += 1
	end
	for _ in ids(player, "WeaponsOwned") do
		n += 1
	end
	for name, v in player:GetAttributes() do
		if typeof(v) == "number" and string.sub(name, 1, 3) == "Up_" and v > 1 then
			n += math.floor(v) - 1
		end
	end
	return n
end
Advisor.VARY = 5 -- every VARY-th purchase the 2nd or 3rd best comes first

-- the group an option belongs to (the varied pick prefers another one)
function Advisor.Group(o: Option): string
	if o.Kind == "Upgrade" then
		return if generalDef(o.Id) then "General" else "ToolUp"
	elseif o.Kind == "BagLevel" or o.Kind == "Bag" then
		return "Bag"
	end
	return o.Kind
end

-- where the option is bought: "General" | "Tool" | "Bag" (Upgrade window tabs), "ToolRack" | "BagRack" | "WeaponRack",
-- "Furnace" (HOT MACHINES at the burn machine)
function Advisor.Where(o: Option?): string?
	if not o then
		return nil
	elseif o.Kind == "Tool" then
		return "ToolRack"
	elseif o.Kind == "Bag" then
		return if RACK_V2 then nil else "BagRack" -- (B, 2026-12-18) RackV2: no bag rack
	elseif o.Kind == "Weapon" then
		return "WeaponRack"
	elseif o.Kind == "BagLevel" then
		return if RACK_V2 then "Tool" else "Bag" -- (B, 2026-12-18) RackV2: no Bag tab; the bag level is the tool's CAPACITY
	elseif o.Kind == "Upgrade" then
		local g = generalDef(o.Id)
		if g then
			return if g.BuyAt == "Furnace" then "Furnace" else "General"
		end
		return "Tool"
	end
	return nil
end

-- (A, 2026-12-13, record A-2026-12-13-furnace-best-buy) the next HOT MACHINES level when it is due: the tool's bag is
-- bought (no next bag offered; a bag costs a few percent of the level) and it costs <= FURNACE_SHARE x the next tool (or
-- no tool is left); else nil. With the 2026-12-13 prices (Economy.General.BurnSpeed) that is one level in each tool gap,
-- after the tool and its bag, before the next tool. opts: Options(player), when the caller has them.
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RackV2: the "tool's bag is bought" gate is dropped, not swapped for
-- "the tool's CAPACITY is maxed": the bag now comes with the tool (its CAPACITY level 1), so the gate is met as soon as
-- the tool is, as it was once its bag was bought; the bag's levels (now the CAPACITY levels) never held HOT MACHINES back.
function Advisor.FurnaceDue(player: Player, opts: { Option }?): Option?
	local furnace: Option? = nil
	local nt: number? = nil
	for _, o in opts or Advisor.Options(player) do
		if o.Kind == "Bag" and not RACK_V2 then
			return nil
		elseif o.Kind == "Tool" then
			if nt == nil then
				nt = o.Cost
			end
		elseif furnace == nil and Advisor.Where(o) == "Furnace" then
			furnace = o
		end
	end
	if furnace and (nt == nil or furnace.Cost <= Advisor.FURNACE_SHARE * (nt :: number)) then
		return furnace
	end
	return nil
end

-- the options best value first (ties: the cheaper first), the every-5th variety applied.
-- (A, 2026-12-08, record A-2026-12-08-vip-best-buy; user: "sugli upgrade non da alcun best next buy, e nemmeno in tool e
-- bags") HOT MACHINES (Where "Furnace", bought at the burn machine) is left out while anything else is left: no BEST BUY
-- mark showed there (not a tab of the Upgrade window, not a rack). (A, 2026-12-13) A DUE level (FurnaceDue) comes first
-- instead: the burn machine marks it now (FurnaceUpgrade's BEST BUY card and breathing walk-on card).
function Advisor.Ranked(player: Player): { Option }
	local all = Advisor.Options(player)
	local due = Advisor.FurnaceDue(player, all)
	local opts: { Option } = {}
	for _, o in all do
		if Advisor.Where(o) ~= "Furnace" then
			table.insert(opts, o)
		end
	end
	if #opts == 0 then
		opts = all
	end
	local value: { [Option]: number } = {}
	for _, o in opts do
		value[o] = Advisor.Value(player, o)
	end
	table.sort(opts, function(a, b)
		if value[a] ~= value[b] then
			return value[a] > value[b]
		end
		return a.Cost < b.Cost
	end)
	if #opts > 1 and Advisor.Purchases(player) % Advisor.VARY == Advisor.VARY - 1 then
		local top = opts[1]
		local at = 2
		if opts[3] and Advisor.Group(opts[2]) == Advisor.Group(top) and Advisor.Group(opts[3]) ~= Advisor.Group(top) then
			at = 3
		end
		local alt = table.remove(opts, at)
		table.insert(opts, 1, alt)
	end
	if due and opts[1] ~= due then
		local i = table.find(opts, due)
		if i then
			table.remove(opts, i)
		end
		table.insert(opts, 1, due) -- (A, 2026-12-13) a due HOT MACHINES level first
	end
	return opts
end

-- the purchase to make next (A, 2026-12-04): the first of Ranked the tokens pay now, else Ranked's first (saving for it);
-- nil: nothing left to buy
function Advisor.Recommend(player: Player): Option?
	local opts = Advisor.Ranked(player)
	local tokens = num(player, "Tokens", 0)
	-- (A, 2026-12-13) a due HOT MACHINES level first is saved for; only a tool the tokens pay now goes before it (as in
	-- KeepPick)
	local first = opts[1]
	if first and Advisor.Where(first) == "Furnace" then
		for _, o in opts do
			if (o.Kind == "Tool" or o.Kind == "Bag") and o.Cost <= tokens then
				return o
			end
		end
		return first
	end
	for _, o in opts do
		if o.Cost <= tokens then
			return o
		end
	end
	return opts[1]
end

-- ===== Two BEST BUYs (A, 2026-12-15, record A-2026-12-15-two-best-buys; user: "ci devono essere best buy separati per
-- comprare tool e bag e per gli upgrade", "in certi punti non c'è un best buy consigliato, ci deve essere sempre";
-- mockups approved 2026-12-15) =====
-- The advice is two picks, each kept fixed by the server (Systems/QuestSystem) as the one pick was:
--   * the BEST BUY (attributes BestBuy / BestBuyAt): the next tool, bag or weapon at the racks (Options' limits): the
--     racks' gold BEST BUY! card (RackDisplay), the quest strip and outline (QuestClient), the pass card (PassAdvisor)
--     read it with Pick;
--   * the BEST UPGRADE (attribute BestUpgrade): the next level of the tool's upgrades, the bag or a General upgrade, HOT
--     MACHINES included, out of every next level (no SKIP limits: there is one until all are maxed): the Upgrade window's
--     green BEST UPGRADE! (HUD) and the burn machine's marks (FurnaceUpgrade) read it with PickUpgrade. A due HOT MACHINES
--     level (FurnaceDue) is its first, saved for.
-- Each kind is ranked by VALUE with the every-5th variety and picked by the old rule: the first the tokens pay now, else
-- the first. The old one-pick Ranked / Recommend stay as they were.
function Advisor.IsPurchase(o: Option?): boolean
	return o ~= nil and (o.Kind == "Tool" or o.Kind == "Bag" or o.Kind == "Weapon")
end

-- the player attribute that keeps this option's kind of pick
function Advisor.PickAttr(o: Option?): string
	return if o ~= nil and not Advisor.IsPurchase(o) then "BestUpgrade" else "BestBuy"
end

-- best value first (ties: the cheaper first), the every-5th variety applied (as Ranked)
local function byValue(player: Player, opts: { Option }): { Option }
	local value: { [Option]: number } = {}
	for _, o in opts do
		value[o] = Advisor.Value(player, o)
	end
	table.sort(opts, function(a, b)
		if value[a] ~= value[b] then
			return value[a] > value[b]
		end
		return a.Cost < b.Cost
	end)
	if #opts > 1 and Advisor.Purchases(player) % Advisor.VARY == Advisor.VARY - 1 then
		local top = opts[1]
		local at = 2
		if opts[3] and Advisor.Group(opts[2]) == Advisor.Group(top) and Advisor.Group(opts[3]) ~= Advisor.Group(top) then
			at = 3
		end
		local alt = table.remove(opts, at)
		table.insert(opts, 1, alt)
	end
	return opts
end

-- one kind's options, best first: kind "Buy" (tools, bags, weapons) or "Upgrade" (every next level, a due HOT MACHINES
-- level first). Second value: the due HOT MACHINES level (Upgrade), else nil.
function Advisor.RankedOf(player: Player, kind: string): ({ Option }, Option?)
	local limited = Advisor.Options(player)
	local opts: { Option } = {}
	if kind == "Buy" then
		for _, o in limited do
			if Advisor.IsPurchase(o) then
				table.insert(opts, o)
			end
		end
		return byValue(player, opts), nil
	end
	for _, o in Advisor.Options(player, true) do
		if not Advisor.IsPurchase(o) then
			table.insert(opts, o)
		end
	end
	byValue(player, opts)
	local due = Advisor.FurnaceDue(player, limited)
	if due then
		local key = Advisor.Key(due)
		for i, o in opts do
			if Advisor.Key(o) == key then
				table.remove(opts, i)
				table.insert(opts, 1, o)
				return opts, o
			end
		end
	end
	return opts, nil
end

-- one kind's pick by the rule: a due HOT MACHINES level is saved for; else the first the tokens pay now, else the first
function Advisor.RecommendOf(player: Player, kind: string): Option?
	local opts, due = Advisor.RankedOf(player, kind)
	if due then
		return due
	end
	local tokens = num(player, "Tokens", 0)
	for _, o in opts do
		if o.Cost <= tokens then
			return o
		end
	end
	return opts[1]
end

-- the pick kept in attr when it is still an option of that kind
local function keptOf(player: Player, attr: string, opts: { Option }): Option?
	local key = player:GetAttribute(attr)
	if typeof(key) == "string" and key ~= "" then
		for _, o in opts do
			if Advisor.Key(o) == key and Advisor.PickAttr(o) == attr then
				return o
			end
		end
	end
	return nil
end

-- (B, 2026-12-05, record B-2026-12-05-five-item-list; user: "sistemare next buy e quest che non dia quest diverse e si
-- accorga dopo di cambiare quest ad un certo punto"; chose "one fixed target") the BEST BUY is fixed. The server picks it
-- with Recommend (Systems/QuestSystem, KeepPick) and keeps it, as the player attributes BestBuy (its Key) and BestBuyAt
-- (Purchases when it was picked), until it is bought, something else is bought, or it is no longer an option; tokens
-- coming in no longer move it (Recommend jumped to a cheaper option as soon as the tokens paid it). The quest's purchase
-- and every BEST BUY mark (RackDisplay, HUD, PassAdvisor) read Pick, so they always name the same thing.
-- (A, 2026-12-07, fix list: what moves the pick now is in KeepPick's comment below.)
-- (A, 2026-12-15) Pick: the BEST BUY (a tool, bag or weapon); PickUpgrade: the BEST UPGRADE. Not published yet, or bought
-- a moment ago: the rule itself.
function Advisor.Pick(player: Player): Option?
	return keptOf(player, "BestBuy", Advisor.Options(player)) or Advisor.RecommendOf(player, "Buy")
end

function Advisor.PickUpgrade(player: Player): Option?
	return keptOf(player, "BestUpgrade", Advisor.Options(player, true)) or Advisor.RecommendOf(player, "Upgrade")
end

-- the server's side of Pick: the kept pick, or a new one (published) when it was bought or is no longer an option.
-- (A, 2026-12-07, record A-2026-12-07-fix-list; user: "il sistema di prima era gia meglio di questo, il cambio della task
-- ultimo momento a volte va bene ma solo per cose necessarie come comprare tool o bags"; chose "a tool or bag already
-- affordable") buying something else no longer moves it (B, 2026-12-05: it did). It changes early only to a new tool or
-- bag the tokens already pay (the first such in Ranked), when the kept pick is not such a purchase itself: upgrades,
-- weapons and bag levels never take its place before it is bought. SetPick publishes a pick (QuestSystem: the tool
-- quests' tool).
-- (A, 2026-12-15) an upgrade goes to BestUpgrade, a purchase to BestBuy / BestBuyAt; attr names the one for a nil option
function Advisor.SetPick(player: Player, o: Option?, attr: string?)
	local a = attr or Advisor.PickAttr(o)
	player:SetAttribute(a, Advisor.Key(o))
	if a == "BestBuy" then
		player:SetAttribute("BestBuyAt", Advisor.Purchases(player))
	end
end

local function needed(player: Player, o: Option?): boolean -- a new tool or bag the tokens pay now
	return o ~= nil and (o.Kind == "Tool" or o.Kind == "Bag") and o.Cost <= num(player, "Tokens", 0)
end

-- (A, 2026-12-15) the BEST BUY kept: the rule above, on the purchases (KeepPick's until 2026-12-14)
function Advisor.KeepBuy(player: Player): Option?
	local key = player:GetAttribute("BestBuy")
	local kept = keptOf(player, "BestBuy", Advisor.Options(player))
	if kept and not needed(player, kept) then
		for _, o in Advisor.RankedOf(player, "Buy") do
			if needed(player, o) and Advisor.Key(o) ~= key then
				Advisor.SetPick(player, o, "BestBuy") -- a new tool or bag the tokens pay now: worth the change
				return o
			end
		end
	end
	if kept then
		return kept
	end
	local r = Advisor.RecommendOf(player, "Buy")
	if key ~= Advisor.Key(r) then
		Advisor.SetPick(player, r, "BestBuy")
	end
	return r
end

-- (A, 2026-12-15) the BEST UPGRADE kept until it is bought or no longer an option; a HOT MACHINES level kept from before
-- is dropped once it is not the first (it is first while it is due, FurnaceDue)
function Advisor.KeepUpgrade(player: Player): Option?
	local key = player:GetAttribute("BestUpgrade")
	local kept = keptOf(player, "BestUpgrade", Advisor.Options(player, true))
	if kept and Advisor.Where(kept) == "Furnace" then
		local first = Advisor.RankedOf(player, "Upgrade")[1]
		if first and Advisor.Key(first) ~= Advisor.Key(kept) then
			kept = nil
		end
	end
	if kept then
		return kept
	end
	local r = Advisor.RecommendOf(player, "Upgrade")
	if key ~= Advisor.Key(r) then
		Advisor.SetPick(player, r, "BestUpgrade")
	end
	return r
end

-- both picks kept; returns the BEST BUY (the quest's early "Buy" target)
function Advisor.KeepPick(player: Player): Option?
	Advisor.KeepUpgrade(player)
	return Advisor.KeepBuy(player)
end

-- true once the player owns what the option asked for
function Advisor.Done(player: Player, o: Option): boolean
	if o.Kind == "Tool" then
		return ids(player, "ToolsOwned")[o.Id] ~= nil
	elseif o.Kind == "Bag" then
		-- (B, 2026-12-18) RackV2: a bag option kept from before is done (bags are no longer sold)
		return RACK_V2 or ids(player, "BagsOwned")[o.Id] ~= nil
	elseif o.Kind == "Weapon" then
		return ids(player, "WeaponsOwned")[o.Id] ~= nil
	elseif o.Kind == "Upgrade" then
		return num(player, "Up_" .. o.Id, 1) >= (o.Level or 2)
	elseif o.Kind == "BagLevel" then
		return RACK_V2 or (player:GetAttribute("BagId") == o.Id and num(player, "BagLevel", 1) >= (o.Level or 2))
	end
	return false
end

-- a stable key for an option (the server and the client compare them)
function Advisor.Key(o: Option?): string
	if not o then
		return ""
	end
	return o.Kind .. ":" .. o.Id .. ":" .. tostring(o.Level or 0)
end

return Advisor
