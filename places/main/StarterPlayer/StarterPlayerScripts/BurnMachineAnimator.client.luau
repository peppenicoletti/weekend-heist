--!strict
-- BurnMachineAnimator (Agent B): plays the burn machine's baked animations on every client.
-- State comes from server attributes on each machine Model under Workspace.Casino.BurnMachines:
--   Burning (bool, MachineSystem)            -> loop "BurningLoop", otherwise loop "Idle"
--   BatchesCompleted (number, MachineSystem) -> one-shot "Complete" (batch paid out) or, when that batch
--                                               emptied the machine, one-shot "Jackpot"
-- Clip changes crossfade over CROSSFADE seconds so nothing pops. Far machines update less often (LOD).
-- Out of the camera's view (Agent A, 2026-11-13, performance audit) the clips, crossfades, one-shots and lights run
-- exactly as before, only the parts are not placed; the first frame back in view places the current pose. The view test
-- uses a sphere of VIEW_RADIUS studs, wider than the machine, so its shadows from the furnace glow never freeze on screen.
--
-- v2 (user 2026-11-13; Lv 6 since the user's fix the same day): when THIS player reaches HOT MACHINES Lv 6 (LoopState attribute Up_BurnSpeed >= STAGES[2].Level), the
--   machine evolves for this client only (HOT MACHINES is a personal upgrade). A client copy of
--   ReplicatedStorage.Assets.BurnMachineV2 (the user's new model; clips Idle / Burning / Jackpot in
--   Shared.BurnMachineV2.Data) stands on v1's AnimOrigin; v1 is hidden locally (LocalTransparencyModifier) and no longer
--   animated. Burning loops while the machine burns, sped up to fit the estimated burn time (the user's notes: 10 s
--   clip, AdjustSpeed(10 / duration)); Jackpot plays when a batch empties the machine, then Idle. VFX the GLB can't
--   carry (user's list): embers + smoke + fire light while burning, coins + stars at the jackpot.
--   Evolution (user's choices): right after the Upgrade window closes the camera flies to the machine (~4 s): the old
--   machine charges up (gold glow, sparks, rising sound, shake), a white-gold flash with a shockwave, flying coins and
--   rays, the new one pops out and plays Jackpot, then the camera comes back. Player attribute InCutscene is true
--   meanwhile (the tool viewmodel hides).
--   v1's FX on v2 (user 2026-11-13: "use the first machine's VFX, those rings, put them on this one and multiply
--   them"): copies of v1's FX meshes (FX_Aura spinning fire rings, embers, bursts, floor ring, sparks) stand around v2
--   at several heights (V1_FX_COPIES) and play v1's own clips: Idle, BurningLoop while burning, Complete when a batch
--   pays out, Jackpot when the machine empties. Loops are phase-shifted per copy, flipped copies spin the other way,
--   one-shots go off bottom to top. While the machine burns the rings keep spinning in BurningLoop for the whole burn
--   (user fix 2026-11-13): batches that finish mid-burn (auto-deposit feeds a full machine in small batches) no longer
--   restart them on the one-shot Complete, and a new deposit brings them back at once, even during a jackpot. The
--   evolved machines stay busy (rings, Burning clip, embers) while the server burns OR A's conveyor still feeds items in
--   (client attribute FeedLeft from DepositFx): at x2-x3 the server finishes long before the last item has ridden in.
--   The jackpot then waits for the last item.
-- v3 (user 2026-11-13): at the last HOT MACHINES level (Lv 11) the machine evolves again, into the user's Infernal Forge
--   (ReplicatedStorage.Assets.BurnMachineV3, clips in Shared.BurnMachineV3.Data). Stages are listed in STAGES: v2 at
--   Lv 6, v3 at Lv 11; a player who reaches both in one Upgrade visit sees one shot, straight to v3. v3 plays
--   Activation when a burn starts, then Burning; Jackpot then Cooldown when the machine empties. VFX (user's choice):
--   the multiplied v1 rings sized for v3, plus forge fire at the model's own VFX points (sparks out of the furnace
--   mouth, embers at the crown, a glowing core, coins + a fire fountain at the jackpot). The shot to v3 is the infernal
--   version of v2's: red-orange glow and flash, magma shockwaves, glowing embers instead of coins, a fire pillar,
--   lower sounds, stronger shake.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Anim = require(Shared:WaitForChild("BurnMachineAnim"))
local MachineSFX = require(Shared:WaitForChild("MachineSFX"))
local GltfNodeAnim = require(Shared:WaitForChild("GltfNodeAnim"))

local CROSSFADE = 0.15
local NEAR = 120 -- studs: full rate inside, 1/4 rate up to FAR, paused beyond
local FAR = 300
local VIEW_RADIUS = 16 -- studs around the machine (4 studs above its origin) that must be out of view to skip placing it

-- true when a sphere (centre, radius) can be on screen: inside the cone that reaches the view's corners
local function inView(cam: Camera, centre: Vector3, radius: number): boolean
	local cf = cam.CFrame
	local to = centre - cf.Position
	local d = to.Magnitude
	if d <= radius then
		return true
	end
	local vp = cam.ViewportSize
	local aspect = if vp.Y > 0 then vp.X / vp.Y else 16 / 9
	local limit = math.atan(math.tan(math.rad(cam.FieldOfView) / 2) * math.sqrt(1 + aspect * aspect)) + math.asin(radius / d)
	return limit >= math.pi or cf.LookVector:Dot(to) >= d * math.cos(limit)
end
-- the HOT MACHINES levels that evolve the machine are in STAGES (below)

local localPlayer = Players.LocalPlayer

local TEX = {
	glow = "rbxassetid://117106084018461",
	star = "rbxassetid://90562973031570",
	square = "rbxassetid://127377686150194",
}
local SND = {
	charge = "rbxassetid://9119466680", -- Creator Store (licensed), also used by the logo intro
	zap = "rbxassetid://9116274415",
	whoosh = "rbxassetid://9120714219",
}
local GOLD = Color3.fromRGB(255, 205, 70)
local GOLD_DEEP = Color3.fromRGB(255, 140, 20)
local WHITE = Color3.fromRGB(255, 250, 235)
local EMBER = Color3.fromRGB(255, 120, 30)

-- v1's FX meshes on the evolved machines, bottom to top. H = height of the ring (FX_Aura) above the machine's floor in studs, Scale = x v1's size,
-- Yaw in degrees, Phase 0..1 shifts the loops, Flip = upside down (the ring spins the other way; flat groups only).
-- v1's ring is an open arc, so each level has a second arc turned 180 degrees: together they close the ring.
local V1_FX_ALL = { "FX_Aura", "FX_Ember", "FX_Burst", "FX_Ring", "FX_Spark" }
type FxCopyDef = { H: number, Scale: number, Yaw: number, Phase: number, Flip: boolean, Groups: { string } }
local V1_FX_COPIES_V2: { FxCopyDef } = {
	{ H = 1.31, Scale = 1.25, Yaw = 0, Phase = 0, Flip = false, Groups = V1_FX_ALL }, -- like v1, a bit wider
	{ H = 1.31, Scale = 1.25, Yaw = 180, Phase = 0, Flip = false, Groups = { "FX_Aura" } },
	{ H = 3.2, Scale = 1.15, Yaw = 120, Phase = 0.33, Flip = true, Groups = { "FX_Aura", "FX_Ring" } },
	{ H = 3.2, Scale = 1.15, Yaw = 300, Phase = 0.33, Flip = true, Groups = { "FX_Aura" } },
	{ H = 5.0, Scale = 1.05, Yaw = 240, Phase = 0.66, Flip = false, Groups = { "FX_Aura", "FX_Ring", "FX_Burst" } },
	{ H = 5.0, Scale = 1.05, Yaw = 60, Phase = 0.66, Flip = false, Groups = { "FX_Aura" } },
	{ H = 6.75, Scale = 0.55, Yaw = 60, Phase = 0.5, Flip = true, Groups = { "FX_Aura" } }, -- round the crown
}
local V1_AURA_HEIGHT = 1.05 -- studs above v1's origin where its ring turns (at v1's own scale)
local FX_STAGGER = 0.08 -- seconds between the copies' one-shots
-- v3 is narrower (body 2.7 x 1.9 studs, base 3.7 x 2.7): base ring, the model's own Att_RingCenter (2.96), the sign,
-- the crown flame (between it and the two fire towers)
local V1_FX_COPIES_V3: { FxCopyDef } = {
	{ H = 1.0, Scale = 1.15, Yaw = 0, Phase = 0, Flip = false, Groups = V1_FX_ALL },
	{ H = 1.0, Scale = 1.15, Yaw = 180, Phase = 0, Flip = false, Groups = { "FX_Aura" } },
	{ H = 2.96, Scale = 0.95, Yaw = 120, Phase = 0.33, Flip = true, Groups = { "FX_Aura", "FX_Ring" } },
	{ H = 2.96, Scale = 0.95, Yaw = 300, Phase = 0.33, Flip = true, Groups = { "FX_Aura" } },
	{ H = 4.5, Scale = 0.95, Yaw = 240, Phase = 0.66, Flip = false, Groups = { "FX_Aura", "FX_Ring", "FX_Burst" } },
	{ H = 4.5, Scale = 0.95, Yaw = 60, Phase = 0.66, Flip = false, Groups = { "FX_Aura" } },
	{ H = 6.55, Scale = 0.45, Yaw = 60, Phase = 0.5, Flip = true, Groups = { "FX_Aura" } },
}

-- Evolved machines (stage 1 = v1, the model in the place). Level = HOT MACHINES level (Up_BurnSpeed) that shows the
-- stage. Clip names are the stage's own; Start / End are optional one-shots before the Burning loop / after Jackpot.
-- Theme = look of the evolution shot that leads to this stage.
type StageDef = {
	Level: number,
	Template: string, -- ReplicatedStorage.Assets.<Template>
	Data: string, -- Shared.<Data>.Data
	Idle: string,
	Burning: string,
	Jackpot: string,
	Start: string?,
	End: string?,
	Fx: { FxCopyDef },
	Theme: string,
}
local STAGES: { [number]: StageDef } = {
	[2] = { Level = 6, Template = "BurnMachineV2", Data = "BurnMachineV2", Idle = "Idle", Burning = "Burning", Jackpot = "Jackpot", Fx = V1_FX_COPIES_V2, Theme = "Gold" },
	[3] = {
		Level = 11, Template = "BurnMachineV3", Data = "BurnMachineV3", Idle = "Idle", Burning = "Burning", Jackpot = "Jackpot",
		Start = "Activation", End = "Cooldown", Fx = V1_FX_COPIES_V3, Theme = "Infernal",
	},
}

type Theme = {
	Glow: Color3, -- highlight fill, charge light
	Edge: Color3, -- highlight outline, sparks
	Flash: Color3,
	Waves: { Color3 }, -- one floor shockwave each
	Chips: { Color3 }, -- flying coins / embers
	Embers: boolean, -- glowing cubes instead of coins
	Rays: { Color3 },
	Shake: number,
	Pitch: number,
	Coins: boolean, -- coin cascade sound
	Pillar: boolean, -- column of fire at the burst
}
local THEMES: { [string]: Theme } = {
	Gold = {
		Glow = GOLD, Edge = WHITE, Flash = Color3.fromRGB(255, 244, 210), Waves = { GOLD, WHITE }, Chips = { WHITE, GOLD, GOLD },
		Embers = false, Rays = { GOLD, WHITE }, Shake = 1, Pitch = 1, Coins = true, Pillar = false,
	},
	Infernal = {
		Glow = Color3.fromRGB(255, 70, 15), Edge = Color3.fromRGB(255, 190, 70), Flash = Color3.fromRGB(255, 110, 40),
		Waves = { Color3.fromRGB(200, 25, 5), Color3.fromRGB(255, 90, 15), Color3.fromRGB(255, 190, 60) },
		Chips = { Color3.fromRGB(255, 80, 15), Color3.fromRGB(255, 160, 40), Color3.fromRGB(190, 20, 5) },
		Embers = true, Rays = { Color3.fromRGB(255, 190, 70), Color3.fromRGB(255, 60, 15) }, Shake = 1.6, Pitch = 0.8, Coins = false,
		Pillar = true,
	},
}

----------------------------------------------------------------------------------------------------
-- v2 assets (client copies), effects folder
----------------------------------------------------------------------------------------------------

-- one copy of v1's FX meshes around v2, animated with v1's clips
type FxCopy = {
	Model: Model,
	Rig: Anim.Rig,
	Pose: Anim.Pose,
	Phase: number,
}

-- an evolved machine (v2 or v3) shown to this player instead of v1
type EvoMachine = {
	Model: Model,
	Rig: any,
	A: any, -- that stage's GltfNodeAnim
	Def: StageDef,
	Stage: number,
	Base: number, -- AnimScale of the template
	Clip: string,
	Time: number,
	Loop: boolean,
	Next: string?, -- one-shot that follows this one-shot (v3: Jackpot -> Cooldown)
	Speed: number,
	Pose: any,
	From: any,
	Out: any,
	Fade: number,
	Embers: { ParticleEmitter }, -- on while burning
	FireLight: PointLight?, -- on while burning
	Glow: PointLight?, -- always on (v3's core)
	Coins: ParticleEmitter?,
	Stars: ParticleEmitter?,
	Burst: { ParticleEmitter }, -- jackpot only (v3's fire fountain)
	LastPuff: number, -- os.clock() of the last small puff for a batch finished mid-burn
	Busy: boolean, -- busy() when last checked
	PendingJackpot: boolean, -- the server finished while items were still riding in: jackpot with the last one
	Fx: { FxCopy },
	FxClip: string, -- v1 clip name
	FxTime: number,
	FxLoop: boolean,
}

type Player = {
	Rig: Anim.Rig,
	Clip: string,
	Time: number,
	Loop: boolean,
	Pose: Anim.Pose,
	From: Anim.Pose,
	Out: Anim.Pose,
	Fade: number, -- seconds left in the crossfade (0 = none)
	Skip: number,
	Acc: number,
	Conns: { RBXScriptConnection },
	Sfx: MachineSFX.Controller?, -- slot-machine sounds (MachineSFX), same events as the clips
	Evo: EvoMachine?, -- the evolved machine (v2 / v3) shown to this player instead of v1
}

local players: { [Model]: Player } = {}
local shown = 1 -- stage this client shows (1 = v1)

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_BurnMachineV2"
fxFolder.Parent = workspace

-- a stage's template + clips, loaded once (nil while its assets are missing)
type StageAssets = { Anim: any, Template: Model }
local stageCache: { [number]: StageAssets } = {}
local function stageReady(stage: number): StageAssets?
	local cached = stageCache[stage]
	if cached then
		return cached
	end
	local def = STAGES[stage]
	if not def then
		return nil
	end
	local holder = Shared:FindFirstChild(def.Data)
	local data = holder and holder:FindFirstChild("Data")
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild(def.Template)
	if not data or not template or not template:IsA("Model") then
		return nil
	end
	local ok, a = pcall(GltfNodeAnim.new, data)
	if not ok then
		warn("[BurnMachineAnimator] " .. def.Data .. " data: " .. tostring(a))
		return nil
	end
	local entry: StageAssets = { Anim = a, Template = template }
	stageCache[stage] = entry
	return entry
end

local function seq(...: number): NumberSequence
	local v = { ... }
	local kp = {}
	for i = 1, #v, 2 do
		table.insert(kp, NumberSequenceKeypoint.new(v[i], v[i + 1]))
	end
	return NumberSequence.new(kp)
end

local function firstPart(model: Model, joint: string): BasePart?
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d.Name:find("_" .. joint .. "_") then
			return d
		end
	end
	return nil
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.LightEmission = 1
	e.Enabled = false
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function hasPrefix(name: string, prefixes: { string }): boolean
	for _, prefix in prefixes do
		if name:sub(1, #prefix) == prefix then
			return true
		end
	end
	return false
end

local function playSound(id: string, volume: number, speed: number, at: Instance?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	local sfx = SoundService:FindFirstChild("SFX")
	if sfx and sfx:IsA("SoundGroup") then
		s.SoundGroup = sfx
	end
	s.Parent = at or SoundService
	s:Play()
	s.Ended:Once(function()
		s:Destroy()
	end)
	task.delay(8, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

-- an evolved machine looks busy while the server burns OR A's conveyor still feeds it (FeedLeft: client attribute set by
-- DepositFx, items that still have to enter the furnace)
local function busy(model: Model): boolean
	local feed = model:GetAttribute("FeedLeft")
	return model:GetAttribute("Burning") == true or (typeof(feed) == "number" and feed > 0)
end

local function evoBaseLoop(m: EvoMachine, model: Model): string
	return if busy(model) then m.Def.Burning else m.Def.Idle
end

local function v1FxLoop(model: Model): string
	return if busy(model) then "BurningLoop" else "Idle"
end

-- the Burning clip (len s: v2 10, v3 6.6) is stretched to the burn that just started: about 4 items a second go in
-- (the furnace's items or the conveyor's, whichever lasts longer)
local function burnSpeed(machine: Model, len: number): number
	local left = machine:GetAttribute("ItemsLeft")
	local feed = machine:GetAttribute("FeedLeft")
	local items = math.max(if typeof(left) == "number" then left else 12, if typeof(feed) == "number" then feed else 0)
	local estimate = math.max(3, items / 4)
	return math.clamp(len / estimate, 0.8, 2.5)
end

local function playEvo(m: EvoMachine, clip: string, loop: boolean, nextClip: string?)
	if m.Clip == clip and m.Loop == loop and loop then
		return
	end
	m.A.CopyPose(m.Out, m.From)
	m.Fade = CROSSFADE
	m.Clip = clip
	m.Loop = loop
	m.Next = nextClip
	m.Time = 0
end

local function setBurningFx(m: EvoMachine, on: boolean)
	for _, e in m.Embers do
		e.Enabled = on
	end
	if m.FireLight then
		m.FireLight.Enabled = on
	end
end

local function jackpotFx(m: EvoMachine, scale: number)
	for _, e in m.Burst do
		e:Emit(math.floor(40 * scale))
	end
	if m.Coins then
		m.Coins:Emit(math.floor(28 * scale))
	end
	if m.Stars then
		m.Stars:Emit(math.floor(18 * scale))
	end
end

-- v1's FX copies: same clip for all; start (seconds) lets the evolution jump straight to the jackpot burst
local function playFx(m: EvoMachine, clip: string, loop: boolean, start: number?)
	if loop and m.FxLoop and m.FxClip == clip then
		return
	end
	m.FxClip = clip
	m.FxLoop = loop
	m.FxTime = start or 0
end

local function stepFx(m: EvoMachine, dt: number, machine: Model, visible: boolean)
	if #m.Fx == 0 then
		return
	end
	local dur = Anim.Clips[m.FxClip].Duration
	m.FxTime += dt
	if m.FxLoop then
		m.FxTime %= dur
	elseif m.FxTime >= dur + (#m.Fx - 1) * FX_STAGGER then
		playFx(m, v1FxLoop(machine), true)
		dur = Anim.Clips[m.FxClip].Duration
	end
	if not visible then
		return -- out of view: the copies' time moved on above; their pose is sampled from it once back in view
	end
	for i, c in m.Fx do
		local t = if m.FxLoop then (m.FxTime + c.Phase * dur) % dur else math.clamp(m.FxTime - (i - 1) * FX_STAGGER, 0, dur)
		Anim.Sample(c.Pose, m.FxClip, t, c.Rig) -- only the FX nodes
		Anim.Apply(c.Rig, c.Pose)
	end
end

local function hideV1(p: Player, on: boolean)
	local visual = p.Rig.Model:FindFirstChild("Visual")
	for _, d in (visual or p.Rig.Model):GetDescendants() do
		-- showing again (Studio replay): A's DepositFx keeps the FX_ parts hidden on its own, leave those alone
		if d:IsA("BasePart") and (on or not d.Name:find("^FX_")) then
			d.LocalTransparencyModifier = if on then 1 else 0
		end
	end
end

-- v2's own VFX: embers + fire light from the fire grate and smoke out of the crown while burning, coins + stars from
-- the JACKPOT sign
local function addV2Fx(m: EvoMachine)
	local model = m.Model
	local flames = firstPart(model, "Flames")
	if flames then
		local a = Instance.new("Attachment")
		a.Name = "Embers"
		a.Position = Vector3.new(0, 0.3, 0)
		a.Parent = flames
		table.insert(m.Embers, emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), EMBER),
			Size = seq(0, 0.22, 1, 0), Transparency = seq(0, 0, 0.8, 0.2, 1, 1), Lifetime = NumberRange.new(0.8, 1.5),
			Rate = 22, Speed = NumberRange.new(2.5, 5), SpreadAngle = Vector2.new(30, 30), EmissionDirection = Enum.NormalId.Top,
			Acceleration = Vector3.new(0, 3, 0), Drag = 1.2,
		}))
		local light = Instance.new("PointLight")
		light.Color = EMBER
		light.Range = 11
		light.Brightness = 2
		light.Shadows = false
		light.Enabled = false
		light.Parent = flames
		m.FireLight = light
	end
	local crown = firstPart(model, "Crown")
	if crown then
		local a = Instance.new("Attachment")
		a.Name = "Smoke"
		a.Position = Vector3.new(0, 0.6, 0)
		a.Parent = crown
		local smoke = emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(70, 60, 60), Color3.fromRGB(40, 36, 36)),
			LightEmission = 0, Size = seq(0, 0.6, 1, 2.6), Transparency = seq(0, 0.55, 1, 1), Lifetime = NumberRange.new(1.6, 2.4),
			Rate = 5, Speed = NumberRange.new(1.5, 2.6), SpreadAngle = Vector2.new(15, 15), EmissionDirection = Enum.NormalId.Top,
			Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
		})
		table.insert(m.Embers, smoke)
	end
	-- jackpot: coins and stars out of the JACKPOT sign
	local sign = firstPart(model, "Jackpot")
	if sign then
		local a = Instance.new("Attachment")
		a.Name = "JackpotFx"
		a.Parent = sign
		m.Coins = emitter(a, {
			Texture = TEX.square, Color = ColorSequence.new(GOLD, GOLD_DEEP), LightEmission = 0.4, Size = seq(0, 0.32, 1, 0.26),
			Lifetime = NumberRange.new(1.0, 1.6), Speed = NumberRange.new(8, 15), SpreadAngle = Vector2.new(70, 70),
			EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, -28, 0), Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-360, 360),
		})
		m.Stars = emitter(a, {
			Texture = TEX.star, Color = ColorSequence.new(WHITE, GOLD), Size = seq(0, 0.6, 1, 0), Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(4, 10), SpreadAngle = Vector2.new(180, 180), Drag = 2,
		})
	end
