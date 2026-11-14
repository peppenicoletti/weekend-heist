--!strict
-- BagRack (Agent A, 2026-11-14): the BAG zone rack on this client, like the TOOLS rack part of B's ToolController:
-- per-player prompt texts (Buy / Equip / Equipped), the display models turning slowly while they could be seen, and
-- the purchase effect (a ring of dots and the coin cascade) when this player buys a bag there.
-- StreamingEnabled: prompts and displays are found by tag (BagRackPrompt, BagRackDisplay, set by BagService) as they
-- stream in and dropped when they stream out; a display's rest pivot is noted the first time it is seen.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))

local player = Players.LocalPlayer
local sounds = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds")

local RACK_CENTRE = Vector3.new(-107, 3, 8)
local SPIN_RANGE = 90 -- studs from the rack; farther away the displays stay still
local DISPLAY_RADIUS = 1.8 -- room a turning bag takes around its centre (in-view test)
local BAG_COLOR = Color3.fromRGB(255, 79, 210)

local bagDefs: { [string]: any } = {}
for _, def in LoopConfig.Bags do
	bagDefs[def.Id] = def
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

-- the bags this player owns (attribute BagsOwned "Id:level,...") and the equipped one (BagId)
local function ownedBags(): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	local text = player:GetAttribute("BagsOwned")
	if typeof(text) == "string" then
		for id in text:gmatch("(%w+):%d+") do
			owned[id] = true
		end
	end
	return owned
end
local function equippedBag(): string
	local id = player:GetAttribute("BagId")
	return if typeof(id) == "string" and bagDefs[id] then id else LoopConfig.DefaultBag
end

----------------------------------------------------------------------------------------------------
-- Prompts: this player's texts
----------------------------------------------------------------------------------------------------

local prompts: { [ProximityPrompt]: boolean } = {}
local function setPromptText(prompt: ProximityPrompt, owned: { [string]: boolean }, equipped: string)
	local id = prompt:GetAttribute("BagId")
	local def = if typeof(id) == "string" then bagDefs[id] else nil
	if not def then
		return
	end
	if def.Id == equipped then
		prompt.ActionText = "Equipped"
	elseif owned[def.Id] or def.Cost <= 0 then
		prompt.ActionText = "Equip"
	else
		prompt.ActionText = "Buy: " .. formatNumber(def.Cost) .. " tokens"
	end
end
local function refreshPrompts()
	local owned, equipped = ownedBags(), equippedBag()
	for prompt in prompts do
		setPromptText(prompt, owned, equipped)
	end
end
local function addPrompt(inst: Instance)
	if inst:IsA("ProximityPrompt") then
		prompts[inst] = true
		setPromptText(inst, ownedBags(), equippedBag())
	end
end
CollectionService:GetInstanceAddedSignal("BagRackPrompt"):Connect(addPrompt)
CollectionService:GetInstanceRemovedSignal("BagRackPrompt"):Connect(function(inst)
	if inst:IsA("ProximityPrompt") then
		prompts[inst] = nil
	end
end)
for _, inst in CollectionService:GetTagged("BagRackPrompt") do
	addPrompt(inst)
end
player:GetAttributeChangedSignal("BagId"):Connect(refreshPrompts)

