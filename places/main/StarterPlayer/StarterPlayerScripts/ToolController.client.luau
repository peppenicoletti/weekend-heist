--!strict
-- ToolController (Agent B, 2026-11-12; final models 2026-11-13): client side of the collection tools 2-9
-- (ReplicatedStorage.Shared.Tools).
-- Input: keys 1-9 equip an owned tool (1 = Hand); gamepad DPad left/right cycles the owned tools; on touch, tapping the
--   tool slot (bottom centre) cycles them. With a tool equipped, the Hand's buttons (click / E / R2 / X) use the tool:
--   press, hold and release go to the server (ToolUse) with the camera's aim, and the server decides what is collected.
--   Client prediction (Agent A, 2026-11-13, user: the money must fly at the click): each local pulse ("Pulse") and
--   each 0.1 s of a stream ("Want") picks the items with the server's own shapes (Shared.Tools.ToolShapes), flies them
--   at once through MountainGrab (PredictPickup) and sends their slot ids; the server takes those it agrees with.
--   On touch a tap is one pulse; for the die and the vacuums a tap starts and the next tap stops.
-- Models: the user's final models (ReplicatedStorage.Assets.Tools). The die, the bill vacuum and the domino chip play
--   their own baked clips (GltfNodeAnim, data in Shared.Tools.Data): die Equip / Idle / Roll_1-6, vacuum Pronto / Avvio /
--   Aspirazione / Arresto, chip Equip / Idle / Lancio / Ritorno and, on the thrown chip, Volo / Atterraggio / Catena /
--   Limite. The electromagnet plays the user's four phases (coils charge, pulse wave on the ground, lights flash, sparks).
--   The industrial vacuum's soft hose is drawn as a beam from the nozzle (it was not rigid enough to bake).
--   Paddle, bucket and rake are static models with a short motion of their own.
-- Feel: the pickups themselves are drawn by A's MountainGrab (GrabFx: flyers, sounds, "+N"). Other players: their held
--   model (built by the server), their pulses / rolls / throws / chain waves (ToolFx), their vacuum stream (ToolStream).
-- HUD: A's HeistHud.ToolSlot shows a 3D preview and the number of the equipped tool and refills over its cooldown.
-- Rack: the TOOLS rack prompts say Buy / Equip / Equipped for this player; the display models turn slowly.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local shared = ReplicatedStorage:WaitForChild("Shared")
local LoopConfig = require(shared:WaitForChild("LoopConfig"))
local GltfNodeAnim = require(shared:WaitForChild("GltfNodeAnim"))
local toolsFolder = shared:WaitForChild("Tools")
local ToolConfig = require(toolsFolder:WaitForChild("ToolConfig"))
local ToolModels = require(toolsFolder:WaitForChild("ToolModels"))
local ToolShapes = require(toolsFolder:WaitForChild("ToolShapes"))

local HAND = LoopConfig.Upgrades.DefaultTool
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local toolUse = remotes:WaitForChild("ToolUse") :: RemoteEvent
local toolEquip = remotes:WaitForChild("ToolEquip") :: RemoteEvent
local toolFx = remotes:WaitForChild("ToolFx") :: RemoteEvent
local casino = workspace:WaitForChild("Casino")
local mountain = casino:WaitForChild("Vault"):WaitForChild("Mountain")
local soundsFolder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds")

local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
local GOLD = Color3.fromRGB(255, 205, 70)
local MAGNET_CYAN = Color3.fromRGB(95, 246, 255) -- user's magnet script colours
local MAGNET_COPPER = Color3.fromRGB(255, 150, 60)
local MAGNET_SPARK = Color3.fromRGB(255, 210, 60)
local HOSE = Color3.fromRGB(42, 41, 47) -- palette colour of the industrial vacuum's hose
local TEX_STREAK = "rbxassetid://122941700814757"
local SND = {
	WhooshA = "rbxassetid://9120711836", -- Creator Store (licensed), also used by the logo intro
	WhooshB = "rbxassetid://9120714219",
	Zap = "rbxassetid://9116274415",
}
local VIEW_SCALE = 0.48
-- viewmodel placement in camera space (bottom right); the tool points along its -Z
local VIEW: { [string]: CFrame } = {
	CroupierPaddle = CFrame.new(0.95, -0.88, -1.7) * CFrame.Angles(math.rad(-10), math.rad(-14), 0),
	CashBucket = CFrame.new(1.0, -0.2, -2.2) * CFrame.Angles(math.rad(8), math.rad(-20), 0),
	LuckyDie = CFrame.new(0.95, -0.75, -2.1) * CFrame.Angles(math.rad(15), math.rad(-25), 0),
	BillRake = CFrame.new(0.95, -1.05, -1.4) * CFrame.Angles(math.rad(-14), math.rad(-12), 0),
	BillVacuum = CFrame.new(0.9, -0.72, -2.4) * CFrame.Angles(math.rad(-2), math.rad(-10), 0),
	BandMagnet = CFrame.new(1.05, 0.05, -3.1) * CFrame.Angles(math.rad(-5), math.rad(-15), 0),
	IndustrialVacuum = CFrame.new(0.85, -0.6, -1.6) * CFrame.Angles(math.rad(-6), math.rad(-18), 0),
	DominoChip = CFrame.new(1.0, -0.9, -2.15) * CFrame.Angles(math.rad(10), math.rad(-15), 0),
}
local ACTION_TIME: { [string]: number } = { Box = 0.38, Scoop = 0.42, Strip = 0.45, Around = 0.4, Chain = 0.6 }
local GRAB_KEYS = { [Enum.KeyCode.E] = true, [Enum.KeyCode.ButtonR2] = true, [Enum.KeyCode.ButtonX] = true }
local NUMBER_KEYS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5, [Enum.KeyCode.Six] = 6, [Enum.KeyCode.Seven] = 7, [Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}
-- baked clips: which loop, which one follows another
local LOOPS: { [string]: boolean } = { Idle = true, ["1_Pronto"] = true, ["3_Aspirazione"] = true, Volo = true }
local NEXT: { [string]: string } = { Equip = "Idle", ["2_Avvio"] = "3_Aspirazione", ["4_Arresto"] = "1_Pronto", Lancio = "Ritorno", Ritorno = "Idle" }
local FIRST_CLIP: { [string]: string } = { LuckyDie = "Equip", BillVacuum = "1_Pronto", DominoChip = "Equip" }

