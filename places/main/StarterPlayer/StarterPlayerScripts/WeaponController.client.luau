--!strict
-- WeaponController (Agent B, 2026-11-16): client side of the ARMORY weapons (Shared/Weapons/WeaponConfig; server:
-- Systems/WeaponSystem via WeaponService). Record: agent-coordination tasks/B-2026-11-16-armory-weapons.md.
--   * Input (Shared/Device.Binds; one tool and one weapon are carried since 2026-11-19, user: slot 1 = the tool, slot 2
--     = the gun): 2 (gamepad D-pad right or Y, or a tap on the weapon slot) puts the selected weapon in the hand or away;
--     while it is out the left mouse button / R2 / a tap / the touch pad's button attacks (the AR keeps firing while
--     held), R (gamepad B, the touch pad's RELOAD) reloads, 1 (gamepad D-pad left, a tap on the tool slot) puts the
--     weapon away. Own swings and shots show at once (prediction); the server
--     checks the rate and the magazine and its WeaponFx drives everyone else's effects.
--   * Effects (every player): arm swing / recoil / reload dip on the shoulder joint (C0, local only, no animation
--     assets), bat trail, muzzle flash, tracer, impact sparks (built-in particle texture). Sounds: WeaponConfig's
--     Roblox-licensed takes (2026-11-16, record B-2026-11-16-weapon-sounds-pistol-vfx), preloaded at start; own sounds
--     2D, other players' 3D at 0.7.
--   * Own weapon in first person (the game is LockFirstPerson): a viewmodel on the camera, like ToolController's tools
--     (WH_WeaponView, scale VIEW_SCALE): equip rise, bat swing, recoil, reload dip; the held weapon and the right arm
--     are hidden locally meanwhile. Other players see the held model, the toolnone pose and the shoulder motions.
--   * HUD: a weapon slot right of the tool slot (HeistHud.ToolSlot style), key badge Q, rounds left above it; hidden
--     until a weapon is owned. While the weapon is out the tool slot dims.
--   * The ARMORY rack: per-player prompt texts (Buy / Equip / Equipped) and turning display models.
-- No damage anywhere yet (user 2026-11-16).

local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local WeaponConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Weapons"):WaitForChild("WeaponConfig"))
-- shared cues (Agent A, 2026-11-21): a random pitch 0.92-1.08 on every weapon sound, the purchase and the "no weapon"
-- refusal readable with the sound off
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local WeaponModels = require(ReplicatedStorage.Shared.Weapons:WaitForChild("WeaponModels"))
local Device = require(ReplicatedStorage.Shared:WaitForChild("Device"))
-- the casino pistol's moving parts and effects (the user's package, 2026-11-16)
local PistolFX = require(ReplicatedStorage.Shared.Weapons:WaitForChild("CasinoPistolFX"))
-- the Black Market's Royal Flush (B, 2026-11-20, record B-2026-11-20-black-market-gear): its baked clips on the viewmodel
local FlushFX = require(ReplicatedStorage.Shared.Weapons:WaitForChild("RoyalFlushFX"))
local flushRig: FlushFX.Rig? = nil

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local weaponUse = remotes:WaitForChild("WeaponUse") :: RemoteEvent
local weaponFx = remotes:WaitForChild("WeaponFx") :: RemoteEvent

local GOLD = Color3.fromRGB(255, 205, 70)
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local SLOT_GAP = 16 -- px between the tool slot and the weapon slot (before the HUD scale)

-- the tool slot's keys and buttons: they put the weapon away
local TOOL_KEYS: { [Enum.KeyCode]: boolean } = {}
for _, k in Device.Binds.Slot1.keys do
	TOOL_KEYS[k] = true
end
for _, k in Device.Binds.Slot1.pad do
	TOOL_KEYS[k] = true
end
local ATTACK_KEYS: { [Enum.KeyCode]: boolean } = {}
for _, k in WeaponConfig.AttackKeys do
	ATTACK_KEYS[k] = true
end

----------------------------------------------------------------------------------------------------
-- State
----------------------------------------------------------------------------------------------------

local function inMenu(): boolean
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) + the rack viewer (InRackView: set only by StarterPlayerScripts/
	-- RackViewer, which runs only with ReleaseFlags.RackV2): no weapon in view, no weapon input while it frames the rack
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true or player:GetAttribute("InRackView") == true
end

local function isOut(): boolean
	return player:GetAttribute("WeaponOut") == true
end

local function selectedDef(): WeaponConfig.WeaponDef?
	local id = player:GetAttribute("Weapon")
	return if typeof(id) == "string" then WeaponConfig.ById[id] else nil
end

local function ownedSet(): { [string]: boolean }
	local set = {}
	local raw = player:GetAttribute("WeaponsOwned")
	if typeof(raw) == "string" then
		for id in raw:gmatch("[^,]+") do
			set[id] = true
		end
	end
	return set
end

local function serverAmmo(): number
	local a = player:GetAttribute("WeaponAmmo")
	return if typeof(a) == "number" then a else -1
end

local function reloading(): boolean
	return player:GetAttribute("WeaponReloading") == true
end

local function eyeOf(character: Model?): Vector3?
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local head = character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head.Position else nil
end

