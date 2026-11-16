--!strict
-- WeaponService (Agent B, 2026-11-16): wires the ARMORY weapons (Systems.WeaponSystem) into the game.
-- Remotes (created here, in ReplicatedStorage.Remotes):
--   WeaponUse  client -> server  (action "Toggle" | "Holster" | "Attack" | "Reload", aim direction, head position)
--   WeaponFx   server -> clients (kind "Swing" | "Shot" | "Empty" | "Reload" | "Bought", player, weapon id, data)
-- The ARMORY rack (Workspace.Casino.ArmoryRack, in front of A's Map/Armory wall): each pad Model has attribute WeaponId;
-- its ProximityPrompt (Action = "ArmoryRack") buys or equips. Display models and texts come from WeaponConfig here.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Weapons.WeaponConfig)
local WeaponModels = require(ReplicatedStorage.Shared.Weapons.WeaponModels)
local WeaponSystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("WeaponSystem"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local function remote(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end
local weaponUse = remote("WeaponUse")
local weaponFx = remote("WeaponFx")

WeaponSystem.Init(weaponFx)
Players.PlayerAdded:Connect(WeaponSystem.AddPlayer)
for _, player in Players:GetPlayers() do
	WeaponSystem.AddPlayer(player)
end

local lastRack: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	WeaponSystem.RemovePlayer(player)
	lastRack[player] = nil
end)

weaponUse.OnServerEvent:Connect(function(player: Player, action: unknown, aim: unknown, eye: unknown)
	if action == "Toggle" or action == "Holster" or action == "Attack" or action == "Reload" then
		WeaponSystem.Input(player, action, aim, eye)
	end
end)

-- rack ------------------------------------------------------------------------------------------------
local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local casino = workspace:WaitForChild("Casino")
local rack = casino:FindFirstChild("ArmoryRack")
if rack then
	for _, pad in rack:GetChildren() do
		local id = pad:GetAttribute("WeaponId")
		local def = if typeof(id) == "string" then WeaponConfig.ById[id] else nil
		if def and pad:IsA("Model") then
			local spot = pad:FindFirstChild("Display", true)
			local model = WeaponModels.Build(def.Id)
			if model and spot and spot:IsA("Attachment") then
				model.Name = "DisplayModel"
				local _, extent = model:GetBoundingBox()
				model:ScaleTo(math.min(1.2, 2.4 / math.max(extent.X, extent.Y, extent.Z)))
				-- centred on the display point, side-on to the room, tilted up a little (WeaponController turns it)
				local cf = model:GetBoundingBox()
				local offset = model:GetPivot():ToObjectSpace(cf)
				model:PivotTo(spot.WorldCFrame * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(math.rad(15), 0, 0) * offset:Inverse())
				model.Parent = pad
			end
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ArmoryRack" then
					d:SetAttribute("WeaponId", def.Id)
					-- the pads stand 3.6 studs apart: at 4 studs only the pad in front of you shows its prompt
					d.MaxActivationDistance = 4
					d.ObjectText = def.Name
					d.ActionText = string.format("Buy: %s tokens", formatNumber(def.Cost))
				elseif d:IsA("TextLabel") and d.Name == "Number" then
					d.Text = tostring(def.Number)
				elseif d:IsA("TextLabel") and d.Name == "Title" then
					d.Text = def.Name
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = formatNumber(def.Cost) .. " TOKENS"
				elseif d:IsA("TextLabel") and d.Name == "Desc" then
					d.Text = def.Desc
				end
			end
		end
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if prompt:GetAttribute("Action") ~= "ArmoryRack" or not prompt.Enabled or not prompt:IsDescendantOf(casino) then
		return
	end
	local parent = prompt.Parent
	local at = if parent and parent:IsA("BasePart") then parent.Position elseif parent and parent:IsA("Attachment") then parent.WorldPosition else nil
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not at or not root or not root:IsA("BasePart") or (root.Position - at).Magnitude > LoopConfig.InteractRange then
		return
	end
	local now = os.clock()
	if now - (lastRack[player] or 0) < 0.3 then
		return
	end
	lastRack[player] = now
	WeaponSystem.BuyOrEquip(player, prompt:GetAttribute("WeaponId"))
end)

RunService.Heartbeat:Connect(WeaponSystem.Step)
