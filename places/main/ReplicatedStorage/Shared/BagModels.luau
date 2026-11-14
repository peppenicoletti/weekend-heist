--!strict
-- BagModels (Agent A, 2026-11-14): PLACEHOLDER display models of the 7 bags (LoopConfig.Bags), built from plain parts
-- like B's ToolModels placeholders, for the BAG zone rack (BagService).
-- Bag space: bottom centre at the origin, the front faces -Z, up is +Y. Each bag is built at its display size, so
-- the later bags are bigger. Final models can go in ReplicatedStorage.Assets.Bags/<Id> (same convention); Build()
-- clones them when present.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BagModels = {}

local GOLD = Color3.fromRGB(222, 176, 62)
local DARK = Color3.fromRGB(24, 24, 30)
local BLACK = Color3.fromRGB(28, 28, 34)
local CASH = Color3.fromRGB(70, 210, 110)
local BAND = Color3.fromRGB(240, 222, 150)
local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)

local function part(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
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

local function block(model: Model, name: string, size: Vector3, centre: Vector3, color: Color3, material: Enum.Material?, turn: CFrame?): Part
	return part(model, name, size, CFrame.new(centre) * (turn or CFrame.identity), color, material)
end

local function ball(model: Model, name: string, diameter: number, centre: Vector3, color: Color3, material: Enum.Material?): Part
	return part(model, name, Vector3.one * diameter, CFrame.new(centre), color, material, Enum.PartType.Ball)
end

-- cylinders (Roblox cylinders run along X)
local function rodX(model: Model, name: string, length: number, diameter: number, centre: Vector3, color: Color3, material: Enum.Material?): Part
	return part(model, name, Vector3.new(length, diameter, diameter), CFrame.new(centre), color, material, Enum.PartType.Cylinder)
end
local function rodY(model: Model, name: string, length: number, diameter: number, centre: Vector3, color: Color3, material: Enum.Material?): Part
	return part(model, name, Vector3.new(length, diameter, diameter), CFrame.new(centre) * CFrame.Angles(0, 0, math.rad(90)), color, material, Enum.PartType.Cylinder)
end
local function rodZ(model: Model, name: string, length: number, diameter: number, centre: Vector3, color: Color3, material: Enum.Material?): Part
	return part(model, name, Vector3.new(length, diameter, diameter), CFrame.new(centre) * CFrame.Angles(0, math.rad(90), 0), color, material, Enum.PartType.Cylinder)
end

-- a printed mark ("$") facing the front (-Z), on an invisible card
local function mark(model: Model, name: string, size: number, centre: Vector3, text: string, color: Color3): Part
	local p = part(model, name, Vector3.new(size, size, 0.05), CFrame.new(centre), color)
	p.Transparency = 1
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 80
	gui.LightInfluence = 0.3
	gui.MaxDistance = 150
	gui.Parent = p
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = text
	label.TextScaled = true
	label.TextColor3 = color
	label.FontFace = FONT
	label.Parent = gui
	return p
end

-- a bundle of banknotes with its paper band
local function cash(model: Model, name: string, size: Vector3, centre: Vector3, turn: CFrame)
	block(model, name, size, centre, CASH, Enum.Material.SmoothPlastic, turn)
	block(model, name .. "Band", Vector3.new(size.X * 0.22, size.Y + 0.02, size.Z + 0.02), centre, BAND, Enum.Material.SmoothPlastic, turn)
end

local builders: { [string]: (Model) -> () } = {}

-- 1: a small leather drawstring pouch with a gold coin badge
builders.PocketPouch = function(m)
	local LEATHER = Color3.fromRGB(150, 98, 60)
	local NECK = Color3.fromRGB(118, 74, 44)
	ball(m, "Body", 1.1, Vector3.new(0, 0.55, 0), LEATHER, Enum.Material.Leather)
	rodY(m, "Neck", 0.24, 0.44, Vector3.new(0, 1.12, 0), NECK, Enum.Material.Leather)
	rodY(m, "Ruffle", 0.2, 0.66, Vector3.new(0, 1.32, 0), LEATHER, Enum.Material.Leather)
	rodY(m, "Tie", 0.08, 0.5, Vector3.new(0, 1.1, 0), GOLD, Enum.Material.Fabric)
	block(m, "TieEndL", Vector3.new(0.06, 0.26, 0.06), Vector3.new(-0.07, 0.98, -0.36), GOLD, Enum.Material.Fabric, CFrame.Angles(math.rad(38), 0, math.rad(10)))
	block(m, "TieEndR", Vector3.new(0.06, 0.22, 0.06), Vector3.new(0.07, 1.0, -0.35), GOLD, Enum.Material.Fabric, CFrame.Angles(math.rad(38), 0, math.rad(-10)))
	rodZ(m, "Coin", 0.06, 0.4, Vector3.new(0, 0.55, -0.55), GOLD, Enum.Material.Metal)
	mark(m, "Mark", 0.3, Vector3.new(0, 0.55, -0.6), "$", Color3.fromRGB(110, 70, 20))
end

-- 2: a tan leather messenger bag, its flap buckled, cash showing at the back
builders.CashSatchel = function(m)
	local TAN = Color3.fromRGB(198, 150, 96)
	local FLAP = Color3.fromRGB(122, 78, 46)
	local STRAP = Color3.fromRGB(100, 64, 38)
	block(m, "Body", Vector3.new(1.6, 1.15, 0.52), Vector3.new(0, 0.575, 0), TAN, Enum.Material.Leather)
	block(m, "FlapTop", Vector3.new(1.66, 0.08, 0.32), Vector3.new(0, 1.19, -0.12), FLAP, Enum.Material.Leather)
	block(m, "FlapFront", Vector3.new(1.66, 0.72, 0.08), Vector3.new(0, 0.87, -0.3), FLAP, Enum.Material.Leather)
	block(m, "Buckle", Vector3.new(0.3, 0.22, 0.05), Vector3.new(0, 0.56, -0.345), GOLD, Enum.Material.Metal)
	block(m, "BuckleHole", Vector3.new(0.14, 0.08, 0.02), Vector3.new(0, 0.56, -0.375), DARK)
	local tilt = math.rad(25)
	block(m, "StrapL", Vector3.new(0.12, 0.8, 0.07), Vector3.new(-0.62, 1.5, 0.1), STRAP, Enum.Material.Leather, CFrame.Angles(0, 0, -tilt))
	block(m, "StrapR", Vector3.new(0.12, 0.8, 0.07), Vector3.new(0.62, 1.5, 0.1), STRAP, Enum.Material.Leather, CFrame.Angles(0, 0, tilt))
	block(m, "StrapTop", Vector3.new(1.0, 0.12, 0.07), Vector3.new(0, 1.84, 0.1), STRAP, Enum.Material.Leather)
	cash(m, "CashA", Vector3.new(0.6, 0.16, 0.22), Vector3.new(0.32, 1.2, 0.12), CFrame.Angles(0, math.rad(8), math.rad(-6)))
	cash(m, "CashB", Vector3.new(0.5, 0.14, 0.2), Vector3.new(-0.3, 1.19, 0.13), CFrame.Angles(0, math.rad(-10), math.rad(5)))
end

-- 3: a blue gym duffel with white stripes and a padded grip
builders.GymDuffel = function(m)
	local BLUE = Color3.fromRGB(46, 98, 210)
	local NAVY = Color3.fromRGB(24, 32, 70)
	local STRIPE = Color3.fromRGB(240, 240, 245)
	rodX(m, "Body", 2.0, 1.06, Vector3.new(0, 0.53, 0), BLUE, Enum.Material.Fabric)
	rodX(m, "CapL", 0.14, 1.12, Vector3.new(-1.0, 0.53, 0), NAVY, Enum.Material.Fabric)
	rodX(m, "CapR", 0.14, 1.12, Vector3.new(1.0, 0.53, 0), NAVY, Enum.Material.Fabric)
	rodX(m, "StripeL", 0.12, 1.08, Vector3.new(-0.62, 0.53, 0), STRIPE, Enum.Material.Fabric)
	rodX(m, "StripeR", 0.12, 1.08, Vector3.new(0.62, 0.53, 0), STRIPE, Enum.Material.Fabric)
	block(m, "Zip", Vector3.new(1.84, 0.05, 0.12), Vector3.new(0, 1.06, 0), BLACK)
	block(m, "ZipPull", Vector3.new(0.07, 0.05, 0.2), Vector3.new(0.5, 1.08, -0.1), Color3.fromRGB(205, 210, 220), Enum.Material.Metal)
	block(m, "Pocket", Vector3.new(0.86, 0.44, 0.1), Vector3.new(0, 0.46, -0.5), NAVY, Enum.Material.Fabric)
	block(m, "PocketZip", Vector3.new(0.8, 0.04, 0.03), Vector3.new(0, 0.64, -0.56), BLACK)
	block(m, "HandleL", Vector3.new(0.1, 0.5, 0.1), Vector3.new(-0.4, 1.25, 0), BLACK)
	block(m, "HandleR", Vector3.new(0.1, 0.5, 0.1), Vector3.new(0.4, 1.25, 0), BLACK)
	block(m, "HandleTop", Vector3.new(0.9, 0.1, 0.1), Vector3.new(0, 1.5, 0), BLACK)
	block(m, "Grip", Vector3.new(0.34, 0.16, 0.16), Vector3.new(0, 1.5, 0), NAVY, Enum.Material.Fabric)
end

-- 4: a black heist backpack with red zips, a rounded top and a front pocket
builders.HeistBackpack = function(m)
	local CHARCOAL = Color3.fromRGB(52, 52, 60)
	local POCKET = Color3.fromRGB(66, 66, 76)
	local RED = Color3.fromRGB(214, 44, 56)
	local STRAP = Color3.fromRGB(30, 30, 36)
	block(m, "Body", Vector3.new(1.4, 1.3, 0.86), Vector3.new(0, 0.65, 0), CHARCOAL, Enum.Material.Fabric)
	rodZ(m, "Top", 0.84, 1.4, Vector3.new(0, 1.3, 0), CHARCOAL, Enum.Material.Fabric)
	block(m, "Pocket", Vector3.new(1.0, 0.72, 0.24), Vector3.new(0, 0.48, -0.53), POCKET, Enum.Material.Fabric)
	block(m, "PocketZip", Vector3.new(0.92, 0.05, 0.03), Vector3.new(0, 0.8, -0.66), RED)
	block(m, "PocketPull", Vector3.new(0.06, 0.16, 0.03), Vector3.new(0.3, 0.73, -0.665), RED)
	block(m, "TopZip", Vector3.new(1.3, 0.05, 0.05), Vector3.new(0, 1.3, -0.44), RED)
	block(m, "Handle", Vector3.new(0.46, 0.08, 0.1), Vector3.new(0, 2.12, 0), RED)
	block(m, "HandleL", Vector3.new(0.08, 0.16, 0.1), Vector3.new(-0.19, 2.03, 0), RED)
	block(m, "HandleR", Vector3.new(0.08, 0.16, 0.1), Vector3.new(0.19, 2.03, 0), RED)
	block(m, "StrapL", Vector3.new(0.22, 1.5, 0.1), Vector3.new(-0.38, 1.0, 0.48), STRAP, Enum.Material.Fabric)
	block(m, "StrapR", Vector3.new(0.22, 1.5, 0.1), Vector3.new(0.38, 1.0, 0.48), STRAP, Enum.Material.Fabric)
	mark(m, "Mark", 0.42, Vector3.new(0, 0.46, -0.68), "$", RED)
end

-- 5: a burlap money sack tied with gold rope, a big green dollar sign
builders.MoneySack = function(m)
	local BURLAP = Color3.fromRGB(206, 172, 112)
	local NECK = Color3.fromRGB(184, 150, 94)
	ball(m, "Body", 1.9, Vector3.new(0, 0.95, 0), BURLAP, Enum.Material.Fabric)
	rodY(m, "Seat", 0.12, 1.3, Vector3.new(0, 0.06, 0), BURLAP, Enum.Material.Fabric)
	rodY(m, "Neck", 0.36, 0.62, Vector3.new(0, 1.98, 0), NECK, Enum.Material.Fabric)
	rodY(m, "Rope", 0.12, 0.7, Vector3.new(0, 1.96, 0), GOLD, Enum.Material.Fabric)
	rodY(m, "Ruffle", 0.24, 0.84, Vector3.new(0, 2.26, 0), BURLAP, Enum.Material.Fabric)
	for k = 0, 5 do
		local a = math.rad(k * 60 + 15)
		local radial = Vector3.new(math.cos(a), 0, math.sin(a))
		local at = Vector3.new(0, 2.36 + (k % 2) * 0.05, 0) + radial * 0.38
		part(m, "Fold", Vector3.new(0.2, 0.24, 0.1), CFrame.lookAt(at, at + radial) * CFrame.Angles(math.rad(-25), 0, 0), BURLAP, Enum.Material.Fabric)
	end
	mark(m, "Mark", 0.85, Vector3.new(0, 0.95, -0.96), "$", Color3.fromRGB(32, 112, 56))
end

-- 6: a ribbed steel briefcase with gold locks
builders.ArmoredCase = function(m)
	local STEEL = Color3.fromRGB(172, 176, 186)
	local RIB = Color3.fromRGB(126, 131, 142)
	local CORNER = Color3.fromRGB(42, 42, 48)
	block(m, "Body", Vector3.new(2.1, 1.36, 0.62), Vector3.new(0, 0.68, 0), STEEL, Enum.Material.Metal)
	block(m, "RibLow", Vector3.new(2.14, 0.1, 0.66), Vector3.new(0, 0.42, 0), RIB, Enum.Material.Metal)
	block(m, "RibHigh", Vector3.new(2.14, 0.1, 0.66), Vector3.new(0, 0.8, 0), RIB, Enum.Material.Metal)
	block(m, "Seam", Vector3.new(2.12, 0.04, 0.64), Vector3.new(0, 1.1, 0), CORNER)
	for _, side in { -1, 1 } do
		for _, y in { 0.09, 1.27 } do
			block(m, "Corner", Vector3.new(0.2, 0.2, 0.68), Vector3.new(side * 0.97, y, 0), CORNER, Enum.Material.Metal)
		end
		block(m, "Lock", Vector3.new(0.26, 0.18, 0.06), Vector3.new(side * 0.56, 1.1, -0.34), GOLD, Enum.Material.Metal)
		block(m, "Keyhole", Vector3.new(0.05, 0.09, 0.02), Vector3.new(side * 0.56, 1.09, -0.375), DARK)
		block(m, "HandleLeg", Vector3.new(0.1, 0.22, 0.14), Vector3.new(side * 0.32, 1.46, 0), BLACK, Enum.Material.Rubber)
	end
	block(m, "Handle", Vector3.new(0.76, 0.13, 0.17), Vector3.new(0, 1.6, 0), BLACK, Enum.Material.Rubber)
end

-- 7: a gunmetal vault trunk with gold bands, a dial lock and cash squeezed out under the lid
builders.VaultTrunk = function(m)
	local GUN = Color3.fromRGB(58, 62, 74)
	local LID = Color3.fromRGB(70, 75, 90)
	block(m, "Body", Vector3.new(2.3, 1.15, 1.36), Vector3.new(0, 0.575, 0), GUN, Enum.Material.Metal)
	rodX(m, "Lid", 2.28, 1.36, Vector3.new(0, 1.15, 0), LID, Enum.Material.Metal)
	block(m, "Seam", Vector3.new(2.32, 0.05, 1.38), Vector3.new(0, 1.15, 0), DARK)
	block(m, "Foot", Vector3.new(2.38, 0.12, 1.44), Vector3.new(0, 0.05, 0), GOLD, Enum.Material.Metal)
	for _, x in { -0.78, 0.78 } do
		block(m, "Band", Vector3.new(0.16, 1.18, 1.4), Vector3.new(x, 0.58, 0), GOLD, Enum.Material.Metal)
		rodX(m, "LidBand", 0.16, 1.4, Vector3.new(x, 1.15, 0), GOLD, Enum.Material.Metal)
	end
	for _, x in { -1.15, 1.15 } do
		for _, z in { -0.68, 0.68 } do
			block(m, "Edge", Vector3.new(0.16, 1.18, 0.16), Vector3.new(x, 0.58, z), GOLD, Enum.Material.Metal)
		end
	end
	rodZ(m, "DialRing", 0.1, 0.66, Vector3.new(0, 0.62, -0.72), GOLD, Enum.Material.Metal)
	rodZ(m, "Dial", 0.06, 0.44, Vector3.new(0, 0.62, -0.78), DARK, Enum.Material.Metal)
	ball(m, "Knob", 0.16, Vector3.new(0, 0.62, -0.82), GOLD, Enum.Material.Metal)
	cash(m, "CashA", Vector3.new(0.5, 0.07, 0.35), Vector3.new(-0.4, 1.17, -0.66), CFrame.Angles(math.rad(-10), math.rad(10), 0))
	cash(m, "CashB", Vector3.new(0.46, 0.07, 0.33), Vector3.new(0.42, 1.17, -0.66), CFrame.Angles(math.rad(-8), math.rad(-14), 0))
end

-- a bag's display model (final asset if there is one, else the placeholder); scale is optional
function BagModels.Build(id: string, scale: number?): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local finals = assets and assets:FindFirstChild("Bags")
	local final = finals and finals:FindFirstChild(id)
	if final and final:IsA("Model") then
		local model = final:Clone()
		if scale and scale ~= 1 then
			model:ScaleTo(model:GetScale() * scale)
		end
		return model
	end
	local builder = builders[id]
	if not builder then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = id
	builder(model)
	model.WorldPivot = CFrame.identity
	if scale and scale ~= 1 then
		model:ScaleTo(scale)
	end
	return model
end

return BagModels
