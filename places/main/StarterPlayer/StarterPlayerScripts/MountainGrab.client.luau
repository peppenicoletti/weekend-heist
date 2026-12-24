--!strict
-- Grabbing bundles from the vault money mountain, plus the grab feel (effects and sound).
-- First person (StarterPlayer.CameraMode = LockFirstPerson): aim is the screen centre (HUD dot), on touch too (B, 2026-12-05,
-- five-item list: a finger down on the world grabs at the crosshair, Shared/TouchHold; the tapped point no longer aims).
-- No highlight on the target.
-- The bundle taken is the grabbable one in reach (GrabRange from the head) closest to the aim
-- direction (within AIM_CONE degrees), slightly preferring near ones. With none in the cone, it is the takeable one
-- nearest to the point of the pile the aim hits (user 2026-11-13: at the bottom of a hole, the rim). The server validates
-- everything.
-- Input (Shared/Device.Binds.Use): click or E (hold to keep grabbing), gamepad R2, the touch pad's button (held), or a
-- finger down anywhere on the world (Shared/TouchHold: held, it keeps grabbing at the crosshair, also while it turns the
-- view).
--
-- Feel (own grabs): each bundle pops off the pile and is sucked into the bottom of the view, spinning
-- and shrinking; on arrival a coin clink plays whose pitch climbs a pentatonic ladder while grabs
-- keep coming (combo), the bag panel punches and a "+N" counter (bag spots added) pops just above the bag numbers.
-- A paper snap (round robin, pitch jitter) plays for each bundle as it leaves the pile: a grab of up to 4 items snaps
-- 0.1 s apart, a bigger batch (the tools) riffles one snap per banknote over its flight; the clinks of a burst of
-- landings follow each other instead of being dropped (user 2026-11-13: every tool sounds like the Hand).
-- Other players: their bundles fly to their character with a quieter 3D rustle.
-- Tools (Agent B, 2026-11-17, user: "si vedono troppo pochi soldi che entrano dentro ai tool"): while a tool is shown,
-- own flyers end in its intake (player attribute WH_ToolIntake, camera space, set by ToolController); the Hand as before.
-- Sounds live in ReplicatedStorage.Assets.Sounds (GrabRustle1..4, GrabClink, CoinCascade; attribute Source =
-- origin/licence). Every 10th bundle of a combo also plays a coin cascade. Empty ids are skipped.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))
-- Economy v5 (Agent A, 2026-11-16): item kinds include cash packs (Pack5 / Pack25 / Pack100: their own models, 3 / 8 / 20
-- bag spots); the Hand takes single items only (its lift), so packs are never aimed at or shown flying for it
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device"))
-- (B, 2026-12-05, record B-2026-12-05-five-item-list; user: "anche da telefono bisogna riuscire a toccare e prendere dove
-- mira il cross air") a finger down on the world is the Use input held at the crosshair
local TouchHold = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TouchHold"))
-- shared cues (Agent A, 2026-11-21): misses and a full bag read with the sound off; random pitch 0.92-1.08
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local HAND_LIFT = Economy.ToolLift("Hand")

local AIM_CONE = 12 -- degrees
local DISTANCE_WEIGHT = 0.4 -- degrees of aim error one stud of distance is worth
-- (B, 2026-12-19, phone UI) touch only: with nothing in AIM_CONE, the takeable item in reach closest to the screen centre
-- within 55 degrees of the view (a new player tapped the cash in front with the camera level and got "TOO FAR"; the
-- server checks the reach only, never the aim: VaultSystem.Grab)
local TOUCH_CONE_COS = math.cos(math.rad(55))
local FLY_TIME = 0.42 -- seconds from the pile to the view
-- (Agent A, 2026-11-27, user: "le banconote vengono verso il player senza offuscare la visuale") only the tools that pull
-- the money in (ToolConfig PullsCash: Cash Bucket, Band Magnet, Industrial Vacuum) take the own cash into themselves.
-- With every other tool, and the Hand, it comes towards the player: each note pops up and takes its own way out (a
-- fan direction mostly to its side, a small loop, a paper flutter, its own timing; user: "piu casuale e creativa"), then
-- all of it converges into the player's chest under the lower edge at the centre of the view (user: "deve sembrare che i
-- soldi entrano nel petto", one stream at the end). A cubic path whose end follows the camera; the note eases after it.
local ToolConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Tools"):WaitForChild("ToolConfig"))
-- camera space: the chest, just under the bottom edge at the centre of the view (2.2 studs out: closer, a piece passing
-- the camera read huge)
local TO_PLAYER_Y, TO_PLAYER_Z = -2.3, -2.2 -- (review A: some ends sat on screen at -2.0)
-- (2026-11-27, 3 blind reviewers, round A: "a flat curtain") a real arc and a wide fan far from the camera, a longer
-- flight that speeds up into the chest, launches spread out in a ripple, a swell in the air
-- (round B: "one upward fountain") three ways out: 35% a high toss, 40% a wide side sweep, 25% a low scoop; the apex
-- stays under the top quarter of the view; the note swoops into the chest from its side; a longer ripple
-- (round C: two columns at the end, pieces hard to see) one funnel that closes on screen, bigger notes, a longer flight
local TO_PLAYER_EASE = 1.6
local TO_PLAYER_TIME = 1.15 -- x the flight time: about 0.5 s (round G, speed: at 0.7 s a big take's stream lasted 1.8 s)
-- (Agent A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments; user: "rendi un po piu istantaneo l inizio
-- dell animazione del volo dei cash ... la parte iniziale un po piu veloce, facendola sembrare piu reattiva") every
-- flight leaves at once: LAUNCH_KICK of its path follows an ease-out (full speed on the first frame), the rest keeps
-- its old acceleration, so it still speeds into the chest. The flight time is unchanged, so the arrival is a little
-- slower than before and stays readable (start speed about x4, end speed about 0.7x of the old curves).
local LAUNCH_KICK = 0.3
local function launchEase(t: number, accel: number): number
	local kick = 1 - (1 - t) * (1 - t)
	return accel + (kick - accel) * LAUNCH_KICK
end
local toPlayerSide = 1
local function pullsCash(id: any): boolean
	local def = if typeof(id) == "string" then ToolConfig.ById[id] else nil
	return def ~= nil and def.PullsCash == true
end
-- (Agent A, 2026-11-25, user: "vorrei che i movimenti dell'animazione delle banconote siano randomizzati di un po' cosi
-- non sembra sempre uguale, un po' come i suoni ripetuti") every flight varies a little around the same blueprint, like
-- the sounds' pitch: its lift over the pile, its time, its turns (and their direction), a sideways bow and the pop.
local FLIGHT_VARY = { Lift = { 0.8, 1.25 }, Time = { 0.9, 1.12 }, Turns = { 0.75, 1.3 }, Bow = 0.9, Pop = { 0.6, 1.4 } }
local flightRng = Random.new()
local STAGGER = 0.045 -- seconds between bundles of one multi-grab
-- Every banknote flies (user 2026-11-13: with the dice, the rake and the magnet some skipped their animation). A big
-- batch (tools) launches within SPREAD_MAX; past MAX_FLYERS in the air the oldest hurry (RUSH times faster) instead of
-- vanishing; only past HARD_FLYERS, a safety net, do the oldest finish at once.
local SPREAD_MAX = 0.3
-- (Agent A, 2026-11-25, record A-2026-11-25-chip-gauntlet-anim; user: the final chip and the gauntlet "sembra che prendono
-- meno di quanto prendono veramente e le animazioni sono un po' choppy") were 140 / 240: a Domino Chip throw is about 177
-- items, so a third of them hurried 5x and vanished. The flyers now stay parked in the pool and move in one BulkMoveTo, so
-- more of them cost less.
-- (the gauntlet's 777 JACKPOT is about 376 items at once: at 260, 253 of them hurried, measured)
-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "lag pesante durante l'animazione di quando si prendono soldi ... specialmente verso gli ultimi tool") a touch device keeps fewer flyers in the air: the
-- late tools take 180-900 items a grab and a phone cannot move 640 at once (PC: 420 / 640, as tuned)
local MAX_FLYERS = if game:GetService("UserInputService").TouchEnabled and not game:GetService("UserInputService").KeyboardEnabled then 180 else 420
local HARD_FLYERS = if MAX_FLYERS < 420 then 260 else 640
local RUSH = 5
local function staggerFor(count: number): number
	return if count > 1 then math.min(STAGGER, SPREAD_MAX / (count - 1)) else 0
end
local COMBO_RESET = 0.9 -- seconds without arrivals before the combo resets
local LADDER = { 0, 2, 4, 7, 9, 12 } -- semitones (major pentatonic); then it sparkles on the top notes
local TOP_NOTES = { 9, 12, 14 } -- (A, 2026-11-29: the ladder climbs one step more and sparkles an octave up)
local CASCADE_EVERY = 10 -- a coin cascade rewards every 10th bundle of a combo
local TINK_GAP = 0.05 -- minimum seconds between two landing pops (A, 2026-12-11: 0.035 for the old pats; at most 20 pops a second)
-- a burst of landings (a tool's big batch) clinks one after another, about TINK_GAP apart, each at most TINK_LAG after
-- its banknote landed; past that it is skipped, so the sound stays in time (user 2026-11-13: a sound for every banknote)
local TINK_LAG = 0.25

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local grabRemote = remotes:WaitForChild("GrabBundle") :: RemoteEvent
local grabFx = remotes:WaitForChild("GrabFx") :: RemoteEvent
local grabFxOthers = remotes:WaitForChild("GrabFxOthers") :: UnreliableRemoteEvent
local assets = ReplicatedStorage:WaitForChild("Assets")
local template = assets:WaitForChild("MoneyBundle") :: BasePart
local kindTemplates: { [string]: BasePart } = {}
for kind, def in Economy.Kinds do
	local t = assets:WaitForChild(def.Template, 5)
	kindTemplates[kind] = if t and t:IsA("BasePart") then t else template
end
local function templateFor(kind: string): BasePart
	return kindTemplates[kind] or template
end
local soundsFolder = assets:WaitForChild("Sounds")
local mountain = workspace:WaitForChild("Casino"):WaitForChild("Vault"):WaitForChild("Mountain")
-- (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag) VaultSystem now parks a part that leaves the pile and
-- reuses it later for a newly shown item: a part this client hid for its prediction is shown again once it leaves the
-- mountain, so it never comes back invisible
mountain.ChildRemoved:Connect(function(child)
	if child:IsA("BasePart") and child.LocalTransparencyModifier ~= 0 then
		child.LocalTransparencyModifier = 0
	end
end)

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Include
overlapParams.FilterDescendantsInstances = { mountain }
local pileRayParams = RaycastParams.new() -- the aim ray against the pile (fallback target, see findTarget)
pileRayParams.FilterType = Enum.RaycastFilterType.Include
pileRayParams.FilterDescendantsInstances = { mountain }
local FALLBACK_RADIUS = 3 -- studs around the aimed point searched when nothing takeable is in the aim cone
-- (B, 2026-12-19, phone UI, review) the touch wide pick (findTarget) must be in sight of the head: what collides between
-- them (a wall, a machine, a door; not the pile, not the own character) leaves the old miss
local sightParams = RaycastParams.new() -- (B, 2026-12-19, phone UI, review)
sightParams.FilterType = Enum.RaycastFilterType.Exclude
sightParams.RespectCanCollide = true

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
	local out = if typeof(v) == "number" then v else fallback
	-- (A, 2026-12-03, record A-2026-12-03-eight-item-list) a won raid's / juggernaut's GRAB SPEED reward (BuffGrabSpeed,
	-- EventBuffService): the Hand's wait is shorter, as the server's LoopState.GetStat("GrabCooldown") takes it
	if name == "GrabCooldown" then
		local m = player:GetAttribute("BuffGrabSpeed")
		if typeof(m) == "number" and m > 1.0001 and m < 10 then
			out /= m
		end
	end
	return out
end

-- Client prediction (user 2026-11-12: a click must pick up instantly). The aimed bundle is hidden and flies to the
-- player at once; the server stays authoritative. Every grab carries a request id: the server echoes it in GrabFx, or
-- sends an empty GrabFx when it refuses the grab, and that answer settles the grab at once (user 2026-11-12: no "+N"
-- jump). Items taken as predicted keep their flyer; an item the server swapped reuses the predicted flyer (the predicted
-- item shows on the pile again); refused items go back on the pile. An item counts in the "+N" only once it has landed
-- AND the server has confirmed it, so the "+N" never goes back down. PREDICT_TIMEOUT only covers an answer that never
-- comes.
local PREDICT_TIMEOUT = 1.5
local ITEM_SPOTS: { [string]: number } = {}
for kind, def in Economy.Kinds do
	ITEM_SPOTS[kind] = def.Spots
end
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
	-- (Agent A, 2026-11-25) this flight's own variation (see FLIGHT_VARY)
	Lift: number,
	Time: number,
	Turns: number,
	Bow: Vector3,
	Pop: number,
	Shown: number?, -- the transparency last written (written only when it changes)
	-- (Agent A, 2026-11-27) towards the player (a tool that does not pull the money in): its side (-1 / 1), how far out
	-- it leaves the view and how far it swings out on the way
	ToPlayer: boolean?,
	Side: number?,
	ExitX: number?,
	-- (2026-11-27) its own way: fan direction (radians, 0 = right) and reach, a loop (size, turns, phase), a paper
	-- flutter (rate, size), how tightly it follows its path (lerp rate) and where it is now
	FanA: number?,
	FanR: number?,
	FanUp: number?, -- how much of the fan points up
	LiftK: number?, -- x Lift: the arc's height (toss 0.8, sweep 0.45, scoop 0.3)
	Sweep: number?, -- studs to its side as it swoops into the chest (signed)
	Bend: number?, -- a sideways bow in mid-air, to its side (studs)
	Trail: boolean?, -- (round E) draws a short light streak
	TrailOn: boolean?,
	Loop: number?,
	Spin: number?,
	Phase: number?,
	FlutterF: number?,
	FlutterA: number?,
	Follow: number?,
	Fixed: boolean?,
	IntoTool: boolean?,
	ToolId: string?,
	Stream: boolean?,
	Near: boolean?,
	Gather: Vector3?,
	EndBow: number?,
	Drag: boolean?,
	HighStart: boolean?, UpBow: number?, Direct: boolean?,
	ExpK: number?,
	OffStart: boolean?,
	Cw: number?, -- (round G) 0-1, how close to the screen centre: damps the swell there
	Pos: Vector3?,
}
type Request = { T: number, Parts: { BasePart } }
local predicted: { [BasePart]: { T: number, CF: CFrame, Kind: string, Flyer: Flyer? } } = {}
local requests: { [number]: Request } = {}
local requestSeq = 0
local ownFlying = 0 -- own flyers in the air: the grab session merges only once they have all landed
local predictGrab: (({ BasePart }, number?, { number }?, number?) -> ())? = nil -- assigned once the flyer and sound helpers exist
local holdBagHook: (() -> ())? = nil -- set once the HUD session helpers exist (holdBag)
local NEIGHBOUR_RADIUS = 3.2 -- extra items of a multi-grab are predicted among the aimed bundle's nearest neighbours
local function partKind(part: BasePart): string
	return Economy.KindOf(part.Name)
end

local function findTarget(screenPoint: Vector2): BasePart?
	local eye = headPosition()
	if not eye then
		return nil
	end
	local ray = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
	local reach = stat("GrabRange", LoopConfig.GrabRange) -- equipped tool's reach (server-validated)
	local best: BasePart? = nil
	-- (B, 2026-12-05, record B-2026-12-05-five-item-list; user: "non viene presa esattamente la banconota che è mirata dal
	-- crosshair", on every device) the item the crosshair's ray hits comes first when it can be taken. The cone below scores
	-- item centres (angle + distance), so a nearer neighbour whose centre lay closer to the aim line could win over the
	-- bundle under the crosshair. The ray steps through items already flying (predicted) that are still on the pile.
	local aimDir = ray.Direction.Unit
	local from, rayLeft = ray.Origin, (eye - ray.Origin).Magnitude + reach + 4
	local hit: RaycastResult? = nil
	for _ = 1, 4 do
		local h = workspace:Raycast(from, aimDir * rayLeft, pileRayParams)
		if not h then
			break
		end
		if not predicted[h.Instance :: BasePart] then
			hit = h
			break
		end
		local step = (h.Position - from).Magnitude + 0.05
		from += aimDir * step
		rayLeft -= step
		if rayLeft <= 0 then
			break
		end
	end
	if hit then
		local aimed = hit.Instance
		if aimed:GetAttribute("Grabbable") == true and (aimed.Position - eye).Magnitude <= reach
			and Economy.LiftOfPart(aimed) <= HAND_LIFT
		then
			return aimed :: BasePart
		end
		-- the aimed item can't be taken (it holds others up, or it is too heavy): the takeable item nearest to the aimed
		-- point, so digging down takes from the rim (user 2026-11-13; this was the fallback after the cone)
		local bestDistance = FALLBACK_RADIUS
		for _, part in workspace:GetPartBoundsInRadius(hit.Position, FALLBACK_RADIUS, overlapParams) do
			if part:GetAttribute("Grabbable") == true and not predicted[part :: BasePart] and (part.Position - eye).Magnitude <= reach
				and Economy.LiftOfPart(part) <= HAND_LIFT
			then
				local d = (part.Position - hit.Position).Magnitude
				if d < bestDistance then
					best, bestDistance = part :: BasePart, d
				end
			end
		end
		if best then
			return best
		end
	end
	-- the aim is off the pile (or past the reach), or nothing near the aimed point can be taken: the best item in the cone
	local bestScore = math.huge
	local cosCone = math.cos(math.rad(AIM_CONE))
	-- (B, 2026-12-19, phone UI) touch: the best item of the wide cone (TOUCH_CONE_COS), taken only when the aim cone is empty
	local wide: BasePart?, wideScore = nil, math.huge
	local cosWide = if Device.input() == "touch" then TOUCH_CONE_COS else 2 -- (B, 2026-12-19, phone UI) 2: never (PC / gamepad)
	for _, part in workspace:GetPartBoundsInRadius(eye, reach, overlapParams) do
		if part:GetAttribute("Grabbable") == true and not predicted[part :: BasePart] and (part.Position - eye).Magnitude <= reach
			and Economy.LiftOfPart(part) <= HAND_LIFT
		then
			local dot = ray.Direction.Unit:Dot((part.Position - ray.Origin).Unit)
			if dot >= cosCone then
				local score = math.deg(math.acos(math.clamp(dot, -1, 1))) + DISTANCE_WEIGHT * (part.Position - eye).Magnitude
				if score < bestScore then
					best, bestScore = part :: BasePart, score
				end
			elseif dot >= cosWide then -- (B, 2026-12-19, phone UI) same score: closest to the screen centre, then nearest
				local score = math.deg(math.acos(math.clamp(dot, -1, 1))) + DISTANCE_WEIGHT * (part.Position - eye).Magnitude
				if score < wideScore then
					wide, wideScore = part :: BasePart, score
				end
			end
		end
	end
	if not best and wide then -- (B, 2026-12-19, phone UI, review) the wide pick only in sight (one ray)
		local ch = player.Character
		sightParams.FilterDescendantsInstances = if ch then { mountain, ch } else { mountain }
		local to = wide.Position - eye
		local block = workspace:Raycast(eye, to, sightParams)
		if block and (block.Position - eye).Magnitude < to.Magnitude - 1 then
			return nil
		end
	end
	return best or wide -- (B, 2026-12-19, phone UI) wide stays nil off touch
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
	Feedback.cooldown(left) -- (Agent A, 2026-11-22) the same wait as a ring at the crosshair
	tween.Completed:Connect(function(state)
		local pop = stage:FindFirstChild("Pop")
		if state == Enum.PlaybackState.Completed and pop and pop:IsA("UIScale") then
			pop.Scale = 1.07
			TweenService:Create(pop, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end)
	tween:Play()
end


-- A grab that takes nothing says why, under the crosshair (Agent A, 2026-11-21: with the sound off a miss looked like
-- lag). Only when the aim is on the pile: "TOO FAR" past the reach, "NOTHING TO GRAB" when nothing there can be taken
-- (items holding others up). Aiming elsewhere (a wall, the casino) stays quiet. At most one cue per MISS_GAP while held.
local MISS_GAP = 0.45
local lastCue = 0
local lastProbe = 0
-- (B, 2026-12-19, phone UI) a takeable item in reach whose direction from the head is below the aim (the LOOK DOWN cue)
local function takeableBelow(eye: Vector3, aim: Vector3, reach: number): boolean
	for _, part in workspace:GetPartBoundsInRadius(eye, reach, overlapParams) do
		local to = part.Position - eye
		if part:GetAttribute("Grabbable") == true and not predicted[part :: BasePart] and to.Magnitude <= reach
			and to.Unit.Y < aim.Y and Economy.LiftOfPart(part) <= HAND_LIFT
		then
			return true
		end
	end
	return false
end
local function missCue(screenPoint: Vector2)
	local now = os.clock()
	if now - lastCue < MISS_GAP or now - lastProbe < 0.1 or player:GetAttribute("InGame") ~= true then
		return -- (held off the pile: one probe ray every 0.1 s at most, not every frame)
	end
	lastProbe = now
	local eye = headPosition()
	if not eye then
		return
	end
	local ray = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
	local hit = workspace:Raycast(ray.Origin, ray.Direction.Unit * 90, pileRayParams)
	if not hit then
		return
	end
	lastCue = now
	local reach = stat("GrabRange", LoopConfig.GrabRange)
	if (hit.Position - eye).Magnitude > reach + 1 then
		-- (B, 2026-12-19, phone UI) touch: a takeable item in reach below the aim (camera level, standing on the pile): look down
		Feedback.tag(if Device.input() == "touch" and takeableBelow(eye, ray.Direction.Unit, reach) then "LOOK DOWN" else "TOO FAR",
			Feedback.Colors.Gold, "Dud")
	elseif Feedback.steepNear(hit.Position, eye, reach, FALLBACK_RADIUS + 1) then
		Feedback.steepCue() -- (A, 2026-11-22) only the slope rule holds the items here: dig from another spot
	elseif Feedback.heavyNear(hit.Position, eye, reach, FALLBACK_RADIUS + 1, HAND_LIFT) then
		-- (A, 2026-11-24) only packs the Hand can't lift here: say so, and now and then over the pack (Feedback.heavyProbe)
		Feedback.tag("TOO HEAVY!", Feedback.Colors.Bad, "Dud")
		Feedback.heavyProbe(hit.Position, eye, reach, FALLBACK_RADIUS + 1, HAND_LIFT)
	else
		-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue; readiness audit S0) in the tutorial: where to go, not what is missing
		local tut = player:GetAttribute("TutStep")
		Feedback.tag(if typeof(tut) == "number" and tut > 0 then "STEP CLOSER" else "NOTHING TO GRAB", Feedback.Colors.Grey, "Dud")
	end
end
-- the bag is full: the grab is still sent (the server decides) but the refusal shows at once
local function fullCue()
	local now = os.clock()
	if now - lastCue < MISS_GAP then
		return
	end
	lastCue = now
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RackV2: no bag (ToolConfig's flag: no new local here)
	Feedback.tag(if ToolConfig.RackV2 then "FULL!" else "BAG FULL!", Feedback.Colors.Bad, "Refuse")
end

local function tryGrab(screenPoint: Vector2)
	-- tools 2-9 (Agent B's ToolController) take the input over while one of them is equipped
	local equipped = player:GetAttribute("Tool")
	if typeof(equipped) == "string" and equipped ~= LoopConfig.Upgrades.DefaultTool then
		return
	end
	-- a weapon is out (Agent B's WeaponController, 2026-11-16): the click is an attack, not a grab
	-- (A, 2026-12-13, record A-2026-12-13-throwable-slot) or the PIGGY POP is in hand (PiggyPopClient's PiggyArmed): the
	-- click throws it
	if player:GetAttribute("WeaponOut") == true or player:GetAttribute("PiggyArmed") == true then
		return
	end
	local now = os.clock()
	if now - lastSend < stat("GrabCooldown", LoopConfig.GrabCooldown) then
		return
	end
	local part = findTarget(screenPoint)
	local slot = if part then part:GetAttribute("Slot") else nil
	if not part then
		missCue(screenPoint)
	elseif Feedback.heavyReady() then
		-- (A, 2026-11-24) packs the Hand can't lift next to the one it takes: now and then "TOO HEAVY!" over one of them
		local eyeAt = headPosition()
		if eyeAt then
			Feedback.heavyProbe(part.Position, eyeAt, stat("GrabRange", LoopConfig.GrabRange), FALLBACK_RADIUS + 1, HAND_LIFT)
		end
	end
	if typeof(slot) == "number" then
		lastSend = now
		-- the bag has room, so this grab will pick something up: start the slot refill and show the pickup now
		local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
		-- (A, 2026-12-11) the MAX TOOL: no bag limit while it runs (BagUnlimited, set by the server's Systems/MaxToolShop)
		local free = if player:GetAttribute("BagUnlimited") == true then math.huge
			elseif typeof(space) == "number" and typeof(cap) == "number" then cap - space else math.huge
		if free > 0 then
			refillToolSlot()
			if holdBagHook then
				holdBagHook()
			end
		else
			fullCue()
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
						and Economy.LiftOfPart(other) <= HAND_LIFT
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
		-- (Agent B, 2026-11-21, record B-2026-11-21-first-person-hands) the Hand's grab, for ToolController's first-person
		-- hand: where the cash is, then a new number (the signal)
		if part then
			player:SetAttribute("WH_HandGrabAt", part.Position)
		end
		player:SetAttribute("WH_HandGrabKind", if #picks > 0 and part then partKind(part) else "")
		player:SetAttribute("WH_HandGrab", requestSeq)
		if #picks > 0 and predictGrab then
			predictGrab(picks, requestSeq)
		end
	end
end

RunService.Heartbeat:Connect(function()
	if holding or TouchHold.down() then
		tryGrab(camera.ViewportSize / 2)
	end
end)

-- a press: a grab at the crosshair now (a press during the cooldown flashes the crosshair ring, Agent A, 2026-11-22)
local function pressed()
	local equipped = player:GetAttribute("Tool")
	if (typeof(equipped) ~= "string" or equipped == LoopConfig.Upgrades.DefaultTool) and player:GetAttribute("WeaponOut") ~= true and player:GetAttribute("PiggyArmed") ~= true
		and os.clock() - lastSend < stat("GrabCooldown", LoopConfig.GrabCooldown) then
		Feedback.cooldownNudge()
	end
	tryGrab(camera.ViewportSize / 2)
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if Device.is("Use", input) then
		holding = true
		pressed()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if Device.is("Use", input) then
		holding = false
	end
end)
-- (A, 2026-12-23, record A-2026-12-22-magnet-aimed-pull round 4) the window loses focus (Alt-Tab) while Use is held: the
-- key's end may never arrive, so the hold ends here
UserInputService.WindowFocusReleased:Connect(function()
	holding = false
end)

-- the touch pad's button (Device's action bus): held like the mouse button
Device.on("Use", function(down)
	holding = down
	if down then
		tryGrab(camera.ViewportSize / 2)
	end
end)

-- a finger down on the world (B, 2026-12-05): grabs at the crosshair, then the Heartbeat keeps grabbing while it is down
-- (was a tap on the cash: one grab at the tapped point)
TouchHold.Changed:Connect(function(down: boolean)
	if down then
		pressed()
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

-- User 2026-11-17: the banknotes' own sound (the paper snap and the clink, with every tool) louder; the tools' own
-- effects are quieter (ToolController, TOOL_SOUND_GAIN). On top of the source sounds' volumes (Assets/Sounds).
local CASH_SOUND_GAIN = 1.6

-- (A, 2026-11-29 sound pass, record A-2026-11-29-sound-audit) two banknote sound sets for an A/B listen (user: "A/B, poi
-- scelgo io"): A = the earlier snaps and clink (ElevenLabs free plan: no commercial licence), B = licensed Pro Sound
-- Effects cash takes and coin hits (Assets/Sounds GrabRustleB1-4, GrabClinkB1-2, GoldChimeB, DiamondChimeB, trimmed with
-- PlaybackRegion at measured onsets). ReplicatedStorage attribute GrabSoundSet = "A", "B" or "C" (default C, below). In Studio a
-- small button (bottom right) switches it while you play.
local function loadSounds(names: { string }): { Sound }
	local list = {}
	for _, name in names do
		local s = soundsFolder:FindFirstChild(name)
		if s and hasId(s) then
			table.insert(list, s :: Sound)
		end
	end
	return list
end
local function voicesFor(list: { Sound }, count: number): { { Sound } }
	local v = {}
	for i, s in list do
		v[i] = makeVoices(s, count)
	end
	return v
end
-- clink voices: the takes interleaved (B has two), each at its source volume x CASH_SOUND_GAIN
local function clinkVoices(list: { Sound }, total: number): { Sound }
	local out = {}
	if #list == 0 then
		return out
	end
	local per = math.ceil(total / #list)
	local byTake = voicesFor(list, per)
	for i = 1, per do
		for t, takeVoices in byTake do
			local v = takeVoices[i]
			v.Volume = list[t].Volume * CASH_SOUND_GAIN
			table.insert(out, v)
		end
	end
	return out
end
local rustleSetA = loadSounds({ "GrabRustle1", "GrabRustle2", "GrabRustle3", "GrabRustle4" })
local rustleSetB = loadSounds({ "GrabRustleB1", "GrabRustleB2", "GrabRustleB3", "GrabRustleB4" })
-- set C (A, 2026-11-29, user: "un cash sound molto piu simile a quello di prima ... piu profondo/asmr"): close-mic Pro
-- Sound Effects paper takes (GrabRustleC1-6, GrabClinkC1-2), warmer than A and B (measured spectral centroid), a touch
-- deeper (template attribute BaseSpeed 0.94). The default.
local rustleSetC = loadSounds({ "GrabRustleC1", "GrabRustleC2", "GrabRustleC3", "GrabRustleC4", "GrabRustleC5", "GrabRustleC6" })
local rustleVoicesC = voicesFor(rustleSetC, 3)
-- the landing (user: the coin clink "sembra un po maracas"): a soft paper / cloth pat per banknote (GrabClinkC1-3), same
-- ladder, lower (BaseSpeed 0.85)
local tinkVoicesC = clinkVoices(loadSounds({ "GrabClinkC1", "GrabClinkC2", "GrabClinkC3" }), 6)
-- (the warm coin note GrabRiseC that climbed with the take is replaced by the pop ladder below: A, 2026-12-11; the gold
-- bar's "Classic" sound still uses it)
local riseSource = soundsFolder:FindFirstChild("GrabRiseC")
-- (Agent A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments; user: "togli il suono attuale e aggiungi una sorta di pop
-- soddisfacente che incrementa sempre fino a un certo punto dove cambia solo leggermente il pitch a random", the sound when
-- a banknote reaches the end of its flight) every collected banknote pops (GrabPop1-3: Pro Sound Effects mouth pops,
-- trimmed with PlaybackRegion, BaseSpeed 0.84, taken in turn). Each pop is POP_STEP semitones above the one before, up to
-- POP_CAP; from there it only moves a little at random (+-POP_TOP_JITTER). POP_RESET s without a collected
-- banknote starts the ladder again at the bottom, on a new random root (Feedback.pitch, the house 0.92-1.08). It replaces the paper
-- pat (GrabClinkC) and the rising coin note at the landing; the snap at the grab, gold, diamonds, the cascade and the
-- milestones stay. Bursts keep the old queue (TINK_GAP apart, skipped past TINK_LAG), so the ladder climbs at most 20
-- steps a second.
-- (user 2026-12-11, first listen: "the pitch is too high when a lot of banknotes are grabbed") was 1 / 12 (an octave):
-- now half a semitone a pop up to +6, so a big take still climbs for 12 pops but tops out half an octave up
local POP_STEP = 0.5
local POP_CAP = 6
local POP_JITTER = 0.15 -- semitones, below the cap (barely there)
local POP_TOP_JITTER = 0.5 -- semitones, at the cap (about +-3%)
local POP_RESET = 1.4
local popVoices = clinkVoices(loadSounds({ "GrabPop1", "GrabPop2", "GrabPop3" }), 9)
local currentSet = "C"
local rustleVoicesA = voicesFor(rustleSetA, 3)
local rustleVoicesB = voicesFor(rustleSetB, 3)
local tinkVoicesA = clinkVoices(loadSounds({ "GrabClink" }), 6)
local tinkVoicesB = clinkVoices(loadSounds({ "GrabClinkB1", "GrabClinkB2" }), 6)
local goldVoicesB: { Sound } = voicesFor(loadSounds({ "GoldChimeB" }), 2)[1] or {}
local diamondVoicesB: { Sound } = voicesFor(loadSounds({ "DiamondChimeB" }), 3)[1] or {}
local rustles: { Sound } = rustleSetB
local rustleVoices: { { Sound } } = rustleVoicesB
local tinkVoices: { Sound } = tinkVoicesB
local useSetB = true
local function grabSet(): string
	local v = ReplicatedStorage:GetAttribute("GrabSoundSet")
	return if v == "A" or v == "B" then v else "C"
end
local function applyGrabSet()
	local set = grabSet()
	if set == "C" and #rustleSetC == 0 then
		set = "B"
	end
	currentSet = set
	useSetB = set ~= "A" and #rustleSetB > 0 -- (B and C share the medallion chimes for gold and diamonds)
	if set == "C" then
		rustles, rustleVoices = rustleSetC, rustleVoicesC
		tinkVoices = if #tinkVoicesC > 0 then tinkVoicesC else tinkVoicesB
	elseif useSetB then
		rustles, rustleVoices = rustleSetB, rustleVoicesB
		tinkVoices = if #tinkVoicesB > 0 then tinkVoicesB else tinkVoicesA
	else
		rustles, rustleVoices, tinkVoices = rustleSetA, rustleVoicesA, tinkVoicesA
	end
end
applyGrabSet()
ReplicatedStorage:GetAttributeChangedSignal("GrabSoundSet"):Connect(applyGrabSet)
if RunService:IsStudio() then
	task.spawn(function()
		local gui = Instance.new("ScreenGui")
		gui.Name = "WH_GrabSoundAB"
		-- (A, 2026-11-29, user: "applica i suoni correnti e nascondi l ui per quando riservira") hidden unless the
		-- ReplicatedStorage attribute DevSoundLab is true (set it in Studio to bring the button and the Sound Lab back)
		local function showLab()
			gui.Enabled = ReplicatedStorage:GetAttribute("DevSoundLab") == true
		end
		showLab()
		ReplicatedStorage:GetAttributeChangedSignal("DevSoundLab"):Connect(showLab)
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 50
		local button = Instance.new("TextButton")
		button.AnchorPoint = Vector2.new(1, 1)
		button.Position = UDim2.new(1, -8, 1, -8)
		button.Size = UDim2.fromOffset(230, 26)
		button.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
		button.BackgroundTransparency = 0.15
		button.TextColor3 = Color3.new(1, 1, 1)
		button.Font = Enum.Font.GothamBold
		button.TextSize = 13
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = button
		local NAMES = { A = "CASH SOUND: A (old)", B = "CASH SOUND: B (licensed)", C = "CASH SOUND: C (deep, licensed)" }
		local NEXT = { A = "B", B = "C", C = "A" }
		local function label()
			button.Text = NAMES[grabSet()]
		end
		label()
		ReplicatedStorage:GetAttributeChangedSignal("GrabSoundSet"):Connect(label)
		button.Activated:Connect(function()
			ReplicatedStorage:SetAttribute("GrabSoundSet", NEXT[grabSet()])
		end)
		button.Parent = gui
		gui.Parent = player:WaitForChild("PlayerGui")
	end)
end
local cascadeSource = soundsFolder:FindFirstChild("CoinCascade")
local cascadeVoices: { Sound } = if cascadeSource and hasId(cascadeSource) then makeVoices(cascadeSource :: Sound, 2) else {}
local cascadeCursor = 0
local function playCascade()
	if #cascadeVoices == 0 then
		return
	end
	cascadeCursor += 1
	local voice = cascadeVoices[cascadeCursor % #cascadeVoices + 1]
	voice.PlaybackSpeed = Feedback.pitch()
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
	voice.PlaybackSpeed = ((rustles[index] :: Sound):GetAttribute("BaseSpeed") or 1) * (1 + math.min(step - 1, RUSTLE_MAX) * 0.05) * Feedback.pitch()
	voice.Volume = (rustles[index] :: Sound).Volume * (0.9 + math.random() * 0.2) * (if step > 1 then 0.9 else 1) * (volumeScale or 1) * CASH_SOUND_GAIN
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

type SnapEntry = { At: number, Until: number, Step: number, Volume: number? }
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
		playRustle(first.Step, first.Volume or RIFFLE_VOLUME)
	end
end

-- Pickups that follow the tool's motion (user 2026-11-17: the rhythm of the cash must be constant and tied to the tool's
-- movement): one snap for each banknote at the moment it leaves the pile. `delays` are seconds from now, in launch order
-- (predictPickup's rhythm). A handful keeps the Hand's full snaps; a bigger batch is a riffle.
local function playSnapsAt(delays: { number }, firstStep: number?)
	local base = firstStep or 1
	local now = os.clock()
	local volume = if #delays <= RUSTLE_MAX then 1 else RIFFLE_VOLUME
	for i, d in delays do
		local entry: SnapEntry = { At = now + d, Until = now + d + 0.3, Step = base + i - 1, Volume = volume }
		local k = #snapQueue
		while k > 0 and snapQueue[k].At > entry.At do
			k -= 1
		end
		table.insert(snapQueue, k + 1, entry)
	end
	drainSnaps()
end

-- Streams (user 2026-11-17: a vacuum takes cash continuously, so its cash sound is one smooth flow, not a snap per
-- item). While the stream is taking items, soft snaps play at a steady pace that follows the tool's items per second;
-- they never choke each other, the flow fades in, bridges the stream's ticks (FLOW_HOLD) and fades out when the
-- stream stops taking. The fade-out is only the last FLOW_FADE seconds of the hold, so the volume stays level between
-- two items of the slowest stream (measured in Play: the Bill Vacuum takes one about every 0.22 s).
local FLOW_HOLD = 0.45
local FLOW_FADE = 0.15
local FLOW_VOLUME = 0.45
local flowUntil = 0
local flowNext = 0
local flowGap = 0.08
local flowStart = 0
local flowRate = 6
local function flowFeed(rate: number)
	flowRate = rate
	local now = os.clock()
	if now > flowUntil then
		flowStart = now
		flowNext = now
	end
	flowUntil = now + FLOW_HOLD
	flowGap = math.clamp(0.55 / math.max(rate, 0.1), 0.05, 0.1) -- 10 snaps a second (Bill Vacuum) to 20 (maxed Industrial)
end
local function drainFlow()
	local now = os.clock()
	if now >= flowUntil or now < flowNext then
		return
	end
	flowNext = math.max(flowNext + flowGap, now - flowGap) -- a steady pace, and no burst after a slow frame
	local fadeIn = math.clamp((now - flowStart) / 0.15, 0.4, 1)
	local fadeOut = math.clamp((flowUntil - now) / FLOW_FADE, 0, 1)
	playRustle(3, FLOW_VOLUME * fadeIn * fadeOut) -- (step 3: no choke, a steady pitch)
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
local tinkKey = 1
local popStep = 0 -- pops played in this ladder
local popKey = 1 -- this ladder's root
local popLanded = -math.huge -- the last collected banknote (POP_RESET)
local function soundTink(step: number)
	-- (A, 2026-12-11, review) paced on a running clock, not the frame's: each pop books the next slot TINK_GAP later
	-- (with at most half a gap of credit after a pause), so a burst keeps about 20 pops a second at 30 fps as at 60 (on the
	-- frame clock 30 fps rounded the gap up to 2 frames: 15 a second)
	lastTink = math.max(lastTink + TINK_GAP, os.clock() - TINK_GAP * 0.5)
	if #popVoices > 0 then
		popStep += 1
		local semitones = math.min((popStep - 1) * POP_STEP, POP_CAP)
		semitones += (math.random() * 2 - 1) * (if semitones >= POP_CAP then POP_TOP_JITTER else POP_JITTER)
		tinkCursor += 1
		local voice = popVoices[tinkCursor % #popVoices + 1]
		voice.PlaybackSpeed = 2 ^ (semitones / 12) * popKey * ((voice:GetAttribute("BaseSpeed") :: number?) or 1)
		voice.TimePosition = if voice.PlaybackRegionsEnabled then voice.PlaybackRegion.Min else 0
		voice:Play()
		return
	end
	-- (without the pop templates: the old pat ladder)
	if step <= 1 then
		tinkKey = Feedback.pitch()
	end
	local semitones = if step <= #LADDER then LADDER[step] else TOP_NOTES[math.random(1, #TOP_NOTES)]
	tinkCursor += 1
	local voice = tinkVoices[tinkCursor % #tinkVoices + 1]
	voice.PlaybackSpeed = 2 ^ (semitones / 12) * tinkKey * ((voice:GetAttribute("BaseSpeed") :: number?) or 1)
	voice.TimePosition = if voice.PlaybackRegionsEnabled then voice.PlaybackRegion.Min else 0
	voice:Play()
end
local function playTink(step: number)
	local now = os.clock()
	if now - popLanded > POP_RESET then
		popStep = 0
		popKey = Feedback.pitch() -- (A, 2026-12-11, review) the house random pitch on the ladder's root, so single pickups vary
	end
	popLanded = now
	if #tinkVoices == 0 and #popVoices == 0 then
		return
	end
	if #tinkQueue == 0 and os.clock() - lastTink >= TINK_GAP then
		soundTink(step)
	else
		table.insert(tinkQueue, { At = os.clock(), Step = step })
	end
end
-- the clinks of a burst, one after another (checked every frame; soundTink's running clock keeps them TINK_GAP apart on
-- average at any frame rate)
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
local function playGoldA()
	if #tinkVoices > 0 then
		tinkCursor += 1
		local voice = tinkVoices[tinkCursor % #tinkVoices + 1]
		voice.PlaybackSpeed = 0.72 * Feedback.pitch()
		voice.TimePosition = 0
		voice:Play()
	end
	playCascade()
end

-- Diamond: a bright two-note sparkle (clink an octave-ish up, then higher) plus the coin cascade.
local function playDiamondA()
	if #tinkVoices > 0 then
		local key = Feedback.pitch()
		for step, speed in { 1.5 * key, 2.0 * key } do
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

-- set B: rare items ring a medallion chime (gold low, diamond a rising pair), plus the coin cascade
local chimeCursor = 0
local function playChime(list: { Sound }, speed: number)
	chimeCursor += 1
	local voice = list[chimeCursor % #list + 1]
	voice.PlaybackSpeed = speed
	voice.TimePosition = voice.PlaybackRegion.Min
	voice:Play()
end
-- (A, 2026-11-29, user: "puoi cambiare il suono di quando si prende l oro? ... se non mi piace tieni quello vecchio
-- originale (se si puo)") the gold bar in sets B / C is selectable while the user listens: ReplicatedStorage attribute
-- GoldSound = "Classic" (the default, chosen by the user: the original recipe, a coin pitched down to 0.72, with a
-- licensed coin: GrabRiseC), "New1" (Metal Box Set Down 5, a deep clunk), "New2" (a low can bong), "New3" (Metal Box Set
-- Down 4) or "Chime"
-- (the medallion of the first pass). The cascade plays with every one.
local goldVoicesC: { [string]: { Sound } } = {}
for i = 1, 3 do
	local t = soundsFolder:FindFirstChild("GoldC" .. i)
	if t and hasId(t) then
		goldVoicesC["New" .. i] = makeVoices(t :: Sound, 2)
	end
end
local classicGold: { Sound } = if riseSource and hasId(riseSource) then makeVoices(riseSource :: Sound, 2) else {}
local function playGold()
	if not useSetB then
		playGoldA()
		return
	end
	local choice = ReplicatedStorage:GetAttribute("GoldSound")
	if typeof(choice) ~= "string" then
		choice = "Classic" -- (user 2026-11-29 chose "Classic (originale)")
	end
	if choice == "Classic" and #classicGold > 0 then
		chimeCursor += 1
		local voice = classicGold[chimeCursor % #classicGold + 1]
		voice.Volume = (riseSource :: Sound).Volume * CASH_SOUND_GAIN
		voice.PlaybackSpeed = 0.72 * Feedback.pitch()
		voice.TimePosition = voice.PlaybackRegion.Min
		voice:Play()
	elseif goldVoicesC[choice] then
		playChime(goldVoicesC[choice], Feedback.pitch())
	elseif #goldVoicesB > 0 then
		playChime(goldVoicesB, 0.9 * Feedback.pitch())
	else
		playGoldA()
		return
	end
	playCascade()
end
local function playDiamond()
	if not useSetB or #diamondVoicesB == 0 then
		playDiamondA()
		return
	end
	local key = Feedback.pitch()
	playChime(diamondVoicesB, 1.12 * key)
	task.delay(0.08, playChime, diamondVoicesB, 1.5 * key)
	playCascade()
end

local function playRemoteRustle(root: BasePart)
	if #rustles == 0 then
		return
	end
	local sound = (rustles[math.random(1, #rustles)] :: Sound):Clone()
	sound.Volume *= 0.6 * CASH_SOUND_GAIN
	sound.PlaybackSpeed = (sound:GetAttribute("BaseSpeed") or 1) * Feedback.pitch()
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
		-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "lag pesante durante l'animazione di quando si prendono soldi ... specialmente verso gli ultimi tool") one punch per 0.07 s: a big take landed
		-- hundreds of items a second and made a new tween for each
		local now = os.clock()
		if now - ((scale:GetAttribute("PunchAt") :: number?) or 0) < 0.07 then
			return
		end
		scale:SetAttribute("PunchAt", now)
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
	comboGroup.GroupTransparency = 0
	-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "lag pesante durante l'animazione di quando si prendono soldi ... specialmente verso gli ultimi tool") the "+N" is drawn at most every 0.05 s (a
	-- diamond or a gold bar at once): the count is the same, only the redraws and tweens of a big take are fewer
	local now = os.clock()
	local rare = isDiamond or isGold
	if not rare and now - ((comboLabel:GetAttribute("FxAt") :: number?) or 0) < 0.05 then
		if not comboLabel:GetAttribute("FxPending") then
			comboLabel:SetAttribute("FxPending", true)
			task.delay(0.05, function()
				comboLabel:SetAttribute("FxPending", nil)
				if sessionActive and not merging then
					comboLabel:SetAttribute("FxAt", os.clock())
					comboLabel.Text = "+" .. formatNumber(comboMoney)
					if comboDrop then
						comboDrop.Text = comboLabel.Text
					end
				end
			end)
		end
		return
	end
	comboLabel:SetAttribute("FxAt", now)
	comboLabel.Text = "+" .. formatNumber(comboMoney)
	if comboDrop then
		comboDrop.Text = comboLabel.Text
	end
	local isPack = (ITEM_SPOTS[kind] or 1) > 1
	comboScale.Scale = (if isDiamond then 1.45 elseif isGold then 1.3 elseif isPack then 1.24 else 1.12) + math.min(combo, 20) * 0.005
	TweenService:Create(comboScale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end
-- items confirmed after they landed (slow answer) join the "+N" one by one, a beat apart, not in a lump
local COUNT_DRIP = 0.06
local countQueue: { string } = {}
local lastDrip = 0

-- an own item lands in the view: sound and panel punch at once; it counts in the "+N" only once the server has
-- confirmed it (user 2026-11-12: the "+N" must never go back down), usually already the case when it lands
-- (A, 2026-11-29 sound pass) a slot ding at combo milestones, higher each tier; the every-10th cascade at most every
-- CASCADE_COOLDOWN s, so a big tool pulse gives one cascade, not a pile (a pop still plays for every banknote)
local MILESTONES: { [number]: number } = { [25] = 1.0, [50] = 1.12, [100] = 1.26, [200] = 1.41, [500] = 1.59 }
local CASCADE_COOLDOWN = 0.4
local lastCascadeAt = 0
local lastRareTag = { Diamond = 0, Gold = 0 }
-- (A, 2026-12-22, record A-2026-12-22-gameplay-feel-build) weight, build-up and touch that grow with the take
local GrabFeel = require(script:WaitForChild("GrabFeel")) :: any
local function onArrival(kind: string, confirmed: boolean)
	local now = os.clock()
	holdBag()
	GrabFeel.landed(kind)
	lastArrival = now
	combo += 1
	-- rare items are named at the crosshair (Agent A, 2026-11-22: a diamond read as "+1"): diamonds always, gold bars
	-- with the Hand (a tool's pulse brings many), at most once a second each
	local equippedTool = player:GetAttribute("Tool")
	local hand = typeof(equippedTool) ~= "string" or equippedTool == LoopConfig.Upgrades.DefaultTool
	if kind == "Diamond" and now - lastRareTag.Diamond > 1 then
		lastRareTag.Diamond = now
		Feedback.tag("DIAMOND!", Feedback.Colors.Gem)
	elseif kind == "Gold" and hand and now - lastRareTag.Gold > 1 then
		lastRareTag.Gold = now
		Feedback.tag("GOLD BAR!", Feedback.Colors.Gold)
	end
	if kind == "Diamond" then
		playDiamond()
	elseif kind == "Gold" then
		playGold()
	else
		playTink(combo) -- (A, 2026-12-11) the collect pop ladder
		if MILESTONES[combo] then
			Feedback.play("Milestone", { speed = MILESTONES[combo] })
		end
		if combo % CASCADE_EVERY == 0 and now - lastCascadeAt > CASCADE_COOLDOWN then
			lastCascadeAt = now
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
	drainFlow()
	drainTinks()
	if #countQueue > 0 and os.clock() - lastDrip >= COUNT_DRIP then
		lastDrip = os.clock()
		addCombo(table.remove(countQueue, 1) :: string)
	end
	-- (A, 2026-12-03, record A-2026-12-03-eight-item-list; user: "when the bag gets full it skips the wait and it plays
	-- instantly the animation of adding it up") a full bag takes nothing more: once every predicted item is settled and
	-- has landed, the items still waiting to drip into the "+N" join it at once and it merges now, without SESSION_IDLE
	if sessionActive and not merging and next(predicted) == nil and ownFlying <= 0 then
		local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
		if typeof(space) == "number" and typeof(cap) == "number" and cap > 0 and space >= cap
			and player:GetAttribute("BagUnlimited") ~= true then -- (A, 2026-12-11) the MAX TOOL's bag has no limit
			while #countQueue > 0 do
				addCombo(table.remove(countQueue, 1) :: string)
			end
			sessionActive = false
			if comboMoney > 0 then
				mergeSession()
			else
				statsStageRef:SetAttribute("HoldBag", false)
			end
			return
		end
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
-- (Agent A, 2026-11-25) in the camera: client-only, not simulated, and a parked part (PARK) is never cleaned up as fallen
fxFolder.Parent = camera
-- a pooled part waits here, hidden, still parented: putting dozens of parts into the world and out again in one frame
-- (a big take) cost a frame hitch
local PARK = CFrame.new(0, -10000, 0)
local pools: { [string]: { BasePart } } = {}
for kind in Economy.Kinds do
	pools[kind] = {}
end
local flyers: { Flyer } = {}
-- (Agent A, 2026-11-27, blind review round E: green notes over the green pile were hard to see) a short white-gold
-- streak on a fifth of the own to-player flyers, made once per pooled part, switched on after its first frames
local function cashTrail(p: BasePart): Trail
	local found = p:FindFirstChild("CashTrail")
	if found and found:IsA("Trail") then
		return found
	end
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.12, 0)
	a0.Parent = p
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.12, 0)
	a1.Parent = p
	local trail = Instance.new("Trail")
	trail.Name = "CashTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.1
	trail.LightEmission = 0.6
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 255, 235), Color3.fromRGB(255, 215, 60))
	trail.Transparency = NumberSequence.new(0.45, 1)
	trail.Enabled = false
	trail.Parent = p
	return trail
end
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
	local trail = part:FindFirstChild("CashTrail")
	if trail and trail:IsA("Trail") and trail.Enabled then
		trail.Enabled = false
		trail:Clear()
	end
	part.Transparency = 1
	part.CFrame = PARK
	table.insert(pools[kind], part)
end
-- the pool is filled a few parts at a time once the game runs, so the first big take does not clone a hundred models in
-- one frame (kinds with the item counts a maxed tool's take can reach at once)
task.spawn(function()
	task.wait(8)
	local want: { [string]: number } = { Cash = 80, Pack5 = 90, Pack25 = 90, Pack100 = 60, Gold = 12, Diamond = 12 }
	for kind, n in want do
		if pools[kind] then
			for _ = 1, n do
				local clone = templateFor(kind):Clone()
				clone.Name = "FlyingBundle"
				clone.Anchored = true
				clone.CanCollide = false
				clone.CanQuery = false
				clone.CanTouch = false
				clone.CastShadow = false
				clone.Transparency = 1
				clone.CFrame = PARK
				clone.Parent = fxFolder
				table.insert(pools[kind], clone)
				RunService.Heartbeat:Wait()
			end
		end
	end
end)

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
	if part.Parent ~= fxFolder then
		part.Parent = fxFolder -- (a new clone; pooled parts stay parented)
	end
	local V = FLIGHT_VARY
	local side = flightRng:NextNumber(0, math.pi * 2)
	-- (Agent A, 2026-11-26, user: "dalla mano la puoi togliere l'animazione della banconota che hai aggiunto, andava bene
	-- com'era") the Hand's own flights keep the fixed blueprint; the tools keep the variation
	local tool = player:GetAttribute("Tool")
	local fixed = own and (tool == nil or tool == "Hand")
	local toPlayer = own and not pullsCash(tool)
	local intoTool = own and not fixed and not toPlayer -- (all-tools review) the pull-in tools' own notes take the same styled flight, into the tool
	local tdef = if typeof(tool) == "string" then ToolConfig.ById[tool] else nil
	local stream = tdef ~= nil and tdef.Mode == "Stream"
	local style = flightRng:NextNumber() -- (to the player) under 0.4 a high toss, under 0.78 a side sweep, else a low scoop
	local side = 1
	if toPlayer or intoTool then
		local rel = camera.CFrame:PointToObjectSpace(start.Position)
		if math.abs(rel.X) > 0.08 * math.abs(rel.Z) then
			side = if rel.X < 0 then -1 else 1 -- an item off the centre leaves on its own side
		else
			toPlayerSide = -toPlayerSide -- near the centre: every other one to the other side
			side = toPlayerSide
		end
	end
	local flyer: Flyer = {
		Part = part,
		Start = start,
		Elapsed = 0,
		Delay = delay + (if (toPlayer or intoTool) and not fixed then 0.3 * flightRng:NextNumber() ^ 1.4 * math.max(0.25, 1 - delay / 0.6) else 0), -- (all-tools review: less ripple when the tool already spreads its launches) -- (to the player: a ripple, front-loaded with a tail) -- (A, 2026-12-11: ripple 0.45 -> 0.3 s, the notes leave sooner)
		SpinAxis = Vector3.new(math.random() - 0.5, 1, math.random() - 0.5).Unit,
		Lift = if fixed then 3.2 else 3.2 * flightRng:NextNumber(V.Lift[1], V.Lift[2]),
		Time = (if fixed then FLY_TIME else FLY_TIME * flightRng:NextNumber(V.Time[1], V.Time[2])) * (if (toPlayer or intoTool) and not fixed then TO_PLAYER_TIME * math.clamp((start.Position - camera.CFrame.Position).Magnitude / 8, 1, 1.35) elseif toPlayer then TO_PLAYER_TIME else 1), -- (all-tools review) a far note flies longer, so it never streaks
		Turns = if fixed then 2.2 else 2.2 * flightRng:NextNumber(V.Turns[1], V.Turns[2]) * (if flightRng:NextNumber() < 0.5 then -1 else 1),
		Bow = if fixed then Vector3.zero else Vector3.new(math.cos(side), 0, math.sin(side)) * flightRng:NextNumber(0, V.Bow),
		Pop = if fixed then 0.15 else 0.15 * flightRng:NextNumber(V.Pop[1], V.Pop[2]),
		ToPlayer = toPlayer,
		Fixed = fixed, -- (the Hand keeps its own flight and size: user)
		IntoTool = intoTool,
		ToolId = if typeof(tool) == "string" then tool else nil,
		Stream = stream,
		Side = side,
		ExitX = if fixed then 0 else flightRng:NextNumber(-0.8, 0.8), -- (adjustments, user 2026-11-27: they reach the chest spread out, not in one line) -- one stream into the chest
		-- (2026-11-27) its own way out: mostly towards its side, anywhere from a little down to up; the Hand keeps one
		-- fixed path (user: the Hand's flight as it was, no variation)
		FanA = (if side < 0 then math.pi else 0) + (if fixed then 0 elseif style < 0.45 then flightRng:NextNumber(-1.3, 1.3) elseif style < 0.78 then flightRng:NextNumber(-0.35, 0.35) else flightRng:NextNumber(-1, 1)),
		FanR = if fixed then 1.6 elseif style < 0.45 then flightRng:NextNumber(2.2, 3.6) elseif style < 0.78 then flightRng:NextNumber(2.4, 3.4) else flightRng:NextNumber(1, 2),
		FanUp = if fixed then 0.3 elseif style < 0.45 then flightRng:NextNumber(0.25, 0.6) elseif style < 0.78 then flightRng:NextNumber(-0.3, 0.1) else flightRng:NextNumber(-0.4, -0.1),
		LiftK = if fixed then 0.6 elseif style < 0.45 then 0.8 elseif style < 0.78 then flightRng:NextNumber(0.5, 0.8) else 0.3,
		Sweep = (if fixed then 0.3 else flightRng:NextNumber(0.15, 0.5)) * side,
		Loop = if fixed or flightRng:NextNumber() > 0.22 then 0 else flightRng:NextNumber(0.08, 0.16),
		Bend = if fixed then 0.3 elseif style < 0.45 then flightRng:NextNumber(0.1, 0.3) else flightRng:NextNumber(0.5, 0.85),
		Trail = (toPlayer or intoTool) and not fixed and flightRng:NextNumber() < 0.35, -- (round G: 35%)
		Spin = if fixed then 0 else flightRng:NextNumber(0.5, 1.3) * (if flightRng:NextNumber() < 0.5 then -1 else 1),
		Phase = flightRng:NextNumber(0, math.pi * 2),
		FlutterF = if fixed then 0 else flightRng:NextNumber(1.4, 3.2),
		FlutterA = if fixed then 0 else flightRng:NextNumber(0.03, 0.09),
		Follow = if fixed then 60 else flightRng:NextNumber(13, 18), -- (round G: x1.4 with the faster flight)
		Own = own,
		Target = target,
		Kind = kind,
		CountKind = kind,
		Live = true,
		Confirmed = confirmed ~= false, -- server flyers are confirmed; predicted ones wait for the answer
		Counted = false,
	}
	if (toPlayer or intoTool) and not fixed and not stream and tool ~= "BillRake" and tool ~= "BandMagnet" then
		-- (adjustments, user 2026-11-27) one flow: the "two ways" (out to the left and right, then together) stays only on the
		-- rake and the magnet; here every note rises the same way, a little to either side, and comes down in one stream
		flyer.FanA = math.pi / 2 + flightRng:NextNumber(-0.6, 0.6)
		flyer.FanUp = flightRng:NextNumber(0.45, 0.8)
		flyer.LiftK = flightRng:NextNumber(0.7, 0.9)
		local brel = camera.CFrame:PointToObjectSpace(start.Position); flyer.Bend = if toPlayer then math.clamp(-brel.Z, 2, 14) * (if tool == "DominoChip" or tool == "JackpotGauntlet" then flightRng:NextNumber(0.17, 0.27) else flightRng:NextNumber(0.1, 0.17)) * (1 - 0.7 * math.clamp(math.abs(brel.X) / (math.max(-brel.Z, 0.5) * 1.16), 0, 1)) else flightRng:NextNumber(0.1, 0.3) -- (round O) to the chest: a mid-air bow on its own side that grows with depth, so it shows on screen; smaller near the screen edges, so they never hook outward
		flyer.Sweep = flightRng:NextNumber(-0.15, 0.15)
		if tool == "LuckyDie" then
			-- (trial) the notes burst up from where the die lands, like a fountain, then fall into the chest
			flyer.FanA = math.pi / 2 + flightRng:NextNumber(-0.5, 0.5)
			flyer.FanUp = flightRng:NextNumber(0.8, 1.15)
			flyer.FanR = flightRng:NextNumber(1.6, 2.6)
			flyer.LiftK = 1
		end
		if intoTool then
			-- (trial) into the tool: a note that starts above the arc's ceiling (far up the pile) does not rise first; it comes
			-- down into the tool, so it never slides flat along the ceiling
			local ti = player:GetAttribute("WH_ToolIntake")
			local sc = camera.CFrame:PointToObjectSpace(start.Position)
			if typeof(ti) == "Vector3" and ti.Z < -0.1 and sc.Z < -0.1 and sc.Y / -sc.Z > ti.Y / -ti.Z + 0.15 then
				flyer.FanUp = 0
				flyer.LiftK = 0.1
			end
		end
	end
	if (toPlayer or intoTool) and not fixed then
		-- (round G) a note that starts close to the camera keeps its arc small, so it never sweeps across the view
		if toPlayer then
			flyer.EndBow = (flyer.Side or 1) * (if tool == "BillRake" then flightRng:NextNumber(0.5, 1.0) else flightRng:NextNumber(1.2, 2.0)) -- (round O: 1.2-2.0, the rake keeps its passed 0.5-1.0) -- (round N) the last third bends in from the note's own side, never a straight drop
		elseif intoTool then
			local ti = player:GetAttribute("WH_ToolIntake")
			local sc2 = camera.CFrame:PointToObjectSpace(start.Position)
			if typeof(ti) == "Vector3" and ti.Z < -0.1 and sc2.Z < -0.1 and sc2.Y / -sc2.Z > ti.Y / -ti.Z + 0.15 then
				-- (round N) a note above the tool's ceiling comes down to the tool, never along the ceiling
				flyer.FanUp = math.min(flyer.FanUp or 0, 0)
				flyer.LiftK = 0.1
				flyer.HighStart = true
			end
		end
		-- (per-tool motion, user 2026-11-27) the money moves like the tool that takes it
		if tool == "BillRake" then
			-- dragged low along the strip towards you, then into the chest
			flyer.LiftK = flightRng:NextNumber(0.1, 0.25)
			flyer.FanUp = flightRng:NextNumber(-0.25, 0.05)
			flyer.FanR = (flyer.FanR or 2) * 0.8
			flyer.Drag = true; flyer.Delay = delay; flyer.ExpK = 1.0 -- (user 2026-11-27: "più reattivi sul movimento del rake") it leaves exactly as the tines pass it (no extra ripple) and moves at once, near-linear, with the drag
		elseif tool == "DominoChip" then
			-- a short domino hop as the chain reaches it, in the chain's own waves (no extra ripple)
			flyer.LiftK = flightRng:NextNumber(0.3, 0.45)
			flyer.FanUp = flightRng:NextNumber(0.15, 0.35)
			flyer.FanR = flightRng:NextNumber(1.6, 2.8) -- (round O) a wider hop fan
			flyer.Delay = delay
		elseif tool == "JackpotGauntlet" then
			-- gathered into the fist (above the grab's centre), then thrown to the chest
			local gc = camera:GetAttribute("WH_GrabCentre")
			if typeof(gc) == "Vector3" then
				flyer.Gather = gc + Vector3.new(flightRng:NextNumber(-0.4, 0.4), flightRng:NextNumber(0.5, 0.8), flightRng:NextNumber(-0.4, 0.4))
			end
		elseif tool == "BandMagnet" then
			-- a magnetic snap: almost still, then sucked in hard
			flyer.ExpK = 4.2
			flyer.Direct = true; flyer.FanR = (flyer.FanR or 2) * 0.6 -- (round O) UpBow: an arc up and over into the magnet, not a flat rail
		end
		local dist = (start.Position - camera.CFrame.Position).Magnitude
		local k = math.clamp((dist - 2.5) / 3.5, 0.35, 1) * (if stream then 0.5 else 1)
		flyer.FanR = (flyer.FanR or 0) * k
		flyer.FanUp = (flyer.FanUp or 0) * k
		flyer.LiftK = (flyer.LiftK or 0) * k
		local sp, onScreen = camera:WorldToViewportPoint(start.Position)
		if not onScreen or sp.Z < 0.5 then
			-- (all-tools review) an item beside, below or behind the view curves in with a wide bow, never a straight streak
			flyer.Bend = flightRng:NextNumber(1.2, 1.8) -- (all-tools review, round K) a wider bow and a lift, so it arcs in, never a flat streak
			flyer.FanUp = -flightRng:NextNumber(0.2, 0.4)
			flyer.LiftK = 0.2
			flyer.Time *= if tool == "BandMagnet" then 1 else 1.25
			flyer.OffStart = true
			flyer.Trail = false -- (round L: no streak from the edge)
			flyer.Near = true
		else
			flyer.Bend = (flyer.Bend or 0) * k
			flyer.Near = dist < 3.5
		end
	end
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

local movedParts: { BasePart } = {}
local movedCFrames: { CFrame } = {}
RunService.RenderStepped:Connect(function(dt)
	table.clear(movedParts)
	table.clear(movedCFrames)
	-- (A, 2026-11-28) own flyers in the air, for ToolController/MoneyRush: no extras while a big take is flying
	if player:GetAttribute("WH_OwnFlying") ~= ownFlying then
		player:SetAttribute("WH_OwnFlying", ownFlying)
	end
	local camCF = camera.CFrame
	local intake = player:GetAttribute("WH_ToolIntake") -- Agent B 2026-11-17: the equipped tool's intake, or nil
	local ownEnd = camCF * (if typeof(intake) == "Vector3" then CFrame.new(intake) else CFrame.new(0, -1.15, -1.8))
	local i = 1
	while i <= #flyers do
		local f = flyers[i]
		local done = false
		local step = if f.Rush then dt * RUSH else dt
		if f.Delay > 0 then
			f.Delay -= step
		else
			f.Elapsed += step
			local t = math.clamp(f.Elapsed / f.Time, 0, 1)
			local startPos = f.Start.Position
			local eased: number
			local pos: Vector3
			if f.ToPlayer or f.IntoTool then
				-- towards the player (2026-11-27, user: "piu casuale e creativa ... in piu direzioni ma non troppo"): every
				-- note takes its own way out (a fan direction, a small loop, a paper flutter), then all of it comes down
				-- into the chest. The note eases after that path (a lerp per frame, tighter near the end), so it moves softly.
				local right, up = camCF.RightVector, camCF.UpVector
				local fa = f.FanA or 0
				local fan = (right * math.cos(fa) + up * (f.FanUp or 0)) * (f.FanR or 1.6)
				local endPos = if f.ToPlayer then camCF * Vector3.new(f.ExitX or 0, TO_PLAYER_Y, TO_PLAYER_Z) else ownEnd.Position -- (all-tools review: or the tool's intake)
				if f.IntoTool then
					-- (all-tools review) an intake under the view's lower edge (the magnet): the notes end at the tool's visible top,
					-- screen y about 0.86, so they are seen going in
					local ec0 = camCF:PointToObjectSpace(endPos)
					if ec0.Z < -0.1 and ec0.Y < ec0.Z * 0.5 then
						endPos = camCF * Vector3.new(ec0.X, ec0.Z * 0.5, ec0.Z)
					end
				end
				-- a real arc out along its fan, far from the camera (round A), then down into the chest from above
				local c1 = if f.Direct then startPos:Lerp(endPos, 1 / 3) elseif f.Gather then f.Gather elseif f.Drag then startPos:Lerp(camCF.Position - Vector3.new(0, 4.3, 0), 0.5) + up * 0.3 + fan * 0.5 else startPos + Vector3.new(0, f.Lift * (f.LiftK or 0.8), 0) + fan + f.Bow * 0.3
				-- the apex stays under the top quarter of the view (round B: arcs crossed the HUD at the top)
				-- (all-tools review) a note that starts above the cap keeps its own start height, so it never snaps down at launch
				local sc0 = camCF:PointToObjectSpace(startPos)
				local capBase = if f.Near then 0.07 else 0.35 -- (all-tools review) a note from beside the camera stays under screen y 0.45
				if f.IntoTool then
					local ecc = camCF:PointToObjectSpace(endPos)
					capBase = if ecc.Z < -0.1 then math.min(ecc.Y / -ecc.Z + (if f.ToolId == "CashBucket" then 0.35 else 0.25), capBase) else capBase -- into the tool: no higher than its intake plus a margin
				end
				local capK = if sc0.Z < -0.1 then math.max(capBase, sc0.Y / -sc0.Z * (if f.Near then 1 - math.clamp(t / 0.3, 0, 1) else 1)) else capBase -- (a near note drops into the lower half within its first 30%)
				local c1c = camCF:PointToObjectSpace(c1)
				if not f.Direct and c1c.Z < 0 and c1c.Y > -c1c.Z * capK then
					c1 = camCF * Vector3.new(c1c.X, -c1c.Z * capK, c1c.Z)
				end
				-- it swoops into the chest from its side (one stream: the end itself stays at the centre)
				-- (user 2026-11-27) one continuous curve: the last control point lies back along the note's own way in (not right above
				-- the chest), so it keeps its overall heading into the chest, with no straight drop at the end
				-- (trial, user 2026-11-27) the bucket: the notes drop into its mouth from above
				local c2 = if f.Direct then startPos:Lerp(endPos, 2 / 3) elseif f.ToPlayer and not f.Fixed then endPos + (startPos - endPos) * 0.35 + up * 0.35 + right * ((f.Sweep or 0) * 0.3 + (f.EndBow or 0)) elseif f.ToPlayer then endPos + up * 1.15 + right * (f.Sweep or 0) * 0.5 elseif f.ToolId == "CashBucket" then endPos + up * (if f.HighStart then 0.5 else 1.1) + (startPos - endPos) * 0.05 + right * ((f.ExitX or 0) * 1.0) + camCF.LookVector * (math.sin(f.Phase or 0) * 0.4) else endPos + (startPos - endPos) * 0.3 + up * 0.35 + right * (f.Sweep or 0) * 0.3
				eased = launchEase(t, if f.Stream or f.Fixed then t ^ TO_PLAYER_EASE else (math.exp((f.ExpK or 2.8) * t) - 1) / (math.exp(f.ExpK or 2.8) - 1)) -- (adjustments, user 2026-11-27) exponential speed along the arc: slow at first, then faster and faster until it snaps in
				local u = 1 - eased
				local path = startPos * (u * u * u) + c1 * (3 * u * u * eased) + c2 * (3 * u * eased * eased) + endPos * (eased * eased * eased)
				-- the loop and the flutter swell and fade (a bell): never at the pile or the chest
				local bell = math.sin(math.pi * t)
				local la = (f.Phase or 0) + (f.Spin or 0) * t * math.pi * 2
				local loop = (right * math.cos(la) + up * math.sin(la)) * (f.Loop or 0) * bell
				local flutter = right * math.sin(t * (f.FlutterF or 0) * math.pi * 2) * (f.FlutterA or 0) * bell
				local target = if f.Direct then path else path + loop + flutter + (if f.OffStart then up * (-(f.Bend or 0) * bell) else right * ((f.Side or 1) * (f.Bend or 0) * (if f.Gather then math.sin(math.pi * math.clamp((t - 0.35) / 0.65, 0, 1)) else bell))) + up * ((f.UpBow or 0) * bell) -- (round L: from off screen the bow dips under the lower edge, so it comes in from below, never as a flat streak across the view) -- (round D: a mid-air bow)
				-- (round D: a few apexes passed the cap once the loop was added) the note itself stays under the top quarter
				do
					local ac = camCF:PointToObjectSpace(target)
					if not f.Direct and ac.Z < -0.1 and ac.Y > -ac.Z * capK then
						-- (adjustments) into the tool the cap is soft: the part above the line is squeezed to a quarter, so the top of the arc
						-- stays round instead of sliding flat along the line
						target = camCF * Vector3.new(ac.X, -ac.Z * capK + (if f.IntoTool then (ac.Y + ac.Z * capK) * 0.25 else 0), ac.Z)
					end
					if f.IntoTool and not f.Near and not f.Direct and ac.Z < -0.1 and ac.Y < ac.Z * 0.63 then
						target = camCF * Vector3.new(ac.X, ac.Z * 0.63, ac.Z) -- (all-tools review) into the tool: no dip under the lower edge and back
					end
				end
				-- (round C: the swoops showed as two columns, the rejected two streams) from t = 0.45 every note is drawn to the
				-- chest's screen x at its own depth, so the funnel closes on screen before the lower edge
				local kc = math.clamp((t - 0.4) / 0.48, 0, 1)
				kc = kc * kc * kc * (kc * (kc * 6 - 15) + 10) * (if f.Direct then 0 elseif f.ToPlayer and not f.Fixed then 0.35 elseif f.ToolId == "CashBucket" then 0.45 else 0.92) -- (round O: the bucket 45%, so its notes drop into the mouth from many angles, not down one column) (round D: a smootherstep, no kink; round G: from t = 0.4, up to 92%, closes the two-sheaf V)
				if kc > 0 then
					local tc = camCF:PointToObjectSpace(target)
					local ec = camCF:PointToObjectSpace(endPos)
					if tc.Z < -0.1 and ec.Z < -0.1 then
						local wantX = ec.X / ec.Z * tc.Z
						target = camCF * Vector3.new(tc.X + (wantX - tc.X) * kc, tc.Y, tc.Z)
					end
				end
				if f.Trail and not f.TrailOn and t > 0.06 then
					f.TrailOn = true
					local streak = cashTrail(f.Part)
					streak:Clear()
					streak.WidthScale = NumberSequence.new(if f.OffStart then 0.6 else 1) -- (round K: thinner streaks from off screen)
					streak.Enabled = true
				end
				local sn = math.clamp((t - 0.7) / 0.3, 0, 1)
				local follow = math.max(1 - math.exp(-(f.Follow or 60) * step), sn * sn * (3 - 2 * sn))
				pos = if f.Pos and (f.Stream or f.Fixed) then f.Pos:Lerp(target, follow) else target -- (adjustments) no smoothing: the note is exactly on its path (the vacuum and the Hand keep theirs)
				f.Pos = pos
				local pc = camCF:PointToObjectSpace(pos) -- (round G) near the screen centre the swell is damped
				f.Cw = if pc.Z < -0.1 then math.clamp((1.25 - math.max(math.abs(pc.X / -pc.Z) / 0.4, math.abs(pc.Y / -pc.Z + 0.07) / 0.35)) / 0.25, 0, 1) else 0 -- (all-tools review) 1 inside the central third of the view (x 0.33-0.67, y 0.3-0.8), fading out just beyond
			else
				local endPos: Vector3
				if f.Own then
					-- just under the centre of the view, slightly in front of the camera (with a tool: into its intake, B)
					endPos = ownEnd.Position
				else
					local target = f.Target
					endPos = if target and target.Parent then target.Position + Vector3.new(0, 1, 0) else startPos
				end
				-- pop up off the pile first, then get pulled in faster and faster (suction)
				local control = startPos + Vector3.new(0, f.Lift, 0) + f.Bow + (endPos - startPos) * 0.2
				eased = launchEase(t, t ^ 1.7) -- (A, 2026-12-11) it leaves the pile at once
				if f.Own then
					-- (all-tools review) into the tool: never higher than the intake plus a margin (or its own start, if that is
					-- higher), so the pull stays low in the view and never crosses its upper part
					local ec = camCF:PointToObjectSpace(endPos)
					local sc = camCF:PointToObjectSpace(startPos)
					local capK = math.max(if ec.Z < -0.1 then ec.Y / -ec.Z + 0.2 else 0.35, if sc.Z < -0.1 then sc.Y / -sc.Z else -1)
					local cc = camCF:PointToObjectSpace(control)
					if cc.Z < -0.1 and cc.Y > -cc.Z * capK then
						control = camCF * Vector3.new(cc.X, -cc.Z * capK, cc.Z)
					end
					pos = bezier(startPos, control, endPos, eased)
					local pc2 = camCF:PointToObjectSpace(pos)
					if pc2.Z < -0.1 and pc2.Y > -pc2.Z * capK then
						pos = camCF * Vector3.new(pc2.X, -pc2.Z * capK, pc2.Z)
					end
				else
					pos = bezier(startPos, control, endPos, eased)
				end
			end
			local pop = if t < 0.18 then 1 + f.Pop * math.sin(t / 0.18 * math.pi) else 1
			-- (towards the player: it swells in the air, then shrinks into the chest as it comes close)
			-- (rounds D-E: it swells in the air, early, as if coming at the camera, and ends at half size; within 4.5 studs of the
			-- camera up to 12% smaller)
			-- (adjustments, user 2026-11-27, twice: the notes got small too early) full size, with a swell, until 82% of the flight; then they
			-- shrink into the chest or the tool
			local shrink = if f.ToPlayer or f.IntoTool then (if f.Fixed then 1 + (0.5 - 0.2 * (f.Cw or 0)) * math.sin(math.pi * eased ^ 0.8) - 0.5 * eased else (1 + (0.5 - 0.2 * (f.Cw or 0)) * math.sin(math.pi * math.min(t / 0.7, 1))) * (1 - (if f.IntoTool then 0.5 else 0.4) * math.clamp((t - 0.82) / 0.18, 0, 1) ^ 2)) * (1 - 0.12 * math.clamp((4.5 - (pos - camCF.Position).Magnitude) / 1.2, 0, 1)) else 1 - 0.7 * eased
			local size = templateFor(f.Kind).Size * (pop * shrink)
			if (f.ToPlayer and not f.Fixed) or (f.Own and not f.ToPlayer) then -- (all-tools review: the pull-in tools too)
				-- (round G) never too big on screen: its diagonal at most ~23% of the view's height, ~13% when a big take fills the air
				local cap = math.min(0.32 - 0.13 * (f.Cw or 0), 0.32 - 0.14 * math.clamp((#flyers - 60) / 140, 0, 1)) * math.max(-camCF:PointToObjectSpace(pos).Z, 0.3) / math.max(size.Magnitude, 0.01) -- depth, not distance: the size on screen
				if cap < 1 then
					size *= cap
				end
			end
			f.Part.Size = size
			local spin = CFrame.fromAxisAngle(f.SpinAxis, t * math.pi * f.Turns)
			done = t >= 1
			if not done then
				table.insert(movedParts, f.Part)
				table.insert(movedCFrames, CFrame.new(pos) * f.Start.Rotation * spin)
				local shown = if t > 0.8 then (t - 0.8) / 0.2 * 0.7 else 0
				if f.Shown ~= shown then
					f.Shown = shown
					f.Part.Transparency = shown
				end
			end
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
	if #movedParts > 0 then
		workspace:BulkMoveTo(movedParts, movedCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)

-- delays (optional): seconds before each part's flyer leaves the pile (until then it rests in the item's place); flowRate
-- (optional): a stream's items per second, for the continuous cash-flow sound (both from predictPickup's rhythm)
predictGrab = function(parts: { BasePart }, requestId: number?, delays: { number }?, flowRate: number?)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local now = os.clock()
	if requestId then
		requests[requestId] = { T = now, Parts = parts }
	end
	local stagger = staggerFor(#parts)
	do -- (per-tool motion) the grab's centre, where the Gauntlet's fist gathers the money
		local sum, count = Vector3.zero, 0
		for _, part in parts do
			sum += part.Position
			count += 1
		end
		if count > 0 then
			camera:SetAttribute("WH_GrabCentre", sum / count)
		end
	end
	for index, part in parts do
		local kind = partKind(part)
		part.LocalTransparencyModifier = 1
		local delay = if delays and delays[index] then delays[index] else (index - 1) * stagger
		local flyer = spawnFlyer(part.CFrame, delay, true, if root and root:IsA("BasePart") then root else nil, kind, false)
		predicted[part] = { T = now, CF = part.CFrame, Kind = kind, Flyer = flyer }
	end
	if flowRate then
		flowFeed(flowRate) -- a stream: one smooth flow (user 2026-11-17)
	elseif delays then
		playSnapsAt(delays) -- a snap as each banknote leaves, at the tool's rhythm (user 2026-11-17)
	else
		playSnaps(#parts, stagger * (#parts - 1)) -- a snap per banknote (user 2026-11-13, every tool)
	end
end

-- Tools predict their pickups here too (Agent A, 2026-11-13, user: the money must fly at the click with every tool).
-- Agent B's ToolController passes the tool's shape, best first (Shared.Tools.ToolShapes). At most maxCount of those
-- items that are still on the pile and fit in the bag (minus the items already flying unanswered) are hidden and fly
-- now. withRequest (a pulse) gives them a request id that the server echoes in GrabFx, which settles them as for the
-- Hand; without one (a stream) the server's GrabFx is matched by position. Returns the chosen parts and the id.
local predictPickup = Instance.new("BindableFunction")
predictPickup.Name = "PredictPickup"
-- rhythm (optional, user 2026-11-17: the cash follows the tool's motion; built by ToolController):
--   { Start, Span, Origin?, Axis? }: the chosen items leave the pile evenly over Span seconds from Start, in the order
--     of their position along Axis from Origin (without them: in the given order). Their delays are the third result.
--   { Flow = true, Rate }: a stream at Rate items per second; its sound is one smooth flow instead of a snap per item.
predictPickup.OnInvoke = function(candidates: { any }, maxCount: number, withRequest: boolean?, rhythm: any?): ({ BasePart }, number?, { number }?)
	local chosen: { BasePart } = {}
	if typeof(candidates) ~= "table" or typeof(maxCount) ~= "number" or not predictGrab then
		return chosen, nil
	end
	local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
	-- bag spots (Economy v5: a pack takes as many as its bundles), the items already flying unanswered included
	local unanswered = 0
	for _, info in predicted do
		unanswered += ITEM_SPOTS[info.Kind] or 1
	end
	-- (A, 2026-12-11) the MAX TOOL: no bag limit while it runs (BagUnlimited, set by the server's Systems/MaxToolShop)
	local free = if player:GetAttribute("BagUnlimited") == true then math.huge
		elseif typeof(space) == "number" and typeof(cap) == "number" then cap - space - unanswered else math.huge
	local limit = math.floor(maxCount)
	for _, part in candidates do
		if #chosen >= limit or free < 1 then
			break
		end
		if typeof(part) == "Instance" and part:IsA("BasePart") and part.Parent and not predicted[part]
			and part:GetAttribute("Grabbable") == true and typeof(part:GetAttribute("Slot")) == "number" then
			local spots = ITEM_SPOTS[partKind(part)] or 1
			if spots <= free then
				table.insert(chosen, part)
				free -= spots
			end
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
	local delays: { number }? = nil
	local flowRate: number? = nil
	if typeof(rhythm) == "table" then
		if rhythm.Flow == true then
			flowRate = if typeof(rhythm.Rate) == "number" and rhythm.Rate > 0 then rhythm.Rate else 6
		elseif typeof(rhythm.Span) == "number" then
			local origin, axis = rhythm.Origin, rhythm.Axis
			if typeof(origin) == "Vector3" and typeof(axis) == "Vector3" then
				table.sort(chosen, function(a, b)
					return (a.Position - origin):Dot(axis) < (b.Position - origin):Dot(axis)
				end)
			end
			local start = math.clamp(if typeof(rhythm.Start) == "number" then rhythm.Start else 0, 0, 1)
			local span = math.clamp(rhythm.Span, 0, 1)
			local n = #chosen
			local list = table.create(n)
			for i = 1, n do
				list[i] = start + (if n > 1 then span * (i - 1) / (n - 1) else span * 0.5)
			end
			delays = list
		end
	end
	predictGrab(chosen, requestId, delays, flowRate)
	return chosen, requestId, delays
end
predictPickup.Parent = script

-- one predicted pickup did not happen: the item shows on the pile again and its flyer disappears (one that already
-- landed was never counted, so the "+N" has nothing to give back)
-- an item the server did not give (taken by someone else, out of range): a small grey puff where its flight stops and a
-- dull tick, so a vanishing banknote reads as "not yours" (Agent A, 2026-11-22). At most 8 puffs per half second.
local puffCount, puffWindow = 0, 0
local function refusedPuff(at: Vector3)
	local now = os.clock()
	if now - puffWindow > 0.5 then
		puffWindow, puffCount = now, 0
	end
	if puffCount >= 8 then
		return
	end
	puffCount += 1
	local p = Instance.new("Part")
	p.Name = "WH_TakenPuff"
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(215, 215, 225)
	p.Transparency = 0.45
	p.Size = Vector3.one * 0.5
	p.CFrame = CFrame.new(at)
	p.Parent = workspace.CurrentCamera
	TweenService:Create(p, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.one * 2.2, Transparency = 1 }):Play()
	game:GetService("Debris"):AddItem(p, 0.35)
	Feedback.play("Dud", { volume = 0.6 })
end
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
		local at = flyer.Part.Position
		cancelFlyer(flyer)
		refusedPuff(at)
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
		local kind = if typeof(raw) == "string" and Economy.Kinds[raw] then raw else "Cash"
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
		if fresh > 0 and not request and os.clock() < flowUntil then
			-- a stream's item that the prediction did not show (measured in Play: it happens as the bag fills up): it
			-- joins the flow instead of one loud snap in the middle of it (user 2026-11-17)
			flowFeed(flowRate)
		else
			playSnaps(fresh, staggerFor(fresh) * math.max(fresh - 1, 0), matched + 1)
		end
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
		local kind = if typeof(raw) == "string" and Economy.Kinds[raw] then raw else "Cash"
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