local pileRay = RaycastParams.new()
pileRay.FilterType = Enum.RaycastFilterType.Include
pileRay.FilterDescendantsInstances = { mountain }
-- client prediction (Agent A, 2026-11-13, user: the money must fly at the click): the same shapes as the server
local toolOverlap = OverlapParams.new()
toolOverlap.FilterType = Enum.RaycastFilterType.Include
toolOverlap.FilterDescendantsInstances = { mountain }
local STREAM_TICK = 0.1 -- s between two stream predictions (the server's stream tick)
local PRESS_EARLY = 0.25 -- s: a press this early still pulses once the cooldown ends (as the server used to buffer it)

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_ToolFx"
fxFolder.Parent = workspace

local function groundBelow(at: Vector3): Vector3
	local skip: { Instance } = { fxFolder, camera }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(skip, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = skip
	local hit = workspace:Raycast(at + Vector3.new(0, 1, 0), Vector3.new(0, -14, 0), params)
	return if hit then hit.Position else at
end

----------------------------------------------------------------------------------------------------
-- State helpers
----------------------------------------------------------------------------------------------------

local currentId = HAND
local currentDef: ToolConfig.ToolDef? = nil
local currentStats: { [string]: number } = {}
local holding = false
local touchToggle = false
local localNext = 0 -- next local pulse (mirrors the server's cooldown for the instant feedback)
local actionAt = -10
local lastAimSent = 0
local lastAim = Vector3.new(0, 0, -1)
local hideFrom, hideTo = 0, 0 -- the chip leaves the hand while it flies
local pulseQueued = false -- pressed shortly before the cooldown ended: pulse when it ends
local streamCredit, streamTickAt, streamCreditAt = 0, 0, 0 -- the stream prediction's items per second (the server's credit)

-- a tool's stats with a player's upgrade levels (LoopState publishes them as Up_<UpgradeId> on every player)
local function statsOf(who: Player, id: string): { [string]: number }
	-- Studio: the ReplicatedStorage attribute DevToolLevel forces one level on every upgrade, as on the server
	local dev = if RunService:IsStudio() then ReplicatedStorage:GetAttribute("DevToolLevel") else nil
	return ToolConfig.StatsFor(id, function(upgradeId: string): number
		if typeof(dev) == "number" then
			return math.floor(dev)
		end
		local v = who:GetAttribute("Up_" .. upgradeId)
		return if typeof(v) == "number" then v else 1
	end, ToolConfig.CurrentYield()) -- co-op share of every grab, the same as the server's (2026-11-15)
end

local function owned(): { [string]: boolean }
	local set: { [string]: boolean } = { [HAND] = true }
	local raw = player:GetAttribute("ToolsOwned")
	if typeof(raw) == "string" then
		for id in raw:gmatch("[^,]+") do
			set[id] = true
		end
	end
	return set
end

-- the main menu, or a cutscene (BurnMachineAnimator's evolution shot): no tool in view, no tool input
local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true
end

-- a weapon is in the hand (WeaponSystem / WeaponController, 2026-11-16): the tool is put away and takes no input
local function weaponOut(): boolean
	return player:GetAttribute("WeaponOut") == true
end

local function alive(): (Vector3?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	local head = character and character:FindFirstChild("Head")
	return (if head and head:IsA("BasePart") then head.Position else root.Position + Vector3.new(0, 1.5, 0)), root
end

-- MountainGrab's prediction (Agent A, 2026-11-13): hides the items and flies them at once; the server's answer settles
-- them (PredictPickup, a BindableFunction on the MountainGrab script)
local predictFn: BindableFunction? = nil
local function predict(parts: { BasePart }, count: number, withRequest: boolean): ({ BasePart }, number?)
	if count < 1 or #parts == 0 then
		return {}, nil
	end
	if not predictFn then
		local scripts = player:FindFirstChild("PlayerScripts")
		local grab = scripts and scripts:FindFirstChild("MountainGrab")
		local f = grab and grab:FindFirstChild("PredictPickup")
		predictFn = if f and f:IsA("BindableFunction") then f else nil
	end
	local fn = predictFn
	if not fn then
		return {}, nil
	end
	local ok, chosen, requestId = pcall(function()
		return fn:Invoke(parts, count, withRequest)
	end)
	if not ok or typeof(chosen) ~= "table" then
		return {}, nil
	end
	return chosen, if typeof(requestId) == "number" then requestId else nil
end
local function slotIds(parts: { BasePart }): { number }
	local ids = table.create(#parts)
	for i, p in parts do
		ids[i] = p:GetAttribute("Slot") :: number
	end
	return ids
end

local function newPart(name: string, size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Transparency = transparency
	if shape then
		p.Shape = shape
	end
	p.Parent = fxFolder
	return p
end

local function fadeOut(p: BasePart, time: number, props: { [string]: any }?)
	local goal: { [string]: any } = { Transparency = 1 }
	if props then
		for k, v in props do
			goal[k] = v
		end
	end
	local t = TweenService:Create(p, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	t.Completed:Once(function()
		p:Destroy()
	end)
	t:Play()
end

----------------------------------------------------------------------------------------------------
-- Sounds
----------------------------------------------------------------------------------------------------

local sfxGroup = SoundService:FindFirstChild("SFX")
local function playSound(id: string?, source: Instance?, volume: number, speed: number, at: BasePart?)
	local sound = Instance.new("Sound")
	if source and source:IsA("Sound") then
		sound.SoundId = source.SoundId
	elseif id then
		sound.SoundId = id
	else
		return
	end
	sound.Volume = volume
	sound.PlaybackSpeed = speed * (0.96 + math.random() * 0.08)
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		sound.SoundGroup = sfxGroup
	end
	if at then
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 8
		sound.RollOffMaxDistance = 70
		sound.Parent = at
	else
		sound.Parent = SoundService
	end
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(6, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

local function toolSound(def: ToolConfig.ToolDef, at: BasePart?)
	local v = if at then 0.6 else 1
	if def.Id == "CroupierPaddle" then
		playSound(SND.WhooshA, nil, 0.35 * v, 1.15, at)
	elseif def.Id == "CashBucket" then
		playSound(SND.WhooshB, nil, 0.35 * v, 0.8, at)
	elseif def.Id == "BillRake" then
		playSound(SND.WhooshA, nil, 0.4 * v, 0.72, at)
	elseif def.Id == "BandMagnet" then
		playSound(SND.Zap, nil, 0.3 * v, 0.85, at)
	elseif def.Id == "DominoChip" then
		playSound(SND.WhooshB, nil, 0.35 * v, 1.25, at)
	end
end

local function diceSound(at: BasePart?)
	local clink = soundsFolder:FindFirstChild("GrabClink")
	playSound(nil, clink, if at then 0.35 else 0.55, 0.55, at)
	task.delay(0.07, playSound, nil, clink, if at then 0.3 else 0.45, 0.62, at)
end

-- the vacuums' running sound (a coin loop, pitched by the tool), own only
local streamLoop: Sound? = nil
local function setStreamSound(on: boolean, def: ToolConfig.ToolDef?)
	if on and not streamLoop then
		local src = soundsFolder:FindFirstChild("MachineCoinsLoop")
		if src and src:IsA("Sound") then
			local s = Instance.new("Sound")
			s.SoundId = src.SoundId
			s.Looped = true
			s.Volume = 0.22
			s.PlaybackSpeed = if def and def.Id == "IndustrialVacuum" then 1.25 else 1.05
			if sfxGroup and sfxGroup:IsA("SoundGroup") then
				s.SoundGroup = sfxGroup
			end
			s.Parent = SoundService
			s:Play()
			streamLoop = s
		end
	elseif not on and streamLoop then
		local s = streamLoop
		streamLoop = nil
		local t = TweenService:Create(s, TweenInfo.new(0.25), { Volume = 0 })
		t.Completed:Once(function()
			s:Destroy()
		end)
		t:Play()
	end
end

----------------------------------------------------------------------------------------------------
-- Baked clips (GltfNodeAnim): one player per animated model copy
----------------------------------------------------------------------------------------------------

type ClipPlayer = { Anim: any, Rig: any, Pose: any, A: any, B: any, Clip: string?, T: number, Prev: string?, PrevT: number, Fade: number, Speed: number? }
local animCache: { [string]: any } = {}
local function animFor(id: string): any?
	local cached = animCache[id]
	if cached ~= nil then
		return if cached then cached else nil
	end
	local data = ToolModels.DataFor(id)
	local ok, a = false, nil
	if data then
		ok, a = pcall(GltfNodeAnim.new, data)
	end
	animCache[id] = if ok and a then a else false
	return if ok then a else nil
end

local function newPlayer(model: Model, id: string): ClipPlayer?
	local a = animFor(id)
	if not a then
		return nil
	end
	local rig = a.BuildRig(model)
	if not rig then
		return nil
	end
	return { Anim = a, Rig = rig, Pose = a.NewPose(), A = a.NewPose(), B = a.NewPose(), Clip = nil, T = 0, Prev = nil, PrevT = 0, Fade = 1 }
end

-- speed: a quicker clip when the next action comes sooner than the clip lasts (Agent A, 2026-11-13: maxed tools)
local function play(p: ClipPlayer?, clip: string?, speed: number?)
	if not p or not clip or not p.Anim.Clips[clip] then
		return
	end
	if p.Clip == clip and LOOPS[clip] then
		return
	end
	p.Prev, p.PrevT = p.Clip, p.T
	p.Clip, p.T = clip, 0
	p.Fade = if p.Prev then 0 else 1
	p.Speed = speed or 1
end

-- advances the clip(s) and places the rig's parts (the model's PrimaryPart must already be where it belongs)
local function stepPlayer(p: ClipPlayer, dt: number)
	local clips = p.Anim.Clips
	if p.Clip then
		local d = clips[p.Clip].Duration
		p.T += dt * (p.Speed or 1)
		if LOOPS[p.Clip] then
			if d > 0 then
				p.T %= d
			end
		elseif p.T >= d then
			p.T = d
			local nxt = NEXT[p.Clip]
			if nxt and clips[nxt] then
				play(p, nxt)
			end
		end
	end
	if p.Prev and p.Fade < 1 then
		local d = clips[p.Prev].Duration
		p.PrevT = if LOOPS[p.Prev] and d > 0 then (p.PrevT + dt) % d else math.min(p.PrevT + dt, d)
		p.Fade = math.min(1, p.Fade + dt / 0.12)
	end
	local a = p.Anim
	if p.Clip then
		a.Sample(p.A, p.Clip, p.T)
		if p.Prev and p.Fade < 1 then
			a.Sample(p.B, p.Prev, p.PrevT)
			a.Blend(p.B, p.A, p.Fade, p.Pose)
		else
			a.CopyPose(p.A, p.Pose)
		end
	else
		a.ResetPose(p.Pose)
	end
	a.Apply(p.Rig, p.Pose)
end

----------------------------------------------------------------------------------------------------
-- Effects (shared by own and other players' tools)
----------------------------------------------------------------------------------------------------

-- a flat ring of neon dots that goes from `from` to `to` radius (pull: shrinking, impact: growing)
local function ring(centre: Vector3, from: number, to: number, time: number, color: Color3, dots: number?)
	local n = dots or 24
	local partsList: { BasePart } = {}
	for i = 1, n do
		partsList[i] = newPart("RingDot", Vector3.new(0.35, 0.35, 0.35), CFrame.new(centre), color, 0.1, Enum.PartType.Ball)
	end
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - start) / time, 0, 1)
		local r = from + (to - from) * (1 - (1 - t) ^ 2)
		for i, p in partsList do
			local a = i / n * math.pi * 2 + t * 1.5
			p.CFrame = CFrame.new(centre + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
			p.Transparency = 0.1 + 0.9 * t
		end
		if t >= 1 then
			conn:Disconnect()
			for _, p in partsList do
				p:Destroy()
			end
		end
	end)
end

local function flashDisc(at: Vector3, diameter: number, color: Color3, time: number)
	local p = newPart("Flash", Vector3.new(0.15, diameter * 0.4, diameter * 0.4), CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)), color, 0.15, Enum.PartType.Cylinder)
	fadeOut(p, time, { Size = Vector3.new(0.15, diameter, diameter) })
end

-- the electromagnet (user's 02_MagneteController phases): coils charge and glow, cyan lights flash, gold sparks at the
-- poles. Works on the own viewmodel and on another player's held model (same part names).
type MagnetParts = { Coils: { BasePart }, CoilColor: { Color3 }, Lights: { BasePart }, LightColor: { Color3 }, Sparks: { ParticleEmitter } }
local magnetCache: { [Model]: MagnetParts } = setmetatable({}, { __mode = "k" }) :: any
local function magnetParts(model: Model): MagnetParts
	local m = magnetCache[model]
	if m then
		return m
	end
	m = { Coils = {}, CoilColor = {}, Lights = {}, LightColor = {}, Sparks = {} }
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d.Name:match("^Bobina_%a_%d") then
				table.insert(m.Coils, d)
				table.insert(m.CoilColor, d.Color)
			elseif d.Name:match("^Luce_") then
				table.insert(m.Lights, d)
				table.insert(m.LightColor, d.Color)
			elseif d.Name == "Polo_S" or d.Name == "Polo_D" then
				local a = Instance.new("Attachment")
				a.Name = "Punta"
				a.Position = Vector3.new(0, -d.Size.Y / 2, 0)
				a.Parent = d
				local fx = Instance.new("ParticleEmitter")
				fx.Enabled = false
				fx.Color = ColorSequence.new(MAGNET_SPARK)
				fx.LightEmission = 1
				fx.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0) })
				fx.Lifetime = NumberRange.new(0.35, 0.6)
				fx.Speed = NumberRange.new(3, 7)
				fx.SpreadAngle = Vector2.new(180, 180)
				fx.Drag = 3
				fx.Acceleration = Vector3.new(0, -12, 0)
				fx.Parent = a
				table.insert(m.Sparks, fx)
			end
		end
	end
	magnetCache[model] = m
	return m
end
local function magnetPulse(model: Model?)
	if not model or not model.Parent then
		return
	end
	local m = magnetParts(model)
	for i, coil in m.Coils do
		coil.Material = Enum.Material.Neon
		TweenService:Create(coil, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Color = MAGNET_COPPER }):Play()
		task.delay(0.55, function()
			if coil.Parent then
				local t = TweenService:Create(coil, TweenInfo.new(0.5), { Color = m.CoilColor[i] })
				t.Completed:Once(function()
					coil.Material = Enum.Material.SmoothPlastic
				end)
				t:Play()
			end
		end)
	end
	task.delay(0.18, function()
		for i, light in m.Lights do
			if light.Parent then
				light.Color = Color3.new(1, 1, 1)
				TweenService:Create(light, TweenInfo.new(0.35), { Color = m.LightColor[i] }):Play()
			end
		end
		for _, fx in m.Sparks do
			if fx.Parent then
				fx:Emit(10)
			end
		end
	end)
end

-- the area of one pulse, drawn where the server measures it (eye = head, aim = camera direction)
local function drawArea(def: ToolConfig.ToolDef, s: { [string]: number }, eye: Vector3, aim: Vector3, hit: Vector3?, root: BasePart?)
	local color = def.Color:Lerp(Color3.new(1, 1, 1), 0.35)
	if def.Shape == "Box" then
		-- the paddle's blade sweeps from the far edge to the near edge
		local frame = CFrame.lookAt(eye, eye + aim)
		local blade = newPart("Sweep", Vector3.new(s.Width, 0.2, 0.35), frame * CFrame.new(0, -s.Height * 0.15, -s.Reach), GOLD, 0.25)
		local slab = newPart("SweepArea", Vector3.new(s.Width, 0.1, s.Reach), frame * CFrame.new(0, -s.Height * 0.2, -s.Reach / 2), color, 0.75)
		TweenService:Create(blade, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = frame * CFrame.new(0, -s.Height * 0.15, -0.8) }):Play()
		fadeOut(blade, 0.42)
		fadeOut(slab, 0.35)
	elseif def.Shape == "Scoop" then
		if hit then
			local ball = newPart("Scoop", Vector3.new(1, 1, 1) * s.Radius * 2, CFrame.new(hit), color, 0.7, Enum.PartType.Ball)
			fadeOut(ball, 0.35, { Size = Vector3.new(0.5, 0.5, 0.5) })
			flashDisc(hit, s.Radius * 2, GOLD, 0.3)
		end
	elseif def.Shape == "Strip" then
		-- rake marks on the pile along the strip, drawn far to near
		local flat = Vector3.new(aim.X, 0, aim.Z)
		if flat.Magnitude < 0.2 then
			flat = if root then Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z) else Vector3.new(0, 0, -1)
		end
		flat = flat.Unit
		local marks = 7
		for k = marks, 1, -1 do
			local d = k / marks * s.Reach
			local above = eye + flat * d + Vector3.new(0, s.Up + 2, 0)
			local result = workspace:Raycast(above, Vector3.new(0, -(s.Up + s.Down + 4), 0), pileRay)
			local y = if result then result.Position.Y + 0.15 else eye.Y - 2.5
			task.delay((marks - k) * 0.04, function()
				local bar = newPart("RakeMark", Vector3.new(s.Width, 0.12, 0.45), CFrame.lookAt(Vector3.new(above.X, y, above.Z), Vector3.new(above.X, y, above.Z) + flat), color, 0.2)
				fadeOut(bar, 0.4)
			end)
		end
	elseif def.Shape == "Around" then
		-- the electromagnet's pulse (user's design): a cyan wave on the ground grows to the radius, then the bands are pulled in
		local c = groundBelow(if root then root.Position else eye - Vector3.new(0, 1.5, 0))
		for _, layer in { { Enum.Material.Neon, 0.55, 0.12 }, { Enum.Material.ForceField, 0, 0.3 } } do
			local disc = newPart("MagnetWave", Vector3.new(layer[3] :: number, 1, 1), CFrame.new(c + Vector3.new(0, (layer[3] :: number) / 2 + 0.03, 0)) * CFrame.Angles(0, 0, math.rad(90)), MAGNET_CYAN, layer[2] :: number, Enum.PartType.Cylinder)
			disc.Material = layer[1] :: Enum.Material
			local t = TweenService:Create(disc, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(layer[3] :: number, s.Radius * 2, s.Radius * 2), Transparency = 1 })
			t.Completed:Once(function()
				disc:Destroy()
			end)
			t:Play()
		end
		task.delay(0.3, ring, c + Vector3.new(0, 1, 0), s.Radius, 1, 0.45, MAGNET_CYAN, 24)
	end