end

-- v1's FX meshes (cloned from this machine's v1 Visual), several copies around the evolved machine; added after its
-- BuildRig, so the machine's rig never touches them
local function addV1Fx(m: EvoMachine, p: Player, copies: { FxCopyDef })
	local model = m.Model
	local root = model.PrimaryPart :: BasePart
	local visual = p.Rig.Model:FindFirstChild("Visual") or p.Rig.Model
	for i, c in copies do
		local fxModel = Instance.new("Model")
		fxModel.Name = "V1Fx" .. i
		local fxRoot = Instance.new("Part")
		fxRoot.Name = "Root"
		fxRoot.Anchored, fxRoot.CanCollide, fxRoot.CanQuery, fxRoot.CanTouch = true, false, false, false
		fxRoot.Transparency = 1
		fxRoot.Size = Vector3.new(0.2, 0.2, 0.2)
		local lift = V1_AURA_HEIGHT * c.Scale
		fxRoot.CFrame = root.CFrame
			* CFrame.new(0, if c.Flip then c.H + lift else c.H - lift, 0)
			* CFrame.Angles(if c.Flip then math.pi else 0, math.rad(c.Yaw), 0)
		fxRoot.Parent = fxModel
		local origin = Instance.new("Attachment")
		origin.Name = "AnimOrigin"
		origin.Parent = fxRoot
		fxModel.PrimaryPart = fxRoot
		fxModel:SetAttribute("AnimScale", p.Rig.Scale * c.Scale)
		for _, d in visual:GetDescendants() do
			if d:IsA("MeshPart") and hasPrefix(d.Name, c.Groups) then
				local part = d:Clone()
				part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
				part.LocalTransparencyModifier = 0
				part.Transparency = 1
				part.Parent = fxModel
			end
		end
		fxModel.Parent = model
		local fxRig = Anim.BuildRig(fxModel)
		if fxRig and #fxRig.PartList > 0 then
			for _, part in fxRig.PartList do
				fxRig.Hidden[part] = true -- clones start invisible; the first Apply shows what the pose shows
			end
			table.insert(m.Fx, { Model = fxModel, Rig = fxRig, Pose = Anim.NewPose(), Phase = c.Phase })
		else
			fxModel:Destroy()
		end
	end
