--!strict
-- BagRack (Agent A, 2026-11-14): the BAG zone rack on this client, like the TOOLS rack part of B's ToolController:
-- the display models turning slowly while they could be seen, and the purchase effect (a ring of dots and the coin
-- cascade) when this player buys a bag.
-- Per-player prompt texts (Buy / Equip / Equipped / Locked): A (user 2026-11-17) had the prompts open a BAGS window
-- instead; B (user 2026-11-17: "Sì, anche le borse") put the buy / equip at the pad back, with "Locked" for a bag whose
-- previous bag is not owned (LoopState keeps that order rule). RackShop still darkens the locked bags.
-- StreamingEnabled: displays are found by tag (BagRackDisplay, set by BagService) as they stream in and dropped when
-- they stream out; a display's rest pivot is noted the first time it is seen.
-- (2026-11-24, record A-2026-11-24-rack-display-spin) The displays turn in StarterPlayerScripts.RackDisplay now (turned
-- here as whole models, a bag could come apart); this script keeps the prompt texts and the purchase effect.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- random pitch 0.92-1.08 on every play (Agent A, 2026-11-21, user: "never make the same action boring")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user: "rimuovere zona bag e i bag stessi") ReleaseFlags.RackV2: no bags,
-- so no bag prompt texts and no bag purchase effect. Off (live today): all as before.
if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 == true then
	return
end
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local sounds = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds")

local BAG_COLOR = Color3.fromRGB(255, 79, 210)

-- the bags this player owns (attribute BagsOwned "Id:level,...")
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

----------------------------------------------------------------------------------------------------
-- Prompts: this player's texts (B, 2026-11-17: back, as before the BAGS window)
----------------------------------------------------------------------------------------------------

local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))
local bagDefs: { [string]: any } = {}
local bagIndex: { [string]: number } = {}
for i, def in LoopConfig.Bags do
	bagDefs[def.Id] = def
	bagIndex[def.Id] = i
end
local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
local function equippedBag(): string
	local id = player:GetAttribute("BagId")
	if id == "" then
		return "" -- no bag yet (tutorial, 2026-11-18)
	end
	return if typeof(id) == "string" and bagDefs[id] then id else LoopConfig.DefaultBag
end
-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the player attribute Gear lists the
-- items this account unlocked with gems ("JackpotGauntlet,RoyalFlush"); a locked one's pad says "Black Market"
local function gearUnlocked(id: string): boolean
	local text = player:GetAttribute("Gear")
	return typeof(text) == "string" and table.find(string.split(text, ","), id) ~= nil
end
local prompts: { [ProximityPrompt]: boolean } = {}
local function setPromptText(prompt: ProximityPrompt, owned: { [string]: boolean }, equipped: string)
	local id = prompt:GetAttribute("BagId")
	local def = if typeof(id) == "string" then bagDefs[id] else nil
	if not def then
		return
	end
	local before = LoopConfig.Bags[(bagIndex[def.Id] or 1) - 1]
	if def.Id == equipped then
		prompt.ActionText = "Equipped"
	elseif owned[def.Id] or def.Cost <= 0 then
		prompt.ActionText = "Equip"
	elseif def.BlackMarket and not gearUnlocked(def.Id) then
		prompt.ActionText = "Black Market"
	elseif before and not owned[before.Id] and before.Cost > 0 then
		prompt.ActionText = "Locked"
	else
		prompt.ActionText = "Buy: " .. formatNumber((require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any).For(Players.LocalPlayer, def.Cost)) .. " tokens" -- VIP: 20% off (B, 2026-11-21)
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
player:GetAttributeChangedSignal("BagsOwned"):Connect(refreshPrompts)
player:GetAttributeChangedSignal("Gear"):Connect(refreshPrompts)
-- Economy v5 (2026-11-16): prices follow the crew's price factor, set at the first PLAY
require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")).OnPrices(function()
	refreshPrompts()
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
		sound.PlaybackSpeed = Feedback.pitch()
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

-- A buy is shown when a bag that was not owned turns up in BagsOwned (since 2026-11-17 bags are bought in the BAGS
-- window, StarterPlayerScripts.RackShop). The attribute's first value (data load) only sets the baseline.
local known: { [string]: boolean }? = if player:GetAttribute("BagsOwned") ~= nil then ownedBags() else nil
player:GetAttributeChangedSignal("BagsOwned"):Connect(function()
	local now = ownedBags()
	local before = known
	known = now
	if not before then
		return
	end
	for id in now do
		if not before[id] then
			celebrate()
			break
		end
	end
end)