end

-- streams: suction lines from the cone's far edge into the nozzle
type Stream = { Beams: { Beam }, Far: { Attachment }, Angles: { Vector2 } }
local function newStream(tip: Attachment, color: Color3): Stream
	local st: Stream = { Beams = {}, Far = {}, Angles = {} }
	local spread = { Vector2.new(0, 0), Vector2.new(0.8, 0.4), Vector2.new(-0.8, 0.4), Vector2.new(0.4, -0.8), Vector2.new(-0.4, -0.8) }
	for i, a in spread do
		local far = Instance.new("Attachment")
		far.Name = "WH_StreamFar"
		far.Parent = workspace.Terrain
		local beam = Instance.new("Beam")
		beam.Attachment0 = far
		beam.Attachment1 = tip
		beam.Texture = TEX_STREAK
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 2.5
		beam.TextureSpeed = 2.2 + i * 0.25
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Width0 = 1.8
		beam.Width1 = 0.15
		beam.Brightness = 2.5
		beam.FaceCamera = true
		beam.Color = ColorSequence.new(color, Color3.fromRGB(160, 255, 190))
		beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.35), NumberSequenceKeypoint.new(1, 0.05) })
		beam.Parent = far
		table.insert(st.Beams, beam)
		table.insert(st.Far, far)
		table.insert(st.Angles, a)
	end
	return st
end
local function updateStream(st: Stream, eye: Vector3, aim: Vector3, s: { [string]: number })
	local frame = CFrame.lookAt(eye, eye + aim)
	local spread = math.tan(math.rad(s.Angle)) * s.Reach * 0.85
	local wobble = os.clock() * 3
	for i, far in st.Far do
		local a = st.Angles[i]
		local x = a.X * spread + math.sin(wobble + i) * 0.3
		local y = a.Y * spread + math.cos(wobble * 1.3 + i) * 0.3
		far.WorldPosition = (frame * CFrame.new(x, y, -s.Reach)).Position
	end
end
local function dropStream(st: Stream?)
	if st then
		for _, far in st.Far do
			far:Destroy()
		end
	end
end

