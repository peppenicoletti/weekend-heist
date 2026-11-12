--!strict
-- Grabbing bundles from the vault money mountain, plus the grab feel (effects and sound).
-- First person (StarterPlayer.CameraMode = LockFirstPerson): aim is the screen centre (HUD dot);
-- on touch, a tap aims at the tapped point. No highlight on the target.
-- The bundle taken is the grabbable one in reach (GrabRange from the head) closest to the aim
-- direction (within AIM_CONE degrees), slightly preferring near ones. The server validates everything.
-- Input: click or E (hold to keep grabbing), gamepad R2 / X, touch tap.
--
-- Feel (own grabs): each bundle pops off the pile and is sucked into the bottom of the view, spinning
-- and shrinking; on arrival a coin clink plays whose pitch climbs a pentatonic ladder while grabs
-- keep coming (combo), the bag panel punches and a "+$" combo counter grows under the crosshair.
-- A paper rustle (round robin, pitch jitter) plays when the server confirms the grab.
-- Other players: their bundles fly to their character with a quieter 3D rustle.
-- Sounds live in ReplicatedStorage.Assets.Sounds (GrabRustle1..4, GrabClink, CoinCascade; attribute Source =
-- origin/licence). Every 10th bundle of a combo also plays a coin cascade. Empty ids are skipped.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))

local AIM_CONE = 12 -- degrees
local DISTANCE_WEIGHT = 0.4 -- degrees of aim error one stud of distance is worth
local FLY_TIME = 0.42 -- seconds from the pile to the view
local STAGGER = 0.045 -- seconds between bundles of one multi-grab
local MAX_FLYERS = 16
local COMBO_RESET = 0.9 -- seconds without arrivals before the combo resets
local LADDER = { 0, 2, 4, 7, 9 } -- semitones (major pentatonic); then it sparkles on the top notes
local TOP_NOTES = { 4, 7, 9 }
local CASCADE_EVERY = 10 -- a coin cascade rewards every 10th bundle of a combo
local TINK_GAP = 0.035 -- minimum seconds between two tinks

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local grabRemote = remotes:WaitForChild("GrabBundle") :: RemoteEvent
local grabFx = remotes:WaitForChild("GrabFx") :: RemoteEvent
local assets = ReplicatedStorage:WaitForChild("Assets")
local template = assets:WaitForChild("MoneyBundle") :: BasePart
local goldTemplate = assets:WaitForChild("GoldBar") :: BasePart
local diamondTemplate = assets:WaitForChild("Diamond") :: BasePart
local function templateFor(kind: string): BasePart
	return if kind == "Diamond" then diamondTemplate elseif kind == "Gold" then goldTemplate else template
end
local soundsFolder = assets:WaitForChild("Sounds")
local mountain = workspace:WaitForChild("Casino"):WaitForChild("Vault"):WaitForChild("Mountain")

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Include
overlapParams.FilterDescendantsInstances = { mountain }

----------------------------------------------------------------------------------------------------
-- Targeting and input
----------------------------------------------------------------------------------------------------

local holding = false
local lastSend = 0

local function headPosition(): Vector3?
	local character = player.Character
	local head = if character then character:FindFirstChild("Head") else nil
	return if head and head:IsA("BasePart") then head.Position else nil
end

-- per-player stats published by the server (player attributes), config value as fallback
local function stat(name: string, fallback: number): number
	local v = player:GetAttribute(name)
	return if typeof(v) == "number" then v else fallback
end

local function findTarget(screenPoint: Vector2): BasePart?
	local eye = headPosition()
	if not eye then
		return nil
	end
	local ray = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
	local reach = stat("GrabRange", LoopConfig.GrabRange) -- equipped tool's reach (server-validated)
	local best: BasePart? = nil
	local bestScore = math.huge
	local cosCone = math.cos(math.rad(AIM_CONE))
	for _, part in workspace:GetPartBoundsInRadius(eye, reach, overlapParams) do
		if part:GetAttribute("Grabbable") == true and (part.Position - eye).Magnitude <= reach then
			local dot = ray.Direction.Unit:Dot((part.Position - ray.Origin).Unit)
			if dot >= cosCone then
				local score = math.deg(math.acos(math.clamp(dot, -1, 1))) + DISTANCE_WEIGHT * (part.Position - eye).Magnitude
				if score < bestScore then
					best, bestScore = part :: BasePart, score
				end
			end
		end
	end
	return best
end

local function tryGrab(screenPoint: Vector2)
	local now = os.clock()
	if now - lastSend < stat("GrabCooldown", LoopConfig.GrabCooldown) then
		return
	end
	local part = findTarget(screenPoint)
	local slot = if part then part:GetAttribute("Slot") else nil
	if typeof(slot) == "number" then
		lastSend = now
		grabRemote:FireServer(slot)
	end
