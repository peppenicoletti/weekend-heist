--!strict
-- ToolService (Agent B, 2026-11-12): wires the collection tools 2-9 (Systems.ToolSystem) into the game.
-- Remotes (created here, in ReplicatedStorage.Remotes):
--   ToolUse    client -> server  (action "Press" | "Release" | "Aim", aim direction)
--   ToolEquip  client -> server  (unused since 2026-11-19: one tool is carried, the one bought or equipped at the rack;
--              the remote stays so that an old client call is harmless)
--   ToolFx     server -> clients (kind, player, tool id, data) for the effects
-- The TOOLS rack (Workspace.Casino.ToolRack): each pedestal Model has attribute ToolId. Display models and texts come
-- from ToolConfig at server start. Its ProximityPrompt (attribute Action = "ToolRack") buys or equips the pad's tool
-- through ToolSystem.BuyOrEquip, which keeps A's order rule (the tool before must be owned).
-- History: A (user 2026-11-17) had the prompt open a TOOLS window instead; B (user 2026-11-17: "togli questo menu e
-- facciamo come era prima quando ti avvicini al tool lo prendi e lo equipaggi") put the buy / equip at the pad back.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local ToolConfig = require(ReplicatedStorage.Shared.Tools.ToolConfig)
local ToolModels = require(ReplicatedStorage.Shared.Tools.ToolModels)
local ToolSystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("ToolSystem"))
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: E at a pad opens the client's rack viewer
-- (StarterPlayerScripts/RackViewer), which buys and equips through Remotes.RackShop (RackShopService) only, so the pad's
-- prompt buys nothing here then. Off (live today): the prompt buys / equips as before.
local RACK_V2 = (require(ReplicatedStorage.Shared.ReleaseFlags) :: any).RackV2 == true

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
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

local casino = require(ReplicatedStorage.Shared.MapRoot).Await() -- (B, 2026-12-17, Christmas XU-02) the mounted map (MapBoot)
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

toolEquip.OnServerEvent:Connect(function(_player: Player, _which: unknown)
	-- One tool per player (user 2026-11-19: "even if you bought all the tools you can only have one"): the tool in slot 1
	-- is the one bought or equipped at the TOOLS rack (ToolSystem.BuyOrEquip below). No switching by key any more.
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
				-- (Agent A, 2026-11-23, EQUIPMENT redesign) about 3 studs on the new counter, whose risers are 3.8 apart (was 2.4)
				-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RackV2: the rack's DisplaySize (3.9 on the long rack, set by
				-- RackLayoutV2 before the mountain lets this run) and the 1.6 cap with it, so every item grows ~30%. A model built
				-- before the attribute exists stays 3.0 here and RackLayoutV2 grows it on its first pass (never both).
				local size = if RACK_V2 then ((rack:GetAttribute("DisplaySize") :: number?) or 3.0) else 3.0
				model:ScaleTo(math.min(1.6 * size / 3.0, size / math.max(extent.X, extent.Y, extent.Z)))
				-- centred on the display point, lying a little tilted towards the viewer
				local cf, _ = model:GetBoundingBox()
				local offset = model:GetPivot():ToObjectSpace(cf)
				model:PivotTo(spot.WorldCFrame * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(math.rad(-20), 0, 0) * offset:Inverse())
				model.Parent = pad
			end
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ToolRack" then
					d:SetAttribute("ToolId", def.Id)
					if RACK_V2 then
						-- (Agent A, 2026-12-24) the VIEW prompt shows from farther (9 in the map)
						d.MaxActivationDistance = (require(ReplicatedStorage.Shared.LoopConfig) :: any).RackReach
					end
					d.ObjectText = def.Name -- (its number was the tool's key until 2026-11-19: one tool is carried now, in slot 1)
					d.ActionText = string.format("Buy: %s tokens", formatNumber(def.Cost)) -- per player: ToolController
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

-- Economy v5 (Agent A, 2026-11-16): the rack's prices follow the crew's price factor (def.Cost, Economy.Track), set at the
-- first PLAY; the plaques and the default prompt texts are written again then
local Economy = require(ReplicatedStorage.Shared.Economy)
Economy.OnPrices(function()
	local rackFolder = casino:FindFirstChild("ToolRack")
	if not rackFolder then
		return
	end
	for _, pad in rackFolder:GetDescendants() do
		local id = pad:GetAttribute("ToolId")
		local def = if pad:IsA("Model") and typeof(id) == "string" then ToolConfig.ById[id] else nil
		if def then
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ToolRack" then
					d.ActionText = string.format("Buy: %s tokens", formatNumber(def.Cost))
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = formatNumber(def.Cost) .. " TOKENS"
				end
			end
		end
	end
end)

-- the pad's prompt buys or equips its tool (B, user 2026-11-17: back as before, no window)
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if prompt:GetAttribute("Action") ~= "ToolRack" or not prompt.Enabled or not prompt:IsDescendantOf(casino) then
		return
	end
	if RACK_V2 then
		return -- (B, 2026-12-18, RackV2) the viewer opens on the client; it buys through Remotes.RackShop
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
