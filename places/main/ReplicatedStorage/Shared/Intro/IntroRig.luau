--!strict
-- IntroRig (Agent A, 2026-11-18): the actors of the intro story cutscene and their hand-made poses.
-- An actor is a local copy of an R15 avatar (a player's, a friend's or a default robber). Its joints become plain
-- Motor6Ds (the avatars here come with AnimationConstraints), its root is anchored and every frame IntroCutscene gives it
-- a place on the floor and a Pose. Nothing uses animation assets or faces, so any R15 avatar plays the same scene.
-- A Pose is { [joint] = { x, y, z } } in degrees, plus Off = { x, y, z } (the root's offset, in leg units).
-- Axes (checked in Play): +x swings a hanging limb forward / leans a torso back, +y turns left, +z lifts the RIGHT arm or
-- leg out to the side (the left ones use -z).

local IntroRig = {}

export type Pose = { [string]: { number } }
export type Actor = {
	Model: Model,
	Root: BasePart,
	Joints: { [string]: Motor6D },
	Stand: number, -- height of the root's centre above the floor when standing
	Unit: number, -- leg length against a default avatar (offsets scale with it)
	Hand: BasePart?,
	Head: BasePart?,
	Fix: { [string]: CFrame }, -- joints whose own axes are turned against the avatar's: poses are turned to match
	HandFix: CFrame, -- the right hand's axes against the avatar's
	HandReach: number, -- from the hand's centre to just past the fingers (a prop held there is not inside a big hand)
}

local JOINTS: { [string]: { string } } = {
	Root = { "LowerTorso", "Root" },
	Waist = { "UpperTorso", "Waist" },
	Neck = { "Head", "Neck" },
	LS = { "LeftUpperArm", "LeftShoulder" },
	LE = { "LeftLowerArm", "LeftElbow" },
	LW = { "LeftHand", "LeftWrist" },
	RS = { "RightUpperArm", "RightShoulder" },
	RE = { "RightLowerArm", "RightElbow" },
	RW = { "RightHand", "RightWrist" },
	LH = { "LeftUpperLeg", "LeftHip" },
	LK = { "LeftLowerLeg", "LeftKnee" },
	LA = { "LeftFoot", "LeftAnkle" },
	RH = { "RightUpperLeg", "RightHip" },
	RK = { "RightLowerLeg", "RightKnee" },
	RA = { "RightFoot", "RightAnkle" },
}

local RAD = math.pi / 180
local IDENT = CFrame.new()
local sin, cos, abs, max = math.sin, math.cos, math.abs, math.max

-- ===== building an actor =====
-- source: an R15 character model (Humanoid + HumanoidRootPart). Returns nil when it is not one.
function IntroRig.build(source: Model, parent: Instance, maxAccessory: number?): Actor?
	local model = source:Clone()
	local root = model:FindFirstChild("HumanoidRootPart")
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or not model:FindFirstChild("UpperTorso") then
		model:Destroy()
		return nil
	end
	hum.RequiresNeck = false
	hum.BreakJointsOnDeath = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	pcall(function()
		hum.EvaluateStateMachine = false
	end)
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("Animator") or d:IsA("Sound") or d:IsA("ForceField") or d:IsA("BillboardGui") or d:IsA("Tool") then
			d:Destroy()
		elseif d:IsA("AnimationConstraint") then
			-- the same joint as a Motor6D: the limb (the constraint's parent) hangs from the other part
			local a0, a1 = d.Attachment0, d.Attachment1
			if a0 and a1 and a0.Parent and a1.Parent and a0.Parent:IsA("BasePart") and a1.Parent:IsA("BasePart") then
				if a0.Parent == d.Parent then
					a0, a1 = a1, a0
				end
				local m = Instance.new("Motor6D")
				m.Name = d.Name
				m.Part0 = a0.Parent :: BasePart
				m.Part1 = a1.Parent :: BasePart
				m.C0 = a0.CFrame
				m.C1 = a1.CFrame
				m.Parent = a1.Parent
			end
			d:Destroy()
		elseif d:IsA("BallSocketConstraint") or d:IsA("NoCollisionConstraint") then
			d:Destroy()
		elseif d:IsA("Accessory") and maxAccessory then
			local h = d:FindFirstChild("Handle")
			if h and h:IsA("BasePart") and math.max(h.Size.X, h.Size.Y, h.Size.Z) > maxAccessory then
				d:Destroy() -- wings, auras: they would cut through doors and the others
			end
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d == root
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.Massless = true
		end
	end
	local joints: { [string]: Motor6D } = {}
	for key, def in JOINTS do
		local part = model:FindFirstChild(def[1])
		local j = part and part:FindFirstChild(def[2])
		if j and j:IsA("Motor6D") then
			joints[key] = j
		end
	end
	local hand = model:FindFirstChild("RightHand")
	local head = model:FindFirstChild("Head")
	-- every part's rest place from the joints alone (a copied character can still be in some animated pose), to find the
	-- joints and the hand whose own axes are turned against the avatar's: some bodies are made that way
	local rest: { [BasePart]: CFrame } = { [root] = CFrame.new() }
	local motors: { Motor6D } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") and d.Part0 and d.Part1 then
			table.insert(motors, d)
		end
	end
	local grew = true
	while grew do
		grew = false
		for _, m in motors do
			local p0, p1 = m.Part0 :: BasePart, m.Part1 :: BasePart
			if rest[p0] and not rest[p1] then
				rest[p1] = rest[p0] * m.C0 * m.C1:Inverse()
				grew = true
			end
		end
	end
	local fix: { [string]: CFrame } = {}
	for key, j in joints do
		local p0 = j.Part0
		if p0 and rest[p0] then
			local q = (rest[p0] * j.C0).Rotation
			if not q:FuzzyEq(CFrame.new(), 0.002) then
				fix[key] = q
			end
		end
	end
	local handFix = CFrame.new()
	if hand and hand:IsA("BasePart") and rest[hand] then
		handFix = rest[hand].Rotation:Inverse()
	end
	local actor: Actor = {
		Model = model,
		Root = root,
		Joints = joints,
		Stand = hum.HipHeight + root.Size.Y / 2,
		Unit = math.clamp(hum.HipHeight / 2.19, 0.6, 1.6),
		Hand = if hand and hand:IsA("BasePart") then hand else nil,
		Head = if head and head:IsA("BasePart") then head else nil,
		Fix = fix,
		HandFix = handFix,
		HandReach = if hand and hand:IsA("BasePart") then math.max(hand.Size.X, hand.Size.Y, hand.Size.Z) / 2 + 0.3 else 0.5,
	}
	model.Parent = parent
	return actor
end

-- floor: where the feet are and which way the actor faces
function IntroRig.apply(actor: Actor, pose: Pose, floor: CFrame)
	local off = pose.Off
	local u = actor.Unit
	if off then
		actor.Root.CFrame = floor * CFrame.new(off[1] * u, actor.Stand + off[2] * u, off[3] * u)
	else
		actor.Root.CFrame = floor * CFrame.new(0, actor.Stand, 0)
	end
	for key, j in actor.Joints do
		local a = pose[key]
		if a then
			local rot = CFrame.Angles(a[1] * RAD, a[2] * RAD, a[3] * RAD)
			local q = actor.Fix[key]
			j.Transform = if q then q:Inverse() * rot * q else rot
		else
			j.Transform = IDENT
		end
	end
end

-- w may pass 1 a little (an overshoot makes the pose snap like a cartoon)
function IntroRig.blend(a: Pose, b: Pose, w: number): Pose
	if w == 0 then
		return a
	elseif w == 1 then
		return b
	end
	local out: Pose = {}
	local v = 1 - w
	for key, av in a do
		local bv = b[key]
		if bv then
			out[key] = { av[1] * v + bv[1] * w, av[2] * v + bv[2] * w, av[3] * v + bv[3] * w }
		else
			out[key] = { av[1] * v, av[2] * v, av[3] * v }
		end
	end
	for key, bv in b do
		if not a[key] then
			out[key] = { bv[1] * w, bv[2] * w, bv[3] * w }
		end
	end
	return out
end

function IntroRig.add(pose: Pose, key: string, x: number, y: number, z: number)
	local a = pose[key]
	if a then
		pose[key] = { a[1] + x, a[2] + y, a[3] + z }
	else
		pose[key] = { x, y, z }
	end
end

-- the head (and a little of the chest) turns yaw degrees to the left and looks pitch degrees up
function IntroRig.look(pose: Pose, yaw: number, pitch: number)
	yaw = math.clamp(yaw, -80, 80)
	IntroRig.add(pose, "Neck", pitch, yaw * 0.72, 0)
	IntroRig.add(pose, "Waist", 0, yaw * 0.28, 0)
end

function IntroRig.smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end
function IntroRig.backOut(x: number): number
	x = math.clamp(x, 0, 1)
	local c1 = 1.9
	local c3 = c1 + 1
	return 1 + c3 * (x - 1) ^ 3 + c1 * (x - 1) ^ 2
end

-- ===== the poses: name -> function(seconds in the pose, argument) =====
local P: { [string]: (t: number, a: any?) -> Pose } = {}
IntroRig.Poses = P

P.idle = function(t)
	local b = sin(t * 2.2)
	return { Waist = { -2 + b * 1.2, 0, 0 }, LS = { 4, 0, -7 - b }, RS = { 4, 0, 7 + b }, LE = { 10, 0, 0 }, RE = { 10, 0, 0 } }
end

-- gaits: a = the phase (radians), driven by the distance walked
P.sneak = function(_, ph)
	local s, c = sin(ph), cos(ph)
	local liftL, liftR = max(0, c), max(0, -c)
	return {
		Off = { 0, -0.34 + 0.1 * abs(s), 0 },
		Root = { -6, 0, 3 * s },
		Waist = { -24, 6 * s, 0 },
		Neck = { 22, 0, 0 },
		LS = { 52 - 8 * s, 0, -10 }, LE = { 100, 0, 0 }, LW = { -25, 0, 0 },
		RS = { 52 + 8 * s, 0, 10 }, RE = { 100, 0, 0 }, RW = { -25, 0, 0 },
		LH = { 30 + 34 * s, 0, -3 }, LK = { -(30 + 66 * liftL), 0, 0 }, LA = { 6 + 20 * liftL, 0, 0 },
		RH = { 30 - 34 * s, 0, 3 }, RK = { -(30 + 66 * liftR), 0, 0 }, RA = { 6 + 20 * liftR, 0, 0 },
	}
end
P.run = function(_, ph)
	local s, c = sin(ph), cos(ph)
	local liftL, liftR = max(0, c), max(0, -c)
	return {
		Off = { 0, -0.1 + 0.16 * abs(s), 0 },
		Root = { -10, 0, 0 },
		Waist = { -10, -8 * s, 0 },
		Neck = { 10, 0, 0 },
		LS = { -50 * s, 0, -8 }, LE = { 82, 0, 0 },
		RS = { 50 * s, 0, 8 }, RE = { 82, 0, 0 },
		LH = { 14 + 46 * s, 0, 0 }, LK = { -(16 + 74 * liftL), 0, 0 },
		RH = { 14 - 46 * s, 0, 0 }, RK = { -(16 + 74 * liftR), 0, 0 },
	}
end

-- arrival
P.wait = function(t) -- pressed into the dark, ready to go
	local b = sin(t * 3)
	return {
		Off = { 0, -0.3, 0 }, Waist = { -20, 0, 0 }, Neck = { 18, 12 * b, 0 },
		LS = { 50, 0, -10 }, LE = { 100, 0, 0 }, RS = { 50, 0, 10 }, RE = { 100, 0, 0 },
		LH = { 34, 0, -4 }, LK = { -52, 0, 0 }, RH = { 34, 0, 4 }, RK = { -52, 0, 0 }, LA = { 16, 0, 0 }, RA = { 16, 0, 0 },
	}
end
P.peek = function() -- leans out of the gap, a hand over the eyes
	return {
		Off = { 0, -0.25, 0 }, Root = { -10, 0, 0 }, Waist = { -26, 0, 0 }, Neck = { 24, 0, 0 },
		RS = { 150, 0, 34 }, RE = { 118, 0, 0 }, LS = { 30, 0, -14 }, LE = { 70, 0, 0 },
		LH = { 40, 0, -4 }, LK = { -58, 0, 0 }, RH = { 22, 0, 4 }, RK = { -40, 0, 0 },
	}
end
P.beckon = function(t) -- "come on!": the arm high, the forearm waving them in
	local w = sin(t * 15)
	return {
		Off = { 0, -0.12, 0 }, Waist = { -8, 0, 0 }, Neck = { 6, 0, 0 },
		RS = { 150, 0, 22 }, RE = { 62 + 44 * w, 0, 0 }, LS = { 10, 0, -12 }, LE = { 40, 0, 0 },
		LH = { 14, 0, -5 }, LK = { -24, 0, 0 }, RH = { 14, 0, 5 }, RK = { -24, 0, 0 },
	}
end
P.nervous = function(t) -- in the doorway, looking around
	local b = sin(t * 5.5)
	return {
		Off = { 0, -0.22, 0 }, Waist = { -16, 0, 0 }, Neck = { 14, 46 * b, 0 },
		LS = { 62, 0, 14 }, LE = { 112, 0, 0 }, RS = { 62, 0, -14 }, RE = { 112, 0, 0 },
		LH = { 24, 0, -3 }, LK = { -40, 0, 0 }, RH = { 24, 0, 3 }, RK = { -40, 0, 0 },
	}
end

-- the vault
P.shield = function() -- the gold light in the eyes
	return {
		Waist = { 10, 0, 0 }, Neck = { -6, 0, 0 }, Off = { 0, -0.05, 0 },
		RS = { 128, 0, -10 }, RE = { 104, 0, 0 }, LS = { 24, 0, -24 }, LE = { 30, 0, 0 },
		LH = { 6, 0, -6 }, RH = { -10, 0, 6 }, RK = { -14, 0, 0 },
	}
end
P.wow = function(t) -- arms wide, leaning back
	local b = sin(t * 9) * math.exp(-t * 2.2)
	return {
		Off = { 0, 0.06 * b, 0 }, Waist = { 16 + 4 * b, 0, 0 }, Neck = { 22, 0, 0 },
		LS = { 150, 0, -34 - 8 * b }, LE = { 16, 0, 0 }, RS = { 150, 0, 34 + 8 * b }, RE = { 16, 0, 0 },
		LH = { 4, 0, -9 }, RH = { 4, 0, 9 },
	}
end
P.pump = function(t) -- fist to the sky, hopping
	local h = abs(sin(t * 7.2))
	return {
		Off = { 0, 0.34 * h, 0 }, Waist = { 8, 0, 0 }, Neck = { 12, 0, 0 },
		RS = { 172, 0, 12 }, RE = { 70 - 60 * h, 0, 0 }, LS = { 34, 0, -10 }, LE = { 104, 0, 0 },
		LH = { 10 - 8 * h, 0, -5 }, LK = { -36 + 34 * h, 0, 0 }, RH = { 10 - 8 * h, 0, 5 }, RK = { -36 + 34 * h, 0, 0 },
	}
end
P.cheer = function(t, a) -- both arms up, bouncing (a = phase offset)
	local ph = t * 8.4 + (a or 0)
	local h = abs(sin(ph))
	local w = sin(ph * 2)
	return {
		Off = { 0, 0.26 * h, 0 }, Waist = { 6, 6 * w, 0 }, Neck = { 14, 0, 0 },
		LS = { 164, 0, -22 - 10 * w }, LE = { 22, 0, 0 }, RS = { 164, 0, 22 - 10 * w }, RE = { 22, 0, 0 },
		LH = { 8 - 6 * h, 0, -6 }, LK = { -30 + 28 * h, 0, 0 }, RH = { 8 - 6 * h, 0, 6 }, RK = { -30 + 28 * h, 0, 0 },
	}
end
P.crouchGrab = function() -- down at the foot of the mountain, reaching in
	return {
		Off = { 0, -1.05, 0 }, Root = { -18, 0, 0 }, Waist = { -34, 0, 0 }, Neck = { 30, 0, 0 },
		LH = { 104, 0, -8 }, LK = { -128, 0, 0 }, RH = { 96, 0, 8 }, RK = { -122, 0, 0 }, LA = { 30, 0, 0 }, RA = { 30, 0, 0 },
		RS = { 74, 0, 4 }, RE = { 14, 0, 0 }, LS = { 58, 0, -6 }, LE = { 30, 0, 0 },
	}
end
P.holdUp = function(t) -- the bundle over the head
	local h = abs(sin(t * 6.4))
	return {
		Off = { 0, 0.22 * h, 0 }, Waist = { 10, 0, 0 }, Neck = { 16, 0, 0 },
		RS = { 176, 0, 8 }, RE = { 8, 0, 0 }, LS = { 150, 0, -30 }, LE = { 30, 0, 0 },
		LH = { 6, 0, -8 }, LK = { -20 + 18 * h, 0, 0 }, RH = { 6, 0, 8 }, RK = { -20 + 18 * h, 0, 0 },
	}
end
P.startle = function(t) -- frozen: shoulders up, hands up
	local j = math.exp(-t * 7)
	return {
		Off = { 0, 0.3 * j - 0.08, 0 }, Waist = { 8, 0, 0 }, Neck = { 4, 0, 0 },
		LS = { 46, 0, -52 }, LE = { 116, 0, 0 }, RS = { 46, 0, 52 }, RE = { 116, 0, 0 },
		LH = { 12, 0, -10 }, LK = { -26, 0, 0 }, RH = { 12, 0, 10 }, RK = { -26, 0, 0 },
	}
end

-- the shutter
P.grip = function() -- squatting, both hands under the bar
	return {
		Off = { 0, -0.86, 0 }, Root = { -8, 0, 0 }, Waist = { -26, 0, 0 }, Neck = { 22, 0, 0 },
		LH = { 92, 0, -12 }, LK = { -112, 0, 0 }, RH = { 92, 0, 12 }, RK = { -112, 0, 0 }, LA = { 20, 0, 0 }, RA = { 20, 0, 0 },
		LS = { 44, 0, -4 }, LE = { 26, 0, 0 }, RS = { 44, 0, 4 }, RE = { 26, 0, 0 },
	}
end
P.heave = function(t, a) -- pulling up with everything, shaking (a = how hard, 1 or 2)
	local k = a or 1
	local sh = sin(t * 58) * 1.6 * k
	return {
		Off = { 0, -0.5 + 0.1 * k, 0 }, Root = { 4 + 3 * k, 0, sh * 0.5 }, Waist = { 10 + 5 * k, sh, 0 }, Neck = { 16 + 12 * k, 0, sh },
		LH = { 64, 0, -12 }, LK = { -78, 0, 0 }, RH = { 64, 0, 12 }, RK = { -78, 0, 0 }, LA = { 12, 0, 0 }, RA = { 12, 0, 0 },
		LS = { 20 + sh, 0, -6 }, LE = { 78, 0, 0 }, RS = { 20 - sh, 0, 6 }, RE = { 78, 0, 0 },
	}
end
P.slump = function(t) -- beaten: the head down, the arms hanging
	local b = sin(t * 2.6)
	return {
		Off = { 0, -0.14, 0 }, Waist = { -26 + 2 * b, 0, 0 }, Neck = { -30, 0, 0 },
		LS = { 20, 0, -4 }, LE = { 6, 0, 0 }, RS = { 20, 0, 4 }, RE = { 6, 0, 0 },
		LH = { 10, 0, -3 }, LK = { -22, 0, 0 }, RH = { 10, 0, 3 }, RK = { -22, 0, 0 },
	}
end
P.shrug = function(t) -- "no way": the head shaking, the hands open
	local w = sin(t * 9)
	return {
		Waist = { -4, 0, 0 }, Neck = { 2, 26 * w, 0 },
		LS = { 26, 0, -34 }, LE = { 96, 0, 0 }, LW = { 0, 0, -30 }, RS = { 26, 0, 34 }, RE = { 96, 0, 0 }, RW = { 0, 0, 30 },
	}
end
P.anxious = function(t) -- leaning in, fists tight, shifting weight
	local b = sin(t * 6)
	return {
		Off = { 0, -0.1, 0 }, Root = { 0, 0, 2.5 * b }, Waist = { -14, 0, 0 }, Neck = { 12, 0, 0 },
		LS = { 40, 0, 8 }, LE = { 112, 0, 0 }, RS = { 40, 0, -8 }, RE = { 112, 0, 0 },
		LH = { 12, 0, -4 }, LK = { -24, 0, 0 }, RH = { 12, 0, 4 }, RK = { -24, 0, 0 },
	}
end
P.handsOnHead = function(t) -- "we are done for"
	local b = sin(t * 4.4)
	return {
		Root = { 0, 0, 3 * b }, Waist = { 8, 8 * b, 0 }, Neck = { 14, 0, 0 },
		LS = { 158, 0, 30 }, LE = { 132, 0, 0 }, RS = { 158, 0, -30 }, RE = { 132, 0, 0 },
		LH = { 4, 0, -5 }, RH = { 4, 0, 5 },
	}
end
P.biteNails = function(t) -- both hands at the mouth, knees knocking
	local b = sin(t * 17)
	return {
		Off = { 0, -0.14, 0 }, Waist = { -8, 0, 0 }, Neck = { -4, 0, 0 },
		LS = { 78, 0, 24 }, LE = { 128, 0, 0 }, RS = { 78, 0, -24 }, RE = { 128, 0, 0 },
		LH = { 14, 0, 6 + 3 * b }, LK = { -28, 0, 0 }, RH = { 14, 0, -6 - 3 * b }, RK = { -28, 0, 0 },
	}
end

-- the deadline
P.chin = function(t) -- thinking: a hand at the chin, the other arm across
	local b = sin(t * 2.4)
	return {
		Waist = { -4, -6, 0 }, Neck = { -8 + 3 * b, 0, 6 },
		RS = { 62, 0, -22 }, RE = { 128, 0, 0 }, LS = { 44, 0, 34 }, LE = { 96, 0, 0 },
	}
end
P.watch = function(t) -- looking at the wrist, tapping a foot
	local b = max(0, sin(t * 11))
	return {
		Waist = { -6, 8, 0 }, Neck = { -22, 14, 0 },
		LS = { 74, 0, 20 }, LE = { 92, 0, 0 }, RS = { 30, 0, -24 }, RE = { 116, 0, 0 },
		RH = { 14, 0, 6 }, RK = { -6, 0, 0 }, RA = { -16 * b, 0, 0 },
	}
end
P.armsCrossed = function(t)
	local b = sin(t * 2.2)
	return {
		Waist = { 4 + b, 0, 0 }, Neck = { -6, 0, 0 },
		LS = { 58, 0, 36 }, LE = { 100, 0, 0 }, RS = { 54, 0, -36 }, RE = { 104, 0, 0 },
		LH = { 0, 0, -7 }, RH = { 0, 0, 7 },
	}
end
P.gulp = function(t) -- everybody shrinks
	local j = math.exp(-t * 5)
	return {
		Off = { 0, -0.2 + 0.2 * j, 0 }, Waist = { -10, 0, 0 }, Neck = { -12, 0, 0 },
		LS = { 22, 0, -22 }, LE = { 70, 0, 0 }, RS = { 22, 0, 22 }, RE = { 70, 0, 0 },
		LH = { 14, 0, 4 }, LK = { -30, 0, 0 }, RH = { 14, 0, -4 }, RK = { -30, 0, 0 },
	}
end

-- the plan
P.idea = function(t) -- the finger up
	local j = math.exp(-t * 6)
	return {
		Off = { 0, 0.22 * j, 0 }, Waist = { 8, 0, 0 }, Neck = { 12, 0, 0 },
		RS = { 176, 0, 6 }, RE = { 6, 0, 0 }, LS = { 14, 0, -20 }, LE = { 40, 0, 0 },
	}
end
P.point = function(t) -- the arm straight at the machine, the other hand on the hip
	local b = sin(t * 12) * math.exp(-t * 3)
	return {
		Off = { 0, -0.06, 0 }, Waist = { -8, 0, 0 }, Neck = { 6, 0, 0 },
		RS = { 92 + 6 * b, 0, 4 }, RE = { 4, 0, 0 }, LS = { 18, 0, -40 }, LE = { 96, 0, 0 },
		LH = { 10, 0, -8 }, LK = { -14, 0, 0 }, RH = { -8, 0, 8 }, RK = { -6, 0, 0 },
	}
end
P.windup = function() -- the bundle far back
	return {
		Off = { 0, -0.16, 0 }, Root = { 6, 0, 0 }, Waist = { 12, -34, 0 }, Neck = { 0, 30, 0 },
		RS = { -62, 0, 26 }, RE = { 64, 0, 0 }, LS = { 84, 0, -8 }, LE = { 10, 0, 0 },
		LH = { 34, 0, -4 }, LK = { -30, 0, 0 }, RH = { -22, 0, 6 }, RK = { -26, 0, 0 },
	}
end
P.throw = function() -- and it flies
	return {
		Off = { 0, -0.1, 0 }, Root = { -10, 0, 0 }, Waist = { -18, 30, 0 }, Neck = { 12, -20, 0 },
		RS = { 118, 0, -6 }, RE = { 6, 0, 0 }, LS = { -30, 0, -14 }, LE = { 30, 0, 0 },
		LH = { -16, 0, -4 }, LK = { -12, 0, 0 }, RH = { 36, 0, 6 }, RK = { -40, 0, 0 },
	}
end

-- ready
P.hips = function(t) -- fists on the hips, chest out
	local b = sin(t * 2.4)
	return {
		Waist = { 8 + b, 0, 0 }, Neck = { 4, 0, 0 },
		LS = { 10, 0, -44 }, LE = { 104, 0, 0 }, LW = { 0, 0, 30 }, RS = { 10, 0, 44 }, RE = { 104, 0, 0 }, RW = { 0, 0, -30 },
		LH = { 0, 0, -11 }, RH = { 0, 0, 11 },
	}
end
P.flex = function(t) -- both arms flexed
	local b = sin(t * 7) * 6
	return {
		Waist = { 6, 0, 0 }, Neck = { 8, 0, 0 },
		LS = { 0, 0, -96 }, LE = { 112 + b, 0, 0 }, RS = { 0, 0, 96 }, RE = { 112 + b, 0, 0 },
		LH = { 0, 0, -13 }, RH = { 0, 0, 13 }, Off = { 0, -0.05, 0 },
	}
end
P.salute = function(t) -- a hand at the brow, bouncing on the toes
	local h = abs(sin(t * 6))
	return {
		Off = { 0, 0.14 * h, 0 }, Waist = { 4, 0, 0 }, Neck = { 6, 0, 0 },
		RS = { 132, 0, 30 }, RE = { 124, 0, 0 }, LS = { 6, 0, -8 }, LE = { 8, 0, 0 },
	}
end
P.knuckles = function(t) -- fist into the palm
	local b = max(0, sin(t * 6.5))
	return {
		Waist = { -6, 0, 0 }, Neck = { 2, 0, 0 },
		LS = { 56, 0, 26 + 8 * b }, LE = { 96, 0, 0 }, RS = { 56, 0, -26 - 8 * b }, RE = { 96, 0, 0 },
		LH = { 0, 0, -9 }, RH = { 0, 0, 9 },
	}
end

-- ===== second pass (user 2026-11-18): the duct, the falls, the bulkhead =====
P.slide = function(t) -- down the duct on the back, feet first, arms up
	local w = sin(t * 30) * 5
	return {
		Off = { 0, -1.75, 0 }, Root = { 62, 0, 0 }, Waist = { -24, 0, 0 }, Neck = { -26, 0, 0 },
		LH = { 30, 0, -5 }, LK = { -14, 0, 0 }, RH = { 36, 0, 5 }, RK = { -22, 0, 0 },
		LS = { 160 + w, 0, -26 }, LE = { 14, 0, 0 }, RS = { 160 - w, 0, 26 }, RE = { 14, 0, 0 },
	}
end
P.fall = function(t) -- in the air: arms and legs flailing
	local w = sin(t * 26)
	return {
		Root = { 12, 0, 6 * w }, Waist = { 6, 0, 0 }, Neck = { 12, 0, 0 },
		LS = { 150 + 22 * w, 0, -42 }, LE = { 22, 0, 0 }, RS = { 150 - 22 * w, 0, 42 }, RE = { 22, 0, 0 },
		LH = { 42 + 26 * w, 0, -8 }, LK = { -62, 0, 0 }, RH = { 42 - 26 * w, 0, 8 }, RK = { -62, 0, 0 },
	}
end
P.land = function(t) -- a deep squash with the hands toward the floor, then up again
	local k = math.exp(-t * 4.5)
	return {
		Off = { 0, -1.5 * k, 0 }, Root = { -8 * k, 0, 0 }, Waist = { -32 * k, 0, 0 }, Neck = { 18 * k, 0, 0 },
		LH = { 95 * k, 0, -10 }, LK = { -120 * k, 0, 0 }, RH = { 95 * k, 0, 10 }, RK = { -120 * k, 0, 0 }, LA = { 25 * k, 0, 0 }, RA = { 25 * k, 0, 0 },
		LS = { 34 * k + 4, 0, -34 * k - 6 }, LE = { 16, 0, 0 }, RS = { 34 * k + 4, 0, 34 * k + 6 }, RE = { 16, 0, 0 },
	}
end
P.faceplant = function(t) -- flat on the face, one leg twitching
	local w = max(0, sin(t * 10))
	return {
		Off = { 0, -2.35, 1.3 }, Root = { -88, 0, 0 }, Neck = { 26, 0, 0 },
		LS = { 168, 0, -34 }, LE = { 12, 0, 0 }, RS = { 168, 0, 34 }, RE = { 12, 0, 0 },
		LH = { 0, 0, -9 }, LK = { -(10 + 55 * w), 0, 0 }, RH = { 0, 0, 9 }, RK = { -10, 0, 0 },
	}
end
P.dizzy = function(t) -- up again, swaying, a hand on the head
	local w, c = sin(t * 5), cos(t * 5)
	return {
		Root = { 4 * c, 0, 7 * w }, Waist = { 6 * w, 0, 6 * c }, Neck = { 0, 0, 13 * w },
		RS = { 150, 0, 30 }, RE = { 132, 0, 0 }, LS = { 12, 0, -22 }, LE = { 22, 0, 0 },
		LH = { 4, 0, -7 }, RH = { 4, 0, 7 },
	}
end
P.jawDrop = function(t) -- stunned: leaning in with the arms hanging, then both hands to the cheeks
	local k = IntroRig.smooth((t - 0.45) / 0.3)
	local b = sin(t * 3)
	return {
		Off = { 0, -0.1 + 0.1 * k, 0 }, Waist = { -14 + 22 * k + b, 0, 0 }, Neck = { 22, 0, 0 },
		LS = { 10 + 98 * k, 0, -8 + 32 * k }, LE = { 10 + 122 * k, 0, 0 }, RS = { 10 + 98 * k, 0, 8 - 32 * k }, RE = { 10 + 122 * k, 0, 0 },
		LH = { 6, 0, -5 }, LK = { -10, 0, 0 }, RH = { 6, 0, 5 }, RK = { -10, 0, 0 },
	}
end
P.reachUp = function() -- on tiptoe, both hands under the bulkhead
	return {
		Off = { 0, 0.16, 0 }, Waist = { 6, 0, 0 }, Neck = { 30, 0, 0 },
		LS = { 172, 0, -8 }, LE = { 6, 0, 0 }, RS = { 172, 0, 8 }, RE = { 6, 0, 0 }, LA = { -28, 0, 0 }, RA = { -28, 0, 0 },
	}
end
P.push = function(t) -- heaving it up: shaking, knees pumping
	local sh = sin(t * 60) * 1.8
	local p = abs(sin(t * 9))
	return {
		Off = { 0, 0.08 + 0.16 * p, 0 }, Root = { sh * 0.4, 0, sh * 0.5 }, Waist = { 10, sh, 0 }, Neck = { 34, 0, sh },
		LS = { 168 + sh, 0, -10 }, LE = { 26 - 22 * p, 0, 0 }, RS = { 168 - sh, 0, 10 }, RE = { 26 - 22 * p, 0, 0 },
		LH = { 14 - 12 * p, 0, -6 }, LK = { -28 + 26 * p, 0, 0 }, RH = { 14 - 12 * p, 0, 6 }, RK = { -28 + 26 * p, 0, 0 },
	}
end
P.hang = function(t) -- hanging from the bulkhead, legs kicking
	local w, c = sin(t * 13), cos(t * 13)
	return {
		Root = { 6 * w, 0, 5 * c }, Waist = { 8, 0, 0 }, Neck = { 28, 0, 0 },
		LS = { 176, 0, -6 }, LE = { 4, 0, 0 }, RS = { 176, 0, 6 }, RE = { 4, 0, 0 },
		LH = { 30 + 40 * w, 0, -6 }, LK = { -50 - 30 * w, 0, 0 }, RH = { 30 - 40 * w, 0, 6 }, RK = { -50 + 30 * w, 0, 0 },
	}
end
P.fallBack = function(t) -- slipping off: on the back in the air
	local w = sin(t * 30) * 8
	return {
		Root = { 68, 0, 0 }, Waist = { -10, 0, 0 }, Neck = { -22, 0, 0 },
		LS = { 122 + w, 0, -52 }, LE = { 30, 0, 0 }, RS = { 122 - w, 0, 52 }, RE = { 30, 0, 0 },
		LH = { 70, 0, -10 }, LK = { -40, 0, 0 }, RH = { 50, 0, 10 }, RK = { -62, 0, 0 },
	}
end
P.sitDazed = function(t) -- sitting on the floor, legs out, the head rolling
	local w = sin(t * 4.5)
	return {
		Off = { 0, -1.75, 0 }, Root = { 14, 0, 0 }, Waist = { -10, 6 * w, 0 }, Neck = { -8, 0, 15 * w },
		LH = { 78, 0, -15 }, LK = { -8, 0, 0 }, RH = { 78, 0, 15 }, RK = { -8, 0, 0 },
		LS = { -34, 0, -26 }, LE = { 22, 0, 0 }, RS = { -34, 0, 26 }, RE = { 22, 0, 0 },
	}
end

return IntroRig