end

RunService.Heartbeat:Connect(function()
	if holding then
		tryGrab(camera.ViewportSize / 2)
	end
end)

local GRAB_KEYS = {
	[Enum.KeyCode.E] = true,
	[Enum.KeyCode.ButtonR2] = true,
	[Enum.KeyCode.ButtonX] = true,
}

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or GRAB_KEYS[input.KeyCode] then
		holding = true
		tryGrab(camera.ViewportSize / 2)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or GRAB_KEYS[input.KeyCode] then
		holding = false
	end
end)

UserInputService.TouchTapInWorld:Connect(function(position, processedByUI)
	if not processedByUI then
		tryGrab(position)
	end
end)

----------------------------------------------------------------------------------------------------
-- Sound
----------------------------------------------------------------------------------------------------

local function hasId(sound: Instance?): boolean
	return sound ~= nil and sound:IsA("Sound") and sound.SoundId ~= ""
end

-- Small pools of reusable 2D voices.
local function makeVoices(source: Sound, count: number): { Sound }
	local voices = {}
	for i = 1, count do
		local voice = source:Clone()
		voice.Name = source.Name .. "_Voice" .. i
		voice.Parent = soundsFolder
		voices[i] = voice
	end
	return voices
end

local rustles: { Sound } = {}
for i = 1, 4 do
	local s = soundsFolder:FindFirstChild("GrabRustle" .. i)
	if s and hasId(s) then
		table.insert(rustles, s :: Sound)
	end
end
local rustleVoices: { { Sound } } = {}
for i, s in rustles do
	rustleVoices[i] = makeVoices(s, 2)