-- Domino Chip: the thrown chip (the user's chip, bigger) flies on an arc playing Volo, lands with Atterraggio, plays
-- Catena on every chain wave of its thrower and Limite once the waves stop
type Flight = { Player: ClipPlayer?, LastWave: number, Limited: boolean }
local flights: { [Player]: { [number]: Flight } } = {} -- per thrower, per chip (DOUBLE CHIP throws two)
local function throwChip(from: Vector3, to: Vector3, time: number, hitPile: boolean, who: Player?, chipIndex: number?)
	local k = chipIndex or 1
	local chip = ToolModels.BuildProjectile("DominoChip")
	if not chip or not chip.PrimaryPart then
		return
	end
	chip.Parent = fxFolder
	local handle = chip.PrimaryPart :: BasePart
	local tipA = handle:FindFirstChild("Tip")
	local tipLocal = if tipA and tipA:IsA("Attachment") then tipA.Position else Vector3.zero
	local cp = newPlayer(chip, "DominoChip")
	play(cp, "Volo")
	local flight: Flight = { Player = cp, LastWave = 0, Limited = false }
	local dir = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	dir = if dir.Magnitude > 0.1 then dir.Unit else Vector3.new(0, 0, -1)
	local face = CFrame.lookAt(Vector3.zero, dir)
	local start = os.clock()
	local height = 2 + (to - from).Magnitude * 0.18
	local landed, landAt = false, 0
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		local t = math.clamp((now - start) / time, 0, 1)
		local pos = if landed then to + Vector3.new(0, 0.15, 0) else from:Lerp(to, t) + Vector3.new(0, math.sin(t * math.pi) * height, 0)
		local cf = CFrame.new(pos) * face * CFrame.new(-tipLocal)
		if cp then
			handle.CFrame = cf
			stepPlayer(cp, dt)
		else
			chip:PivotTo(cf * CFrame.Angles(0, 0, t * 14))
		end
		if not landed and t >= 1 then
			landed, landAt = true, now
			play(cp, "Atterraggio")
			if hitPile then
				ring(to + Vector3.new(0, 0.3, 0), 0.8, 4.5, 0.4, GOLD, 22)
				flashDisc(to + Vector3.new(0, 0.2, 0), 4, Color3.fromRGB(255, 80, 90), 0.35)
			end
			local clink = soundsFolder:FindFirstChild("GrabClink")
			local here = newPart("ChipSound", Vector3.new(0.2, 0.2, 0.2), CFrame.new(to), GOLD, 1)
			playSound(nil, clink, 0.6, 0.5, here)
			task.delay(2, function()
				here:Destroy()
			end)
			if who and hitPile then
				local list = flights[who] or {}
				flights[who] = list
				list[k] = flight
			end
		end
		if landed then
			if flight.LastWave > 0 and not flight.Limited and now - flight.LastWave > 0.4 then
				flight.Limited = true
				play(cp, "Limite")
			end
			local last = math.max(landAt + 0.8, flight.LastWave)
			if now - last > 1.1 then
				conn:Disconnect()
				local mine = if who then flights[who] else nil
				if mine and mine[k] == flight then
					mine[k] = nil
				end
				for _, d in chip:GetDescendants() do
					if d:IsA("BasePart") then
						TweenService:Create(d, TweenInfo.new(0.35), { Transparency = 1 }):Play()
					end
				end
				task.delay(0.4, function()
					chip:Destroy()
				end)
			end
		end
	end)
end

local function waveFlashes(positions: { any }, wave: number)
	local color = if wave % 2 == 0 then GOLD else Color3.fromRGB(255, 90, 100)
	for i, pos in positions do
		if i > 24 then
			break
		end
		if typeof(pos) == "Vector3" then
			flashDisc(pos + Vector3.new(0, 0.35, 0), 1.8, color, 0.32)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Die number for other players (3D UI above their held die)
----------------------------------------------------------------------------------------------------

local ROLL_COLORS = {
	Color3.fromRGB(235, 235, 235), Color3.fromRGB(235, 235, 235), GOLD, GOLD,
	Color3.fromRGB(120, 255, 160), Color3.fromRGB(110, 230, 255),
}
local function showRoll(adornee: BasePart?, roll: number, roll2: number?)
	if not adornee then
		return
	end
	local gui = adornee:FindFirstChild("WH_DieRoll") :: BillboardGui?
	if not gui then
		local g = Instance.new("BillboardGui")
		g.Name = "WH_DieRoll"
		g.Adornee = adornee
		g.LightInfluence = 0
		g.MaxDistance = 90
		g.Size = UDim2.fromScale(3, 3)
		g.StudsOffset = Vector3.new(0, 1.8, 0)
		local label = Instance.new("TextLabel")
		label.Name = "Roll"
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.FontFace = FONT
		label.TextScaled = true
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 4
		stroke.Color = Color3.fromRGB(40, 10, 15)
		stroke.Parent = label
		Instance.new("UIScale").Parent = label
		label.Parent = g
		g.Parent = adornee
		gui = g
	end
	local label = (gui :: BillboardGui):FindFirstChild("Roll") :: TextLabel
	label.Text = if roll2 then roll .. " + " .. roll2 else tostring(roll)
	label.TextColor3 = ROLL_COLORS[if roll2 then math.ceil((roll + roll2) / 2) else roll] or GOLD
	local scale = label:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = if roll >= 5 then 1.7 else 1.4
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

----------------------------------------------------------------------------------------------------
-- Viewmodel (own tool in first person)
----------------------------------------------------------------------------------------------------

local viewModel: Model? = nil
local viewTip: Attachment? = nil
local viewFocus: BasePart? = nil -- the die's core (the rolled number floats above it)
local viewPlayer: ClipPlayer? = nil
local view2Model: Model? = nil -- the second die / chip (DOUBLE DIE / DOUBLE CHIP), in the left hand
local view2Player: ClipPlayer? = nil
local view2Tip: Attachment? = nil
local hoseEnd: Attachment? = nil
local hoseBeam: Beam? = nil
local ownStream: Stream? = nil
local rng = Random.new()

local function clearView()
	if viewModel then
		viewModel:Destroy()
		viewModel = nil
	end
	viewTip, viewFocus, viewPlayer = nil, nil, nil
	if view2Model then
		view2Model:Destroy()
	end
	view2Model, view2Player, view2Tip = nil, nil, nil
	if hoseEnd then
		hoseEnd:Destroy()
		hoseEnd, hoseBeam = nil, nil
	end
	dropStream(ownStream)
	ownStream = nil
	setStreamSound(false)
end

local function buildView(id: string)
	clearView()
	local def = ToolConfig.ById[id]
	if not def then
		return
	end
	local model = ToolModels.Build(id, VIEW_SCALE)
	if not model then
		return
	end
	model.Name = "WH_ToolView"
	model.Parent = camera
	viewModel = model
	local tip = model:FindFirstChild("Tip", true)
	viewTip = if tip and tip:IsA("Attachment") then tip else nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name:match("^core") then
			viewFocus = d
			break
		end
	end
	viewPlayer = newPlayer(model, id)
	play(viewPlayer, FIRST_CLIP[id])
	-- DOUBLE DIE / DOUBLE CHIP (user 2026-11-13): a second one in the left hand
	if (id == "LuckyDie" and (currentStats.Dice or 1) >= 2) or (id == "DominoChip" and (currentStats.Chips or 1) >= 2) then
		local second = ToolModels.Build(id, VIEW_SCALE)
		if second then
			second.Name = "WH_ToolView2"
			second.Parent = camera
			view2Model = second
			local t2 = second:FindFirstChild("Tip", true)
			view2Tip = if t2 and t2:IsA("Attachment") then t2 else nil
			view2Player = newPlayer(second, id)
			play(view2Player, FIRST_CLIP[id])
		end
	end
	-- the industrial vacuum: its hose runs from the nozzle down to the backpack (behind the camera)
	local hoseIn = model:FindFirstChild("HoseIn", true)
	if hoseIn and hoseIn:IsA("Attachment") then
		local e = Instance.new("Attachment")
		e.Name = "WH_HoseEnd"
		e.Parent = workspace.Terrain
		local beam = Instance.new("Beam")
		beam.Attachment0 = hoseIn
		beam.Attachment1 = e
		beam.Color = ColorSequence.new(HOSE)
		beam.Width0 = 0.17
		beam.Width1 = 0.3
		beam.Segments = 20
		beam.CurveSize0 = -0.6
		beam.CurveSize1 = 0.8
		beam.FaceCamera = true
		beam.LightInfluence = 1
		beam.Transparency = NumberSequence.new(0)
		beam.Parent = e
		hoseEnd, hoseBeam = e, beam
	end
end

