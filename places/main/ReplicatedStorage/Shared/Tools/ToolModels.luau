--!strict
-- ToolModels (Agent B, 2026-11-12): PLACEHOLDER models of the collection tools, built from plain parts.
-- Tool space: the part "Handle" is the grip at the origin, the tool points along -Z, up is +Y.
-- Attachment "Tip" on Handle = where the effects come from (blade, scoop, nozzle, magnet face, die, chip).
--
-- Final models (user's assets, 2026-11-13) live in ReplicatedStorage.Assets.Tools/<Id>: part "Handle" (the grip, same
-- convention) with Attachments "Tip" and, for baked tools, "AnimOrigin" + model attribute AnimScale (GltfNodeAnim rig;
-- clips in ReplicatedStorage.Shared.Tools.Data/<Id>). Build() clones that model; the placeholders below are the fallback.
-- The industrial vacuum also uses "<Id>_Pack" (worn on the back, Attachment "HoseOut"); its nozzle has "HoseIn".

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ToolModels = {}

local WOOD = Color3.fromRGB(122, 80, 48)
local GOLD = Color3.fromRGB(222, 176, 62)
local WHITE = Color3.fromRGB(242, 240, 232)
local DARK = Color3.fromRGB(38, 38, 44)
local CASH = Color3.fromRGB(70, 210, 110)

