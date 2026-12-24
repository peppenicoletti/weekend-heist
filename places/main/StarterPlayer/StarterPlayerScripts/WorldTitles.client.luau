--!strict
-- A (user 2026-11-17): the floating zone titles sized in studs (EQUIPMENT, UPGRADES, ARMORY) look right from far, but they
-- grew on screen as the player walked up to them. A BillboardGui tagged "WorldTitle" keeps its stud size from
-- NEAR_LIMIT outwards; nearer than that it shrinks in step with the camera, so on screen it stops growing.
--
-- Measured in Play: a stud-sized BillboardGui scales with the camera's depth to its adornee (the distance along the
-- look vector), not with BillboardGui.CurrentDistance. DistanceLowerLimit is deprecated, so the size is set here.
-- BURN MACHINE and VAULT are sized in pixels: they never grow and need no tag.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local TAG = "WorldTitle"
local NEAR_LIMIT = 45 -- studs of camera depth: nearer than this a title keeps the on-screen size it has here
local MIN_SCALE = 0.02 -- keeps the size above zero while the title is beside or behind the camera

type Title = { Gui: BillboardGui, Full: UDim2, Scale: number }
local titles: { [Instance]: Title } = {}

local function add(inst: Instance)
	if inst:IsA("BillboardGui") and not titles[inst] then
		titles[inst] = { Gui = inst, Full = inst.Size, Scale = 1 }
	end
end

local function remove(inst: Instance)
	local title = titles[inst]
	if title then
		titles[inst] = nil
		title.Gui.Size = title.Full
	end
end

local function worldPoint(gui: BillboardGui): Vector3?
	local at = gui.Adornee or gui.Parent
	if at and at:IsA("BasePart") then
		return at.Position
	elseif at and at:IsA("Attachment") then
		return at.WorldPosition
	end
	return nil
end

local function update()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local view = camera.CFrame
	for _, title in titles do
		local point = worldPoint(title.Gui)
		if point then
			local depth = (point - view.Position):Dot(view.LookVector)
			local scale = math.clamp(depth / NEAR_LIMIT, MIN_SCALE, 1)
			if scale ~= title.Scale then
				title.Scale = scale
				local full = title.Full
				title.Gui.Size = UDim2.new(full.X.Scale * scale, full.X.Offset, full.Y.Scale * scale, full.Y.Offset)
			end
		end
	end
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
for _, inst in CollectionService:GetTagged(TAG) do
	add(inst)
end

-- after the camera has moved this frame, so the size never lags a frame behind
RunService:BindToRenderStep("WorldTitles", Enum.RenderPriority.Camera.Value + 1, update)
