--!strict
-- ToolService (Agent B, 2026-11-12): wires the collection tools 2-9 (Systems.ToolSystem) into the game.
-- Remotes (created here, in ReplicatedStorage.Remotes):
--   ToolUse    client -> server  (action "Press" | "Release" | "Aim", aim direction)
--   ToolEquip  client -> server  (tool number 1-9 or id)
--   ToolFx     server -> clients (kind, player, tool id, data) for the effects
-- The TOOLS rack (Workspace.Casino.ToolRack): each pedestal Model has attribute ToolId; its ProximityPrompt
-- (attribute Action = "ToolRack") buys or equips. Display models and texts come from ToolConfig at server start.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local ToolConfig = require(ReplicatedStorage.Shared.Tools.ToolConfig)
local ToolModels = require(ReplicatedStorage.Shared.Tools.ToolModels)
local ToolSystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("ToolSystem"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local grabFx = remotes:WaitForChild("GrabFx") :: RemoteEvent
local function remote(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end
local toolUse = remote("ToolUse")
local toolEquip = remote("ToolEquip")
local toolFx = remote("ToolFx")

local casino = workspace:WaitForChild("Casino")
local mountain = casino:WaitForChild("Vault"):WaitForChild("Mountain")
ToolSystem.Init(grabFx, toolFx, mountain)

Players.PlayerAdded:Connect(ToolSystem.AddPlayer)
for _, player in Players:GetPlayers() do
	ToolSystem.AddPlayer(player)
end

local lastEquip: { [Player]: number } = {}
local lastRack: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	ToolSystem.RemovePlayer(player)
	lastEquip[player] = nil
	lastRack[player] = nil
end)

toolUse.OnServerEvent:Connect(function(player: Player, action: unknown, aim: unknown, eye: unknown, picks: unknown, requestId: unknown, point: unknown)
	-- "Pulse" and "Want" carry the client's predicted picks (Agent A, 2026-11-13), a "Pulse" also its point on the pile;
	-- ToolSystem validates everything
	if action == "Press" or action == "Release" or action == "Aim" or action == "Pulse" or action == "Want" then
		ToolSystem.Input(player, action, aim, eye, picks, requestId, point)
	end
end)

toolEquip.OnServerEvent:Connect(function(player: Player, which: unknown)
	local now = os.clock()
	if now - (lastEquip[player] or 0) < 0.12 then
		return
	end
	lastEquip[player] = now
	ToolSystem.Equip(player, which)
end)

-- rack ------------------------------------------------------------------------------------------------
local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local rack = casino:FindFirstChild("ToolRack")
if rack then
	for _, pad in rack:GetChildren() do
		local id = pad:GetAttribute("ToolId")
		local def = if typeof(id) == "string" then ToolConfig.ById[id] else nil
		if def and pad:IsA("Model") then
			local spot = pad:FindFirstChild("Display", true)
			local model = ToolModels.Build(def.Id)
			if model and spot and spot:IsA("Attachment") then
				model.Name = "DisplayModel"
				-- fit the pedestal (about 2.4 studs at most, so the turning models never touch)
				local _, extent = model:GetBoundingBox()
				model:ScaleTo(math.min(1.3, 2.4 / math.max(extent.X, extent.Y, extent.Z)))
				-- centred on the display point, lying a little tilted towards the viewer
				local cf, _ = model:GetBoundingBox()
				local offset = model:GetPivot():ToObjectSpace(cf)
				model:PivotTo(spot.WorldCFrame * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(math.rad(-20), 0, 0) * offset:Inverse())
				model.Parent = pad
			end
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ToolRack" then
					d:SetAttribute("ToolId", def.Id)
					d.ObjectText = string.format("%d  %s", def.Number, def.Name)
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
	if prompt:GetAttribute("Action") ~= "ToolRack" or not prompt.Enabled or not prompt:IsDescendantOf(casino) then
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
	ToolSystem.BuyOrEquip(player, prompt:GetAttribute("ToolId"))
end)

RunService.Heartbeat:Connect(ToolSystem.Step)
