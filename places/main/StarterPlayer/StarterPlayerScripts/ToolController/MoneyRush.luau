--!strict
-- MoneyRush (Agent B, 2026-11-17; record B-2026-11-17-tool-money-rush), rebuilt by Agent A on 2026-11-25 (record
-- A-2026-11-25-tool-pickup-anim; user: "replicare quell'animazione per i tool seguendo il tuo blueprint della tua
-- animazione ... rendila soddisfacente smooth e high quality"): the extra money of the collection tools, so a tool's
-- take reads as a lot of money. Purely cosmetic and local (own pickups only): nothing here is counted or sent.
--   * One animation with MountainGrab's: the extra pieces are the game's own models (Assets.MoneyBundle as small
--     bundles and, flattened, as loose banknotes; a small GoldBar for gold; a small Diamond for diamonds) and fly like
--     MountainGrab's own flyers: they grow out of the pile with the 15% pop, rise on a bezier over the pile and are
--     pulled into the tool's intake faster and faster (t^1.7), spinning about a near-vertical axis, shrinking to 30%
--     and fading over the last 20%. Each piece varies a little (lift, flight time, turns, size), so a big take reads as
--     a stream of money, not one block.
--   * Pickups / Positions: extra pieces per own tool pickup, BILLS per item kind x the tool's TIER (the final tools
--     the most), launched with their item (ToolController calls Positions at each item's own rhythm delay).
--   * SetIntake (every frame, from ToolController): where the intake is (the tool's Tip) and the equipped tool's tier.
--   * River (every frame, from ToolController): while a vacuum is really taking money (a pickup in the last
--     RIVER_HOLD s), a steady stream of banknotes from its aim point into the nozzle (RIVER_RATE x tier a second).
--   * The intake glows, lights and sparkles with the arrival rate; the pile sparkles where the money left.
--   * User 2026-11-25: no screen-edge glow, coin loop or camera kick any more.
--   * Caps: MAX_ALIVE pieces in the air (pooled anchored parts moved with BulkMoveTo), BUDGET new ones per frame,
--     QUEUE_MAX waiting.
-- MountainGrab draws the real items into the same intake (player attribute WH_ToolIntake, set by ToolController).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))

local M = {}

