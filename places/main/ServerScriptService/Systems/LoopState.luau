--!strict
-- Server-authoritative money accounting and per-player economy.
-- Invariant: Vault + Carried + InMachines + Burned == Total. Only Burned counts towards the goal.
-- The same split is also published in items (TotalItems, VaultItems, CarriedItems, ItemsInMachines, BurnedItems; a
-- bundle, a gold bar and a diamond count one each). The HUD shows those (user 2026-11-13: the vault in items, not $).
-- Shared state is mirrored to attributes on ReplicatedStorage.LoopState (created at runtime);
-- player state is mirrored to player attributes BagMoney, BagLevel, BagCapacity, Tokens; bags (user 2026-11-14): BagId (the
-- equipped bag), BagsOwned ("Id:level,..." in ladder order) and BagLevel (the equipped bag's level).
-- World events (Agent B, 2026-11-16): loose loot (stolen by guards / dropped on the floor) counts as Carried; see
-- StealFromBag, LootToBag, LootToVault and AddCurrency near the end.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)

type PlayerData = {
	Bag: number, -- money carried ($), counted in the invariant
	Items: { [string]: number }, -- items in the bag by kind (Cash, Gold, Diamond)
	Space: number, -- bag spots used (the bag holds items, not money: user 2026-11-12)
	BagId: string, -- equipped bag (LoopConfig.Bags; user 2026-11-14)
	BagsOwned: { [string]: boolean },
	BagLevels: { [string]: number }, -- bag id -> capacity level (1 = base)
	Tokens: number,
	TokenCarry: number, -- fraction of a token not yet paid (token bonus)
	Gems: number, -- [Placeholder] second currency; no source yet (user 2026-11-12), shown on the HUD
	Tool: string, -- equipped tool (its upgrades are in LoopConfig.Upgrades.Tools[Tool])
	Levels: { [string]: number }, -- upgrade id -> level (1 = base)
	UpgradeCount: number, -- purchases so far (also bag), for effects such as the upgrade machine
}

-- upgrade id -> definition (and its tool name for tool upgrades)
local UPGRADE_DEFS: { [string]: any } = {}
local UPGRADE_TOOL: { [string]: string } = {}
for _, def in LoopConfig.Upgrades.General do
	UPGRADE_DEFS[def.Id] = def
end
for toolName, tool in LoopConfig.Upgrades.Tools do
	for _, def in tool.Upgrades do
		UPGRADE_DEFS[def.Id] = def
		UPGRADE_TOOL[def.Id] = toolName
	end
end

-- bags by id, in ladder order (user 2026-11-14)
local BAG_DEFS: { [string]: any } = {}
local BAG_ORDER: { string } = {}
for _, def in LoopConfig.Bags do
	BAG_DEFS[def.Id] = def
	table.insert(BAG_ORDER, def.Id)
end

local LoopState = {}

local total = 0 -- set by Init from the vault mountain
local vault = 0
local inMachines = 0
local burned = 0
local completed = false
local totalItems = 0 -- items in the full mountain (Init)
local vaultItems = 0 -- items still on the mountain (VaultSystem pushes it)
local machineItems = 0 -- items still inside the machines, as their own counters show them (MachineSystem pushes it)

local playerData: { [Player]: PlayerData } = {}
local stateFolder: Folder? = nil
local dirty = true
local sinceLastPublish = 0
local noticeCounter = 0

local completedListeners: { () -> () } = {}

-- Loose loot (Agent B, 2026-11-16, world events, record B-2026-11-16-world-events): money out of every bag but not back in
-- the vault yet: carried by a guard after a theft, or lying on the floor (a KO'd guard's sack, the bag of a player who is
-- out of the game). It counts as Carried, so Vault + Carried + InMachines + Burned == Total still holds.
local looseMoney = 0
local looseItems: { [string]: number } = { Cash = 0, Gold = 0, Diamond = 0 }

local function carried(): number
	local sum = looseMoney
	for _, data in playerData do
		sum += data.Bag
	end
	return sum
end

local function carriedItems(): number
	local sum = 0
	for _, n in looseItems do
		sum += n
	end
	for _, data in playerData do
		for _, n in data.Items do
			sum += n
		end
	end
	return sum
end

