--!strict
-- HandRig (Agent B, 2026-11-21, record B-2026-11-21-first-person-hands): the first-person hands of the Hand, the tools and
-- the weapons.
-- Third version, same day (user, with a screenshot of another game's smooth hand with a gold watch: "vedi il modello qua
-- affianco com'e dettagliato ... miglioriamo questa mano"; answers: upload a Blender model, a fixed skin colour, a gold
-- watch and a sleeve). The hand is now a skinned mesh: ReplicatedStorage/Assets/HandView/HandR (with the watch) and HandL,
-- built by WeekendHeist/tools/hand_viewmodel.py (model asset 93380742002801). Each has 16 Bones under its Root part, one
-- per frame of this rig; every frame the bones are placed on the frames, so the skin bends smoothly. The sleeve is still
-- made of Parts. The poses, the hand space and the functions are the ones of the earlier versions, so the grips and the
-- animations did not change. (The Parts-only versions are in ServerStorage/B_Backups/FirstPersonHands_2026-11-21.)
-- Hand space: the palm's centre is the origin, -Z is where open fingers point, +Y is the back of the hand. On the right
-- hand the thumb is on -X; the left hand is the mirror (side = -1).
-- Pose: 13 numbers, degrees: index, middle, ring, pinky as { knuckle curl, second curl } (8; the fingertip's joint
-- follows the second), then the thumb's yaw out, pitch toward the palm, bend of its tip, roll under the palm, and the
-- fingers' fan.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HandRig = {}

export type Pose = { number }
export type Rig = any

HandRig.Poses = {
	Open = { 6, 8, 4, 8, 6, 10, 10, 12, 48, 0, 8, 0, 9 },
	Relaxed = { 22, 30, 28, 36, 32, 40, 38, 44, 34, 14, 22, 10, 4 },
	Reach = { 10, 16, 8, 14, 10, 16, 14, 20, 52, 4, 10, 0, 10 }, -- open, about to close on the cash
	Fist = { 84, 96, 86, 98, 86, 98, 86, 96, 8, 46, 58, 34, 0 },
	Stick = { 72, 84, 74, 86, 76, 88, 78, 88, 10, 40, 46, 30, 0 }, -- round a thin handle
	Bar = { 70, 80, 72, 82, 72, 82, 72, 80, 14, 52, 40, 46, 0 }, -- round a bar under the palm
	Cup = { 26, 30, 28, 32, 28, 32, 30, 34, 40, 10, 20, 6, 6 }, -- palm up, something resting in it
	Pinch = { 6, 6, 5, 6, 6, 6, 8, 8, 20, 44, 22, 20, 4 }, -- a disc held up: the fingers flat behind it, the thumb in front
	Toss = { 2, 4, 0, 4, 2, 4, 4, 6, 50, -6, 4, 0, 12 }, -- flicked open
	Hold = { 50, 64, 52, 66, 54, 68, 56, 68, 26, 34, 28, 16, 2 }, -- round a bundle of cash lying across the palm
} :: { [string]: Pose }

-- the model's rest pose (hand_viewmodel.py REST) and its sizes: keep these in step with that script
local REST: Pose = { 0, 0, 0, 0, 0, 0, 0, 0, 45, 0, 0, 0, 10 }
local D = 0.40 -- the palm's depth
local FINGER_X = { -0.153, -0.051, 0.051, 0.153 } -- index .. pinky (right hand)
local L1 = { 0.160, 0.175, 0.160, 0.130 }
local L2 = { 0.105, 0.118, 0.105, 0.086 }
local CURL2, CURL3 = 0.86, 0.6 -- the second and third joints, as shares of the pose's second curl
local THUMB_J = 0.16 -- from the thumb's base to its joint
local BONES = { "Palm", "Index1", "Index2", "Index3", "Middle1", "Middle2", "Middle3", "Ring1", "Ring2", "Ring3", "Pinky1", "Pinky2", "Pinky3", "Thumb1", "Thumb2", "Forearm" }
local F_PALM, F_THUMB, F_ARM = 1, 14, 16
local HALF_PI = math.pi / 2
local rad = math.rad
HandRig.SleeveLength = 1.15
-- the tint over the skin's texture (Mesh.Skin, a SurfaceAppearance: a MeshPart's own Color does not tint its texture).
-- Under the vault's strong light the plain texture went pale.
HandRig.Tint = Color3.fromRGB(190, 170, 160)