end

-- v3 (Infernal Forge): forge fire at the VFX points the model provides (Att_* nodes, glTF units x AnimScale; front = +Z)
local function addV3Fx(m: EvoMachine)
	local root = m.Model.PrimaryPart :: BasePart
	local function point(name: string): Vector3?
		for _, n in m.A.Nodes do
			if n.N == name then
				return Vector3.new(n.T[1], n.T[2], n.T[3]) * m.Base
			end
		end
		return nil
	end
	local function at(name: string, pos: Vector3): Attachment
		local a = Instance.new("Attachment")
		a.Name = name
		a.Position = pos
		a.Parent = root
		return a
	end
	local HOT = Color3.fromRGB(255, 225, 140)
	local RED = Color3.fromRGB(255, 70, 15)
	local mouth = point("Att_FurnaceMouth")
	if mouth then
		local a = at("ForgeMouth", mouth)
		-- burning: sparks spat out of the furnace mouth (front +Z = NormalId.Back) that fall back, embers rising, fire light
		table.insert(m.Embers, emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.17, 1, 0), Lifetime = NumberRange.new(0.5, 1.0),
			Rate = 28, Speed = NumberRange.new(5, 10), SpreadAngle = Vector2.new(35, 35), EmissionDirection = Enum.NormalId.Back,
			Acceleration = Vector3.new(0, -22, 0), Drag = 0.6,
		}))
		table.insert(m.Embers, emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(255, 200, 110), EMBER), Size = seq(0, 0.22, 1, 0),
			Transparency = seq(0, 0, 0.8, 0.2, 1, 1), Lifetime = NumberRange.new(0.9, 1.6), Rate = 18, Speed = NumberRange.new(2.5, 5),
			SpreadAngle = Vector2.new(30, 30), EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, 3, 0), Drag = 1.2,
		}))
		local light = Instance.new("PointLight")
		light.Color = RED
		light.Range = 13
		light.Brightness = 2
		light.Shadows = false
		light.Enabled = false
		light.Parent = a
		m.FireLight = light
	end
	local core = point("Att_CoreCenter")
	if core then
		-- the infernal core always glows a little
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 60, 15)
		glow.Range = 9
		glow.Brightness = 1.2
		glow.Shadows = false
		glow.Parent = at("CoreGlow", core)
		m.Glow = glow
	end
	local crown = point("Att_CrownFlame")
	if crown then
		-- burning: embers off the crown flame, smoke above it
		table.insert(m.Embers, emitter(at("CrownEmbers", crown), {
			Texture = TEX.glow, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.2, 1, 0), Transparency = seq(0, 0, 0.8, 0.2, 1, 1),
			Lifetime = NumberRange.new(0.8, 1.4), Rate = 14, Speed = NumberRange.new(2.5, 4.5), SpreadAngle = Vector2.new(25, 25),
			EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, 3, 0), Drag = 1,
		}))
		table.insert(m.Embers, emitter(at("CrownSmoke", crown + Vector3.new(0, 0.9, 0)), {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(60, 45, 45), Color3.fromRGB(30, 26, 26)),
			LightEmission = 0, Size = seq(0, 0.6, 1, 2.6), Transparency = seq(0, 0.5, 1, 1), Lifetime = NumberRange.new(1.6, 2.4),
			Rate = 5, Speed = NumberRange.new(1.5, 2.6), SpreadAngle = Vector2.new(15, 15), EmissionDirection = Enum.NormalId.Top,
			Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
		}))
	end
	local coins = point("Att_CoinSpawn")
	if coins then
		-- jackpot: gold coins and hot stars out of the front
		local a = at("JackpotFx", coins)
		m.Coins = emitter(a, {
			Texture = TEX.square, Color = ColorSequence.new(GOLD, GOLD_DEEP), LightEmission = 0.4, Size = seq(0, 0.32, 1, 0.26),
			Lifetime = NumberRange.new(1.0, 1.6), Speed = NumberRange.new(8, 15), SpreadAngle = Vector2.new(70, 70),
			EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, -28, 0), Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-360, 360),
		})
		m.Stars = emitter(a, {
			Texture = TEX.star, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.6, 1, 0), Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(4, 10), SpreadAngle = Vector2.new(180, 180), Drag = 2,
		})
	end
	local base = point("Att_BaseCenter")
	if base then
		-- jackpot: a fountain of fire sparks out of the base
		table.insert(m.Burst, emitter(at("FireFountain", base + Vector3.new(0, 0.3, 0)), {
			Texture = TEX.glow, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.35, 1, 0), Lifetime = NumberRange.new(0.7, 1.3),
			Speed = NumberRange.new(9, 16), SpreadAngle = Vector2.new(65, 65), EmissionDirection = Enum.NormalId.Top,
			Acceleration = Vector3.new(0, -24, 0), Drag = 0.5,
		}))
	end