M.TIER = {
	CroupierPaddle = 0.85,
	CashBucket = 0.95,
	LuckyDie = 1.05,
	BillRake = 1.15,
	BillVacuum = 1.35,
	BandMagnet = 1.5,
	IndustrialVacuum = 1.9,
	DominoChip = 2.0,
	JackpotGauntlet = 2.3, -- Black Market (B, 2026-11-20)
} :: { [string]: number }
-- extra pieces per item at tier 1, by item kind (more value, more money in the air)
local BILLS: { [string]: number } = { Cash = 4, Pack5 = 9, Pack25 = 15, Pack100 = 24, Gold = 6, Diamond = 6 }
local TOUCH_ONLY = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
-- (A, 2026-11-25) with the vacuum's stream working again the Industrial Vacuum reached 200 pieces in the air: capped
-- lower so the take stays readable (B's measured peaks before: 21-71 per tool)
-- (A, 2026-11-25, record A-2026-11-25-chip-gauntlet-anim; user: the chip and the gauntlet "sembra che prendono meno di
-- quanto prendono veramente") back up from 180 / 100: both sat at the cap with most of their money dropped
local MAX_ALIVE = if TOUCH_ONLY then 80 else 220 -- (A, 2026-11-28, playtest fixes: lag with the late tools; were 120 / 260)
local BUDGET = if TOUCH_ONLY then 12 else 26
local QUEUE_MAX = 420
local STALE = 0.45 -- (A, 2026-11-25) a piece that would leave more than this late (cap reached) is dropped: it stays in time with its item
-- (A, 2026-11-25) the pile's sparkle burst: at most one every BURST_GAP s, for everything taken since (a gauntlet grab
-- called it 75 times in 0.18 s, up to 36 particles each, and the frame after hitched to 32-42 ms)
local BURST_GAP = 0.1
local BURST_MAX = 30
-- MountainGrab's flyer blueprint (its FLY_TIME, the 3.2 stud lift, the t^1.7 suction, the pop, shrink, turns and fade)
local FLY_TIME = 0.42
local EASE = 1.7
local LIFT = 3.2
local POP, POP_END = 0.15, 0.18
local SHRINK = 0.7
local TURNS = 2.2
local FADE_FROM = 0.8
local GROW_END = 0.12 -- an extra piece is not on the pile: it grows out of it over the first 12% of its flight
local LAUNCH_SPREAD = 0.14 -- seconds: the extras of one item leave with it, a little apart
local ENERGY_PER = 0.08 -- intake energy per arrival
local RIVER_RATE = 20 -- (A, 2026-11-25: was 50, which never ran: a local declared after the functions kept it off)
local RIVER_HOLD = 0.6
local GOLD = Color3.fromRGB(255, 200, 72)
local MINT = Color3.fromRGB(140, 255, 150)
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local FAR = CFrame.new(0, -5000, 0)
-- (Agent A, 2026-11-27, user) only the tools that pull the money in (ToolConfig PullsCash) take the extra pieces into
-- their intake; with every other tool they come towards the player like MountainGrab's own flyers (each its own way out:
-- a fan direction, a small loop, a flutter; then all into the chest under the lower edge at the centre of the view, eased
-- with a lerp), and the intake does not glow
local ToolConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Tools"):WaitForChild("ToolConfig"))
local TO_PLAYER_Y, TO_PLAYER_Z = -2.3, -2.2
local TO_PLAYER_EASE = 1.6 -- (blind review rounds A-D: the same ways out as MountainGrab's)
local TO_PLAYER_TIME = 1.15 -- (round G, speed) about 0.5 s;
-- (Agent A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments) MountainGrab's launch: every piece leaves at once
-- (LAUNCH_KICK of its path on an ease-out), the rest keeps the old acceleration into the chest or the tool
local LAUNCH_KICK = 0.3
local function launchEase(t: number, accel: number): number
	local kick = 1 - (1 - t) * (1 - t)
	return accel + (kick - accel) * LAUNCH_KICK
end
local toPlayerSide = 1

function M.TierOf(id: string?): number
	return if id then (M.TIER[id] or 0) else 0
end

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local rng = Random.new()

local folder = Instance.new("Folder")
folder.Name = "WH_MoneyRush"
folder.Parent = camera

----------------------------------------------------------------------------------------------------
-- Pieces: the game's own money models, pooled
----------------------------------------------------------------------------------------------------

local assets = ReplicatedStorage:WaitForChild("Assets")
local bundleTemplate = assets:WaitForChild("MoneyBundle") :: BasePart
local goldFound = assets:WaitForChild("GoldBar", 5)
local gemFound = assets:WaitForChild("Diamond", 5)
local goldTemplate: BasePart = if goldFound and goldFound:IsA("BasePart") then goldFound else bundleTemplate
local gemTemplate: BasePart = if gemFound and gemFound:IsA("BasePart") then gemFound else bundleTemplate
local TEMPLATES: { [string]: BasePart } = { Bundle = bundleTemplate, Note = bundleTemplate, Gold = goldTemplate, Gem = gemTemplate }
local bundleSize = bundleTemplate.Size
local SIZES: { [string]: Vector3 } = {
	Bundle = bundleSize * 0.62,
	Note = Vector3.new(bundleSize.X * 0.74, 0.06, bundleSize.Z * 0.74), -- one loose banknote: the bundle's own face, flattened
	Gold = goldTemplate.Size * 0.45,
	Gem = gemTemplate.Size * 0.4,
}
local pools: { [string]: { BasePart } } = { Bundle = {}, Note = {}, Gold = {}, Gem = {} }

local function newPiece(kind: string): BasePart
	local p = TEMPLATES[kind]:Clone()
	p.Name = "RushMoney"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	for _, c in p:GetChildren() do
		if not c:IsA("SurfaceAppearance") then
			c:Destroy()
		end
	end
	p.Size = SIZES[kind]
	-- (rounds D-E of the blind review) a short light streak, switched on for 40% of the to-player pieces after their
	-- first frames (never from the pool's parking spot)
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
	trail.Lifetime = 0.12
	trail.LightEmission = 0.6
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 255, 235), Color3.fromRGB(255, 215, 60))
	trail.Transparency = NumberSequence.new(0.45, 1)
	trail.Enabled = false
	trail.Parent = p
	p.Transparency = 1
	p.CFrame = FAR
	p.Parent = folder
	return p
end
local function takePiece(kind: string): BasePart
	local p = table.remove(pools[kind]) or newPiece(kind)
	p.Size = SIZES[kind]
	p.Transparency = 1
	return p
end
local function givePiece(kind: string, p: BasePart)
	local trail = p:FindFirstChild("CashTrail")
	if trail and trail:IsA("Trail") and trail.Enabled then
		trail.Enabled = false
		trail:Clear()
	end
	p.Transparency = 1
	p.CFrame = FAR
	table.insert(pools[kind], p)
end

----------------------------------------------------------------------------------------------------
-- Sparkles: the pile where the money left, and the intake where it arrives
----------------------------------------------------------------------------------------------------

local function emitter(parent: Instance, size: number, speed: NumberRange, life: NumberRange, spread: number, accel: Vector3): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = SPARKLE
	e.Color = ColorSequence.new(GOLD, MINT)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0.6) })
	e.Speed = speed
	e.Lifetime = life
	e.SpreadAngle = Vector2.new(spread, spread)
	e.Acceleration = accel
	e.Drag = 2
	e.Rate = 0
	e.RotSpeed = NumberRange.new(-180, 180)
	e.Rotation = NumberRange.new(0, 360)
	e.Parent = parent
	return e
end

-- the pile: sparkles where the money left
local pileAt = Instance.new("Attachment")
pileAt.Name = "WH_MoneyRushPile"
pileAt.Parent = workspace.Terrain
local pileSparks = emitter(pileAt, 0.55, NumberRange.new(6, 13), NumberRange.new(0.35, 0.7), 60, Vector3.new(0, -22, 0))
pileSparks.EmissionDirection = Enum.NormalId.Top