local localAmmo = serverAmmo() -- predicted rounds in the magazine
local nextLocal = 0 -- earliest next own attack (mirrors the server's delay)
local holdingAttack = false

----------------------------------------------------------------------------------------------------
-- Sounds (WeaponConfig: Roblox-licensed takes; Start / Starts / Gains / Cut / Speed / Jitter per sound)
----------------------------------------------------------------------------------------------------

local sfxGroup = SoundService:FindFirstChild("SFX")
local lastTake: { [string]: number } = {}

-- Our own sounds (2D) come from a pool of Sound instances that are already loaded. A brand-new Sound loads before it
-- starts, a few frames that vary from shot to shot: an automatic burst sounded late and uneven (user 2026-11-16:
-- "lo sparo della pistola va un po in delay e non è omogeneo").
local poolFolder = Instance.new("Folder")
poolFolder.Name = "WH_WeaponSfx"
poolFolder.Parent = SoundService
type Pooled = { Sound: Sound, LastPlay: number, Gen: number, Fade: Tween? }
local pools: { [string]: { Pooled } } = {}
local POOL_MAX = 4 -- per take
local function newPooled(id: string): Pooled
	local snd = Instance.new("Sound")
	snd.SoundId = id
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		snd.SoundGroup = sfxGroup
	end
	snd.Parent = poolFolder
	local entry: Pooled = { Sound = snd, LastPlay = -math.huge, Gen = 0, Fade = nil }
	local list = pools[id]
	if not list then
		list = {}
		pools[id] = list
	end
	table.insert(list, entry)
	return entry
end
local function takePooled(id: string): Pooled
	local list = pools[id]
	if list then
		for _, e in list do
			if not e.Sound.IsPlaying then
				return e
			end
		end
		if #list >= POOL_MAX then
			-- all busy: the one started longest ago starts over
			local oldest = list[1]
			for _, e in list do
				if e.LastPlay < oldest.LastPlay then
					oldest = e
				end
			end
			return oldest
		end
	end
	return newPooled(id)
end

local function playSound(def: WeaponConfig.WeaponDef, name: string, at: Instance?, own: boolean)
	local s = def.Sounds[name]
	if not s then
		return
	end
	-- another player's sound needs its place (a held weapon that is gone plays nothing)
	if not own and at and not at:IsDescendantOf(workspace) then
		return
	end
	-- several takes: a random one, never the same twice in a row (LihFolk SFX round robin)
	local id = s.Id
	local start = s.Start or 0
	local gain = 1
	local ids = s.Ids
	if ids and #ids > 0 then
		local key = def.Id .. name
		local i = math.random(#ids)
		if #ids > 1 and i == lastTake[key] then
			i = i % #ids + 1
		end
		lastTake[key] = i
		id = ids[i]
		if s.Starts and s.Starts[i] then
			start = s.Starts[i]
		end
		if s.Gains and s.Gains[i] then
			gain = s.Gains[i]
		end
	end
	if id == "" then
		return
	end
	local volume = s.Volume * gain * (if own then 1 else 0.7)
	local speed = (s.Speed or 1) * Feedback.pitch()
	local cut = s.Cut
	if own or not at then
		-- 2D, from the loaded pool: starts on this frame
		local e = takePooled(id)
		local snd = e.Sound
		e.Gen += 1
		local gen = e.Gen
		if e.Fade then
			e.Fade:Cancel()
			e.Fade = nil
		end
		snd:Stop()
		snd.Volume = volume
		snd.PlaybackSpeed = speed
		snd.TimePosition = start
		snd:Play()
		e.LastPlay = os.clock()
		if cut then
			-- a short fade, then it stops (unless it was started again meanwhile)
			task.delay(math.max(0, cut / speed - 0.08), function()
				if e.Gen ~= gen or not snd.IsPlaying then
					return
				end
				local tw = TweenService:Create(snd, TweenInfo.new(0.08), { Volume = 0 })
				e.Fade = tw
				tw.Completed:Connect(function(state)
					if state == Enum.PlaybackState.Completed and e.Gen == gen then
						snd:Stop()
						e.Fade = nil
					end
				end)
				tw:Play()
			end)
		end
		return
	end
	-- another player's sound: a 3D one-shot on their weapon or the hit spot
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.Volume = volume
	sound.PlaybackSpeed = speed
	if start > 0 or cut then
		-- play only that part of the file (the region is in the file's own seconds)
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(start, start + (if cut then cut + 0.05 else 30))
		sound.TimePosition = start
	end
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		sound.SoundGroup = sfxGroup
	end
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = if def.Kind == "Gun" then 220 else 100
	sound.Parent = at
	sound:Play()
	if cut then
		local wall = cut / speed
		task.delay(math.max(0, wall - 0.08), function()
			if sound.Parent then
				TweenService:Create(sound, TweenInfo.new(0.08), { Volume = 0 }):Play()
			end
		end)
		Debris:AddItem(sound, wall + 0.3)
	else
		Debris:AddItem(sound, 4)
	end
end

-- every weapon sound loads at start: two pooled copies of each take (the pool grows if a burst needs more), and the
-- same ids for other players' 3D sounds
task.spawn(function()
	local list: { Instance } = {}
	for _, def in WeaponConfig.Weapons do
		for _, s in def.Sounds do
			for _, id in (if s.Ids and #s.Ids > 0 then s.Ids else { s.Id }) do
				if id ~= "" and not pools[id] then
					table.insert(list, newPooled(id).Sound)
					table.insert(list, newPooled(id).Sound)
				end
			end
		end
	end
	pcall(function()
		ContentProvider:PreloadAsync(list)
	end)
end)

----------------------------------------------------------------------------------------------------
-- Arm motion (shoulder joint C0 offsets; every client moves every player's arm from the same events)
----------------------------------------------------------------------------------------------------

type Arm = { Motor: Motor6D, Base: CFrame, SwingAt: number?, SwingDur: number, Dir: number, KickAt: number?, ReloadAt: number?, ReloadDur: number }
local arms: { [Model]: Arm } = {}

local function armOf(character: Model): Arm?
	local a = arms[character]
	if a and a.Motor.Parent then
		return a
	end
	local upper = character:FindFirstChild("RightUpperArm")
	local motor = if upper then upper:FindFirstChild("RightShoulder") else nil
	if not motor then
		local torso = character:FindFirstChild("Torso")
		motor = if torso then torso:FindFirstChild("Right Shoulder") else nil
	end
	if not motor or not motor:IsA("Motor6D") then
		return nil
	end
	local arm: Arm = { Motor = motor, Base = motor.C0, SwingAt = nil, SwingDur = 0.45, Dir = 1, KickAt = nil, ReloadAt = nil, ReloadDur = 1 }
	arms[character] = arm
	return arm
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local function stepArms()
	local now = os.clock()
	for character, a in arms do
		if not a.Motor.Parent or not character.Parent then
			arms[character] = nil
			continue
		end
		local rot = CFrame.identity
		local active = false
		if a.SwingAt then
			local t = (now - a.SwingAt) / a.SwingDur
			if t >= 1 then
				a.SwingAt = nil
			else
				active = true
				-- right-handed swing: wind up to the right and up, sweep across to the left, settle back
				local yaw, pitch
				if t < 0.3 then
					local k = smooth(t / 0.3)
					yaw, pitch = -70 * k, 25 * k
				elseif t < 0.62 then
					local k = smooth((t - 0.3) / 0.32)
					yaw, pitch = -70 + 150 * k, 25 - 35 * k
				else
					local k = smooth((t - 0.62) / 0.38)
					yaw, pitch = 80 * (1 - k), -10 * (1 - k)
				end
				rot *= CFrame.Angles(math.rad(pitch), math.rad(yaw * a.Dir), 0) -- Dir -1: the combo's backhand
			end
		end
		if a.KickAt then
			local t = (now - a.KickAt) / 0.12
			if t >= 1 then
				a.KickAt = nil
			else
				active = true
				rot *= CFrame.Angles(math.rad(9 * (1 - t)), 0, 0)
			end
		end
		if a.ReloadAt then
			local t = (now - a.ReloadAt) / a.ReloadDur
			if t >= 1 then
				a.ReloadAt = nil
			else
				active = true
				local k = math.sin(math.pi * math.min(1, t * 1.15))
				rot *= CFrame.Angles(math.rad(-35 * k), 0, math.rad(15 * k))
			end
		end
		if active then
			a.Motor.C0 = a.Base * rot
		else
			a.Motor.C0 = a.Base
			arms[character] = nil
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Effects
----------------------------------------------------------------------------------------------------

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_WeaponFx"
fxFolder.Parent = workspace

local function heldWeapon(who: Player): Model?
	local character = who.Character
	local held = character and character:FindFirstChild("WH_HeldWeapon")
	return if held and held:IsA("Model") then held else nil
end

-- own viewmodel (first person)
-- (B, 2026-11-21) bigger in first person, readable on phones (ToolController/HandGrips.WeaponBoost)
local VIEW_SCALE = 0.5 * (require(script.Parent:WaitForChild("ToolController"):WaitForChild("HandGrips")) :: any).WeaponBoost
local VIEW_OFFSET: { [string]: CFrame } = {
	BaseballBat = CFrame.new(0.95, -0.95, -1.45) * CFrame.Angles(math.rad(40), math.rad(-8), math.rad(-18)),
	-- the card fan: low on the right, the faces towards us, tilted up a little
	CardFan = CFrame.new(0.6, -0.56, -1.3) * CFrame.Angles(math.rad(25), math.rad(-14), math.rad(6)),
	-- the casino pistol (1.8 studs, 0.9 in the viewmodel): low on the right, pointing at the crosshair
	CasinoPistol = CFrame.new(0.48, -0.42, -1.75) * CFrame.Angles(0, math.rad(4), 0),
	-- the Royal Flush (2 studs, 1 in the viewmodel), its card fan on top
	RoyalFlush = CFrame.new(0.55, -0.55, -1.7) * CFrame.Angles(math.rad(3), math.rad(16), math.rad(-4)),
}
local ARM_PARTS = { "RightUpperArm", "RightLowerArm", "RightHand", "Right Arm" }
local viewModel: Model? = nil
local viewId: string? = nil
local viewMuzzle: Attachment? = nil
local viewEquipAt = 0
local viewSwingAt = -10
local viewSwingDur = 0.45
local viewSwingDir = 1 -- 1: right to left, -1: the combo's backhand
local viewKickAt = -10
local viewReloadAt = -10
local viewReloadDur = 1

type FanPart = { Part: BasePart, Card: number, Rest: CFrame }
local fanParts: { FanPart } = {}
local fanAngles: { number } = {}

local viewRig: PistolFX.Rig? = nil -- the casino pistol's viewmodel rig

local function clearView()
	table.clear(fanParts)
	flushRig = nil
	if viewRig then
		PistolFX.destroy(viewRig)
		viewRig = nil
	end
	if viewModel then
		viewModel:Destroy()
	end
	viewModel, viewId, viewMuzzle = nil, nil, nil
end

-- purple / gold sparkles on the bat's head while it is out (scale: the model's scale)
local function ensureSparkle(model: Model, scale: number)
	local tip = model:FindFirstChild("Tip", true)
	if not tip or not tip:IsA("Attachment") or tip:FindFirstChild("WH_BatSparkle") then
		return
	end
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "WH_BatSparkle"
	pe.Texture = SPARK_TEXTURE
	pe.Color = ColorSequence.new(GOLD, Color3.fromRGB(170, 90, 255))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22 * scale), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new(0.15, 1)
	pe.Lifetime = NumberRange.new(0.35, 0.7)
	pe.Rate = 7
	pe.Speed = NumberRange.new(0.4 * scale, 1.2 * scale)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Drag = 2
	pe.Parent = tip
end

local function buildView(def: WeaponConfig.WeaponDef)
	clearView()
	local m = WeaponModels.Build(def.Id)
	if not m then
		return
	end
	m:ScaleTo(VIEW_SCALE)
	m.Name = "WH_WeaponView"
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CastShadow = false
		end
	end
	m.Parent = camera
	viewModel, viewId = m, def.Id
	local mz = m:FindFirstChild("Muzzle", true)
	viewMuzzle = if mz and mz:IsA("Attachment") then mz else nil
	viewEquipAt = os.clock()
	viewReloadAt = -10
	if def.Kind == "Melee" then
		ensureSparkle(m, VIEW_SCALE)
	end
	-- the card fan: every card's parts and their rest place around the fan's pivot (the Handle), to fold / fan out
	table.clear(fanParts)
	table.clear(fanAngles)
	if def.Thrown == "Card" and m.PrimaryPart then
		local hcf = m.PrimaryPart.CFrame
		for i = 1, 5 do
			local g = m:FindFirstChild("Card" .. i)
			if g then
				local a = g:GetAttribute("Angle")
				fanAngles[i] = if typeof(a) == "number" then a else 0
				for _, p in g:GetDescendants() do
					if p:IsA("BasePart") then
						table.insert(fanParts, { Part = p, Card = i, Rest = hcf:ToObjectSpace(p.CFrame) })
					end
				end
			end
		end
	end
	if def.Rig == "CasinoPistol" then
		viewRig = PistolFX.new(m, "view", 60 / (def.FireDelay or 0.14), nil)
	elseif def.Rig == "RoyalFlush" then
		flushRig = FlushFX.new(m)
	end
	playSound(def, "Equip", nil, true)
end

local function muzzleOf(who: Player): Attachment?
	if who == player and viewModel then
		return viewMuzzle
	end
	local held = heldWeapon(who)
	local m = held and held:FindFirstChild("Muzzle", true)
	return if m and m:IsA("Attachment") then m else nil
end

local function fxPart(size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = transparency
	p.Size = size
	p.CFrame = cf
	if shape then
		p.Shape = shape
	end
	p.Parent = fxFolder
	return p
end

local function sparks(at: Vector3, normal: Vector3?, color: Color3, count: number)
	local holder = fxPart(Vector3.new(0.1, 0.1, 0.1), CFrame.lookAt(at, at + (normal or Vector3.yAxis)), color, 1)
	local att = Instance.new("Attachment")
	att.Parent = holder
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = SPARK_TEXTURE
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(0.12, 0.3)
	pe.Speed = NumberRange.new(6, 14)
	pe.SpreadAngle = Vector2.new(55, 55)
	pe.EmissionDirection = Enum.NormalId.Front
	pe.Drag = 6
	pe.Rate = 0
	pe.Parent = att
	pe:Emit(count)
	Debris:AddItem(holder, 0.6)
end

local function muzzleFlash(muzzle: Attachment?, from: Vector3, to: Vector3, color: Color3, own: boolean)
	local at = if muzzle then muzzle.WorldPosition else from
	-- our own flash sits right in front of the camera (viewmodel at half size): keep it small
	local k = if own then 0.35 else 1
	local flash = fxPart(Vector3.new(0.45, 0.45, 0.45) * k, CFrame.new(at), color, 0.15, Enum.PartType.Ball)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = 4
	light.Range = 9
	light.Parent = flash
	TweenService:Create(flash, TweenInfo.new(0.06), { Transparency = 1, Size = Vector3.new(0.8, 0.8, 0.8) * k }):Play()
	Debris:AddItem(flash, 0.08)
	-- tracer
	local len = (to - at).Magnitude
	if len > 0.5 then
		local tracer = fxPart(Vector3.new(0.07, 0.07, len), CFrame.lookAt(at, to) * CFrame.new(0, 0, -len / 2), Color3.fromRGB(255, 235, 170), 0.25)
		TweenService:Create(tracer, TweenInfo.new(0.09), { Transparency = 1, Size = Vector3.new(0.02, 0.02, len) }):Play()
		Debris:AddItem(tracer, 0.12)
	end
end

local trails: { [Model]: Trail } = {}
local function batTrail(who: Player, def: WeaponConfig.WeaponDef)
	local held = if who == player and viewModel then viewModel else heldWeapon(who)
	if not held then
		return
	end
	local trail = trails[held]
	if not trail or not trail.Parent then
		local a = held:FindFirstChild("TrailA", true)
		local b = held:FindFirstChild("TrailB", true)
		if not a or not b or not a:IsA("Attachment") or not b:IsA("Attachment") then
			return
		end
		local t = Instance.new("Trail")
		t.Attachment0 = a
		t.Attachment1 = b
		t.Color = ColorSequence.new(GOLD, def.Color)
		t.Transparency = NumberSequence.new(0.25, 1)
		t.LightEmission = 0.7
		t.Lifetime = 0.18
		t.MinLength = 0
		t.FaceCamera = true
		t.Enabled = false
		t.Parent = held
		trails[held] = t
		trail = t
	end
	local tr = trail :: Trail
	task.delay(0.12, function()
		tr.Enabled = true
		task.wait(0.22)
		tr.Enabled = false
	end)
end

-- combo: 1 = right to left, 2 = back the other way (the server alternates swings within 1.2 s)
local function playSwing(who: Player, def: WeaponConfig.WeaponDef, own: boolean, combo: number)
	local dir = if combo == 2 then -1 else 1
	if own then
		viewSwingAt = os.clock()
		viewSwingDur = math.min(0.5, (def.Cooldown or 0.6) * 0.75)
		viewSwingDir = dir
	end
	local character = who.Character
	local arm = if character then armOf(character) else nil
	if arm then
		arm.SwingAt = os.clock()
		arm.SwingDur = math.min(0.5, (def.Cooldown or 0.6) * 0.75)
		arm.Dir = dir
	end
	batTrail(who, def)
	local held = heldWeapon(who)
	playSound(def, "Swing", if held then held.PrimaryPart else nil, own)
end

-- other players' casino pistols: one rig per held model (its joints move locally, the left hand reaches the magazine)
local heldRigs: { [Model]: PistolFX.Rig } = {}
local function heldPistolRig(who: Player, def: WeaponConfig.WeaponDef): PistolFX.Rig?
	local character = who.Character
	local held = character and character:FindFirstChild("WH_HeldWeapon")
	if not held or not held:IsA("Model") or held:GetAttribute("WeaponId") ~= def.Id then
		return nil
	end
	local rig = heldRigs[held]
	if not rig then
		rig = PistolFX.new(held, "held", 60 / (def.FireDelay or 0.14), character)
		heldRigs[held] = rig
	end
	return rig
end

-- the casino pistol's reload sounds come from its timeline markers (CasinoPistolFX): magazine out, magazine in, then the
-- slide going home and the 777 jackpot on the confirm
PistolFX.SoundHook = function(rig: PistolFX.Rig, marker: string)
	local def = WeaponConfig.ById.CasinoPistol
	if not def then
		return
	end
	local own = rig.Mode == "view"
	local at = if own then nil else rig.Body
	if marker == "Confirm" then
		playSound(def, "Rack", at, own)
		playSound(def, "Jackpot", at, own)
	else
		playSound(def, marker, at, own)
	end
end

-- the card fan's throw (set further down, it needs the impact effects)
local throwCard: (who: Player, def: WeaponConfig.WeaponDef, muzzle: Attachment?, from: Vector3, to: Vector3, hit: boolean, normal: Vector3?, own: boolean, card: number) -> () = function() end

-- card: for the card fan, which card flies (5 = the ten of hearts first ... 1 = the ace last)
local casingCount = 0
local function playShot(who: Player, def: WeaponConfig.WeaponDef, to: Vector3, hit: boolean, normal: Vector3?, own: boolean, card: number?)
	local character = who.Character
	local eye = eyeOf(character)
	if not eye then
		return
	end
	local muzzle = muzzleOf(who)
	if def.Thrown == "Card" then
		throwCard(who, def, muzzle, eye, to, hit, normal, own, math.clamp(card or 5, 1, 5))
	elseif def.Rig == "RoyalFlush" then
		-- the Royal Flush throws a card like the card fan (its five cards in turn), with its own Fire clip
		throwCard(who, def, muzzle, eye, to, hit, normal, own, ((math.max(1, card or 1) - 1) % 5) + 1)
		if own then
			FlushFX.play(flushRig, "Fire")
		end
	elseif def.Rig == "CasinoPistol" then
		local rig = if own then viewRig else heldPistolRig(who, def)
		if rig then
			PistolFX.shot(rig, to, own, hit, normal)
		else
			muzzleFlash(muzzle, eye, to, def.Color, own)
		end
		-- the gold chip casing lands: every third shot (a clink on every one fell between the shots and blurred the burst)
		casingCount += 1
		if casingCount % 3 == 1 then
			local at = if own then nil else muzzle
			task.delay(0.3, function()
				playSound(def, "Casing", at, own)
			end)
		end
	else
		muzzleFlash(muzzle, eye, to, def.Color, own)
		if hit then
			sparks(to, normal, def.Color, 8)
		end
	end
	local arm = if character then armOf(character :: Model) else nil
	if arm then
		arm.KickAt = os.clock()
	end
	if own then
		viewKickAt = os.clock()
	end
	playSound(def, "Shot", muzzle, own)
end

-- card suits flying off a bat hit (BillboardGui glyphs: no texture uploads)
local SUITS = {
	{ "\u{2660}", Color3.fromRGB(240, 232, 220) }, { "\u{2665}", Color3.fromRGB(230, 30, 45) },
	{ "\u{2666}", Color3.fromRGB(230, 30, 45) }, { "\u{2663}", Color3.fromRGB(240, 232, 220) },
}
local GLYPH_FONT = Font.fromEnum(Enum.Font.FredokaOne)
type Glyph = { Att: Attachment, Label: TextLabel, Stroke: UIStroke, Vel: Vector3, Spin: number, Born: number, Life: number }
local glyphs: { Glyph } = {}
local MAX_GLYPHS = 48
local function suitBurst(at: Vector3, count: number, speed: number, size: number)
	for _ = 1, count do
		if #glyphs >= MAX_GLYPHS then
			break
		end
		local s = SUITS[math.random(#SUITS)]
		local att = Instance.new("Attachment")
		att.Name = "WH_Suit"
		att.WorldPosition = at
		att.Parent = workspace.Terrain
		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromScale(size, size)
		gui.LightInfluence = 0
		gui.MaxDistance = 120
		gui.Adornee = att
		gui.Parent = att
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Text = s[1]
		label.TextColor3 = s[2]
		label.TextScaled = true
		label.FontFace = GLYPH_FONT
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 1.5
		stroke.Color = Color3.fromRGB(25, 10, 35)
		stroke.Parent = label
		label.Parent = gui
		local dir = Vector3.new(math.random() - 0.5, math.random() * 0.8 + 0.4, math.random() - 0.5).Unit
		table.insert(glyphs, {
			Att = att, Label = label, Stroke = stroke, Vel = dir * speed * (0.7 + math.random() * 0.6),
			Spin = (math.random() - 0.5) * 720, Born = os.clock(), Life = 0.7 + math.random() * 0.3,
		})
	end
end
local function stepGlyphs(dt: number)
	local now = os.clock()
	for i = #glyphs, 1, -1 do
		local g = glyphs[i]
		local t = (now - g.Born) / g.Life
		if t >= 1 or not g.Att.Parent then
			g.Att:Destroy()
			table.remove(glyphs, i)
		else
			g.Vel += Vector3.new(0, -18 * dt, 0)
			g.Att.WorldPosition += g.Vel * dt
			g.Label.Rotation += g.Spin * dt
			local fade = math.max(0, (t - 0.6) / 0.4)
			g.Label.TextTransparency = fade
			g.Stroke.Transparency = fade
		end
	end
end

-- a star of short gold streaks flying out over the surface that was hit (a flat disc read as a dull grey circle)
local function hitRing(at: Vector3, normal: Vector3?, color: Color3)
	local n = normal or (camera.CFrame.Position - at).Unit
	local side = if math.abs(n.Y) < 0.9 then n:Cross(Vector3.yAxis).Unit else n:Cross(Vector3.xAxis).Unit
	local up = side:Cross(n).Unit
	local start = math.random() * math.pi
	for i = 1, 7 do
		local a = start + i * (math.pi * 2 / 7) + (math.random() - 0.5) * 0.4
		local dir = side * math.cos(a) + up * math.sin(a)
		local from = at + n * 0.08 + dir * 0.25
		local streak = fxPart(Vector3.new(0.09, 0.09, 0.7), CFrame.lookAt(from, from + dir), color, 0.05)
		TweenService:Create(streak, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = CFrame.lookAt(from + dir * 1.3, from + dir * 2.3), Size = Vector3.new(0.03, 0.03, 0.2), Transparency = 1,
		}):Play()
		Debris:AddItem(streak, 0.24)
	end
end

-- a short camera shake on our own hits (the offset is undone before the camera scripts run, so it never drifts)
local shakeUntil, shakeAmp = 0, 0
local shakeOffset = CFrame.identity
RunService:BindToRenderStep("WH_WeaponShakeUndo", Enum.RenderPriority.Camera.Value - 1, function()
	if shakeOffset ~= CFrame.identity then
		camera.CFrame = camera.CFrame * shakeOffset:Inverse()
		shakeOffset = CFrame.identity
	end
end)
RunService:BindToRenderStep("WH_WeaponShake", Enum.RenderPriority.Camera.Value + 1, function()
	local now = os.clock()
	if now < shakeUntil then
		local k = (shakeUntil - now) / 0.18 * shakeAmp
		shakeOffset = CFrame.Angles(math.rad((math.random() - 0.5) * k), math.rad((math.random() - 0.5) * k), 0)
		camera.CFrame = camera.CFrame * shakeOffset
	end
end)

-- the bat lands: gold sparks, card suits, a ring, the wood hit; our own hit also jolts the bat and the camera
local function batImpact(def: WeaponConfig.WeaponDef, at: Vector3, normal: Vector3?, own: boolean, combo: number)
	sparks(at, normal, GOLD, 10)
	suitBurst(at + (normal or Vector3.zero) * 0.3, 5, 9, if own then 0.9 else 1.1)
	hitRing(at, normal, GOLD)
	local spot = Instance.new("Attachment")
	spot.WorldPosition = at
	spot.Parent = workspace.Terrain
	Debris:AddItem(spot, 3)
	playSound(def, "Hit", spot, own)
	if combo == 2 then
		playSound(def, "Crack", spot, own) -- the backhand cracks
	end
	if own then
		viewKickAt = os.clock()
		shakeUntil = os.clock() + 0.18
		shakeAmp = 1.6
	end
end

----------------------------------------------------------------------------------------------------
-- The card fan (user 2026-11-16): every round is one of its 5 cards. A throw sends that card flying flat and spinning
-- with a gold / purple trail; it sticks edge-first in what it hits (then fades), with gold sparks, gold streaks, a
-- splash of poker chips, card suits and the card's own value ("A♥") rising from the hit.
----------------------------------------------------------------------------------------------------

local RANKS = { "A", "K", "Q", "J", "10" }
local SUIT_OF = { "\u{2665}", "\u{2660}", "\u{2666}", "\u{2663}", "\u{2665}" }
local RED_CARD = { true, false, true, false, true }
local CARD_SPEED = 110 -- studs / s
local CARD_SCALE = 1.5 -- a thrown card is drawn bigger than in the fan, to read in flight
local cardTemplates: { [number]: Model } = {}

-- a lone card (Centre = its own middle, Y along its length, Z out of its face) with its trail
local function cardTemplate(i: number): Model?
	local cached = cardTemplates[i]
	if cached then
		return cached
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local weapons = assets and assets:FindFirstChild("Weapons")
	local fan = weapons and weapons:FindFirstChild("CardFan")
	local g = fan and fan:FindFirstChild("Card" .. i)
	if not fan or not g or not fan:IsA("Model") then
		return nil
	end
	local c = g:GetAttribute("Centre")
	local a = g:GetAttribute("Angle")
	local hcf = if fan.PrimaryPart then fan.PrimaryPart.CFrame else CFrame.identity
	local frame = hcf * CFrame.new(if typeof(c) == "Vector3" then c else Vector3.zero) * CFrame.Angles(0, 0, if typeof(a) == "number" then a else 0)
	local m = Instance.new("Model")
	m.Name = "WH_ThrownCard"
	local centre = Instance.new("Part")
	centre.Name = "Centre"
	centre.Size = Vector3.new(0.1, 0.1, 0.1)
	centre.Transparency = 1
	centre.Anchored = true
	centre.CanCollide = false
	centre.CanQuery = false
	centre.CanTouch = false
	centre.CFrame = frame
	centre.Parent = m
	for _, p in g:GetDescendants() do
		if p:IsA("BasePart") then
			p:Clone().Parent = m
		end
	end
	m.PrimaryPart = centre
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.36, 0)
	a0.Parent = centre
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.36, 0)
	a1.Parent = centre
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = ColorSequence.new(GOLD, Color3.fromRGB(170, 90, 255))
	trail.Transparency = NumberSequence.new(0.3, 1)
	trail.LightEmission = 0.8
	trail.Lifetime = 0.14
	trail.FaceCamera = true
	trail.Parent = centre
	local glow = Instance.new("PointLight")
	glow.Color = GOLD
	glow.Brightness = 1.5
	glow.Range = 5
	glow.Parent = centre
	cardTemplates[i] = m
	return m
end

-- poker chips popping out of a hit
local CHIP_COLORS = { Color3.fromRGB(200, 30, 40), Color3.fromRGB(25, 25, 30), GOLD, Color3.fromRGB(240, 235, 225), Color3.fromRGB(40, 90, 200) }
type Chip = { Part: BasePart, Vel: Vector3, Spin: Vector3, Born: number }
local chips: { Chip } = {}
local function chipSplash(at: Vector3, normal: Vector3?, count: number)
	local n = normal or Vector3.yAxis
	for _ = 1, count do
		if #chips >= 40 then
			break
		end
		local chip = fxPart(Vector3.new(0.06, 0.34, 0.34), CFrame.new(at + n * 0.15) * CFrame.Angles(math.random() * 6.28, math.random() * 6.28, 0), CHIP_COLORS[math.random(#CHIP_COLORS)], 0, Enum.PartType.Cylinder)
		chip.Material = Enum.Material.SmoothPlastic
		local v = n * 5 + Vector3.new(math.random() - 0.5, math.random() * 0.8 + 0.5, math.random() - 0.5) * 9
		table.insert(chips, { Part = chip, Vel = v, Spin = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 24, Born = os.clock() })
	end
end
local function stepChips(dt: number)
	local now = os.clock()
	for i = #chips, 1, -1 do
		local c = chips[i]
		local age = now - c.Born
		if age >= 0.75 or not c.Part.Parent then
			c.Part:Destroy()
			table.remove(chips, i)
		else
			c.Vel += Vector3.new(0, -30 * dt, 0)
			c.Part.CFrame = (c.Part.CFrame + c.Vel * dt) * CFrame.Angles(c.Spin.X * dt, c.Spin.Y * dt, c.Spin.Z * dt)
			if age > 0.45 then
				c.Part.Transparency = (age - 0.45) / 0.3
			end
		end
	end
end

-- the card's value rising from the hit, like a dealer's call
local function rankPop(at: Vector3, card: number)
	local att = Instance.new("Attachment")
	att.Name = "WH_Suit"
	att.Position = at
	att.Parent = workspace.Terrain
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(2.4, 1.2)
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	gui.Adornee = att
	gui.Parent = att
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = RANKS[card] .. SUIT_OF[card]
	label.TextScaled = true
	label.FontFace = GLYPH_FONT
	label.TextColor3 = if RED_CARD[card] then Color3.fromRGB(235, 40, 55) else Color3.fromRGB(245, 240, 230)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = GOLD
	stroke.Parent = label
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = label
	label.Parent = gui
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(att, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = at + Vector3.new(0, 1.6, 0) }):Play()
	task.delay(0.5, function()
		TweenService:Create(label, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(0.4), { Transparency = 1 }):Play()
	end)
	Debris:AddItem(att, 1)
end

local function cardImpact(def: WeaponConfig.WeaponDef, at: Vector3, normal: Vector3?, card: number, own: boolean)
	sparks(at, normal, GOLD, 10)
	hitRing(at, normal, GOLD)
	chipSplash(at, normal, 5)
	suitBurst(at + (normal or Vector3.zero) * 0.3, 3, 8, if own then 0.8 else 1.0)
	rankPop(at + (normal or Vector3.zero) * 0.7, card)
	local spot = Instance.new("Attachment")
	spot.WorldPosition = at
	spot.Parent = workspace.Terrain
	Debris:AddItem(spot, 3)
	playSound(def, "Hit", spot, own)
	playSound(def, "Chips", spot, own)
	if own then
		shakeUntil = os.clock() + 0.12
		shakeAmp = 0.8
	end
end

type Flying = { Model: Model, From: Vector3, To: Vector3, Born: number, Dur: number, Hit: boolean, Normal: Vector3?, Def: WeaponConfig.WeaponDef, Card: number, Own: boolean, Spin: number }
local flying: { Flying } = {}

local function fadeCard(m: Model, time: number)
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and p.Name ~= "Centre" then
			TweenService:Create(p, TweenInfo.new(time), { Transparency = 1 }):Play()
		elseif p:IsA("Trail") then
			p.Enabled = false
		elseif p:IsA("PointLight") then
			p.Enabled = false
		end
	end
	Debris:AddItem(m, time + 0.05)
end

local function cardLands(f: Flying)
	local m = f.Model
	if not f.Hit then
		fadeCard(m, 0.2)
		return
	end
	-- stuck edge-first: the card's length (Y) out of the surface, its face across the flight, a random lean
	local n = f.Normal or (f.From - f.To).Unit
	local dir = (f.To - f.From).Unit
	local x = dir:Cross(n)
	if x.Magnitude < 0.05 then
		x = n:Cross(if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis)
	end
	x = x.Unit
	local z = x:Cross(n).Unit
	m:PivotTo(CFrame.fromMatrix(f.To + n * 0.22 * CARD_SCALE, x, n, z) * CFrame.Angles(0, 0, math.rad(math.random(-20, 20))))
	cardImpact(f.Def, f.To, f.Normal, f.Card, f.Own)
	task.delay(1.1, function()
		if m.Parent then
			fadeCard(m, 0.35)
		end
	end)
end

local function stepFlying(now: number)
	for i = #flying, 1, -1 do
		local f = flying[i]
		if not f.Model.Parent then
			table.remove(flying, i)
			continue
		end
		local t = (now - f.Born) / f.Dur
		if t >= 1 then
			table.remove(flying, i)
			cardLands(f)
		else
			local pos = f.From:Lerp(f.To, t)
			local d = f.To - f.From
			local base = if d.Magnitude > 0.01 then CFrame.lookAt(pos, pos + d) else CFrame.new(pos)
			-- flat (face up) and spinning, like a dealer's throw
			f.Model:PivotTo(base * CFrame.Angles(math.rad(-90), 0, 0) * CFrame.Angles(0, 0, (now - f.Born) * f.Spin))
		end
	end
end

throwCard = function(who: Player, def: WeaponConfig.WeaponDef, muzzle: Attachment?, from: Vector3, to: Vector3, hit: boolean, normal: Vector3?, own: boolean, card: number)
	local start = if muzzle then muzzle.WorldPosition else from
	local t = cardTemplate(card)
	if not t then
		if hit then
			sparks(to, normal, GOLD, 8)
		end
		return
	end
	local m = t:Clone()
	m:ScaleTo(CARD_SCALE)
	m:PivotTo(CFrame.new(start))
	m.Parent = fxFolder
	local dist = (to - start).Magnitude
	table.insert(flying, {
		Model = m, From = start, To = to, Born = os.clock(), Dur = math.max(0.06, dist / CARD_SPEED), Hit = hit, Normal = normal,
		Def = def, Card = card, Own = own, Spin = (if math.random() < 0.5 then -1 else 1) * 26,
	})
	if not own then
		sparks(start, nil, GOLD, 4) -- a flick of gold where the card leaves the fan
	end
end

-- other players' card fans show the cards they have left (their WeaponAmmo; a full hand while reloading)
local function stepOtherFans()
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local held = heldWeapon(other)
			if held and held:GetAttribute("WeaponId") == "CardFan" then
				local ammo = other:GetAttribute("WeaponAmmo")
				local shown = if other:GetAttribute("WeaponReloading") == true then 5 elseif typeof(ammo) == "number" then ammo else 5
				if held:GetAttribute("WH_Shown") ~= shown then
					held:SetAttribute("WH_Shown", shown) -- set here only: it does not replicate
					for i = 1, 5 do
						local g = held:FindFirstChild("Card" .. i)
						if g then
							for _, p in g:GetDescendants() do
								if p:IsA("BasePart") then
									p.LocalTransparencyModifier = if i <= shown then 0 else 1
								end
							end
						end
					end
				end
			end
		end
	end
end

-- other players' weapons: their equip sound when one comes out; bats also sparkle and puff card suits
local seenHeld: { [Model]: boolean } = {}
local function scanHeld()
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local held = heldWeapon(other)
			if held and not seenHeld[held] then
				seenHeld[held] = true
				local id = held:GetAttribute("WeaponId")
				local def = if typeof(id) == "string" then WeaponConfig.ById[id] else nil
				if id == "BaseballBat" then
					ensureSparkle(held, 1)
					local tip = held:FindFirstChild("Tip", true)
					if tip and tip:IsA("Attachment") then
						suitBurst(tip.WorldPosition, 4, 6, 1.0)
					end
				end
				if def then
					playSound(def, "Equip", held.PrimaryPart, false)
				end
			end
		end
	end
	for m in seenHeld do
		if not m.Parent then
			seenHeld[m] = nil
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Own attacks
----------------------------------------------------------------------------------------------------

-- where the crosshair (screen centre) points, and the direction from the head to it
local function aimFrom(eye: Vector3, range: number, screenPoint: Vector2?): (Vector3, Vector3, RaycastResult?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance, fxFolder }
	params.IgnoreWater = true
	local ray = if screenPoint then camera:ViewportPointToRay(screenPoint.X, screenPoint.Y) else camera:ViewportPointToRay(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
	local camHit = workspace:Raycast(ray.Origin, ray.Direction * (range + 40), params)
	local target = if camHit then camHit.Position else ray.Origin + ray.Direction * (range + 40)
	local dir = target - eye
	if dir.Magnitude < 0.1 then
		dir = ray.Direction
	end
	dir = dir.Unit
	local res = workspace:Raycast(eye, dir * range, params)
	return dir, if res then res.Position else eye + dir * range, res
end

local refreshHud: () -> () = function() end
local localCombo, lastLocalSwing = 0, -10

local lastReloadCue = 0
-- (Agent A, 2026-11-22) R with a full magazine: "MAGAZINE FULL" at the crosshair and a dull tick, no reload asked
local function magFull(): boolean
	local def = selectedDef()
	if def and def.Kind == "Gun" and (def.MagSize or 0) > 0 and localAmmo >= (def.MagSize or 0) then
		Feedback.tag("MAGAZINE FULL", Feedback.Colors.Grey, "Dud")
		return true
	end
	return false
end
-- the Royal Flush's count to its five-card flush (the server fans every FlushEvery-th shot), from our own shots
local flushCount = 0
local function attackOnce(screenPoint: Vector2?)
	local def = selectedDef()
	if not def or not isOut() or inMenu() then
		return
	end
	local eye = eyeOf(player.Character)
	if not eye then
		return
	end
	local now = os.clock()
	if now < nextLocal then
		return
	end
	local dir, to, res = aimFrom(eye, def.Range, screenPoint)
	if def.Kind == "Melee" then
		nextLocal = now + (def.Cooldown or 0.6)
		-- the same combo rule as the server: within 1.2 s the next swing comes back the other way
		localCombo = if now - lastLocalSwing < 1.2 then (localCombo % 2) + 1 else 1
		lastLocalSwing = now
		weaponUse:FireServer("Attack", dir, eye)
		playSwing(player, def, true, localCombo)
		return
	end
	if reloading() then
		-- (Agent A, 2026-11-22) a press while reloading says so at the crosshair, at most every 0.6 s
		if now - lastReloadCue > 0.6 then
			lastReloadCue = now
			Feedback.tag("RELOADING...", Feedback.Colors.Grey, "Dud")
		end
		return
	end
	if localAmmo <= 0 then
		nextLocal = now + 0.3
		playSound(def, "Empty", nil, true)
		Feedback.tag("EMPTY: RELOADING", Feedback.Colors.Gold) -- (Agent A, 2026-11-22: the "0 / N" sat far from the aim)
		weaponUse:FireServer("Reload")
		return
	end
	localAmmo -= 1
	nextLocal = now + (def.FireDelay or 0.2)
	weaponUse:FireServer("Attack", dir, eye)
	playShot(player, def, to, res ~= nil, if res then res.Normal else nil, true, localAmmo + 1)
	refreshHud()
end

local lastPressAttack = -10 -- the last attack from a mouse button / gamepad press

local function toggle()
	if inMenu() then
		return
	end
	if next(ownedSet()) == nil then
		-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) with no weapon the MAX TOOL slot takes key 2
		-- (StarterPlayerScripts/MaxToolClient): no ARMORY notice then
		local heistHud = player:FindFirstChildOfClass("PlayerGui") and player.PlayerGui:FindFirstChild("HeistHud")
		if heistHud and (heistHud:GetAttribute("MaxSlot") == true or heistHud:GetAttribute("PiggySlot") == true) then -- (A, 2026-12-13) or the PIGGY POP's
			return
		end
		-- (Agent A, 2026-11-21) the server's "buy one at the ARMORY" never came (nothing was sent): say it here
		if player:GetAttribute("InGame") == true then
			Feedback.notice("No weapon yet: buy one at the ARMORY", "bad")
		end
		return
	end
	holdingAttack = false
	weaponUse:FireServer("Toggle")
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if Device.isKey("Slot2", input.KeyCode) then
		toggle()
		return
	end
	if not isOut() then
		return
	end
	if Device.isKey("Reload", input.KeyCode) then
		if magFull() then
			return
		end
		weaponUse:FireServer("Reload")
	elseif TOOL_KEYS[input.KeyCode] then
		-- a tool key: the weapon goes away (ToolController equips that tool)
		holdingAttack = false
		weaponUse:FireServer("Holster")
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 or ATTACK_KEYS[input.KeyCode] then
		holdingAttack = true
		lastPressAttack = os.clock()
		attackOnce(nil)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or ATTACK_KEYS[input.KeyCode] then
		holdingAttack = false
	end
end)

UserInputService.TouchTapInWorld:Connect(function(position, processedByUI)
	-- a click can also arrive as a tap (seen in Studio): one attack per press
	if processedByUI or not isOut() or os.clock() - lastPressAttack < 0.4 then
		return
	end
	attackOnce(position)
end)

-- on-screen controls (the touch pad and the HUD's slots, through Device's action bus)
Device.on("Slot2", function(down)
	if down then
		toggle()
	end
end)
Device.on("Slot1", function(down)
	if down and isOut() then
		holdingAttack = false
		weaponUse:FireServer("Holster")
	end
end)
Device.on("Use", function(down)
	if not isOut() then
		return
	end
	holdingAttack = down
	if down then
		lastPressAttack = os.clock()
		attackOnce(nil)
	end
end)
Device.on("Reload", function(down)
	if down and isOut() and not magFull() then
		weaponUse:FireServer("Reload")
	end
end)

----------------------------------------------------------------------------------------------------
-- Hit marker (2026-11-16, world events): our swing or shot hit an enemy (the server says so in WeaponFx: Enemy = true)
----------------------------------------------------------------------------------------------------

local hitGui = Instance.new("ScreenGui")
hitGui.Name = "WH_HitMarker"
hitGui.IgnoreGuiInset = true
hitGui.ResetOnSpawn = false
hitGui.DisplayOrder = 6
hitGui.Parent = player:WaitForChild("PlayerGui")
local hitMarker = Instance.new("Frame")
hitMarker.AnchorPoint = Vector2.new(0.5, 0.5)
hitMarker.Position = UDim2.fromScale(0.5, 0.5)
hitMarker.Size = UDim2.fromOffset(34, 34)
hitMarker.BackgroundTransparency = 1
hitMarker.Visible = false
hitMarker.Parent = hitGui
local hitScale = Instance.new("UIScale")
hitScale.Parent = hitMarker
for i = 0, 3 do
	local a = math.rad(45 + 90 * i)
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Size = UDim2.fromOffset(11, 3)
	bar.Position = UDim2.new(0.5, math.cos(a) * 10, 0.5, math.sin(a) * 10)
	bar.Rotation = 45 + 90 * i
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	bar.BorderSizePixel = 0
	local st = Instance.new("UIStroke")
	st.Thickness = 1.2
	st.Parent = bar
	bar.Parent = hitMarker
end
local hitToken = 0
local killStreak, lastKillAt = 0, -10 -- (A, 2026-11-29 sound pass) kill streak for the Kill cue pitch
local hitSoundId = "rbxassetid://9114126496" -- Pro Sound Effects: Dominoes Smack 18 (SFX), a tick (EventConfig.Sounds.EnemyHit)
-- A knock-out (Agent A, 2026-11-22; the server sends Kill = true) reads apart from a hit: red bars, a bigger pop that
-- stays a moment longer, and a heavier tick.
local function showHitMarker(kill: boolean?)
	hitToken += 1
	local my = hitToken
	hitMarker.Visible = true
	local colour = if kill then Color3.fromRGB(255, 60, 60) else Color3.new(1, 1, 1)
	for _, bar in hitMarker:GetChildren() do
		if bar:IsA("Frame") then
			bar.BackgroundColor3 = colour
		end
	end
	hitScale.Scale = if kill then 1.9 else 1.35
	TweenService:Create(hitScale, TweenInfo.new(if kill then 0.22 else 0.12, if kill then Enum.EasingStyle.Back else Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = if kill then 1.15 else 1 }):Play()
	-- (A, 2026-11-29 sound pass) pooled tick (was a new Sound per play); a kill = Kill cue pitched up by the streak (KOs within 2 s, cap 5) + a softer tick
	if kill then
		local now = os.clock()
		killStreak = if now - lastKillAt <= 2 then math.min(killStreak + 1, 5) else 1
		lastKillAt = now
		Feedback.play("Kill", { speed = 1.06 ^ killStreak })
		Feedback.playId(hitSoundId, 0.25, 1.2)
	else
		Feedback.playId(hitSoundId, 0.35, 1.5)
	end
	task.delay(if kill then 0.4 else 0.16, function()
		if my == hitToken then
			hitMarker.Visible = false
		end
	end)
end

----------------------------------------------------------------------------------------------------
-- Server events (everyone's effects; our own swings and shots were already shown)
----------------------------------------------------------------------------------------------------

weaponFx.OnClientEvent:Connect(function(kind: string, who: Player, id: string, data: { [string]: any })
	local def = WeaponConfig.ById[id]
	if not def or typeof(who) ~= "Instance" or not who:IsA("Player") then
		return
	end
	local own = who == player
	if own and (kind == "Swing" or kind == "Shot") and data and data.Enemy == true then
		showHitMarker(data.Kill == true)
	end
	if kind == "Swing" then
		if not own then
			playSwing(who, def, false, if data and typeof(data.Combo) == "number" then data.Combo else 1)
		end
		local hit = data and data.Hit
		if typeof(hit) == "Vector3" then
			local normal = if typeof(data.Normal) == "Vector3" then data.Normal else nil
			local combo = if typeof(data.Combo) == "number" then data.Combo else 1
			-- the bat reaches the target about 0.2 s into the swing
			task.delay(if own then 0.12 else 0.2, function()
				batImpact(def, hit, normal, own, combo)
			end)
		end
	elseif kind == "Shot" then
		if own and typeof((def :: any).FlushEvery) == "number" then
			flushCount = if data and data.Flush then 0 else flushCount + 1
			refreshHud()
		end
		local cards = data and data.Cards
		if def.Rig == "RoyalFlush" and data and data.Flush == true and typeof(cards) == "table" then
			-- the FIVE-CARD FLUSH: every card of the fan flies (the own middle one already flew at the click)
			local eye = eyeOf(who.Character)
			local muzzle = muzzleOf(who)
			local middle = math.ceil(#cards / 2)
			for k, c in cards do
				if typeof(c) == "table" and typeof(c.To) == "Vector3" and eye and not (own and k == middle) then
					throwCard(who, def, muzzle, eye, c.To, (c.Hits or 0) > 0, nil, own, ((k - 1) % 5) + 1)
				end
			end
			playSound(def, "Flush", if own then nil else muzzle, own)
			if own then
				FlushFX.play(flushRig, "FiveCardFlush")
			end
			if not own then
				local arm = if who.Character then armOf(who.Character :: Model) else nil
				if arm then
					arm.KickAt = os.clock()
				end
				playSound(def, "Shot", muzzle, false)
			end
		elseif not own then
			local to = data and data.To
			if typeof(to) == "Vector3" then
				playShot(who, def, to, data.Hit == true, if typeof(data.Normal) == "Vector3" then data.Normal else nil, false, if typeof(data.Card) == "number" then data.Card else 5)
			end
		end
	elseif kind == "Reload" then
		local character = who.Character
		if def.Rig == "RoyalFlush" and own then
			FlushFX.play(flushRig, "Reload")
		end
		if def.Rig == "CasinoPistol" then
			-- the package's reload: magazine out / in, tilt, left hand on the magazine (no arm dip)
			local rig = if own then viewRig else heldPistolRig(who, def)
			if rig then
				PistolFX.reload(rig, def.ReloadTime or 1.8)
			end
		else
			local arm = if character then armOf(character) else nil
			if arm then
				arm.ReloadAt = os.clock()
				arm.ReloadDur = def.ReloadTime or 1
			end
			if own then
				viewReloadAt = os.clock()
				viewReloadDur = def.ReloadTime or 1
			end
		end
		local held = heldWeapon(who)
		local at = if held then held.PrimaryPart else nil
		if def.Thrown == "Card" then
			-- the viewmodel's reload: fold (0-35 %), shuffle (35-65 %), fan out (65-100 %)
			local T = def.ReloadTime or 1
			playSound(def, "Fold", at, own)
			task.delay(T * 0.35, function()
				playSound(def, "Reload", at, own)
			end)
			task.delay(T * 0.65, function()
				playSound(def, "FanOut", at, own)
			end)
		else
			playSound(def, "Reload", at, own) -- (the casino pistol has none: its markers play MagOut / MagIn / Rack)
		end
	elseif kind == "Empty" then
		if not own then
			playSound(def, "Empty", muzzleOf(who), false)
		end
	elseif kind == "Bought" and own then
		-- (Agent A, 2026-11-21: a weapon purchase had no effect of its own) the coin cascade the tools play, beside the
		-- server's green notice
		Feedback.playId("rbxassetid://95449607399192", 0.6)
	end
end)

----------------------------------------------------------------------------------------------------
-- Hold pose while the weapon is out (the default "toolnone" arm pose, as the tools)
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
-- HUD: the weapon slot
----------------------------------------------------------------------------------------------------

local playerGui = player:WaitForChild("PlayerGui")
local hud = playerGui:WaitForChild("HeistHud", 20) :: ScreenGui?
local FONT = Font.fromEnum(Enum.Font.FredokaOne)

local gui = Instance.new("ScreenGui")
gui.Name = "WH_WeaponHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.DisplayOrder = if hud then hud.DisplayOrder else 5
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local slotFrame = Instance.new("Frame")
slotFrame.Name = "WeaponSlot"
slotFrame.AnchorPoint = Vector2.new(0.5, 1)
slotFrame.Size = UDim2.fromOffset(104, 104)
slotFrame.BackgroundTransparency = 1
slotFrame.Visible = false
slotFrame.Parent = gui
local fit = Instance.new("UIScale")
fit.Name = "Fit"
fit.Parent = slotFrame

local stage = Instance.new("Frame")
stage.Name = "Stage"
stage.AnchorPoint = Vector2.new(0.5, 0.5)
stage.Position = UDim2.fromScale(0.5, 0.5)
stage.Size = UDim2.fromScale(1, 1)
stage.BackgroundTransparency = 1
stage.Parent = slotFrame
local pop = Instance.new("UIScale")
pop.Name = "Pop"
pop.Parent = stage

-- the tool slot's own look (StarterGui copy, untouched by scripts)
local template = StarterGui:FindFirstChild("HeistHud")
template = template and template:FindFirstChild("ToolSlot")
template = template and template:FindFirstChild("Stage")
template = template and template:FindFirstChild("Slot")
local slotBox: GuiObject
if template and template:IsA("GuiObject") then
	slotBox = template:Clone()
else
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromOffset(96, 96)
	f.BackgroundColor3 = Color3.new(0, 0, 0)
	f.BackgroundTransparency = 0.72
	local c = Instance.new("UICorner")
	c.Parent = f
	local s = Instance.new("UIStroke")
	s.Name = "Outline"
	s.Color = Color3.new(1, 1, 1)
	s.Thickness = 2
	s.Parent = f
	slotBox = f
end
slotBox.Name = "Slot"
slotBox.Parent = stage
local outline = slotBox:FindFirstChild("Outline") :: UIStroke?
local fill = slotBox:FindFirstChild("Fill") :: Frame?
local outlineColor = if outline then outline.Color else Color3.new(1, 1, 1)
local outlineThickness = if outline then outline.Thickness else 2
if fill then
	fill.Size = UDim2.fromScale(1, 0)
end

local preview = Instance.new("ViewportFrame")
preview.Name = "Preview"
preview.AnchorPoint = Vector2.new(0.5, 0.5)
preview.Position = UDim2.fromScale(0.5, 0.5)
preview.Size = UDim2.fromOffset(84, 84)
preview.BackgroundTransparency = 1
preview.Ambient = Color3.fromRGB(200, 200, 200)
preview.LightColor = Color3.new(1, 1, 1)
preview.Parent = stage
local previewCam = Instance.new("Camera")
previewCam.FieldOfView = 30
previewCam.Parent = preview
preview.CurrentCamera = previewCam
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the slot's box is drawn at ZIndex 3: the weapon's picture (and its
-- key, below) stood behind it, nearly black
local PICTURE_Z = if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).On then 4 else 1
preview.ZIndex = PICTURE_Z

local function textLabel(name: string, text: string, size: UDim2, pos: UDim2, anchor: Vector2, textSize: number, parent: Instance): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = FONT
	l.Text = text
	l.TextSize = textSize
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Size = size
	l.Position = pos
	l.AnchorPoint = anchor
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.Color = Color3.new(0, 0, 0)
	s.Parent = l
	l.Parent = parent
	return l
end

local badge = textLabel("Key", "2", UDim2.fromOffset(26, 26), UDim2.fromOffset(2, 2), Vector2.zero, 20, stage)
badge.ZIndex = PICTURE_Z + 1
badge.TextColor3 = GOLD
local ammoLabel = textLabel("Ammo", "", UDim2.fromOffset(160, 26), UDim2.new(0.5, 0, 0, -4), Vector2.new(0.5, 1), 20, slotFrame)
-- (B, 2026-12-01, mobile UI audit T2) on a phone the ammo line is 12+ px on screen and sits on a dark pill (set in layout)
local ammoPad = Instance.new("UIPadding")
ammoPad.Parent = ammoLabel
local ammoCorner = Instance.new("UICorner")
ammoCorner.CornerRadius = UDim.new(0, 8)
ammoCorner.Parent = ammoLabel

local button = Instance.new("TextButton")
button.Name = "Tap"
button.BackgroundTransparency = 1
button.Text = ""
button.Size = UDim2.fromScale(1, 1)
button.Parent = slotFrame
button.Activated:Connect(toggle)

gui.Parent = playerGui

local previewFor: string? = nil
local function setPreview(def: WeaponConfig.WeaponDef?)
	local id = if def then def.Id else nil
	if previewFor == id then
		return
	end
	previewFor = id
	for _, c in preview:GetChildren() do
		if c:IsA("Model") then
			c:Destroy()
		end
	end
	if not def then
		return
	end
	local model = WeaponModels.Build(def.Id)
	if model then
		model.Parent = preview
		local cf, size = model:GetBoundingBox()
		-- the card fan is seen from its face side, the others from the side
		local dir = if def.Thrown == "Card" then Vector3.new(0.25, 0.15, 1).Unit else Vector3.new(1.4, 0.5, -0.2).Unit
		previewCam.CFrame = CFrame.lookAt(cf.Position + dir * (size.Magnitude * 1.9), cf.Position)
	end
end

local function layout()
	local k = Device.hudScale()
	-- (B, 2026-12-19, phone icons; user: the UI is still too big on a phone) a phone (touch + compact screen) draws the hotbar
	-- at HeistHud's HotbarScale (HUD: 0.8 of the HUD's scale, the tool slot about 48 px): this slot, the row's slot width and
	-- HotbarShift below use it, so the weapon slot matches the tool slot. Elsewhere (no attribute) the HUD's scale, as before
	if Device.input() == "touch" and Device.compact() then
		local hs = hud and hud:GetAttribute("HotbarScale")
		if typeof(hs) == "number" and hs > 0 then
			k = hs
		end
	end
	fit.Scale = k
	-- (B, 2026-12-01, mobile UI audit T2) ammo text design size ceil(12 / k) on a phone / touch screen, on a dark pill that grows with the text
	if Device.compact() or Device.input() == "touch" then
		local ts = math.clamp(math.ceil(12 / k), 20, 28) -- (B, 2026-12-19, phone icons: up to 28, so the phone's smaller slot keeps 12 px)
		ammoLabel.TextSize = ts
		ammoLabel.AutomaticSize = Enum.AutomaticSize.X
		ammoLabel.Size = UDim2.fromOffset(0, ts + 8)
		ammoLabel.BackgroundColor3 = Color3.new(0, 0, 0)
		ammoLabel.BackgroundTransparency = 0.45
		ammoPad.PaddingLeft = UDim.new(0, 8)
		ammoPad.PaddingRight = UDim.new(0, 8)
	else
		ammoLabel.TextSize = 20
		ammoLabel.AutomaticSize = Enum.AutomaticSize.None
		ammoLabel.Size = UDim2.fromOffset(160, 26)
		ammoLabel.BackgroundTransparency = 1
		ammoPad.PaddingLeft = UDim.new(0, 0)
		ammoPad.PaddingRight = UDim.new(0, 0)
	end
	Device.badge(badge, "Slot2") -- "2", the gamepad's button, nothing on touch
	-- (Agent A, 2026-11-25, user: "ui non centrata quando si hanno piu item nell'inventario") the hotbar is centred as a
	-- group: alone, HeistHud.ToolSlot (104 px, anchored at the bottom centre, 16 px up) sits in the middle; with the weapon
	-- slot beside it the pair (104 + SLOT_GAP + 104) is centred: the tool slot half a slot plus half the gap left of the
	-- middle, the weapon slot as far right. The shift goes on HeistHud as HotbarShift (design px): on touch HUD fit()
	-- moves the bag / token readouts left by as much.
	-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7; user: "the slot should be on the right, when you have
	-- no gun its the second slot, if you have the gun its the third") the MAX TOOL slot (StarterPlayerScripts/MaxToolClient:
	-- PlayerGui.WH_MaxTool.Slot, shown while HeistHud's attribute MaxSlot is true) joins the row at its right end, and the
	-- row of 1-3 slots stays centred. half = how far the tool slot sits left of the middle (was 0 or 52 + SLOT_GAP / 2).
	local maxGui = playerGui:FindFirstChild("WH_MaxTool")
	local maxSlot = maxGui and maxGui:FindFirstChild("Slot")
	local maxOn = hud ~= nil and hud:GetAttribute("MaxSlot") == true and maxSlot ~= nil and maxSlot:IsA("GuiObject")
	-- (A, 2026-12-13, record A-2026-12-13-throwable-slot; user: "aggiungi un altro slot a robux, slot 3, il guanto va al 4")
	-- the PIGGY POP slot (StarterPlayerScripts/PiggyPopClient: PlayerGui.WH_PiggyPop.Slot, shown while HeistHud's attribute
	-- PiggySlot is true) sits after the weapon slot and before the MAX TOOL slot
	local piggyGui = playerGui:FindFirstChild("WH_PiggyPop")
	local piggySlot = piggyGui and piggyGui:FindFirstChild("Slot")
	local piggyOn = hud ~= nil and hud:GetAttribute("PiggySlot") == true and piggySlot ~= nil and piggySlot:IsA("GuiObject")
	-- (B, 2026-12-19, phone UI; user: "One R$ slot, after 60 s") a phone (touch + compact screen): the PIGGY and MAX slots
	-- hide (their clients) and the 44 px R$ slot (WH_RobuxSlot.Slot, built at the end of this section) stands for both at
	-- the row's right end, centred on the tool slot's height; the slots are 3 px apart (their boxes about 8), and the row
	-- moves left as much as it takes (up to 48 px) to leave the buff row (PerkBadges) one 44 px icon and its 8 px before
	-- the FIRE / VACUUM button (read as PerkBadges.place reads it). PC, tablets and gamepads: unchanged below
	-- (B, 2026-12-20, record B-2026-12-20-phone-robux-picker; user: two passes on screen, not one) room for TWO small buff
	-- icons (2 x 36 + 6 = 78 px), not one 44 px icon: with the weapon slot shown the buff row had ~57 px and fell back to
	-- one icon; still up to 48 px of shift
	-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the new phone HUD: the whole bottom band from one place
	-- (Shared/PhoneHud.band): pockets | tool, weapon, PIGGY, MAX | buffs | FIRE / GRAB. HUD reads HotbarFit (the slots' shrink
	-- on the smallest phones) and BandPocketX (the pockets' left edge, px); it publishes PocketW (their width, px)
	local phoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
	if phoneHud.On and hud and Device.input() == "touch" and Device.compact() and gui.AbsoluteSize.X > 0 then
		local size, origin = gui.AbsoluteSize, gui.AbsolutePosition
		local touchGui = playerGui:FindFirstChild("TouchGui")
		local jump = touchGui and touchGui:FindFirstChild("JumpButton", true)
		local jumpLeft, js = 0, 0
		if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
			jumpLeft, js = jump.AbsolutePosition.X - origin.X, jump.AbsoluteSize.X
		else
			local small = math.min(size.X, size.Y) <= 500
			js = if small then 70 else 120
			jumpLeft = size.X - (if small then 95 else 170)
		end
		local slots: { GuiObject } = {}
		local bandTool = hud:FindFirstChild("ToolSlot")
		if bandTool and bandTool:IsA("GuiObject") then
			table.insert(slots, bandTool)
		end
		if slotFrame.Visible then
			table.insert(slots, slotFrame)
		end
		if piggyOn and piggySlot and piggySlot:IsA("GuiObject") then
			table.insert(slots, piggySlot)
		end
		if maxOn and maxSlot and maxSlot:IsA("GuiObject") then
			table.insert(slots, maxSlot)
		end
		local pocketW = hud:GetAttribute("PocketW")
		local base = Device.hudScale() * 0.8 -- (HUD's scale of a phone's slots)
		local band = phoneHud.band(size.X, base, math.max(1, #slots), if typeof(pocketW) == "number" then pocketW else 104,
			math.min(size.X - 12, jumpLeft - 12 - math.clamp(js * 1.25, 84, 150)) - 4)
		fit.Scale = band.Scale
		for i, s in slots do
			s.Position = UDim2.new(0, math.floor(band.Left + (i - 1) * band.Step + band.Slot / 2 + 0.5), 1, -16)
		end
		for name, v in { HotbarFit = band.Scale / base, BandPocketX = band.Pocket, HotbarShift = (size.X / 2 - band.Left - band.Slot / 2) / band.Scale } do
			local was = hud:GetAttribute(name)
			if typeof(was) ~= "number" or math.abs(was - v) > 0.001 then
				hud:SetAttribute(name, v)
			end
		end
		return
	end
	if Device.input() == "touch" and Device.compact() then
		local rsGui = playerGui:FindFirstChild("WH_RobuxSlot")
		local rs = rsGui and rsGui:FindFirstChild("Slot")
		local rsOn = rs ~= nil and rs:IsA("GuiObject") and rs.Visible
		local gapPx = 3
		local slotPx = 104 * k
		local rsPx = if rs and rs:IsA("GuiObject") then rs.Size.X.Offset else 44
		local total = slotPx + (if slotFrame.Visible then gapPx + slotPx else 0) + (if rsOn then gapPx + rsPx else 0)
		local shiftPx = 0
		local size, origin = gui.AbsoluteSize, gui.AbsolutePosition
		if size.X > 0 then
			local touchGui = playerGui:FindFirstChild("TouchGui")
			local jump = touchGui and touchGui:FindFirstChild("JumpButton", true)
			local jumpLeft, js = 0, 0
			if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
				jumpLeft, js = jump.AbsolutePosition.X - origin.X, jump.AbsoluteSize.X
			else
				local small = math.min(size.X, size.Y) <= 500
				js = if small then 70 else 120
				jumpLeft = size.X - (if small then 95 else 170)
			end
			local fireLeft = math.min(size.X - 12, jumpLeft - 12 - math.clamp(js * 1.25, 84, 150) - 10)
			shiftPx = math.clamp(size.X / 2 + total / 2 - (fireLeft - 8 - (2 * 36 + 6)), 0, 48) -- (B, 2026-12-20: was 44, one icon)
		end
		local x = -total / 2 - shiftPx -- the row's left end, px from the middle
		local toolX = x + slotPx / 2
		local phoneToolSlot = hud and hud:FindFirstChild("ToolSlot")
		if phoneToolSlot and phoneToolSlot:IsA("GuiObject") then
			phoneToolSlot.Position = UDim2.new(0.5, toolX, 1, -16)
		end
		x += slotPx + gapPx
		slotFrame.Position = UDim2.new(0.5, x + slotPx / 2, 1, -16)
		if slotFrame.Visible then
			x += slotPx + gapPx
		end
		if rsOn and rs and rs:IsA("GuiObject") then
			rs.Position = UDim2.new(0.5, x + rsPx / 2, 1, -16 - (slotPx - rsPx) / 2)
		end
		local shift = -toolX / k -- design px: how far the tool slot sits left of the middle (HUD's readouts follow it)
		if hud and hud:GetAttribute("HotbarShift") ~= shift then
			hud:SetAttribute("HotbarShift", shift)
		end
		return
	end
	local count = 1 + (if slotFrame.Visible then 1 else 0) + (if piggyOn then 1 else 0) + (if maxOn then 1 else 0)
	local step = 104 + SLOT_GAP
	local half = (count - 1) * step / 2
	slotFrame.Position = UDim2.new(0.5, (step - half) * k, 1, -16) -- (Agent A, 2026-11-24, HUD layout: 16 px, as the tool slot)
	local toolSlot = hud and hud:FindFirstChild("ToolSlot")
	if toolSlot and toolSlot:IsA("GuiObject") then
		toolSlot.Position = UDim2.new(0.5, -half * k, 1, -16)
	end
	local index = 1 + (if slotFrame.Visible then 1 else 0)
	if piggyOn and piggySlot and piggySlot:IsA("GuiObject") then
		piggySlot.Position = UDim2.new(0.5, (index * step - half) * k, 1, -16)
		index += 1
	end
	if maxOn and maxSlot and maxSlot:IsA("GuiObject") then
		maxSlot.Position = UDim2.new(0.5, (index * step - half) * k, 1, -16)
	end
	if hud and hud:GetAttribute("HotbarShift") ~= half then
		hud:SetAttribute("HotbarShift", half)
	end
end

local function dimToolSlot(dim: boolean)
	local toolSlot = hud and hud:FindFirstChild("ToolSlot")
	if not toolSlot then
		return
	end
	for _, d in toolSlot:GetDescendants() do
		if d:IsA("CanvasGroup") then
			d.GroupTransparency = if dim then 0.55 else 0
		elseif d:IsA("ViewportFrame") or d:IsA("ImageLabel") then
			d.ImageTransparency = if dim then 0.55 else 0
		end
	end
end

local wasOut = false
refreshHud = function()
	local owned = ownedSet()
	local def = selectedDef()
	local showSlot = next(owned) ~= nil and not inMenu()
	if slotFrame.Visible ~= showSlot then
		slotFrame.Visible = showSlot
		layout() -- (2026-11-25) the pair re-centres when the weapon slot comes or goes
	end
	-- (B, 2026-12-01, mobile UI audit R1 / R2 / E3) the hotbar steps aside for the revive card and the game-over / victory screens on a
	-- phone or touch screen (ReviveClient sets ReviveCard, ResultsPanel sets ResultsOpen; both local attributes)
	local covered = (player:GetAttribute("ReviveCard") == true or player:GetAttribute("ResultsOpen") == true
		or (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).covered(hud)) -- (A, 2026-12-22) + under an open window
		and (Device.compact() or Device.input() == "touch")
	gui.Enabled = not inMenu() and not covered
	setPreview(def)
	local out = isOut()
	if outline then
		outline.Color = if out then GOLD else outlineColor
		outline.Thickness = if out then 3 else outlineThickness
	end
	if out ~= wasOut then
		wasOut = out
		pop.Scale = 1.12
		TweenService:Create(pop, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		dimToolSlot(out)
	end
	if not def then
		ammoLabel.Text = ""
	elseif def.Kind == "Melee" then
		ammoLabel.Text = if out then def.Name else ""
	elseif reloading() then
		ammoLabel.Text = "RELOADING"
	else
		ammoLabel.Text = string.format("%d / %d", math.max(0, localAmmo), def.MagSize or 0)
		-- (Agent A, 2026-11-22) the Royal Flush shows how close its five-card flush is
		local every = (def :: any).FlushEvery
		if typeof(every) == "number" and every > 0 then
			ammoLabel.Text ..= if flushCount >= every - 1 then "   FLUSH NEXT!" else string.format("   FLUSH %d/%d", flushCount, every)
		end
	end
	-- red when empty, amber at a quarter or less (Agent A, 2026-11-22: low ammo had no warning)
	local mag = if def then (def.MagSize or 0) else 0
	ammoLabel.TextColor3 = if def and def.Kind == "Gun" and localAmmo <= 0 then Color3.fromRGB(255, 120, 110)
		elseif def and def.Kind == "Gun" and mag > 0 and localAmmo <= math.ceil(mag * 0.25) then Color3.fromRGB(255, 190, 60)
		else Color3.new(1, 1, 1)
	ammoLabel.Visible = out
end

-- reload fill in the slot
local reloadAt = 0
local reloadDur = 1
player:GetAttributeChangedSignal("WeaponReloading"):Connect(function()
	local def = selectedDef()
	if reloading() then
		reloadAt = os.clock()
		reloadDur = if def and def.ReloadTime then def.ReloadTime else 1
	else
		reloadAt = 0
		if fill then
			fill.Size = UDim2.fromScale(1, 0)
		end
	end
	refreshHud()
end)

player:GetAttributeChangedSignal("WeaponAmmo"):Connect(function()
	localAmmo = serverAmmo()
	refreshHud()
end)

player:GetAttributeChangedSignal("WeaponOut"):Connect(function()
	holdingAttack = false
	setHoldPose(isOut())
	refreshHud()
end)
for _, name in { "Weapon", "WeaponsOwned", "InMenu", "InCutscene", "ReviveCard", "ResultsOpen", "InRackView" } do -- (B, 2026-12-01, audit R1 / E3) + the cover flags; (B, 2026-12-18) + the rack viewer
	player:GetAttributeChangedSignal(name):Connect(function()
		localAmmo = serverAmmo()
		refreshHud()
	end)
end
player.CharacterAdded:Connect(function(character)
	character:WaitForChild("Humanoid", 10)
	holdingAttack = false
	setHoldPose(isOut())
end)
-- (B, 2026-12-01, mobile UI round 2 R2-W1) on a phone / touch screen the invisible Tap (60 x 60) over the weapon slot must not take
-- input while a window is open: it lay over the furnace window's Buy button (the HUD stays Enabled under windows). Tap is hidden
-- (so it takes no input) while any window gui is on; it is recomputed from the real state on each change, no guard flags.
local WINDOW_NAMES = { WH_FurnaceUpgrade = true, WH_GameSettings = true, WH_Wheel = true, WH_Revive = true, WH_Results = true }
local watched: { [Instance]: boolean } = {}
local function windowOpen(): boolean
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then
			local kind = g:GetAttribute("FolkStud")
			if kind == "lobby" or kind == "upgrade" or WINDOW_NAMES[g.Name] then
				return true
			end
		end
	end
	return false
end
local function tapGuard()
	local phone = Device.compact() or Device.input() == "touch"
	button.Visible = not (phone and windowOpen())
	-- (B, 2026-12-19, phone UI) the R$ slot (below) reads it: no taps and no picker while a window is open
	local rs = playerGui:FindFirstChild("WH_RobuxSlot")
	if rs then
		rs:SetAttribute("WindowOpen", windowOpen())
	end
end
local function watchGui(g: Instance)
	if g:IsA("ScreenGui") and not watched[g] then
		watched[g] = true
		g:GetPropertyChangedSignal("Enabled"):Connect(tapGuard)
		g:GetAttributeChangedSignal("FolkStud"):Connect(tapGuard)
	end
end
for _, g in playerGui:GetChildren() do
	watchGui(g)
end
playerGui.ChildAdded:Connect(function(g)
	watchGui(g)
	tapGuard()
end)
playerGui.ChildRemoved:Connect(function(g)
	watched[g] = nil
	tapGuard()
end)

camera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
if hud then
	hud:GetAttributeChangedSignal("MaxSlot"):Connect(layout) -- (A, 2026-12-04) the MAX TOOL slot came or went
	hud:GetAttributeChangedSignal("PiggySlot"):Connect(layout) -- (A, 2026-12-13) the PIGGY POP slot came or went
	hud:GetAttributeChangedSignal("HotbarScale"):Connect(layout) -- (B, 2026-12-19, phone icons) the phone hotbar's scale (HUD)
	hud:GetAttributeChangedSignal("PocketW"):Connect(layout) -- (A, 2026-12-22) the pockets' plate got wider or narrower (HUD)
	;(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).onCovered(hud, function() -- (A, 2026-12-22)
		refreshHud()
	end)
end
Device.Changed:Connect(function()
	layout()
	tapGuard()
end)
-- (B, 2026-12-19, phone UI) the phone row (layout) reads Roblox's JumpButton (PlayerGui.TouchGui) only when it runs: it runs
-- again when TouchGui or its JumpButton appears or goes, and when the button changes size or place (the PlayerModule builds
-- TouchGui when touch is first used and builds / resizes JumpButton after this script's first layout). One deferred run per
-- burst of changes
do
	local relayoutQueued = false
	local function relayoutSoon()
		if not relayoutQueued then
			relayoutQueued = true
			task.defer(function()
				relayoutQueued = false
				layout()
			end)
		end
	end
	local touchConns: { RBXScriptConnection } = {}
	local jumpConns: { RBXScriptConnection } = {}
	local watchedTouch: Instance? = nil
	local watchedJump: GuiObject? = nil
	local function drop(list: { RBXScriptConnection })
		for _, c in list do
			c:Disconnect()
		end
		table.clear(list)
	end
	local function findJump()
		local tg = watchedTouch
		local j = if tg and tg.Parent then tg:FindFirstChild("JumpButton", true) else nil
		local jumpNow: GuiObject? = if j and j:IsA("GuiObject") then j else nil
		if jumpNow ~= watchedJump then
			drop(jumpConns)
			watchedJump = jumpNow
			if jumpNow then
				table.insert(jumpConns, jumpNow:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayoutSoon))
				table.insert(jumpConns, jumpNow:GetPropertyChangedSignal("AbsolutePosition"):Connect(relayoutSoon))
			end
			relayoutSoon()
		end
	end
	local function watchTouch(tg: Instance?)
		if tg == watchedTouch then
			return
		end
		drop(touchConns)
		watchedTouch = tg
		if tg then
			table.insert(touchConns, tg.DescendantAdded:Connect(function(d: Instance)
				if d.Name == "JumpButton" then
					task.defer(findJump)
				end
			end))
			table.insert(touchConns, tg.DescendantRemoving:Connect(function(d: Instance)
				if d == watchedJump then
					task.defer(findJump)
				end
			end))
		end
		findJump()
		relayoutSoon()
	end
	playerGui.ChildAdded:Connect(function(c: Instance)
		if c.Name == "TouchGui" then
			watchTouch(c)
		end
	end)
	playerGui.ChildRemoved:Connect(function(c: Instance)
		if c == watchedTouch then
			watchTouch(playerGui:FindFirstChild("TouchGui"))
		end
	end)
	watchTouch(playerGui:FindFirstChild("TouchGui"))
end
layout()
tapGuard()
refreshHud()
if isOut() then
	setHoldPose(true)
end

----------------------------------------------------------------------------------------------------
-- (B, 2026-12-19, phone UI) The R$ slot: phones only
----------------------------------------------------------------------------------------------------
-- User 2026-12-19: "One R$ slot, after 60 s" and "Two taps on phones". On a phone (touch + Device.compact()) the MAX 60s and
-- PIGGY POP slots (MaxToolClient, PiggyPopClient) hide and this one 44 px slot stands for both: PlayerGui.WH_RobuxSlot.Slot
-- (attribute HotbarSlot = true; PerkBadges counts it in the hotbar; layout() puts it at the row's right end). It shows while
-- either client's gui says PhoneShow (their rules: PromptGate.phoneSlotsOk = the first earnings in this heist + 60 s, or a
-- saved / running item), and reads "MAX 0:42" while a MAX TOOL runs. A tap opens the picker above the hotbar (where:
-- placePicker below) (WH_RobuxSlot.Picker: one button per item with its state and Roblox's price, and X); a tap on an item
-- fires that client's PhonePress (its gui's BindableEvent): the client's own press (buy, use, in hand, away), so Roblox's
-- purchase window is the second tap. Items keep their clients' look rules (PhoneTitle / PhoneTag / PhoneRobux / PhoneOff /
-- PhoneLit / PhoneTimer / PhoneSaved). The picker closes after 5 s untouched, on a tap on the world, the X, an item, a
-- window opening, the slot going away (menu, cutscene, rack view), the heist's end, the revive card, the results, a knock-out.
-- (B, 2026-12-19, phone UI) PromptGate.phoneSlotsOk also waits for a free screen (Gate.why at Robux priority: no window,
-- card, event or scene up) and stamps the Robux pacing on a phone only; saved and running items still show the slot at once.
-- While the picker is open the LocalPlayer attribute RobuxPickerOpen is true (WH_TalentBadge hides its chip under it); the
-- phone row is laid out again when Roblox's TouchGui / JumpButton appears or moves (above).
-- (B, 2026-12-19, phone UI; round-3 tester at 780 x 360) the open picker draws over the heist rail (this gui's DisplayOrder is
-- PICKER_ORDER while it is open, BASE_ORDER again once closed) and is placed clear of the HUD a tap goes to (placePicker).
-- (B, 2026-12-20, record B-2026-12-20-phone-robux-picker; user: on a phone the picker showed only the words, "non l'immagine
-- come da pc") each item button shows its picture on the left, copied from its PC slot (fillArt), the title and the price
-- beside it: 132 x 52 px buttons (were 100 x 40).
;(function()
	if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).On then
		return -- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; user: "l'icona dei robux ... la rimuovi e metti gli slot con robux subito visibili")
	end
	local RS = 44 -- px on the screen
	local IDLE = 5 -- s the picker stays open untouched
	local GREEN = Color3.fromHex("2BB24C") -- the price ribbons' green
	local RED = Color3.fromHex("E8343A")
	local GOLDEN = Color3.fromHex("FFC21A")
	local GREY = Color3.fromHex("4A4458")
	local PLATE = Color3.fromHex("160628")
	local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
	local ROBUX_ICON = "rbxasset://textures/ui/common/robux.png"
	local ITEMS = { { key = "Max", gui = "WH_MaxTool" }, { key = "Piggy", gui = "WH_PiggyPop" } }
	-- (B, 2026-12-19, phone UI) the picker's order while open: over the heist rail (UpgradeRail, 10) and the Xmas tile (11),
	-- under the notice line (WH_Notice, 70) and the windows (40+); its sizes (px on the screen); CLEAR: px kept from the HUD
	-- it avoids, EDGE: from the screen's edges
	local PICKER_ORDER = 12
	local ITEM_W, ROW_H, STACK_H, CLOSE_W, PAD, SPACE = 132, 52, 52, 36, 5, 6 -- (B, 2026-12-20: were 100, 40, 44 before the pictures)
	local ART = 44 -- (B, 2026-12-20) px, an item's picture
	local CLEAR, EDGE = 6, 8

	local function phone(): boolean
		return Device.input() == "touch" and Device.compact()
	end
	local function corner(parent: Instance, r: number)
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, r)
		c.Parent = parent
	end
	local function rimOf(parent: Instance, thickness: number, border: boolean): UIStroke
		local s = Instance.new("UIStroke")
		s.Thickness = thickness
		s.Color = BLACK
		if border then
			s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		end
		s.Parent = parent
		return s
	end
	local function words(name: string, size: number, parent: Instance): TextLabel
		local l = Instance.new("TextLabel")
		l.Name = name
		l.BackgroundTransparency = 1
		l.FontFace = FONT
		l.Text = ""
		l.TextSize = size
		l.TextColor3 = WHITE
		l.ZIndex = 4
		rimOf(l, 1.5, false)
		l.Parent = parent
		return l
	end

	local rsGui = Instance.new("ScreenGui")
	rsGui.Name = "WH_RobuxSlot"
	rsGui.ResetOnSpawn = false
	rsGui.IgnoreGuiInset = true
	rsGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	rsGui.DisplayOrder = gui.DisplayOrder + 1 -- (the picker over the weapon slot's ammo line)
	local BASE_ORDER = rsGui.DisplayOrder -- (B, 2026-12-19, phone UI) closed; PICKER_ORDER while the picker is open
	rsGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local slot = Instance.new("Frame")
	slot.Name = "Slot"
	slot.AnchorPoint = Vector2.new(0.5, 1)
	slot.Position = UDim2.new(0.5, 0, 1, -24)
	slot.Size = UDim2.fromOffset(RS, RS)
	slot.BackgroundColor3 = GREEN
	slot.Visible = false
	slot:SetAttribute("HotbarSlot", true)
	slot.Parent = rsGui
	corner(slot, 10)
	local rim = rimOf(slot, 3, true)
	local slotPop = Instance.new("UIScale")
	slotPop.Parent = slot
	local robuxIcon = Instance.new("ImageLabel")
	robuxIcon.Name = "Robux"
	robuxIcon.BackgroundTransparency = 1
	robuxIcon.Image = ROBUX_ICON
	robuxIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	robuxIcon.Position = UDim2.fromScale(0.5, 0.5)
	robuxIcon.Size = UDim2.fromOffset(26, 26)
	robuxIcon.ZIndex = 3
	robuxIcon.Parent = slot
	local face = words("Face", 13, slot) -- "MAX" over the time left
	face.Size = UDim2.fromScale(1, 1)
	face.LineHeight = 0.95
	face.Visible = false
	local savedBadge = words("Saved", 12, slot) -- saved items (theirs already): a gold dot with the count
	savedBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	savedBadge.Position = UDim2.new(1, -3, 0, 3)
	savedBadge.Size = UDim2.fromOffset(18, 18)
	savedBadge.BackgroundTransparency = 0
	savedBadge.BackgroundColor3 = Color3.fromHex("FFD84A")
	savedBadge.TextColor3 = BLACK
	savedBadge.ZIndex = 5
	savedBadge.Visible = false
	corner(savedBadge, 9)
	local savedText = savedBadge:FindFirstChildOfClass("UIStroke")
	if savedText then
		savedText.Enabled = false
	end
	rimOf(savedBadge, 2, true)
	local tap = Instance.new("TextButton")
	tap.Name = "Tap"
	tap.BackgroundTransparency = 1
	tap.Text = ""
	tap.Size = UDim2.fromScale(1, 1)
	tap.ZIndex = 6
	tap.Parent = slot

	local picker = Instance.new("Frame")
	picker.Name = "Picker"
	-- (B, 2026-12-19, phone UI) placed by its top-left corner and sized by shape() (was AnchorPoint 1, 1 and AutomaticSize XY);
	-- Active: a tap between its buttons stays on it (it was a tap on the world)
	picker.AnchorPoint = Vector2.new(0, 0)
	picker.Size = UDim2.fromOffset(0, 0)
	picker.Active = true
	picker.BackgroundColor3 = PLATE
	picker.BackgroundTransparency = 0.15
	picker.Visible = false
	picker.ZIndex = 2
	picker.Parent = rsGui
	corner(picker, 12)
	rimOf(picker, 2, true)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 5), UDim.new(0, 5)
	pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 5), UDim.new(0, 5)
	pad.Parent = picker
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Padding = UDim.new(0, 6)
	row.Parent = picker
	-- (B, 2026-12-19, phone UI) the item buttons in their own list (Items): side by side, or stacked in two rows (52 px since 12-20) where
	-- the side-by-side picker has no clean spot (shape, placePicker); X stays right of them
	local items = Instance.new("Frame")
	items.Name = "Items"
	items.BackgroundTransparency = 1
	items.LayoutOrder = 1
	items.ZIndex = 3
	items.Parent = picker
	local itemList = Instance.new("UIListLayout")
	itemList.FillDirection = Enum.FillDirection.Horizontal
	itemList.SortOrder = Enum.SortOrder.LayoutOrder
	itemList.Padding = UDim.new(0, SPACE)
	itemList.Parent = items

	local buttons: { [string]: any } = {}
	for i, it in ITEMS do
		local b = Instance.new("TextButton")
		b.Name = it.key
		b.LayoutOrder = i
		b.AutoButtonColor = false
		b.Text = ""
		b.Size = UDim2.fromOffset(100, 40)
		b.BackgroundColor3 = GREEN
		b.ZIndex = 3
		b.Parent = items -- (B, 2026-12-19, phone UI) was picker
		corner(b, 9)
		rimOf(b, 2, true)
		-- (B, 2026-12-20) the item's picture on the left (fillArt copies its PC slot's Icon into it)
		local artBox = Instance.new("Frame")
		artBox.Name = "Art"
		artBox.BackgroundTransparency = 1
		artBox.Size = UDim2.fromOffset(ART, ART)
		artBox.Position = UDim2.fromOffset(4, (ROW_H - ART) / 2)
		artBox.ZIndex = 4
		artBox.Parent = b
		local title = words("Title", 13, b)
		title.Position = UDim2.fromOffset(ART + 8, 3)
		title.Size = UDim2.new(1, -(ART + 12), 0, 18)
		title.TextScaled = true -- (B, 2026-12-20) a long (translated) name shrinks to fit beside the picture
		title.TextWrapped = false
		local titleCap = Instance.new("UITextSizeConstraint")
		titleCap.MaxTextSize = 13
		titleCap.MinTextSize = 9
		titleCap.Parent = title
		local tagRow = Instance.new("Frame")
		tagRow.Name = "Tag"
		tagRow.BackgroundTransparency = 1
		tagRow.Position = UDim2.fromOffset(ART + 6, 21)
		tagRow.Size = UDim2.new(1, -(ART + 10), 0, 16)
		tagRow.ZIndex = 4
		tagRow.Parent = b
		local tagList = Instance.new("UIListLayout")
		tagList.FillDirection = Enum.FillDirection.Horizontal
		tagList.HorizontalAlignment = Enum.HorizontalAlignment.Center
		tagList.VerticalAlignment = Enum.VerticalAlignment.Center
		tagList.SortOrder = Enum.SortOrder.LayoutOrder
		tagList.Padding = UDim.new(0, 3)
		tagList.Parent = tagRow
		local robux = Instance.new("ImageLabel")
		robux.Name = "Robux"
		robux.BackgroundTransparency = 1
		robux.Image = ROBUX_ICON
		robux.Size = UDim2.fromOffset(14, 14)
		robux.LayoutOrder = 1
		robux.ZIndex = 4
		robux.Parent = tagRow
		local tagText = words("Text", 14, tagRow)
		tagText.AutomaticSize = Enum.AutomaticSize.X
		tagText.Size = UDim2.fromOffset(0, 16)
		tagText.LayoutOrder = 2
		buttons[it.key] = { Button = b, Title = title, Robux = robux, Tag = tagText, Gui = it.gui, Row = tagRow, Art = artBox } -- (B, 2026-12-19, phone UI) + Row; (B, 2026-12-20) + Art
	end
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.LayoutOrder = 3
	close.AutoButtonColor = false
	close.Size = UDim2.fromOffset(36, 40)
	close.BackgroundColor3 = Color3.fromHex("2A1A44")
	close.FontFace = FONT
	close.Text = "X"
	close.TextSize = 18
	close.TextColor3 = WHITE
	close.ZIndex = 3
	close.Parent = picker
	corner(close, 9)
	rimOf(close, 2, true)

	rsGui:SetAttribute("WindowOpen", windowOpen())
	rsGui.Parent = playerGui

	local open = false
	local openedAt = 0
	local function itemGui(name: string): Instance?
		return playerGui:FindFirstChild(name)
	end
	local function at(g: Instance?, name: string): any
		return if g then g:GetAttribute(name) else nil
	end
	local function covered(): boolean
		return player:GetAttribute("ReviveCard") == true or player:GetAttribute("ResultsOpen") == true
	end
	local shownCount = 0 -- (B, 2026-12-19, phone UI) the items paintItems showed last (placePicker sizes the picker for them)
	-- (B, 2026-12-20) an item's picture, copied from its PC slot: MaxToolClient's Slot.Stage.Icon is the gauntlet's ImageLabel
	-- (its image follows), PiggyPopClient's the piggy's ViewportFrame (copied once, with its model and camera); greyed with
	-- the button when it is off
	local function fillArt(c: any, g: Instance?, off: boolean)
		local slotFrame = g and g:FindFirstChild("Slot")
		local stage = slotFrame and slotFrame:FindFirstChild("Stage")
		local src = stage and stage:FindFirstChild("Icon")
		local holder = c.Art :: Frame
		local pic: any = holder:FindFirstChild("Pic")
		if src and src:IsA("ImageLabel") then
			if not (pic and pic:IsA("ImageLabel")) then
				if pic then
					pic:Destroy()
				end
				pic = Instance.new("ImageLabel")
				pic.Name = "Pic"
				pic.BackgroundTransparency = 1
				pic.ScaleType = Enum.ScaleType.Fit
				pic.Size = UDim2.fromScale(1, 1)
				pic.ZIndex = 4
				pic.Parent = holder
			end
			if pic.Image ~= src.Image then
				pic.Image = src.Image
			end
		elseif src and src:IsA("ViewportFrame") and not (pic and pic:IsA("ViewportFrame")) then
			if pic then
				pic:Destroy()
			end
			pic = src:Clone()
			pic.Name = "Pic"
			pic.AnchorPoint = Vector2.new(0.5, 0.5)
			pic.Position = UDim2.fromScale(0.5, 0.5)
			pic.Size = UDim2.fromScale(1.15, 1.15)
			pic.ZIndex = 4
			pic.CurrentCamera = pic:FindFirstChildOfClass("Camera")
			pic.Parent = holder
		end
		if pic and (pic:IsA("ImageLabel") or pic:IsA("ViewportFrame")) then
			local t = if off then 0.45 else 0
			if pic.ImageTransparency ~= t then
				pic.ImageTransparency = t
			end
		end
	end
	-- the items the clients publish; the number shown
	local function paintItems(): number
		local count = 0
		for _, it in ITEMS do
			local c = buttons[it.key]
			local g = itemGui(it.gui)
			local show = at(g, "PhoneShow") == true
			c.Button.Visible = show
			if show then
				count += 1
				local off = at(g, "PhoneOff") == true
				local buy = at(g, "PhoneRobux") == true
				local timer = at(g, "PhoneTimer")
				local live = at(g, "PhoneLit") == true or (typeof(timer) == "string" and timer ~= "")
				c.Title.Text = tostring(at(g, "PhoneTitle") or "")
				c.Tag.Text = tostring(at(g, "PhoneTag") or "")
				c.Robux.Visible = buy
				c.Button.BackgroundColor3 = if off then GREY elseif buy then GREEN elseif live then RED else GOLDEN
				c.Button.BackgroundTransparency = if off then 0.25 else 0
				local tc = if off then Color3.fromHex("B8B0C8") else WHITE
				c.Title.TextColor3 = tc
				c.Tag.TextColor3 = tc
				pcall(fillArt, c, g, off) -- (B, 2026-12-20) the item's picture
			end
		end
		shownCount = count -- (B, 2026-12-19, phone UI)
		return count
	end
	-- (B, 2026-12-19, phone UI) the picker's two shapes: the items side by side, or stacked in two rows (132 x 52 px buttons since 12-20);
	-- X right of them, as tall as they are. dims gives the picker's size (px), shape lays it out so
	local function dims(stacked: boolean, n: number): (number, number)
		local iw = if stacked then ITEM_W else n * ITEM_W + (n - 1) * SPACE
		local ih = if stacked then n * STACK_H + (n - 1) * SPACE else ROW_H
		return 2 * PAD + iw + SPACE + CLOSE_W, 2 * PAD + ih
	end
	local function shape(stacked: boolean, n: number)
		local h = if stacked then STACK_H else ROW_H
		local iw = if stacked then ITEM_W else n * ITEM_W + (n - 1) * SPACE
		local ih = if stacked then n * h + (n - 1) * SPACE else h
		itemList.FillDirection = if stacked then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal
		items.Size = UDim2.fromOffset(iw, ih)
		local top = math.floor((h - 38) / 2) -- (B, 2026-12-20) the title (18) and the price (16) centred beside the picture
		for _, c in buttons do
			c.Button.Size = UDim2.fromOffset(ITEM_W, h)
			c.Art.Position = UDim2.fromOffset(4, math.floor((h - ART) / 2))
			c.Title.Position = UDim2.fromOffset(ART + 8, top)
			c.Row.Position = UDim2.fromOffset(ART + 6, top + 22)
		end
		close.Size = UDim2.fromOffset(CLOSE_W, ih)
		local w, ph = dims(stacked, n)
		picker.Size = UDim2.fromOffset(w, ph)
	end
	-- (B, 2026-12-19, phone UI) the HUD a tap goes to, as rects in this gui's (absolute) space: the heist rail, the token and bag
	-- counters, the quest strip and the pass card (each while its gui is on and it shows), the FIRE / RELOAD spots (WH_TouchPad,
	-- kept while hidden: FIRE comes with the weapon, maybe while the picker is open) and Roblox's jump button (TouchGui; with no
	-- TouchGui yet, where Roblox puts it). TouchGui and WH_TouchPad have other insets (CoreUISafeInsets) than this gui: their rects
	-- go in as read and, when it differs, also with their distance from their gui's bottom edge kept (PassAdvisor / TalentBadge:
	-- AbsolutePosition across the two kinds of insets read ~45 px apart on a phone; both end at the safe bottom edge)
	local AVOID = { { "UpgradeRail", "Root" }, { "HeistHud", "Currency" }, { "HeistHud", "Stats" }, { "WH_Quests", "Root" }, { "WH_PassCard", "Root" } }
	local function shownIn(g: Instance, o: Instance, own: boolean): boolean
		local a: Instance? = if own then o else o.Parent
		while a and a ~= g do
			if a:IsA("GuiObject") and not a.Visible then
				return false
			end
			a = a.Parent
		end
		return a == g
	end
	local function addRect(list: { Rect }, g: ScreenGui, o: GuiObject)
		local p, s = o.AbsolutePosition, o.AbsoluteSize
		if s.X <= 0 or s.Y <= 0 then
			return
		end
		table.insert(list, Rect.new(p, p + s))
		if g.ScreenInsets ~= rsGui.ScreenInsets then
			local gb = g.AbsolutePosition.Y + g.AbsoluteSize.Y
			if g.ScreenInsets == Enum.ScreenInsets.None then
				gb -= math.max(0, g.AbsoluteSize.Y - rsGui.AbsoluteSize.Y)
			end
			local y = rsGui.AbsolutePosition.Y + rsGui.AbsoluteSize.Y - (gb - p.Y)
			if math.abs(y - p.Y) > 2 then
				table.insert(list, Rect.new(p.X, y, p.X + s.X, y + s.Y))
			end
		end
	end
	local function avoidRects(): { Rect }
		local list: { Rect } = {}
		for _, it in AVOID do
			local g = playerGui:FindFirstChild(it[1])
			local o = g and g:FindFirstChild(it[2])
			if g and g:IsA("ScreenGui") and g.Enabled and o and o:IsA("GuiObject") and shownIn(g, o, true) then
				addRect(list, g, o)
			end
		end
		local touchPad = playerGui:FindFirstChild("WH_TouchPad")
		if touchPad and touchPad:IsA("ScreenGui") and touchPad.Enabled then
			for _, name in { "Use", "Reload" } do
				local o = touchPad:FindFirstChild(name)
				if o and o:IsA("GuiObject") and shownIn(touchPad, o, false) then
					addRect(list, touchPad, o)
				end
			end
		end
		local tg = playerGui:FindFirstChild("TouchGui")
		local jb = tg and tg:FindFirstChild("JumpButton", true)
		if tg and tg:IsA("ScreenGui") and jb and jb:IsA("GuiObject") then
			if tg.Enabled and shownIn(tg, jb, false) then
				addRect(list, tg, jb)
			end
		else
			local size, origin = rsGui.AbsoluteSize, rsGui.AbsolutePosition
			local small = math.min(size.X, size.Y) <= 500
			local js = if small then 70 else 120
			local at = origin + Vector2.new(size.X - (if small then 95 else 170), size.Y - (if small then 90 else 210))
			table.insert(list, Rect.new(at, at + Vector2.new(js, js)))
		end
		return list
	end
	-- (B, 2026-12-19, phone UI; round-3 tester at 780 x 360: right-aligned to the slot it lay over the token counter and 11 px of
	-- the rail's SETTINGS tile, which drew over it and took its taps) where the picker goes: above the hotbar (its bottom edge at
	-- least 6 px over the slot / tool slot), EDGE px inside the screen, CLEAR px from every rect of avoidRects. Of the spots that
	-- cover none, the one nearest the slot's top centre; on a tie the one whose left edge is the slot's (extending right). The
	-- spots tried: the slot's edges, the screen's and every rect's sides. Side by side first; with no clean spot left, stacked
	-- (two 52 px rows); with none either, the stacked spot that covers the least
	local function placePicker()
		local size, origin = rsGui.AbsoluteSize, rsGui.AbsolutePosition
		if size.X <= 0 or size.Y <= 0 then
			return
		end
		local n = math.max(1, shownCount)
		local p = slot.Position
		local slotL = origin.X + size.X / 2 + p.X.Offset - RS / 2
		local slotT = origin.Y + size.Y + p.Y.Offset - RS
		local cx = slotL + RS / 2
		-- (B, 2026-12-19, phone icons) the tool slot's height at HeistHud's HotbarScale (a phone's smaller slot), else the HUD's scale
		local hs = hud and hud:GetAttribute("HotbarScale")
		local base = origin.Y + size.Y + math.min(p.Y.Offset - RS, -16 - 104 * (if typeof(hs) == "number" and hs > 0 then hs else Device.hudScale())) - 6
		local x0, y0, x1 = origin.X + EDGE, origin.Y + EDGE, origin.X + size.X - EDGE
		local avoid = avoidRects()
		local function covers(ax: number, ay: number, bx: number, by: number): number
			local area = 0
			for _, r in avoid do
				local ox = math.min(bx, r.Max.X + CLEAR) - math.max(ax, r.Min.X - CLEAR)
				local oy = math.min(by, r.Max.Y + CLEAR) - math.max(ay, r.Min.Y - CLEAR)
				if ox > 0 and oy > 0 then
					area += ox * oy
				end
			end
			return area
		end
		local best: { [string]: any }? = nil
		local least: { [string]: any }? = nil
		for _, stacked in { false, true } do
			local w, h = dims(stacked, n)
			local xs: { number } = { slotL, slotL + RS - w, x0, x1 - w }
			local ys: { number } = { base, y0 + h }
			for _, r in avoid do
				table.insert(xs, r.Max.X + CLEAR)
				table.insert(xs, r.Min.X - CLEAR - w)
				table.insert(ys, r.Min.Y - CLEAR)
				table.insert(ys, r.Max.Y + CLEAR + h)
			end
			for _, x in xs do
				for _, yb in ys do
					local y = yb - h
					if x >= x0 - 0.01 and x + w <= x1 + 0.01 and y >= y0 - 0.01 and yb <= base + 0.01 then
						local dx = math.max(x - cx, 0, cx - (x + w))
						local dy = math.max(slotT - yb, 0)
						local score = math.sqrt(dx * dx + dy * dy) + 0.1 * math.abs(x - slotL)
						local cover = covers(x, y, x + w, yb)
						if cover <= 0 then
							if not best or score < best.score then
								best = { x = x, y = y, stacked = stacked, score = score }
							end
						elseif stacked and (not least or cover < least.cover or (cover == least.cover and score < least.score)) then
							least = { x = x, y = y, stacked = stacked, score = score, cover = cover }
						end
					end
				end
			end
			if best then
				break
			end
		end
		local pick = best or least
		if not pick then -- (a screen too small for any: on the slot's left edge, kept inside)
			local sw, sh = dims(true, n)
			pick = { x = math.clamp(slotL, x0, math.max(x0, x1 - sw)), y = base - sh, stacked = true }
		end
		local chosen = pick :: { [string]: any }
		shape(chosen.stacked, n)
		picker.Position = UDim2.fromOffset(math.floor(chosen.x - origin.X + 0.5), math.floor(chosen.y - origin.Y + 0.5))
	end
	local function setOpen(v: boolean)
		local want = v and slot.Visible and rsGui.Enabled and rsGui:GetAttribute("WindowOpen") ~= true
		open = want
		-- (B, 2026-12-19, phone UI) the HUD around it reads the open picker (WH_TalentBadge hides its chip while it is open)
		local flag: boolean? = if want then true else nil
		if player:GetAttribute("RobuxPickerOpen") ~= flag then
			player:SetAttribute("RobuxPickerOpen", flag)
		end
		-- (B, 2026-12-19, phone UI) over the heist rail while open (its SETTINGS tile drew over the picker and took its taps)
		local order = if want then PICKER_ORDER else BASE_ORDER
		if rsGui.DisplayOrder ~= order then
			rsGui.DisplayOrder = order
		end
		if want then
			openedAt = os.clock()
			paintItems()
			picker.Visible = true
			placePicker()
			task.defer(placePicker) -- (the HUD it avoids may still move this frame)
		else
			picker.Visible = false
		end
	end
	local function mustClose(): boolean
		if not slot.Visible or not rsGui.Enabled or not phone() or rsGui:GetAttribute("WindowOpen") == true then
			return true
		end
		if inMenu() or player:GetAttribute("Downed") == true or player:GetAttribute("InGame") ~= true or player:GetAttribute("InLobby") == true then
			return true
		end
		local loop = ReplicatedStorage:FindFirstChild("LoopState")
		if (loop and loop:GetAttribute("Completed") == true) or (camera and camera.CameraType == Enum.CameraType.Scriptable) then
			return true
		end
		return os.clock() - openedAt > IDLE
	end

	local wasShown = false
	local function paint()
		local mg, pgg = itemGui("WH_MaxTool"), itemGui("WH_PiggyPop")
		local maxShow, piggyShow = at(mg, "PhoneShow") == true, at(pgg, "PhoneShow") == true
		local show = phone() and (maxShow or piggyShow)
		rsGui.Enabled = not covered()
		tap.Visible = rsGui:GetAttribute("WindowOpen") ~= true
		if slot.Visible ~= show then
			slot.Visible = show
			if show and not wasShown then
				slotPop.Scale = 0.8
				TweenService:Create(slotPop, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end
			wasShown = show
			layout()
		end
		local timer = if maxShow then at(mg, "PhoneTimer") else nil
		local running = typeof(timer) == "string" and timer ~= ""
		face.Visible = running
		robuxIcon.Visible = not running
		if running then
			face.Text = "MAX\n" .. timer
		end
		slot.BackgroundColor3 = if running then RED else GREEN
		local lit = (maxShow and at(mg, "PhoneLit") == true) or (piggyShow and at(pgg, "PhoneLit") == true)
		rim.Color = if lit then GOLD else BLACK
		local saved = (if maxShow then tonumber(at(mg, "PhoneSaved")) or 0 else 0) + (if piggyShow then tonumber(at(pgg, "PhoneSaved")) or 0 else 0)
		savedBadge.Visible = saved > 0 and not running
		savedBadge.Text = tostring(saved)
		if open then
			if mustClose() or paintItems() == 0 then
				setOpen(false)
			else
				placePicker()
			end
		end
	end
	local queued = false
	local function queue()
		if not queued then
			queued = true
			task.defer(function()
				queued = false
				paint()
			end)
		end
	end

	local Folk: any = nil
	tap.Activated:Connect(function()
		if open then
			setOpen(false) -- (the slot again: closed)
			return
		end
		if not slot.Visible or inMenu() then
			return
		end
		if not Folk then
			local ok, m = pcall(require, ReplicatedStorage:WaitForChild("FolkStudUI"))
			Folk = if ok then m else false
		end
		if Folk then
			pcall(Folk.cue, "Click")
		end
		setOpen(true)
	end)
	for _, c in buttons do
		c.Button.Activated:Connect(function()
			if not open then
				return
			end
			local g = itemGui(c.Gui)
			local ev = g and g:FindFirstChild("PhonePress")
			setOpen(false)
			if ev and ev:IsA("BindableEvent") then
				ev:Fire() -- the client's own press (MaxToolClient / PiggyPopClient)
			end
		end)
	end
	close.Activated:Connect(function()
		setOpen(false)
	end)
	-- a tap on the world (no GUI took it) closes it
	UserInputService.InputBegan:Connect(function(input, processed)
		if open and not processed and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
			setOpen(false)
		end
	end)

	local function watchItem(g: Instance)
		if g.Name == "WH_MaxTool" or g.Name == "WH_PiggyPop" then
			g.AttributeChanged:Connect(function(name: string)
				if string.sub(name, 1, 5) == "Phone" then
					queue()
				end
			end)
			queue()
		end
	end
	for _, g in playerGui:GetChildren() do
		watchItem(g)
	end
	playerGui.ChildAdded:Connect(watchItem)
	rsGui:GetAttributeChangedSignal("WindowOpen"):Connect(queue)
	for _, name in { "ReviveCard", "ResultsOpen", "Downed", "InMenu", "InCutscene", "InRackView", "InGame", "InLobby" } do
		player:GetAttributeChangedSignal(name):Connect(queue)
	end
	Device.Changed:Connect(queue)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout) -- (the row's shift reads the screen)
	task.spawn(function()
		while true do
			task.wait(0.25)
			if open and mustClose() then
				setOpen(false)
			elseif open then
				placePicker() -- (B, 2026-12-19, phone UI) the HUD it avoids may have moved
			end
		end
	end)
	paint()
end)()

----------------------------------------------------------------------------------------------------
-- The ARMORY rack: per-player prompt texts and turning display models
----------------------------------------------------------------------------------------------------

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local casino = workspace:WaitForChild("Casino", 30)
-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the player attribute Gear lists the
-- items this account unlocked with gems ("JackpotGauntlet,RoyalFlush"); a locked one's pad says "Black Market"
local function gearUnlocked(id: string): boolean
	local text = player:GetAttribute("Gear")
	return typeof(text) == "string" and table.find(string.split(text, ","), id) ~= nil
end
local function refreshRack()
	local rack = casino and casino:FindFirstChild("ArmoryRack")
	if not rack then
		return
	end
	local owned = ownedSet()
	local sel = player:GetAttribute("Weapon")
	for _, d in rack:GetDescendants() do
		if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ArmoryRack" then
			local id = d:GetAttribute("WeaponId")
			local def = if typeof(id) == "string" then WeaponConfig.ById[id] else nil
			if def then
				-- every weapon after the one before it (B, 2026-11-21: bought in order, like the tools)
				local before = WeaponConfig.Weapons[def.Number - 1]
				if owned[def.Id] then
					d.ActionText = if sel == def.Id and isOut() then "Equipped" else "Equip"
				elseif def.BlackMarket and not gearUnlocked(def.Id) then
					d.ActionText = "Black Market"
				elseif before and not owned[before.Id] then
					d.ActionText = "Locked"
				else
					d.ActionText = string.format("Buy: %s tokens", formatNumber((require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any).For(Players.LocalPlayer, def.Cost))) -- VIP: 20% off (B, 2026-11-21)
				end
			end
		end
	end
end
for _, name in { "Weapon", "WeaponsOwned", "WeaponOut", "Gear" } do
	player:GetAttributeChangedSignal(name):Connect(refreshRack)
end
-- drawing or putting away the weapon sounds (Agent A, 2026-11-22): a whoosh, higher out, lower away (Pro Sound Effects,
-- the intro's swing whoosh)
player:GetAttributeChangedSignal("WeaponOut"):Connect(function()
	if player:GetAttribute("InGame") == true then
		local drawn = player:GetAttribute("WeaponOut") == true
		Feedback.playId("rbxassetid://9120972444", 0.24, if drawn then 1.25 else 0.9, 0.02)
	end
end)
-- Economy v5 (Agent A, 2026-11-16): prices follow the crew's price factor (def.Cost), set at the first PLAY
require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")).OnPrices(function()
	refreshRack()
end)
if casino then
	casino.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ArmoryRack" then
			task.defer(refreshRack)
		end
	end)
end
refreshRack()

-- the armory displays turn in StarterPlayerScripts.RackDisplay (Agent A, 2026-11-24, record A-2026-11-24-rack-display-spin):
-- turned here as whole models, a part that streamed in later stayed behind and the weapon came apart

----------------------------------------------------------------------------------------------------
-- Own viewmodel placement + hiding the third-person weapon and arm locally
----------------------------------------------------------------------------------------------------

-- The first-person hand on the weapon (B, 2026-11-21, record B-2026-11-21-first-person-hands; user: "aggiungi la mano anche
-- con le animazioni delle armi"): ToolController's HandRig, smaller (HandGrips.WeaponScale), on the weapon's grip
-- (HandGrips.Weapons). It follows the viewmodel through every motion (equip, twirl, swing, recoil, reload); the fingers
-- tighten on a swing and a shot and flick open when a card is thrown.
local HandRig = require(script.Parent:WaitForChild("ToolController"):WaitForChild("HandRig")) :: any
local HandGrips = require(script.Parent:WaitForChild("ToolController"):WaitForChild("HandGrips")) :: any
local weaponHand: any = nil
local weaponHandAt = os.clock()
local function stepWeaponHand(def: WeaponConfig.WeaponDef?, pivot: CFrame?, now: number)
	local dt = math.clamp(now - weaponHandAt, 0, 0.1)
	weaponHandAt = now
	local g = if def and pivot then HandGrips.Weapons[def.Id] else nil
	if not def or not pivot or not g then
		if weaponHand and weaponHand.Model.Parent then
			HandRig.hide(weaponHand, camera)
		end
		return
	end
	if not weaponHand or not weaponHand.Model.Parent then
		weaponHand = HandRig.new(1, camera, HandGrips.WeaponScale * HandGrips.WeaponBoost)
	end
	local pose = g.Pose
	local tk = now - viewKickAt
	if def.Thrown == "Card" then
		if tk >= 0 and tk < 0.16 then
			pose = "Toss" -- the card leaves the fingers
		end
	elseif tk >= 0 and tk < 0.09 then
		pose = "Fist" -- the shot: the fingers squeeze
	end
	local ts = (now - viewSwingAt) / viewSwingDur
	if ts >= 0 and ts < 1 then
		pose = "Fist"
	end
	local e = g.Elbow or HandGrips.Elbow
	local kb = HandGrips.WeaponBoost
	HandRig.update(weaponHand, pivot * HandGrips.scaled(g.CF, kb), HandRig.Poses[pose], (camera.CFrame * CFrame.new(e)).Position, dt, 26, (g.Length or 1.6) * kb)
end

local armHidden = false
local function setArmHidden(character: Model?, hide: boolean)
	if not character then
		return
	end
	for _, name in ARM_PARTS do
		local p = character:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			p.LocalTransparencyModifier = if hide then 1 else 0
		end
	end
end

local function viewAnim(def: WeaponConfig.WeaponDef, now: number): CFrame
	local anim = CFrame.identity
	local te = (now - viewEquipAt) / 0.22
	if te < 1 then
		local k = 1 - smooth(math.max(0, te))
		anim *= CFrame.new(0, -0.7 * k, 0.2 * k) * CFrame.Angles(math.rad(-35 * k), 0, 0)
	end
	if def.Kind == "Melee" then
		-- the bat twirls once around its length as it comes out
		local tw = (now - viewEquipAt) / 0.42
		if tw < 1 then
			anim *= CFrame.Angles(0, 0, math.rad(360 * smooth(math.max(0, tw))))
		end
	end
	local ts = (now - viewSwingAt) / viewSwingDur
	if ts >= 0 and ts < 1 then
		-- wind up to the right, sweep across to the left, come back
		local x, yaw, pitch, roll
		local y = 0
		if ts < 0.3 then
			local k = smooth(ts / 0.3)
			x, yaw, pitch, roll = 0.2 * k, 35 * k, 12 * k, 8 * k
		elseif ts < 0.62 then
			local k = smooth((ts - 0.3) / 0.32)
			x, yaw, pitch, roll = 0.2 - 1.35 * k, 35 - 150 * k, 12 - 37 * k, 8 + 32 * k
			y = 0.3 * math.sin(math.pi * k) -- the strike passes through the middle of the screen
		else
			local k = 1 - smooth((ts - 0.62) / 0.38)
			x, yaw, pitch, roll = -1.15 * k, -115 * k, -25 * k, 40 * k
		end
		local d = viewSwingDir
		anim *= CFrame.new(x * d, y, 0) * CFrame.Angles(math.rad(pitch), math.rad(yaw * d), math.rad(roll * d))
	end
	if def.Rig == "CasinoPistol" and viewRig then
		-- the package's pose: recoil up and back, the reload tilt and the magazine bump
		local pose = viewRig.Pose
		local rp = pose.rp
		local tilt = if rp then rp.tilt else 0
		local bump = if rp then rp.bump else 0
		local k = pose.k
		anim *= CFrame.new(0, 0.025 * k, 0.09 * k)
			* CFrame.Angles(math.rad(6) * k + math.rad(10) * tilt + math.rad(2.5) * bump, math.rad(-14) * tilt, math.rad(-12) * tilt)
		return anim
	end
	local tk = (now - viewKickAt) / (if def.Thrown == "Card" then 0.16 else 0.1)
	if tk >= 0 and tk < 1 then
		local k = 1 - tk
		if def.Thrown == "Card" then
			-- a wrist flick: the fan snaps forward and rolls
			local s = math.sin(math.pi * tk)
			anim *= CFrame.new(0.04 * s, 0.05 * s, -0.12 * s) * CFrame.Angles(math.rad(-12 * s), 0, math.rad(-20 * s))
		else
			local strength = if def.Auto then 0.7 else 1
			anim *= CFrame.new(0, 0.02 * k, 0.14 * k * strength) * CFrame.Angles(math.rad(7 * k * strength), 0, 0)
		end
	end
	local tr = (now - viewReloadAt) / viewReloadDur
	if tr >= 0 and tr < 1 then
		local s = math.sin(math.pi * math.min(1, tr * 1.1))
		anim *= CFrame.new(0, -0.3 * s, 0.1 * s) * CFrame.Angles(math.rad(-40 * s), math.rad(10 * s), math.rad(30 * s))
	end
	return anim
end

local function stepView(now: number)
	local character = player.Character
	local def = selectedDef()
	local show = def ~= nil and isOut() and not inMenu() and eyeOf(character) ~= nil
	if show then
		local d = def :: WeaponConfig.WeaponDef
		if viewId ~= d.Id or not viewModel or not viewModel.Parent then
			buildView(d)
		end
		local m = viewModel
		if m then
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
			local bob = if moving then CFrame.new(math.sin(now * 9) * 0.025, math.abs(math.cos(now * 9)) * 0.03, 0) else CFrame.new(0, math.sin(now * 1.6) * 0.01, 0)
			if viewRig then
				PistolFX.update(viewRig, now) -- the timeline first: viewAnim reads its pose
			end
			m:PivotTo(camera.CFrame * (VIEW_OFFSET[d.Id] or CFrame.new(0.8, -0.7, -1.4)) * bob * viewAnim(d, now))
			stepWeaponHand(d, m:GetPivot(), now) -- the hand that holds it
			if viewRig then
				PistolFX.apply(viewRig, now) -- slide, trigger, magazine, stripes, reels, light
			end
			if flushRig then
				FlushFX.step(flushRig) -- the Royal Flush's clips
			end
			if #fanParts > 0 and m.PrimaryPart then
				-- the card fan: cards left = rounds left; reload folds the fan, shuffles and fans out a full hand;
				-- taking it out fans the cards out one after the other
				local hcf = m.PrimaryPart.CFrame
				local shown = math.clamp(localAmmo, 0, 5)
				local open = 1
				local bounce: number? = nil
				local tr = (now - viewReloadAt) / viewReloadDur
				if tr >= 0 and tr < 1 then
					if tr < 0.35 then
						open = 1 - smooth(tr / 0.35)
					elseif tr < 0.65 then
						open, shown, bounce = 0, 5, (tr - 0.35) / 0.3
					else
						open, shown = smooth((tr - 0.65) / 0.35), 5
					end
				end
				local te = (now - viewEquipAt) / 0.5
				for _, fp in fanParts do
					local i = fp.Card
					local o = open
					if te >= 0 and te < 1 then
						o = math.min(o, smooth(math.clamp((te - (i - 1) * 0.1) / 0.5, 0, 1)))
					end
					local lift = if bounce then 0.05 * math.max(0, math.sin((bounce * 3 - (i - 1) * 0.15) * math.pi)) else 0
					fp.Part.CFrame = hcf * CFrame.new(0, lift, 0) * CFrame.Angles(0, 0, -(fanAngles[i] or 0) * (1 - o)) * fp.Rest
					fp.Part.Transparency = if i <= shown then 0 else 1
				end
			end
		end
		-- the third-person weapon and the right arm stay hidden for us
		local held = character and character:FindFirstChild("WH_HeldWeapon")
		if held then
			for _, p in held:GetDescendants() do
				if p:IsA("BasePart") then
					p.LocalTransparencyModifier = 1
				end
			end
		end
		setArmHidden(character, true)
		armHidden = true
	else
		stepWeaponHand(nil, nil, now)
		if viewModel then
			clearView()
		end
		if armHidden then
			armHidden = false
			setArmHidden(character, false) -- (ToolController hides it again while a tool 2-9 is in the hand)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Frame loop
----------------------------------------------------------------------------------------------------

local heldScan = 0
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	stepArms()
	stepView(now)
	stepGlyphs(dt)
	stepFlying(now)
	stepChips(dt)
	stepOtherFans()
	-- other players' casino pistols (idle stripes, recoil, magazine swap, left-hand IK) and the pistol's world effects
	local pistolDef = WeaponConfig.ById.CasinoPistol
	if pistolDef then
		for _, other in Players:GetPlayers() do
			if other ~= player then
				heldPistolRig(other, pistolDef)
			end
		end
	end
	for model, rig in heldRigs do
		if model.Parent then
			PistolFX.update(rig, now)
			PistolFX.apply(rig, now)
		else
			PistolFX.destroy(rig)
			heldRigs[model] = nil
		end
	end
	PistolFX.step(dt)
	if now >= heldScan then
		heldScan = now + 0.5
		scanHeld()
	end
	-- the AR keeps firing while held
	if holdingAttack and isOut() then
		local def = selectedDef()
		if def and def.Auto then
			attackOnce(nil)
		end
	end
	if fill and reloadAt > 0 then
		local t = math.clamp((now - reloadAt) / reloadDur, 0, 1)
		fill.Size = UDim2.fromScale(1, 1 - t)
	end
end)
