--!strict
-- EventCutscenes (Agent A, 2026-11-17; record A-2026-11-17-events-balance-cutscenes).
-- User: "crei delle cutscene per quando inizia il raid: la scena taglia alla porta da dove dovrebbero entrare, che viene
-- sfondata dai poliziotti che raidano il posto. fai lo stesso con il juggernaut, il juggernaut sfonda la porta, fa un
-- ruggito e inizia a correre, le cutscene dovrebbe essere corte, chiare e fatte bene".
--
-- Two jobs, both drawn from server state so every client shows the same moment (LihFolk: Multiplayer Cutscene Sync,
-- Cameras and Cutscenes):
--   1. The GUARD ACCESS doors (Workspace.Casino.Map.RaidArea). The invisible GuardDoor part carries BreachKind / BreachAt
--      (server time, set by EnemySystem). From those the visible door (GuardDoorEast / West, two leaves) is hit from
--      outside, bursts open, stays broken while the event lasts and is whole again when the attribute goes. This runs
--      for everybody, whether they watch the cutscene or not. The juggernaut's roar (model attribute Act = "Roar")
--      gets its sound and shock rings here too.
--   2. The cutscene: ReplicatedStorage.EventState CutAt (server time of the first frame, 0 = none), CutId, CutLen,
--      CutDoorPos. A player who is in the game gets a hard cut to the door, letterbox bars and no HUD. The camera is a
--      function of t, so a late start lands on the right frame. Everything is given back on every way out (the end, the
--      state gone, the character gone, a watchdog).
-- Lag: a client sees what the server does a little late (measured 0.35 s in Studio, 2026-11-17), so a door or a camera
-- on the plain server clock ran ahead of the enemies it shows. The server writes the state exactly Lead before the first
-- frame, so the delay is known when the state arrives; the door and the camera are drawn that much later and stay in
-- step with the enemies this client sees.
-- Numbers: EventConfig.Cutscene. Sounds: EventConfig.Sounds DoorKnock / DoorKnockHeavy / DoorBreach / BossRoar.

local ContentProvider = game:GetService("ContentProvider")
local ContextActionService = game:GetService("ContextActionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig"))
local CUT = EventConfig.Cutscene :: any
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) :: any -- (B, 2026-12-01, mobile UI audit C1)
local state = ReplicatedStorage:WaitForChild("EventState", math.huge)

local V = Vector3.new
local rad = math.rad

local function serverNow(): number
	return workspace:GetServerTimeNow()
end
local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end
local function outCubic(x: number): number
	x = math.clamp(x, 0, 1)
	return 1 - (1 - x) ^ 3
end

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_CutsceneFx"
fxFolder.Parent = workspace

----------------------------------------------------------------------------------------------------
-- sounds (3D, at the door or at the juggernaut: the camera is the listener, so the cutscene hears them close)
----------------------------------------------------------------------------------------------------

-- Measured 2026-11-17 (user: "the door breaking sound is delayed"): a new Sound per play started 0.27-0.40 s after Play()
-- (its asset loads again unless another instance of it is alive) and the files open with silence. So every voice is made
-- once, kept and preloaded, and starts at EventConfig.Sounds' Start (where the sound itself begins).
local sfxGroup = SoundService:FindFirstChild("SFX")
type Voice = { Sound: Sound, At: Attachment, Start: number, Cut: number?, Plays: number }
local voices: { [string]: { Voice } } = {}
local voiceIndex: { [string]: number } = {}

local function makeVoices(name: string): { Voice }
	local list: { Voice } = {}
	voices[name] = list
	local s = (EventConfig.Sounds :: any)[name]
	if not s then
		return list
	end
	for i, id in s.Ids do
		for _ = 1, s.Voices or 1 do
			local a = Instance.new("Attachment")
			a.Name = "WH_CutSound_" .. name
			a.Parent = workspace.Terrain
			local snd = Instance.new("Sound")
			snd.Name = name
			snd.SoundId = id
			snd.Volume = s.Volume
			snd.PlaybackSpeed = s.Speed or 1
			snd.RollOffMode = Enum.RollOffMode.InverseTapered
			snd.RollOffMinDistance = 45
			snd.RollOffMaxDistance = 280
			if sfxGroup and sfxGroup:IsA("SoundGroup") then
				snd.SoundGroup = sfxGroup
			end
			snd.Parent = a
			table.insert(list, { Sound = snd, At = a, Start = (s.Starts and s.Starts[i]) or s.Start or 0, Cut = s.Cut, Plays = 0 })
		end
	end
	return list
end

