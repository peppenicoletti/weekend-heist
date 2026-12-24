--!strict
-- EndingScene (Agent B, 2026-11-18, record B-2026-11-18-victory-cutscene): the choreography of the victory cutscene: where
-- the four robbers and the two police officers are, which way they face, what they do and where they look at every
-- moment, and the camera of every shot. Everything is a function of the scene's time t, like A's IntroScene, whose track
-- format and reader (IntroScene.actorAt) it uses as they are.
-- Actors: 1 leader, 2 muscle, 3 brain, 4 rookie (the intro's seats), 5 officer A (asks), 6 officer B (waves them out).
-- Places are floor points (x, z); north is -Z. The vault's floor is free: the heist is won, the mountain is gone.
-- Where: the crew waits under its sealed air duct (A's Map/VaultDucts/West); the police come and go through the west
-- GUARD ACCESS door (A's Map/RaidArea/GuardDoorWest) and its guard room (user 2026-11-18).
-- The ending's own poses are added to IntroRig.Poses under names starting with "end" (nothing of the intro is changed).
-- Shot starts are in EndingConfig.Shots; this file must agree with them.

local Intro = script.Parent.Parent:WaitForChild("Intro")
local IntroRig = require(Intro:WaitForChild("IntroRig"))
local IntroScene = require(Intro:WaitForChild("IntroScene"))
local EndingConfig = require(script.Parent:WaitForChild("EndingConfig"))

local EndingScene = {}

local V = Vector3.new
local function G(x: number, z: number): Vector3
	return V(x, 0, z)
end
local sin, cos, abs, max = math.sin, math.cos, math.abs, math.max

EndingScene.Actors = 6
EndingScene.Cops = { [5] = "PoliceMale", [6] = "PoliceFemale" } -- ReplicatedStorage.Assets.Events (the raid's police)

-- ===== the ending's poses (axes as in IntroRig: +x a limb forward / a torso back, +y left, +z the right side out) =====
local P = IntroRig.Poses
local WALK_STRIDE = 4.3 -- studs for one full cycle (two steps)
local function walk(ph: number): IntroRig.Pose
	local s, c = sin(ph), cos(ph)
	local liftL, liftR = max(0, c), max(0, -c)
	return {
		Off = { 0, -0.04 + 0.06 * abs(s), 0 },
		Waist = { -3, -5 * s, 0 }, Neck = { 3, 0, 0 },
		LS = { -30 * s, 0, -6 }, LE = { 20 + 12 * max(0, -s), 0, 0 },
		RS = { 30 * s, 0, 6 }, RE = { 20 + 12 * max(0, s), 0, 0 },
		LH = { 30 * s, 0, 0 }, LK = { -(8 + 44 * liftL), 0, 0 },
		RH = { -30 * s, 0, 0 }, RK = { -(8 + 44 * liftR), 0, 0 },
	}
end
P.endWipe = function(t) -- the forearm across the brow: "phew"
	local w = sin(t * 5)
	return { Waist = { 5, 0, 0 }, Neck = { 12, -6 * w, 0 }, RS = { 150, 0, 26 + 12 * w }, RE = { 112, 0, 0 }, LS = { 6, 0, -8 }, LE = { 14, 0, 0 } }
end
P.endSigh = function(t) -- hands on the knees, then up with the head back: a big sigh
	local b = sin(t * 2.4)
	local bent: IntroRig.Pose = {
		Off = { 0, -0.18, 0 }, Waist = { -34 + 3 * b, 0, 0 }, Neck = { -10, 0, 0 },
		LS = { 38, 0, -8 }, LE = { 14, 0, 0 }, RS = { 38, 0, 8 }, RE = { 14, 0, 0 },
		LH = { 26, 0, -3 }, LK = { -34, 0, 0 }, RH = { 26, 0, 3 }, RK = { -34, 0, 0 }, LA = { 10, 0, 0 }, RA = { 10, 0, 0 },
	}
	local tall: IntroRig.Pose = { Waist = { 6, 0, 0 }, Neck = { 18, 0, 0 }, LS = { 2, 0, -10 }, LE = { 8, 0, 0 }, RS = { 2, 0, 10 }, RE = { 8, 0, 0 } }
	return IntroRig.blend(bent, tall, IntroRig.smooth((t - 1.1) / 0.7))
end
P.endInnocent = function(t, a) -- hands behind the back, rocking on the heels, eyes on the ceiling (a = phase offset)
	local ph = (a :: number?) or 0
	local r = sin(t * 2.6 + ph)
	return {
		Off = { 0, 0.03 * abs(r), 0 }, Root = { 0, 0, 2.5 * r }, Waist = { 4, 0, 0 }, Neck = { 16, 22 * sin(t * 1.5 + ph), 0 },
		LS = { -24, 0, 12 }, LE = { 28, 0, 0 }, RS = { -24, 0, -12 }, RE = { 28, 0, 0 },
		LA = { -6 * max(0, r), 0, 0 }, RA = { -6 * max(0, r), 0, 0 },
	}
end
P.endNod = function(t) -- a very quick nod: "yes, yes, locked in"
	local p = P.endInnocent(t, 3.1)
	p.Neck = { 6 + 15 * sin(t * 17), 0, 0 }
	return p
end
P.endWho = function(t) -- "who, us?": the shoulders up, the palms out
	local b = sin(t * 3)
	return {
		Off = { 0, 0.02 * b, 0 }, Waist = { 3, 0, 0 }, Neck = { 6, 0, 8 + 3 * b },
		LS = { 28, 0, -38 }, LE = { 96, 0, 0 }, LW = { -20, 0, 0 }, RS = { 28, 0, 38 }, RE = { 96, 0, 0 }, RW = { -20, 0, 0 },
	}
end
P.endSneakyPump = function(t) -- a small fist pump at the hip, behind the officers' backs
	local k = sin(t * 13)
	return {
		Off = { 0, -0.1 + 0.03 * abs(k), 0 }, Waist = { -8, 10, 0 }, Neck = { 8, -14, 0 },
		RS = { 18, 0, 10 }, RE = { 118 + 22 * k, 0, 0 }, LS = { -12, 0, -8 }, LE = { 30, 0, 0 },
		LH = { 10, 0, -3 }, LK = { -22, 0, 0 }, RH = { 10, 0, 3 }, RK = { -22, 0, 0 },
	}
end
P.endThumb = function(t) -- the arm up toward the others: "we did it"
	local b = sin(t * 6)
	return {
		Off = { 0, 0.04 * abs(b), 0 }, Waist = { 4, 0, 0 }, Neck = { 6, 0, 0 },
		RS = { 118 + 5 * b, 0, 16 }, RE = { 34, 0, 0 }, RW = { -30, 0, 0 }, LS = { -6, 0, -10 }, LE = { 36, 0, 0 },
	}
end
P.endCopAsk = function(t) -- an open hand toward the crew, a fist on the hip
	local b = sin(t * 2.5)
	return { Waist = { -6, 0, 0 }, Neck = { 4, 0, 6 }, RS = { 62 + 4 * b, 0, 12 }, RE = { 38, 0, 0 }, RW = { -25, 0, 0 }, LS = { 8, 0, -22 }, LE = { 84, 0, 0 } }
end
P.endCopThumb = function(t) -- the thumb over the shoulder: "this way out"
	local j = sin(t * 9)
	return { Waist = { 2, 12, 0 }, Neck = { 4, 20, 0 }, RS = { 150, 0, 30 }, RE = { 125 + 14 * j, 0, 0 }, LS = { 6, 0, -8 }, LE = { 16, 0, 0 } }
end

-- ===== the tracks =====
-- Move: { from time, to time, from place, to place } (walking is added here, see actorAt); Face: { time, a place | degrees
-- (0 = north, 90 = west), seconds to turn }; Pose: { time, pose name, seconds to get into it, argument? }; Look: { time, a
-- point | false, seconds }.
-- the crew waits under its sealed air duct, at the vault's front west corner (A's Map/VaultDucts/West).
-- (B, 2026-12-01, record B-2026-12-01-trailer-v2-intro-crew-fix, user: "si vedono 2 player overlappati a destra") a
-- staggered row seen from the Rescue camera at (-21, -20.8): the four sit 7 degrees apart (front row x -41.5, back row
-- x -46), so no robber stands behind another; before, two pairs were on almost the same line of sight.
local S1, S2, S3, S4 = G(-41.5, -17.0), G(-46.0, -25.4), G(-46.0, -19.3), G(-41.5, -22.1)
local DUCT = V(-51, 8.8, -22) -- the bulkhead
local VAULT = G(-20, -40) -- the empty vault, from where the crew stands
local COPS = G(-32.75, -20.75) -- where the officers stop
local CREW = V(-44, 4.6, -21.5) -- the crew's heads, for the officers' eyes
-- (B, 2026-11-21, record B-2026-11-21-casino-vertical-layout) the guard door moved with the vertical layout: every
-- raid corridor point below is 56 east and 56 south of where it was (the west door is at x -54, z 126)
-- (A, 2026-12-20, record A-2026-12-20-map-light-layout) layout B: the hall is 6 narrower a side, the west guard door is at
-- x -48: every raid corridor point below is 6 east of where it was
local CAM4 = V(-26, 7.8, 126.5) -- the last shot's camera
local HALL = G(-36, 126) -- the hall, seen from the guard room

function EndingScene.tracks(): { IntroScene.Track }
	local T: { IntroScene.Track } = {}
	-- 1: the leader. Last out; turns back with the arm up.
	-- (B, 2026-12-01) the walk-out lanes are 3 studs apart across the 14-stud door (z 121.5 / 124.5 / 127.5 / 130.5)
	T[1] = {
		Move = { { 0, 0, S1, S1 }, { 10.0, 12.4, G(-30.5, 130.2), G(-44.5, 130.4) }, { 13.75, 14.9, G(-44.5, 130.4), G(-53.5, 129.8) } },
		Face = { { 0, VAULT, 0 }, { 2.0, G(-51, -22), 0.25 }, { 4.6, COPS, 0 }, { 12.4, G(-26, 126.5), 0.3 } },
		Pose = {
			{ 0, "hips", 0 }, { 1.95, "startle", 0.1 }, { 2.5, "chin", 0.3 }, { 4.6, "startle", 0 }, { 5.3, "endInnocent", 0.3, 0 }, { 7.1, "endWho", 0.25 },
			{ 8.1, "endInnocent", 0.3, 0 }, { 9.3, "idle", 0.25 }, { 12.4, "pump", 0.25 }, { 13.7, "idle", 0.2 },
		},
		Look = {
			{ 0.3, V(-10, 4, -70), 0.5 }, { 1.2, V(-25, 3, -45), 0.5 }, { 2.0, DUCT, 0.15 }, { 4.6, false, 0 },
			{ 9.3, V(-46.0, 4.7, -19.3), 0.2 }, { 10.0, false, 0 }, { 12.45, CAM4, 0.2 }, { 13.7, false, 0.2 },
		},
	}
	-- 2: the muscle. Wipes his brow.
	T[2] = {
		Move = { { 0, 0, S2, S2 }, { 10.0, 13.9, G(-35.5, 127.4), G(-53.0, 127.6) } },
		Face = { { 0, VAULT, 0 }, { 2.05, G(-51, -22), 0.25 }, { 4.6, COPS, 0 } },
		Pose = { { 0, "endWipe", 0 }, { 1.95, "startle", 0.1 }, { 2.6, "idle", 0.3 }, { 4.6, "startle", 0 }, { 5.25, "endInnocent", 0.3, 1.3 }, { 9.4, "idle", 0.3 } },
		Look = { { 2.0, DUCT, 0.15 }, { 4.6, false, 0 }, { 9.35, V(-41.5, 4.6, -22.1), 0.25 }, { 10.0, false, 0 } },
	}
	-- 3: the brain. Looks over the empty vault; trades a look with the leader.
	T[3] = {
		Move = { { 0, 0, S3, S3 }, { 10.0, 13.5, G(-37.0, 124.4), G(-54.2, 124.6) } },
		Face = { { 0, VAULT, 0 }, { 2.1, G(-51, -22), 0.25 }, { 4.6, COPS, 0 } },
		Pose = { { 0, "armsCrossed", 0 }, { 1.95, "startle", 0.1 }, { 2.55, "shrug", 0.3 }, { 4.6, "startle", 0 }, { 5.35, "endInnocent", 0.3, 2.2 }, { 9.3, "idle", 0.25 } },
		Look = {
			{ 0.3, V(-30, 5, -85), 0.45 }, { 1.2, V(10, 5, -60), 0.5 }, { 2.0, DUCT, 0.15 }, { 4.6, false, 0 },
			{ 9.3, V(-41.5, 4.7, -17.0), 0.2 }, { 10.0, false, 0 },
		},
	}
	-- 4: the rookie. The big sigh, the quick nod, the little fist pump.
	T[4] = {
		Move = { { 0, 0, S4, S4 }, { 10.0, 14.3, G(-33.5, 121.6), G(-50.8, 121.4) } },
		Face = { { 0, VAULT, 0 }, { 2.15, G(-51, -22), 0.25 }, { 4.6, COPS, 0 } },
		Pose = {
			{ 0, "endSigh", 0 }, { 1.95, "startle", 0.1 }, { 2.6, "idle", 0.3 }, { 4.6, "startle", 0 }, { 5.5, "endInnocent", 0.3, 3.1 }, { 6.9, "endNod", 0.12 },
			{ 7.9, "endInnocent", 0.25, 3.1 }, { 9.2, "endSneakyPump", 0.18 }, { 10.0, "idle", 0 },
		},
		Look = { { 2.0, DUCT, 0.15 }, { 4.6, false, 0 } },
	}
	-- 5: officer A. Through the GUARD ACCESS door; looks over the empty vault, then asks.
	T[5] = {
		Move = {
			{ 3.6, 4.6, G(-55.5, 124.6), G(-44.5, 124.8) }, { 4.6, 5.7, G(-25.5, -14.0), G(-33.0, -16.2) },
			{ 8.9, 10.0, G(-33.0, -16.2), G(-26.5, -14.6) }, { 10.0, 12.7, G(-41.5, 123.0), G(-57.0, 122.8) },
		},
		Face = { { 0, -90, 0 }, { 5.7, G(-44, -21), 0.25 }, { 12.8, HALL, 0.35 } }, -- at the end: back to the crew
		Pose = { { 0, "idle", 0 }, { 5.7, "hips", 0.3 }, { 6.0, "endCopAsk", 0.3 }, { 7.5, "hips", 0.3 }, { 8.8, "idle", 0.2 } },
		Look = { { 5.0, V(-30, 5, -90), 0.35 }, { 5.55, V(20, 5, -70), 0.4 }, { 6.0, CREW, 0.25 }, { 8.85, false, 0.2 } },
	}
	-- 6: officer B. Waves them along and shows the way.
	T[6] = {
		Move = {
			{ 3.75, 4.6, G(-57.0, 127.6), G(-46.0, 127.4) }, { 4.6, 5.9, G(-25.0, -27.2), G(-32.5, -25.3) },
			{ 9.1, 10.0, G(-32.5, -25.3), G(-26.0, -26.8) }, { 10.0, 13.0, G(-40.0, 129.0), G(-56.0, 129.2) },
		},
		Face = { { 0, -90, 0 }, { 5.9, G(-44, -22), 0.25 }, { 13.1, HALL, 0.35 } },
		Pose = { { 0, "idle", 0 }, { 7.55, "beckon", 0.25 }, { 8.45, "endCopThumb", 0.25 }, { 9.1, "idle", 0.2 }, { 13.2, "beckon", 0.3 } },
		Look = { { 6.0, V(-10, 5, -90), 0.4 }, { 6.8, CREW, 0.3 }, { 9.1, false, 0.2 } },
	}
	-- the walking directions join the facing keys (as in IntroScene.tracks), with two additions: a walk that starts on a
	-- cut (the actor is somewhere else at once) faces its way at once, and an actor keeps the walk's direction on arrival
	-- (a place key reads as "north" once the actor stands on it)
	for _, tr in T do
		local all: { { any } } = table.clone(tr.Face)
		local at: Vector3 = tr.Move[1][3]
		for _, s in tr.Move do
			if s[2] > s[1] then
				local from, to = s[3] :: Vector3, s[4] :: Vector3
				local heading = math.deg(math.atan2(-(to.X - from.X), -(to.Z - from.Z)))
				table.insert(all, { s[1] + 0.0005, heading, if (from - at).Magnitude > 1 then 0 else 0.2 })
				table.insert(all, { s[2] - 0.0005, heading, 0 })
			end
			at = s[4]
		end
		table.sort(all, function(a, b)
			return a[1] < b[1]
		end)
		tr.FaceAll = all
	end
	return T
end

-- is this actor walking at t: how far into the stretch (studs) and how far from its nearest end (seconds)
local function walking(tr: IntroScene.Track, t: number): (boolean, number, number)
	for _, s in tr.Move do
		if t < s[1] then
			break
		end
		if t < s[2] then
			local a = (t - s[1]) / (s[2] - s[1])
			local e = a + (IntroRig.smooth(a) - a) * 0.5 -- IntroScene's own easing
			return true, ((s[4] :: Vector3) - (s[3] :: Vector3)).Magnitude * e, math.min(t - s[1], s[2] - t)
		end
	end
	return false, 0, 0
end

-- an actor's place (floor point), facing (radians) and pose at time t. eye = the head's height over the floor point.
function EndingScene.actorAt(tr: IntroScene.Track, t: number, index: number, eye: number): (Vector3, number, IntroRig.Pose)
	local pos, yaw, pose = IntroScene.actorAt(tr, t, index, eye)
	local on, dist, edge = walking(tr, t)
	if on then
		pose = IntroRig.blend(pose, walk(dist / WALK_STRIDE * 2 * math.pi + index * 1.7), IntroRig.smooth(edge / 0.16))
	end
	return pos, yaw, pose
end

-- ===== the camera: A at the shot's first frame, B at its last; { position, aim, field of view } =====
EndingScene.Shots = {
	Empty = { A = { V(-8, 14, -62), V(-44, 5, -24), 62 }, B = { V(-22, 8, -36), V(-48, 7, -22), 50 }, Ease = "smooth", Grade = "Calm" },
	Door = { A = { V(-28, 5.0, 123.5), V(-48.5, 6.0, 126), 52 }, B = { V(-26.5, 4.8, 123.8), V(-48.5, 5.6, 126), 50 }, Ease = "out", Grade = "Door" },
	Rescue = { A = { V(-21.0, 7.2, -20.8), V(-44, 4.4, -21.4), 54 }, B = { V(-19.8, 6.8, -20.8), V(-44, 4.5, -21.4), 52 }, Ease = "smooth", Grade = "Calm" },
	Out = { A = { V(-22, 8.5, 126.3), V(-48.5, 4.6, 126), 50 }, B = { V(-28, 7.4, 126.6), V(-49, 4.8, 126.4), 48 }, Ease = "smooth", Grade = "Warm" },
} :: { [string]: any }

-- a ColorCorrection look for each kind of shot: calm and warm, never the raids' red
EndingScene.Grades = {
	Calm = { Brightness = -0.04, Contrast = 0.06, Saturation = -0.02, Tint = Color3.fromRGB(255, 247, 232) },
	Door = { Brightness = -0.13, Contrast = 0.12, Saturation = -0.05, Tint = Color3.fromRGB(255, 238, 214) },
	Warm = { Brightness = -0.07, Contrast = 0.1, Saturation = 0.08, Tint = Color3.fromRGB(255, 240, 212) },
} :: { [string]: any }

-- the shot at time t: its name, its definition and how far through it we are (0..1)
function EndingScene.shotAt(t: number): (string, any, number)
	local list = EndingConfig.Shots
	local k = 1
	for i, s in list do
		if (s[1] :: number) <= t then
			k = i
		else
			break
		end
	end
	local from = list[k][1] :: number
	local to = if list[k + 1] then list[k + 1][1] :: number else EndingConfig.Length
	local name = list[k][2] :: string
	return name, EndingScene.Shots[name], math.clamp((t - from) / math.max(0.01, to - from), 0, 1)
end

-- camera position, aim, field of view and the shot's name
function EndingScene.cameraAt(t: number): (Vector3, Vector3, number, string)
	local name, shot, x = EndingScene.shotAt(t)
	local e = x
	if shot.Ease == "smooth" then
		e = IntroRig.smooth(x)
	elseif shot.Ease == "out" then
		e = 1 - (1 - x) ^ 3
	end
	local a, b = shot.A, shot.B
	return (a[1] :: Vector3):Lerp(b[1], e), (a[2] :: Vector3):Lerp(b[2], e), a[3] + (b[3] - a[3]) * e, name
end

return EndingScene