-- the intake: a glow, a light and sparkles at the tool's Tip
local glow = Instance.new("Part")
glow.Name = "RushIntake"
glow.Shape = Enum.PartType.Ball
glow.Material = Enum.Material.Neon
glow.Color = Color3.fromRGB(255, 226, 120)
glow.Anchored = true
glow.CanCollide = false
glow.CanQuery = false
glow.CanTouch = false
glow.CastShadow = false
glow.Transparency = 1
glow.Size = Vector3.new(0.2, 0.2, 0.2)
glow.CFrame = FAR
glow.Parent = folder
local light = Instance.new("PointLight")
light.Color = Color3.fromRGB(255, 220, 130)
light.Range = 9
light.Brightness = 0
light.Shadows = false
light.Parent = glow
local intakeAt = Instance.new("Attachment")
intakeAt.Parent = glow
local intakeSparks = emitter(intakeAt, 0.14, NumberRange.new(2, 5), NumberRange.new(0.18, 0.38), 180, Vector3.zero)

----------------------------------------------------------------------------------------------------
-- Queue and flight
----------------------------------------------------------------------------------------------------

type Waiting = { Pos: Vector3, Piece: string, At: number } -- At: when it is due to leave (os.clock)
type Flying = {
	Part: BasePart, Piece: string, Start: Vector3, Rot: CFrame, Lift: number, Dur: number, T: number,
	Axis: Vector3, Turns: number, Scale: number, Shown: boolean?,
	ToPlayer: boolean?, Side: number?, ExitX: number?,
	FanA: number?, FanR: number?, FanUp: number?, LiftK: number?, Sweep: number?, Bend: number?, Trail: boolean?, TrailOn: boolean?, Loop: number?, Spin: number?, Phase: number?, FlutterF: number?, FlutterA: number?,
	Follow: number?, Pos: Vector3?, Cw: number?, IntoTool: boolean?, Near: boolean?, OffStart: boolean?, ToolId: string?, Stream: boolean?, Hand: boolean?, Gather: Vector3?, ExpK: number?, EndBow: number?, Drag: boolean?, HighStart: boolean?, UpBow: number?, Direct: boolean?,
}
local queue: { [number]: Waiting } = {}
local qHead, qTail = 1, 0
local alive: { Flying } = {}

local function push(pos: Vector3, piece: string, delay: number)
	if qTail - qHead + 1 >= QUEUE_MAX then
		return
	end
	qTail += 1
	queue[qTail] = { Pos = pos, Piece = piece, At = os.clock() + delay }
end

-- what flies with an item: notes and small bundles for cash and packs, gold bars or diamonds with their kind
local function pieceFor(kind: string, i: number): string
	if kind == "Gold" then
		return if i % 2 == 1 then "Gold" else "Note"
	elseif kind == "Diamond" then
		return if i % 2 == 1 then "Gem" else "Note"
	elseif kind == "Cash" then
		return if i % 2 == 1 then "Note" else "Bundle"
	end
	return if i % 5 == 2 or i % 5 == 4 then "Bundle" else "Note" -- packs: 40% bundles, 60% loose notes
end

-- (round D) a tool that does not pull the money in sends its extras to the player: 35% more of them, scattered wider
local function toPlayerTool(): boolean
	local id = player:GetAttribute("Tool")
	local def = if typeof(id) == "string" then ToolConfig.ById[id] else nil
	return not (def and def.PullsCash == true)