-- the 16 frames of a pose, into frames
-- k: the hand's scale
local function solve(frames: { CFrame }, palm: CFrame, pose: Pose, s: number, arm: CFrame, k: number)
	frames[F_PALM] = palm
	local fan = pose[13]
	for i = 1, 4 do
		local x = FINGER_X[i] * s
		local second = pose[i * 2]
		local a = palm * CFrame.new(x * k, 0, (-D / 2 + 0.02) * k) * CFrame.Angles(0, -rad(fan) * (x / 0.153), 0) * CFrame.Angles(-rad(pose[i * 2 - 1]), 0, 0)
		local b = a * CFrame.new(0, 0, -L1[i] * k) * CFrame.Angles(-rad(second * CURL2), 0, 0)
		local f = 2 + (i - 1) * 3
		frames[f] = a
		frames[f + 1] = b
		frames[f + 2] = b * CFrame.new(0, 0, -L2[i] * k) * CFrame.Angles(-rad(second * CURL3), 0, 0)
	end
	local thumb = palm * CFrame.new(-0.2 * s * k, -0.012 * k, 0.035 * k) * CFrame.Angles(0, rad(pose[9]) * s, 0) * CFrame.Angles(0, 0, rad(pose[12]) * s) * CFrame.Angles(-rad(pose[10]), 0, 0)
	frames[F_THUMB] = thumb
	frames[F_THUMB + 1] = thumb * CFrame.new(0, 0, -THUMB_J * k) * CFrame.Angles(-rad(pose[11]), -rad(pose[11]) * 0.45 * s, 0)
	frames[F_ARM] = arm
end