end
local tinkSource = soundsFolder:FindFirstChild("GrabClink")
local tinkVoices: { Sound } = if tinkSource and hasId(tinkSource) then makeVoices(tinkSource :: Sound, 6) else {}
local cascadeSource = soundsFolder:FindFirstChild("CoinCascade")
local cascadeVoices: { Sound } = if cascadeSource and hasId(cascadeSource) then makeVoices(cascadeSource :: Sound, 2) else {}
local cascadeCursor = 0
local function playCascade()
	if #cascadeVoices == 0 then
		return
	end
	cascadeCursor += 1
	local voice = cascadeVoices[cascadeCursor % #cascadeVoices + 1]
	voice.PlaybackSpeed = 0.97 + math.random() * 0.06
	voice.TimePosition = 0
	voice:Play()
end

task.spawn(function()
	local list = {}
	for _, s in soundsFolder:GetChildren() do
		if hasId(s) then
			table.insert(list, s)
		end
	end
	pcall(ContentProvider.PreloadAsync, ContentProvider, list)
end)

local lastRustle = 0
local voiceCursor = 0
local lastRustleVoice: Sound? = nil
local RUSTLE_CHOKE = 0.12 -- seconds: the previous rustle fades out when a new one starts
-- multi-item grabs (user 2026-11-12): one snap per item, in quick succession ("snap-snap"), each a touch higher
local RUSTLE_GAP = 0.1 -- seconds between the snaps of one grab
local RUSTLE_MAX = 4 -- at most this many snaps per grab
local function playRustle(step: number?)
	step = step or 1
	if #rustles == 0 then
		return
	end
	-- round robin without repeating the previous take
	local index = math.random(1, #rustles)
	if #rustles > 1 and index == lastRustle then
		index = index % #rustles + 1
	end
	lastRustle = index
	voiceCursor += 1
	local voices = rustleVoices[index]
	local voice = voices[voiceCursor % #voices + 1]
	voice.PlaybackSpeed = 1 + (step - 1) * 0.05 + (math.random() - 0.5) * 0.06 -- clean snaps: natural pitch, light variation, rising within a grab
	voice.Volume = (rustles[index] :: Sound).Volume * (0.9 + math.random() * 0.2) * (if step > 1 then 0.9 else 1)
	-- soft choke: fast grabs blend into each other instead of piling up (the snaps of one grab ring out together)
	local previous = lastRustleVoice
	if step == 1 and previous and previous ~= voice and previous.IsPlaying then
		local fade = TweenService:Create(previous, TweenInfo.new(RUSTLE_CHOKE), { Volume = 0 })
		fade.Completed:Once(function()
			previous:Stop()
		end)
		fade:Play()
	end
	lastRustleVoice = voice
	voice.TimePosition = if voice.PlaybackRegionsEnabled then voice.PlaybackRegion.Min else 0
	voice:Play()
end

local combo = 0
local lastArrival = 0
local lastTink = 0
local tinkCursor = 0
local function playTink(step: number)
	local now = os.clock()
	if #tinkVoices == 0 or now - lastTink < TINK_GAP then
		return
	end
	lastTink = now
	local semitones = if step <= #LADDER then LADDER[step] else TOP_NOTES[math.random(1, #TOP_NOTES)]
	tinkCursor += 1
	local voice = tinkVoices[tinkCursor % #tinkVoices + 1]
	voice.PlaybackSpeed = 2 ^ (semitones / 12)
	voice.TimePosition = if voice.PlaybackRegionsEnabled then voice.PlaybackRegion.Min else 0
	voice:Play()
end

-- Gold bar: a heavy, lower clink plus a coin cascade, every time (it is rare and worth more).
local function playGold()
	if #tinkVoices > 0 then
		tinkCursor += 1
		local voice = tinkVoices[tinkCursor % #tinkVoices + 1]
		voice.PlaybackSpeed = 0.72
		voice.TimePosition = 0
		voice:Play()
	end
	playCascade()
end

-- Diamond: a bright two-note sparkle (clink an octave-ish up, then higher) plus the coin cascade.
local function playDiamond()
	if #tinkVoices > 0 then
		for step, speed in { 1.5, 2.0 } do
			task.delay((step - 1) * 0.07, function()
				tinkCursor += 1
				local voice = tinkVoices[tinkCursor % #tinkVoices + 1]
				voice.PlaybackSpeed = speed
				voice.TimePosition = 0
				voice:Play()
			end)
		end
	end
	playCascade()
end

local function playRemoteRustle(root: BasePart)
	if #rustles == 0 then
		return
	end
	local sound = (rustles[math.random(1, #rustles)] :: Sound):Clone()
	sound.Volume *= 0.6
	sound.PlaybackSpeed = 1 + (math.random() - 0.5) * 0.12
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = 60
	sound.Parent = root
	sound.TimePosition = if sound.PlaybackRegionsEnabled then sound.PlaybackRegion.Min else 0
	sound:Play()
	game:GetService("Debris"):AddItem(sound, 1.5)
end

----------------------------------------------------------------------------------------------------
-- HUD feedback (Folk Stud UI): the stat stack punches and the "+$" combo counter under the crosshair grows
-- and fades. Both live in StarterGui/HeistHud (built from ReplicatedStorage.FolkStudUI).
----------------------------------------------------------------------------------------------------

local heistHud = player:WaitForChild("PlayerGui"):WaitForChild("HeistHud")
local comboGroup = heistHud:WaitForChild("Combo") :: CanvasGroup
local comboLabel = comboGroup:WaitForChild("Text") :: TextLabel
local comboDrop = comboGroup:FindFirstChild("TextDrop") :: TextLabel?
local comboScale = comboGroup:WaitForChild("Pop") :: UIScale

local comboMoney = 0
local fadeTween: Tween? = nil

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function punchPanel()
	local stats = heistHud:FindFirstChild("Stats")
	local stage = stats and stats:FindFirstChild("Stage")
	local scale = stage and stage:FindFirstChild("Pop")
	if scale and scale:IsA("UIScale") then
		scale.Scale = 1.08
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

local function onArrival(kind: string)
	local now = os.clock()
	if now - lastArrival > COMBO_RESET then
		combo = 0
		comboMoney = 0
	end
	lastArrival = now
	combo += 1
	local isGold = kind == "Gold"
	local isDiamond = kind == "Diamond"
	comboMoney += if isDiamond then LoopConfig.Diamond.Value elseif isGold then LoopConfig.Gold.Value else LoopConfig.BundleValue
	if isDiamond then
		playDiamond()
	elseif isGold then
		playGold()
	else
		playTink(combo)
		if combo % CASCADE_EVERY == 0 then
			playCascade()
		end
	end
	punchPanel()

	if fadeTween then
		fadeTween:Cancel()
	end
	comboLabel.Text = "+$" .. formatNumber(comboMoney)
	if comboDrop then
		comboDrop.Text = comboLabel.Text
	end
	comboGroup.GroupTransparency = 0
	comboScale.Scale = (if isDiamond then 1.7 elseif isGold then 1.45 else 1.18) + math.min(combo, 20) * 0.01
	TweenService:Create(comboScale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	local tween = TweenService:Create(
		comboGroup,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, COMBO_RESET - 0.2),
		{ GroupTransparency = 1 }
	)
	fadeTween = tween
	tween:Play()
end

----------------------------------------------------------------------------------------------------
-- Flying bundles (pooled parts, animated every frame so they follow the moving camera)
----------------------------------------------------------------------------------------------------

type Flyer = {
	Part: BasePart,
	Start: CFrame,
	Elapsed: number,
	Delay: number,
	SpinAxis: Vector3,
	Own: boolean,
	Target: BasePart?,
	Kind: string,
}

local fxFolder = Instance.new("Folder")
fxFolder.Name = "GrabFx"
fxFolder.Parent = workspace
local pools: { [string]: { BasePart } } = { Cash = {}, Gold = {}, Diamond = {} }
local flyers: { Flyer } = {}
local function takePart(kind: string): BasePart
	local part = table.remove(pools[kind])
	if not part then
		local clone = templateFor(kind):Clone()
		clone.Name = "FlyingBundle"
		clone.Anchored = true
		clone.CanCollide = false
		clone.CanQuery = false
		clone.CanTouch = false
		clone.CastShadow = false
		part = clone
	end
	local p = part :: BasePart
	p.Size = templateFor(kind).Size
	p.Transparency = 0
	return p
end

local function releasePart(part: BasePart, kind: string)
	part.Parent = nil
	table.insert(pools[kind], part)
end

local function bezier(a: Vector3, b: Vector3, c: Vector3, t: number): Vector3
	local u = 1 - t
	return a * (u * u) + b * (2 * u * t) + c * (t * t)
end

local function spawnFlyer(start: CFrame, delay: number, own: boolean, target: BasePart?, kind: string)
	if #flyers >= MAX_FLYERS then
		-- too many in the air: finish the oldest immediately
		local oldest = table.remove(flyers, 1)
		if oldest then
			releasePart(oldest.Part, oldest.Kind)
			if oldest.Own then
				onArrival(oldest.Kind)
			end
		end
	end
	local part = takePart(kind)
	part.CFrame = start
	part.Parent = fxFolder
	table.insert(flyers, {
		Part = part,
		Start = start,
		Elapsed = 0,
		Delay = delay,
		SpinAxis = Vector3.new(math.random() - 0.5, 1, math.random() - 0.5).Unit,
		Own = own,
		Target = target,
		Kind = kind,
	})
end

RunService.RenderStepped:Connect(function(dt)
	local camCF = camera.CFrame
	local i = 1
	while i <= #flyers do
		local f = flyers[i]
		local done = false
		if f.Delay > 0 then
			f.Delay -= dt
		else
			f.Elapsed += dt
			local t = math.clamp(f.Elapsed / FLY_TIME, 0, 1)
			local startPos = f.Start.Position
			local endPos: Vector3
			if f.Own then
				-- just under the centre of the view, slightly in front of the camera
				endPos = (camCF * CFrame.new(0, -1.15, -1.8)).Position
			else
				local target = f.Target
				endPos = if target and target.Parent then target.Position + Vector3.new(0, 1, 0) else startPos
			end
			-- pop up off the pile first, then get pulled in faster and faster (suction)
			local control = startPos + Vector3.new(0, 3.2, 0) + (endPos - startPos) * 0.2
			local eased = t ^ 1.7
			local pos = bezier(startPos, control, endPos, eased)
			local pop = if t < 0.18 then 1 + 0.15 * math.sin(t / 0.18 * math.pi) else 1
			local shrink = 1 - 0.7 * eased
			f.Part.Size = templateFor(f.Kind).Size * (pop * shrink)
			local spin = CFrame.fromAxisAngle(f.SpinAxis, t * math.pi * 2.2)
			f.Part.CFrame = CFrame.new(pos) * f.Start.Rotation * spin
			f.Part.Transparency = if t > 0.8 then (t - 0.8) / 0.2 * 0.7 else 0
			done = t >= 1
		end
		if done then
			table.remove(flyers, i)
			releasePart(f.Part, f.Kind)
			if f.Own then
				onArrival(f.Kind)
			end
		else
			i += 1
		end
	end
end)

grabFx.OnClientEvent:Connect(function(grabber: Player, cframes: { CFrame }, kinds: { string }?)
	if typeof(cframes) ~= "table" then
		return
	end
	local character = grabber.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local own = grabber == player
	if own then
		local snaps = math.min(#cframes, RUSTLE_MAX)
		playRustle(1)
		for step = 2, snaps do
			task.delay((step - 1) * RUSTLE_GAP, playRustle, step)
		end
	elseif root and root:IsA("BasePart") then
		playRemoteRustle(root)
	else
		return
	end
	for index, cf in cframes do
		if typeof(cf) ~= "CFrame" or index > 10 then
			break
		end
		local raw = if typeof(kinds) == "table" then kinds[index] else nil
		local kind = if raw == "Gold" or raw == "Diamond" then raw else "Cash"
		spawnFlyer(cf, (index - 1) * STAGGER, own, if root and root:IsA("BasePart") then root else nil, kind)
	end
end)
