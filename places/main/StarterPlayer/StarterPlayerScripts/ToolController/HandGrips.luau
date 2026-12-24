--!strict
-- HandGrips (Agent B, 2026-11-21, record B-2026-11-21-first-person-hands): where the first-person hand sits on each tool
-- and how its fingers hold it (HandRig poses). CF is the palm's CFrame in the tool viewmodel's own space (its pivot is
-- the Handle; sizes at ToolController's VIEW_SCALE 0.48). Elbow is in camera space: where the sleeve runs to. Length is
-- the sleeve's length (long enough to leave the screen). The left hand of a second die / chip is the mirror of the
-- right one (HandGrips.mirror).
-- Kinds of hold:
--   fist: round a handle that points forward: palm to the left, thumb on top, the handle through the fist;
--   bar: over a bar that runs left to right: palm down, fingers round it;
--   cup: palm up under something; pinch: a disc held up between the thumb and the fingers.

local rad = math.rad

export type Grip = { Side: number, CF: CFrame, Pose: string, Elbow: Vector3?, Length: number?, SleeveOnly: boolean? }

local HandGrips = {}

local function fist(point: Vector3, roll: number?): CFrame
	return CFrame.new(point + Vector3.new(0.105, 0, 0.06)) * CFrame.Angles(0, 0, -rad(roll or 70))
end
-- the hand is turned 38 degrees (fingers a little to the left, wrist to the right), so the arm leaves toward the right
-- edge and its cuff does not cover the hand
local function bar(point: Vector3, yaw: number?): CFrame
	return CFrame.new(point) * CFrame.Angles(0, rad((yaw or 0) + 38), 0) * CFrame.new(0, 0.115, 0.13)
end

HandGrips.Elbow = Vector3.new(1.5, -1.65, -0.3) -- camera space, right arm (the left one mirrors X)

-- How much bigger the tools and the weapons are in first person, with the hand that holds them (user 2026-11-21: "rendi
-- i tool piu grandi perche sono troppo piccoli da vedere anche da mobile", "e anche le armi"). The grips below are
-- written at size 1; the controllers scale the viewmodel, the grip's place and the hand by the same factor, so the
-- hold stays exact. The bare hand is not scaled.
HandGrips.ToolBoost = 1.4
HandGrips.WeaponBoost = 1.3

-- a grip's CFrame at a size: the same turn, the place scaled
function HandGrips.scaled(cf: CFrame, k: number): CFrame
	return cf.Rotation + cf.Position * k
end

HandGrips.Tools = {
	CroupierPaddle = { { Side = 1, CF = fist(Vector3.new(0, 0, 0.02)), Pose = "Stick" } },
	CashBucket = { { Side = 1, CF = bar(Vector3.new(0, 0, 0)), Pose = "Bar", Elbow = Vector3.new(2.5, -1.0, -1.9), Length = 1.8 } },
	LuckyDie = { { Side = 1, CF = CFrame.new(0, -0.115, -0.22) * CFrame.Angles(0, 0, math.pi), Pose = "Cup", Elbow = Vector3.new(1.6, -1.8, -0.6), Length = 1.6 } },
	BillRake = { { Side = 1, CF = fist(Vector3.new(0, 0, -0.2)), Pose = "Stick", Length = 1.6 } },
	BillVacuum = { { Side = 1, CF = fist(Vector3.new(0, -0.3, 0.1), 82), Pose = "Stick", Elbow = Vector3.new(1.5, -1.9, -0.7), Length = 1.8 } }, -- its pistol grip, under the body
	BandMagnet = { { Side = 1, CF = bar(Vector3.new(0, 0, 0)), Pose = "Bar", Elbow = Vector3.new(3.4, -0.7, -1.6), Length = 4.2 } }, -- far out (z -3.1): a long sleeve to the right edge
	IndustrialVacuum = { { Side = 1, CF = bar(Vector3.new(0.09, 0, 0.03), -9), -- (2026-11-21) on the bar's right end, so the nozzle shows
		 Pose = "Bar", Elbow = Vector3.new(2.3, -1.1, -1.3), Length = 1.6 } },
	-- the gauntlet is the hand: only the sleeve behind it
	JackpotGauntlet = { { Side = 1, CF = CFrame.new(0, 0.03, 0.02), Pose = "Fist", SleeveOnly = true, Elbow = Vector3.new(1.5, -1.9, -0.5), Length = 1.6 } },
	-- the hand is under the chip: it stands on the finger roots, the fingers behind it, the thumb in front
	DominoChip = { { Side = 1, CF = CFrame.fromMatrix(Vector3.new(0.02, -0.31, -0.445), Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0)), Pose = "Pinch", Elbow = Vector3.new(1.5, -1.9, -0.7), Length = 1.6 } },
} :: { [string]: { Grip } }

-- ===== weapons (WeaponController; user 2026-11-21: "aggiungi la mano anche con le animazioni delle armi") =====
-- The weapons' viewmodels are small (scale 0.5), so their hand is smaller too. CF is in the weapon viewmodel's pivot
-- space. onAxis: a fist round a handle: point on the handle's axis, head = the axis's direction on the thumb's side,
-- back = where the back of the hand faces, r = the handle's radius.
HandGrips.WeaponScale = 0.72
local function onAxis(point: Vector3, head: Vector3, back: Vector3, r: number): CFrame
	local k = HandGrips.WeaponScale
	local x = -head.Unit
	local y = (back - x * back:Dot(x)).Unit
	local z = x:Cross(y)
	return CFrame.fromMatrix(point + y * (0.072 * k + r) + z * (0.11 * k), x, y, z)
end
HandGrips.Weapons = {
	BaseballBat = { CF = onAxis(Vector3.new(0, 0, -0.02), Vector3.new(0, 0, -1), Vector3.new(0.8, 0.6, 0), 0.055), Pose = "Stick", Length = 1.6 },
	CasinoPistol = { CF = onAxis(Vector3.new(0, -0.12, 0.03), Vector3.new(0, 1, 0), Vector3.new(1, 0, 0), 0.07), Pose = "Stick", Length = 1.6 },
	RoyalFlush = { CF = onAxis(Vector3.new(0, -0.1, 0.035), Vector3.new(0, 0.956, -0.292), Vector3.new(1, 0, 0), 0.07), Pose = "Stick", Length = 1.6 },
	-- the card fan: the hand under it, the fingers up behind the cards, the thumb in front
	CardFan = { CF = CFrame.fromMatrix(Vector3.new(0.01, -0.1, -0.07), Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0)), Pose = "Pinch", Length = 1.6 },
} :: { [string]: { CF: CFrame, Pose: string, Length: number?, Elbow: Vector3? } }

