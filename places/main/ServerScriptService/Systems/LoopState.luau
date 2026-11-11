--!strict
-- Server-authoritative money accounting and per-player economy.
-- Invariant: Vault + Carried + InMachines + Burned == Total. Only Burned counts towards the goal.
-- Shared state is mirrored to attributes on ReplicatedStorage.LoopState (created at runtime);
-- player state is mirrored to player attributes BagMoney, BagLevel, BagCapacity, Tokens.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)

type PlayerData = {
	Bag: number,
	BagLevel: number,
	Tokens: number,
}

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
	player:SetAttribute("BagLevel", data.BagLevel)
	player:SetAttribute("BagCapacity", level.Capacity)
	player:SetAttribute("Tokens", data.Tokens)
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
	local data: PlayerData = { Bag = 0, BagLevel = 1, Tokens = 0 }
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
function LoopState.TakeFromVault(player: Player, amount: number): number
	local data = playerData[player]
	if not data or amount <= 0 then
		return 0
	end
	local free = LoopState.GetBagCapacity(player) - data.Bag
	local take = math.min(amount, free, vault)
	if take <= 0 then
		return 0
	end
	vault -= take
	data.Bag += take
	publishPlayer(player, data)
	dirty = true
	return take
end

-- Player's bag -> a machine's queue. Returns the amount actually moved.
function LoopState.MoveBagToMachine(player: Player, maxAmount: number): number
	local data = playerData[player]
	if not data or maxAmount <= 0 then
		return 0
	end
	local amount = math.min(data.Bag, maxAmount)
	if amount <= 0 then
		return 0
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

-- Every player currently in the server receives the same amount.
function LoopState.GiveTokensToAll(amount: number)
	if amount <= 0 then
		return
	end
	for player, data in playerData do
		data.Tokens += amount
		publishPlayer(player, data)
	end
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