-- skip = seconds of the sound already missed (a cue that came late): it starts that far in, to stay with the picture
-- (A, 2026-12-03, record A-2026-12-03-eight-item-list; user: "make sounds less loud and allarming, unboost some basses on
-- that", "just the raid sounds for now") raid: the GUARD RAID's door sounds play quieter and through a bass cut
-- (EventConfig.RaidSoft). (A, 2026-12-04, record A-2026-12-04-sound-mix; user: "anche juggernaut") the juggernaut's
-- knocks, breach and roar too: raid = true when the cutscene's event is in RaidSoft.Events
local RAID_SOFT = (EventConfig :: any).RaidSoft
local function softEvent(kind: string): boolean
	return RAID_SOFT ~= nil and RAID_SOFT.Events ~= nil and RAID_SOFT.Events[kind] == true
end
local function play(name: string, at: Vector3, skip: number?, raid: boolean?)
	local list = voices[name] or makeVoices(name)
	if #list == 0 then
		return
	end
	local i = (voiceIndex[name] or 0) % #list + 1 -- the voices take turns: two takes alternate, a tail is not cut
	voiceIndex[name] = i
	local v = list[i]
	local snd = v.Sound
	local soft = raid == true and RAID_SOFT ~= nil and RAID_SOFT.Sounds[name] == true
	local def = (EventConfig.Sounds :: any)[name]
	snd.Volume = (if def then def.Volume else snd.Volume) * (if soft then RAID_SOFT.Volume or 1 else 1)
	local eq = snd:FindFirstChild("WH_RaidSoft")
	if soft and not eq then
		local e = Instance.new("EqualizerSoundEffect")
		e.Name = "WH_RaidSoft"
		e.LowGain = RAID_SOFT.LowGain or -10
		e.MidGain = RAID_SOFT.MidGain or 0
		e.HighGain = RAID_SOFT.HighGain or 0
		e.Parent = snd
		eq = e
	end
	if eq and eq:IsA("EqualizerSoundEffect") then
		eq.Enabled = soft
	end
	v.At.WorldPosition = at
	v.Plays += 1
	local plays = v.Plays
	local from = (skip or 0) * snd.PlaybackSpeed
	snd.TimePosition = v.Start + from
	snd:Play()
	local cutAfter = v.Cut
	if cutAfter then
		task.delay(math.max(0, cutAfter - from) / snd.PlaybackSpeed, function()
			if v.Plays == plays then
				snd:Stop()
			end
		end)
	end
end

task.spawn(function()
	local list: { Instance } = {}
	for _, name in { "DoorKnock", "DoorKnockHeavy", "DoorBreach", "BossRoar" } do
		for _, v in makeVoices(name) do
			table.insert(list, v.Sound)
		end
	end
	pcall(function()
		ContentProvider:PreloadAsync(list)
	end)
end)

----------------------------------------------------------------------------------------------------
-- the doors
----------------------------------------------------------------------------------------------------

type Leaf = { Model: Model, Rest: CFrame, HingeX: number, Sign: number }
type Chunk = { Part: BasePart, Pos: Vector3, Vel: Vector3, Spin: Vector3, Rot: CFrame, Half: number, Still: boolean }
type Door = {
	Part: BasePart, Model: Model, Frame: CFrame, Leaves: { Leaf }, Room: Instance?,
	Fx: BasePart?, Dust: ParticleEmitter?, Sparks: ParticleEmitter?, Flash: PointLight?,
	At: number?, Kind: string, LastU: number, Shown: boolean, Settled: boolean, Chunks: { Chunk }, LightKey: string,
	Lag: number, -- how late this client sees the server, measured when the breach arrived
}
local doors: { [BasePart]: Door } = {}

local function raidArea(): Instance?
	local casino = workspace:FindFirstChild("Casino")
	local map = casino and casino:FindFirstChild("Map")
	return map and map:FindFirstChild("RaidArea")
end

local function scanDoors()
	local raid = raidArea()
	for part, d in doors do
		if not part:IsDescendantOf(workspace) or not d.Model:IsDescendantOf(workspace) then
			for _, c in d.Chunks do
				c.Part:Destroy()
			end
			if d.Fx then
				d.Fx:Destroy()
			end
			doors[part] = nil
		end
	end
	if not raid then
		return
	end
	for _, c in raid:GetChildren() do
		if c:IsA("BasePart") and c.Name == "GuardDoor" and not doors[c] then
			-- its visible door: the model whose Frame sits on this part's foot
			local foot = V(c.Position.X, c.Position.Y - c.Size.Y / 2, c.Position.Z)
			for _, m in raid:GetChildren() do
				local frame = m:GetAttribute("Frame")
				if m:IsA("Model") and typeof(frame) == "CFrame" and (frame.Position - foot).Magnitude < 4 then
					local leaves: { Leaf } = {}
					for _, lm in m:GetChildren() do
						local hx, rest = lm:GetAttribute("HingeX"), lm:GetAttribute("Rest")
						if lm:IsA("Model") and typeof(hx) == "number" and typeof(rest) == "CFrame" then
							table.insert(leaves, { Model = lm, Rest = rest, HingeX = hx, Sign = math.sign(hx) })
						end
					end
					if #leaves > 0 then
						doors[c] = {
							Part = c, Model = m, Frame = frame, Leaves = leaves,
							Room = raid:FindFirstChild("GuardRoom" .. string.sub(m.Name, #"GuardDoor" + 1)),
							At = nil, Kind = "GuardRaid", LastU = -100, Shown = false, Settled = false, Chunks = {}, LightKey = "", Lag = 0,
						}
					end
					break
				end
			end
		end
	end
end

-- the door's effect part (dust across the doorway, sparks, the flash), made the first time it is needed
local function fxOf(d: Door): BasePart
	local fx = d.Fx
	if fx and fx.Parent then
		return fx
	end
	local p = Instance.new("Part")
	p.Name = "DoorFx"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = V(12.5, 12, 0.5)
	p.CFrame = d.Frame * CFrame.new(0, 6.6, -0.4)
	local dust = Instance.new("ParticleEmitter")
	dust.Name = "Dust"
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(178, 168, 160))
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.4), NumberSequenceKeypoint.new(1, 9.5) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(0.55, 0.62), NumberSequenceKeypoint.new(1, 1) })
	dust.Lifetime = NumberRange.new(1.1, 2.3)
	dust.Speed = NumberRange.new(5, 22)
	dust.SpreadAngle = Vector2.new(36, 36)
	dust.Drag = 2.6
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-40, 40)
	dust.EmissionDirection = Enum.NormalId.Front -- into the room
	dust.LightEmission = 0.05
	dust.Rate = 0
	dust.Parent = p
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 226, 150), Color3.fromRGB(255, 150, 60))
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(0.3, 0.7)
	sparks.Speed = NumberRange.new(24, 52)
	sparks.SpreadAngle = Vector2.new(48, 48)
	sparks.Acceleration = V(0, -50, 0)
	sparks.Drag = 1.5
	sparks.EmissionDirection = Enum.NormalId.Front
	sparks.LightEmission = 1
	sparks.Rate = 0
	sparks.Parent = p
	local flash = Instance.new("PointLight")
	flash.Name = "Flash"
	flash.Color = Color3.fromRGB(255, 238, 208)
	flash.Range = 44
	flash.Brightness = 0
	flash.Shadows = false
	flash.Parent = p
	p.Parent = fxFolder
	d.Fx, d.Dust, d.Sparks, d.Flash = p, dust, sparks, flash
	return p