end

local function buildEvo(p: Player, stage: number): EvoMachine?
	local assets = stageReady(stage)
	if not assets then
		return nil
	end
	local def = STAGES[stage]
	local A = assets.Anim
	local model = assets.Template:Clone()
	model.Name = def.Template .. "_" .. p.Rig.Model.Name
	local root = model.PrimaryPart :: BasePart
	root.CFrame = p.Rig.Origin.WorldCFrame
	model.Parent = fxFolder
	local rig = A.BuildRig(model)
	if not rig then
		model:Destroy()
		return nil
	end
	local machine = p.Rig.Model
	local burning = busy(machine)
	local m: EvoMachine = {
		Model = model, Rig = rig, A = A, Def = def, Stage = stage, Base = rig.Scale,
		Clip = if burning then def.Burning else def.Idle, Time = 0, Loop = true, Next = nil,
		Speed = if burning then burnSpeed(machine, A.Clips[def.Burning].Duration) else 1,
		Pose = A.NewPose(), From = A.NewPose(), Out = A.NewPose(), Fade = 0,
		Embers = {}, FireLight = nil, Glow = nil, Coins = nil, Stars = nil, Burst = {}, LastPuff = 0, Busy = burning, PendingJackpot = false,
		Fx = {}, FxClip = v1FxLoop(machine), FxTime = 0, FxLoop = true,
	}
	if stage == 3 then
		addV3Fx(m)
	else
		addV2Fx(m)
	end
	addV1Fx(m, p, def.Fx)
	setBurningFx(m, burning)
	return m
