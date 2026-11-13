--!strict
-- IntroVault (Agent B): the opening shot, client-only (other players never see it).
-- Same beats as the user's reference: dark room -> spotlights switch on and sweep -> rumble, glowing cracks and
-- sparks -> the wall bursts with a white flash -> the camera flies out through the hole and lands on the menu view.
-- Theme: the room is the heist vault (steel walls, cash and gold stacks); the hole opens onto the real casino.
-- IntroVault.play(menuCF, onArrive) builds the room right behind the menu camera, plays (~7.5 s) and returns a
-- handle with Skip(). onArrive runs exactly once (end of the flight, or at once on Skip).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local TEX_GLOW = "rbxassetid://117106084018461" -- soft glow (LihFolk Asset Pack, see UpgradeMachineVFX)
local TEX_STREAK = "rbxassetid://122941700814757" -- spark streak
local SND_CRASH = "rbxassetid://1841351403" -- Creator Store, Roblox-licensed (APM Music): Granular Thumpatron Metal Crash Hit 2

local W, H, D = 28, 16, 26 -- room width, height, depth (studs)
local BRICK = 1.4

export type Handle = { Skip: () -> () }

local IntroVault = {}

local function part(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function inside(poly: { Vector2 }, x: number, y: number): boolean
	local ok = false
	local j = #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a.Y > y) ~= (b.Y > y) and x < (b.X - a.X) * (y - a.Y) / (b.Y - a.Y) + a.X then
			ok = not ok
		end
		j = i
	end
	return ok
end

function IntroVault.play(menuCF: CFrame, onArrive: () -> ()): Handle
	local camera = workspace.CurrentCamera
	local rng = Random.new(7)
	local look = menuCF.LookVector
	local flat = Vector3.new(look.X, 0, look.Z).Unit
	local wallBase = menuCF.Position - flat * 12
	local floorY = menuCF.Position.Y - 7
	local origin = Vector3.new(wallBase.X, floorY, wallBase.Z)
	-- room frame: -Z (LookVector) points out through the wall towards the casino, the room is on +Z
	local F = CFrame.lookAt(origin, origin + flat)

	local model = Instance.new("Model")
	model.Name = "WH_IntroVault (client)"

	-- shell -------------------------------------------------------------------------------------------------
	local steel = Color3.fromRGB(44, 47, 54)
	part(model, Vector3.new(W, 1, D), F * CFrame.new(0, -0.5, D / 2), Color3.fromRGB(30, 32, 38), Enum.Material.DiamondPlate)
	part(model, Vector3.new(W, 1, D), F * CFrame.new(0, H + 0.5, D / 2), Color3.fromRGB(20, 21, 26), Enum.Material.Metal)
	part(model, Vector3.new(W, H + 2, 1), F * CFrame.new(0, H / 2, D + 0.5), steel, Enum.Material.Metal)
	for _, s in { -1, 1 } do
		part(model, Vector3.new(1, H + 2, D + 2), F * CFrame.new(s * (W / 2 + 0.5), H / 2, D / 2), steel, Enum.Material.Metal)
		for z = 3, D - 2, 4 do -- steel ribs
			part(model, Vector3.new(0.6, H, 0.8), F * CFrame.new(s * (W / 2 - 0.3), H / 2, z), Color3.fromRGB(58, 61, 69), Enum.Material.Metal)
		end
	end

	-- loot stacks (cash and gold), so it reads as the vault ----------------------------------------------------
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local bundle = assets and assets:FindFirstChild("MoneyBundle")
	local gold = assets and assets:FindFirstChild("GoldBar")
	local function stack(template: Instance?, at: CFrame, cols: number, rows: number, layers: number)
		if not (template and template:IsA("BasePart")) then
			return
		end
		local s = template.Size
		for l = 0, layers - 1 do
			for c = 0, cols - 1 do
				for r = 0, rows - 1 do
					local p = template:Clone()
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					p.CFrame = at * CFrame.new((c - (cols - 1) / 2) * s.X * 1.02, s.Y / 2 + l * s.Y, (r - (rows - 1) / 2) * s.Z * 1.05)
						* CFrame.Angles(0, math.rad(rng:NextNumber(-3, 3)), 0)
					p.Parent = model
				end
			end
		end
	end
	stack(bundle, F * CFrame.new(-9, 0, 9), 3, 3, 4)
	stack(bundle, F * CFrame.new(9, 0, 12), 3, 2, 5)
	stack(gold, F * CFrame.new(-8.5, 0, 17), 2, 3, 3)
	stack(gold, F * CFrame.new(8.5, 0, 5), 2, 2, 2)

	-- the wall that breaks: steel bricks, a jagged hole region, glowing crack lines ----------------------------
	local poly: { Vector2 } = {}
	local N = 13
	for i = 0, N - 1 do
		local a = i / N * math.pi * 2
		local r = rng:NextNumber(3.6, 6.4)
		table.insert(poly, Vector2.new(0.4 + math.cos(a) * r * 1.15, 7 + math.sin(a) * r))
	end
	local holeBricks: { Part } = {}
	local cols = math.ceil(W / BRICK)
	local rows = math.ceil(H / BRICK)
	for c = 0, cols - 1 do
		for r = 0, rows - 1 do
			local x = -W / 2 + (c + 0.5) * BRICK
			local y = (r + 0.5) * BRICK
			local shade = rng:NextInteger(-5, 5)
			local b = part(model, Vector3.new(BRICK * 0.98, BRICK * 0.98, 1.2), F * CFrame.new(x, y, 0),
				Color3.fromRGB(46 + shade, 49 + shade, 57 + shade), Enum.Material.Metal)
			if inside(poly, x, y) then
				table.insert(holeBricks, b)
			end
		end
	end
	local cracks: { Part } = {}
	local crackColor = Color3.fromRGB(255, 150, 50)
	local function crackLine(a: Vector2, b: Vector2)
		local len = (b - a).Magnitude
		local mid = (a + b) / 2
		local ang = math.atan2(b.Y - a.Y, b.X - a.X)
		local p = part(model, Vector3.new(len + 0.1, 0.14, 0.05), F * CFrame.new(mid.X, mid.Y, 0.63) * CFrame.Angles(0, 0, ang),
			crackColor, Enum.Material.Neon)
		p.CastShadow = false
		p.Transparency = 1
		table.insert(cracks, p)
	end
	for i = 1, #poly do
		crackLine(poly[i], poly[i % #poly + 1])
	end
	for i = 1, #poly, 3 do -- a few cracks running out from the hole
		local v = poly[i]
		local dir = (v - Vector2.new(0.4, 7)).Unit
		local tip = v + dir * rng:NextNumber(1.5, 3) + Vector2.new(rng:NextNumber(-0.8, 0.8), rng:NextNumber(-0.8, 0.8))
		crackLine(v, tip)
	end

	-- sparks spitting from the cracks (towards the camera, inside the room)
	local sparkEmitters: { ParticleEmitter } = {}
	for i = 1, #poly, 2 do
		local v = poly[i]
		local holder = part(model, Vector3.new(0.2, 0.2, 0.2), F * CFrame.new(v.X, v.Y, 0.7) * CFrame.Angles(0, math.pi, 0), crackColor, Enum.Material.SmoothPlastic)
		holder.Transparency = 1
		local e = Instance.new("ParticleEmitter")
		e.Texture = TEX_STREAK
		e.Color = ColorSequence.new(Color3.fromRGB(255, 240, 200), Color3.fromRGB(255, 120, 30))
		e.LightEmission = 1
		e.Brightness = 2
		e.Orientation = Enum.ParticleOrientation.VelocityParallel
		e.Size = NumberSequence.new(0.35, 0.05)
		e.Squash = NumberSequence.new(1.6)
		e.Lifetime = NumberRange.new(0.25, 0.55)
		e.Speed = NumberRange.new(12, 24)
		e.SpreadAngle = Vector2.new(50, 50)
		e.Acceleration = Vector3.new(0, -30, 0)
		e.Drag = 1.5
		e.Rate = 0
		e.EmissionDirection = Enum.NormalId.Front
		e.Parent = holder
		table.insert(sparkEmitters, e)
	end

	-- spotlights: fixtures on the floor, volumetric beams that sweep -----------------------------------------
	type Spot = { Fixture: Part, A0: Attachment, A1: Attachment, Beam: Beam, Light: SpotLight, Base: Vector3, Amp: number, Speed: number, Phase: number }
	local spots: { Spot } = {}
	local fixtures = {
		{ -12, 3, -6, 13, 1.6 }, { 12, 3, 6, 13, 1.6 }, { -12, 12, -3, 14, 1.2 }, { 12, 12, 3, 14, 1.2 },
		{ -7, 22, -2, 15, 1.0 }, { 7, 22, 2, 15, 1.0 }, { 0, 24, 0, 16, 0.8 }, { -3.5, 1.5, 0, 14, 1.4 },
	}
	for i, f in fixtures do
		local fixture = part(model, Vector3.new(0.9, 0.5, 0.9), F * CFrame.new(f[1], 0.25, f[2]), Color3.fromRGB(15, 15, 18), Enum.Material.Metal)
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0.3, 0)
		a0.Parent = fixture
		local a1 = Instance.new("Attachment")
		a1.Parent = workspace.Terrain
		local base = (F * CFrame.new(f[3], f[4], f[2] - 2)).Position
		a1.WorldPosition = base
		local beam = Instance.new("Beam")
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Texture = TEX_GLOW
		beam.TextureMode = Enum.TextureMode.Stretch
		beam.Width0 = 0.5
		beam.Width1 = 5
		beam.FaceCamera = true
		beam.LightEmission = 0.7
		beam.LightInfluence = 0
		beam.Color = ColorSequence.new(Color3.fromRGB(225, 232, 255))
		beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(0.6, 0.75), NumberSequenceKeypoint.new(1, 1) })
		beam.Segments = 1
		beam.Enabled = false
		beam.Parent = fixture
		local la = Instance.new("Attachment")
		la.Parent = fixture
		local light = Instance.new("SpotLight")
		light.Brightness = 1.6
		light.Range = 26
		light.Angle = 30
		light.Color = Color3.fromRGB(215, 225, 255)
		light.Face = Enum.NormalId.Front
		light.Shadows = false
		light.Enabled = false
		light.Parent = la
		table.insert(spots, { Fixture = fixture, A0 = a0, A1 = a1, Beam = beam, Light = light, Base = base, Amp = f[5] * 3, Speed = 0.5 + (i % 3) * 0.15, Phase = i * 1.3 })
	end

	model.Parent = workspace

	-- the room stands inside the real casino: hide (this client only) every map part that reaches into it, e.g. the
	-- slot machines of the island underneath; restored when the intro ends
	local hiddenParts: { [BasePart]: number } = {}
	do
		local inv = F:Inverse()
		local minB, maxB = Vector3.new(-W / 2, 0, 0.6), Vector3.new(W / 2, H, D) -- room interior, behind the wall face
		for _, d in workspace:GetDescendants() do
			if d:IsA("BasePart") and d ~= workspace.Terrain and not d:IsDescendantOf(model) and d.Transparency < 1 then
				local s = d.Size
				if math.max(s.X, s.Y, s.Z) < 60 then -- big shells (floor, ceiling, outer walls) stay
					local rel = inv * d.CFrame
					local r, u, l = rel.RightVector, rel.UpVector, rel.LookVector
					local ext = Vector3.new(
						math.abs(r.X) * s.X + math.abs(u.X) * s.Y + math.abs(l.X) * s.Z,
						math.abs(r.Y) * s.X + math.abs(u.Y) * s.Y + math.abs(l.Y) * s.Z,
						math.abs(r.Z) * s.X + math.abs(u.Z) * s.Y + math.abs(l.Z) * s.Z
					) / 2
					local p = rel.Position
					if p.X + ext.X > minB.X and p.X - ext.X < maxB.X and p.Y + ext.Y > minB.Y and p.Y - ext.Y < maxB.Y
						and p.Z + ext.Z > minB.Z and p.Z - ext.Z < maxB.Z then
						hiddenParts[d] = d.LocalTransparencyModifier
						d.LocalTransparencyModifier = 1
					end
				end
			end
		end
	end
	local function restoreHidden()
		for p, was in hiddenParts do
			if p.Parent then
				p.LocalTransparencyModifier = was
			end
		end
		table.clear(hiddenParts)
	end

	-- darkness while inside -----------------------------------------------------------------------------------
	local saved = { Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, Exposure = Lighting.ExposureCompensation }
	Lighting.Ambient = Color3.fromRGB(18, 20, 28)
	Lighting.OutdoorAmbient = Color3.fromRGB(18, 20, 28)
	Lighting.ExposureCompensation = -0.5
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "WH_IntroGrade"
	cc.Brightness = -0.06
	cc.Contrast = 0.15
	cc.Saturation = -0.25
	cc.TintColor = Color3.fromRGB(215, 222, 255)
	cc.Parent = Lighting
	local function restoreLighting(time: number)
		local info = TweenInfo.new(time)
		TweenService:Create(Lighting, info, { Ambient = saved.Ambient, OutdoorAmbient = saved.OutdoorAmbient, ExposureCompensation = saved.Exposure }):Play()
		if cc.Parent then
			local t = TweenService:Create(cc, info, { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) })
			t.Completed:Once(function()
				cc:Destroy()
			end)
			t:Play()
		end
	end

	-- flash overlay ----------------------------------------------------------------------------------------
	local flashGui = Instance.new("ScreenGui")
	flashGui.Name = "WH_IntroFlash"
	flashGui.IgnoreGuiInset = true
	flashGui.DisplayOrder = 900
	flashGui.ResetOnSpawn = false
	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.fromRGB(255, 252, 245)
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.Parent = flashGui
	flashGui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")

	-- camera rig -----------------------------------------------------------------------------------------------
	camera.CameraType = Enum.CameraType.Scriptable
	local wallCentre = (F * CFrame.new(0, 7, 0)).Position
	local camFrom = (F * CFrame.new(0, 7.5, D - 3)).Position
	local camTo = (F * CFrame.new(0, 7.2, D - 8)).Position
	local shake = 0
	local driftT = 0
	local flying = false
	local arrived = false
	local skipped = false
	local clock = 0
	local camTween: Tween? = nil

	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		clock += dt
		for _, s in spots do
			local off = math.sin(clock * s.Speed + s.Phase) * s.Amp
			local target = s.Base + F:VectorToWorldSpace(Vector3.new(off, math.cos(clock * s.Speed * 0.7 + s.Phase) * 1.2, 0))
			s.A1.WorldPosition = target
			local from = s.Fixture.Position + Vector3.new(0, 0.3, 0)
			;(s.Light.Parent :: Attachment).WorldCFrame = CFrame.lookAt(from, target)
		end
		if not flying then
			driftT = math.min(driftT + dt / 4.2, 1)
			local p = camFrom:Lerp(camTo, driftT * driftT * (3 - 2 * driftT))
			local jitter = if shake > 0
				then CFrame.Angles(rng:NextNumber(-1, 1) * shake * 0.02, rng:NextNumber(-1, 1) * shake * 0.02, rng:NextNumber(-1, 1) * shake * 0.015)
				else CFrame.identity
			camera.CFrame = CFrame.lookAt(p, wallCentre) * jitter
		end
	end)

	local function cleanup()
		if conn.Connected then
			conn:Disconnect()
		end
		for _, s in spots do
			s.A1:Destroy()
		end
		model:Destroy()
		flashGui:Destroy()
		restoreHidden()
	end
	local function arrive()
		if arrived then
			return
		end
		arrived = true
		onArrive()
	end

	local function playCrash()
		local s = Instance.new("Sound")
		s.SoundId = SND_CRASH
		s.Volume = 0.35 -- user: quieter explosion (2026-11-12)
		local g = SoundService:FindFirstChild("SFX")
		if g and g:IsA("SoundGroup") then
			s.SoundGroup = g
		end
		s.Parent = SoundService
		s:Play()
		s.Ended:Once(function()
			s:Destroy()
		end)
	end

	-- timeline ---------------------------------------------------------------------------------------------
	task.spawn(function()
		local function wait(t: number): boolean
			local e = 0
			while e < t do
				if skipped then
					return false
				end
				e += task.wait()
			end
			return not skipped
		end
		-- 0-1.1 s: darkness (the loading screen fades out over this)
		if not wait(1.1) then return end
		-- 1.1-2.3 s: the lights come on one by one
		for _, s in spots do
			s.Beam.Enabled = true
			s.Light.Enabled = true
			if not wait(0.15) then return end
		end
		if not wait(1.0) then return end
		-- 3.3-4.3 s: rumble, cracks spread and glow, sparks
		local crackStart = clock
		local rumble = true
		task.spawn(function()
			while rumble and not skipped do
				local k = math.clamp((clock - crackStart) / 1.0, 0, 1)
				shake = 0.3 + k * 1.2
				for i, c in cracks do
					local on = k * #cracks >= i - 1
					c.Transparency = if on then 0.05 + rng:NextNumber(0, 0.25) else 1
				end
				for _, e in sparkEmitters do
					if rng:NextNumber() < 0.35 + k * 0.4 then
						e:Emit(rng:NextInteger(1, 3))
					end
				end
				task.wait(0.06)
			end
		end)
		if not wait(1.0) then
			rumble = false
			return
		end
		rumble = false
		-- 4.3 s: burst
		shake = 0
		playCrash()
		flash.BackgroundTransparency = 0
		TweenService:Create(flash, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
		for _, c in cracks do
			c:Destroy()
		end
		for _, e in sparkEmitters do
			e.Speed = NumberRange.new(20, 40)
			e:Emit(14)
		end
		for _, b in holeBricks do
			b.Anchored = false
			b.AssemblyLinearVelocity = F:VectorToWorldSpace(Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-4, 14), -rng:NextNumber(35, 65)))
			b.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-12, 12), rng:NextNumber(-12, 12))
		end
		restoreLighting(0.9)
		if not wait(0.25) then return end
		-- 4.55-7.4 s: fly out through the hole and settle on the menu view
		flying = true
		local holeOut = F * CFrame.new(0.4, 7, -5)
		local t1 = TweenService:Create(camera, TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ CFrame = CFrame.lookAt(holeOut.Position, holeOut.Position - F.ZVector * 10) })
		camTween = t1
		t1:Play()
		if not wait(1.3) then return end
		local t2 = TweenService:Create(camera, TweenInfo.new(1.6, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { CFrame = menuCF })
		camTween = t2
		t2:Play()
		if not wait(1.0) then return end
		arrive()
		if not wait(1.5) then return end
		cleanup()
	end)

	local handle = {} :: Handle
	function handle.Skip()
		if skipped or arrived then
			return -- nothing to skip once the menu view is reached
		end
		skipped = true
		if camTween then
			camTween:Cancel()
		end
		restoreLighting(0.01)
		cleanup()
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = menuCF
		arrive()
	end
	return handle
end

return IntroVault