-- short motions of the static tools (the baked ones play their clips instead)
local function actionCF(def: ToolConfig.ToolDef, t: number): CFrame
	local s = math.sin(t * math.pi)
	if def.Shape == "Box" then
		return CFrame.new(-0.25 * s, 0, 0.45 * s) * CFrame.Angles(0, math.rad(40) * math.sin(t * math.pi * 2) * (1 - t), 0)
	elseif def.Shape == "Scoop" then
		return CFrame.new(0, -0.15 * s, -0.35 * s) * CFrame.Angles(math.rad(-45) * s, 0, 0)
	elseif def.Shape == "Strip" then
		return CFrame.new(0, -0.1 * s, -0.8 * math.sin(t * math.pi)) * CFrame.Angles(math.rad(-10) * s, 0, 0)
	elseif def.Shape == "Around" then
		-- the magnet charges and shakes (user's phase 1), then kicks with the pulse
		local j = if t < 0.45 then 0.025 * (t / 0.45) else 0.025 * (1 - t)
		return CFrame.new(rng:NextNumber(-j, j), rng:NextNumber(-j, j), -0.3 * s) * CFrame.Angles(math.rad(8) * s, 0, 0)
	end
	return CFrame.identity
end

----------------------------------------------------------------------------------------------------
-- HUD slot preview, cooldown fill, toast
----------------------------------------------------------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")
local slotStage: Frame? = nil
local slotIcon: ImageLabel? = nil
local slotFill: Frame? = nil
local preview: ViewportFrame? = nil
local badge: TextLabel? = nil
local fillTween: Tween? = nil

local function findSlot()
	local hud = playerGui:FindFirstChild("HeistHud")
	local slot = hud and hud:FindFirstChild("ToolSlot")
	local stage = slot and slot:FindFirstChild("Stage")
	if not stage or not stage:IsA("Frame") then
		return
	end
	slotStage = stage
	local icon = stage:FindFirstChild("Icon")
	slotIcon = if icon and icon:IsA("ImageLabel") then icon else nil
	local box = stage:FindFirstChild("Slot")
	local fill = box and box:FindFirstChild("Fill")
	slotFill = if fill and fill:IsA("Frame") then fill else nil
	local vp = stage:FindFirstChild("WH_ToolPreview")
	if not vp then
		local v = Instance.new("ViewportFrame")
		v.Name = "WH_ToolPreview"
		v.BackgroundTransparency = 1
		v.AnchorPoint = Vector2.new(0.5, 0.5)
		v.Position = UDim2.fromScale(0.5, 0.5)
		v.Size = UDim2.fromOffset(84, 84)
		v.ZIndex = 5
		v.Ambient = Color3.fromRGB(170, 170, 180)
		v.LightColor = Color3.fromRGB(255, 250, 240)
		v.LightDirection = Vector3.new(-1, -1.5, -1)
		v.Visible = false
		local cam = Instance.new("Camera")
		cam.FieldOfView = 35
		cam.Parent = v
		v.CurrentCamera = cam
		v.Parent = stage
		vp = v
	end
	preview = vp :: ViewportFrame
	local b = stage:FindFirstChild("WH_ToolNumber")
	if not b then
		local t = Instance.new("TextLabel")
		t.Name = "WH_ToolNumber"
		t.BackgroundTransparency = 1
		t.Position = UDim2.new(0.5, -46, 0.5, -48)
		t.Size = UDim2.fromOffset(26, 26)
		t.ZIndex = 6
		t.FontFace = FONT
		t.TextScaled = true
		t.TextColor3 = Color3.new(1, 1, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 2
		stroke.Parent = t
		t.Parent = stage
		b = t
	end
	badge = b :: TextLabel
end

local function refreshSlot()
	if not slotStage or not slotStage.Parent then
		findSlot()
	end
	local def = currentDef
	if slotIcon then
		slotIcon.Visible = def == nil
	end
	if badge then
		badge.Text = if def then tostring(def.Number) else "1"
	end
	local vp = preview
	if not vp then
		return
	end
	for _, c in vp:GetChildren() do
		if c:IsA("Model") then
			c:Destroy()
		end
	end
	vp.Visible = def ~= nil
	if def then
		local model = ToolModels.Build(def.Id)
		if model then
			model.Parent = vp
			local cf, size = model:GetBoundingBox()
			local cam = vp.CurrentCamera
			if cam then
				local dir = Vector3.new(1.1, 0.8, -1).Unit
				cam.CFrame = CFrame.lookAt(cf.Position + dir * (size.Magnitude * 1.55), cf.Position)
			end
		end
	end
	if slotFill and def then
		if fillTween then
			fillTween:Cancel()
		end
		slotFill.Size = UDim2.fromScale(1, 1)
	end
end

local function refillSlot(time: number)
	if not slotFill or not slotFill.Parent then
		findSlot()
	end
	local fill = slotFill
	if not fill then
		return
	end
	if fillTween then
		fillTween:Cancel()
	end
	fill.Size = UDim2.fromScale(1, 0)
	local t = TweenService:Create(fill, TweenInfo.new(math.max(0.1, time), Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
	fillTween = t
	t:Play()
end

local toastGui = Instance.new("ScreenGui")
toastGui.Name = "WH_ToolToast"
toastGui.ResetOnSpawn = false
toastGui.IgnoreGuiInset = true
toastGui.DisplayOrder = 6
local toast = Instance.new("TextLabel")
toast.BackgroundTransparency = 1
toast.AnchorPoint = Vector2.new(0.5, 1)
toast.Position = UDim2.new(0.5, 0, 1, -142)
toast.Size = UDim2.fromOffset(560, 30)
toast.FontFace = FONT
toast.TextScaled = true
toast.TextColor3 = Color3.new(1, 1, 1)
toast.TextTransparency = 1
local toastStroke = Instance.new("UIStroke")
toastStroke.Thickness = 2.5
toastStroke.Transparency = 1
toastStroke.Parent = toast
toast.Parent = toastGui
toastGui.Parent = playerGui

-- own die: the rolled number floats just above the viewmodel die (screen label that follows it every frame)
local rollLabel = Instance.new("TextLabel")
rollLabel.Name = "DieRoll"
rollLabel.BackgroundTransparency = 1
rollLabel.AnchorPoint = Vector2.new(0.5, 0.5)
rollLabel.Size = UDim2.fromOffset(96, 96)
rollLabel.FontFace = FONT
rollLabel.TextScaled = true
rollLabel.TextColor3 = GOLD
rollLabel.Visible = false
local rollStroke = Instance.new("UIStroke")
rollStroke.Thickness = 4
rollStroke.Color = Color3.fromRGB(40, 10, 15)
rollStroke.Parent = rollLabel
local rollScale = Instance.new("UIScale")
rollScale.Parent = rollLabel
rollLabel.Parent = toastGui
local function showOwnRoll(roll: number, roll2: number?)
	rollLabel.Text = if roll2 then roll .. " + " .. roll2 else tostring(roll)
	rollLabel.Size = UDim2.fromOffset(if roll2 then 190 else 96, 96)
	rollLabel.TextColor3 = ROLL_COLORS[if roll2 then math.ceil((roll + roll2) / 2) else roll] or GOLD
	rollLabel.Visible = true
	rollScale.Scale = if roll >= 5 then 1.7 else 1.4
	TweenService:Create(rollScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- the own roll: the label and the Roll_N clip(s), sped up so a clip ends before the next roll (Agent A, 2026-11-13: the
-- 0.5 s clip was cut by the maxed die's 0.3 s rolls)
local function showRollAnim(roll: number, roll2: number?)
	showOwnRoll(roll, roll2)
	local clip = viewPlayer and viewPlayer.Anim.Clips["Roll_" .. roll]
	local length = if clip then clip.Duration else 0.5
	local speed = math.max(1, length / math.max(0.1, (currentStats.Interval or length) * 0.95))
	play(viewPlayer, "Roll_" .. roll, speed)
	if roll2 then
		play(view2Player, "Roll_" .. roll2, speed)
	end
end

local toastSeq = 0
local function showToast(text: string, color: Color3?)
	toastSeq += 1
	local seq = toastSeq
	toast.Text = text
	toast.TextColor3 = color or Color3.new(1, 1, 1)
	toast.TextTransparency = 0
	toastStroke.Transparency = 0
	task.delay(1.6, function()
		if seq == toastSeq then
			TweenService:Create(toast, TweenInfo.new(0.35), { TextTransparency = 1 }):Play()
			TweenService:Create(toastStroke, TweenInfo.new(0.35), { Transparency = 1 }):Play()
		end
	end)
end

----------------------------------------------------------------------------------------------------
-- Hold pose (the default "toolnone" arm pose, so other players see the tool held up)
----------------------------------------------------------------------------------------------------

local holdTrack: AnimationTrack? = nil
local function setHoldPose(on: boolean)
	if holdTrack then
		holdTrack:Stop(0.15)
		holdTrack = nil
	end
	if not on then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local id = "rbxassetid://507768375"
	local animate = character and character:FindFirstChild("Animate")
	local folder = animate and animate:FindFirstChild("toolnone")
	local anim = folder and folder:FindFirstChildWhichIsA("Animation")
	if anim and anim.AnimationId ~= "" then
		id = anim.AnimationId
	end
	local a = Instance.new("Animation")
	a.AnimationId = id
	local ok, track = pcall(function()
		return animator:LoadAnimation(a)
	end)
	if ok and track then
		track.Priority = Enum.AnimationPriority.Action
		track.Looped = true
		track:Play(0.15)
		holdTrack = track
	end
end

----------------------------------------------------------------------------------------------------
-- Equipping
----------------------------------------------------------------------------------------------------

local function release()
	streamCredit = 0
	local was = holding
	if holding then
		holding = false
		touchToggle = false
		toolUse:FireServer("Release", camera.CFrame.LookVector)
	end
	if ownStream then
		dropStream(ownStream)
		ownStream = nil
	end
	setStreamSound(false)
	if was and currentDef then
		if currentDef.Id == "BillVacuum" then
			play(viewPlayer, "4_Arresto")
		elseif currentDef.Id == "LuckyDie" then
			task.delay(0.7, function()
				if not holding and currentDef and currentDef.Id == "LuckyDie" then
					play(viewPlayer, "Idle")
					play(view2Player, "Idle")
				end
			end)
		end
	end
end

local function onToolChanged()
	local id = player:GetAttribute("Tool")
	release()
	currentId = if typeof(id) == "string" then id else HAND
	currentDef = ToolConfig.ById[currentId]
	currentStats = if currentDef then statsOf(player, currentId) else {}
	holding = false
	touchToggle = false
	-- localNext is kept (Agent A, 2026-11-13): the server's cooldown is per player, not per tool, so a pulse right after a
	-- switch would be predicted, refused and put back
	pulseQueued = false
	streamCredit = 0
	hideFrom, hideTo = 0, 0
	rollLabel.Visible = false
	if currentDef and not weaponOut() then
		buildView(currentId)
	else
		clearView()
	end
	refreshSlot()
	setHoldPose(currentDef ~= nil and not weaponOut())
	if currentDef then
		showToast(string.format("%d  %s", currentDef.Number, currentDef.Name), GOLD)
	elseif not inMenu() then
		showToast("1  HAND", Color3.new(1, 1, 1))
	end
end

local function requestEquip(n: number)
	if inMenu() then
		return
	end
	if n == 1 then
		if currentId ~= HAND then
			toolEquip:FireServer(1)
		end
		return
	end
	local def = ToolConfig.ByNumber[n]
	if not def then
		return
	end
	if not owned()[def.Id] then
		showToast(string.format("%d  %s: buy it at the TOOLS rack (%d tokens)", def.Number, def.Name, def.Cost), Color3.fromRGB(255, 170, 170))
		return
	end
	if def.Id ~= currentId then
		toolEquip:FireServer(n)
	end
end

local function cycle(step: number)
	local set = owned()
	local list = { 1 }
	for _, def in ToolConfig.Tools do
		if set[def.Id] then
			table.insert(list, def.Number)
		end
	end
	local cur = if currentDef then currentDef.Number else 1
	local index = table.find(list, cur) or 1
	local nextIndex = (index - 1 + step) % #list + 1
	requestEquip(list[nextIndex])
end

----------------------------------------------------------------------------------------------------
-- Using
----------------------------------------------------------------------------------------------------

-- Pre-rolled dice (Agent A, 2026-11-13): the server tells us the next pairs (attributes DiceNext, r1 * 10 + r2, and
-- DiceIndex), so the roll, its clip and every item it takes show at the click; the server's answer only confirms them.
local diceSent: { number } = {} -- send times of our dice pulses the server has not used yet
local diceShown: { number } = {} -- the pairs shown at the click, oldest first, waiting for the server's roll
local diceIndexSeen = (player:GetAttribute("DiceIndex") :: number?) or 1
player:GetAttributeChangedSignal("DiceIndex"):Connect(function()
	local now = (player:GetAttribute("DiceIndex") :: number?) or 1
	for _ = 1, math.max(0, now - diceIndexSeen) do
		table.remove(diceSent, 1)
	end
	diceIndexSeen = now
end)
local function nextDice(): number?
	local t = os.clock()
	while diceSent[1] and t - diceSent[1] > 2 do
		table.remove(diceSent, 1) -- never used: the server refused that pulse
	end
	local list = string.split(tostring(player:GetAttribute("DiceNext") or ""), " ")
	return tonumber(list[#diceSent + 1])
end

local function localPulse()
	local def = currentDef
	if not def or def.Mode == "Stream" then
		return
	end
	local now = os.clock()
	if now < localNext then
		return
	end
	local period = currentStats.Cooldown or currentStats.Interval or 1
	localNext = now + period
	actionAt = now
	refillSlot(period)
	local eye, root = alive()
	if not eye then
		return
	end
	local aim = camera.CFrame.LookVector
	-- client prediction (Agent A, 2026-11-13, user: the money must fly at the click): this pulse's items (the same
	-- shape as the server's) fly now; the server takes exactly these if its own selection agrees, or they go back
	local picks: { BasePart } = {}
	local requestId: number? = nil
	local diceCode: number? = nil
	local point: Vector3? = nil -- where a "Scoop" aim hit the pile: the server centres its shape there too (Agent A)
	if (def.Mode == "Pulse" or def.Mode == "Dice") and root then
		local parts, at = ToolShapes.Select(def.Shape, currentStats, eye, aim, root.CFrame, toolOverlap, pileRay)
		point = at
		local count = currentStats.Items or 1
		if def.Mode == "Dice" then
			-- the next pre-rolled pair: the whole roll flies now (Agent A, 2026-11-13). Not known yet: the smallest roll flies
			-- now and the rest with the server's answer, as before
			diceCode = nextDice()
			local double = (currentStats.Dice or 1) >= 2
			local pips = if diceCode then (diceCode // 10) + (if double then diceCode % 10 else 0) else (if double then 2 else 1)
			count = math.max(1, math.floor(pips * (currentStats.PerPip or 1) * (currentStats.Multiplier or 1) * (currentStats.Yield or 1) + 0.5))
		end
		picks, requestId = predict(parts, count, true)
	end
	toolUse:FireServer("Pulse", aim, eye, slotIds(picks), requestId, point)
	if def.Mode == "Pulse" then
		local hit: Vector3? = nil
		if def.Shape == "Scoop" then
			local r = workspace:Raycast(eye, aim * currentStats.Reach, pileRay)
			hit = if r then r.Position else nil
		end
		drawArea(def, currentStats, eye, aim, hit, root)
		toolSound(def, nil)
		if def.Id == "BandMagnet" then
			magnetPulse(viewModel)
		end
	elseif def.Mode == "Dice" then
		diceSound(nil)
		table.insert(diceSent, os.clock())
		if diceCode then
			local double = (currentStats.Dice or 1) >= 2
			showRollAnim(diceCode // 10, if double then diceCode % 10 else nil)
			table.insert(diceShown, diceCode)
		end
	elseif def.Mode == "Chain" then
		toolSound(def, nil)
		-- the chip leaves the hand (Lancio), flies (same ray as the server) and comes back (Ritorno); the waves come
		-- from the server
		play(viewPlayer, "Lancio")
		play(view2Player, "Lancio")
		hideFrom, hideTo = now + 0.3, now + 0.6
		local skip: { Instance } = { fxFolder, camera }
		if player.Character then
			table.insert(skip, player.Character :: Instance)
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = skip
		-- DOUBLE CHIP: chip 1 left of the aim (left hand), chip 2 right (right hand), as the server throws them
		local chips = math.min(2, math.max(1, math.floor(currentStats.Chips or 1)))
		local spread = math.rad(currentStats.ChipSpread or 8)
		for k = 1, chips do
			local turn = if chips >= 2 then (if k == 1 then spread else -spread) else 0
			local dir = CFrame.Angles(0, turn, 0):VectorToWorldSpace(aim)
			local r = workspace:Raycast(eye, dir * currentStats.Reach, pileRay)
			local to = if r then r.Position else eye + dir * currentStats.Reach
			if not r then
				local any = workspace:Raycast(eye, dir * currentStats.Reach, params)
				to = if any then any.Position else to
			end
			local hand = if chips >= 2 and k == 1 then view2Tip else viewTip
			local flightTime = math.clamp((to - eye).Magnitude / currentStats.Speed, 0.15, 1.2)
			if r then
				-- the chain's first wave flies when the chip lands (the server's wave 1: the nearest SeedCount items)
				local landing = r.Position
				local stats = currentStats
				task.delay(flightTime, function()
					if currentDef == def then
						local seed = ToolShapes.ChainSeed(landing, stats.SeedRadius or 3, math.max(1, math.floor((stats.SeedCount or 4) + 0.5)), toolOverlap)
						predict(seed, #seed, false)
					end
				end)
			end
			task.delay(0.28, function()
				local from = if hand and hand.Parent then hand.WorldPosition else eye + dir * 1.5 + Vector3.new(0, -0.6, 0)
				throwChip(from, to, math.max(0.12, flightTime - 0.2), r ~= nil, player, k)
			end)
		end
	end
end

local function press(aim: Vector3)
	if not currentDef or inMenu() or not alive() or weaponOut() then
		return
	end
	holding = true
	lastAim = aim
	lastAimSent = os.clock()
	toolUse:FireServer("Press", aim)
	if currentDef.Mode == "Stream" then
		-- the first item flies at the press (the server allows a predicting stream STREAM_DEBT items ahead of its credit)
		streamCredit = 1
		streamCreditAt = os.clock()
		streamTickAt = 0
		setStreamSound(true, currentDef)
		if currentDef.Id == "BillVacuum" then
			play(viewPlayer, "2_Avvio")
		end
	else
		local before = localNext
		localPulse()
		if localNext == before and localNext - os.clock() <= PRESS_EARLY then
			pulseQueued = true -- pulses as soon as the cooldown ends, even if released by then
		end
	end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local n = NUMBER_KEYS[input.KeyCode]
	if n then
		requestEquip(n)
		return
	end
	if input.KeyCode == Enum.KeyCode.DPadRight then
		cycle(1)
		return
	elseif input.KeyCode == Enum.KeyCode.DPadLeft then
		cycle(-1)
		return
	end
	if currentDef and (input.UserInputType == Enum.UserInputType.MouseButton1 or GRAB_KEYS[input.KeyCode]) then
		press(camera.CFrame.LookVector)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or GRAB_KEYS[input.KeyCode] then
		if not touchToggle then
			release()
		end
	end
end)

-- touch: a tap is one pulse; for the die and the vacuums a tap starts and the next tap stops
UserInputService.TouchTapInWorld:Connect(function(position, processedByUI)
	if processedByUI or not currentDef then
		return
	end
	local ray = camera:ViewportPointToRay(position.X, position.Y)
	if currentDef.Mode == "Stream" or currentDef.Mode == "Dice" then
		if touchToggle then
			touchToggle = false
			release()
		else
			press(camera.CFrame.LookVector)
			touchToggle = holding
		end
	else
		press(ray.Direction.Unit)
		task.delay(0.05, function()
			if not touchToggle then
				release()
			end
		end)
	end
end)

----------------------------------------------------------------------------------------------------
-- Other players: held die rolls, pulses, throws, waves, streams
----------------------------------------------------------------------------------------------------

local function heldModel(who: Player): Model?
	local character = who.Character
	local held = character and character:FindFirstChild("WH_HeldTool")
	return if held and held:IsA("Model") then held else nil
end
local function heldPart(who: Player, name: string): BasePart?
	local held = heldModel(who)
	local p = held and held:FindFirstChild(name, true)
	return if p and p:IsA("BasePart") then p else nil
end

toolFx.OnClientEvent:Connect(function(kind: unknown, who: unknown, id: unknown, data: unknown)
	if typeof(kind) ~= "string" or typeof(who) ~= "Instance" or not (who :: Instance):IsA("Player") or typeof(id) ~= "string" or typeof(data) ~= "table" then
		return
	end
	local grabber = who :: Player
	local def = ToolConfig.ById[id :: string]
	if not def then
		return
	end
	local d = data :: { [string]: any }
	local own = grabber == player
	local s = statsOf(grabber, def.Id)
	if kind == "Pulse" then
		if not own and typeof(d.Eye) == "Vector3" and typeof(d.Aim) == "Vector3" then
			local character = grabber.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			drawArea(def, s, d.Eye, d.Aim, if typeof(d.Hit) == "Vector3" then d.Hit else nil, if root and root:IsA("BasePart") then root else nil)
			toolSound(def, heldPart(grabber, "Handle"))
			if def.Id == "BandMagnet" then
				magnetPulse(heldModel(grabber))
			end
		end
	elseif kind == "Dice" then
		local roll = if typeof(d.Roll) == "number" then math.clamp(math.floor(d.Roll), 1, 6) else 1
		local roll2: number? = if typeof(d.Roll2) == "number" then math.clamp(math.floor(d.Roll2), 1, 6) else nil
		if own then
			-- already shown at the click (pre-rolled pair); shown now only if it was not known then or differs
			local shown = table.remove(diceShown, 1)
			if shown == nil or shown // 10 ~= roll or (roll2 ~= nil and shown % 10 ~= roll2) then
				table.clear(diceShown)
				showRollAnim(roll, roll2)
			end
		else
			showRoll(heldPart(grabber, "Handle"), roll, roll2)
			diceSound(heldPart(grabber, "Handle"))
		end
		if typeof(d.Hit) == "Vector3" then
			drawArea(ToolConfig.ById.CashBucket, s, Vector3.zero, Vector3.zero, d.Hit, nil)
		end
	elseif kind == "Throw" then
		if not own and typeof(d.From) == "Vector3" and typeof(d.To) == "Vector3" and typeof(d.Time) == "number" then
			throwChip(d.From, d.To, d.Time, d.Hit == true, grabber, if typeof(d.Chip) == "number" then d.Chip else 1)
			toolSound(def, heldPart(grabber, "Handle"))
		end
	elseif kind == "Wave" then
		if typeof(d.Positions) == "table" then
			waveFlashes(d.Positions, if typeof(d.Wave) == "number" then d.Wave else 1)
		end
		local list = flights[grabber]
		local flight = if list then list[if typeof(d.Chip) == "number" then d.Chip else 1] else nil
		if flight then
			flight.LastWave = os.clock()
			play(flight.Player, "Catena")
		end
	elseif kind == "Bought" and own then
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			ring(root.Position - Vector3.new(0, 2.5, 0), 1, 6, 0.6, GOLD, 26)
		end
		local cascade = soundsFolder:FindFirstChild("CoinCascade")
		playSound(nil, cascade, 0.6, 1, nil)
	end
end)

local otherStreams: { [Player]: Stream } = {}

----------------------------------------------------------------------------------------------------
-- Rack: per-player prompt texts, turning display models
----------------------------------------------------------------------------------------------------

local rack = casino:WaitForChild("ToolRack", 10)
local rackPrompts: { ProximityPrompt } = {}
local rackDisplays: { { Model: Model, Base: CFrame, Centre: Vector3, Radius: number } } = {}
local function formatNumber(n: number): string
	local str = tostring(math.floor(n))
	return (str:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
local function refreshRack()
	local set = owned()
	for _, prompt in rackPrompts do
		local id = prompt:GetAttribute("ToolId")
		local def = if typeof(id) == "string" then ToolConfig.ById[id] else nil
		if def then
			if def.Id == currentId then
				prompt.ActionText = "Equipped"
			elseif set[def.Id] then
				prompt.ActionText = "Equip"
			else
				prompt.ActionText = "Buy: " .. formatNumber(def.Cost) .. " tokens"
			end
		end
	end
end
if rack then
	for _, d in rack:GetDescendants() do
		if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ToolRack" then
			table.insert(rackPrompts, d)
		end
	end
	task.spawn(function()
		-- the server adds the display models at start
		for _, pad in rack:GetChildren() do
			local model = pad:WaitForChild("DisplayModel", 10)
			if model and model:IsA("Model") then
				local cf, size = model:GetBoundingBox()
				table.insert(rackDisplays, { Model = model, Base = model:GetPivot(), Centre = cf.Position, Radius = size.Magnitude / 2 + 0.5 })
			end
		end
	end)
end
player:GetAttributeChangedSignal("ToolsOwned"):Connect(refreshRack)

----------------------------------------------------------------------------------------------------
-- Frame loop
----------------------------------------------------------------------------------------------------

local spinT = 0
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	local eye, root = alive()
	local menu = inMenu()
	local def = currentDef

	-- own viewmodel
	if viewModel then
		local visible = def ~= nil and eye ~= nil and not menu and not (now >= hideFrom and now < hideTo)
		local d = def :: ToolConfig.ToolDef
		local target: CFrame
		if not visible then
			target = camera.CFrame * CFrame.new(0, -50, 0)
			if not def or not eye or menu then
				rollLabel.Visible = false
			end
		else
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
			local bob = if moving then CFrame.new(math.sin(now * 9) * 0.025, math.abs(math.cos(now * 9)) * 0.03, 0) else CFrame.new(0, math.sin(now * 1.6) * 0.01, 0)
			local anim = CFrame.identity
			if not viewPlayer then
				local length = ACTION_TIME[d.Shape]
				if length and now - actionAt < length then
					anim = actionCF(d, (now - actionAt) / length)
				end
				if d.Mode == "Stream" and holding then
					anim = CFrame.new(rng:NextNumber(-0.012, 0.012), rng:NextNumber(-0.012, 0.012), -0.05)
				end
			end
			target = camera.CFrame * (VIEW[d.Id] or CFrame.new(0.9, -0.9, -1.7)) * bob * anim
		end
		local vp = viewPlayer
		if vp and viewModel.PrimaryPart then
			viewModel.PrimaryPart.CFrame = target
			stepPlayer(vp, dt)
		else
			viewModel:PivotTo(target)
		end
		-- the second die / chip: the same placement mirrored to the left hand
		if view2Model then
			local target2 = target
			if visible then
				local v = VIEW[d.Id] or CFrame.new(0.9, -0.9, -1.7)
				local rx, ry, rz = v:ToOrientation()
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
				local bob2 = if moving then CFrame.new(-math.sin(now * 9) * 0.025, math.abs(math.cos(now * 9 + 0.5)) * 0.03, 0) else CFrame.new(0, math.sin(now * 1.6 + 1) * 0.01, 0)
				target2 = camera.CFrame * CFrame.new(-v.X, v.Y, v.Z) * CFrame.fromOrientation(rx, -ry, -rz) * bob2
			end
			local vp2 = view2Player
			if vp2 and view2Model.PrimaryPart then
				view2Model.PrimaryPart.CFrame = target2
				stepPlayer(vp2, dt)
			else
				view2Model:PivotTo(target2)
			end
		end
		if visible and rollLabel.Visible and d.Mode == "Dice" then
			local focus: Vector3? = if viewFocus then viewFocus.Position elseif viewTip then viewTip.WorldPosition else nil
			if focus then
				local at = camera:WorldToViewportPoint(focus + camera.CFrame.UpVector * 0.42)
				rollLabel.Position = UDim2.fromOffset(at.X, at.Y)
			end
		end
		if hoseEnd and hoseBeam then
			hoseEnd.WorldPosition = (camera.CFrame * CFrame.new(0.55, -2.4, 0.9)).Position
			local sucking = holding and def ~= nil and def.Mode == "Stream"
			hoseBeam.CurveSize0 = -0.6 + math.sin(now * (if sucking then 15 else 2)) * (if sucking then 0.22 else 0.08)
			hoseBeam.CurveSize1 = 0.8 + math.cos(now * (if sucking then 12 else 1.6)) * (if sucking then 0.18 else 0.06)
		end
	end

	-- a press shortly before the cooldown ended pulses when it ends
	if pulseQueued and (menu or not eye or not def or def.Mode == "Stream") then
		pulseQueued = false
	elseif pulseQueued and now >= localNext then
		pulseQueued = false
		if not holding then
			localPulse()
		end
	end

	-- held: keep pulsing locally at the tool's pace, keep the server's aim fresh
	if holding and (menu or not eye or not def) then
		release()
	elseif holding and def and eye then
		if def.Mode ~= "Stream" and now >= localNext then
			localPulse()
		end
		local aim = camera.CFrame.LookVector
		if def.Mode == "Stream" and root then
			-- client prediction (Agent A, 2026-11-13): the stream's items fly at once, at the server's items per second;
			-- their slot ids go to the server ("Want"), which takes them within the same credit
			local rate = currentStats.ItemsPerSecond or 0
			-- time since the last frame, counted from the press (the server's credit starts when the press arrives)
			streamCredit = math.min(streamCredit + rate * math.max(0, now - streamCreditAt), rate * STREAM_TICK * 2 + 1)
			streamCreditAt = now
			if now >= streamTickAt then
				streamTickAt = now + STREAM_TICK
				local n = math.floor(streamCredit)
				if n >= 1 then
					local parts = ToolShapes.Select(def.Shape, currentStats, eye, aim, root.CFrame, toolOverlap, pileRay)
					local chosen = predict(parts, n, false)
					if #chosen > 0 then
						streamCredit -= #chosen
						lastAimSent = now
						lastAim = aim
						toolUse:FireServer("Want", aim, eye, slotIds(chosen))
					else
						streamCredit = math.min(streamCredit, 1) -- nothing in the cone: no burst saved up (as the server)
					end
				end
			end
		end
		if (now - lastAimSent >= 0.1 and aim:Dot(lastAim) < 0.9995) or now - lastAimSent >= 1 then
			lastAimSent = now
			lastAim = aim
			toolUse:FireServer("Aim", aim, eye)
		end
	end

	-- own stream visuals
	if def and def.Mode == "Stream" and holding and eye and viewTip then
		if not ownStream then
			ownStream = newStream(viewTip, def.Color)
		end
		updateStream(ownStream, eye, camera.CFrame.LookVector, currentStats)
		if slotFill then
			slotFill.Size = UDim2.fromScale(1, 0.75 + 0.25 * math.abs(math.sin(now * 6)))
		end
	elseif ownStream then
		dropStream(ownStream)
		ownStream = nil
		if slotFill then
			slotFill.Size = UDim2.fromScale(1, 1)
		end
	end

	-- other players' streams
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local on = other:GetAttribute("ToolStream") == true
			local st = otherStreams[other]
			-- (the tool and its nozzle are looked up only while that player streams: no deep search per player per frame)
			local tool = if on then other:GetAttribute("Tool") else nil
			local odef = if typeof(tool) == "string" then ToolConfig.ById[tool] else nil
			local tipPart = if odef then heldPart(other, "Handle") else nil
			local tip = tipPart and tipPart:FindFirstChild("Tip")
			if on and odef and tip and tip:IsA("Attachment") then
				if not st then
					st = newStream(tip, odef.Color)
					otherStreams[other] = st
				end
				local s = statsOf(other, odef.Id)
				local character = other.Character
				local head = character and character:FindFirstChild("Head")
				local from = if head and head:IsA("BasePart") then head.Position else tip.WorldPosition
				local look = tip.WorldCFrame.LookVector
				updateStream(st :: Stream, from, (look + Vector3.new(0, -0.15, 0)).Unit, s)
			elseif st then
				dropStream(st)
				otherStreams[other] = nil
			end
		end
	end

	-- rack displays turn slowly when someone could see them
	if root and #rackDisplays > 0 and (root.Position - Vector3.new(-107, 3, 39)).Magnitude < 90 then
		spinT += dt
		-- (Agent A, 2026-11-13, performance audit) a display out of the camera's view is not moved; its angle keeps
		-- counting, so it is at the right angle as soon as it comes into view
		local camCF = camera.CFrame
		local look = camCF.LookVector
		local viewport = camera.ViewportSize
		local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
		local halfDiagonal = math.atan(math.tan(math.rad(camera.FieldOfView) / 2) * math.sqrt(1 + aspect * aspect))
		for i, r in rackDisplays do
			local toCentre = r.Centre - camCF.Position
			local d = toCentre.Magnitude
			local limit = if d > r.Radius then halfDiagonal + math.asin(r.Radius / d) else math.pi
			local inView = limit >= math.pi or look:Dot(toCentre) >= d * math.cos(limit)
			if inView and r.Model.Parent then
				local spin = CFrame.new(r.Centre) * CFrame.Angles(0, spinT * 0.8 + i, 0) * CFrame.new(r.Centre):Inverse()
				r.Model:PivotTo(spin * r.Base + Vector3.new(0, math.sin(spinT * 2 + i) * 0.12, 0))
			end
		end
	end
end)

-- first person: while a tool is equipped the raised right arm and the held model (seen by the others) would float in
-- front of the camera; the viewmodel stands in for them, so they are hidden on this client only (after the camera
-- module, which sets the character's transparency every frame)
local ARM_PARTS = { "RightUpperArm", "RightLowerArm", "RightHand", "Right Arm" }
local armHidden = false
-- (Agent A, 2026-11-13, performance audit) a held model's parts and hose, listed once instead of GetDescendants every
-- frame; the list is rebuilt if anything is added to the model later (streaming)
type HeldInfo = { Parts: { BasePart }, Hose: Beam? }
local heldInfoCache: { [Instance]: HeldInfo } = setmetatable({}, { __mode = "k" }) :: any
local function heldInfo(m: Instance): HeldInfo
	local info = heldInfoCache[m]
	if info then
		return info
	end
	local parts: { BasePart } = {}
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		end
	end
	local hose = m:FindFirstChild("Hose", true)
	local fresh: HeldInfo = { Parts = parts, Hose = if hose and hose:IsA("Beam") then hose else nil }
	if heldInfoCache[m] == nil and not m:GetAttribute("WH_HeldWatched") then
		m:SetAttribute("WH_HeldWatched", true)
		m.DescendantAdded:Connect(function()
			heldInfoCache[m] = nil
		end)
	end
	heldInfoCache[m] = fresh
	return fresh
end
RunService:BindToRenderStep("WH_ToolHideArm", Enum.RenderPriority.Camera.Value + 1, function()
	local character = player.Character
	if not character then
		return
	end
	local hide = currentDef ~= nil
	if not hide and not armHidden then
		return
	end
	armHidden = hide
	local value = if hide then 1 else 0
	for _, name in ARM_PARTS do
		local p = character:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			p.LocalTransparencyModifier = value
		end
	end
	for _, name in { "WH_HeldTool", "WH_HeldPack" } do
		local m = character:FindFirstChild(name)
		if m then
			local info = heldInfo(m)
			for _, d in info.Parts do
				d.LocalTransparencyModifier = value
			end
			local hose = info.Hose
			if hose then
				hose.Enabled = not hide
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(other)
	dropStream(otherStreams[other])
	otherStreams[other] = nil
	flights[other] = nil
end)

player:GetAttributeChangedSignal("Tool"):Connect(function()
	onToolChanged()
	refreshRack()
end)
-- an upgrade bought for the equipped tool: its new stats apply at once (cooldown fill, areas, stream cone)
player.AttributeChanged:Connect(function(name)
	if currentDef and name:sub(1, 3) == "Up_" then
		currentStats = statsOf(player, currentDef.Id)
		-- DOUBLE DIE / DOUBLE CHIP bought while holding the tool: the second one appears in the left hand at once
		if name == "Up_DieDouble" or name == "Up_ChipDouble" then
			buildView(currentDef.Id)
		end
	end
end)
player.CharacterAdded:Connect(function(character)
	character:WaitForChild("Humanoid", 10)
	release()
	setHoldPose(currentDef ~= nil)
end)
-- the weapon slot: while a weapon is out the tool is put away; it comes back as it was
player:GetAttributeChangedSignal("WeaponOut"):Connect(function()
	release()
	pulseQueued = false
	if weaponOut() then
		clearView()
		setHoldPose(false)
	elseif currentDef then
		buildView(currentDef.Id)
		setHoldPose(true)
	end
end)
-- a player joined or left: the co-op share of every grab changed (ToolSystem publishes it), so does what we predict
ReplicatedStorage:GetAttributeChangedSignal("CoopYield"):Connect(function()
	if currentDef then
		currentStats = statsOf(player, currentDef.Id)
	end
end)
player:GetAttributeChangedSignal("InMenu"):Connect(function()
	toastGui.Enabled = not inMenu()
	if inMenu() then
		release()
	end
end)
toastGui.Enabled = not inMenu()

-- touch: tapping the tool slot cycles the owned tools
task.spawn(function()
	playerGui:WaitForChild("HeistHud", 30)
	findSlot()
	local stage = slotStage
	if stage then
		stage.Active = true
		stage.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch then
				cycle(1)
			end
		end)
	end
	onToolChanged()
	refreshRack()
end)
