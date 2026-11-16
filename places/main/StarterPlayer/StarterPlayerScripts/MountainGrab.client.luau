--!strict
-- Grabbing bundles from the vault money mountain, plus the grab feel (effects and sound).
-- First person (StarterPlayer.CameraMode = LockFirstPerson): aim is the screen centre (HUD dot);
-- on touch, a tap aims at the tapped point. No highlight on the target.
-- The bundle taken is the grabbable one in reach (GrabRange from the head) closest to the aim
-- direction (within AIM_CONE degrees), slightly preferring near ones. With none in the cone, it is the takeable one
-- nearest to the point of the pile the aim hits (user 2026-11-13: at the bottom of a hole, the rim). The server validates
-- everything.
-- Input: click or E (hold to keep grabbing), gamepad R2 / X, touch tap.
--
-- Feel (own grabs): each bundle pops off the pile and is sucked into the bottom of the view, spinning
-- and shrinking; on arrival a coin clink plays whose pitch climbs a pentatonic ladder while grabs
-- keep coming (combo), the bag panel punches and a "+N" counter (bag spots added) pops just above the bag numbers.
-- A paper snap (round robin, pitch jitter) plays for each bundle as it leaves the pile: a grab of up to 4 items snaps
-- 0.1 s apart, a bigger batch (the tools) riffles one snap per banknote over its flight; the clinks of a burst of
-- landings follow each other instead of being dropped (user 2026-11-13: every tool sounds like the Hand).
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
-- Every banknote flies (user 2026-11-13: with the dice, the rake and the magnet some skipped their animation). A big
-- batch (tools) launches within SPREAD_MAX; past MAX_FLYERS in the air the oldest hurry (RUSH times faster) instead of
-- vanishing; only past HARD_FLYERS, a safety net, do the oldest finish at once.
local SPREAD_MAX = 0.3
local MAX_FLYERS = 140
local HARD_FLYERS = 240
local RUSH = 5
local function staggerFor(count: number): number
	return if count > 1 then math.min(STAGGER, SPREAD_MAX / (count - 1)) else 0