local function sleevePart(model: Model, name: string, kind: string, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if kind == "Ball" then
		p.Shape = Enum.PartType.Ball
	elseif kind == "Cyl" then
		p.Shape = Enum.PartType.Cylinder -- its axis is the Part's X
	elseif kind == "Egg" then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere -- an ellipsoid of the Part's size
		mesh.Parent = p
	end
	p.Size = size
	p.Parent = model
	return p
end

-- scale: 1 for the Hand and the tools; smaller for the weapons' small viewmodels
function HandRig.new(side: number, parent: Instance, scale: number?): Rig
	local s = if side > 0 then 1 else -1
	local k = scale or 1
	local source = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("HandView"):WaitForChild(if s > 0 then "HandR" else "HandL") :: Model
	local model = source:Clone()
	model.Name = if s > 0 then "WH_HandViewR" else "WH_HandViewL"
	model.Parent = parent
	if k ~= 1 then
		model:ScaleTo(k) -- the mesh and its bones
	end
	local root = model:WaitForChild("Root") :: BasePart
	local mesh = model:WaitForChild("Mesh") :: MeshPart
	root.Anchored = true
	local skin = mesh:FindFirstChild("Skin")
	if skin and skin:IsA("SurfaceAppearance") then
		skin.Color = HandRig.Tint
	end
	local prefix = if s > 0 then "R_" else "L_" -- the bones keep their imported names: the mesh binds them by name

	-- the model's own rest pose: the palm's frame from three bones' places, then where every bone is in its rig frame
	local bones: { Bone } = {}
	for i, name in BONES do
		bones[i] = root:WaitForChild(prefix .. name) :: Bone
	end
	local origin = bones[F_PALM].WorldPosition
	local z = (bones[F_ARM].WorldPosition - origin).Unit
	local x = ((root:WaitForChild(prefix .. "Pinky1") :: Bone).WorldPosition - (root:WaitForChild(prefix .. "Index1") :: Bone).WorldPosition).Unit * s
	local y = z:Cross(x).Unit
	x = y:Cross(z).Unit
	local palmRest = CFrame.fromMatrix(origin, x, y, z)
	local rest = table.create(16, CFrame.identity)
	solve(rest, palmRest, REST, s, palmRest * CFrame.new(0, 0, D / 2 * k) * CFrame.Angles(0, math.pi, 0), k)
	local offsets: { CFrame } = {}
	for i = 1, 16 do
		offsets[i] = rest[i]:ToObjectSpace(bones[i].WorldCFrame)
	end
	local rootOffset = palmRest:ToObjectSpace(root.CFrame)

	-- the sleeve (arm frame: -Z runs to the elbow): shirt cuff, jacket cuff with a gold button, the sleeve
	local list: { BasePart } = {}
	local locals: { CFrame } = {}
	local groups: { [string]: { BasePart } } = { Shirt = {}, Cuff = {}, Button = {}, Sleeve = {} }
	local function add(name: string, kind: string, size: Vector3, cf: CFrame, group: string): Part
		local p = sleevePart(model, name, kind, size)
		table.insert(list, p)
		table.insert(locals, cf)
		table.insert(groups[group], p)
		return p
	end
	add("Shirt", "Egg", Vector3.new(0.39, 0.25, 0.13) * k, CFrame.new(0, -0.004 * k, -0.325 * k), "Shirt")
	add("Cuff", "Egg", Vector3.new(0.45, 0.31, 0.2) * k, CFrame.new(0, -0.004 * k, -0.43 * k), "Cuff")
	add("Button", "Ball", Vector3.one * 0.055 * k, CFrame.new(0.21 * s * k, 0.03 * k, -0.43 * k), "Button")
	local sleeve = add("Sleeve", "Block", Vector3.new(0.12, 0.27, 1), CFrame.new(), "Sleeve")
	local sleeveL = add("SleeveL", "Cyl", Vector3.new(1, 0.27, 0.27), CFrame.new(), "Sleeve")
	local sleeveR = add("SleeveR", "Cyl", Vector3.new(1, 0.27, 0.27), CFrame.new(), "Sleeve")
	for _, p in groups.Button do
		p.Material = Enum.Material.Metal
	end
	local rig = {
		Scale = k,
		Model = model, Side = s, Root = root, Mesh = mesh, Bones = bones, Offsets = offsets, RootOffset = rootOffset,
		Pose = table.clone(HandRig.Poses.Relaxed), Shown = true, Frames = table.create(16, CFrame.identity),
		List = list, LocalOf = locals, CFs = table.create(#list, CFrame.identity), Groups = groups,
		SleeveParts = { sleeve, sleeveL, sleeveR }, SleeveLength = -1, SleeveAt = #list - 2,
	}
	HandRig.setColors(rig, nil, Color3.fromRGB(34, 32, 42))
	return rig
end

-- the skin has its own colours (texture); only the sleeve's colour is set. skin is kept for the callers of the first
-- versions and is not used.
function HandRig.setColors(rig: Rig, _skin: Color3?, sleeve: Color3)
	for _, p in rig.Groups.Shirt do
		p.Color = Color3.fromRGB(196, 198, 208) -- white under the game's light
	end
	for _, p in rig.Groups.Cuff do
		p.Color = sleeve:Lerp(Color3.new(1, 1, 1), 0.1)
	end
	for _, p in rig.Groups.Button do
		p.Color = Color3.fromRGB(226, 172, 62)
	end
	for _, p in rig.Groups.Sleeve do
		p.Color = sleeve
	end
end

-- the first versions took the avatar's skin colour; the model has a fixed one (user 2026-11-21)
function HandRig.skinOf(_character: Model?): Color3?
	return nil
end

-- palm: the palm's CFrame in the world; target: the pose to ease to (rate per second; 0 or nil = at once); elbow: where
-- the sleeve runs to, in the world
function HandRig.update(rig: Rig, palm: CFrame, target: Pose, elbow: Vector3, dt: number, rate: number?, sleeveLength: number?)
	local pose = rig.Pose
	local k = if rate and rate > 0 then 1 - math.exp(-rate * dt) else 1
	for i = 1, 13 do
		pose[i] += ((target[i] or 0) - pose[i]) * k
	end
	local s = rig.Side
	local ks = rig.Scale
	-- the arm: from the palm's heel toward the elbow
	local wrist = (palm * CFrame.new(0, 0, D / 2 * ks)).Position
	local dir = elbow - wrist
	if dir.Magnitude < 0.05 then
		dir = palm.LookVector * -1
	end
	local arm = CFrame.lookAt(wrist, wrist + dir, palm.UpVector)
	local frames = rig.Frames
	solve(frames, palm, pose, s, arm, ks)
	-- the bones, in the root's space
	local rootCF = palm * rig.RootOffset
	rig.Root.CFrame = rootCF
	local bones, offsets = rig.Bones, rig.Offsets
	for i = 1, 16 do
		bones[i].CFrame = rootCF:ToObjectSpace(frames[i] * offsets[i])
	end
	-- the sleeve
	local length = sleeveLength or HandRig.SleeveLength
	if rig.SleeveLength ~= length then
		rig.SleeveLength = length
		local sp = rig.SleeveParts
		sp[1].Size = Vector3.new(0.12 * ks, 0.27 * ks, length)
		sp[2].Size = Vector3.new(length, 0.27 * ks, 0.27 * ks)
		sp[3].Size = Vector3.new(length, 0.27 * ks, 0.27 * ks)
		local at = rig.SleeveAt
		local z = -0.49 * ks - length / 2
		rig.LocalOf[at] = CFrame.new(0, -0.004 * ks, z)
		rig.LocalOf[at + 1] = CFrame.new(-0.058 * ks, -0.004 * ks, z) * CFrame.Angles(0, HALF_PI, 0)
		rig.LocalOf[at + 2] = CFrame.new(0.058 * ks, -0.004 * ks, z) * CFrame.Angles(0, HALF_PI, 0)
	end
	local cfs, localOf = rig.CFs, rig.LocalOf
	for i = 1, #cfs do
		cfs[i] = arm * localOf[i]
	end
	workspace:BulkMoveTo(rig.List, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	rig.Shown = true
end

-- only the cuff and the sleeve show (the Jackpot Gauntlet is the hand itself)
function HandRig.sleeveOnly(rig: Rig, on: boolean)
	rig.Mesh.Transparency = if on then 1 else 0
	for _, p in rig.Groups.Shirt do
		p.Transparency = if on then 1 else 0
	end
end

-- out of sight without destroying it (far below the camera)
function HandRig.hide(rig: Rig, camera: Camera)
	if rig.Shown then
		rig.Shown = false
		local away = camera.CFrame * CFrame.new(0, -60, 0)
		rig.Root.CFrame = away
		local cfs = rig.CFs
		for i = 1, #cfs do
			cfs[i] = away
		end
		workspace:BulkMoveTo(rig.List, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function HandRig.destroy(rig: Rig)
	rig.Model:Destroy()
end

return HandRig
