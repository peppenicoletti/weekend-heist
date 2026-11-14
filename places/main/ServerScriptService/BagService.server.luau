--!strict
-- BagService (Agent A, 2026-11-14): the BAG zone rack (Workspace.Casino.BagRack), like the TOOLS rack (B's ToolService).
-- Each pedestal Model has attribute BagId; its ProximityPrompt (attributes Action = "BagRack", BagId; tag BagRackPrompt)
-- buys the bag with tokens or equips it (LoopState.BuyOrEquipBag). Display models (BagModels, tag BagRackDisplay) and
-- plaque texts come from LoopConfig.Bags at server start. The client (StarterPlayerScripts.BagRack) sets the per-player
-- prompt texts and turns the displays. The Upgrade window's Bag tab only levels up the equipped bag.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local BagModels = require(ReplicatedStorage.Shared.BagModels)
local LoopState = require(script.Parent:WaitForChild("Systems"):WaitForChild("LoopState"))

local casino = workspace:WaitForChild("Casino")

-- the number on the rack is the order in LoopConfig.Bags
local entries: { [string]: { Def: any, Number: number } } = {}
for i, def in LoopConfig.Bags do
	entries[def.Id] = { Def = def, Number = i }
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local rack = casino:FindFirstChild("BagRack")
if rack then
	for _, pad in rack:GetChildren() do
		local id = pad:GetAttribute("BagId")
		local entry = if typeof(id) == "string" then entries[id] else nil
		if entry and pad:IsA("Model") then
			local def = entry.Def
			local spot = pad:FindFirstChild("Display", true)
			local model = BagModels.Build(def.Id)
			if model and spot and spot:IsA("Attachment") then
				model.Name = "DisplayModel"
				-- streams in whole, so the client never turns half a bag
				model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
				-- centred on the display point, the front turned towards the room (three-quarter view)
				local cf = model:GetBoundingBox()
				local offset = model:GetPivot():ToObjectSpace(cf)
				model:PivotTo(spot.WorldCFrame * CFrame.Angles(0, math.rad(-65), 0) * offset:Inverse())
				CollectionService:AddTag(model, "BagRackDisplay")
				model.Parent = pad
			end
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "BagRack" then
					d:SetAttribute("BagId", def.Id)
					d.ObjectText = string.format("%d  %s", entry.Number, def.Name)
					d.ActionText = if def.Cost > 0 then string.format("Buy: %s tokens", formatNumber(def.Cost)) else "Equip"
					CollectionService:AddTag(d, "BagRackPrompt")
				elseif d:IsA("TextLabel") and d.Name == "Number" then
					d.Text = tostring(entry.Number)
				elseif d:IsA("TextLabel") and d.Name == "Title" then
					d.Text = def.Name
				elseif d:IsA("TextLabel") and d.Name == "Capacity" then
					d.Text = string.format("HOLDS %s-%s", formatNumber(def.Capacity[1]), formatNumber(def.Capacity[#def.Capacity]))
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = if def.Cost > 0 then formatNumber(def.Cost) .. " TOKENS" else "STARTER"
				end
			end
		end
	end
end

local lastRack: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	lastRack[player] = nil
end)

-- validated here: our prompt, a known bag, the player close enough (InteractRange) and not spamming
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if prompt:GetAttribute("Action") ~= "BagRack" or not prompt.Enabled or not prompt:IsDescendantOf(casino) then
		return
	end
	local id = prompt:GetAttribute("BagId")
	if typeof(id) ~= "string" or not entries[id] then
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
	LoopState.BuyOrEquipBag(player, id)
end)