end

local function stepEvo(m: EvoMachine, dt: number, machine: Model, visible: boolean)
	local A = m.A
	local clip = A.Clips[m.Clip]
	local speed = if m.Clip == m.Def.Burning then m.Speed else 1
	m.Time += dt * speed
	if m.Time >= clip.Duration then
		if m.Loop then
			m.Time %= clip.Duration
			if m.Clip == m.Def.Burning then
				m.Speed = burnSpeed(machine, clip.Duration) -- the next lap fits what is left
			end
		else
			-- one-shot finished: hold its last frame as the crossfade source, then the chained one-shot or the state loop
			A.Sample(m.Pose, m.Clip, clip.Duration)
			A.CopyPose(m.Pose, m.Out)
			local nextClip = m.Next
			if nextClip then
				playEvo(m, nextClip, false)
			else
				playEvo(m, evoBaseLoop(m, machine), true)
			end
			clip = A.Clips[m.Clip]
		end
	end
	A.Sample(m.Pose, m.Clip, m.Time)
	if m.Fade > 0 then
		m.Fade = math.max(0, m.Fade - dt)
		local f = 1 - m.Fade / CROSSFADE
		f = f * f * (3 - 2 * f)
		A.Blend(m.From, m.Pose, f, m.Out)
	else
		A.CopyPose(m.Pose, m.Out)
	end
	if m.FireLight and m.FireLight.Enabled then
		m.FireLight.Brightness = 1.6 + math.noise(os.clock() * 6, 0.3) * 1.2
	end
	if m.Glow then
		m.Glow.Brightness = 1.1 + math.noise(os.clock() * 3, 2.1) * 0.7
	end
	if visible then
		A.Apply(m.Rig, m.Out)
	end
	stepFx(m, dt, machine, visible)
end

-- show stage (2 / 3) on this machine for this client, replacing v1 or the previous evolved machine
local function evolve(p: Player, stage: number)
	if p.Evo and p.Evo.Stage == stage then
		return
	end
	local m = buildEvo(p, stage)
	if m then
		if p.Evo then
			p.Evo.Model:Destroy()
		end
		p.Evo = m
		hideV1(p, true)
	end
end

-- the evolved machine starts / stops its burning look (rings, Burning clip, embers) when busy() flips
local function evoBusyChanged(p: Player, model: Model)
	local m = p.Evo
	if not m then
		return
	end
	local on = busy(model)
	if on == m.Busy then
		return
	end
	m.Busy = on
	setBurningFx(m, on)
	if not on and m.PendingJackpot then
		-- the server finished while items were still riding in: the jackpot comes with the last item
		m.PendingJackpot = false
		playEvo(m, m.Def.Jackpot, false, m.Def.End)
		jackpotFx(m, 1)
		playFx(m, "Jackpot", false)
		if p.Sfx then
			p.Sfx.Play("Jackpot")
		end
		return
	end
	if on then
		m.Speed = burnSpeed(model, m.A.Clips[m.Def.Burning].Duration)
		playFx(m, "BurningLoop", true) -- rings spin for the whole burn, at once (even over a jackpot one-shot)
	elseif m.FxLoop then
		playFx(m, "Idle", true)
	end
	if m.Loop then
		local start = m.Def.Start
		if on and start then
			playEvo(m, start, false) -- v3: Activation, then the Burning loop
		else
			playEvo(m, evoBaseLoop(m, model), true)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- v1 player
