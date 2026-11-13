--[[ backup of StarterPlayerScripts.ToolController before the final models (Agent B, 2026-11-13)
--!strict
-- ToolController (Agent B, 2026-11-12): client side of the collection tools 2-9 (ReplicatedStorage.Shared.Tools).
-- Input: keys 1-9 equip an owned tool (1 = Hand); gamepad DPad left/right cycles the owned tools; on touch, tapping the
--   tool slot (bottom centre) cycles them. With a tool equipped, the Hand's buttons (click / E / R2 / X) use the tool:
--   press, hold and release go to the server (ToolUse) with the camera's aim, and the server decides what is collected.
--   On touch a tap is one pulse; for the die and the vacuums a tap starts and the next tap stops.
-- Feel: the tool shows in first person (viewmodel, bottom right) and plays its motion and area effect the moment you
--   press. The pickups themselves are drawn by A's MountainGrab (GrabFx: flyers, sounds, "+N").
--   Other players: their held model (built by the server), their pulses / rolls / throws / chain waves (ToolFx), their
--   vacuum stream (player attribute ToolStream).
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
local toolsFolder = shared:WaitForChild("Tools")
local ToolConfig = require(toolsFolder:WaitForChild("ToolConfig"))
local ToolModels = require(toolsFolder:WaitForChild("ToolModels"))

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
local TEX_STREAK = "rbxassetid://122941700814757"
local SND = {
	WhooshA = "rbxassetid://9120711836", -- Creator Store (licensed), also used by the logo intro
	WhooshB = "rbxassetid://9120714219",
	Zap = "rbxassetid://9116274415",
}
local VIEW_SCALE = 0.48
-- viewmodel placement in camera space (bottom right); the tool points along its -Z
local VIEW: { [string]: CFrame } = {
	CroupierPaddle = CFrame.new(0.95, -1.0, -1.6) * CFrame.Angles(math.rad(-12), math.rad(-14), 0),
	CashBucket = CFrame.new(1.0, -0.45, -2.0) * CFrame.Angles(math.rad(8), math.rad(-20), 0),
	LuckyDie = CFrame.new(0.95, -0.6, -2.1) * CFrame.Angles(math.rad(15), math.rad(-25), 0),
	BillRake = CFrame.new(0.95, -1.05, -1.4) * CFrame.Angles(math.rad(-14), math.rad(-12), 0),
	BillVacuum = CFrame.new(0.85, -0.9, -1.6) * CFrame.Angles(math.rad(-2), math.rad(-8), 0),
	BandMagnet = CFrame.new(0.85, -0.62, -1.9) * CFrame.Angles(math.rad(-2), math.rad(-12), 0),
	IndustrialVacuum = CFrame.new(0.8, -0.95, -1.4) * CFrame.Angles(math.rad(-4), math.rad(-6), 0),
	DominoChip = CFrame.new(0.95, -0.85, -1.7) * CFrame.Angles(math.rad(18), math.rad(-15), 0),
}
local ACTION_TIME: { [string]: number } = { Box = 0.38, Scoop = 0.42, Strip = 0.45, Around = 0.4, Chain = 0.6 }
local GRAB_KEYS = { [Enum.KeyCode.E] = true, [Enum.KeyCode.ButtonR2] = true, [Enum.KeyCode.ButtonX] = true }
local NUMBER_KEYS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5, [Enum.KeyCode.Six] = 6, [Enum.KeyCode.Seven] = 7, [Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}

local pileRay = RaycastParams.new()
pileRay.FilterType = Enum.RaycastFilterType.Include
pileRay.FilterDescendantsInstances = { mountain }

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_ToolFx"
fxFolder.Parent = workspace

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

local function levelOf(who: Player, id: string): number
	local v = who:GetAttribute("ToolLv_" .. id)
	return if typeof(v) == "number" then v else 1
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

local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true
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
-- Effects (shared by own and other players' tools)
----------------------------------------------------------------------------------------------------

-- a flat ring of neon dots that shrinks from `from` to `to` radius (magnet pull) or grows (impacts)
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
		local c = if root then root.Position - Vector3.new(0, 2.2, 0) else eye - Vector3.new(0, 3.7, 0)
		ring(c, s.Radius, 1, 0.45, Color3.fromRGB(110, 190, 255), 28)
		ring(c + Vector3.new(0, 1.2, 0), s.Radius * 0.8, 0.8, 0.4, Color3.fromRGB(200, 235, 255), 20)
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

-- Domino Chip: the thrown chip on an arc, then an impact ring
local function throwChip(from: Vector3, to: Vector3, time: number, hitPile: boolean)
	local chip = ToolModels.BuildProjectile("DominoChip")
	if not chip then
		return
	end
	chip.Parent = fxFolder
	local start = os.clock()
	local height = 2 + (to - from).Magnitude * 0.18
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - start) / time, 0, 1)
		local pos = from:Lerp(to, t) + Vector3.new(0, math.sin(t * math.pi) * height, 0)
		chip:PivotTo(CFrame.new(pos) * CFrame.Angles(math.rad(70), t * 14, 0))
		if t >= 1 then
			conn:Disconnect()
			chip:PivotTo(CFrame.new(to + Vector3.new(0, 0.3, 0)) * CFrame.Angles(math.rad(8), 0, 0))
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
			task.delay(0.9, function()
				for _, d in chip:GetDescendants() do
					if d:IsA("BasePart") then
						TweenService:Create(d, TweenInfo.new(0.4), { Transparency = 1 }):Play()
					end
				end
				task.delay(0.45, function()
					chip:Destroy()
				end)
			end)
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
-- Die number (3D UI above the die: own viewmodel or another player's held die)
----------------------------------------------------------------------------------------------------

-- own: the gui lives in PlayerGui (guis inside the camera's viewmodel are not drawn), adorned to the viewmodel die
local ownRollGui: BillboardGui? = nil
local function dieBillboard(adornee: BasePart, own: boolean): BillboardGui
	local existing = if own then ownRollGui else adornee:FindFirstChild("WH_DieRoll")
	if existing and existing:IsA("BillboardGui") and existing.Parent and existing.Adornee == adornee then
		return existing
	end
	if own and ownRollGui then
		ownRollGui:Destroy()
		ownRollGui = nil
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "WH_DieRoll"
	gui.Adornee = adornee
	gui.AlwaysOnTop = own
	gui.LightInfluence = 0
	gui.MaxDistance = 90
	if own then
		gui.Size = UDim2.fromOffset(120, 120)
		gui.StudsOffset = Vector3.new(0, 0.55, 0)
	else
		gui.Size = UDim2.fromScale(3, 3)
		gui.StudsOffset = Vector3.new(0, 1.8, 0)
	end
	local label = Instance.new("TextLabel")
	label.Name = "Roll"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = FONT
	label.TextScaled = true
	label.TextColor3 = GOLD
	label.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = Color3.fromRGB(40, 10, 15)
	stroke.Parent = label
	local scale = Instance.new("UIScale")
	scale.Parent = label
	label.Parent = gui
	if own then
		gui.Parent = player:FindFirstChildOfClass("PlayerGui")
		ownRollGui = gui
	else
		gui.Parent = adornee
	end
	return gui
end

local ROLL_COLORS = {
	Color3.fromRGB(235, 235, 235), Color3.fromRGB(235, 235, 235), GOLD, GOLD,
	Color3.fromRGB(120, 255, 160), Color3.fromRGB(110, 230, 255),
}
local function showRoll(adornee: BasePart?, own: boolean, roll: number)
	if not adornee then
		return
	end
	local gui = dieBillboard(adornee, own)
	local label = gui:FindFirstChild("Roll") :: TextLabel
	label.Text = tostring(roll)
	label.TextColor3 = ROLL_COLORS[roll] or GOLD
	label.TextTransparency = 0
	local scale = label:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = if roll >= 5 then 1.7 else 1.4
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

----------------------------------------------------------------------------------------------------
-- Viewmodel (own tool in first person)
----------------------------------------------------------------------------------------------------

local viewModel: Model? = nil
local viewTip: Attachment? = nil
local ownStream: Stream? = nil
local rng = Random.new()

local function clearView()
	if viewModel then
		viewModel:Destroy()
		viewModel = nil
	end
	if ownRollGui then
		ownRollGui:Destroy()
		ownRollGui = nil
	end
	viewTip = nil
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
end

local function actionCF(def: ToolConfig.ToolDef, t: number): CFrame
	local s = math.sin(t * math.pi)
	if def.Shape == "Box" then
		return CFrame.new(-0.25 * s, 0, 0.45 * s) * CFrame.Angles(0, math.rad(40) * math.sin(t * math.pi * 2) * (1 - t), 0)
	elseif def.Shape == "Scoop" then
		return CFrame.new(0, -0.15 * s, -0.35 * s) * CFrame.Angles(math.rad(-45) * s, 0, 0)
	elseif def.Shape == "Strip" then
		return CFrame.new(0, -0.1 * s, -0.8 * math.sin(t * math.pi)) * CFrame.Angles(math.rad(-10) * s, 0, 0)
	elseif def.Shape == "Around" then
		local j = (1 - t) * 0.03
		return CFrame.new(rng:NextNumber(-j, j), rng:NextNumber(-j, j), -0.3 * s) * CFrame.Angles(math.rad(8) * s, 0, 0)
	elseif def.Shape == "Chain" then
		if t < 0.3 then
			local k = t / 0.3
			return CFrame.new(0, 0.1 * k, 0.35 * k) * CFrame.Angles(math.rad(25) * k, 0, 0)
		elseif t < 0.5 then
			local k = (t - 0.3) / 0.2
			return CFrame.new(0, 0.1 - 2.6 * k, 0.35 - 1.2 * k)
		else
			local k = (t - 0.5) / 0.5
			return CFrame.new(0, -2.5 * (1 - k) ^ 2, 0)
		end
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
		t.AnchorPoint = Vector2.new(0, 0)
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
local function showOwnRoll(roll: number)
	rollLabel.Text = tostring(roll)
	rollLabel.TextColor3 = ROLL_COLORS[roll] or GOLD
	rollLabel.Visible = true
	rollScale.Scale = if roll >= 5 then 1.7 else 1.4
	TweenService:Create(rollScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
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
end

local function onToolChanged()
	local id = player:GetAttribute("Tool")
	currentId = if typeof(id) == "string" then id else HAND
	currentDef = ToolConfig.ById[currentId]
	currentStats = if currentDef then ToolConfig.Stats(currentId, levelOf(player, currentId)) else {}
	holding = false
	touchToggle = false
	release()
	localNext = 0
	rollLabel.Visible = false
	if currentDef then
		buildView(currentId)
	else
		clearView()
	end
	refreshSlot()
	setHoldPose(currentDef ~= nil)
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
	if def.Mode == "Pulse" then
		local hit: Vector3? = nil
		if def.Shape == "Scoop" then
			local r = workspace:Raycast(eye, aim * currentStats.Reach, pileRay)
			hit = if r then r.Position else nil
		end
		drawArea(def, currentStats, eye, aim, hit, root)
		toolSound(def, nil)
	elseif def.Mode == "Dice" then
		diceSound(nil)
	elseif def.Mode == "Chain" then
		toolSound(def, nil)
		-- the own throw is drawn at once (same ray as the server); the chain waves come from the server
		local r = workspace:Raycast(eye, aim * currentStats.Reach, pileRay)
		local to = if r then r.Position else eye + aim * currentStats.Reach
		local from = eye + aim * 1.5 + Vector3.new(0, -0.6, 0)
		if not r then
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local skip: { Instance } = { fxFolder, camera }
			if player.Character then
				table.insert(skip, player.Character :: Instance)
			end
			params.FilterDescendantsInstances = skip
			local any = workspace:Raycast(eye, aim * currentStats.Reach, params)
			to = if any then any.Position else to
		end
		throwChip(from, to, math.clamp((to - from).Magnitude / currentStats.Speed, 0.15, 1.2), r ~= nil)
	end
end

local function press(aim: Vector3)
	if not currentDef or inMenu() or not alive() then
		return
	end
	holding = true
	lastAim = aim
	lastAimSent = os.clock()
	toolUse:FireServer("Press", aim)
	if currentDef.Mode == "Stream" then
		setStreamSound(true, currentDef)
	else
		localPulse()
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

local function heldPart(who: Player, name: string): BasePart?
	local character = who.Character
	local held = character and character:FindFirstChild("WH_HeldTool")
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
	local s = ToolConfig.Stats(def.Id, levelOf(grabber, def.Id))
	if kind == "Pulse" then
		if not own and typeof(d.Eye) == "Vector3" and typeof(d.Aim) == "Vector3" then
			local character = grabber.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			drawArea(def, s, d.Eye, d.Aim, if typeof(d.Hit) == "Vector3" then d.Hit else nil, if root and root:IsA("BasePart") then root else nil)
			toolSound(def, heldPart(grabber, "Handle"))
		end
	elseif kind == "Dice" then
		local roll = if typeof(d.Roll) == "number" then d.Roll else 1
		if own then
			showOwnRoll(roll)
		else
			showRoll(heldPart(grabber, "Die"), false, roll)
			diceSound(heldPart(grabber, "Die"))
		end
		if typeof(d.Hit) == "Vector3" then
			drawArea(ToolConfig.ById.CashBucket, s, Vector3.zero, Vector3.zero, d.Hit, nil)
		end
	elseif kind == "Throw" then
		if not own and typeof(d.From) == "Vector3" and typeof(d.To) == "Vector3" and typeof(d.Time) == "number" then
			throwChip(d.From, d.To, d.Time, d.Hit == true)
			toolSound(def, heldPart(grabber, "Handle"))
		end
	elseif kind == "Wave" then
		if typeof(d.Positions) == "table" then
			waveFlashes(d.Positions, if typeof(d.Wave) == "number" then d.Wave else 1)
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
local rackDisplays: { { Model: Model, Base: CFrame, Centre: Vector3 } } = {}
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
				local cf = model:GetBoundingBox()
				table.insert(rackDisplays, { Model = model, Base = model:GetPivot(), Centre = cf.Position })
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
		local visible = def ~= nil and eye ~= nil and not menu
		if not visible then
			viewModel:PivotTo(camera.CFrame * CFrame.new(0, -50, 0))
			rollLabel.Visible = false
		else
			local d = def :: ToolConfig.ToolDef
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
			local bob = if moving then CFrame.new(math.sin(now * 9) * 0.025, math.abs(math.cos(now * 9)) * 0.03, 0) else CFrame.new(0, math.sin(now * 1.6) * 0.01, 0)
			local anim = CFrame.identity
			local length = ACTION_TIME[d.Shape]
			if length and now - actionAt < length then
				anim = actionCF(d, (now - actionAt) / length)
			end
			if d.Mode == "Dice" and holding then
				local c = CFrame.new(0, 0, -0.5 * VIEW_SCALE)
				anim = c * CFrame.Angles(now * 9, now * 7, now * 5) * c:Inverse()
			elseif d.Mode == "Stream" and holding then
				anim = CFrame.new(rng:NextNumber(-0.012, 0.012), rng:NextNumber(-0.012, 0.012), -0.05)
			end
			viewModel:PivotTo(camera.CFrame * (VIEW[d.Id] or CFrame.new(0.9, -0.9, -1.7)) * bob * anim)
			if rollLabel.Visible and d.Mode == "Dice" then
				local die = viewModel:FindFirstChild("Die", true)
				if die and die:IsA("BasePart") then
					local at = camera:WorldToViewportPoint(die.Position + camera.CFrame.UpVector * 0.42)
					rollLabel.Position = UDim2.fromOffset(at.X, at.Y)
				end
			end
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
		if (now - lastAimSent >= 0.1 and aim:Dot(lastAim) < 0.9995) or now - lastAimSent >= 1 then
			lastAimSent = now
			lastAim = aim
			toolUse:FireServer("Aim", aim)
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
			local tool = other:GetAttribute("Tool")
			local odef = if typeof(tool) == "string" then ToolConfig.ById[tool] else nil
			local st = otherStreams[other]
			local tipPart = heldPart(other, "Handle")
			local tip = tipPart and tipPart:FindFirstChild("Tip")
			if on and odef and tip and tip:IsA("Attachment") then
				if not st then
					st = newStream(tip, odef.Color)
					otherStreams[other] = st
				end
				local s = ToolConfig.Stats(odef.Id, levelOf(other, odef.Id))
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
		for i, r in rackDisplays do
			if r.Model.Parent then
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
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") then
					d.LocalTransparencyModifier = value
				end
			end
			local hose = m:FindFirstChild("Hose", true)
			if hose and hose:IsA("Beam") then
				hose.Enabled = not hide
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(other)
	dropStream(otherStreams[other])
	otherStreams[other] = nil
end)

player:GetAttributeChangedSignal("Tool"):Connect(function()
	onToolChanged()
	refreshRack()
end)
for _, def in ToolConfig.Tools do
	player:GetAttributeChangedSignal("ToolLv_" .. def.Id):Connect(function()
		if currentDef and currentDef.Id == def.Id then
			currentStats = ToolConfig.Stats(def.Id, levelOf(player, def.Id))
		end
	end)
end
player.CharacterAdded:Connect(function(character)
	character:WaitForChild("Humanoid", 10)
	release()
	setHoldPose(currentDef ~= nil)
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

]]
return nil
