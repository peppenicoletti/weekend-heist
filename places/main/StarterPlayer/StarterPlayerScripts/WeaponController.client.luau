--!strict
-- WeaponController (Agent B, 2026-11-16): client side of the ARMORY weapons (Shared/Weapons/WeaponConfig; server:
-- Systems/WeaponSystem via WeaponService). Record: agent-coordination tasks/B-2026-11-16-armory-weapons.md.
--   * Input: Q (gamepad Y, or a tap on the weapon slot) puts the selected weapon in the hand or away; while it is out the
--     left mouse button / R2 / a tap attacks (the AR keeps firing while held), R (gamepad B) reloads, a tool key 1-9 puts
--     the weapon away (ToolController equips that tool). Own swings and shots show at once (prediction); the server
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
local WeaponModels = require(ReplicatedStorage.Shared.Weapons:WaitForChild("WeaponModels"))
-- the casino pistol's moving parts and effects (the user's package, 2026-11-16)
local PistolFX = require(ReplicatedStorage.Shared.Weapons:WaitForChild("CasinoPistolFX"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local weaponUse = remotes:WaitForChild("WeaponUse") :: RemoteEvent
local weaponFx = remotes:WaitForChild("WeaponFx") :: RemoteEvent

local GOLD = Color3.fromRGB(255, 205, 70)
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local SLOT_GAP = 16 -- px between the tool slot and the weapon slot (before the HUD scale)

local TOOL_KEYS: { [Enum.KeyCode]: boolean } = {}
for _, name in { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
	TOOL_KEYS[(Enum.KeyCode :: any)[name]] = true
	TOOL_KEYS[(Enum.KeyCode :: any)["Keypad" .. name]] = true
end
local ATTACK_KEYS: { [Enum.KeyCode]: boolean } = {}
for _, k in WeaponConfig.AttackKeys do
	ATTACK_KEYS[k] = true
end

----------------------------------------------------------------------------------------------------
-- State
----------------------------------------------------------------------------------------------------

local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true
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
	local speed = (s.Speed or 1) * (1 + (math.random() - 0.5) * (s.Jitter or 0.08))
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
local VIEW_SCALE = 0.5
local VIEW_OFFSET: { [string]: CFrame } = {
	BaseballBat = CFrame.new(0.95, -0.95, -1.45) * CFrame.Angles(math.rad(40), math.rad(-8), math.rad(-18)),
	-- the card fan: low on the right, the faces towards us, tilted up a little
	CardFan = CFrame.new(0.6, -0.56, -1.3) * CFrame.Angles(math.rad(25), math.rad(-14), math.rad(6)),
	-- the casino pistol (1.8 studs, 0.9 in the viewmodel): low on the right, pointing at the crosshair
	CasinoPistol = CFrame.new(0.48, -0.42, -1.75) * CFrame.Angles(0, math.rad(4), 0),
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
local GLYPH_FONT = Font.fromEnum(Enum.Font.GothamBlack)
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
		return
	end
	if localAmmo <= 0 then
		nextLocal = now + 0.3
		playSound(def, "Empty", nil, true)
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
		return -- the server says "buy one at the ARMORY"
	end
	holdingAttack = false
	weaponUse:FireServer("Toggle")
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == WeaponConfig.ToggleKey or input.KeyCode == WeaponConfig.PadToggle then
		toggle()
		return
	end
	if not isOut() then
		return
	end
	if input.KeyCode == WeaponConfig.ReloadKey or input.KeyCode == WeaponConfig.PadReload then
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
local hitSoundId = "rbxassetid://9114126496" -- Pro Sound Effects: Dominoes Smack 18 (SFX), a tick (EventConfig.Sounds.EnemyHit)
local function showHitMarker()
	hitToken += 1
	local my = hitToken
	hitMarker.Visible = true
	hitScale.Scale = 1.35
	TweenService:Create(hitScale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	local s = Instance.new("Sound")
	s.SoundId = hitSoundId
	s.Volume = 0.35
	s.PlaybackSpeed = 1.5 + (math.random() - 0.5) * 0.1
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		s.SoundGroup = sfxGroup
	end
	s.Parent = SoundService
	s:Play()
	Debris:AddItem(s, 2)
	task.delay(0.16, function()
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
		showHitMarker()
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
		if not own then
			local to = data and data.To
			if typeof(to) == "Vector3" then
				playShot(who, def, to, data.Hit == true, if typeof(data.Normal) == "Vector3" then data.Normal else nil, false, if typeof(data.Card) == "number" then data.Card else 5)
			end
		end
	elseif kind == "Reload" then
		local character = who.Character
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
local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)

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

local badge = textLabel("Key", "Q", UDim2.fromOffset(26, 26), UDim2.fromOffset(2, 2), Vector2.zero, 20, stage)
badge.TextColor3 = GOLD
local ammoLabel = textLabel("Ammo", "", UDim2.fromOffset(160, 26), UDim2.new(0.5, 0, 0, -4), Vector2.new(0.5, 1), 20, slotFrame)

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
	local k = math.clamp(camera.ViewportSize.Y / 1080, 0.6, 1)
	fit.Scale = k
	-- right of HeistHud.ToolSlot (104 px wide at the same scale, anchored at the bottom centre, 22 px up)
	slotFrame.Position = UDim2.new(0.5, (52 + SLOT_GAP + 52) * k, 1, -22)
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
	slotFrame.Visible = next(owned) ~= nil and not inMenu()
	gui.Enabled = not inMenu()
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
	end
	ammoLabel.TextColor3 = if def and def.Kind == "Gun" and localAmmo <= 0 then Color3.fromRGB(255, 120, 110) else Color3.new(1, 1, 1)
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
for _, name in { "Weapon", "WeaponsOwned", "InMenu", "InCutscene" } do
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
camera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
layout()
refreshHud()
if isOut() then
	setHoldPose(true)
end

----------------------------------------------------------------------------------------------------
-- The ARMORY rack: per-player prompt texts and turning display models
----------------------------------------------------------------------------------------------------

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local casino = workspace:WaitForChild("Casino", 30)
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
				if owned[def.Id] then
					d.ActionText = if sel == def.Id and isOut() then "Equipped" else "Equip"
				else
					d.ActionText = string.format("Buy: %s tokens", formatNumber(def.Cost))
				end
			end
		end
	end
end
for _, name in { "Weapon", "WeaponsOwned", "WeaponOut" } do
	player:GetAttributeChangedSignal(name):Connect(refreshRack)
end
if casino then
	casino.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "ArmoryRack" then
			task.defer(refreshRack)
		end
	end)
end
refreshRack()

local displays: { [Model]: { Base: CFrame, Centre: Vector3 } } = {}
local displayScan = 0
local function stepDisplays(now: number)
	if now >= displayScan then
		displayScan = now + 2
		local rack = casino and casino:FindFirstChild("ArmoryRack")
		if rack then
			for _, pad in rack:GetChildren() do
				local m = pad:FindFirstChild("DisplayModel")
				if m and m:IsA("Model") and not displays[m] then
					local cf = m:GetBoundingBox()
					displays[m] = { Base = m:GetPivot(), Centre = cf.Position }
				end
			end
		end
	end
	local camPos = camera.CFrame.Position
	for m, d in displays do
		if not m.Parent then
			displays[m] = nil
		elseif (d.Centre - camPos).Magnitude < 90 then
			local spin = CFrame.new(d.Centre) * CFrame.Angles(0, now * 0.9, 0) * CFrame.new(-d.Centre)
			m:PivotTo(spin * d.Base)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Own viewmodel placement + hiding the third-person weapon and arm locally
----------------------------------------------------------------------------------------------------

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
			if viewRig then
				PistolFX.apply(viewRig, now) -- slide, trigger, magazine, stripes, reels, light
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
	stepDisplays(now)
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