----------------------------------------------------------------------------------------------------

local function baseLoop(model: Model): string
	return if model:GetAttribute("Burning") == true then "BurningLoop" else "Idle"
end

local function play(p: Player, clip: string, loop: boolean)
	if p.Clip == clip and p.Loop == loop and loop then
		return
	end
	Anim.CopyPose(p.Out, p.From) -- crossfade from whatever is on screen now
	p.Fade = CROSSFADE
	p.Clip = clip
	p.Loop = loop
	p.Time = 0
end

local pending: { [Model]: boolean } = {}

local function attach(model: Model)
	if players[model] or pending[model] then
		return
	end
	-- With StreamingEnabled the model (Atomic) can arrive before PrimaryPart is set; retry until the rig is complete.
	local rig = Anim.BuildRig(model)
	if not rig then
		pending[model] = true
		local conn: RBXScriptConnection
		local function retry()
			if not model.Parent then
				conn:Disconnect()
				pending[model] = nil
				return
			end
			if Anim.BuildRig(model) then
				conn:Disconnect()
				pending[model] = nil
				attach(model)
			end
		end
		conn = model.DescendantAdded:Connect(function()
			task.defer(retry)
		end)
		task.delay(1, retry)
		return
	end
	local p: Player = {
		Rig = rig,
		Clip = baseLoop(model),
		Time = 0,
		Loop = true,
		Pose = Anim.NewPose(),
		From = Anim.NewPose(),
		Out = Anim.NewPose(),
		Fade = 0,
		Skip = 0,
		Acc = 0,
		Conns = {},
		Sfx = if model.PrimaryPart then MachineSFX.new(model.PrimaryPart, MachineSFX.Timelines.Burn) else nil,
		Evo = nil,
	}
	players[model] = p
	table.insert(p.Conns, model:GetAttributeChangedSignal("Burning"):Connect(function()
		local burning = model:GetAttribute("Burning") == true
		if burning and p.Sfx then
			p.Sfx.Play("Start") -- cash deposited: lever + coins in
		end
		if p.Evo then
			evoBusyChanged(p, model)
		elseif p.Loop then
			play(p, baseLoop(model), true)
		end
	end))
	table.insert(p.Conns, model:GetAttributeChangedSignal("FeedLeft"):Connect(function()
		evoBusyChanged(p, model)
	end))
	table.insert(p.Conns, model:GetAttributeChangedSignal("BatchesCompleted"):Connect(function()
		-- Burning and BatchesCompleted change in the same server step; read Burning once both have arrived.
		task.delay(0.1, function()
			if players[model] ~= p then
				return
			end
			local burning = model:GetAttribute("Burning") == true
			local m = p.Evo
			-- evolved machine, server done but items still riding in: the jackpot waits for the last one (evoBusyChanged)
			local pending = m ~= nil and not burning and busy(model)
			local clip = if burning or pending then "Complete" else "Jackpot"
			if p.Sfx then
				p.Sfx.Play(clip)
			end
			if m then
				-- v2 / v3 have no "Complete": a small puff (at most every 1.2 s: auto-deposit can make many small batches) and
				-- the rings keep spinning; the full Jackpot (v3: then Cooldown) once the machine is empty and fed
				if burning or pending then
					if pending then
						m.PendingJackpot = true
					end
					if os.clock() - m.LastPuff > 1.2 then
						m.LastPuff = os.clock()
						jackpotFx(m, 0.35)
					end
				else
					playEvo(m, m.Def.Jackpot, false, m.Def.End)
					jackpotFx(m, 1)
					playFx(m, "Jackpot", false)
				end
			else
				play(p, clip, false)
			end
		end)
	end))
	table.insert(p.Conns, model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			for _, c in p.Conns do
				c:Disconnect()
			end
			if p.Sfx then
				p.Sfx.Destroy()
			end
			if p.Evo then
				p.Evo.Model:Destroy()
			end
			players[model] = nil
		end
	end))
	if shown >= 2 then
		evolve(p, shown)
	end
end

local function step(p: Player, dt: number, visible: boolean)
	local clip = Anim.Clips[p.Clip]
	p.Time += dt
	if p.Time >= clip.Duration then
		if p.Loop then
			p.Time %= clip.Duration
		else
			-- one-shot finished: hold its last frame as the crossfade source, back to the state loop
			Anim.Sample(p.Pose, p.Clip, clip.Duration)
			Anim.CopyPose(p.Pose, p.Out)
			play(p, baseLoop(p.Rig.Model), true)
			clip = Anim.Clips[p.Clip]
		end
	end
	Anim.Sample(p.Pose, p.Clip, p.Time)
	if p.Fade > 0 then
		p.Fade = math.max(0, p.Fade - dt)
		local f = 1 - p.Fade / CROSSFADE
		f = f * f * (3 - 2 * f) -- smoothstep
		Anim.Blend(p.From, p.Pose, f, p.Out)
	else
		Anim.CopyPose(p.Pose, p.Out)
	end
	if visible then
		Anim.Apply(p.Rig, p.Out)
	end
end

local casino = workspace:WaitForChild("Casino")
local folder = casino:WaitForChild("BurnMachines")
for _, m in folder:GetChildren() do
	if m:IsA("Model") then
		task.spawn(attach, m)
	end
end
folder.ChildAdded:Connect(function(m)
	if m:IsA("Model") then
		task.wait() -- let the model's descendants replicate
		attach(m)
	end
end)

RunService.RenderStepped:Connect(function(dt)
	local cam = workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else Vector3.zero
	for model, p in players do
		local dist = (p.Rig.Origin.WorldPosition - camPos).Magnitude
		p.Acc += dt
		if dist > FAR then
			continue -- paused; time catches up when close again
		end
		if dist > NEAR then
			p.Skip += 1
			if p.Skip < 4 then
				continue
			end
		end
		p.Skip = 0
		local acc = math.min(p.Acc, 0.25) -- never jump more than a quarter second
		p.Acc = 0
		local visible = cam == nil or inView(cam, p.Rig.Origin.WorldPosition + Vector3.new(0, 4, 0), VIEW_RADIUS)
		local m = p.Evo
		if m then
			stepEvo(m, acc, model, visible)
		else
			step(p, acc, visible)
		end
	end
end)

----------------------------------------------------------------------------------------------------
-- Evolution shots (HOT MACHINES Lv 6: golden explosion; Lv 11: infernal version), this client only
----------------------------------------------------------------------------------------------------