end

-- how far a closed leaf is pushed in (degrees about its hinge) u seconds from the breach (negative before it): each
-- knock jolts it and leaves it a little more dented
local function knockAngle(K: any, heavy: boolean, u: number): number
	local ang = 0
	for i, kt in K.Knocks do
		local x = u - (kt - K.Breach)
		if x >= 0 then
			ang += (if heavy then 6.5 else 3.6) * (1 + 0.3 * (i - 1)) * math.exp(-x * 8) * math.cos(x * 42)
			ang += (if heavy then 2.6 else 1.2) * math.min(1, x / 0.06)
		end
	end
	return ang
end

-- a leaf thrown open about its hinge: it slams into the side wall, bounces and hangs there
local function openAngle(heavy: boolean, sign: number, u: number, dent: number): number
	local target = (if heavy then 108 else 100) - (if sign > 0 then 4 else 0)
	local swing = if heavy then 0.15 else 0.19
	if u < swing then
		return dent + (target - dent) * (u / swing) ^ 1.3
	end
	local x = u - swing
	return target - (if heavy then 22 else 15) * math.exp(-x * 5.5) * math.abs(math.sin(x * 12))
end

-- the leaf the juggernaut tears off: it tumbles into the room, lands flat and slides (in the door's frame)
local FLY = { In = 25, Up = 11, Side = 2.6, G = 60, RestY = 0.7, Slide = 0.7 }
local function flight(leaf: Leaf, u: number): CFrame
	local p0 = leaf.Rest.Position
	local t1max = (FLY.Up + math.sqrt(FLY.Up * FLY.Up + 2 * FLY.G * (p0.Y - FLY.RestY))) / FLY.G
	local t1 = math.min(u, t1max)
	local s = math.clamp(u - t1max, 0, FLY.Slide)
	local run = t1 + 0.4 * (s - s * s / (2 * FLY.Slide))
	local y
	if u < t1max then
		y = p0.Y + FLY.Up * u - 0.5 * FLY.G * u * u
	else
		local b = math.clamp((u - t1max) / 0.28, 0, 1)
		y = FLY.RestY + 4 * b * (1 - b)
	end
	local k = math.min(1, u / t1max)
	return CFrame.new(p0.X + leaf.Sign * FLY.Side * run, y, -FLY.In * run)
		* CFrame.Angles(0, rad(leaf.Sign * 16 * k), 0)
		* CFrame.Angles(rad(-450 * k), 0, 0)
end
local FLY_DONE = 1.6 -- seconds after the breach: the torn leaf lies still

local CHUNK_COLORS = { Color3.fromRGB(52, 56, 76), Color3.fromRGB(104, 110, 134), Color3.fromRGB(196, 202, 220), Color3.fromRGB(226, 172, 62), Color3.fromRGB(120, 112, 124) }
local function spawnChunks(d: Door, heavy: boolean)
	local rng = Random.new()
	for _ = 1, if heavy then 22 else 14 do
		local size = rng:NextNumber(0.3, if heavy then 1.1 else 0.8)
		local p = Instance.new("Part")
		p.Name = "Chunk"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Metal
		p.Color = CHUNK_COLORS[rng:NextInteger(1, #CHUNK_COLORS)]
		p.Size = V(size, size * rng:NextNumber(0.4, 1), size * rng:NextNumber(0.5, 1.3))
		local pos = V(rng:NextNumber(-6.4, 6.4), rng:NextNumber(0.6, 13), -0.6)
		local speed = if heavy then 1.35 else 1
		local vel = V(rng:NextNumber(-7, 7), rng:NextNumber(3, 15), -rng:NextNumber(9, 26)) * speed
		p.CFrame = d.Frame * CFrame.new(pos)
		p.Parent = fxFolder
		table.insert(d.Chunks, {
			Part = p, Pos = pos, Vel = vel, Spin = V(rng:NextNumber(-9, 9), rng:NextNumber(-9, 9), rng:NextNumber(-9, 9)),
			Rot = CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0), Half = size * 0.3, Still = false,
		})
	end
end

local function stepChunks(d: Door, dt: number, u: number)
	if #d.Chunks == 0 then
		return
	end
	local fade = math.clamp((u - 5) / 1.2, 0, 1)
	for _, c in d.Chunks do
		if not c.Still then
			c.Vel += V(0, -60, 0) * dt
			c.Pos += c.Vel * dt
			if c.Pos.Y < c.Half then -- the floor: bounce, lose speed
				c.Pos = V(c.Pos.X, c.Half, c.Pos.Z)
				c.Vel = V(c.Vel.X * 0.55, math.abs(c.Vel.Y) * 0.32, c.Vel.Z * 0.55)
				c.Spin *= 0.5
				if c.Vel.Magnitude < 1.5 then
					c.Still = true
				end
			end
			if math.abs(c.Pos.X) > 9.4 then -- the side walls
				c.Pos = V(math.sign(c.Pos.X) * 9.4, c.Pos.Y, c.Pos.Z)
				c.Vel = V(-c.Vel.X * 0.4, c.Vel.Y, c.Vel.Z)
			end
			c.Rot *= CFrame.Angles(c.Spin.X * dt, c.Spin.Y * dt, c.Spin.Z * dt)
			c.Part.CFrame = d.Frame * CFrame.new(c.Pos) * c.Rot
		end
		if fade > 0 then
			c.Part.Transparency = fade
		end
	end
	if fade >= 1 then
		for _, c in d.Chunks do
			c.Part:Destroy()
		end
		table.clear(d.Chunks)
	end
end

-- the guard room's lights: off, a glow through the seam once the door is hit, flashing once it is open
local function roomLights(d: Door, mode: string, heavy: boolean, t: number)
	local room = d.Room
	if not room then
		return
	end
	local key = mode
	local phase = 0
	if mode == "open" then
		phase = if heavy then math.floor(t * 12) % 6 else math.floor(t * 7) % 2
		key = mode .. phase
	end
	if key == d.LightKey then
		return
	end
	d.LightKey = key
	local glow = room:FindFirstChild("BackGlow")
	if glow and glow:IsA("BasePart") then
		glow.Transparency = if mode == "off" then 1 elseif mode == "seam" then 0.6 elseif heavy then 0.4 else 0.5
		glow.Color = if heavy then Color3.fromRGB(255, 120, 84) else Color3.fromRGB(214, 226, 255)
		local back = glow:FindFirstChild("Backlight")
		if back and back:IsA("SpotLight") then
			back.Brightness = if mode == "off" then 0 elseif mode == "seam" then 1.4 else 2.4
			back.Color = glow.Color
		end
	end
	for i, name in { "StrobeRed", "StrobeBlue" } do
		local bar = room:FindFirstChild(name)
		if bar and bar:IsA("BasePart") then
			local on = false
			if mode == "open" then
				-- the raid: red and blue take turns; the juggernaut: both pulse together
				on = if heavy then phase < 3 else phase == i - 1
			end
			bar.Transparency = if on then 0 else 0.7
			local light = bar:FindFirstChildOfClass("PointLight")
			if light then
				light.Brightness = if on then 5 else 0
			end
		end
	end
end

local function placeLeaves(d: Door, heavy: boolean, u: number)
	local K = CUT[d.Kind]
	local dent = knockAngle(K, heavy, math.min(u, 0))
	for _, leaf in d.Leaves do
		local cf: CFrame
		if u >= 0 and heavy and leaf.Sign < 0 then
			cf = flight(leaf, u)
		else
			local ang = if u < 0 then dent else openAngle(heavy, leaf.Sign, u, dent)
			cf = CFrame.new(leaf.HingeX, 0, 0) * CFrame.Angles(0, rad(-leaf.Sign * ang), 0) * CFrame.new(-leaf.HingeX, 0, 0) * leaf.Rest
		end
		leaf.Model:PivotTo(d.Frame * cf)
	end
end

local function stepDoor(d: Door, dt: number)
	local at = d.Part:GetAttribute("BreachAt")
	if typeof(at) ~= "number" then
		if d.Shown then -- the event is over: the door is whole again
			d.Shown = false
			d.At = nil
			for _, leaf in d.Leaves do
				leaf.Model:PivotTo(d.Frame * leaf.Rest)
			end
			for _, c in d.Chunks do
				c.Part:Destroy()
			end
			table.clear(d.Chunks)
			roomLights(d, "off", false, 0)
			if d.Flash then
				d.Flash.Brightness = 0
			end
			if d.Dust then
				d.Dust:Emit(10)
			end
		end
		return
	end
	local kind = d.Part:GetAttribute("BreachKind")
	if at ~= d.At then -- a new breach
		d.At = at
		d.Kind = if typeof(kind) == "string" and CUT[kind] then kind else "GuardRaid"
		-- the server wrote this Lead + Breach before the breach: what is left over is this client's delay
		local lag = serverNow() - (at - CUT[d.Kind].Breach - CUT.Lead)
		d.Lag = if lag >= 0 and lag < 1 then lag else 0.1
		d.LastU = -100
		d.Settled = false
		d.Shown = true
		for _, c in d.Chunks do
			c.Part:Destroy()
		end
		table.clear(d.Chunks)
	end
	local K = CUT[d.Kind]
	local heavy = d.Kind == "Juggernaut"
	local u = serverNow() - d.Lag - at
	local last = d.LastU
	d.LastU = u
	local doorMid = (d.Frame * CFrame.new(0, 6.8, 0)).Position
	-- the knocks, as their moments pass
	for _, kt in K.Knocks do
		local uk = kt - K.Breach
		if last < uk and u >= uk and u < uk + 0.5 then
			fxOf(d)
			if d.Dust then
				d.Dust:Emit(if heavy then 9 else 5)
			end
			play(if heavy then "DoorKnockHeavy" else "DoorKnock", doorMid, nil, softEvent(d.Kind))
		end
	end
	-- the breach
	if last < 0 and u >= 0 and u < 1 then
		fxOf(d)
		if d.Dust then
			d.Dust:Emit(if heavy then 46 else 30)
		end
		if d.Sparks then
			d.Sparks:Emit(if heavy then 50 else 28)
		end
		spawnChunks(d, heavy)
		play("DoorBreach", doorMid, nil, softEvent(d.Kind))
	end
	if d.Flash then
		d.Flash.Brightness = if u >= 0 and u < 0.7 then (if heavy then 13 else 9) * math.exp(-u * 8) else 0
	end
	if not d.Settled then
		placeLeaves(d, heavy, u)
		if u > FLY_DONE + 0.4 then
			d.Settled = true
		end
	end
	stepChunks(d, dt, u)
	local firstKnock = K.Knocks[1] - K.Breach
	roomLights(d, if u < firstKnock then "off" elseif u < 0 then "seam" else "open", heavy, u)
end

----------------------------------------------------------------------------------------------------
-- the juggernaut's roar: sound and shock rings, for everybody
----------------------------------------------------------------------------------------------------

local function bossModel(): Model?
	local folder = workspace:FindFirstChild("WH_Enemies")
	if folder then
		for _, m in folder:GetChildren() do
			if m:IsA("Model") and m:GetAttribute("WH_Enemy") == "Juggernaut" then
				return m
			end
		end
	end
	return nil
end

-- The Roar clip runs on server time from the model's ActAt, which the server sets Cutscene.Lead ahead: the cue is here
-- before the clip starts, so the scream and the rings are timed from ActAt and land on the clip (measured 2026-11-17:
-- timed from the cue's arrival, the scream was heard 1.7 s after the clip's start, when the clip was over).
local ROAR_VOICE = 0.28 -- s into the clip: the chest bursts out and it screams
local function roarFx(model: Model)
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local actAt = model:GetAttribute("ActAt")
	local actDur = model:GetAttribute("ActDur")
	local at: number = if typeof(actAt) == "number" then actAt else serverNow()
	local dur: number = if typeof(actDur) == "number" then actDur else 1.6
	-- runs fn at clip time e (late = how long ago that was, when the cue came late)
	local function when(e: number, fn: (late: number) -> ())
		local w = at + e - serverNow()
		if w <= 0 then
			fn(-w)
		else
			task.delay(w, function()
				if model.Parent and model:GetAttribute("Act") == "Roar" then
					fn(0)
				end
			end)
		end
	end
	when(ROAR_VOICE, function(late)
		if late < 1.2 then
			play("BossRoar", root.Position, late, softEvent("Juggernaut"))
		end
	end)
	-- shock rings on the floor: three with the burst, then one every 0.4 s while it holds the scream
	local times = { 0.36, 0.56, 0.76 }
	local te = 1.16
	while te <= dur - 0.6 do
		table.insert(times, te)
		te += 0.4
	end
	for i, ringAt in times do
		when(ringAt, function(late)
			if late > 0.25 then
				return
			end
			local pos = root.Position
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { model, fxFolder }
			local hit = workspace:Raycast(pos, V(0, -30, 0), params)
			local floor = if hit then hit.Position else pos - V(0, 6, 0)
			local ring = Instance.new("Part")
			ring.Name = "RoarRing"
			ring.Shape = Enum.PartType.Cylinder
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring.Material = Enum.Material.Neon
			ring.Color = Color3.fromRGB(255, 214, 190)
			ring.Transparency = 0.45
			ring.Size = V(0.25, 6, 6)
			ring.CFrame = CFrame.new(floor + V(0, 0.2 + (i % 3) * 0.05, 0)) * CFrame.Angles(0, 0, rad(90))
			ring.Parent = fxFolder
			TweenService:Create(ring, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = V(0.25, 56, 56), Transparency = 1 }):Play()
			Debris:AddItem(ring, 0.8)
		end)
	end
end

local function watchEnemy(m: Instance)
	if not m:IsA("Model") then
		return
	end
	m:GetAttributeChangedSignal("Act"):Connect(function()
		if m:GetAttribute("Act") == "Roar" and m:GetAttribute("WH_Enemy") == "Juggernaut" then
			task.delay(0, roarFx, m) -- next frame: the cue's other attributes (ActAt, ActDur) are in by then
		end
	end)
end
task.spawn(function()
	local folder = workspace:WaitForChild("WH_Enemies", 60)
	if folder then
		for _, m in folder:GetChildren() do
			watchEnemy(m)
		end
		folder.ChildAdded:Connect(watchEnemy)
	end
end)

----------------------------------------------------------------------------------------------------
-- the cutscene: letterbox, HUD off, input off, the camera from t
----------------------------------------------------------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")
local bars = Instance.new("ScreenGui")
bars.Name = "WH_Cutscene"
bars.DisplayOrder = 500
bars.IgnoreGuiInset = true
bars.ResetOnSpawn = false
bars.Enabled = false
bars.Parent = playerGui
local BAR = 0.115
local function bar(name: string, anchorY: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = Color3.new(0, 0, 0)
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.new(0, anchorY)
	f.Size = UDim2.fromScale(1, BAR)
	f.Position = UDim2.fromScale(0, if anchorY == 0 then -BAR else 1 + BAR)
	f.Parent = bars
	return f
end
local topBar, bottomBar = bar("Top", 0), bar("Bottom", 1)
local caption = Instance.new("TextLabel")
caption.Name = "Caption"
caption.BackgroundTransparency = 1
-- UI pass 2026-11-22 (approved mockup 10): the title is stroked caps on a red plate with a lip (the kit's danger plate)
local plateLip = Instance.new("Frame")
plateLip.Name = "CaptionLip"
plateLip.BackgroundColor3 = Color3.fromHex("6E0B0B")
plateLip.BorderSizePixel = 0
plateLip.AnchorPoint = Vector2.new(0, 0.5)
plateLip.Position = UDim2.new(0, 34, 0.5, 6)
plateLip.Size = UDim2.new(0.34, 0, 0.62, 0)
plateLip.Parent = bottomBar
Instance.new("UICorner", plateLip).CornerRadius = UDim.new(0, 11)
local plateLipStroke = Instance.new("UIStroke")
plateLipStroke.Thickness = 4
plateLipStroke.Color = Color3.new(0, 0, 0)
plateLipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
plateLipStroke.Parent = plateLip
local plate = Instance.new("Frame")
plate.Name = "CaptionPlate"
plate.BackgroundColor3 = Color3.new(1, 1, 1)
plate.BorderSizePixel = 0
plate.AnchorPoint = Vector2.new(0, 0.5)
plate.Position = UDim2.new(0, 34, 0.5, 0)
plate.Size = UDim2.new(0.34, 0, 0.62, 0)
plate.ZIndex = 2
plate.Parent = bottomBar
Instance.new("UICorner", plate).CornerRadius = UDim.new(0, 11)
local plateGrad = Instance.new("UIGradient")
plateGrad.Color = ColorSequence.new(Color3.fromHex("FF7A6A"), Color3.fromHex("E3292B"))
plateGrad.Rotation = 90
plateGrad.Parent = plate
local plateStroke = Instance.new("UIStroke")
plateStroke.Thickness = 4
plateStroke.Color = Color3.new(0, 0, 0)
plateStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
plateStroke.Parent = plate
caption.AnchorPoint = Vector2.new(0.5, 0.5)
caption.Position = UDim2.fromScale(0.5, 0.5)
caption.Size = UDim2.fromScale(0.9, 0.66)
caption.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
caption.TextScaled = true
caption.TextXAlignment = Enum.TextXAlignment.Center
caption.TextColor3 = Color3.new(1, 1, 1)
caption.TextTransparency = 1
caption.Text = ""
caption.ZIndex = 3
caption.Parent = plate
local captionSize = Instance.new("UITextSizeConstraint") -- (B, 2026-12-01, mobile UI audit C1) min 12 px on a phone (set in fitBars)
captionSize.Parent = caption
local captionStroke = Instance.new("UIStroke")
captionStroke.Thickness = 3
captionStroke.Color = Color3.new(0, 0, 0)
captionStroke.LineJoinMode = Enum.LineJoinMode.Bevel
captionStroke.Transparency = 1
captionStroke.Parent = caption
local accent = Instance.new("Frame")
accent.Name = "Accent"
accent.BorderSizePixel = 0
accent.AnchorPoint = Vector2.new(0, 0.5)
accent.Position = UDim2.new(0, 16, 0.5, 0)
accent.Size = UDim2.new(0, 7, 0.5, 0)
accent.BackgroundTransparency = 1
accent.Parent = bottomBar
local white = Instance.new("Frame")
white.Name = "Flash"
white.BackgroundColor3 = Color3.new(1, 1, 1)
white.BorderSizePixel = 0
white.Size = UDim2.fromScale(1, 1)
white.BackgroundTransparency = 1
white.ZIndex = 0
white.Parent = bars

-- (B, 2026-12-01, mobile UI audit C1) on a phone the bars are at least 54 px high (a fraction of the screen's own size), the caption
-- plate is wider and the caption never goes under 12 px, so the title is whole and readable
local function fitBars()
	local c = Device.compact()
	local h = bars.AbsoluteSize.Y
	if h <= 0 then
		local cam = workspace.CurrentCamera
		h = if cam then cam.ViewportSize.Y else 0
	end
	BAR = if c and h > 0 then math.clamp(54 / h, 0.115, 0.2) else 0.115
	topBar.Size = UDim2.fromScale(1, BAR)
	bottomBar.Size = UDim2.fromScale(1, BAR)
	local pw = if c then 0.5 else 0.34
	plate.Size = UDim2.new(pw, 0, 0.62, 0)
	plateLip.Size = UDim2.new(pw, 0, 0.62, 0)
	captionSize.MinTextSize = if c then 12 else 1
end

local SLIDE = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local function showBars(on: boolean)
	if on then
		if not bars.Enabled then
			fitBars()
			topBar.Position = UDim2.fromScale(0, -BAR)
			bottomBar.Position = UDim2.fromScale(0, 1 + BAR)
		end
		bars.Enabled = true
	end
	TweenService:Create(topBar, SLIDE, { Position = UDim2.fromScale(0, if on then 0 else -BAR) }):Play()
	local out = TweenService:Create(bottomBar, SLIDE, { Position = UDim2.fromScale(0, if on then 1 else 1 + BAR) })
	out:Play()
	if not on then
		out.Completed:Connect(function()
			if topBar.Position.Y.Scale < -BAR / 2 then
				bars.Enabled = false
			end
		end)
	end
end

-- every ScreenGui and BillboardGui of this player goes off for the cutscene and comes back as it was
local hidden: { LayerCollector } = {}
-- (B, 2026-12-19, finish) each hidden gui's ShowTurn when it went off. FolkStudUI.show counts every open / close of a kit
-- window there, and the owners that close a window while it is already off (FurnaceUpgrade, HUD's upgrades, GiftClient,
-- ReviveClient) count that close too: a gui whose turn moved during the cutscene was opened or closed by its owner
-- meanwhile and is not switched back on at the end (a window closed during the cutscene stayed closed only on screen).
local hiddenTurn: { [LayerCollector]: any } = {}
local hideConn: RBXScriptConnection? = nil
-- (B, 2026-12-19, readiness 3) the kit windows' blur (Lighting.FolkStudBlur: FolkStudUI.show tweens it to 18 while a window
-- is open) goes off with them: a window open when the cutscene began left the whole scene blurred. It is held at 0 for
-- the cutscene (a window's 0.25 s blur tween may still be running) and comes back only while a window (FolkStud "lobby" /
-- "upgrade") shows again after it.
local blurWas = 0
local blurConn: RBXScriptConnection? = nil
local function hideOne(g: Instance)
	if (g:IsA("ScreenGui") or g:IsA("BillboardGui")) and g ~= bars and g.Enabled then
		g.Enabled = false
		table.insert(hidden, g)
		hiddenTurn[g] = g:GetAttribute("ShowTurn") -- (B, 2026-12-19, finish)
	end
end
local function hideHud()
	for _, g in playerGui:GetDescendants() do
		hideOne(g)
	end
	hideConn = playerGui.DescendantAdded:Connect(hideOne)
	-- (B, 2026-12-19, readiness 3) the window blur off, and held off
	local blur = game:GetService("Lighting"):FindFirstChild("FolkStudBlur")
	if not blurConn and blur and blur:IsA("BlurEffect") then
		blurWas = 0
		local function hold()
			if blur.Size > 0 then
				blurWas = math.max(blurWas, blur.Size)
				blur.Size = 0
			end
		end
		hold()
		blurConn = blur:GetPropertyChangedSignal("Size"):Connect(hold)
	end
end
local function showHud()
	if hideConn then
		hideConn:Disconnect()
		hideConn = nil
	end
	for _, g in hidden do
		-- (B, 2026-12-19, finish) only what is still off and was not opened or closed by its owner meanwhile (ShowTurn)
		if g.Parent and not g.Enabled and g:GetAttribute("ShowTurn") == hiddenTurn[g] then
			g.Enabled = true
		end
	end
	table.clear(hidden)
	table.clear(hiddenTurn)
	-- (B, 2026-12-19, readiness 3) the blur back only while a window shows (one closed meanwhile leaves it at 0)
	if blurConn then
		blurConn:Disconnect()
		blurConn = nil
		local blur = game:GetService("Lighting"):FindFirstChild("FolkStudBlur")
		local window = false
		for _, g in playerGui:GetChildren() do
			local kind = g:GetAttribute("FolkStud")
			local root = g:FindFirstChild("Root")
			if g:IsA("ScreenGui") and g.Enabled and (kind == "lobby" or kind == "upgrade")
				and not (root and root:IsA("GuiObject") and not root.Visible) then
				window = true
				break
			end
		end
		if window and blurWas > 0 and blur and blur:IsA("BlurEffect") then
			blur.Size = blurWas
		end
		blurWas = 0
	end
end

local SINK = "WH_CutsceneSink"
local controls: any = nil
local function inputOff()
	ContextActionService:BindActionAtPriority(SINK, function()
		return Enum.ContextActionResult.Sink
	end, false, 10000, Enum.UserInputType.Keyboard, Enum.UserInputType.MouseButton1, Enum.UserInputType.MouseButton2,
		Enum.UserInputType.MouseWheel, Enum.UserInputType.Touch, Enum.UserInputType.Gamepad1)
	pcall(function()
		local scripts = player:FindFirstChild("PlayerScripts")
		local pm = scripts and scripts:FindFirstChild("PlayerModule")
		if pm and pm:IsA("ModuleScript") then
			controls = (require(pm) :: any):GetControls()
			controls:Disable()
		end
	end)
end
local function inputOn()
	ContextActionService:UnbindAction(SINK)
	if controls then
		pcall(function()
			controls:Enable()
		end)
		controls = nil
	end
end

-- camera spot, aim and field of view at cutscene time t, in the door's frame (x along the door, y up, -z into the
-- room). bossAt = where the juggernaut really is (same frame), when it is there.
local function shotRaid(K: any, t: number): (Vector3, Vector3, number)
	local b = K.Breach
	if t < b then
		local x = smooth(t / b)
		return V(-3.4, 4.8, -29):Lerp(V(-2.8, 4.3, -24), x), V(0, 7.2, 0), 58 - 6 * x
	end
	local x = outCubic((t - b) / (K.Length - b))
	return V(-2.8, 4.3, -24):Lerp(V(-4.4, 2.7, -31), x), V(0, 7.2, 0):Lerp(V(0.6, 4.8, -8), x), 52 + 7 * math.exp(-(t - b) * 5) + 4 * x
end

local ROAR_CREEP = 1.2 -- studs the camera creeps in while the juggernaut holds its roar
local function shotBoss(K: any, t: number, bossAt: Vector3?): (Vector3, Vector3, number)
	local b, r, s = K.Breach, K.Roar, K.Sprint
	local spot = V(0, 0, -K.RoarStop)
	if t < b then
		local x = smooth(t / b)
		return V(3.6, 5.2, -35):Lerp(V(3.0, 4.6, -30.5), x), V(0, 7.6, 0), 56 - 6 * x
	elseif t < r then
		local x = smooth((t - b) / (r - b))
		local on = if bossAt then V(bossAt.X, 7.6, math.min(bossAt.Z, 0)) else V(0, 7.6, 0):Lerp(spot + V(0, 7.6, 0), x)
		return V(3.0, 4.6, -30.5):Lerp(V(2.8, 3.4, -29), x), V(0, 7.6, 0):Lerp(on, x), 50 + 8 * math.exp(-(t - b) * 5)
	elseif t < s then
		-- the roar: a fast push in under it, the lens opens with the burst
		local x = outCubic((t - r) / 0.32)
		local at = if bossAt then V(bossAt.X, 0, bossAt.Z) else spot
		local burst = t - r - 0.44
		local fov = 50 + 6 * smooth((t - r) / 0.44) + (if burst >= 0 then 5 * math.exp(-burst * 4) else 0)
		local creep = ROAR_CREEP * smooth((t - r - 0.32) / math.max(0.1, s - r - 0.32))
		return V(2.8, 3.4, -29):Lerp(V(2.2, 2.7, -25.5), x) + V(0, 0, creep), (at + V(0, 7.6, 0)):Lerp(at + V(0, 8.2, 0), x), fov
	end
	-- it runs at the camera, which backs away a little slower
	local x = t - s
	local at = if bossAt then V(bossAt.X, 0, bossAt.Z) else spot + V(0, 0, -K.SprintSpeed * x)
	return V(2.2, 2.7, -25.5 + ROAR_CREEP - 15 * x), at + V(0, 8.2, 0), 56 + 8 * x
end

local function shakeAmp(id: string, K: any, t: number): number
	local heavy = id == "Juggernaut"
	local a = 0
	for i, kt in K.Knocks do
		if t >= kt then
			a += (if heavy then 0.55 else 0.28) * (1 + 0.25 * (i - 1)) * math.exp(-(t - kt) * 7)
		end
	end
	if t >= K.Breach then
		a += (if heavy then 1.5 else 1.1) * math.exp(-(t - K.Breach) * 4.5)
	end
	if heavy then
		local r = t - K.Roar - 0.3 -- the scream starts 0.28 s into the Roar clip
		if r >= 0 and t < K.Sprint then
			a += (0.4 + 0.35 * math.clamp(r / 1.4, 0, 1)) * math.clamp(r / 0.1, 0, 1) * math.clamp((K.Sprint - t) / 0.25, 0, 1) -- it grows with the scream
		elseif t >= K.Sprint then
			a += 0.25 + 0.6 * (t - K.Sprint) -- its steps, nearer and nearer
		end
	end
	return a
end

type Active = {
	Id: string, At: number, Len: number, Frame: CFrame, Clock0: number,
	Type: Enum.CameraType, CF: CFrame, Fov: number, Mouse: boolean, Lag: number,
}
local active: Active? = nil
local tried: { [number]: boolean } = {}
local lagOf: { [number]: number } = {} -- per cutscene (its CutAt): this client's delay, measured when the state arrived
local STEP = "WH_Cutscene"
local HOLD = "WH_CutsceneHold"

local function finish()
	local a = active
	if not a then
		return
	end
	active = nil
	RunService:UnbindFromRenderStep(STEP)
	local cam = workspace.CurrentCamera
	if cam then
		cam.FieldOfView = a.Fov
		cam.CFrame = a.CF
		cam.CameraType = if a.Type == Enum.CameraType.Scriptable then Enum.CameraType.Custom else a.Type
		-- the default camera takes over from where the player was looking (same hold as the HUD's free-mouse fix)
		local rot = a.CF.Rotation
		local stop = os.clock() + 0.15
		RunService:UnbindFromRenderStep(HOLD)
		RunService:BindToRenderStep(HOLD, Enum.RenderPriority.Camera.Value + 1, function()
			local c = workspace.CurrentCamera
			if os.clock() > stop or not c or c.CameraType ~= Enum.CameraType.Custom then
				RunService:UnbindFromRenderStep(HOLD)
				return
			end
			local focus = c.Focus.Position
			c.CFrame = CFrame.new(focus) * rot * CFrame.new(0, 0, (c.CFrame.Position - focus).Magnitude)
		end)
	end
	inputOn()
	showHud()
	UserInputService.MouseIconEnabled = a.Mouse
	white.BackgroundTransparency = 1
	TweenService:Create(caption, TweenInfo.new(0.15), { TextTransparency = 1 }):Play()
	TweenService:Create(captionStroke, TweenInfo.new(0.15), { Transparency = 1 }):Play()
	accent.BackgroundTransparency = 1
	showBars(false)
	player:SetAttribute("EventCutscene", false)
	player:SetAttribute("InCutscene", false)
end

local function frameFor(doorPos: Vector3): CFrame
	for part, d in doors do
		if (part.Position - doorPos).Magnitude < 8 then
			return d.Frame
		end
	end
	-- the door is not here (streamed out): the same frame from its position
	local base = V(doorPos.X, doorPos.Y - 6.8, doorPos.Z)
	return CFrame.lookAt(base, base + V(-math.sign(doorPos.X), 0, 0))
end

local function begin(id: string, at: number, len: number, doorPos: Vector3, lag: number)
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local a: Active = {
		Id = id, At = at, Len = len, Frame = frameFor(doorPos), Clock0 = os.clock(),
		Type = cam.CameraType, CF = cam.CFrame, Fov = cam.FieldOfView, Mouse = UserInputService.MouseIconEnabled, Lag = lag,
	}
	active = a
	player:SetAttribute("InCutscene", true) -- tools, weapons and world labels stand down (as in the burn machine's cutscene)
	player:SetAttribute("EventCutscene", true) -- EventController's own HUD (it re-enables itself every frame) stays off
	inputOff()
	hideHud()
	UserInputService.MouseIconEnabled = false
	local ev = EventConfig.Events[id]
	caption.Text = if ev then string.upper(ev.Name) else ""
	accent.BackgroundColor3 = if id == "Juggernaut" then Color3.fromRGB(190, 110, 255) else Color3.fromRGB(255, 70, 70)
	accent.BackgroundTransparency = 0
	TweenService:Create(caption, TweenInfo.new(0.3), { TextTransparency = 0 }):Play()
	TweenService:Create(captionStroke, TweenInfo.new(0.3), { Transparency = 0 }):Play()
	showBars(true)
	cam.CameraType = Enum.CameraType.Scriptable
	local K = CUT[id]
	RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 5, function()
		local c = workspace.CurrentCamera
		local t = serverNow() - a.Lag - a.At
		if not c or t >= a.Len or state:GetAttribute("CutAt") ~= a.At or not player.Character
			or player:GetAttribute("Eliminated") == true or os.clock() - a.Clock0 > a.Len + 1.5 then
			finish()
			return
		end
		t = math.max(t, 0)
		local pos, aim, fov
		if a.Id == "Juggernaut" then
			local boss = bossModel()
			local root = boss and boss:FindFirstChild("HumanoidRootPart")
			pos, aim, fov = shotBoss(K, t, if root and root:IsA("BasePart") then a.Frame:PointToObjectSpace(root.Position) else nil)
		else
			pos, aim, fov = shotRaid(K, t)
		end
		local amp = shakeAmp(a.Id, K, t)
		local shake = CFrame.identity
		if amp > 0.001 then
			local x, y, z = math.noise(t * 23, 1.3), math.noise(t * 27, 7.7), math.noise(t * 19, 3.1)
			shake = CFrame.new(x * amp * 0.5, y * amp * 0.5, 0) * CFrame.Angles(rad(y * amp * 2.2), rad(x * amp * 2.2), rad(z * amp * 1.4))
		end
		local eye, target = a.Frame * pos, a.Frame * aim
		c.CameraType = Enum.CameraType.Scriptable
		c.CFrame = CFrame.lookAt(eye, target) * shake
		c.Focus = CFrame.new(target)
		c.FieldOfView = fov
		-- a short white flash with the breach
		local u = t - K.Breach
		white.BackgroundTransparency = if u >= 0 and u < 0.35 then 0.72 + 0.28 * (u / 0.35) else 1
	end)
end

player.CharacterRemoving:Connect(finish)

local function watching(): boolean
	return CUT.Enabled == true and player:GetAttribute("InGame") == true and player:GetAttribute("Eliminated") ~= true
		and player:GetAttribute("InMenu") ~= true and player:GetAttribute("InCutscene") ~= true and player.Character ~= nil
end

----------------------------------------------------------------------------------------------------
-- frame loop
----------------------------------------------------------------------------------------------------

local scanAt = 0
RunService.RenderStepped:Connect(function(dt)
	local clock = os.clock()
	if clock >= scanAt then
		scanAt = clock + 2
		scanDoors()
	end
	for _, d in doors do
		stepDoor(d, dt)
	end
	if not active then
		local at = state:GetAttribute("CutAt")
		if typeof(at) == "number" and at > 0 and not tried[at] then
			local lag = lagOf[at]
			if not lag then -- first sight of this cutscene: the server wrote it Lead before its first frame
				lag = serverNow() - (at - CUT.Lead)
				lag = if lag >= 0 and lag < 1 then lag else 0.1
				lagOf[at] = lag
			end
			local id, len, doorPos = state:GetAttribute("CutId"), state:GetAttribute("CutLen"), state:GetAttribute("CutDoorPos")
			local t = serverNow() - lag - at
			if typeof(id) == "string" and CUT[id] and typeof(len) == "number" and typeof(doorPos) == "Vector3" and t >= -0.05 then
				tried[at] = true -- one try a cutscene: a player who was in the menu or mid-cutscene just misses it
				if t < len - 0.8 and watching() then
					begin(id, at, len, doorPos, lag)
				end
			end
		end
	end
end)
