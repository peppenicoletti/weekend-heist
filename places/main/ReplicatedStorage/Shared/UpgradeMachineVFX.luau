--!strict
-- UpgradeMachineVFX (Agent B): client-side effects for the upgrade machine, timed on its baked clips
-- (UpgradeMachineAnim; times measured from the GLB keys):
--   LeverPull / Upgrade 0.25 s  lever reaches the bottom      -> gold spark + glow pop at the lever ball
--   Upgrade 0.40 - 1.75 s       reels spin                    -> sparkles out of the reel window
--   Upgrade 0.90 s              cabinet lands from its hop    -> gold ground ring + dust
--   Upgrade 1.80 s              reels stop                    -> celebration: flash + light, star burst, confetti,
--                                                                upward streaks, bulbs flash; sparkles drift down after
--   always                       marquee bulbs chase (colour only; the animator never writes Color)
-- 2026-11-15 (user: old machine back at the new size, better VFX): the landing ring is a Neon disc (the ring texture
--   137677529656346 no longer loads); at the reels' stop also a pillar of light, glowing arrows (copies of the panel
--   arrow) flying up, a fountain of coins and two shockwaves; idle sparkles and a warm glow round the sign; Hello()
--   for the animator's greeting when the player walks up. Sizes follow the machine's AnimScale.
-- Every effect uses ParticleEmitter:Emit (nothing stays enabled). Counts scale down on touch devices; nothing plays
-- beyond CULL studs. Textures: LihFolk Asset Pack VFX + one generated ring (white/greyscale, tinted here);
-- sources in WeekendHeist/assets/vfx/.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local TEX = {
	glow = "rbxassetid://117106084018461",
	star = "rbxassetid://90562973031570",
	square = "rbxassetid://127377686150194",
	streak = "rbxassetid://122941700814757",
}

local GOLD = Color3.fromRGB(255, 196, 64)
local GOLD_DEEP = Color3.fromRGB(255, 140, 20)
local WHITE = Color3.fromRGB(255, 250, 230)
local RED = Color3.fromRGB(230, 40, 50)
local BLUE = Color3.fromRGB(60, 130, 255)
local DUST = Color3.fromRGB(235, 220, 190)

local CULL = 200
local QUALITY = if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then 0.6 else 1

local function seq(...: number): NumberSequence
	local v = { ... }
	local kp = {}
	for i = 1, #v, 2 do
		table.insert(kp, NumberSequenceKeypoint.new(v[i], v[i + 1]))
	end
	return NumberSequence.new(kp)
end

local function cseq(a: Color3, b: Color3): ColorSequence
	return ColorSequence.new(a, b)
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Enabled = true
	e.LightInfluence = 0
	e.LockedToPart = false
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function emit(e: ParticleEmitter, n: number)
	-- the player's "Reduce effects" setting (MainMenu / MenuSettings) cuts every burst to 40 %
	local reduce = Players.LocalPlayer and Players.LocalPlayer:GetAttribute("ReduceEffects") == true
	local count = math.max(1, math.floor(n * QUALITY * (if reduce then 0.4 else 1) + 0.5))
	e:Emit(count)
end

export type Controller = {
	Play: (clipName: string) -> (),
	Hello: () -> (),
	Destroy: () -> (),
}

local UpgradeMachineVFX = {}