local function newFx(name: string, size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.Material = Enum.Material.Neon
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Transparency = transparency
	if shape then
		part.Shape = shape
	end
	part.Parent = fxFolder
	return part
end

local function burst(centre: Vector3, floorY: number, theme: Theme)
	-- flash on screen (white-gold / hellish orange)
	local gui = Instance.new("ScreenGui")
	gui.Name = "WH_EvolveFlash"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = theme.Flash
	frame.BorderSizePixel = 0
	frame.Parent = gui
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	local fadeFlash = TweenService:Create(frame, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 })
	fadeFlash.Completed:Once(function()
		gui:Destroy()
	end)
	fadeFlash:Play()
	-- shockwaves on the floor (gold then white / magma red, orange, yellow)
	for i, col in theme.Waves do
		local disc = newFx("Shockwave", Vector3.new(0.2, 2, 2), CFrame.new(centre.X, floorY + 0.15 + i * 0.05, centre.Z) * CFrame.Angles(0, 0, math.rad(90)), col, 0.15, Enum.PartType.Cylinder)
		local t = TweenService:Create(disc, TweenInfo.new(0.7 + i * 0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.2, 30 + i * 6, 30 + i * 6), Transparency = 1 })
		t.Completed:Once(function()
			disc:Destroy()
		end)
		t:Play()
	end
	-- flying chips with gravity: gold coins, or glowing embers for the infernal shot
	local rng = Random.new()
	local coins = {}
	for i = 1, if theme.Embers then 34 else 26 do
		local col = theme.Chips[(i % #theme.Chips) + 1]
		local c: Part
		if theme.Embers then
			local s = rng:NextNumber(0.22, 0.5)
			c = newFx("Ember", Vector3.new(s, s, s), CFrame.new(centre), col, 0)
		else
			c = newFx("Coin", Vector3.new(0.12, 0.7, 0.7), CFrame.new(centre), col, 0, Enum.PartType.Cylinder)
			c.Material = Enum.Material.SmoothPlastic
		end
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.6, 1.4), rng:NextNumber(-1, 1)).Unit
		table.insert(coins, { Part = c, Vel = dir * rng:NextNumber(16, 26), Spin = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-12, 12), rng:NextNumber(-12, 12)), Rot = CFrame.new() })
	end
	-- infernal: a column of fire shoots up out of the floor and fades
	if theme.Pillar then
		local pillar = newFx("FirePillar", Vector3.new(0.5, 3.2, 3.2), CFrame.new(centre.X, floorY + 0.25, centre.Z) * CFrame.Angles(0, 0, math.rad(90)), theme.Glow, 0.05, Enum.PartType.Cylinder)
		local rise = TweenService:Create(pillar, TweenInfo.new(0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(18, 5.5, 5.5), CFrame = CFrame.new(centre.X, floorY + 9, centre.Z) * CFrame.Angles(0, 0, math.rad(90)), Transparency = 1,
		})
		rise.Completed:Once(function()
			pillar:Destroy()
		end)
		rise:Play()
	end
	-- rays turning behind the machine
	local rays = {}
	for i = 1, 10 do
		local r = newFx("Ray", Vector3.new(0.35, 0.35, 1), CFrame.new(centre), theme.Rays[(i % 2) + 1], 0.2)
		table.insert(rays, { Part = r, Angle = i / 10 * math.pi * 2 })
	end
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		local t = os.clock() - start
		for _, c in coins do
			c.Vel += Vector3.new(0, -45 * dt, 0)
			c.Rot *= CFrame.Angles(c.Spin.X * dt, c.Spin.Y * dt, c.Spin.Z * dt)
			local pos = c.Part.Position + c.Vel * dt
			if pos.Y < floorY + 0.35 then
				pos = Vector3.new(pos.X, floorY + 0.35, pos.Z)
				c.Vel = Vector3.new(c.Vel.X * 0.6, math.abs(c.Vel.Y) * 0.35, c.Vel.Z * 0.6)
			end
			c.Part.CFrame = CFrame.new(pos) * c.Rot
			c.Part.Transparency = math.clamp((t - 1.2) / 0.5, 0, 1)
		end
		local grow = math.clamp(t / 0.35, 0, 1)
		for _, r in rays do
			local a = r.Angle + t * 1.4
			local len = 9 * grow
			local dir = Vector3.new(math.cos(a), math.sin(a), 0)
			r.Part.Size = Vector3.new(0.35 + 0.25 * grow, 0.35 + 0.25 * grow, math.max(0.1, len))
			r.Part.CFrame = CFrame.lookAt(centre + dir * (len / 2), centre + dir * len)
			r.Part.Transparency = 0.2 + 0.8 * math.clamp((t - 0.9) / 0.6, 0, 1)
		end
		if t > 1.8 then
			conn:Disconnect()
			for _, c in coins do
				c.Part:Destroy()
			end
			for _, r in rays do
				r.Part:Destroy()
			end
		end
	end)
end

