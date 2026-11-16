--!strict
-- WeaponModels (Agent B, 2026-11-16): PLACEHOLDER models of the armory weapons, built from plain parts.
-- Same space as the tools (Shared/Tools/ToolModels): the part "Handle" is the grip at the origin, the weapon points
-- along -Z, up is +Y. Attachments on Handle: "Muzzle" (guns: where shots and the flash come from), "TrailA" /
-- "TrailB" (bat: the swing trail runs between them).
-- Final models: put them in ReplicatedStorage.Assets.Weapons/<Id> with the same convention; Build() clones those first.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponModels = {}

local WOOD = Color3.fromRGB(205, 160, 100)
local TAPE = Color3.fromRGB(30, 30, 34)
local GUNMETAL = Color3.fromRGB(46, 47, 54)
local STEEL = Color3.fromRGB(88, 90, 98)
local POLYMER = Color3.fromRGB(28, 28, 30)
local TAN = Color3.fromRGB(150, 128, 92)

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

local function attach(handle: BasePart, name: string, at: Vector3)
	local a = Instance.new("Attachment")
	a.Name = name
	a.Position = at
	a.Parent = handle
end

local builders: { [string]: (Model) -> BasePart } = {}

-- about 3 studs: taped grip and knob, a long taper to the barrel
builders.BaseballBat = function(m: Model): BasePart
	local handle = rodZ(m, "Handle", 1.3, 0.22, Vector3.new(0, 0, -0.3), TAPE, Enum.Material.Fabric)
	rodZ(m, "Knob", 0.1, 0.34, Vector3.new(0, 0, 0.4), WOOD, Enum.Material.Wood)
	rodZ(m, "Taper1", 0.5, 0.27, Vector3.new(0, 0, -1.15), WOOD, Enum.Material.Wood)
	rodZ(m, "Taper2", 0.5, 0.34, Vector3.new(0, 0, -1.6), WOOD, Enum.Material.Wood)
	rodZ(m, "Barrel", 1.0, 0.42, Vector3.new(0, 0, -2.3), WOOD, Enum.Material.Wood)
	part(m, "Cap", Vector3.new(0.42, 0.42, 0.42), CFrame.new(0, 0, -2.8), WOOD, Enum.Material.Wood, Enum.PartType.Ball)
	attach(handle, "TrailA", handle.CFrame:PointToObjectSpace(Vector3.new(0, 0, -1.4)))
	attach(handle, "TrailB", handle.CFrame:PointToObjectSpace(Vector3.new(0, 0, -2.95)))
	return handle
end

-- the old pistol placeholder, now only the fallback of the card fan (its final model is Assets.Weapons.CardFan)
builders.CardFan = function(m: Model): BasePart
	local handle = part(m, "Handle", Vector3.new(0.24, 0.62, 0.3), CFrame.new(0, -0.05, 0.05) * CFrame.Angles(math.rad(-12), 0, 0), POLYMER)
	part(m, "Frame", Vector3.new(0.24, 0.2, 0.95), CFrame.new(0, 0.3, -0.25), POLYMER)
	part(m, "Slide", Vector3.new(0.27, 0.2, 1.05), CFrame.new(0, 0.48, -0.27), STEEL, Enum.Material.Metal)
	part(m, "Guard", Vector3.new(0.08, 0.06, 0.3), CFrame.new(0, 0.1, -0.28), POLYMER)
	part(m, "Sight", Vector3.new(0.06, 0.07, 0.06), CFrame.new(0, 0.61, -0.72), STEEL, Enum.Material.Metal)
	rodZ(m, "MuzzleRing", 0.06, 0.14, Vector3.new(0, 0.46, -0.8), GUNMETAL, Enum.Material.Metal)
	attach(handle, "Muzzle", handle.CFrame:PointToObjectSpace(Vector3.new(0, 0.46, -0.86)))
	return handle
end

-- the old rifle placeholder, now only the fallback of the casino pistol (its final model is Assets.Weapons.CasinoPistol)
builders.CasinoPistol = function(m: Model): BasePart
	local handle = part(m, "Handle", Vector3.new(0.2, 0.5, 0.26), CFrame.new(0, -0.05, 0.05) * CFrame.Angles(math.rad(-15), 0, 0), POLYMER)
	part(m, "Receiver", Vector3.new(0.28, 0.36, 1.5), CFrame.new(0, 0.32, -0.3), GUNMETAL, Enum.Material.Metal)
	part(m, "Rail", Vector3.new(0.14, 0.06, 1.4), CFrame.new(0, 0.53, -0.35), POLYMER)
	part(m, "Sight", Vector3.new(0.16, 0.16, 0.3), CFrame.new(0, 0.63, -0.1), POLYMER)
	part(m, "Handguard", Vector3.new(0.26, 0.28, 0.85), CFrame.new(0, 0.3, -1.38), TAN)
	rodZ(m, "Barrel", 0.75, 0.1, Vector3.new(0, 0.34, -2.15), GUNMETAL, Enum.Material.Metal)
	rodZ(m, "FlashHider", 0.18, 0.15, Vector3.new(0, 0.34, -2.56), POLYMER, Enum.Material.Metal)
	part(m, "Magazine", Vector3.new(0.17, 0.62, 0.3), CFrame.new(0, -0.08, -0.62) * CFrame.Angles(math.rad(14), 0, 0), POLYMER)
	part(m, "Stock", Vector3.new(0.22, 0.42, 0.75), CFrame.new(0, 0.22, 0.75), TAN)
	part(m, "ButtPad", Vector3.new(0.24, 0.46, 0.08), CFrame.new(0, 0.22, 1.15), POLYMER)
	attach(handle, "Muzzle", handle.CFrame:PointToObjectSpace(Vector3.new(0, 0.34, -2.68)))
	return handle
end

-- a new copy (anchored parts, Handle the PrimaryPart, pivot at the grip). nil for an unknown id.
function WeaponModels.Build(id: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Weapons")
	local final = folder and folder:FindFirstChild(id)
	if final and final:IsA("Model") then
		return final:Clone()
	end
	local build = builders[id]
	if not build then
		return nil
	end
	local m = Instance.new("Model")
	m.Name = id
	local handle = build(m)
	m.PrimaryPart = handle
	-- with a PrimaryPart the model's pivot is the Handle's pivot: put it on the model origin (the grip, -Z forward),
	-- not on the Handle's own (rotated) frame
	handle.PivotOffset = handle.CFrame:Inverse()
	return m
end

return WeaponModels
