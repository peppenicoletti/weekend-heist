--!strict
-- RackLayoutV2 (Agent B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/"Rack Viewer and Tool
-- Capacity - Design", build plan step 2; user: "rimuovere zona bag e i bag stessi ... in modo tale da avere una zona piu
-- ampia per i tool"): RACK V2's one long TOOLS rack, laid out at runtime on the mounted map. Nothing at all happens unless
-- ReleaseFlags.RackV2 is on (off on live; in Studio only with the ReplicatedStorage attribute DevRackV2 = true set in Edit
-- before Play): the place is never changed, so the map in Edit and on live stays today's, bags included.
--   * On the casino's west wall (Map.EquipArmory.West, the run between its pilasters, z -4.6 .. 60.6): the BAGS rack, the
--     bag wall and its plaque, the seam pilaster and the old tool counter, niches, backboards and sign go; ServerStorage/
--     RackV2/West brings one counter and one backboard over the whole run and the EQUIPMENT sign at its middle; the TOOLS
--     plaque (Progress, attribute Rack = "Tool", with its rim) moves to the middle too.
--   * The ToolRack pads (whole Models, in RackNumber order, each keeping its height) stand evenly from Shared/MapContract.
--     ToolRackV2.FirstZ (RackNumber 1, the Cash Bucket, at the south end) to LastZ, at PadX; one niche from ServerStorage/
--     RackV2/NicheKit behind each (NicheBack's attribute Pad = the pad's name: RackDisplay lights the NEXT one). How many:
--     the pads there are (7 today); a pad added or removed later (the Christmas tool) lays them out again.
--   * Each pad's Plate/Display point rises DisplayLift; ToolRack gets the attributes DisplaySize (ToolService builds the
--     display models 30% bigger) and ViewFront = +X, ArmoryRack ViewFront = -X (the rack viewer's camera side). A display
--     model built before this ran (ToolService at the default 3.0) moves, grows and rises with its pad.
--   * The ReplicatedStorage attribute RackV2Layout = true once done (clients can wait for it), also on a map that is not
--     the casino's layout (the Workshop): there only its BagRack goes, with one warning.
-- It runs at server start, right after MapRoot.Await() and without a yield in between, so before any client sees the rack
-- and, in practice, before ToolService builds the display models (ToolService waits for the vault's mountain first).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
if not require(Shared:WaitForChild("ReleaseFlags")).RackV2 then
	return
end

local LAYOUT = require(Shared:WaitForChild("MapContract")).ToolRackV2
local casino = require(Shared:WaitForChild("MapRoot")).Await()

local DEFAULT_DISPLAY = 3.0 -- ToolService's display size when ToolRack has no DisplaySize attribute
local NICHE_ATTR = "RackV2Niche" -- marks the niches made here
local LIFT_ATTR = "RackV2Lifted" -- on a Display point already raised (a pad cloned from a laid-out one keeps it)

-- no bags in RACK V2: the BAGS rack goes on every map
local bagRack = casino:FindFirstChild("BagRack")
if bagRack then
	bagRack:Destroy()
end

local prebuilt = ServerStorage:FindFirstChild("RackV2")
local prebuiltWest = if prebuilt then prebuilt:FindFirstChild("West") else nil
local kit = if prebuilt then prebuilt:FindFirstChild("NicheKit") else nil
local map = casino:FindFirstChild("Map")
local equip = if map then map:FindFirstChild("EquipArmory") else nil
local westFound = if equip then equip:FindFirstChild("West") else nil
local rackFound = casino:FindFirstChild("ToolRack")
local missing: { string } = {}
if not prebuiltWest or not kit then
	table.insert(missing, "ServerStorage/RackV2")
end
if not westFound then
	table.insert(missing, "Map/EquipArmory/West")
else
	for _, name in { "ToolCounter", "Sign" } do
		if not westFound:FindFirstChild(name) then
			table.insert(missing, "Map/EquipArmory/West/" .. name)
		end
	end
end
if not rackFound then
	table.insert(missing, "ToolRack")
end
if #missing > 0 then
	warn("[RackLayoutV2] the mounted map has not the casino's west wall (" .. table.concat(missing, ", ")
		.. " missing): only its BagRack was removed, the tools stay where the map has them")
	ReplicatedStorage:SetAttribute("RackV2Layout", true)
	return
end
local west = westFound :: Instance
local toolRack = rackFound :: Instance

-- the wall: the old tool zone, the seam and the bag zone go ----------------------------------------------------------
local plaques: { [string]: BasePart } = {}
for _, c in west:GetChildren() do
	if c:IsA("BasePart") and c.Name == "Progress" then
		local kind = c:GetAttribute("Rack")
		if typeof(kind) == "string" then
			plaques[kind] = c
		end
	end
end
local function rimOf(plaque: BasePart): BasePart?
	for _, c in west:GetChildren() do
		if c:IsA("BasePart") and c.Name == "ProgressRim" and math.abs(c.Position.Z - plaque.Position.Z) < 0.5 then
			return c
		end
	end
	return nil
end
local bagPlaque = plaques.Bag
if bagPlaque then
	local rim = rimOf(bagPlaque)
	if rim then
		rim:Destroy()
	end
	bagPlaque:Destroy()
end
local toolPlaque = plaques.Tool
if toolPlaque then
	local rim = rimOf(toolPlaque)
	local shift = Vector3.new(0, 0, LAYOUT.CentreZ - toolPlaque.Position.Z)
	toolPlaque.CFrame += shift
	if rim then
		rim.CFrame += shift
	end
end
local GONE: { [string]: boolean } = { BagWall = true, ToolCounter = true, Sign = true, Backboard = true, SeamPilaster = true,
	SeamPilasterInset = true, SeamPilasterGlow = true }
for _, c in west:GetChildren() do
	if GONE[c.Name] then
		c:Destroy()
	end
end
for _, c in (prebuiltWest :: Instance):GetChildren() do
	c:Clone().Parent = west
end
local counter = west:FindFirstChild("ToolCounter") :: Instance

-- the pads ------------------------------------------------------------------------------------------------------------
local niches: { [Model]: { Instance } } = {}
local firstPass = true

local function padsInOrder(): { Model }
	local list: { Model } = {}
	for _, c in toolRack:GetChildren() do
		if c:IsA("Model") and typeof(c:GetAttribute("ToolId")) == "string" then
			table.insert(list, c)
		end
	end
	table.sort(list, function(a: Model, b: Model): boolean
		local na = tonumber(a:GetAttribute("RackNumber")) or math.huge
		local nb = tonumber(b:GetAttribute("RackNumber")) or math.huge
		if na ~= nb then
			return na < nb
		end
		return a.Name < b.Name
	end)
	return list
end

local function layout()
	local pads = padsInOrder()
	local n = #pads
	local step = if n > 1 then (LAYOUT.FirstZ - LAYOUT.LastZ) / (n - 1) else 0
	local grow = LAYOUT.DisplaySize / DEFAULT_DISPLAY
	local watched = #Players:GetPlayers() > 0
	local present: { [Model]: boolean } = {}
	for i, pad in pads do
		present[pad] = true
		local changed = false
		local found = pad:FindFirstChild("DisplayModel")
		local item = if found and found:IsA("Model") then found else nil
		-- the display point rises once, so the bigger items clear the plate; an item already built grows (only one built
		-- before ToolRack had its DisplaySize) and rises with it
		local plate = pad:FindFirstChild("Plate")
		local display = if plate then plate:FindFirstChild("Display") else nil
		if display and display:IsA("Attachment") and display:GetAttribute(LIFT_ATTR) ~= true then
			display:SetAttribute(LIFT_ATTR, true)
			display.WorldPosition += Vector3.new(0, LAYOUT.DisplayLift, 0)
			if item then
				local centre = item:GetBoundingBox().Position
				if firstPass then
					item:ScaleTo(item:GetScale() * grow)
				end
				local now = item:GetBoundingBox().Position
				item:PivotTo(item:GetPivot() + (centre - now) + Vector3.new(0, LAYOUT.DisplayLift, 0))
			end
			changed = true
		end
		-- the whole pad Model (plate, prompt, lock tag, display model) to its place along the wall, at its own height
		local pivot = pad:GetPivot()
		local z = LAYOUT.FirstZ - (i - 1) * step
		local delta = Vector3.new(LAYOUT.PadX, pivot.Position.Y, z) - pivot.Position
		if delta.Magnitude > 0.01 then
			pad:PivotTo(pivot + delta)
			changed = true
		end
		-- its niche on the wall behind it
		if changed or not niches[pad] then
			for _, part in niches[pad] or {} do
				part:Destroy()
			end
			local made: { Instance } = {}
			for _, part in (kit :: Instance):GetChildren() do
				if part:IsA("BasePart") then
					local c = part:Clone()
					c.CFrame = part.CFrame + Vector3.new(0, 0, z)
					c:SetAttribute(NICHE_ATTR, true)
					if c.Name == "NicheBack" then
						c:SetAttribute("Pad", pad.Name)
					end
					c.Parent = counter
					table.insert(made, c)
				end
			end
			niches[pad] = made
		end
		-- players already here noted the display model's rest pose (RackDisplay turns it from there): a fresh copy makes
		-- them note the new one
		if watched and changed and item and item.Parent == pad then
			local copy = item:Clone()
			item:Destroy()
			copy.Parent = pad
		end
	end
	for pad, parts in niches do
		if not present[pad] then
			for _, part in parts do
				part:Destroy()
			end
			niches[pad] = nil
		end
	end
	firstPass = false
end

layout()
toolRack:SetAttribute("DisplaySize", LAYOUT.DisplaySize)
toolRack:SetAttribute("ViewFront", Vector3.new(1, 0, 0))
local armory = casino:FindFirstChild("ArmoryRack")
if armory then
	armory:SetAttribute("ViewFront", Vector3.new(-1, 0, 0))
end
ReplicatedStorage:SetAttribute("RackV2Layout", true)

-- a pad added or removed later (the Christmas tool's): the pads spread over the run again
local queued = false
local function again(child: Instance)
	if not child:IsA("Model") or queued then
		return
	end
	queued = true
	task.delay(0.2, function()
		queued = false
		layout()
	end)
end
toolRack.ChildAdded:Connect(again)
toolRack.ChildRemoved:Connect(again)