local function cutscene(p: Player, stage: number)
	local def = STAGES[stage]
	local theme = THEMES[def.Theme]
	local cam = workspace.CurrentCamera
	local origin = p.Rig.Origin.WorldCFrame
	local floorY = origin.Position.Y
	local centre = origin.Position + Vector3.new(0, 3.6, 0)
	local front = -origin.LookVector -- glTF front (+Z) is the AnimOrigin's -LookVector
	front = Vector3.new(front.X, 0, front.Z)
	front = if front.Magnitude > 0.1 then front.Unit else Vector3.new(0, 0, -1)
	localPlayer:SetAttribute("InCutscene", true)
	local savedType = cam.CameraType
	local savedRot = cam.CFrame.Rotation
	cam.CameraType = Enum.CameraType.Scriptable
	local shot = CFrame.lookAt(centre + front * 13 + Vector3.new(0, 2.2, 0), centre)
	local fly = TweenService:Create(cam, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = shot })
	fly:Play()
	fly.Completed:Wait()

	-- 1. charge: the old machine (v1 or v2) glows, sparks and light build up, the camera shakes more and more
	local hl = Instance.new("Highlight")
	hl.Adornee = if p.Evo then p.Evo.Model else p.Rig.Model
	hl.FillColor = theme.Glow
	hl.OutlineColor = theme.Edge
	hl.FillTransparency = 1
	hl.OutlineTransparency = 1
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = fxFolder
	TweenService:Create(hl, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { FillTransparency = 0.15, OutlineTransparency = 0 }):Play()
	local core = newFx("ChargeCore", Vector3.new(0.2, 0.2, 0.2), CFrame.new(centre), theme.Glow, 1)
	local light = Instance.new("PointLight")
	light.Color = theme.Glow
	light.Range = 20
	light.Brightness = 0
	light.Shadows = false
	light.Parent = core
	TweenService:Create(light, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Brightness = 8 }):Play()
	local sparks = emitter(core, {
		Texture = TEX.star, Color = ColorSequence.new(theme.Edge, theme.Glow), Size = seq(0, 0.45, 1, 0), Lifetime = NumberRange.new(0.4, 0.8),
		Rate = 0, Speed = NumberRange.new(6, 12), SpreadAngle = Vector2.new(180, 180), Drag = 3,
	})
	sparks.Enabled = true
	TweenService:Create(sparks, TweenInfo.new(1.2), { Rate = 80 }):Play()
	playSound(SND.charge, 0.7, 0.75 * theme.Pitch, nil)
	local t0 = os.clock()
	while os.clock() - t0 < 1.25 do
		local k = (os.clock() - t0) / 1.25
		local j = (0.03 + 0.12 * k) * theme.Shake
		cam.CFrame = shot * CFrame.new(math.random() * j - j / 2, math.random() * j - j / 2, 0)
		RunService.RenderStepped:Wait()
	end
	cam.CFrame = shot

	-- 2. burst: flash, shockwaves, coins, rays; the old machine disappears and the new one pops out
	sparks.Enabled = false
	sparks:Emit(40)
	playSound(SND.zap, 0.8, 0.7 * theme.Pitch, nil)
	playSound(SND.whoosh, 0.6, 0.6 * theme.Pitch, nil)
	local cascade = ReplicatedStorage:FindFirstChild("Assets") and ReplicatedStorage.Assets:FindFirstChild("Sounds") and ReplicatedStorage.Assets.Sounds:FindFirstChild("CoinCascade")
	if theme.Coins and cascade and cascade:IsA("Sound") then
		playSound(cascade.SoundId, 0.8, 1, nil)
	end
	burst(centre, floorY, theme)
	hl:Destroy()
	evolve(p, stage)
	local m = p.Evo
	if m then
		playEvo(m, def.Jackpot, false, def.End)
		m.Fade = 0
		jackpotFx(m, 1.2)
		playFx(m, "Jackpot", false, 1.8) -- straight to v1's jackpot burst (its FX go off near the clip's end)
		-- pop: the new machine grows past its size and settles (AnimScale drives every part's size and place)
		local popStart = os.clock()
		local popConn: RBXScriptConnection
		popConn = RunService.RenderStepped:Connect(function()
			local t = (os.clock() - popStart) / 0.55
			local s
			if t < 0.6 then
				local u = t / 0.6
				s = 0.3 + (1.14 - 0.3) * (1 - (1 - u) ^ 3)
			elseif t < 1 then
				local u = (t - 0.6) / 0.4
				s = 1.14 - 0.14 * u * u * (3 - 2 * u)
			else
				s = 1
			end
			m.Rig.Scale = m.Base * s
			if t >= 1 then
				popConn:Disconnect()
			end
		end)
	end
	TweenService:Create(light, TweenInfo.new(1.4), { Brightness = 0 }):Play()
	task.delay(1.6, function()
		core:Destroy()
	end)
	-- 3. a beat on the new machine, then back to the player
	local hold = os.clock()
	while os.clock() - hold < 1.7 do
		local k = math.clamp((os.clock() - hold) / 0.4, 0, 1)
		local j = 0.18 * (1 - k) * theme.Shake
		cam.CFrame = shot * CFrame.new(math.random() * j - j / 2, math.random() * j - j / 2, 0)
		RunService.RenderStepped:Wait()
	end
	local character = localPlayer.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local back = TweenService:Create(cam, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = CFrame.new(head.Position + Vector3.new(0, 0.4, 0)) * savedRot })
		back:Play()
		back.Completed:Wait()
	end
	cam.CameraType = if savedType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else savedType
	localPlayer:SetAttribute("InCutscene", false)
end

-- HOT MACHINES level -> evolve now (joining or Studio dev: no cutscene) or after the Upgrade window closes (cutscene)
local cutscenePending = false
local function burnLevel(): number
	local v = localPlayer:GetAttribute("Up_BurnSpeed")
	return if typeof(v) == "number" then v else 1
end
local function upgradeWindowOpen(): boolean
	local pg = localPlayer:FindFirstChild("PlayerGui")
	local gui = pg and pg:FindFirstChild("FolkUpgrade")
	return gui ~= nil and gui:IsA("ScreenGui") and gui.Enabled
end
-- the highest stage this level reaches whose assets are here (1 = v1)
local function targetStage(): number
	local level = burnLevel()
	local best = 1
	for stage, def in STAGES do
		if level >= def.Level and stage > best and stageReady(stage) then
			best = stage
		end
	end
	return best
end
local function onLevel(withCutscene: boolean)
	if cutscenePending or targetStage() <= shown then
		return
	end
	if not withCutscene then
		shown = targetStage()
		for _, p in players do
			evolve(p, shown)
		end
		return
	end
	cutscenePending = true
	task.spawn(function()
		-- wait for the window to close and the player to be in the game
		while upgradeWindowOpen() or localPlayer:GetAttribute("InMenu") == true do
			task.wait(0.1)
		end
		task.wait(0.25)
		-- read the level again now: Lv 6 and Lv 11 bought in one Upgrade visit give one shot, straight to v3
		local stage = targetStage()
		if stage > shown then
			local target: Player? = nil
			local character = localPlayer.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local best = math.huge
			for _, p in players do
				local d = if root and root:IsA("BasePart") then (p.Rig.Origin.WorldPosition - root.Position).Magnitude else 0
				if d < best then
					best, target = d, p
				end
			end
			shown = stage
			if target then
				local ok, err = pcall(cutscene, target, stage)
				if not ok then
					warn("[BurnMachineAnimator] evolution cutscene: " .. tostring(err))
					workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
					localPlayer:SetAttribute("InCutscene", false)
				end
			end
			for _, p in players do
				evolve(p, stage)
			end
		end
		cutscenePending = false
		onLevel(true) -- the level went up again while the shot played
	end)
end
localPlayer:GetAttributeChangedSignal("Up_BurnSpeed"):Connect(function()
	onLevel(true)
end)
task.defer(onLevel, false)

-- Studio only: ReplicatedStorage attribute DevReplayEvolution = true (set on this client) shows the old machine again
-- and replays the evolution shot, to review it
if RunService:IsStudio() then
	ReplicatedStorage:GetAttributeChangedSignal("DevReplayEvolution"):Connect(function()
		if ReplicatedStorage:GetAttribute("DevReplayEvolution") ~= true or cutscenePending then
			return
		end
		local stage = targetStage()
		if stage < 2 then
			return
		end
		ReplicatedStorage:SetAttribute("DevReplayEvolution", false)
		-- back to the previous stage (v1 or v2), then the shot to the current one
		local prev = stage - 1
		for _, p in players do
			if prev >= 2 then
				evolve(p, prev)
			else
				if p.Evo then
					p.Evo.Model:Destroy()
					p.Evo = nil
				end
				hideV1(p, false)
			end
		end
		shown = prev
		onLevel(true)
	end)
end