-- Developer override (user 2026-11-12): a bigger bag for the owner's account, for testing. Studio only, so live players
-- are never affected. UserId -> bag capacity in item spots.
local DEV_BAG_CAPACITY: { [number]: number } = {
	[3589758511] = 20_000, -- pep_penicoletti (user 2026-11-13: 20k for testing; was 500)
}
-- Stat overrides for testing (user 2026-11-12), same rules: owner's account, Studio only. UserId -> { Stat = value }.
local DEV_STATS: { [number]: { [string]: number } } = {
	[3589758511] = { GrabBundles = 3, GrabCooldown = 0.3 }, -- pep_penicoletti
}
-- Starting tokens (user 2026-11-13): owner's account ONLY, in Studio AND on live servers (user to Agent B: "permanently,
-- only my account"). Every other player starts at 0. Tokens are not saved yet, so this is the amount at every join.
-- UserId -> tokens.
local DEV_START_TOKENS: { [number]: number } = {
	[529768893] = 50_000, -- Dkezo (the user's own account, user 2026-11-13: "my account is Dkezo, not pep_penicoletti")
}
-- Studio playtests run as the account logged into Studio, Kristo_fermici (user 2026-11-13: tokens in Studio playtests too).
-- Studio only: on live servers this account starts at 0 like everyone else.
local STUDIO_START_TOKENS: { [number]: number } = {
	[3589751967] = 50_000, -- Kristo_fermici
	[3589758511] = 200_000, -- pep_penicoletti (Agent A's user, 2026-11-13: "io sono pep_penicoletti"; Studio only; 200k for testing, was 50k)
}
local IS_STUDIO = game:GetService("RunService"):IsStudio()
local function devStats(player: Player): { [string]: number }?
	return if IS_STUDIO then DEV_STATS[player.UserId] else nil
end
-- a bag's capacity at its level for this player (the equipped one by default)
local function capacityOf(data: PlayerData, id: string): number
	local def = BAG_DEFS[id] or BAG_DEFS[LoopConfig.DefaultBag]
	return def.Capacity[data.BagLevels[id] or 1] or def.Capacity[1]
end
local function bagCapacity(player: Player, data: PlayerData): number
	local capacity = capacityOf(data, data.BagId)
	local dev = if IS_STUDIO then DEV_BAG_CAPACITY[player.UserId] else nil
	return if dev then math.max(capacity, dev) else capacity
end
local function ownedText(data: PlayerData): string
	local list = {}
	for _, id in BAG_ORDER do
		if data.BagsOwned[id] then
			table.insert(list, id .. ":" .. (data.BagLevels[id] or 1))
		end
	end
	return table.concat(list, ",")
end

-- Values last written per player (Agent A, 2026-11-13, performance audit): a publish (every grab, deposit, payout...)
-- writes only the attributes that changed instead of all of them (about 50), and a dev override is applied before the
-- write, so a stat no longer flips to its base value and back on every publish. Only publishPlayer writes these names.
local published: { [Player]: { [string]: any } } = {}
local UP_NAME: { [string]: string } = {}
for id in UPGRADE_DEFS do
	UP_NAME[id] = "Up_" .. id
end
local function set(player: Player, cache: { [string]: any }, name: string, value: any)
	if cache[name] ~= value then
		cache[name] = value
		player:SetAttribute(name, value)
	end
end

local function publishPlayer(player: Player, data: PlayerData)
	local cache = published[player]
	if not cache then
		cache = {}
		published[player] = cache
	end
	set(player, cache, "BagMoney", data.Bag)
	set(player, cache, "BagSpace", data.Space)
	set(player, cache, "BagCash", data.Items.Cash or 0)
	set(player, cache, "BagGold", data.Items.Gold or 0)
	set(player, cache, "BagDiamond", data.Items.Diamond or 0)
	set(player, cache, "BagId", data.BagId)
	set(player, cache, "BagsOwned", ownedText(data))
	set(player, cache, "BagLevel", data.BagLevels[data.BagId] or 1)
	set(player, cache, "BagCapacity", bagCapacity(player, data))
	set(player, cache, "Tokens", data.Tokens)
	set(player, cache, "Gems", data.Gems)
	set(player, cache, "Tool", data.Tool)
	set(player, cache, "UpgradeCount", data.UpgradeCount)
	-- every upgrade: its level (Up_<Id>) and, for general upgrades and the equipped tool's, its stat value
	local dev = devStats(player)
	for id, def in UPGRADE_DEFS do
		local lv = data.Levels[id] or 1
		set(player, cache, UP_NAME[id], lv)
		local tool = UPGRADE_TOOL[id]
		if not tool or tool == data.Tool then
			local value = def.Levels[lv].Value
			if dev and dev[def.Stat] ~= nil then
				value = dev[def.Stat]
			end
			set(player, cache, def.Stat, value)
		end
	end
	if dev then
		for stat, value in dev do
			set(player, cache, stat, value)
		end
	end
end

local function publishShared()
	local folder = stateFolder
	if not folder then
		return
	end
	folder:SetAttribute("Total", total)
	folder:SetAttribute("Vault", vault)
	folder:SetAttribute("Carried", carried())
	folder:SetAttribute("InMachines", inMachines)
	folder:SetAttribute("Burned", burned)
	folder:SetAttribute("Completed", completed)
	-- in items; burned items are what is left over, so the four always add up to the total
	local carriedNow = carriedItems()
	folder:SetAttribute("TotalItems", totalItems)
	folder:SetAttribute("VaultItems", vaultItems)
	folder:SetAttribute("CarriedItems", carriedNow)
	folder:SetAttribute("ItemsInMachines", machineItems)
	folder:SetAttribute("BurnedItems", math.max(0, totalItems - vaultItems - carriedNow - machineItems))
end

-- totalMoney and totalItems: what VaultSystem.Init built (its two return values)
function LoopState.Init(totalMoney: number, totalItemCount: number?)
	total = totalMoney
	vault = totalMoney
	totalItems = totalItemCount or 0
	vaultItems = totalItems
	local folder = Instance.new("Folder")
	folder.Name = "LoopState"
	stateFolder = folder
	publishShared()
	folder.Parent = ReplicatedStorage
end

-- Called from Heartbeat: pushes shared numbers at most every PublishInterval.
function LoopState.Flush(dt: number)
	sinceLastPublish += dt
	if dirty and sinceLastPublish >= LoopConfig.PublishInterval then
		dirty = false
		sinceLastPublish = 0
		publishShared()
	end
end

function LoopState.AddPlayer(player: Player)
	if playerData[player] then
		return
	end
	local data: PlayerData = { Bag = 0, Items = { Cash = 0, Gold = 0, Diamond = 0 }, Space = 0, BagId = LoopConfig.DefaultBag, BagsOwned = { [LoopConfig.DefaultBag] = true }, BagLevels = {}, Tokens = DEV_START_TOKENS[player.UserId] or (if IS_STUDIO then STUDIO_START_TOKENS[player.UserId] else nil) or 0, TokenCarry = 0, Gems = 0, Tool = LoopConfig.Upgrades.DefaultTool, Levels = {}, UpgradeCount = 0 }
	playerData[player] = data
	publishPlayer(player, data)
end

-- Money still in a leaving player's bag goes back to the vault, so it is never lost unburned.
-- Returns the amount returned and the bag's items by kind (the caller puts those items back on the mountain).
function LoopState.RemovePlayer(player: Player): (number, { [string]: number })
	local data = playerData[player]
	if not data then
		return 0, {}
	end
	local returned = data.Bag
	local returnedItems = table.clone(data.Items)
	vault += returned
	playerData[player] = nil
	published[player] = nil
	dirty = true
	return returned, returnedItems
end

function LoopState.GetPlayer(player: Player): PlayerData?
	return playerData[player]
end

-- bag items: value and spots per kind
local ITEM_VALUE = { Cash = LoopConfig.BundleValue, Gold = LoopConfig.Gold.Value, Diamond = LoopConfig.Diamond.Value }
local ITEM_SPOTS = { Cash = 1, Gold = LoopConfig.Gold.Spots or 1, Diamond = LoopConfig.Diamond.Spots or 1 }
local ITEM_ORDER = { "Diamond", "Gold", "Cash" }

function LoopState.ItemSpots(kind: string): number
	return ITEM_SPOTS[kind] or 1
end

-- free bag spots
function LoopState.GetBagFree(player: Player): number
	local data = playerData[player]
	if not data then
		return 0
	end
	return LoopState.GetBagCapacity(player) - data.Space
end

-- bag capacity in item spots
function LoopState.GetBagCapacity(player: Player): number
	local data = playerData[player]
	if not data then
		return 0
	end
	return bagCapacity(player, data)
end

function LoopState.GetVault(): number
	return vault
end

function LoopState.GetTotal(): number
	return total
end

-- item counts pushed by the systems that own them (Agent A, 2026-11-13: the vault bar counts items)
function LoopState.SetVaultItems(n: number)
	if n ~= vaultItems then
		vaultItems = n
		dirty = true
	end
end

function LoopState.SetItemsInMachines(n: number)
	if n ~= machineItems then
		machineItems = n
		dirty = true
	end
end

function LoopState.IsCompleted(): boolean
	return completed
end

-- Vault -> player's bag. Returns the amount actually moved.
function LoopState.TakeFromVault(player: Player, items: { [string]: number } | number): number
	-- items: count per kind ({ Cash = n, Gold = n, Diamond = n }); a number means that much money in bundles (tests)
	local data = playerData[player]
	if not data then
		return 0
	end
	if type(items) == "number" then
		items = { Cash = math.floor(items / LoopConfig.BundleValue) }
	end
	local money, spots = 0, 0
	for kind, n in items do
		money += (ITEM_VALUE[kind] or 0) * n
		spots += (ITEM_SPOTS[kind] or 1) * n
	end
	if money <= 0 or money > vault or spots > LoopState.GetBagFree(player) then
		return 0
	end
	vault -= money
	data.Bag += money
	data.Space += spots
	for kind, n in items do
		data.Items[kind] = (data.Items[kind] or 0) + n
	end
	publishPlayer(player, data)
	dirty = true
	return money
end

-- Player's bag -> a machine's queue, at most maxItems items: the machine's free room, counted in items (a gold bar or a
-- diamond is one item like a bundle, user 2026-11-13). Everything if it fits; otherwise a share of every kind in
-- proportion to the bag (the leftover places go to the largest remainders), so the furnace takes a natural mix instead
-- of only the most valuable items. Returns the money moved and the items moved by kind.
function LoopState.MoveBagToMachine(player: Player, maxItems: number): (number, { [string]: number })
	local data = playerData[player]
	local movedItems = { Cash = 0, Gold = 0, Diamond = 0 }
	if not data or maxItems < 1 or data.Bag <= 0 then
		return 0, movedItems
	end
	local count = 0
	for _, n in data.Items do
		count += n
	end
	local amount = 0
	if count <= maxItems then
		amount = data.Bag
		for kind, n in data.Items do movedItems[kind] = n end
		data.Items = { Cash = 0, Gold = 0, Diamond = 0 }
		data.Space = 0
	else
		local take = math.floor(maxItems)
		local rest: { [string]: number } = {}
		local used = 0
		for _, kind in ITEM_ORDER do
			local exact = (data.Items[kind] or 0) * take / count
			local n = math.floor(exact)
			movedItems[kind] = n
			rest[kind] = exact - n
			used += n
		end
		local byRest = table.clone(ITEM_ORDER)
		table.sort(byRest, function(a, b)
			return rest[a] > rest[b]
		end)
		for _, kind in byRest do
			if used >= take then
				break
			end
			if rest[kind] > 0 then
				movedItems[kind] += 1
				used += 1
			end
		end
		for kind, n in movedItems do
			if n > 0 then
				data.Items[kind] -= n
				data.Space -= n * ITEM_SPOTS[kind]
				amount += n * ITEM_VALUE[kind]
			end
		end
		if amount <= 0 then
			return 0, movedItems
		end
	end
	data.Bag -= amount
	inMachines += amount
	publishPlayer(player, data)
	dirty = true
	return amount, movedItems
end

-- Machine queue -> burned. Integer amounts only, so Burned can reach Total exactly.
function LoopState.Burn(amount: number)
	if amount <= 0 then
		return
	end
	amount = math.min(amount, inMachines)
	inMachines -= amount
	burned += amount
	dirty = true
	if not completed and burned >= total then
		completed = true
		publishShared()
		for _, listener in completedListeners do
			task.spawn(listener)
		end
	end
end

-- Every player currently in the server receives the same base amount, times their own TokenBonus.
-- Fractions are kept per player and paid out once they add up to a whole token.
function LoopState.GiveTokensToAll(amount: number)
	if amount <= 0 then
		return
	end
	for player, data in playerData do
		local total = amount * LoopState.GetStat(player, "TokenBonus", 1) + data.TokenCarry
		local whole = math.floor(total + 1e-9)
		data.TokenCarry = total - whole
		data.Tokens += whole
		publishPlayer(player, data)
	end
end

-- Upgrade definitions and levels ------------------------------------------------------------------
function LoopState.FindUpgrade(id: string): (any?, string?)
	return UPGRADE_DEFS[id], UPGRADE_TOOL[id]
end

function LoopState.GetUpgradeLevel(player: Player, id: string): number
	local data = playerData[player]
	return if data then data.Levels[id] or 1 else 1
end

function LoopState.SetUpgradeLevel(player: Player, id: string, level: number)
	local data = playerData[player]
	if not data then
		return
	end
	data.Levels[id] = level
	data.UpgradeCount += 1
	publishPlayer(player, data)
end

function LoopState.GetTool(player: Player): string
	local data = playerData[player]
	return if data then data.Tool else LoopConfig.Upgrades.DefaultTool
end

-- Equips a tool (Agent B, 2026-11-12): the Hand or one of ReplicatedStorage.Shared.Tools.ToolConfig's tools.
-- Ownership is checked by the caller (ToolSystem). Publishes Tool and the equipped tool's upgrade stats.
function LoopState.SetTool(player: Player, tool: string)
	local data = playerData[player]
	if not data or data.Tool == tool then
		return
	end
	data.Tool = tool
	publishPlayer(player, data)
end

-- A stat's current value for this player: general upgrades, or the equipped tool's upgrades.
function LoopState.GetStat(player: Player, stat: string, fallback: number?): number
	local dev = devStats(player)
	if dev and dev[stat] then
		return dev[stat]
	end
	local data = playerData[player]
	if data then
		for id, def in UPGRADE_DEFS do
			if def.Stat == stat then
				local tool = UPGRADE_TOOL[id]
				if not tool or tool == data.Tool then
					return def.Levels[data.Levels[id] or 1].Value
				end
			end
		end
	end
	return fallback or 0
end

function LoopState.TrySpendTokens(player: Player, cost: number): boolean
	local data = playerData[player]
	if not data or data.Tokens < cost then
		return false
	end
	data.Tokens -= cost
	publishPlayer(player, data)
	return true
end

-- the equipped bag's capacity level
function LoopState.SetBagLevel(player: Player, level: number)
	local data = playerData[player]
	if not data then
		return
	end
	data.BagLevels[data.BagId] = level
	data.UpgradeCount += 1
	publishPlayer(player, data)
end

-- the equipped bag: its definition (LoopConfig.Bags) and level
function LoopState.GetBag(player: Player): (any, number)
	local data = playerData[player]
	local id = if data then data.BagId else LoopConfig.DefaultBag
	return BAG_DEFS[id], if data then data.BagLevels[id] or 1 else 1
end

-- BAG zone rack (user 2026-11-14, BagService): buys a bag (tokens) and equips it, or equips one already owned. A bag
-- that cannot hold what is carried now is not equipped (bought, it waits on the rack).
function LoopState.BuyOrEquipBag(player: Player, id: string)
	local data = playerData[player]
	local def = BAG_DEFS[id]
	if not data or not def then
		return
	end
	if not data.BagsOwned[id] then
		if data.Tokens < def.Cost then
			LoopState.Notify(player, string.format("Need %d tokens for the %s", def.Cost, def.Name))
			return
		end
		data.Tokens -= def.Cost
		data.BagsOwned[id] = true
		data.UpgradeCount += 1
		if data.Space <= capacityOf(data, id) then
			data.BagId = id
		end
		publishPlayer(player, data)
		if data.BagId == id then
			LoopState.Notify(player, string.format("%s bought: holds %d items", def.Name, capacityOf(data, id)))
		else
			LoopState.Notify(player, string.format("%s bought: empty your bag, then equip it here", def.Name))
		end
		return
	end
	if data.BagId == id then
		return
	end
	if data.Space > capacityOf(data, id) then
		LoopState.Notify(player, string.format("Empty your bag first: the %s holds %d items", def.Name, capacityOf(data, id)))
		return
	end
	data.BagId = id
	publishPlayer(player, data)
	LoopState.Notify(player, def.Name .. " equipped")
end

-- ===== World events (Agent B, 2026-11-16, record B-2026-11-16-world-events): loose loot and event rewards =====

-- A player's bag -> loose loot: `share` of its items (1 = everything; at least one item when the bag is not empty), a
-- share of every kind in proportion (largest remainders, like MoveBagToMachine). Returns the money and items taken.
function LoopState.StealFromBag(player: Player, share: number): (number, { [string]: number })
	local data = playerData[player]
	local taken = { Cash = 0, Gold = 0, Diamond = 0 }
	if not data or data.Bag <= 0 then
		return 0, taken
	end
	local count = 0
	for _, n in data.Items do
		count += n
	end
	if count <= 0 then
		return 0, taken
	end
	local want = math.clamp(math.ceil(count * share), 1, count)
	local rest: { [string]: number } = {}
	local used = 0
	for _, kind in ITEM_ORDER do
		local exact = (data.Items[kind] or 0) * want / count
		local n = math.floor(exact)
		taken[kind] = n
		rest[kind] = exact - n
		used += n
	end
	local byRest = table.clone(ITEM_ORDER)
	table.sort(byRest, function(a, b)
		return rest[a] > rest[b]
	end)
	for _, kind in byRest do
		if used >= want then
			break
		end
		if rest[kind] > 0 and (data.Items[kind] or 0) > taken[kind] then
			taken[kind] += 1
			used += 1
		end
	end
	local money = 0
	for kind, n in taken do
		if n > 0 then
			data.Items[kind] -= n
			data.Space -= n * ITEM_SPOTS[kind]
			money += n * ITEM_VALUE[kind]
			looseItems[kind] += n
		end
	end
	data.Bag -= money
	looseMoney += money
	publishPlayer(player, data)
	dirty = true
	return money, taken
end

-- Loose loot -> a player's bag: as much of `items` (counts by kind) as fits, the most valuable first. Returns the money and
-- the items moved (the caller keeps the rest on the floor).
function LoopState.LootToBag(player: Player, items: { [string]: number }): (number, { [string]: number })
	local data = playerData[player]
	local moved = { Cash = 0, Gold = 0, Diamond = 0 }
	if not data then
		return 0, moved
	end
	local free = LoopState.GetBagFree(player)
	local money = 0
	for _, kind in ITEM_ORDER do
		local spots = ITEM_SPOTS[kind] or 1
		local n = math.min(items[kind] or 0, looseItems[kind] or 0, math.floor(free / spots))
		if n > 0 then
			moved[kind] = n
			free -= n * spots
			data.Items[kind] = (data.Items[kind] or 0) + n
			data.Space += n * spots
			looseItems[kind] -= n
			money += n * ITEM_VALUE[kind]
		end
	end
	if money > 0 then
		data.Bag += money
		looseMoney -= money
		publishPlayer(player, data)
		dirty = true
	end
	return money, moved
end

-- Loose loot -> the vault (nobody took it back). Returns the money; the caller puts the same items back on the mountain
-- with VaultSystem.Restore(money, items).
function LoopState.LootToVault(items: { [string]: number }): number
	local money = 0
	for kind, n in items do
		local m = math.min(n, looseItems[kind] or 0)
		if m > 0 then
			looseItems[kind] -= m
			money += m * (ITEM_VALUE[kind] or 0)
		end
	end
	looseMoney -= money
	vault += money
	dirty = true
	return money
end

-- Event rewards (rains, guard KO, juggernaut): flat amounts, no Token Bonus.
function LoopState.AddCurrency(player: Player, tokens: number, gems: number)
	local data = playerData[player]
	if not data then
		return
	end
	data.Tokens += math.max(0, math.floor(tokens))
	data.Gems += math.max(0, math.floor(gems))
	publishPlayer(player, data)
end

-- Short feedback text for one player's HUD (no remotes needed).
function LoopState.Notify(player: Player, text: string)
	noticeCounter += 1
	player:SetAttribute("Notice", text)
	player:SetAttribute("NoticeId", noticeCounter)
end

function LoopState.OnCompleted(listener: () -> ())
	table.insert(completedListeners, listener)
end

-- Debug/test helper: checks the money invariant.
function LoopState.CheckInvariant(): (boolean, { [string]: number })
	local snapshot = {
		Total = total,
		Vault = vault,
		Carried = carried(),
		InMachines = inMachines,
		Burned = burned,
	}
	local ok = snapshot.Vault + snapshot.Carried + snapshot.InMachines + snapshot.Burned == total
	return ok, snapshot
end

return LoopState