-- model: Workspace.Casino.UpgradeKiosk (Body = PrimaryPart with Attachment AnimOrigin, attribute AnimScale, Visual/...)
function UpgradeMachineVFX.new(model: Model): Controller?
	local body = model.PrimaryPart
	local origin = body and body:FindFirstChild("AnimOrigin")
	local k = model:GetAttribute("AnimScale")
	local visual = model:FindFirstChild("Visual")
	if not (body and origin and origin:IsA("Attachment") and typeof(k) == "number" and visual) then
		return nil
	end
	local scale = k :: number

	-- an Attachment in Body at a glTF point (metres, front = +Z), so the effects follow the machine's placement
	local function anchorAt(name: string, x: number, y: number, z: number): Attachment
		local a = Instance.new("Attachment")
		a.Name = "VFX_" .. name
		local world = (origin :: Attachment).WorldCFrame * CFrame.new(x * scale, y * scale, z * scale)
		a.CFrame = (body :: BasePart).CFrame:ToObjectSpace(world)
		a.Parent = body
		return a
	end
	local created: { Instance } = {}
	local function track<T>(i: T): T
		table.insert(created, i :: any)
		return i
	end

	-- lever: attached to the moving lever ball so the spark sits where the lever bottoms out
	local leverBall = visual:FindFirstChild("lever_ball", true)
	local leverAtt = track(Instance.new("Attachment"))
	leverAtt.Name = "VFX_Lever"
	leverAtt.Parent = if leverBall then leverBall else body
	local leverSpark = emitter(leverAtt, {
		Texture = TEX.star, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 2,
		Size = seq(0, 0.7, 1, 0), Lifetime = NumberRange.new(0.25, 0.45), Speed = NumberRange.new(7, 12),
		SpreadAngle = Vector2.new(180, 180), Drag = 7, Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-200, 200), ZOffset = 0.5,
	})
	local leverGlow = emitter(leverAtt, {
		Texture = TEX.glow, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 2,
		Size = seq(0, 1.2, 0.3, 2.6, 1, 0), Transparency = seq(0, 0.2, 1, 1), Lifetime = NumberRange.new(0.18),
		Speed = NumberRange.new(0), ZOffset = 0.4,
	})

	-- reel window (glTF reels at y 1.48, front of the window ~ z 0.45)
	local reelAtt = track(anchorAt("Reels", 0, 1.48, 0.5))
	local reelSparkle = emitter(reelAtt, {
		Texture = TEX.star, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 1.5,
		Size = seq(0, 0.45, 1, 0), Lifetime = NumberRange.new(0.35, 0.65), Speed = NumberRange.new(3, 6),
		EmissionDirection = Enum.NormalId.Back, SpreadAngle = Vector2.new(55, 30), Drag = 3, -- Back = +Z = machine front
		Acceleration = Vector3.new(0, 4, 0), Rotation = NumberRange.new(0, 360), ZOffset = 0.3,
	})
	local reelStreak = emitter(reelAtt, {
		Texture = TEX.streak, Color = cseq(WHITE, BLUE), LightEmission = 1, Brightness = 1.2,
		Orientation = Enum.ParticleOrientation.VelocityParallel, Size = seq(0, 0.35, 1, 0.1),
		Squash = seq(0, 1.5, 1, 1.5), Lifetime = NumberRange.new(0.35, 0.5), Speed = NumberRange.new(16, 22),
		EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(18, 18), Drag = 2, ZOffset = 0.3,
	})

	-- floor (landing)
	local floorAtt = track(anchorAt("Floor", 0, 0.03, 0))
	local dust = emitter(floorAtt, {
		Texture = TEX.glow, Color = cseq(DUST, DUST), LightEmission = 0, Brightness = 1,
		Size = seq(0, 1.4, 1, 3.2), Transparency = seq(0, 0.35, 1, 1), Lifetime = NumberRange.new(0.5, 0.8),
		Speed = NumberRange.new(5, 8), EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(85, 85),
		Drag = 6, Acceleration = Vector3.new(0, -2, 0), Rotation = NumberRange.new(0, 360),
	})

	-- top of the machine (UPGRADE sign / crown)
	local topAtt = track(anchorAt("Top", 0, 2.75, 0.3))
	local flash = emitter(topAtt, {
		Texture = TEX.glow, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 3,
		Size = seq(0, 3, 0.25, 7, 1, 0), Transparency = seq(0, 0, 1, 1), Lifetime = NumberRange.new(0.2),
		Speed = NumberRange.new(0), ZOffset = 1,
	})
	local starBurst = emitter(topAtt, {
		Texture = TEX.star, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 2,
		Size = seq(0, 1.15, 0.7, 0.85, 1, 0), Lifetime = NumberRange.new(0.6, 1.1), Speed = NumberRange.new(14, 22),
		EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(70, 70), Drag = 3,
		Acceleration = Vector3.new(0, -12, 0), Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-180, 180), ZOffset = 0.5,
	})
	local function confetti(color: Color3): ParticleEmitter
		return emitter(topAtt, {
			Texture = TEX.square, Color = cseq(color, color), LightEmission = 0.2, Brightness = 1.2,
			Size = seq(0, 0.45, 1, 0.38), Transparency = seq(0, 0, 0.8, 0, 1, 1), Lifetime = NumberRange.new(1.6, 2.2),
			Speed = NumberRange.new(12, 18), EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(45, 45),
			Drag = 1.6, Acceleration = Vector3.new(0, -14, 0), Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-320, 320), Squash = seq(0, -0.4, 0.5, 0.6, 1, -0.4),
		})
	end
	local confettiRed, confettiGold, confettiBlue = confetti(RED), confetti(GOLD), confetti(BLUE)
	local drift = emitter(topAtt, {
		Texture = TEX.star, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 1.2,
		Size = seq(0, 0, 0.2, 0.35, 1, 0), Lifetime = NumberRange.new(0.8, 1.2), Speed = NumberRange.new(2, 4),
		EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(80, 80), Acceleration = Vector3.new(0, -3, 0),
		Drag = 1, Rotation = NumberRange.new(0, 360),
	})
	local light = Instance.new("PointLight")
	light.Color = GOLD
	light.Range = 12
	light.Brightness = 0
	light.Shadows = false
	light.Parent = topAtt

	-- 2026-11-15 additions ---------------------------------------------------------------------------
	local size = scale / 2.5830258302583 -- x the machine's original size
	local floorY = (origin :: Attachment).WorldPosition.Y

	-- idle: a warm glow on the sign and a few sparkles drifting round it
	local signGlow = Instance.new("PointLight")
	signGlow.Color = Color3.fromRGB(255, 205, 120)
	signGlow.Range = 10 * size
	signGlow.Brightness = 0.7
	signGlow.Shadows = false
	signGlow.Parent = topAtt
	local idleSparkle = emitter(topAtt, {
		Texture = TEX.star, Color = cseq(WHITE, GOLD), LightEmission = 1, Brightness = 1.2,
		Size = seq(0, 0, 0.3, 0.3 * size, 1, 0), Lifetime = NumberRange.new(1.2, 2), Speed = NumberRange.new(0.6, 1.6),
		SpreadAngle = Vector2.new(180, 180), Acceleration = Vector3.new(0, 0.6, 0), Rotation = NumberRange.new(0, 360),
	})
	idleSparkle.Rate = 3 * QUALITY
	idleSparkle.Enabled = true

	local function neon(name: string, sizeV: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Material = Enum.Material.Neon
		p.Size = sizeV
		p.CFrame = cf
		p.Color = color
		p.Transparency = transparency
		if shape then
			p.Shape = shape
		end
		p.Parent = workspace
		return p
	end

	-- a flat disc on the floor that grows and fades (the landing ring and the shockwaves)
	local function partRing(color: Color3, diameter: number, duration: number)
		local at = floorAtt.WorldPosition
		local p = neon("UpgradeRing", Vector3.new(0.08, 1, 1), CFrame.new(at.X, floorY + 0.06, at.Z) * CFrame.Angles(0, 0, math.rad(90)), color, 0.2, Enum.PartType.Cylinder)
		local t = TweenService:Create(p, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.08, diameter, diameter), Transparency = 1 })
		t.Completed:Once(function()
			p:Destroy()
		end)
		t:Play()
	end

	-- a pillar of light from the top of the machine upwards
	local function pillar()
		local base = topAtt.WorldPosition
		local h = 15
		local cf = CFrame.new(base + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
		local glow = neon("UpgradePillarGlow", Vector3.new(h, 0.4, 0.4), cf, GOLD, 0.55, Enum.PartType.Cylinder)
		local core = neon("UpgradePillarCore", Vector3.new(h, 0.2, 0.2), cf, WHITE, 0.05, Enum.PartType.Cylinder)
		TweenService:Create(glow, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(h, 3.4 * size, 3.4 * size) }):Play()
		TweenService:Create(core, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(h, 1.3 * size, 1.3 * size) }):Play()
		task.delay(0.22, function()
			TweenService:Create(glow, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(h, 4.6 * size, 4.6 * size), Transparency = 1 }):Play()
			TweenService:Create(core, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(h, 0.1, 0.1), Transparency = 1 }):Play()
		end)
		task.delay(1.3, function()
			glow:Destroy()
			core:Destroy()
		end)
	end

	-- glowing copies of the panel's arrow fly up from the sign, wobbling, and fade
	local arrowSrc = visual:FindFirstChild("panel_arrow", true)
	local function flyArrows()
		if not (arrowSrc and arrowSrc:IsA("BasePart")) then
			return
		end
		local frame = (origin :: Attachment).WorldCFrame
		local list = {}
		local n = math.max(3, math.floor(7 * QUALITY + 0.5))
		for i = 1, n do
			local a = arrowSrc:Clone()
			a:ClearAllChildren()
			a.Name = "UpgradeArrow"
			a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch, a.CastShadow = true, false, false, false, false
			a.Material = Enum.Material.Neon
			a.Color = if i % 2 == 0 then GOLD else Color3.fromRGB(120, 255, 150)
			a.Transparency = 0
			a.Size = arrowSrc.Size * (0.6 + math.random() * 0.35)
			local x = ((i - 0.5) / n - 0.5) * 1.6 -- glTF units across the machine
			local from = frame * CFrame.new(x * scale, 2.75 * scale, 0.45 * scale)
			a.CFrame = CFrame.new(from.Position) * arrowSrc.CFrame.Rotation
			a.Parent = workspace
			table.insert(list, { Part = a, From = a.CFrame, Speed = (9 + math.random() * 5) * size, Delay = (i % 3) * 0.07, Wob = math.random() * 6 })
		end
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - t0
			for _, it in list do
				local tt = math.max(0, t - it.Delay)
				local y = it.Speed * tt - 2.2 * tt * tt
				it.Part.CFrame = it.From + Vector3.new(math.sin(tt * 7 + it.Wob) * 0.18 * size, y, 0)
				it.Part.Transparency = math.clamp((tt - 0.75) / 0.5, 0, 1)
			end
			if t > 1.45 then
				conn:Disconnect()
				for _, it in list do
					it.Part:Destroy()
				end
			end
		end)
	end

	-- a fountain of gold coins out of the top, falling and bouncing on the floor
	local function coinFountain()
		local from = topAtt.WorldPosition
		local coins = {}
		for i = 1, math.max(6, math.floor(16 * QUALITY + 0.5)) do
			local c = neon("UpgradeCoin", Vector3.new(0.12, 0.62, 0.62) * size, CFrame.new(from), if i % 3 == 0 then WHITE else GOLD, 0, Enum.PartType.Cylinder)
			c.Material = Enum.Material.SmoothPlastic
			local a = math.random() * math.pi * 2
			local dir = Vector3.new(math.cos(a) * 0.55, 1, math.sin(a) * 0.55).Unit
			table.insert(coins, { Part = c, Vel = dir * (12 + math.random() * 7) * size, Spin = Vector3.new(math.random() * 20 - 10, math.random() * 20 - 10, math.random() * 20 - 10), Rot = CFrame.new() })
		end
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.RenderStepped:Connect(function(dt)
			local t = os.clock() - t0
			for _, c in coins do
				c.Vel += Vector3.new(0, -40 * dt, 0)
				c.Rot *= CFrame.Angles(c.Spin.X * dt, c.Spin.Y * dt, c.Spin.Z * dt)
				local pos = c.Part.Position + c.Vel * dt
				if pos.Y < floorY + 0.3 then
					pos = Vector3.new(pos.X, floorY + 0.3, pos.Z)
					c.Vel = Vector3.new(c.Vel.X * 0.55, math.abs(c.Vel.Y) * 0.35, c.Vel.Z * 0.55)
				end
				c.Part.CFrame = CFrame.new(pos) * c.Rot
				c.Part.Transparency = math.clamp((t - 1.5) / 0.5, 0, 1)
			end
			if t > 2 then
				conn:Disconnect()
				for _, c in coins do
					c.Part:Destroy()
				end
			end
		end)
	end

	-- bulbs ------------------------------------------------------------------------------------------
	type Bulb = { Part: BasePart, On: Color3, Dim: Color3 }
	local bulbsA: { Bulb } = {}
	local bulbsB: { Bulb } = {}
	for _, name in { "marquee_bulbs_a", "sign_side_bulbs" } do
		local p = visual:FindFirstChild(name, true)
		if p and p:IsA("BasePart") then
			table.insert(bulbsA, { Part = p, On = p.Color, Dim = p.Color:Lerp(Color3.fromRGB(120, 60, 10), 0.55) })
		end
	end
	local pb = visual:FindFirstChild("marquee_bulbs_b", true)
	if pb and pb:IsA("BasePart") then
		table.insert(bulbsB, { Part = pb, On = pb.Color, Dim = pb.Color:Lerp(Color3.fromRGB(120, 60, 10), 0.55) })
	end
	local partyUntil = 0
	local alive = true
	task.spawn(function()
		local phase = false
		while alive do
			local party = os.clock() < partyUntil
			phase = not phase
			for _, b in bulbsA do
				b.Part.Color = if party then (if phase then WHITE else GOLD) elseif phase then b.On else b.Dim
			end
			for _, b in bulbsB do
				b.Part.Color = if party then (if phase then GOLD else WHITE) elseif phase then b.Dim else b.On
			end
			task.wait(if party then 0.08 else 0.45)
		end
		for _, b in bulbsA do
			b.Part.Color = b.On
		end
		for _, b in bulbsB do
			b.Part.Color = b.On
		end
	end)

	-- timeline --------------------------------------------------------------------------------------
	local generation = 0
	local function near(): boolean
		local cam = workspace.CurrentCamera
		return cam ~= nil and ((body :: BasePart).Position - cam.CFrame.Position).Magnitude <= CULL
	end
	local function at(t: number, gen: number, fn: () -> ())
		task.delay(t, function()
			if alive and gen == generation and near() then
				fn()
			end
		end)
	end
	local function leverHit()
		emit(leverSpark, 12)
		emit(leverGlow, 1)
	end

	local self = {} :: Controller
	function self.Play(clipName: string)
		generation += 1
		local gen = generation
		if clipName == "LeverPull" then
			at(0.25, gen, leverHit)
		elseif clipName == "Upgrade" then
			at(0.25, gen, leverHit)
			for i = 0, 16 do -- reels spinning
				at(0.4 + i * 0.08, gen, function()
					emit(reelSparkle, 2)
				end)
			end
			at(0.9, gen, function() -- landing
				partRing(GOLD, 11 * size, 0.55)
				emit(dust, 12)
			end)
			at(1.8, gen, function() -- reels stop: celebration
				emit(flash, 1)
				emit(starBurst, 26)
				emit(reelStreak, 8)
				emit(confettiRed, 12)
				emit(confettiGold, 12)
				emit(confettiBlue, 12)
				partyUntil = os.clock() + 1.2
				pillar()
				flyArrows()
				coinFountain()
				partRing(GOLD, 20 * size, 0.6)
				partRing(WHITE, 13 * size, 0.42)
				light.Brightness = 3
				TweenService:Create(light, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
			end)
			for i = 0, 9 do -- sparkles drifting after the burst
				at(2.0 + i * 0.1, gen, function()
					emit(drift, 1)
				end)
			end
		end
	end
	-- the animator's greeting when this player walks up: a sprinkle of sparkles and a glow pulse
	function self.Hello()
		if not near() then
			return
		end
		emit(drift, 8)
		emit(reelSparkle, 6)
		signGlow.Brightness = 2.2
		TweenService:Create(signGlow, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0.7 }):Play()
	end
	function self.Destroy()
		alive = false
		generation += 1
		for _, i in created do
			i:Destroy()
		end
	end
	return self
end

return UpgradeMachineVFX
