--!strict
-- CasinoPistolFX (Agent B, 2026-11-16): the visuals of the user's "Casino Pistol" package (its PistolFX + PistolShared:
-- procedural animations and Neon-cube effects, kept as close as possible), rewritten to drive any copy of
-- ReplicatedStorage.Assets.Weapons.CasinoPistol in our weapon system (the package's README: "if the project already has a
-- weapon system, reuse only PistolFX + PistolShared and hook them to your fire / reload events"):
--   * "view": our first-person viewmodel (local, anchored parts): parts are placed every frame around "Body";
--   * "held": another player's pistol (welded by WeaponSystem; Slide / Magazine / Trigger on Motor6Ds "<Part>Joint"):
--     the joints' C0 move locally, and the left hand reaches for the magazine with an IKControl during the reload.
-- Shots: square gold flash of Neon cubes, gold and emerald cubes, a short thin green tracer, a light flash, the green
-- stripes pulse. Reload (timeline 1.8 s, rescaled to the weapon's ReloadTime): the gun tilts, the magazine drops out,
-- swaps and goes back in, a bump, the 777 reels and stripes light up with gold sparks. Slide recoil and trigger on
-- every shot. Idle: the stripes breathe. No gameplay here.
-- Upgrade (user 2026-11-16 "migliora vfx della pistola"; record B-2026-11-16-weapon-sounds-pistol-vfx):
--   * every shot ejects a gold poker chip with an emerald inlay as its casing (out of the right side of the slide);
--   * the flash gets an emerald diagonal cross and glow plate, white-hot side sparks, a brighter light that alternates
--     gold / emerald; the tracer has a hot core and an emerald glow;
--   * a hit shows an emerald star, a light flash and more cubes (only when something was hit);
--   * heat: a long burst heats the stripes (faster, hotter pulse) and the muzzle gives off emerald wisps;
--   * the 777 reels flicker when the pistol comes out; the magazine drips emerald when it drops and sparks gold when it
--     goes in; the confirm throws more coins and, over other players' pistols, a "777" pops up;
--   * FX.SoundHook(rig, marker) lets WeaponController play the reload sounds on the markers (MagOut, MagIn, Confirm).

local Debris = game:GetService("Debris")

local FX = {}

-- ===== the package's PistolShared (voxel space: u along the barrel 0 back .. 40 muzzle, v up, w right) =====
local CENTER = Vector3.new(20, 17.13, 0)
local PTS = {
	TriggerPivot = Vector3.new(19.4, 14.2, 0),
	MagPivot = Vector3.new(6.5, 5.5, 0),
}
local RELOAD_BASE = 1.8
local MARKERS = { MagOut = 0.42, MagIn = 1.36, Confirm = 1.46 }
local VFX = 1 -- the package's VFXIntensity
local RECOIL = 1

local COLORS = {
	Glow = Color3.fromRGB(40, 255, 110),
	GlowDim = Color3.fromRGB(14, 160, 66),
	GlowHot = Color3.fromRGB(190, 255, 205),
	FlashCore = Color3.fromRGB(255, 243, 176),
	Flash = Color3.fromRGB(255, 197, 58),
	Gold = Color3.fromRGB(255, 201, 58),
	Emerald = Color3.fromRGB(61, 255, 122),
	Reels = Color3.fromRGB(251, 237, 201),
	ReelsLit = Color3.fromRGB(255, 214, 110),
	Tracer = Color3.fromRGB(125, 255, 160),
	ChipEdge = Color3.fromRGB(120, 50, 12),
}
FX.Colors = COLORS

local function canon(p: Vector3, V: number): Vector3
	return Vector3.new(p.Z - CENTER.Z, p.Y - CENTER.Y, -(p.X - CENTER.X)) * V
end
local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end
local function seg(t: number, a: number, b: number): number
	return clamp01((t - a) / (b - a))
end
local function eio(x: number): number
	if x < 0.5 then
		return 2 * x * x
	end
	return 1 - ((-2 * x + 2) ^ 2) / 2
end
local function eOut(x: number): number
	return 1 - (1 - x) ^ 3
end
local function eIn(x: number): number
	return x * x * x
end

export type Pose = { tilt: number, md: number, mw: number, mr: number, bump: number, ik: number, magHidden: boolean }
local function reloadPose(T: number): Pose
	local tilt = eio(seg(T, 0, 0.26)) * (1 - eio(seg(T, 1.5, 1.8)))
	local md, mw, mr = 0, 0, 0
	if T >= 0.42 and T < 0.68 then
		md = 15 * eio(seg(T, 0.42, 0.68))
	elseif T >= 0.68 and T < 0.92 then
		local x = eIn(seg(T, 0.68, 0.92))
		md, mw, mr = 15 + 22 * x, -5 * x, 0.5 * x
	elseif T >= 0.92 and T < 1.16 then
		local x = eOut(seg(T, 0.92, 1.16))
		md, mw, mr = 37 - 28 * x, -5 * (1 - x), 0.5 * (1 - x)
	elseif T >= 1.16 and T < 1.36 then
		md = 9 * (1 - eIn(seg(T, 1.16, 1.36)))
	end
	local bump = if T >= 1.36 and T < 1.48 then math.sin(math.pi * seg(T, 1.36, 1.48)) else 0
	local ik = eOut(seg(T, 0.1, 0.4)) * (1 - eIn(seg(T, 1.42, 1.72)))
	return { tilt = tilt, md = md, mw = mw, mr = mr, bump = bump, ik = ik, magHidden = T > 0.86 and T < 0.98 }
end
local function recoverTime(fireRate: number): number
	return math.clamp(60 / fireRate * 0.85 - 0.03, 0.1, 0.19)
end
local function kick(d: number, from: number, recW: number): number
	if d < 0 then
		return 0
	end
	if d < 0.03 then
		return from + (1 - from) * eOut(d / 0.03)
	end
	local x = (d - 0.03) / recW
	if x >= 1 then
		return 0
	end
	return (1 - x) ^ 2.2
end

-- ===== Neon cube pool and world effects (shared by every rig) =====
local folder: Folder? = nil
local function fxFolder(): Folder
	if not folder or not folder.Parent then
		local f = Instance.new("Folder")
		f.Name = "WH_CasinoPistolFX"
		f.Parent = workspace
		folder = f
	end
	return folder :: Folder
end
local pool: { Part } = {}
local function cube(color: Color3, size: Vector3): Part
	local p = table.remove(pool) or Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Shape = Enum.PartType.Block
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.Transparency = 0
	p.Parent = fxFolder()
	return p
end
local function free(p: Part)
	p.Parent = nil
	if #pool < 96 then
		table.insert(pool, p)
	else
		p:Destroy()
	end
end
type Fx = { parts: { Part }, life: number, step: (Fx, number, number) -> (), t0: number, [string]: any }
local fxs: { Fx } = {}
local function addFx(parts: { Part }, life: number, step: (Fx, number, number) -> (), data: { [string]: any }?): Fx
	local e = (data or {}) :: any
	e.parts, e.life, e.step, e.t0 = parts, life, step, os.clock()
	table.insert(fxs, e)
	return e
end
local function emit(pos: Vector3, dir: Vector3, n: number, color: Color3, speed: number, spread: number, size: number, life: number, grav: number)
	for _ = 1, n do
		local s = size * (0.75 + math.random() * 0.5)
		local p = cube(color, Vector3.one * s)
		local v = dir * speed * (0.6 + math.random() * 0.6)
			+ Vector3.new((math.random() - 0.5) * spread, (math.random() - 0.3) * spread, (math.random() - 0.5) * spread)
		local rot = CFrame.Angles(math.random() * 3, math.random() * 3, 0)
		local l = life * (0.7 + math.random() * 0.6)
		addFx({ p }, l, function(e, age, dt)
			e.v = e.v * (1 - 2.5 * dt) - Vector3.new(0, grav * dt, 0)
			e.pos += e.v * dt
			local k = math.min(1, (1 - age / e.life) * 1.6)
			p.Size = Vector3.one * (s * k)
			p.CFrame = CFrame.new(e.pos) * rot
		end, { v = v, pos = pos })
		p.CFrame = CFrame.new(pos) * rot
	end
end
-- a short light flash in the world (hits)
local function flashLight(pos: Vector3, color: Color3, brightness: number, range: number, life: number)
	local att = Instance.new("Attachment")
	att.WorldPosition = pos
	att.Parent = workspace.Terrain
	local l = Instance.new("PointLight")
	l.Color = color
	l.Brightness = brightness
	l.Range = range
	l.Shadows = false
	l.Parent = att
	addFx({}, life, function(_, age)
		l.Brightness = brightness * (1 - age / life)
	end)
	Debris:AddItem(att, life + 0.1)
end

-- once per frame (the world effects of every rig)
function FX.step(dt: number)
	local now = os.clock()
	for i = #fxs, 1, -1 do
		local e = fxs[i]
		local age = now - e.t0
		if age >= e.life then
			for _, p in e.parts do
				free(p)
			end
			table.remove(fxs, i)
		else
			e.step(e, age, dt)
		end
	end
end

-- ===== rigs =====
export type Rig = {
	Model: Model, Mode: string, V: number, B: CFrame, FireRate: number, Char: Model?,
	Body: BasePart?, Rest: { [BasePart]: CFrame }, Joints: { [string]: Motor6D },
	Last: number, KFrom: number, ReloadT0: number?, ReloadTime: number, Marks: { [string]: boolean }, ConfirmT: number,
	Pose: { k: number, sl: number, tp: number, rp: Pose?, d: number }, IK: IKControl?,
	ShotN: number, Heat: number, LastUpdate: number, WispT: number, EquipT: number,
}

-- set by WeaponController: plays the reload sounds on the markers ("MagOut", "MagIn", "Confirm")
FX.SoundHook = nil :: ((rig: Rig, marker: string) -> ())?

local LEADER = { Slide = "Slide", Slide_Reels = "Slide", Magazine = "Magazine", Magazine_Glow = "Magazine", Trigger = "Trigger" }

-- mode "view" (local anchored copy) or "held" (a player's welded pistol; char = that character, for the left-hand IK)
function FX.new(model: Model, mode: string, fireRate: number, char: Model?): Rig
	local vox = model:GetAttribute("VoxelSize")
	local V = (if typeof(vox) == "number" then vox else 0.045) * model:GetScale()
	local body = model:FindFirstChild("Body")
	local now = os.clock()
	local rig: Rig = {
		Model = model, Mode = mode, V = V, B = if model:GetAttribute("Flip") == true then CFrame.Angles(0, math.pi, 0) else CFrame.identity,
		FireRate = fireRate, Char = char, Body = if body and body:IsA("BasePart") then body else nil, Rest = {}, Joints = {},
		Last = -math.huge, KFrom = 0, ReloadT0 = nil, ReloadTime = RELOAD_BASE, Marks = {}, ConfirmT = -math.huge,
		Pose = { k = 0, sl = 0, tp = 0, rp = nil, d = math.huge }, IK = nil,
		ShotN = 0, Heat = 0, LastUpdate = now, WispT = 0, EquipT = now,
	}
	local b = rig.Body
	if b then
		if mode == "view" then
			for name in LEADER do
				local p = model:FindFirstChild(name)
				if p and p:IsA("BasePart") then
					rig.Rest[p] = b.CFrame:ToObjectSpace(p.CFrame)
				end
			end
		else
			for _, n in { "Slide", "Magazine", "Trigger" } do
				local j = b:FindFirstChild(n .. "Joint")
				if j and j:IsA("Motor6D") then
					rig.Joints[n] = j
				end
			end
		end
	end
	local mz = model:FindFirstChild("Muzzle", true)
	local light = mz and mz:FindFirstChild("MuzzleLight")
	if light and light:IsA("PointLight") then
		light.Range = if mode == "view" then 7 else 10
	end
	return rig
end

local function part(rig: Rig, name: string): BasePart?
	local p = rig.Model:FindFirstChild(name)
	return if p and p:IsA("BasePart") then p else nil
end
local function muzzle(rig: Rig): Attachment?
	local m = rig.Model:FindFirstChild("Muzzle", true)
	return if m and m:IsA("Attachment") then m else nil
end
local function toBody(rig: Rig, M: CFrame): CFrame
	return rig.B * M * rig.B:Inverse()
end

local function ensureIK(rig: Rig): IKControl?
	if rig.IK and rig.IK.Parent then
		return rig.IK
	end
	local char = rig.Char
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local mag = part(rig, "Magazine")
	local target = mag and mag:FindFirstChild("MagHand")
	local root = char and char:FindFirstChild("LeftUpperArm")
	local eff = char and char:FindFirstChild("LeftHand")
	if not hum or not target or not root or not eff or not target:IsA("Attachment") then
		return nil
	end
	local ik = Instance.new("IKControl")
	ik.Name = "WH_CasinoPistolIK"
	ik.Type = Enum.IKControlType.Position
	ik.ChainRoot = root
	ik.EndEffector = eff
	ik.Target = target
	ik.Weight = 0
	ik.Parent = hum
	rig.IK = ik
	return ik
end

-- a gold "777" rising over another player's pistol at the confirm
local POP_FONT = Font.fromEnum(Enum.Font.GothamBlack)
local function pop777(at: Vector3)
	local att = Instance.new("Attachment")
	att.WorldPosition = at
	att.Parent = workspace.Terrain
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromScale(1.5, 0.6)
	bb.LightInfluence = 0
	bb.MaxDistance = 90
	bb.Parent = att
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Text = "777"
	t.TextScaled = true
	t.FontFace = POP_FONT
	t.TextColor3 = COLORS.ReelsLit
	t.Parent = bb
	local st = Instance.new("UIStroke")
	st.Color = COLORS.ChipEdge
	st.Thickness = 2
	st.Parent = t
	local life = 0.8
	addFx({}, life, function(_, age)
		local x = age / life
		att.WorldPosition = at + Vector3.new(0, 1.1 * eOut(x), 0)
		local grow = 0.55 + 0.45 * eOut(math.min(1, x * 4))
		bb.Size = UDim2.fromScale(1.5 * grow, 0.6 * grow)
		local fade = math.clamp((x - 0.55) / 0.45, 0, 1)
		t.TextTransparency = fade
		st.Transparency = fade
	end)
	Debris:AddItem(att, life + 0.1)
end

local function onMarker(rig: Rig, name: string)
	local cs = rig.V / 0.045
	if name == "MagOut" then
		-- the magazine drops: an emerald drip from its stripe
		local g = part(rig, "Magazine_Glow")
		if g then
			emit(g.Position, -Vector3.yAxis, 2, COLORS.Emerald, 1.2, 1, 0.05 * cs, 0.35, 4)
		end
	elseif name == "MagIn" then
		-- the fresh magazine clicks in: gold sparks, the stripes cool down
		local g = part(rig, "Magazine")
		if g then
			emit(g.Position, Vector3.yAxis, 3, COLORS.Gold, 1.5, 1.4, 0.05 * cs, 0.3, 3)
		end
		rig.Heat = 0
	elseif name == "Confirm" then
		rig.ConfirmT = os.clock()
		local slide = part(rig, "Slide")
		if slide then
			for _, an in { "PanelL", "PanelR" } do
				local a = slide:FindFirstChild(an)
				if a and a:IsA("Attachment") then
					emit(a.WorldPosition, Vector3.yAxis, math.max(1, math.round(4 * VFX)), COLORS.Gold, 1.6, 1.4, 0.07 * cs, 0.55, -0.4)
					emit(a.WorldPosition, Vector3.yAxis, math.max(1, math.round(2 * VFX)), COLORS.Emerald, 1.3, 1.2, 0.06 * cs, 0.45, -0.4)
				end
			end
			if rig.Mode == "held" then
				pop777(slide.Position + Vector3.new(0, 0.45, 0))
			end
		end
	end
	local hook = FX.SoundHook
	if hook then
		task.spawn(hook, rig, name)
	end
end

-- the casing: a gold poker chip (emerald inlay) flipped out of the right side of the slide
local function ejectChip(rig: Rig)
	local slide = part(rig, "Slide")
	local body = rig.Body
	local a = slide and slide:FindFirstChild("PanelR")
	if not body or not a or not a:IsA("Attachment") then
		return
	end
	local cs = rig.V / 0.045
	local cf = a.WorldCFrame
	local side = cf.RightVector
	if (cf.Position - body.Position):Dot(side) < 0 then
		side = -side
	end
	local view = rig.Mode == "view"
	local k0 = if view then 0.8 else 1
	local chipSize = Vector3.new(0.15, 0.035, 0.15) * cs * k0
	local inlaySize = Vector3.new(0.085, 0.045, 0.085) * cs * k0
	local chip = cube(COLORS.Gold, chipSize)
	chip.Material = Enum.Material.SmoothPlastic
	local inlay = cube(COLORS.Emerald, inlaySize)
	local push = if view then 0.7 else 1
	local v = (side * (4 + math.random() * 1.5) * push + cf.UpVector * (5 + math.random() * 1.5) - cf.LookVector * 0.8
		+ Vector3.new(math.random() - 0.5, 0, math.random() - 0.5)) * cs
	local tumble = CFrame.Angles(math.random() * 6, math.random() * 6, 0)
	local spin = 16 + math.random() * 10
	local life = 0.75
	local g = 38 * cs
	addFx({ chip, inlay }, life, function(e, age, dt)
		e.v -= Vector3.new(0, g * dt, 0)
		e.pos += e.v * dt
		local k = if age > life - 0.15 then math.max(0, (life - age) / 0.15) else 1
		local c = CFrame.new(e.pos) * tumble * CFrame.Angles(age * spin, 0, age * spin * 0.6)
		chip.CFrame = c
		inlay.CFrame = c
		chip.Size = chipSize * k
		inlay.Size = inlaySize * k
	end, { v = v, pos = cf.Position })
	chip.CFrame = cf
	inlay.CFrame = cf
end

-- an emerald star on the hit surface
local function hitStar(at: Vector3, n: Vector3)
	local base = CFrame.lookAt(at + n * 0.05, at + n * 1.05) * CFrame.Angles(0, 0, math.random() * math.pi)
	local a = cube(COLORS.Emerald, Vector3.new(0.9, 0.1, 0.02))
	local b = cube(COLORS.Emerald, Vector3.new(0.1, 0.9, 0.02))
	local c = cube(COLORS.GlowHot, Vector3.new(0.22, 0.22, 0.03))
	local life = 0.15
	local function place(age: number)
		local x = age / life
		local s = 0.5 + 0.9 * eOut(x)
		local thin = 1 - x * 0.6
		a.Size = Vector3.new(0.9 * s, 0.1 * thin, 0.02)
		b.Size = Vector3.new(0.1 * thin, 0.9 * s, 0.02)
		c.Size = Vector3.new(0.22, 0.22, 0.03) * math.max(0.05, 1.2 - x)
		a.CFrame = base
		b.CFrame = base
		c.CFrame = base * CFrame.Angles(0, 0, math.pi / 4)
		a.Transparency = 0.1 + 0.9 * x
		b.Transparency = a.Transparency
		c.Transparency = x
	end
	place(0)
	addFx({ a, b, c }, life, function(_, age)
		place(age)
	end)
	flashLight(at + n * 0.4, COLORS.Emerald, 3, 8, 0.12)
end

-- a shot: hitPos = where it ends (the tracer goes there); hit = it struck something (normal: that surface)
function FX.shot(rig: Rig, hitPos: Vector3?, own: boolean, hit: boolean?, normal: Vector3?)
	local now = os.clock()
	rig.KFrom = kick(now - rig.Last, rig.KFrom, recoverTime(rig.FireRate))
	rig.Last = now
	rig.ShotN += 1
	rig.Heat = math.min(1, rig.Heat + 0.09)
	local m = muzzle(rig)
	if not m then
		return
	end
	local V = rig.V
	local cs = V / 0.045 -- cube sizes follow the model's size (half in the viewmodel)
	local sc = (0.6 + 0.4 * VFX) * (1 + 0.25 * rig.Heat) -- a hot burst flashes bigger
		* (if rig.Mode == "view" then 1.5 else 1) -- the half-size viewmodel: reads at first person
	local roll = CFrame.Angles(0, 0, math.random(0, 3) * math.pi / 8)
	local diag = roll * CFrame.Angles(0, 0, math.pi / 4)
	-- { colour, size in voxels, offset from the muzzle, base transparency }
	local defs: { { any } } = {
		{ COLORS.FlashCore, Vector3.new(3.6, 3.6, 3.2), CFrame.new(0, 0, -1.6 * V), 0 },
		{ COLORS.Flash, Vector3.new(1.4, 9.2, 1.4), CFrame.new(0, 0, -1.4 * V) * roll, 0.05 },
		{ COLORS.Flash, Vector3.new(9.2, 1.4, 1.4), CFrame.new(0, 0, -1.4 * V) * roll, 0.05 },
		{ COLORS.Emerald, Vector3.new(1.1, 6.6, 1.1), CFrame.new(0, 0, -1.2 * V) * diag, 0.2 },
		{ COLORS.Emerald, Vector3.new(6.6, 1.1, 1.1), CFrame.new(0, 0, -1.2 * V) * diag, 0.2 },
		{ COLORS.Flash, Vector3.new(1.6, 1.6, 5), CFrame.new(0, 0, -5.2 * V), 0.05 },
		{ COLORS.Emerald, Vector3.new(5.4, 5.4, 0.8), CFrame.new(0, 0, -2.2 * V) * diag, 0.55 },
	}
	local parts = {}
	for i, d in defs do
		parts[i] = cube(d[1] :: Color3, (d[2] :: Vector3) * V * sc)
	end
	local life = 0.06 * math.max(0.4, VFX)
	local function place(age: number)
		if not m.Parent then
			return
		end
		local cf, x = m.WorldCFrame, age / life
		for i, d in defs do
			local p = parts[i]
			local t0 = d[4] :: number
			p.Size = (d[2] :: Vector3) * V * sc * (1.15 - 0.5 * x)
			p.CFrame = cf * (d[3] :: CFrame)
			p.Transparency = if i == 1 then x * 0.6 else t0 + x * (1 - t0) * 0.8
		end
	end
	place(0)
	addFx(parts, life, function(_, age)
		place(age)
	end)
	local light = m:FindFirstChild("MuzzleLight")
	if light and light:IsA("PointLight") then
		light.Color = if rig.ShotN % 2 == 0 then COLORS.Flash else COLORS.Emerald:Lerp(COLORS.Flash, 0.35)
	end
	local cf = m.WorldCFrame
	local n = math.max(1, math.round(3 * VFX) - (if own then 0 else 1))
	emit(cf.Position, cf.LookVector, n, COLORS.Gold, 4, 2, 0.09 * cs, 0.32, 3)
	emit(cf.Position, cf.LookVector, n, COLORS.Emerald, 3.5, 2, 0.08 * cs, 0.28, 3)
	emit(cf.Position, cf.LookVector, 2, COLORS.GlowHot, 7, 6, 0.035 * cs, 0.12, 0) -- white-hot side sparks
	ejectChip(rig)
	if hitPos then
		local from = cf.Position
		local dist = (hitPos - from).Magnitude
		if dist > 0.5 then
			local dir = (hitPos - from).Unit
			-- tracer: a hot core inside an emerald glow
			local core = cube(COLORS.GlowHot, Vector3.new(0.035, 0.035, 0.1))
			local glow = cube(COLORS.Tracer, Vector3.new(0.12, 0.12, 0.1))
			local tl = math.clamp(dist / 380, 0.05, 0.14)
			addFx({ core, glow }, tl, function(_, age)
				local f = age / tl
				local head = from + dir * (dist * math.min(1, f * 1.15))
				local len = math.min(4, (head - from).Magnitude)
				local c = CFrame.lookAt(head - dir * len / 2, head)
				core.Size = Vector3.new(0.035, 0.035, math.max(0.05, len))
				core.CFrame = c
				core.Transparency = 0.05 + 0.9 * f
				glow.Size = Vector3.new(0.12, 0.12, math.max(0.05, len * 0.8))
				glow.CFrame = c
				glow.Transparency = 0.6 + 0.4 * f
			end)
			if hit ~= false then
				-- the hit: an emerald star and light, gold and emerald cubes off the surface
				local nrm = if normal and normal.Magnitude > 0.1 then normal.Unit else -dir
				if hit then
					hitStar(hitPos, nrm)
				end
				emit(hitPos, nrm, 4, COLORS.Gold, 3.2, 2.5, 0.08, 0.32, 6)
				emit(hitPos, nrm, 3, COLORS.Emerald, 3, 2.5, 0.07, 0.3, 6)
			end
		end
	end
end

function FX.reload(rig: Rig, reloadTime: number)
	rig.ReloadT0 = os.clock()
	rig.ReloadTime = math.max(0.3, reloadTime)
	table.clear(rig.Marks)
	if rig.Mode == "held" then
		ensureIK(rig)
	end
end

local function setMagHidden(rig: Rig, hidden: boolean)
	for _, n in { "Magazine", "Magazine_Glow" } do
		local p = part(rig, n)
		if p then
			if rig.Mode == "view" then
				p.Transparency = if hidden then 1 else 0
			else
				p.LocalTransparencyModifier = if hidden then 1 else 0
			end
		end
	end
end

local function endReload(rig: Rig)
	rig.ReloadT0 = nil
	table.clear(rig.Marks)
	setMagHidden(rig, false)
	if rig.IK then
		rig.IK.Weight = 0
	end
end
FX.cancel = endReload

-- the timeline for this frame (call before placing the model: it gives the whole-weapon pose); fires the markers
function FX.update(rig: Rig, now: number)
	local d = now - rig.Last
	local pose = rig.Pose
	pose.d = d
	pose.k = kick(d, rig.KFrom, recoverTime(rig.FireRate)) * RECOIL
	pose.sl = if d < 0.025 then d / 0.025 else math.clamp(1 - (d - 0.025) / 0.09, 0, 1) ^ 2
	pose.tp = if d < 0.03 then d / 0.03 else math.clamp(1 - (d - 0.03) / 0.08, 0, 1)
	pose.rp = nil
	-- heat: cools slowly during a burst, fast once the trigger is let go
	local du = now - rig.LastUpdate
	rig.LastUpdate = now
	if du > 0 and du < 0.5 then
		rig.Heat = math.max(0, rig.Heat - du * (if d < 0.25 then 0.15 else 0.7))
	end
	if rig.ReloadT0 then
		local T = (now - rig.ReloadT0) * (RELOAD_BASE / rig.ReloadTime)
		if T >= RELOAD_BASE then
			endReload(rig)
		else
			pose.rp = reloadPose(T)
			for name, t in MARKERS do
				if T >= t and not rig.Marks[name] then
					rig.Marks[name] = true
					onMarker(rig, name)
				end
			end
		end
	end
	return pose
end

-- places the moving parts (view: the anchored parts around Body; held: the joints' C0), the stripes, reels and light
function FX.apply(rig: Rig, now: number)
	local pose = rig.Pose
	local V = rig.V
	local body = rig.Body
	if not body then
		return
	end
	local slideM = toBody(rig, CFrame.new(0, 0, pose.sl * 1.6 * V))
	local tpv = canon(PTS.TriggerPivot, V)
	local trigM = toBody(rig, CFrame.new(tpv) * CFrame.Angles(-0.32 * pose.tp, 0, 0) * CFrame.new(-tpv))
	local magM = CFrame.identity
	local rp = pose.rp
	if rp then
		local pm = canon(PTS.MagPivot, V)
		magM = toBody(rig, CFrame.new(rp.mw * V, -rp.md * V, 0) * CFrame.new(pm) * CFrame.Angles(rp.mr, 0, 0) * CFrame.new(-pm))
		setMagHidden(rig, rp.magHidden)
	end
	local motion = { Slide = slideM, Magazine = magM, Trigger = trigM }
	if rig.Mode == "view" then
		local bcf = body.CFrame
		for p, rest in rig.Rest do
			p.CFrame = bcf * motion[LEADER[p.Name]] * rest
		end
	else
		for name, j in rig.Joints do
			if j.Parent then
				local rest = j:GetAttribute("RestC0")
				j.C0 = motion[name] * (if typeof(rest) == "CFrame" then rest else j.C0)
			end
		end
		if rig.IK then
			rig.IK.Weight = if rp then rp.ik else 0
		end
	end
	-- light, green stripes (heat), 777 confirm / equip flicker, emerald wisps from a hot muzzle
	local m = muzzle(rig)
	local light = m and m:FindFirstChild("MuzzleLight")
	if light and light:IsA("PointLight") then
		light.Brightness = if pose.d < 0.07 then (1 - pose.d / 0.07) * 5 * VFX else 0
	end
	local heat = rig.Heat
	local cf = now - rig.ConfirmT
	local cv = if cf >= 0 and cf < 0.4 then math.sin(math.pi * cf / 0.4) * math.min(1, VFX) else 0
	local ef = now - rig.EquipT
	if ef >= 0 and ef < 0.6 then
		-- the reels flicker like a slot spinning up as the pistol comes out
		local blink = if math.floor(ef / 0.1) % 2 == 0 then 1 else 0.25
		cv = math.max(cv, blink * (1 - ef / 0.6))
	end
	local shotGlow = if pose.d < 0.12 then (1 - pose.d / 0.12) * math.min(1, VFX) else 0
	local pulse = 0.55 + 0.2 * math.sin(now * (2.4 + 9 * heat))
	local glowCol = COLORS.GlowDim:Lerp(COLORS.Glow, pulse):Lerp(COLORS.GlowHot, math.max(shotGlow, cv, heat * 0.75) * 0.8)
	for _, n in { "Handle_Glow", "Magazine_Glow" } do
		local g = part(rig, n)
		if g then
			g.Color = glowCol
		end
	end
	local reels = part(rig, "Slide_Reels")
	if reels then
		if cv > 0.02 then
			reels.Material = Enum.Material.Neon
			reels.Color = COLORS.Reels:Lerp(COLORS.ReelsLit, cv)
		elseif reels.Material ~= Enum.Material.SmoothPlastic then
			reels.Material = Enum.Material.SmoothPlastic
			reels.Color = COLORS.Reels
		end
	end
	if m and heat > 0.35 and now - rig.WispT > 0.2 - 0.12 * heat then
		rig.WispT = now
		local cs = V / 0.045
		emit(m.WorldPosition, Vector3.yAxis, 1, COLORS.Emerald, 0.8, 0.6, 0.05 * cs, 0.5, -2.5 * cs)
	end
end

-- back to rest (joints, IK); the model itself is not destroyed here
function FX.destroy(rig: Rig)
	endReload(rig)
	for _, j in rig.Joints do
		local rest = j:GetAttribute("RestC0")
		if j.Parent and typeof(rest) == "CFrame" then
			j.C0 = rest
		end
	end
	if rig.IK then
		rig.IK:Destroy()
		rig.IK = nil
	end
end

return FX