-- the bare Hand: camera space
-- A grab (user 2026-11-21: "che sia evidente il fatto che viene raccolto, non una smorfia"): the open hand lunges to the
-- cash, closes on a bundle, lifts it palm up into view, then tucks it down into the bag and comes back empty.
HandGrips.Bare = {
	-- large in the lower right, the back of the hand and the watch toward the eyes, the fingers toward the middle (user
	-- 2026-11-21, after another game's hand)
	Rest = CFrame.new(0.4, -0.4, -1.3) * CFrame.Angles(rad(-8), rad(52), 0) * CFrame.Angles(0, 0, rad(-4)),
	Elbow = Vector3.new(1.75, -1.3, 0.3),
	GrabTime = 0.78, -- s at most; shorter with a quicker grab (ToolController: 70% of the cooldown)
	-- palm up and tilted toward the eyes, the bundle across it
	Show = CFrame.new(0.4, -0.52, -1.5) * CFrame.Angles(rad(32), rad(20), 0) * CFrame.Angles(0, 0, rad(-158)),
	-- below the view, toward the bag at the hip
	Stash = CFrame.new(0.95, -1.75, -1.25) * CFrame.Angles(rad(10), rad(10), 0) * CFrame.Angles(0, 0, rad(-120)),
	CashLength = 0.62, -- the bundle's long side in the hand
	CashAt = Vector3.new(0, -0.075, -0.1), -- where it touches the palm (hand space)
}

-- the bare hand at rest is alive (user 2026-11-21: "ha anche un'animazione quando e in idle"): it breathes, the
-- fingers roll slowly one after the other, the thumb sways, and every few seconds the fingers drum once.
-- t: seconds; base: the resting pose. Returns an offset for the palm (in the palm's own space) and the pose.
local idlePose: { number } = table.create(13, 0)
function HandGrips.idle(t: number, base: { number }): (CFrame, { number })
	local cycle = t % 6.5
	local drum = if cycle < 1.3 then math.sin(cycle / 1.3 * math.pi) ^ 2 else 0
	for i = 1, 4 do
		local wave = math.sin(t * 1.9 - i * 0.6)
		local tap = drum * math.max(0, math.sin(cycle * 9.5 - i * 1.15))
		idlePose[i * 2 - 1] = base[i * 2 - 1] + 6 * wave + 16 * tap
		idlePose[i * 2] = base[i * 2] + 8 * wave + 10 * tap
	end
	idlePose[9] = base[9] + 5 * math.sin(t * 1.3)
	idlePose[10] = base[10] + 3 * math.sin(t * 1.7 + 1)
	idlePose[11] = base[11] + 4 * math.sin(t * 1.5 + 2)
	idlePose[12] = base[12]
	idlePose[13] = base[13] + 1.5 * math.sin(t * 0.9)
	local offset = CFrame.new(0, 0.014 * math.sin(t * 1.6), 0.008 * math.sin(t * 0.8))
		* CFrame.Angles(rad(1.8) * math.sin(t * 1.1), rad(1.4) * math.sin(t * 0.8 + 1), rad(2.2) * math.sin(t * 0.9 + 2))
	return offset, idlePose
end

local function smooth(x: number): number
	return x * x * (3 - 2 * x)
end

-- u: 0..1 through the grab; dir: toward the cash, camera space (unit). Returns the palm's CFrame (camera space), the
-- pose's name, and the bundle's size in the hand (0 = none, 1 = full).
function HandGrips.grab(u: number, dir: Vector3): (CFrame, string, number)
	-- (Agent A, 2026-11-27, tools quality pass, user OK "Sì, entrambi": blind reviewers read the old far lunge as a wave,
	-- with a tiny hand at the end of a long sleeve) a short scoop that stays big in view: the hand cocks up, dips into
	-- the pile just in front, the fist closes on a bundle with a short hold, lifts it palm up into view with an
	-- overshoot, shows it, then tucks it into the bag and comes back empty. Same phases' share of the grab as before.
	local B = HandGrips.Bare
	local cock = B.Rest * CFrame.new(0, 0.1, 0.12) * CFrame.Angles(rad(12), 0, 0)
	local reach = CFrame.new(math.clamp(0.25 + dir.X * 0.6, -0.15, 0.6), math.clamp(-0.6 + dir.Y * 0.5, -0.85, -0.35), -1.85)
		* CFrame.Angles(rad(-38), rad(14), 0) * CFrame.Angles(0, 0, rad(-12))
	local clutch = reach * CFrame.new(0, -0.06, -0.06)
	if u < 0.12 then
		-- cock: up and back, fingers open
		local x = u / 0.12
		return B.Rest:Lerp(cock, 1 - (1 - x) ^ 2), "Reach", 0
	elseif u < 0.26 then
		-- dip into the pile, accelerating
		local x = (u - 0.12) / 0.14
		return cock:Lerp(reach, x * x * x), "Reach", 0
	elseif u < 0.36 then
		-- the fist closes on a bundle and holds
		local x = (u - 0.26) / 0.1
		return reach:Lerp(clutch, smooth(x)), "Hold", if x > 0.3 then 1 else 0
	elseif u < 0.6 then
		-- lift it palm up into view, a little past the place and back
		local x = (u - 0.36) / 0.24
		local c = 1.9
		local k = 1 + (c + 1) * (x - 1) ^ 3 + c * (x - 1) ^ 2
		return clutch:Lerp(B.Show, k), "Hold", 1
	elseif u < 0.74 then
		-- show it: a small bounce in the hand
		local x = (u - 0.6) / 0.14
		return B.Show * CFrame.new(0, -math.sin(x * math.pi) * 0.04, 0), "Hold", 1
	elseif u < 0.88 then
		-- into the bag
		local x = (u - 0.74) / 0.14
		return B.Show:Lerp(B.Stash, x * x), "Hold", 1
	end
	-- back, empty
	local x = (u - 0.88) / 0.12
	return B.Stash:Lerp(B.Rest, 1 - (1 - x) ^ 2), "Relaxed", 0
end

-- the same hold for the left hand: mirrored across the tool's X
function HandGrips.mirror(g: Grip): Grip
	local p = g.CF.Position
	local x, y, z = g.CF.XVector, g.CF.YVector, g.CF.ZVector
	local cf = CFrame.fromMatrix(Vector3.new(-p.X, p.Y, p.Z), Vector3.new(x.X, -x.Y, -x.Z), Vector3.new(-y.X, y.Y, y.Z), Vector3.new(-z.X, z.Y, z.Z))
	local e = g.Elbow
	return { Side = -g.Side, CF = cf, Pose = g.Pose, Elbow = if e then Vector3.new(-e.X, e.Y, e.Z) else nil, Length = g.Length, SleeveOnly = g.SleeveOnly }
end

return HandGrips
