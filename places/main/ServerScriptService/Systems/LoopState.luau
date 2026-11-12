--!strict
-- Server-authoritative money accounting and per-player economy.
-- Invariant: Vault + Carried + InMachines + Burned == Total. Only Burned counts towards the goal.
-- Shared state is mirrored to attributes on ReplicatedStorage.LoopState (created at runtime);
-- player state is mirrored to player attributes BagMoney, BagLevel, BagCapacity, Tokens.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)

type PlayerData = {
	Bag: number, -- money carried ($), counted in the invariant
	Items: { [string]: number }, -- items in the bag by kind (Cash, Gold, Diamond)
	Space: number, -- bag spots used (the bag holds items, not money: user 2026-11-12)
	BagLevel: number,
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

local LoopState = {}

local total = 0 -- set by Init from the vault mountain
local vault = 0
local inMachines = 0
local burned = 0
local completed = false

local playerData: { [Player]: PlayerData } = {}
local stateFolder: Folder? = nil
local dirty = true
local sinceLastPublish = 0
local noticeCounter = 0

local completedListeners: { () -> () } = {}

local function carried(): number
	local sum = 0
	for _, data in playerData do
		sum += data.Bag
	end
	return sum
end

local function publishPlayer(player: Player, data: PlayerData)
	local level = LoopConfig.BagLevels[data.BagLevel]
	player:SetAttribute("BagMoney", data.Bag)
	player:SetAttribute("BagSpace", data.Space)
	player:SetAttribute("BagLevel", data.BagLevel)
	player:SetAttribute("BagCapacity", level.Capacity)
	player:SetAttribute("Tokens", data.Tokens)
	player:SetAttribute("Gems", data.Gems)
	player:SetAttribute("Tool", data.Tool)
	player:SetAttribute("UpgradeCount", data.UpgradeCount)
	-- every upgrade: its level (Up_<Id>) and, for general upgrades and the equipped tool's, its stat value
	for id, def in UPGRADE_DEFS do
		local lv = data.Levels[id] or 1
		player:SetAttribute("Up_" .. id, lv)
		local tool = UPGRADE_TOOL[id]
		if not tool or tool == data.Tool then
			player:SetAttribute(def.Stat, def.Levels[lv].Value)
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
end

function LoopState.Init(totalMoney: number)
	total = totalMoney
	vault = totalMoney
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
	local data: PlayerData = { Bag = 0, Items = { Cash = 0, Gold = 0, Diamond = 0 }, Space = 0, BagLevel = 1, Tokens = 0, TokenCarry = 0, Gems = 0, Tool = LoopConfig.Upgrades.DefaultTool, Levels = {}, UpgradeCount = 0 }
	playerData[player] = data
	publishPlayer(player, data)
end

-- Money still in a leaving player's bag goes back to the vault, so it is never lost unburned.
-- Returns the amount returned (the caller puts the matching bundles back on the mountain).
function LoopState.RemovePlayer(player: Player): number
	local data = playerData[player]
	if not data then
		return 0
	end
	local returned = data.Bag
	vault += returned
	playerData[player] = nil
	dirty = true
	return returned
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
	return LoopConfig.BagLevels[data.BagLevel].Capacity
end

function LoopState.GetVault(): number
	return vault
end

function LoopState.GetTotal(): number
	return total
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

-- Player's bag -> a machine's queue. Returns the amount actually moved.
function LoopState.MoveBagToMachine(player: Player, maxAmount: number): number
	-- whole items only: everything if it fits, otherwise the most valuable items that fit in maxAmount
	local data = playerData[player]
	if not data or maxAmount <= 0 or data.Bag <= 0 then
		return 0
	end
	local amount = 0
	if data.Bag <= maxAmount then
		amount = data.Bag
		data.Items = { Cash = 0, Gold = 0, Diamond = 0 }
		data.Space = 0
	else
		for _, kind in ITEM_ORDER do
			local have = data.Items[kind] or 0
			local n = math.min(have, math.floor((maxAmount - amount) / ITEM_VALUE[kind]))
			if n > 0 then
				data.Items[kind] = have - n
				data.Space -= n * ITEM_SPOTS[kind]
				amount += n * ITEM_VALUE[kind]
			end
		end
		if amount <= 0 then
			return 0
		end
	end
	data.Bag -= amount
	inMachines += amount
	publishPlayer(player, data)
	dirty = true
	return amount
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

-- A stat's current value for this player: general upgrades, or the equipped tool's upgrades.
function LoopState.GetStat(player: Player, stat: string, fallback: number?): number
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

function LoopState.SetBagLevel(player: Player, level: number)
	local data = playerData[player]
	if not data then
		return
	end
	data.BagLevel = level
	data.UpgradeCount += 1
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