----------------------------------------------------------------------------------------------------
-- Displays: turning slowly (the TOOLS rack's motion), only in view and near the rack
----------------------------------------------------------------------------------------------------

type Display = { Base: CFrame, Centre: Vector3, Phase: number }
local displays: { [Model]: Display } = {}
local restPivot: { [Model]: CFrame } = setmetatable({}, { __mode = "k" }) :: any
local function addDisplay(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local pad = inst.Parent
	local spot = if pad then pad:FindFirstChild("Display", true) else nil
	local rest = restPivot[inst] or inst:GetPivot()
	restPivot[inst] = rest
	displays[inst] = {
		Base = rest,
		-- BagService centres each bag on its pad's display point
		Centre = if spot and spot:IsA("Attachment") then spot.WorldPosition else rest.Position,
		Phase = if pad then tonumber(pad.Name:match("%d+")) or 0 else 0,
	}
end
CollectionService:GetInstanceAddedSignal("BagRackDisplay"):Connect(addDisplay)
CollectionService:GetInstanceRemovedSignal("BagRackDisplay"):Connect(function(inst)
	if inst:IsA("Model") then
		displays[inst] = nil
	end
end)
for _, inst in CollectionService:GetTagged("BagRackDisplay") do
	addDisplay(inst)
end

local spinT = 0
RunService.RenderStepped:Connect(function(dt)
	if next(displays) == nil then
		return
	end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") or (root.Position - RACK_CENTRE).Magnitude > SPIN_RANGE then
		return
	end
	spinT += dt
	-- a display out of the camera's view is not moved; its angle keeps counting
	local camera = workspace.CurrentCamera
	local camCF = camera.CFrame
	local look = camCF.LookVector
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local halfDiagonal = math.atan(math.tan(math.rad(camera.FieldOfView) / 2) * math.sqrt(1 + aspect * aspect))
	for model, r in displays do
		local toCentre = r.Centre - camCF.Position
		local d = toCentre.Magnitude
		local limit = if d > DISPLAY_RADIUS then halfDiagonal + math.asin(DISPLAY_RADIUS / d) else math.pi
		local inView = limit >= math.pi or look:Dot(toCentre) >= d * math.cos(limit)
		if inView and model.Parent then
			local spin = CFrame.new(r.Centre) * CFrame.Angles(0, spinT * 0.8 + r.Phase, 0) * CFrame.new(r.Centre):Inverse()
			model:PivotTo(spin * r.Base + Vector3.new(0, math.sin(spinT * 2 + r.Phase) * 0.12, 0))
		end
	end
end)

----------------------------------------------------------------------------------------------------
-- Purchase effect: this player bought a bag at the rack
----------------------------------------------------------------------------------------------------

local function ring(centre: Vector3, from: number, to: number, time: number, color: Color3, dots: number)
	local list: { BasePart } = {}
	for i = 1, dots do
		local p = Instance.new("Part")
		p.Name = "BagRingDot"
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.new(0.35, 0.35, 0.35)
		p.CFrame = CFrame.new(centre)
		p.Color = color
		p.Material = Enum.Material.Neon
		p.Transparency = 0.1
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Parent = workspace
		list[i] = p
	end
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - start) / time, 0, 1)
		local r = from + (to - from) * (1 - (1 - t) ^ 2)
		for i, p in list do
			local a = i / dots * math.pi * 2 + t * 1.5
			p.CFrame = CFrame.new(centre + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
			p.Transparency = 0.1 + 0.9 * t
		end
		if t >= 1 then
			conn:Disconnect()
			for _, p in list do
				p:Destroy()
			end
		end
	end)
end

local function celebrate()
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		ring(root.Position - Vector3.new(0, 2.5, 0), 1, 6, 0.6, BAG_COLOR, 26)
	end
	local cascade = sounds:FindFirstChild("CoinCascade")
	if cascade and cascade:IsA("Sound") then
		local sound = Instance.new("Sound")
		sound.SoundId = cascade.SoundId
		sound.Volume = 0.6
		local group = SoundService:FindFirstChild("SFX")
		if group and group:IsA("SoundGroup") then
			sound.SoundGroup = group
		end
		sound.Parent = SoundService
		sound:Play()
		sound.Ended:Once(function()
			sound:Destroy()
		end)
		task.delay(6, function()
			if sound.Parent then
				sound:Destroy()
			end
		end)
	end
end

-- a buy is shown only when the bag this player asked for at the rack turns up in BagsOwned (not when data loads)
local pendingBuy: { Id: string, At: number }? = nil
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player or prompt:GetAttribute("Action") ~= "BagRack" then
		return
	end
	local id = prompt:GetAttribute("BagId")
	if typeof(id) == "string" and not ownedBags()[id] then
		pendingBuy = { Id = id, At = os.clock() }
	end
end)
player:GetAttributeChangedSignal("BagsOwned"):Connect(function()
	refreshPrompts()
	local buy = pendingBuy
	if buy and os.clock() - buy.At < 3 and ownedBags()[buy.Id] then
		pendingBuy = nil
		celebrate()
	end
end)