end
local function enqueue(pos: Vector3, kind: string, tier: number): number
	local wide = toPlayerTool()
	local n = (BILLS[kind] or 2) * tier * (if wide then 1.35 else 1)
	local count = math.floor(n) + (if rng:NextNumber() < n % 1 then 1 else 0)
	if wide then
		count = math.max(count, 6) -- (round G) at least 6 extras per item, so even a small take reads as a stream
	else
		local id = player:GetAttribute("Tool")
		local def = if typeof(id) == "string" then ToolConfig.ById[id] else nil
		if not (def and def.Mode == "Stream") then
			count = math.max(count, if def and def.Id == "BandMagnet" then 20 else 12) -- (round P: the magnet 20, so its pulse reads full) (all-tools review) the bucket 12 and the magnet 14 extras per item, so the pull reads
		end
	end
	for i = 1, count do
		local off = rng:NextUnitVector() * rng:NextNumber(0.2, if wide then 1.8 else 1.1)
		push(pos + Vector3.new(off.X, math.abs(off.Y) * 0.5, off.Z), pieceFor(kind, i), rng:NextNumber(0, if player:GetAttribute("Tool") == "BillRake" then 0.05 else LAUNCH_SPREAD)) -- (user 2026-11-27: the rake's money leaves with the tines)
	end
	return count
end

local burstSum, burstN, burstTotal, lastBurst = Vector3.zero, 0, 0, 0
local function pileBurst(at: Vector3, total: number)
	if total <= 0 then
		return
	end
	burstSum += at
	burstN += 1
	burstTotal += total
end
local function flushBurst()
	if burstN > 0 and os.clock() - lastBurst >= BURST_GAP then
		pileAt.WorldPosition = burstSum / burstN
		pileSparks:Emit(math.min(BURST_MAX, 6 + math.floor(burstTotal / 4)))
		burstSum, burstN, burstTotal = Vector3.zero, 0, 0
		lastBurst = os.clock()
	end
end

local intake: Vector3? = nil
local intakeTier = 0
local riverAt: Vector3? = nil
local riverAcc = 0
local lastPickup = 0

-- own tool pickups (the parts MountainGrab just hid): extra money for each, by kind and tier
function M.Pickups(parts: { any }, tier: number)
	if tier <= 0 then
		return
	end
	local sum, n, total = Vector3.zero, 0, 0
	for _, p in parts do
		if typeof(p) == "Instance" and p:IsA("BasePart") then
			total += enqueue(p.Position, Economy.KindOf(p.Name), tier)
			sum += p.Position
			n += 1
		end
	end
	if n > 0 then
		pileBurst(sum / n, total)
		lastPickup = os.clock()
	end
end

-- own pickups known only by position (an item leaving at the tool's rhythm, the domino chip's chain waves)
function M.Positions(list: { any }, tier: number, kind: string?)
	if tier <= 0 then
		return
	end
	local sum, n, total = Vector3.zero, 0, 0
	for _, pos in list do
		if typeof(pos) == "Vector3" then
			total += enqueue(pos, kind or "Pack5", tier)
			sum += pos
			n += 1
		end
	end
	if n > 0 then
		pileBurst(sum / n, total)
		lastPickup = os.clock()
	end
end

function M.River(at: Vector3?)
	riverAt = at
end
function M.SetIntake(at: Vector3?, tier: number)
	intake = at
	intakeTier = if at then tier else 0
end

local function bezier(a: Vector3, b: Vector3, c: Vector3, t: number): Vector3
	local u = 1 - t
	return a * (u * u) + b * (2 * u * t) + c * (t * t)
end

local energy = 0
local movedParts: { BasePart } = {}
local movedCFs: { CFrame } = {}

RunService.RenderStepped:Connect(function(dt)
	flushBurst()
	local camCF = camera.CFrame
	local target = intake or (camCF * CFrame.new(0, -1.15, -1.8)).Position
	local toolId = player:GetAttribute("Tool")
	local toolDef = if typeof(toolId) == "string" then ToolConfig.ById[toolId] else nil
	local toPlayer = not (toolDef and toolDef.PullsCash == true)
	local stream = toolDef ~= nil and toolDef.Mode == "Stream"

	-- the vacuum's stream while it is taking money
	local at = riverAt
	if at and intakeTier > 0 and os.clock() - lastPickup < RIVER_HOLD then
		riverAcc += dt * RIVER_RATE * intakeTier
		while riverAcc >= 1 do
			riverAcc -= 1
			local off = rng:NextUnitVector() * rng:NextNumber(0.4, 2.6)
			push(at + Vector3.new(off.X, math.abs(off.Y) * 0.4, off.Z), if rng:NextNumber() < 0.4 then "Bundle" else "Note", rng:NextNumber(0, 0.05))
		end
	else
		riverAcc = 0
	end

	-- start waiting pieces (budgeted)
	local budget = BUDGET
	-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "lag pesante durante l'animazione di quando si prendono soldi ... specialmente verso gli ultimi tool") while a big take's own
	-- items fly (MountainGrab's WH_OwnFlying), no extras start: they are dropped as stale, and the take alone fills the air
	local ownFly = player:GetAttribute("WH_OwnFlying")
	if typeof(ownFly) == "number" and ownFly > (if TOUCH_ONLY then 70 else 160) then
		budget = 0
	end
	local now = os.clock()
	while qHead <= qTail and now - queue[qHead].At > (if toolDef and toolDef.Mode == "Dice" then STALE else 0.25) do -- (all-tools review: the pulse tools' stream stays compact) -- too late to leave with its item: dropped
		queue[qHead] = nil
		qHead += 1
	end
	while budget > 0 and qHead <= qTail and #alive < math.min(MAX_ALIVE, if stream then 120 elseif toolDef and (toolDef.Id == "BandMagnet" or toolDef.Id == "BillRake") then 220 else 150) do -- (all-tools review: every tool's stream stays readable; the vacuum 120) -- (round G) a big take to the player stays readable
		local q = queue[qHead]
		queue[qHead] = nil
		qHead += 1
		budget -= 1
		local side = 1
		local style = rng:NextNumber() -- (to the player) toss / sweep / scoop, as MountainGrab (0.4 / 0.78)
		do -- (all-tools review: the pull-in tools too)
			local rel = camCF:PointToObjectSpace(q.Pos)
			if math.abs(rel.X) > 0.08 * math.abs(rel.Z) then
				side = if rel.X < 0 then -1 else 1
			else
				toPlayerSide = -toPlayerSide
				side = toPlayerSide
			end
		end
		table.insert(alive, {
			ToPlayer = toPlayer,
			IntoTool = not toPlayer,
			ToolId = if typeof(toolId) == "string" then toolId else nil,
			Stream = stream,
			Hand = toolId == "Hand", -- (the Hand's money keeps its flight: user)
			Side = side,
			ExitX = rng:NextNumber(-0.8, 0.8), -- (adjustments: spread at the chest)
			FanA = (if side < 0 then math.pi else 0) + (if style < 0.45 then rng:NextNumber(-1.3, 1.3) elseif style < 0.78 then rng:NextNumber(-0.35, 0.35) else rng:NextNumber(-1, 1)),
			FanR = if style < 0.45 then rng:NextNumber(2.2, 3.6) elseif style < 0.78 then rng:NextNumber(2.4, 3.4) else rng:NextNumber(1, 2),
			FanUp = if style < 0.45 then rng:NextNumber(0.25, 0.6) elseif style < 0.78 then rng:NextNumber(-0.3, 0.1) else rng:NextNumber(-0.4, -0.1),
			LiftK = if style < 0.45 then 0.8 elseif style < 0.78 then rng:NextNumber(0.5, 0.8) else 0.3,
			Sweep = rng:NextNumber(0.15, 0.5) * side,
			Trail = rng:NextNumber() < (if stream then 0.4 elseif toolDef and toolDef.Id == "BandMagnet" then 0.7 else 0.6), -- (round G: 60%; every tool; the vacuum 40%)
			Loop = if rng:NextNumber() > 0.22 then 0 else rng:NextNumber(0.08, 0.16),
			Bend = if style < 0.45 then rng:NextNumber(0.1, 0.3) else rng:NextNumber(0.5, 0.85),
			Spin = rng:NextNumber(0.5, 1.3) * (if rng:NextNumber() < 0.5 then -1 else 1),
			Phase = rng:NextNumber(0, math.pi * 2),
			FlutterF = rng:NextNumber(1.4, 3.2),
			FlutterA = rng:NextNumber(0.03, 0.09),
			Follow = rng:NextNumber(13, 18), -- (round G: x1.4 with the faster flight)
			Part = takePiece(q.Piece),
			Piece = q.Piece,
			Start = q.Pos,
			Rot = CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-0.25, 0.25)),
			Lift = LIFT * rng:NextNumber(0.8, 1.25),
			Dur = FLY_TIME * rng:NextNumber(0.95, 1.3) * TO_PLAYER_TIME * math.clamp((q.Pos - camCF.Position).Magnitude / 8, 1, 1.35), -- (all-tools review) a far piece flies longer
			T = math.min(0, now - q.At) - (if toolDef and toolDef.Mode == "Dice" then 0.3 else 0.17) * rng:NextNumber() ^ 1.4, -- (A, 2026-12-11: ripple x2/3, the pieces leave sooner) -- (all-tools review: a shorter ripple where the tool's own motion spreads the take) -- (to the player: a ripple)
			Axis = Vector3.new(rng:NextNumber(-0.5, 0.5), 1, rng:NextNumber(-0.5, 0.5)).Unit,
			Turns = TURNS * rng:NextNumber(0.85, 1.2),
			Scale = rng:NextNumber(0.85, 1.15),
		})
		do
			-- (round G) a piece that starts close to the camera keeps its arc small (as MountainGrab)
			local a = alive[#alive]
			if not stream and toolId ~= "BillRake" and toolId ~= "BandMagnet" and toolId ~= "Hand" then
				-- (adjustments, user 2026-11-27) one flow everywhere but the rake and the magnet (as MountainGrab)
				a.FanA = math.pi / 2 + rng:NextNumber(-0.6, 0.6)
				a.FanUp = rng:NextNumber(0.45, 0.8)
				a.LiftK = rng:NextNumber(0.7, 0.9)
				local brel = camCF:PointToObjectSpace(q.Pos); a.Bend = if toPlayer then math.clamp(-brel.Z, 2, 14) * (if toolId == "DominoChip" or toolId == "JackpotGauntlet" then rng:NextNumber(0.17, 0.27) else rng:NextNumber(0.1, 0.17)) * (1 - 0.7 * math.clamp(math.abs(brel.X) / (math.max(-brel.Z, 0.5) * 1.16), 0, 1)) else rng:NextNumber(0.1, 0.3) -- (round O) to the chest: a depth-scaled mid-air bow, smaller near the edges
				a.Sweep = rng:NextNumber(-0.15, 0.15)
				if toolId == "LuckyDie" then
					-- (trial) a fountain from where the die lands
					a.FanA = math.pi / 2 + rng:NextNumber(-0.5, 0.5)
					a.FanUp = rng:NextNumber(0.8, 1.15)
					a.FanR = rng:NextNumber(1.6, 2.6)
					a.LiftK = 1
				end
				if not toPlayer and intake then
					-- (trial) into the tool: a piece that starts above the arc's ceiling comes down, no rise first (as MountainGrab)
					local ic = camCF:PointToObjectSpace(intake)
					local sc = camCF:PointToObjectSpace(q.Pos)
					if ic.Z < -0.1 and sc.Z < -0.1 and sc.Y / -sc.Z > ic.Y / -ic.Z + 0.15 then
						a.FanUp = 0
						a.LiftK = 0.1
					end
				end
			end
			if toPlayer and toolId ~= "Hand" then
				a.EndBow = (a.Side or 1) * (if toolId == "BillRake" then rng:NextNumber(0.5, 1.0) else rng:NextNumber(1.2, 2.0)) -- (round O) -- (round N) the last third bends in from its own side
			elseif not toPlayer and intake then
				local ic = camCF:PointToObjectSpace(intake)
				local sc2 = camCF:PointToObjectSpace(q.Pos)
				if ic.Z < -0.1 and sc2.Z < -0.1 and sc2.Y / -sc2.Z > ic.Y / -ic.Z + 0.15 then
					a.FanUp = math.min(a.FanUp or 0, 0) -- (round N) above the tool's ceiling: down to the tool
					a.LiftK = 0.1
					a.HighStart = true
				end
			end
			-- (per-tool motion, user 2026-11-27) the money moves like the tool that takes it
			if toolId == "BillRake" then
				-- dragged low along the strip towards you, then into the chest
				a.LiftK = rng:NextNumber(0.1, 0.25)
				a.FanUp = rng:NextNumber(-0.25, 0.05)
				a.FanR = (a.FanR or 2) * 0.8
				a.Drag = true; a.ExpK = 1.0; a.T = math.min(0, now - q.At) -- (user 2026-11-27: the rake's money moves with the drag at once: no extra ripple, near-linear start)
			elseif toolId == "DominoChip" then
				-- a short domino hop as the chain reaches it, in the chain's own waves (no extra ripple)
				a.LiftK = rng:NextNumber(0.3, 0.45)
				a.FanUp = rng:NextNumber(0.15, 0.35)
				a.FanR = rng:NextNumber(1.6, 2.8) -- (round O) a wider hop fan
				a.T = math.min(0, now - q.At)
			elseif toolId == "JackpotGauntlet" then
				-- gathered into the fist (above the grab's centre), then thrown to the chest
				local gc = camera:GetAttribute("WH_GrabCentre")
				if typeof(gc) == "Vector3" then
					a.Gather = gc + Vector3.new(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0.5, 0.8), rng:NextNumber(-0.4, 0.4))
				end
			elseif toolId == "BandMagnet" then
				-- a magnetic snap: almost still, then sucked in hard
				a.ExpK = 4.2
				a.Direct = true; a.FanR = (a.FanR or 2) * 0.6 -- (round O) UpBow: an arc up and over into the magnet
			end
			local dist = (q.Pos - camera.CFrame.Position).Magnitude
			local k = math.clamp((dist - 2.5) / 3.5, 0.35, 1) * (if stream then 0.5 else 1)
			a.FanR = (a.FanR or 0) * k
			a.FanUp = (a.FanUp or 0) * k
			a.LiftK = (a.LiftK or 0) * k
			local sp, onScreen = camera:WorldToViewportPoint(q.Pos)
			if not onScreen or sp.Z < 0.5 then
				-- (all-tools review) an item beside, below or behind the view curves in with a wide bow, never a straight streak
				a.Bend = rng:NextNumber(1.2, 1.8) -- (all-tools review, round K) a wider bow and a lift, so it arcs in, never a flat streak
				a.FanUp = -rng:NextNumber(0.2, 0.4)
				a.LiftK = 0.2
				a.Dur *= if toolId == "BandMagnet" then 1 else 1.25
				a.OffStart = true
				a.Trail = false -- (round L: no streak from the edge)
				a.Near = true
			else
				a.Bend = (a.Bend or 0) * k
				a.Near = dist < 3.5
			end
		end
	end
	if qHead > qTail then
		qHead, qTail = 1, 0
	end

	-- fly: MountainGrab's flyer motion
	table.clear(movedParts)
	table.clear(movedCFs)
	local arrivals = 0
	local i = 1
	while i <= #alive do
		local a = alive[i]
		a.T += dt
		if a.T < 0 then
			i += 1
		else
			local t = a.T / a.Dur
			if t >= 1 then
				givePiece(a.Piece, a.Part)
				alive[i] = alive[#alive]
				alive[#alive] = nil
				if not a.ToPlayer then
					arrivals += 1 -- (the intake glows only for the money that reaches it)
				end
			else
				local eased: number
				local pos: Vector3
				if a.ToPlayer or a.IntoTool then
					-- towards the player: its own way out, then into the chest (MountainGrab's to-player path), eased
					local right, up = camCF.RightVector, camCF.UpVector
					local fa = a.FanA or 0
					local fan = (right * math.cos(fa) + up * (a.FanUp or 0)) * (a.FanR or 1.6)
					local endPos = if a.ToPlayer then camCF * Vector3.new(a.ExitX or 0, TO_PLAYER_Y, TO_PLAYER_Z) else target -- (all-tools review: or the tool's intake)
					if a.IntoTool then
						-- (all-tools review) an intake under the view's lower edge (the magnet): the notes end at the tool's visible top,
						-- screen y about 0.86, so they are seen going in
						local ec0 = camCF:PointToObjectSpace(endPos)
						if ec0.Z < -0.1 and ec0.Y < ec0.Z * 0.5 then
							endPos = camCF * Vector3.new(ec0.X, ec0.Z * 0.5, ec0.Z)
						end
					end
					local c1 = if a.Direct then a.Start:Lerp(endPos, 1 / 3) elseif a.Gather then a.Gather elseif a.Drag then a.Start:Lerp(camCF.Position - Vector3.new(0, 4.3, 0), 0.5) + up * 0.3 + fan * 0.5 else a.Start + Vector3.new(0, a.Lift * (a.LiftK or 0.8), 0) + fan
					-- (all-tools review) a note that starts above the cap keeps its own start height, so it never snaps down at launch
					local sc0 = camCF:PointToObjectSpace(a.Start)
					local capBase = if a.Near then 0.07 else 0.35 -- (all-tools review) a note from beside the camera stays under screen y 0.45
					if a.IntoTool then
						local ecc = camCF:PointToObjectSpace(endPos)
						capBase = if ecc.Z < -0.1 then math.min(ecc.Y / -ecc.Z + (if a.ToolId == "CashBucket" then 0.35 else 0.25), capBase) else capBase -- into the tool: no higher than its intake plus a margin
					end
					local capK = if sc0.Z < -0.1 then math.max(capBase, sc0.Y / -sc0.Z * (if a.Near then 1 - math.clamp(t / 0.3, 0, 1) else 1)) else capBase -- (a near piece drops into the lower half within its first 30%)
					local c1c = camCF:PointToObjectSpace(c1)
					if not a.Direct and c1c.Z < 0 and c1c.Y > -c1c.Z * capK then
						c1 = camCF * Vector3.new(c1c.X, -c1c.Z * capK, c1c.Z)
					end
					local c2 = if a.Direct then a.Start:Lerp(endPos, 2 / 3) elseif a.ToPlayer and not a.Hand then endPos + (a.Start - endPos) * 0.35 + up * 0.35 + right * ((a.Sweep or 0) * 0.3 + (a.EndBow or 0)) elseif a.ToPlayer then endPos + up * 1.15 + right * (a.Sweep or 0) * 0.5 elseif a.ToolId == "CashBucket" then endPos + up * (if a.HighStart then 0.5 else 1.1) + (a.Start - endPos) * 0.05 + right * ((a.ExitX or 0) * 1.0) + camCF.LookVector * (math.sin(a.Phase or 0) * 0.4) else endPos + (a.Start - endPos) * 0.3 + up * 0.35 + right * (a.Sweep or 0) * 0.3
					eased = launchEase(t, if a.Stream or a.Hand then t ^ TO_PLAYER_EASE else (math.exp((a.ExpK or 2.8) * t) - 1) / (math.exp(a.ExpK or 2.8) - 1)) -- (adjustments) exponential speed along the arc
					local u = 1 - eased
					local path = a.Start * (u * u * u) + c1 * (3 * u * u * eased) + c2 * (3 * u * eased * eased) + endPos * (eased * eased * eased)
					local bell = math.sin(math.pi * t)
					local la = (a.Phase or 0) + (a.Spin or 0) * t * math.pi * 2
					local loop = (right * math.cos(la) + up * math.sin(la)) * (a.Loop or 0) * bell
					local flutter = right * math.sin(t * (a.FlutterF or 0) * math.pi * 2) * (a.FlutterA or 0) * bell
					local target = if a.Direct then path else path + loop + flutter + (if a.OffStart then up * (-(a.Bend or 0) * bell) else right * ((a.Side or 1) * (a.Bend or 0) * (if a.Gather then math.sin(math.pi * math.clamp((t - 0.35) / 0.65, 0, 1)) else bell))) + up * ((a.UpBow or 0) * bell) -- (round L: from off screen the bow dips under the lower edge)
					-- (round D: a few apexes passed the cap once the loop was added) the note itself stays under the top quarter
					do
						local ac = camCF:PointToObjectSpace(target)
						if not a.Direct and ac.Z < -0.1 and ac.Y > -ac.Z * capK then
							-- (adjustments) into the tool the cap is soft: the part above the line is squeezed to a quarter, so the top of the arc
							-- stays round instead of sliding flat along the line
							target = camCF * Vector3.new(ac.X, -ac.Z * capK + (if a.IntoTool then (ac.Y + ac.Z * capK) * 0.25 else 0), ac.Z)
						end
						if a.IntoTool and not a.Near and not a.Direct and ac.Z < -0.1 and ac.Y < ac.Z * 0.63 then
							target = camCF * Vector3.new(ac.X, ac.Z * 0.63, ac.Z) -- (all-tools review) into the tool: no dip under the lower edge and back
						end
					end
					-- (round C: the swoops showed as two columns, the rejected two streams) from t = 0.62 every note is drawn to the
					-- chest's screen x at its own depth, so the funnel closes on screen before the lower edge
					local kc = math.clamp((t - 0.4) / 0.48, 0, 1)
					kc = kc * kc * kc * (kc * (kc * 6 - 15) + 10) * (if a.Direct then 0 elseif a.ToPlayer and not a.Hand then 0.35 elseif a.ToolId == "CashBucket" then 0.45 else 0.92) -- (round O: the bucket 45%) (round D: a smootherstep, no kink; round G: from t = 0.4, up to 92%, closes the two-sheaf V)
					if kc > 0 then
						local tc = camCF:PointToObjectSpace(target)
						local ec = camCF:PointToObjectSpace(endPos)
						if tc.Z < -0.1 and ec.Z < -0.1 then
							local wantX = ec.X / ec.Z * tc.Z
							target = camCF * Vector3.new(tc.X + (wantX - tc.X) * kc, tc.Y, tc.Z)
						end
					end
					if a.Trail and not a.TrailOn and t > 0.06 then
						a.TrailOn = true
						local trail = a.Part:FindFirstChild("CashTrail")
						if trail and trail:IsA("Trail") then
							trail:Clear()
							trail.WidthScale = NumberSequence.new(if a.OffStart then 0.6 else 1) -- (round K: thinner streaks from off screen)
							trail.Enabled = true
						end
					end
					local sn = math.clamp((t - 0.7) / 0.3, 0, 1)
					local follow = math.max(1 - math.exp(-(a.Follow or 60) * dt), sn * sn * (3 - 2 * sn))
					pos = if a.Pos and (a.Stream or a.Hand) then a.Pos:Lerp(target, follow) else target -- (adjustments) no smoothing
					a.Pos = pos
					local pc = camCF:PointToObjectSpace(pos) -- (round G) near the screen centre the swell is damped
					a.Cw = if pc.Z < -0.1 then math.clamp((1.25 - math.max(math.abs(pc.X / -pc.Z) / 0.4, math.abs(pc.Y / -pc.Z + 0.07) / 0.35)) / 0.25, 0, 1) else 0 -- (all-tools review) 1 inside the central third of the view (x 0.33-0.67, y 0.3-0.8), fading out just beyond
				else
					eased = launchEase(t, t ^ EASE) -- (A, 2026-12-11) it leaves the pile at once
					local control = a.Start + Vector3.new(0, a.Lift, 0) + (target - a.Start) * 0.2
					-- (all-tools review) into the tool: never higher than the intake plus a margin (or its own start, if that is
					-- higher), so the pull stays low in the view and never crosses its upper part
					local ec = camCF:PointToObjectSpace(target)
					local sc = camCF:PointToObjectSpace(a.Start)
					local capK = math.max(if ec.Z < -0.1 then ec.Y / -ec.Z + 0.2 else 0.35, if sc.Z < -0.1 then sc.Y / -sc.Z else -1)
					local cc = camCF:PointToObjectSpace(control)
					if cc.Z < -0.1 and cc.Y > -cc.Z * capK then
						control = camCF * Vector3.new(cc.X, -cc.Z * capK, cc.Z)
					end
					pos = bezier(a.Start, control, target, eased)
					local pc2 = camCF:PointToObjectSpace(pos)
					if pc2.Z < -0.1 and pc2.Y > -pc2.Z * capK then
						pos = camCF * Vector3.new(pc2.X, -pc2.Z * capK, pc2.Z)
					end
				end
				local grow = if t < GROW_END then 1 - (1 - t / GROW_END) ^ 3 else 1
				local pop = if t < POP_END then 1 + POP * math.sin(t / POP_END * math.pi) else 1
				local s = a.Scale * grow * pop * (if a.ToPlayer or a.IntoTool then 1.2 * (if a.Hand then 1 + (0.5 - 0.2 * (a.Cw or 0)) * math.sin(math.pi * eased ^ 0.8) - 0.5 * eased else (1 + (0.5 - 0.2 * (a.Cw or 0)) * math.sin(math.pi * math.min(t / 0.7, 1))) * (1 - (if a.IntoTool then 0.5 else 0.4) * math.clamp((t - 0.82) / 0.18, 0, 1) ^ 2)) * (1 - 0.12 * math.clamp((4.5 - (pos - camCF.Position).Magnitude) / 1.2, 0, 1)) else 1 - SHRINK * eased)
				-- (A, 2026-11-25, record A-2026-11-25-chip-gauntlet-anim) no fade at the end: a big take's pieces all reach
				-- the intake in front of the camera together, and dozens of see-through models over the view made a 30-40 ms
				-- frame every grab (measured). They stay solid and shrink away into the intake over the last 20% instead.
				local fadeFrom = if (a.ToPlayer or a.IntoTool) and not a.Hand then 0.93 else FADE_FROM -- (adjustments, user 2026-11-27: the notes stay big longer)
				if t > fadeFrom then
					s *= 1 - (t - fadeFrom) / (1 - fadeFrom) * (if fadeFrom > FADE_FROM then 0.6 else 0.92)
				end
				do -- (all-tools review: the pull-in tools too)
					-- (round G) never too big on screen (as MountainGrab)
					s = math.min(s, math.min(0.32 - 0.13 * (a.Cw or 0), 0.32 - 0.14 * math.clamp((#alive - 60) / 140, 0, 1)) * math.max(-camCF:PointToObjectSpace(pos).Z, 0.3) / math.max(SIZES[a.Piece].Magnitude, 0.01)) -- depth: the size on screen
				end
				a.Part.Size = SIZES[a.Piece] * math.max(s, 0.02)
				if not a.Shown then
					a.Shown = true
					a.Part.Transparency = 0
				end
				table.insert(movedParts, a.Part)
				table.insert(movedCFs, CFrame.new(pos) * a.Rot * CFrame.fromAxisAngle(a.Axis, t * math.pi * a.Turns))
				i += 1
			end
		end
	end
	if #movedParts > 0 then
		workspace:BulkMoveTo(movedParts, movedCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- intake: glow, light and sparkles with the arrival rate
	energy = math.min(1.6, energy * math.exp(-5 * dt) + arrivals * ENERGY_PER)
	local e1 = math.min(1, energy)
	if intake and e1 > 0.02 then
		glow.CFrame = CFrame.new(intake)
		glow.Size = Vector3.one * (0.14 + 0.24 * e1)
		glow.Transparency = 1 - 0.7 * e1
		light.Brightness = 3.5 * e1
		if arrivals > 0 then
			intakeSparks:Emit(math.min(8, arrivals))
		end
	elseif glow.Transparency < 1 then
		glow.Transparency = 1
		glow.CFrame = FAR
		light.Brightness = 0
	end
end)

return M
