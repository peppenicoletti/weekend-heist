--!strict
-- RackShopService (Agent A, 2026-11-17, user: tools and bags are bought from a window, not at the pad).
-- Remote Remotes/RackShop, client -> server: (kind "Tool" | "Bag", id). The window (StarterPlayerScripts.RackShop) only
-- asks. Checked here: a known id, the player standing at that rack, not spamming. The price, the tokens and the order
-- rule (the item before must be owned) are checked by ToolSystem.BuyOrEquip and LoopState.BuyOrEquipBag, which answer
-- with a notice and the player's attributes (ToolsOwned, Tool, BagsOwned, BagId, Tokens).
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: this is the one buy path of the racks; the client's
-- rack viewer (StarterPlayerScripts/RackViewer) asks here for kind "Tool" and the new kind "Weapon" (the ARMORY:
-- WeaponSystem.BuyOrEquip, which checks the order, the Black Market unlock, the tutorial and the price), and kind "Bag"
-- is refused (no bags). Off (live today): "Tool" and "Bag" only, as before.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local ToolConfig = require(ReplicatedStorage.Shared.Tools.ToolConfig)
local systems = script.Parent:WaitForChild("Systems")
local LoopState = require(systems:WaitForChild("LoopState"))
local ToolSystem = require(systems:WaitForChild("ToolSystem"))

local casino = require(ReplicatedStorage.Shared.MapRoot).Await() -- (B, 2026-12-17, Christmas XU-02) the mounted map (MapBoot)
local rackShop = Instance.new("RemoteEvent")
rackShop.Name = "RackShop"
rackShop.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local bagIds: { [string]: boolean } = {}
for _, def in LoopConfig.Bags do
	bagIds[def.Id] = true
end

local RACKS: { [string]: string } = { Tool = "ToolRack", Bag = "BagRack" }
local RACK_V2 = (require(ReplicatedStorage.Shared.ReleaseFlags) :: any).RackV2 == true
if RACK_V2 then
	RACKS.Bag = nil -- (B, 2026-12-18, RackV2) no bags
	RACKS.Weapon = "ArmoryRack"
end
local RATE_LIMIT = 0.3 -- seconds between two requests of one player

-- the player stands at the rack: within InteractRange of one of its pads' prompt spots (Agent A, 2026-12-24: under RackV2
-- the prompts reach LoopConfig.RackReach, and this 5 more for lag)
local REACH = if RACK_V2 then LoopConfig.RackReach + 5 else LoopConfig.InteractRange
local function atRack(player: Player, rackName: string): boolean
	local rack = casino:FindFirstChild(rackName)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not rack or not root or not root:IsA("BasePart") then
		return false
	end
	for _, pad in rack:GetChildren() do
		if pad:IsA("Model") then
			local spot = pad:FindFirstChild("PromptSpot", true)
			local at = if spot and spot:IsA("Attachment") then spot.WorldPosition else pad:GetPivot().Position
			if (root.Position - at).Magnitude <= REACH then
				return true
			end
		end
	end
	return false
end

local last: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	last[player] = nil
end)

rackShop.OnServerEvent:Connect(function(player: Player, kind: unknown, id: unknown)
	if typeof(kind) ~= "string" or typeof(id) ~= "string" then
		return
	end
	local rackName = RACKS[kind]
	if not rackName then
		return
	end
	local now = os.clock()
	if now - (last[player] or 0) < RATE_LIMIT then
		return
	end
	last[player] = now
	if not atRack(player, rackName) then
		return
	end
	if kind == "Tool" then
		if ToolConfig.ById[id] then
			ToolSystem.BuyOrEquip(player, id)
		end
	elseif kind == "Weapon" then
		-- (B, 2026-12-18, RackV2 only: RACKS has no Weapon kind otherwise) the ARMORY through the rack viewer
		local WeaponConfig = require(ReplicatedStorage.Shared.Weapons.WeaponConfig) :: any
		if WeaponConfig.ById[id] then
			(require(systems:WaitForChild("WeaponSystem")) :: any).BuyOrEquip(player, id)
		end
	elseif bagIds[id] then
		LoopState.BuyOrEquipBag(player, id)
	end
end)