local function part(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

-- a cylinder whose axis runs along Z (Roblox cylinders run along X)
local function rodZ(model: Model, name: string, length: number, diameter: number, centre: Vector3, color: Color3, material: Enum.Material?): Part
	return part(model, name, Vector3.new(length, diameter, diameter), CFrame.new(centre) * CFrame.Angles(0, math.rad(90), 0), color, material, Enum.PartType.Cylinder)
end
-- a cylinder whose axis runs along Y (a disc lying flat)
local function discY(model: Model, name: string, thickness: number, diameter: number, centre: Vector3, color: Color3, material: Enum.Material?): Part
	return part(model, name, Vector3.new(thickness, diameter, diameter), CFrame.new(centre) * CFrame.Angles(0, 0, math.rad(90)), color, material, Enum.PartType.Cylinder)
end

local function tip(handle: BasePart, at: Vector3)
	local a = Instance.new("Attachment")
	a.Name = "Tip"
	a.Position = at
	a.Parent = handle
end

local builders: { [string]: (Model, BasePart) -> () } = {}

builders.CroupierPaddle = function(model, handle)
	rodZ(model, "Stick", 3.4, 0.16, Vector3.new(0, 0, -1.2), WOOD, Enum.Material.Wood)
	part(model, "Knob", Vector3.new(0.26, 0.26, 0.26), CFrame.new(0, 0, 0.52), GOLD, Enum.Material.Metal, Enum.PartType.Ball)
	part(model, "Blade", Vector3.new(2.0, 0.08, 0.6), CFrame.new(0, -0.04, -3.0), Color3.fromRGB(96, 62, 38), Enum.Material.Wood)
	part(model, "Trim", Vector3.new(2.04, 0.1, 0.08), CFrame.new(0, -0.04, -3.3), GOLD, Enum.Material.Metal)
	tip(handle, Vector3.new(0, 0, -3.0))
end

builders.CashBucket = function(model, handle)
	-- grip on the bail; the bucket hangs below, mouth up
	part(model, "Bail", Vector3.new(1.3, 0.08, 0.08), CFrame.new(0, 0, 0), Color3.fromRGB(180, 180, 190), Enum.Material.Metal)
	for _, s in { -1, 1 } do
		part(model, "BailSide", Vector3.new(0.08, 0.5, 0.08), CFrame.new(s * 0.63, -0.25, 0), Color3.fromRGB(180, 180, 190), Enum.Material.Metal)
	end
	discY(model, "Body", 1.1, 1.25, Vector3.new(0, -1.05, 0), Color3.fromRGB(205, 40, 50))
	discY(model, "Band", 0.18, 1.32, Vector3.new(0, -0.6, 0), GOLD, Enum.Material.Metal)
	discY(model, "Coins", 0.1, 1.12, Vector3.new(0, -0.55, 0), GOLD, Enum.Material.Metal)
	discY(model, "Stack", 0.25, 0.5, Vector3.new(0.2, -0.45, 0.15), CASH)
	tip(handle, Vector3.new(0, -0.6, 0))
end

builders.LuckyDie = function(model, handle)
	local die = part(model, "Die", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 0, -0.5), Color3.fromRGB(215, 30, 40))
	-- pips: opposite faces add up to 7
	local faces = {
		{ n = Vector3.new(0, 0, -1), count = 1 }, { n = Vector3.new(0, 0, 1), count = 6 },
		{ n = Vector3.new(0, 1, 0), count = 2 }, { n = Vector3.new(0, -1, 0), count = 5 },
		{ n = Vector3.new(1, 0, 0), count = 3 }, { n = Vector3.new(-1, 0, 0), count = 4 },
	}
	local layouts = {
		[1] = { { 0, 0 } },
		[2] = { { -1, -1 }, { 1, 1 } },
		[3] = { { -1, -1 }, { 0, 0 }, { 1, 1 } },
		[4] = { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } },
		[5] = { { -1, -1 }, { 1, -1 }, { 0, 0 }, { -1, 1 }, { 1, 1 } },
		[6] = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } },
	}
	for _, f in faces do
		local face = CFrame.lookAt(die.Position, die.Position + f.n) -- -Z = outward normal
		for _, uv in layouts[f.count] do
			local cf = face * CFrame.new(uv[1] * 0.22, uv[2] * 0.22, -0.45) * CFrame.Angles(0, math.rad(90), 0)
			part(model, "Pip", Vector3.new(0.04, 0.16, 0.16), cf, WHITE, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		end
	end
	tip(handle, Vector3.new(0, 0, -0.5))
end

builders.BillRake = function(model, handle)
	rodZ(model, "Stick", 3.6, 0.14, Vector3.new(0, 0, -1.2), Color3.fromRGB(40, 120, 60), Enum.Material.Wood)
	part(model, "Head", Vector3.new(2.6, 0.18, 0.18), CFrame.new(0, -0.05, -3.05), GOLD, Enum.Material.Metal)
	for i = 0, 8 do
		local x = -1.2 + i * 0.3
		part(model, "Tine", Vector3.new(0.06, 0.5, 0.06), CFrame.new(x, -0.35, -3.05), GOLD, Enum.Material.Metal)
	end
	tip(handle, Vector3.new(0, -0.3, -3.05))
end

builders.BillVacuum = function(model, handle)
	part(model, "Motor", Vector3.new(0.9, 0.8, 1.1), CFrame.new(0, 0.1, 0.4), Color3.fromRGB(240, 130, 30))
	part(model, "Tank", Vector3.new(0.5, 0.35, 0.6), CFrame.new(0, 0.6, 0.45), DARK)
	part(model, "Grip", Vector3.new(0.18, 0.18, 0.7), CFrame.new(0, 0.82, 0.2), DARK)
	rodZ(model, "Tube", 2.4, 0.36, Vector3.new(0, 0, -1.3), Color3.fromRGB(110, 110, 118), Enum.Material.Metal)
	rodZ(model, "Nozzle", 0.4, 0.55, Vector3.new(0, 0, -2.6), DARK)
	rodZ(model, "Mouth", 0.06, 0.6, Vector3.new(0, 0, -2.82), CASH, Enum.Material.Neon)
	tip(handle, Vector3.new(0, 0, -2.85))
end

builders.BandMagnet = function(model, handle)
	local red = Color3.fromRGB(205, 35, 35)
	part(model, "Grip", Vector3.new(0.26, 0.26, 0.6), CFrame.new(0, 0, 0.1), DARK)
	part(model, "Base", Vector3.new(1.4, 0.36, 0.36), CFrame.new(0, 0, -0.35), red)
	part(model, "Coil", Vector3.new(0.7, 0.5, 0.5), CFrame.new(0, 0, -0.35), Color3.fromRGB(184, 115, 51), Enum.Material.Metal, Enum.PartType.Cylinder)
	for _, s in { -1, 1 } do
		part(model, "Arm", Vector3.new(0.36, 0.36, 1.0), CFrame.new(s * 0.52, 0, -0.95), red)
		part(model, "Pole", Vector3.new(0.37, 0.37, 0.25), CFrame.new(s * 0.52, 0, -1.55), Color3.fromRGB(205, 205, 215), Enum.Material.Metal)
		part(model, "Glow", Vector3.new(0.3, 0.3, 0.04), CFrame.new(s * 0.52, 0, -1.69), Color3.fromRGB(90, 170, 255), Enum.Material.Neon)
	end
	tip(handle, Vector3.new(0, 0, -1.7))
end

builders.IndustrialVacuum = function(model, handle)
	local yellow = Color3.fromRGB(250, 200, 40)
	part(model, "Grip", Vector3.new(0.22, 0.6, 0.22), CFrame.new(0, -0.15, 0.1), DARK)
	rodZ(model, "Wand", 2.6, 0.5, Vector3.new(0, 0.2, -1.0), yellow)
	rodZ(model, "Stripe", 0.25, 0.53, Vector3.new(0, 0.2, -0.6), DARK)
	part(model, "Mouth", Vector3.new(1.5, 0.5, 0.55), CFrame.new(0, 0.2, -2.45), DARK)
	part(model, "MouthGlow", Vector3.new(1.4, 0.4, 0.05), CFrame.new(0, 0.2, -2.74), CASH, Enum.Material.Neon)
	local hoseIn = Instance.new("Attachment")
	hoseIn.Name = "HoseIn"
	hoseIn.Position = Vector3.new(0, 0.2, 0.35)
	hoseIn.Parent = handle
	tip(handle, Vector3.new(0, 0.2, -2.75))
end

builders.DominoChip = function(model, handle)
	-- a giant poker chip held flat
	local centre = Vector3.new(0, 0, -0.95)
	discY(model, "Chip", 0.28, 1.8, centre, Color3.fromRGB(200, 25, 40))
	discY(model, "Inlay", 0.3, 1.0, centre, WHITE)
	discY(model, "Core", 0.32, 0.55, centre, GOLD, Enum.Material.Metal)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local cf = CFrame.new(centre) * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -0.82)
		part(model, "Edge", Vector3.new(0.32, 0.3, 0.14), cf, WHITE)
	end
	tip(handle, centre)
