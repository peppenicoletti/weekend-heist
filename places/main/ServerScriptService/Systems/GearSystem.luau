--!strict
-- GearSystem (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the Black Market's EQUIPMENT on the server.
-- Unlocks (Shared/GearConfig) are bought once with gems in the lobby and kept in the save (Systems/PlayerData Gear).
--   * Request(player, "Buy", id): lobby only (InLobby), loaded data that can be saved, one request at a time and a few a
--     second, not owned yet, enough gems. The gems are taken and the unlock written in one step (nothing yields between the
--     checks and the writes), then the profile is saved at once.
--   * Owns(player, id): the racks' check (ToolSystem, LoopState, WeaponSystem): an item without its unlock cannot be bought
--     in the match. Studio only: ReplicatedStorage attribute DevAllGear = true unlocks everything for everyone.
--   * Published on the player: attribute Gear = "id,id" (the cards and the rack prompts read it).
-- Remotes/BlackMarket (made by ServerScriptService/BlackMarketService): client -> server ("Buy", id); server -> client
-- ("Result", ok, text, id).
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool Capacity - Design;
-- user 2026-12-18: the bags are removed, "ROYAL VAULT owners get the 1,250 gems back") Shared/ReleaseFlags.RackV2 only
-- (off: nothing below runs): a retired item (GearConfig.Retired: the ROYAL VAULT) is never sold or unlocked here, and
-- RefundRetired gives its owners its gems back once (PlayerData.RefundRoyalVault: the gems and the RoyalVaultRefund flag in
-- one step, then one SaveNow), with the notice ROYAL VAULT REFUNDED: +1,250 GEMS. It runs when the save loads (Init).
-- The unlock stays in the save (Gear keeps RoyalVault).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GearConfig = require(ReplicatedStorage.Shared.GearConfig)
local PlayerData = require(script.Parent.PlayerData)
local LoopState = require(script.Parent.LoopState)
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true -- (B, 2026-12-18)

local GearSystem = {}

local IS_STUDIO = RunService:IsStudio()
local remote: RemoteEvent? = nil
local busy: { [Player]: boolean } = {}
local lastAsk: { [Player]: number } = {}

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: a retired item's gems back to its owners, once (see the header)
local refunding: { [Player]: boolean } = {}
function GearSystem.RefundRetired(player: Player)
	if not RACK_V2 or refunding[player] or not PlayerData.CanSpend(player) then
		return
	end
	local g = GearConfig.ById.RoyalVault
	if not g or not GearConfig.IsRetired(g.Id) or not PlayerData.HasGear(player, g.Id) then
		return
	end
	refunding[player] = true
	local got = PlayerData.RefundRoyalVault(player, g.Gems)
	if got <= 0 then
		refunding[player] = nil
		return
	end
	task.spawn(function()
		PlayerData.SaveNow(player) -- the gems and the flag, in one write (a failed write: the next save carries both)
		-- the notice once the player sees a HUD (the gems are counted: LoopState shows them as soon as it has the player)
		local stop = os.clock() + 30
		while player.Parent and not LoopState.GetPlayer(player) and os.clock() < stop do
			task.wait(0.5)
		end
		task.wait(3)
		if player.Parent then
			LoopState.Notify(player, string.format("%s REFUNDED: +%s GEMS", g.Name, (tostring(got):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))), "good")
		end
		refunding[player] = nil
	end)
end

function GearSystem.Init(r: RemoteEvent)
	remote = r
	if RACK_V2 then -- (B, 2026-12-18) the ROYAL VAULT refund, when the save is loaded
		PlayerData.OnLoaded(function(player: Player)
			GearSystem.RefundRetired(player)
		end)
	end
end

function GearSystem.Owns(player: Player, id: string): boolean
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevAllGear") == true then
		return true
	end
	return PlayerData.HasGear(player, id)
end

-- is this item a Black Market one (its rack pad needs the unlock)?
function GearSystem.IsGear(id: any): boolean
	return typeof(id) == "string" and GearConfig.ById[id] ~= nil
end

function GearSystem.Publish(player: Player)
	local list = {}
	for _, g in GearConfig.Items do
		if GearSystem.Owns(player, g.Id) then
			table.insert(list, g.Id)
		end
	end
	player:SetAttribute("Gear", table.concat(list, ","))
end

local function reply(player: Player, ok: boolean, text: string, id: string?)
	local r = remote
	if r and player.Parent then
		r:FireClient(player, "Result", ok, text, id)
	end
end

function GearSystem.Request(player: Player, action: unknown, id: unknown)
	if typeof(action) ~= "string" or typeof(id) ~= "string" or #id > 32 then
		return
	end
	local now = os.clock()
	if busy[player] or now - (lastAsk[player] or 0) < 0.3 then
		reply(player, false, "One moment...", id)
		return
	end
	lastAsk[player] = now
	local g = GearConfig.ById[id]
	if not g or action ~= "Buy" then
		reply(player, false, "Unknown item", id)
		return
	end
	if player:GetAttribute("InLobby") ~= true then
		reply(player, false, "The Black Market only sells in the lobby", id)
		return
	end
	local mode = PlayerData.Mode(player)
	if mode == "Loading" then
		reply(player, false, "Your data is still loading", id)
		return
	elseif not PlayerData.CanSpend(player) then
		reply(player, false, "Saving is not available: try again later", id)
		return
	end
	if PlayerData.HasGear(player, id) then
		reply(player, false, "You already own it", id)
		return
	end
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: a retired item (the ROYAL VAULT, a bag) is not sold any more
	if RACK_V2 and GearConfig.IsRetired(id) then
		reply(player, false, "The " .. g.Name .. " is no longer sold", id)
		return
	end
	-- the gems and the unlock change in the same step
	if not LoopState.TrySpendGems(player, g.Gems) then
		reply(player, false, string.format("You need %d gems", g.Gems), id)
		return
	end
	PlayerData.AddGear(player, id)
	GearSystem.Publish(player)
	reply(player, true, g.Name .. " unlocked! Buy it in the heist after the " .. g.AfterName, id)
	busy[player] = true
	task.spawn(function()
		PlayerData.Save(player)
		busy[player] = nil
	end)
end

function GearSystem.Forget(player: Player)
	busy[player] = nil
	lastAsk[player] = nil
	refunding[player] = nil -- (B, 2026-12-18) RACK V2
end

return GearSystem