end
local COMBO_RESET = 0.9 -- seconds without arrivals before the combo resets
local LADDER = { 0, 2, 4, 7, 9 } -- semitones (major pentatonic); then it sparkles on the top notes
local TOP_NOTES = { 4, 7, 9 }
local CASCADE_EVERY = 10 -- a coin cascade rewards every 10th bundle of a combo
local TINK_GAP = 0.035 -- minimum seconds between two tinks
-- a burst of landings (a tool's big batch) clinks one after another, about TINK_GAP apart, each at most TINK_LAG after
-- its banknote landed; past that it is skipped, so the sound stays in time (user 2026-11-13: a sound for every banknote)
local TINK_LAG = 0.25

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local grabRemote = remotes:WaitForChild("GrabBundle") :: RemoteEvent
local grabFx = remotes:WaitForChild("GrabFx") :: RemoteEvent
local grabFxOthers = remotes:WaitForChild("GrabFxOthers") :: UnreliableRemoteEvent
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
local pileRayParams = RaycastParams.new() -- the aim ray against the pile (fallback target, see findTarget)
pileRayParams.FilterType = Enum.RaycastFilterType.Include
pileRayParams.FilterDescendantsInstances = { mountain }
local FALLBACK_RADIUS = 3 -- studs around the aimed point searched when nothing takeable is in the aim cone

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

-- Client prediction (user 2026-11-12: a click must pick up instantly). The aimed bundle is hidden and flies to the
-- player at once; the server stays authoritative. Every grab carries a request id: the server echoes it in GrabFx, or
-- sends an empty GrabFx when it refuses the grab, and that answer settles the grab at once (user 2026-11-12: no "+N"
-- jump). Items taken as predicted keep their flyer; an item the server swapped reuses the predicted flyer (the predicted
-- item shows on the pile again); refused items go back on the pile. An item counts in the "+N" only once it has landed
-- AND the server has confirmed it, so the "+N" never goes back down. PREDICT_TIMEOUT only covers an answer that never
-- comes.
local PREDICT_TIMEOUT = 1.5
local ITEM_SPOTS = { Cash = 1, Gold = LoopConfig.Gold.Spots or 1, Diamond = LoopConfig.Diamond.Spots or 1 }
type Flyer = {
	Part: BasePart,
	Start: CFrame,
	Elapsed: number,
	Delay: number,
	SpinAxis: Vector3,
	Own: boolean,
	Target: BasePart?,
	Kind: string, -- the model in the air (pool)
	CountKind: string, -- what it adds to the "+N" when it lands (differs from Kind after a swap)
	Live: boolean, -- still in the air
	Confirmed: boolean, -- the server took this item (a predicted flyer waits for its answer)
	Counted: boolean, -- already added to the "+N"
	Rush: boolean?, -- hurried because many are in the air (it still flies, faster)
}
type Request = { T: number, Parts: { BasePart } }
local predicted: { [BasePart]: { T: number, CF: CFrame, Kind: string, Flyer: Flyer? } } = {}
local requests: { [number]: Request } = {}
local requestSeq = 0
local ownFlying = 0 -- own flyers in the air: the grab session merges only once they have all landed
local predictGrab: (({ BasePart }, number?) -> ())? = nil -- assigned once the flyer and sound helpers exist
local holdBagHook: (() -> ())? = nil -- set once the HUD session helpers exist (holdBag)
local NEIGHBOUR_RADIUS = 3.2 -- extra items of a multi-grab are predicted among the aimed bundle's nearest neighbours
local function partKind(part: BasePart): string
	return if part.Name == "Diamond" then "Diamond" elseif part.Name == "GoldBar" then "Gold" else "Cash"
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
		if part:GetAttribute("Grabbable") == true and not predicted[part :: BasePart] and (part.Position - eye).Magnitude <= reach then
			local dot = ray.Direction.Unit:Dot((part.Position - ray.Origin).Unit)
			if dot >= cosCone then
				local score = math.deg(math.acos(math.clamp(dot, -1, 1))) + DISTANCE_WEIGHT * (part.Position - eye).Magnitude
				if score < bestScore then
					best, bestScore = part :: BasePart, score
				end
			end
		end
	end
	if best then
		return best
	end
	-- nothing takeable in the cone (the bottom of a hole, or items that hold others up): if the aim hits the pile, take the
	-- takeable item nearest to that point, so digging down takes from the rim instead (user 2026-11-13)
	local hit = workspace:Raycast(ray.Origin, ray.Direction.Unit * (reach + 4), pileRayParams)
	if hit then
		local bestDistance = FALLBACK_RADIUS
		for _, part in workspace:GetPartBoundsInRadius(hit.Position, FALLBACK_RADIUS, overlapParams) do
			if part:GetAttribute("Grabbable") == true and not predicted[part :: BasePart] and (part.Position - eye).Magnitude <= reach then
				local d = (part.Position - hit.Position).Magnitude
				if d < bestDistance then
					best, bestDistance = part :: BasePart, d
				end
			end
		end
	end
	return best
end

-- HUD tool slot (HeistHud.ToolSlot): its faint fill drains on every pickup and refills bottom to top over the grab
-- cooldown, then gives a tiny pop when the hand is ready again (user 2026-11-12). Started from tryGrab, so it ends
-- exactly when the next grab is allowed.
local slotFillTween: Tween? = nil
local function refillToolSlot()
	local hudGui = player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("HeistHud")
	local stage = hudGui and hudGui:FindFirstChild("ToolSlot") and hudGui.ToolSlot:FindFirstChild("Stage")
	local fill = stage and stage:FindFirstChild("Slot") and stage.Slot:FindFirstChild("Fill")
	if not fill then
		return
	end
	local left = math.max(0.12, stat("GrabCooldown", LoopConfig.GrabCooldown))
	if slotFillTween then
		slotFillTween:Cancel()
	end
	fill.Size = UDim2.fromScale(1, 0)
	local tween = TweenService:Create(fill, TweenInfo.new(left, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
	slotFillTween = tween
	tween.Completed:Connect(function(state)
		local pop = stage:FindFirstChild("Pop")
		if state == Enum.PlaybackState.Completed and pop and pop:IsA("UIScale") then
			pop.Scale = 1.07
			TweenService:Create(pop, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end)
	tween:Play()
end


local function tryGrab(screenPoint: Vector2)
	-- tools 2-9 (Agent B's ToolController) take the input over while one of them is equipped
	local equipped = player:GetAttribute("Tool")
	if typeof(equipped) == "string" and equipped ~= LoopConfig.Upgrades.DefaultTool then
		return
	end
	-- a weapon is out (Agent B's WeaponController, 2026-11-16): the click is an attack, not a grab
	if player:GetAttribute("WeaponOut") == true then
		return
	end
	local now = os.clock()
	if now - lastSend < stat("GrabCooldown", LoopConfig.GrabCooldown) then
		return
	end
	local part = findTarget(screenPoint)
	local slot = if part then part:GetAttribute("Slot") else nil
	if typeof(slot) == "number" then
		lastSend = now
		-- the bag has room, so this grab will pick something up: start the slot refill and show the pickup now
		local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
		local free = if typeof(space) == "number" and typeof(cap) == "number" then cap - space else math.huge
		if free > 0 then
			refillToolSlot()
			if holdBagHook then
				holdBagHook()
			end
		end
		local picks: { BasePart } = {}
		local extraSlots: { number } = {}
		if part and predictGrab and free >= ITEM_SPOTS[partKind(part)] then
			-- all the items of this grab (Bigger Grab) are shown at once: the aimed one plus its nearest grabbable
			-- neighbours in reach. Their slot ids go to the server, which validates and takes exactly these.
			picks = { part }
			local budget = free - ITEM_SPOTS[partKind(part)]
			local count = stat("GrabBundles", 1)
			local eye = headPosition()
			if count > 1 and eye then
				local reach = stat("GrabRange", LoopConfig.GrabRange)
				local near = {}
				for _, other in workspace:GetPartBoundsInRadius(part.Position, NEIGHBOUR_RADIUS, overlapParams) do
					-- centre distance too (the bounds query also returns items centred further away): the server accepts extras
					-- up to 3.7 studs from the aimed item (VaultSystem EXTRA_RADIUS), so a pick it would refuse is never shown
					if other ~= part and other:IsA("BasePart") and other:GetAttribute("Grabbable") == true and not predicted[other]
						and (other.Position - part.Position).Magnitude <= NEIGHBOUR_RADIUS
						and typeof(other:GetAttribute("Slot")) == "number" and (other.Position - eye).Magnitude <= reach + 1.5 then
						table.insert(near, other)
					end
				end
				table.sort(near, function(x, y)
					return (x.Position - part.Position).Magnitude < (y.Position - part.Position).Magnitude
				end)
				for _, other in near do
					if #picks >= count then
						break
					end
					local spots = ITEM_SPOTS[partKind(other)]
					if spots <= budget then
						table.insert(picks, other)
						table.insert(extraSlots, other:GetAttribute("Slot") :: number)
						budget -= spots
					end
				end
			end
		end
		requestSeq += 1
		grabRemote:FireServer(slot, extraSlots, requestSeq)
		if #picks > 0 and predictGrab then
			predictGrab(picks, requestSeq)
		end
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
	rustleVoices[i] = makeVoices(s, 3)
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
local RUSTLE_MAX = 4 -- a grab of up to this many items keeps the snap-snap above
-- Every tool (user 2026-11-13): a bigger batch also snaps once per banknote, spread over its flight and at least
-- SNAP_GAP apart, faster when there are many (a money-counter riffle, softer). Riffles that overlap merge into one
-- stream, and a snap that would come after its batch has landed is skipped, so the sound stays in time.
local SNAP_GAP = 0.03
local RIFFLE_VOLUME = 0.5 -- measured: a riffle is then about as loud as the Hand's snaps
local lastRiffleSnap = 0
local function playRustle(step: number?, volumeScale: number?)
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
	-- clean snaps: natural pitch, light variation, rising over the first steps of a grab
	voice.PlaybackSpeed = 1 + math.min(step - 1, RUSTLE_MAX) * 0.05 + (math.random() - 0.5) * 0.06
	voice.Volume = (rustles[index] :: Sound).Volume * (0.9 + math.random() * 0.2) * (if step > 1 then 0.9 else 1) * (volumeScale or 1)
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

type SnapEntry = { At: number, Until: number, Step: number }
local snapQueue: { SnapEntry } = {} -- the riffles' snaps, in time order
-- plays the riffle snap that is due, at least SNAP_GAP after the previous one (every frame; the small margin lets 60 fps
-- play one every 2 frames). One whose batch has landed is skipped.
local function drainSnaps()
	local now = os.clock()
	while #snapQueue > 0 and snapQueue[1].Until < now do
		table.remove(snapQueue, 1)
	end
	local first = snapQueue[1]
	if first and first.At <= now and now - lastRiffleSnap >= SNAP_GAP - 0.006 then
		table.remove(snapQueue, 1)
		lastRiffleSnap = now
		playRustle(first.Step, RIFFLE_VOLUME)
	end
end

-- the snaps of a batch of `count` items launched over `spread` seconds: the snap-snap of a small grab, or a riffle with
-- one snap per banknote (see SNAP_GAP). firstStep continues a grab's steps (its items already snapped by the prediction).
local function playSnaps(count: number, spread: number, firstStep: number?)
	local base = firstStep or 1
	if count <= 0 then
		return
	end
	if count <= RUSTLE_MAX then
		for i = 1, count do
			if i == 1 then
				playRustle(base)
			else
				task.delay((i - 1) * RUSTLE_GAP, playRustle, base + i - 1)
			end
		end
		return
	end
	local now = os.clock()
	local window = spread + FLY_TIME * 0.8 -- from the first launch to about the last landing
	local gap = math.clamp(window / count, SNAP_GAP, RUSTLE_GAP)
	for i = 1, math.min(count, math.floor(window / gap) + 1) do
		local entry: SnapEntry = { At = now + (i - 1) * gap, Until = now + window, Step = base + i - 1 }
		local k = #snapQueue
		while k > 0 and snapQueue[k].At > entry.At do
			k -= 1
		end
		table.insert(snapQueue, k + 1, entry)
	end
	drainSnaps() -- the first one now, at the click
end

local combo = 0
local lastArrival = 0
local lastTink = 0
local tinkCursor = 0
local tinkQueue: { { At: number, Step: number } } = {} -- landings waiting for their clink (TINK_LAG)
local function soundTink(step: number)
	lastTink = os.clock()
	local semitones = if step <= #LADDER then LADDER[step] else TOP_NOTES[math.random(1, #TOP_NOTES)]
	tinkCursor += 1
	local voice = tinkVoices[tinkCursor % #tinkVoices + 1]
	voice.PlaybackSpeed = 2 ^ (semitones / 12)
	voice.TimePosition = if voice.PlaybackRegionsEnabled then voice.PlaybackRegion.Min else 0
	voice:Play()
end
local function playTink(step: number)
	if #tinkVoices == 0 then
		return
	end
	if #tinkQueue == 0 and os.clock() - lastTink >= TINK_GAP then
		soundTink(step)
	else
		table.insert(tinkQueue, { At = os.clock(), Step = step })
	end
end
-- the clinks of a burst, one after another (every frame; the small margin lets 60 fps play one every 2 frames)
local function drainTinks()
	local now = os.clock()
	while #tinkQueue > 0 and now - tinkQueue[1].At > TINK_LAG do
		table.remove(tinkQueue, 1) -- too late for its banknote: skipped
	end
	if #tinkQueue > 0 and now - lastTink >= TINK_GAP - 0.006 then
		soundTink((table.remove(tinkQueue, 1) :: { At: number, Step: number }).Step)
	end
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
-- the pickup counter now sits next to the bag numbers, bottom left (user 2026-11-12), and counts bag spots, not money
local comboGroup = heistHud:WaitForChild("Stats"):WaitForChild("Stage"):WaitForChild("Combo") :: CanvasGroup
local comboLabel = comboGroup:WaitForChild("Text") :: TextLabel
local comboDrop = comboGroup:FindFirstChild("TextDrop") :: TextLabel?
local comboScale = comboGroup:WaitForChild("Pop") :: UIScale

local comboMoney = 0
-- Grab session (user 2026-11-12): while you keep grabbing, the bag counter holds (Stats.Stage attribute HoldBag) and the
-- "+N" above it grows. After SESSION_IDLE seconds without a grab, the "+N" slides down into the bag number and fades,
-- then the HUD counts the bag number up to the real value.
local SESSION_IDLE = 1.0 -- user 2026-11-12: a little earlier (was 1.5)
local MERGE_TIME = 0.28 -- glide of the "+N" into the bag number (was 0.38)
local bagAtSessionStart = 0
local sessionActive = false
local lastGrabActivity = 0
local merging = false
local comboHome = comboGroup.Position
local statsStageRef = comboGroup.Parent :: Instance
local glideTweens: { Tween } = {}
-- the "+N" back home, hidden and empty (end of the merge glide)
local function finishMerge()
	for _, tween in glideTweens do
		tween:Cancel()
	end
	table.clear(glideTweens)
	comboGroup.Position = comboHome
	comboGroup.GroupTransparency = 1
	comboScale.Scale = 1
	combo = 0
	comboMoney = 0
	merging = false
end
local function holdBag()
	lastGrabActivity = os.clock()
	if merging then
		-- grabbing again during the glide: the last "+N" lands now and the HUD counts it into the bag number, then the new
		-- session holds the bag number again (deferred, so the HUD sees the release first)
		finishMerge()
		statsStageRef:SetAttribute("HoldBag", false)
		sessionActive = true
		local space = player:GetAttribute("BagSpace")
		bagAtSessionStart = if typeof(space) == "number" then space else 0
		task.defer(function()
			if sessionActive then
				statsStageRef:SetAttribute("HoldBag", true)
			end
		end)
		return
	end
	if not sessionActive then
		sessionActive = true
		local space = player:GetAttribute("BagSpace")
		bagAtSessionStart = if typeof(space) == "number" then space else 0
		statsStageRef:SetAttribute("HoldBag", true)
	end
end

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

-- one confirmed item joins the running "+N" (bag spots), with a pop
local function addCombo(kind: string)
	if not sessionActive or merging then
		return -- (a confirmation after the merge: the bag number already shows it)
	end
	local isGold = kind == "Gold"
	local isDiamond = kind == "Diamond"
	comboMoney += ITEM_SPOTS[kind] or 1
	comboLabel.Text = "+" .. formatNumber(comboMoney)
	if comboDrop then
		comboDrop.Text = comboLabel.Text
	end
	comboGroup.GroupTransparency = 0
	comboScale.Scale = (if isDiamond then 1.45 elseif isGold then 1.3 else 1.12) + math.min(combo, 20) * 0.005
	TweenService:Create(comboScale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end
-- items confirmed after they landed (slow answer) join the "+N" one by one, a beat apart, not in a lump
local COUNT_DRIP = 0.06
local countQueue: { string } = {}
local lastDrip = 0

-- an own item lands in the view: sound and panel punch at once; it counts in the "+N" only once the server has
-- confirmed it (user 2026-11-12: the "+N" must never go back down), usually already the case when it lands
local function onArrival(kind: string, confirmed: boolean)
	local now = os.clock()
	holdBag()
	lastArrival = now
	combo += 1
	if kind == "Diamond" then
		playDiamond()
	elseif kind == "Gold" then
		playGold()
	else
		playTink(combo)
		if combo % CASCADE_EVERY == 0 then
			playCascade()
		end
	end
	punchPanel()
	if confirmed then
		addCombo(kind)
	end
end

holdBagHook = holdBag

-- end of a grab session: the "+N" glides into the bag number, then the HUD counts it up
local function mergeSession()
	merging = true
	-- the "+N" shows exactly what the server added this session (refused or swapped grabs are already corrected)
	local space = player:GetAttribute("BagSpace")
	local gain = (if typeof(space) == "number" then space else 0) - bagAtSessionStart
	if gain > 0 then
		comboLabel.Text = "+" .. formatNumber(gain)
		if comboDrop then
			comboDrop.Text = comboLabel.Text
		end
	end
	local target = comboHome + UDim2.fromOffset(4, 46)
	local glide = TweenService:Create(comboGroup, TweenInfo.new(MERGE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = target, GroupTransparency = 1 })
	local shrink = TweenService:Create(comboScale, TweenInfo.new(MERGE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.7 })
	glideTweens = { glide, shrink }
	glide.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed then
			finishMerge()
			statsStageRef:SetAttribute("HoldBag", false) -- the HUD now counts the bag number up
		end
	end)
	shrink:Play()
	glide:Play()
end
RunService.Heartbeat:Connect(function()
	drainSnaps()
	drainTinks()
	if #countQueue > 0 and os.clock() - lastDrip >= COUNT_DRIP then
		lastDrip = os.clock()
		addCombo(table.remove(countQueue, 1) :: string)
	end
	-- merge once idle and every predicted item is settled (confirmed or rolled back), so the totals agree
	local idle = os.clock() - math.max(lastGrabActivity, lastArrival)
	if sessionActive and not merging and idle >= SESSION_IDLE and ((next(predicted) == nil and ownFlying <= 0 and #countQueue == 0) or idle >= SESSION_IDLE + PREDICT_TIMEOUT) then
		sessionActive = false
		if comboMoney > 0 then
			mergeSession()
		else
			statsStageRef:SetAttribute("HoldBag", false)
		end
	end
end)
-- a deposit empties the bag: never hold the counter across it
player:GetAttributeChangedSignal("BagSpace"):Connect(function()
	local space = player:GetAttribute("BagSpace")
	if typeof(space) == "number" and space == 0 and not sessionActive then
		statsStageRef:SetAttribute("HoldBag", false)
	end
end)

----------------------------------------------------------------------------------------------------
-- Flying bundles (pooled parts, animated every frame so they follow the moving camera)
----------------------------------------------------------------------------------------------------

-- (type Flyer is declared with the prediction block at the top)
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

-- a flyer leaves the air (landed, finished early or cancelled)
local function dropFlyer(f: Flyer)
	f.Live = false
	releasePart(f.Part, f.Kind)
	if f.Own then
		ownFlying -= 1
	end
end

local function spawnFlyer(start: CFrame, delay: number, own: boolean, target: BasePart?, kind: string, confirmed: boolean?): Flyer
	if #flyers >= HARD_FLYERS then
		-- safety net only: finish the oldest immediately
		local oldest = table.remove(flyers, 1)
		if oldest then
			dropFlyer(oldest)
			if oldest.Own then
				onArrival(oldest.CountKind, oldest.Confirmed)
				oldest.Counted = oldest.Confirmed
			end
		end
	elseif #flyers >= MAX_FLYERS then
		-- many in the air: the oldest few hurry up (they still fly, just faster)
		local hurried = 0
		for _, f in flyers do
			if not f.Rush then
				f.Rush = true
				hurried += 1
				if hurried >= 4 then
					break
				end
			end
		end
	end
	local part = takePart(kind)
	part.CFrame = start
	part.Parent = fxFolder
	local flyer: Flyer = {
		Part = part,
		Start = start,
		Elapsed = 0,
		Delay = delay,
		SpinAxis = Vector3.new(math.random() - 0.5, 1, math.random() - 0.5).Unit,
		Own = own,
		Target = target,
		Kind = kind,
		CountKind = kind,
		Live = true,
		Confirmed = confirmed ~= false, -- server flyers are confirmed; predicted ones wait for the answer
		Counted = false,
	}
	if own then
		ownFlying += 1
	end
	table.insert(flyers, flyer)
	return flyer
end

-- a refused pickup still in the air disappears without being counted
local function cancelFlyer(f: Flyer)
	local index = table.find(flyers, f)
	if index then
		table.remove(flyers, index)
		dropFlyer(f)
	end
end

-- the server confirmed the item a predicted flyer stands for (kind: what it really took): it counts when it lands, or
-- now (dripped) if it has landed already
local function confirmFlyer(f: Flyer, kind: string)
	f.CountKind = kind
	f.Confirmed = true
	if f.Own and not f.Live and not f.Counted then
		f.Counted = true
		table.insert(countQueue, kind)
	end
end

RunService.RenderStepped:Connect(function(dt)
	local camCF = camera.CFrame
	local i = 1
	while i <= #flyers do
		local f = flyers[i]
		local done = false
		local step = if f.Rush then dt * RUSH else dt
		if f.Delay > 0 then
			f.Delay -= step
		else
			f.Elapsed += step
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
			dropFlyer(f)
			if f.Own then
				onArrival(f.CountKind, f.Confirmed)
				f.Counted = f.Confirmed
			end
		else
			i += 1
		end
	end
end)

predictGrab = function(parts: { BasePart }, requestId: number?)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local now = os.clock()
	if requestId then
		requests[requestId] = { T = now, Parts = parts }
	end
	local stagger = staggerFor(#parts)
	for index, part in parts do
		local kind = partKind(part)
		part.LocalTransparencyModifier = 1
		local flyer = spawnFlyer(part.CFrame, (index - 1) * stagger, true, if root and root:IsA("BasePart") then root else nil, kind, false)
		predicted[part] = { T = now, CF = part.CFrame, Kind = kind, Flyer = flyer }
	end
	playSnaps(#parts, stagger * (#parts - 1)) -- a snap per banknote (user 2026-11-13, every tool)
end

-- Tools predict their pickups here too (Agent A, 2026-11-13, user: the money must fly at the click with every tool).
-- Agent B's ToolController passes the tool's shape, best first (Shared.Tools.ToolShapes). At most maxCount of those
-- items that are still on the pile and fit in the bag (minus the items already flying unanswered) are hidden and fly
-- now. withRequest (a pulse) gives them a request id that the server echoes in GrabFx, which settles them as for the
-- Hand; without one (a stream) the server's GrabFx is matched by position. Returns the chosen parts and the id.
local predictPickup = Instance.new("BindableFunction")
predictPickup.Name = "PredictPickup"
predictPickup.OnInvoke = function(candidates: { any }, maxCount: number, withRequest: boolean?): ({ BasePart }, number?)
	local chosen: { BasePart } = {}
	if typeof(candidates) ~= "table" or typeof(maxCount) ~= "number" or not predictGrab then
		return chosen, nil
	end
	local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
	local unanswered = 0
	for _ in predicted do
		unanswered += 1
	end
	local free = if typeof(space) == "number" and typeof(cap) == "number" then cap - space - unanswered else maxCount
	local limit = math.min(math.floor(maxCount), free)
	for _, part in candidates do
		if #chosen >= limit then
			break
		end
		if typeof(part) == "Instance" and part:IsA("BasePart") and part.Parent and not predicted[part]
			and part:GetAttribute("Grabbable") == true and typeof(part:GetAttribute("Slot")) == "number" then
			table.insert(chosen, part)
		end
	end
	if #chosen == 0 then
		return chosen, nil
	end
	local requestId: number? = nil
	if withRequest then
		requestSeq += 1
		requestId = requestSeq
	end
	if holdBagHook then
		holdBagHook()
	end
	predictGrab(chosen, requestId)
	return chosen, requestId
end
predictPickup.Parent = script

-- one predicted pickup did not happen: the item shows on the pile again and its flyer disappears (one that already
-- landed was never counted, so the "+N" has nothing to give back)
local function unpredict(part: BasePart)
	local info = predicted[part]
	if not info then
		return
	end
	predicted[part] = nil
	if part.Parent then
		part.LocalTransparencyModifier = 0
	end
	local flyer = info.Flyer
	if flyer and flyer.Live then
		cancelFlyer(flyer)
	end
end

-- The server's answer to one of our grabs settles all of its items at once. Returns the server items that the prediction
-- already shows (they get no new flyer).
local function settle(request: Request, cframes: { any }, kinds: { any }?): { [number]: boolean }
	local shown: { [number]: boolean } = {}
	local open: { BasePart } = {} -- predicted items of this grab not matched yet
	for _, part in request.Parts do
		if predicted[part] then
			table.insert(open, part)
		end
	end
	local swaps: { number } = {}
	for index, cf in cframes do
		if typeof(cf) == "CFrame" then
			local hit: number? = nil
			for k, part in open do
				local info = predicted[part]
				if info and (info.CF.Position - cf.Position).Magnitude < 0.3 then
					hit = k
					break
				end
			end
			if hit then
				local part = table.remove(open, hit) :: BasePart
				local info = predicted[part]
				predicted[part] = nil -- taken as predicted (the server destroys the part)
				if info and info.Flyer then
					confirmFlyer(info.Flyer, info.Kind)
				end
				shown[index] = true
			else
				table.insert(swaps, index)
			end
		end
	end
	-- the server took another item instead of a predicted one: the predicted flyer stands for it (same kind first), and
	-- the predicted item, still on the server's pile, shows again
	for _, index in swaps do
		local raw = if typeof(kinds) == "table" then kinds[index] else nil
		local kind = if raw == "Gold" or raw == "Diamond" then raw else "Cash"
		local pick: number? = nil
		for k, part in open do
			local info = predicted[part]
			if info and info.Kind == kind then
				pick = k
				break
			end
		end
		if not pick and #open > 0 then
			pick = 1
		end
		if pick then
			local part = table.remove(open, pick) :: BasePart
			local info = predicted[part]
			predicted[part] = nil
			if part.Parent then
				part.LocalTransparencyModifier = 0
			end
			if info and info.Flyer then
				confirmFlyer(info.Flyer, kind)
			end
			shown[index] = true
		end
	end
	-- the rest was refused: undone now, before it lands and is counted
	for _, part in open do
		unpredict(part)
	end
	return shown
end

-- an answer that never came: the items come back after PREDICT_TIMEOUT
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	for part, info in predicted do
		if now - info.T > PREDICT_TIMEOUT then
			unpredict(part)
		end
	end
	for id, request in requests do
		if now - request.T > PREDICT_TIMEOUT then
			requests[id] = nil
		end
	end
end)

grabFx.OnClientEvent:Connect(function(grabber: Player, cframes: { CFrame }, kinds: { string }?, requestId: number?)
	if typeof(cframes) ~= "table" then
		return
	end
	local character = grabber.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local own = grabber == player
	local already: { [number]: boolean } = {}
	if own then
		local request = if typeof(requestId) == "number" then requests[requestId] else nil
		if request then
			requests[requestId :: number] = nil
			already = settle(request, cframes, kinds)
		else
			-- no id (or that grab already timed out): items already shown by the prediction are matched by position
			for index, cf in cframes do
				if typeof(cf) == "CFrame" then
					for part, info in predicted do
						if (info.CF.Position - cf.Position).Magnitude < 0.3 then
							already[index] = true
							predicted[part] = nil
							if info.Flyer then
								confirmFlyer(info.Flyer, info.Kind)
							end
							break
						end
					end
				end
			end
		end
		-- snaps already played by the prediction are not repeated: one for each other item (playSnaps)
		local matched = 0
		for _ in already do
			matched += 1
		end
		local fresh = #cframes - matched
		playSnaps(fresh, staggerFor(fresh) * math.max(fresh - 1, 0), matched + 1)
	elseif #cframes > 0 and root and root:IsA("BasePart") then
		playRemoteRustle(root)
	else
		return
	end
	-- every own item flies (user 2026-11-13: dice rolls are mostly answered here); other players' (old path) at most 10
	local fresh = 0
	for index in cframes do
		if not already[index] then
			fresh += 1
		end
	end
	local stagger = staggerFor(fresh)
	local launched = 0
	for index, cf in cframes do
		if typeof(cf) ~= "CFrame" or (not own and index > 10) then
			break
		end
		local raw = if typeof(kinds) == "table" then kinds[index] else nil
		local kind = if raw == "Gold" or raw == "Diamond" then raw else "Cash"
		if not already[index] then
			spawnFlyer(cf, launched * stagger, own, if root and root:IsA("BasePart") then root else nil, kind)
			launched += 1
		end
	end
end)

-- Other players' pickups, lighter (user 2026-11-13: the own pickups stay exactly as they are; the others' are simpler).
-- The server (PickupFx) sends at most one message per grabber about every 0.25 s: how many items it took, how many of
-- them gold bars and diamonds, and where. This client plays the rustle at the grabber and up to OTHERS_FLYERS generic
-- flyers from that spot. Own pickups never come this way (they arrive through GrabFx above).
local OTHERS_FLYERS = 3
grabFxOthers.OnClientEvent:Connect(function(grabber: Player, centre: Vector3, count: number, gold: number?, diamond: number?)
	if typeof(grabber) ~= "Instance" or not grabber:IsA("Player") or typeof(centre) ~= "Vector3" then
		return
	end
	if typeof(count) ~= "number" or count ~= count or count < 1 then
		return
	end
	local character = grabber.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return
	end
	playRemoteRustle(root)
	-- the special items first, so a gold bar or a diamond in the handful shows
	local kinds = {}
	if typeof(diamond) == "number" and diamond >= 1 then
		table.insert(kinds, "Diamond")
	end
	if typeof(gold) == "number" and gold >= 1 then
		table.insert(kinds, "Gold")
	end
	local shown = math.min(math.floor(count), OTHERS_FLYERS)
	while #kinds < shown do
		table.insert(kinds, "Cash")
	end
	for i = 1, shown do
		local offset = Vector3.new(math.random() - 0.5, math.random() * 0.5, math.random() - 0.5) * 2
		local start = CFrame.new(centre + offset) * CFrame.Angles(math.random() * math.pi * 2, math.random() * math.pi * 2, 0)
		spawnFlyer(start, (i - 1) * STAGGER, false, root, kinds[i])
	end
end)
