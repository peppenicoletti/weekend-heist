--!strict
-- BagService (Agent A, 2026-11-14): the BAG zone rack (Workspace.Casino.BagRack), like the TOOLS rack (B's ToolService).
-- Each pedestal Model has attribute BagId; its ProximityPrompt (attributes Action = "BagRack", BagId; tag BagRackPrompt)
-- buys the bag with tokens or equips it (LoopState.BuyOrEquipBag, which keeps the order rule: the bag before must be
-- owned). History: A (user 2026-11-17) had the prompt open a BAGS window; B (user 2026-11-17: "Sì, anche le borse",
-- after "togli questo menu ... quando ti avvicini lo prendi e lo equipaggi") put the buy / equip at the pad back.
-- Display models (BagModels, tag
-- BagRackDisplay) and plaque texts come from LoopConfig.Bags at server start. The client (StarterPlayerScripts.BagRack)
-- turns the displays. The Upgrade window's Bag tab only levels up the equipped bag.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local BagModels = require(ReplicatedStorage.Shared.BagModels)
local LoopState = require(script.Parent:WaitForChild("Systems"):WaitForChild("LoopState"))

local casino = require(ReplicatedStorage.Shared.MapRoot).Await() -- (B, 2026-12-17, Christmas XU-02) the mounted map (MapBoot)

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user: "rimuovere zona bag e i bag stessi") ReleaseFlags.RackV2: no bags.
-- No display models, prompt texts or buys here (LoopState.BuyOrEquipBag refuses too). A BagRack still in the map (the
-- Map package removes it) keeps its prompts off, so E never lands on a bag pad. Off (live today): all as before.
if (require(ReplicatedStorage.Shared.ReleaseFlags) :: any).RackV2 == true then
	local leftover = casino:FindFirstChild("BagRack")
	if leftover then
		for _, d in leftover:GetDescendants() do
			if d:IsA("ProximityPrompt") then
				d.Enabled = false
			end
		end
	end
	return
end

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
				-- (Agent A, 2026-11-23, EQUIPMENT redesign) fit the luggage wall's bays: 3 studs, 2.8 on the upper shelf
				local _, extent = model:GetBoundingBox()
				local room = if spot.WorldPosition.Y > 7 then 2.8 else 3.0
				model:ScaleTo(math.min(1.6, room / math.max(extent.X, extent.Y, extent.Z)))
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


-- Economy v5 (Agent A, 2026-11-16): the rack's prices follow the crew's price factor (def.Cost, Economy.Track), set at the
-- first PLAY; the plaques and the default prompt texts are written again then
local Economy = require(ReplicatedStorage.Shared.Economy)
Economy.OnPrices(function()
	local rackFolder = casino:FindFirstChild("BagRack")
	if not rackFolder then
		return
	end
	local defs: { [string]: any } = {}
	for _, def in LoopConfig.Bags do
		defs[def.Id] = def
	end
	for _, pad in rackFolder:GetDescendants() do
		local id = pad:GetAttribute("BagId")
		local def = if pad:IsA("Model") and typeof(id) == "string" then defs[id] else nil
		if def then
			for _, d in pad:GetDescendants() do
				if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "BagRack" then
					d.ActionText = if def.Cost > 0 then string.format("Buy: %s tokens", formatNumber(def.Cost)) else "Equip"
				elseif d:IsA("TextLabel") and d.Name == "Price" then
					d.Text = if def.Cost > 0 then formatNumber(def.Cost) .. " TOKENS" else "STARTER"
				end
			end
		end
	end
end)

-- the pad's prompt buys or equips its bag (B, user 2026-11-17: back as before, no window). Validated here: our
-- prompt, a known bag, the player close enough (InteractRange) and not spamming.
local lastRack: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	lastRack[player] = nil
end)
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