end

-- the industrial vacuum's backpack (worn on the back): tank + motor, Attachment "HoseOut"
local function buildPack(): Model
	local model = Instance.new("Model")
	model.Name = "IndustrialVacuum_Pack"
	local root = part(model, "Handle", Vector3.new(1.4, 1.8, 0.9), CFrame.new(), Color3.fromRGB(250, 200, 40))
	part(model, "Tank", Vector3.new(1.0, 1.5, 1.0), CFrame.new(0, 0.05, 0.25) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(70, 70, 78), Enum.Material.Metal, Enum.PartType.Cylinder)
	part(model, "Strap", Vector3.new(1.5, 0.2, 1.0), CFrame.new(0, 0.6, -0.1), DARK)
	part(model, "Light", Vector3.new(0.3, 0.3, 0.05), CFrame.new(0.45, 0.6, 0.47), CASH, Enum.Material.Neon)
	local out = Instance.new("Attachment")
	out.Name = "HoseOut"
	out.Position = Vector3.new(0.5, -0.7, 0.2)
	out.Parent = root
	model.PrimaryPart = root
	return model
end

local function finish(model: Model, handle: BasePart)
	model.PrimaryPart = handle
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Massless = true
		end
	end
end

-- A fresh copy of the tool's model (final model from ReplicatedStorage.Assets.Tools if there is one, else the
-- placeholder), anchored, not collidable. `scale` resizes it around the Handle.
function ToolModels.Build(id: string, scale: number?): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local finals = assets and assets:FindFirstChild("Tools")
	local final = finals and finals:FindFirstChild(id)
	local model: Model
	if final and final:IsA("Model") and final:FindFirstChild("Handle", true) then
		model = final:Clone()
		finish(model, model:FindFirstChild("Handle", true) :: BasePart)
	else
		local builder = builders[id]
		if not builder then
			return nil
		end
		model = Instance.new("Model")
		model.Name = id
		local handle = part(model, "Handle", Vector3.new(0.3, 0.3, 0.3), CFrame.new(), DARK)
		handle.Transparency = 1
		builder(model, handle)
		finish(model, handle)
	end
	model:SetAttribute("ToolId", id)
	if scale and scale ~= 1 then
		model:ScaleTo(scale)
		-- baked clips (GltfNodeAnim) read studs per glTF unit from AnimScale: it follows the new size
		local k = model:GetAttribute("AnimScale")
		if typeof(k) == "number" then
			model:SetAttribute("AnimScale", k * scale)
		end
	end
	return model
end

-- The tool's baked clips (ReplicatedStorage.Shared.Tools.Data.<Id>: Base + clip modules), or nil for static tools.
function ToolModels.DataFor(id: string): Folder?
	local tools = script.Parent
	local data = tools:FindFirstChild("Data")
	local f = data and data:FindFirstChild(id)
	if f and f:IsA("Folder") and #f:GetChildren() > 1 then
		return f
	end
	return nil
end

-- Extra piece worn on the body (only the industrial vacuum's backpack today), or nil.
function ToolModels.BuildPack(id: string): Model?
	if id ~= "IndustrialVacuum" then
		return nil
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local finals = assets and assets:FindFirstChild("Tools")
	local final = finals and finals:FindFirstChild(id .. "_Pack")
	if final and final:IsA("Model") and final:FindFirstChild("Handle", true) then
		local model = final:Clone()
		finish(model, model:FindFirstChild("Handle", true) :: BasePart)
		return model
	end
	local model = buildPack()
	finish(model, model.PrimaryPart :: BasePart)
	return model
end

-- The thrown chip (Domino Chip), bigger than the one in the hand.
function ToolModels.BuildProjectile(id: string): Model?
	local model = ToolModels.Build(id, 1.8)
	if model then
		model.Name = id .. "_Projectile"
	end
	return model
end

return ToolModels
