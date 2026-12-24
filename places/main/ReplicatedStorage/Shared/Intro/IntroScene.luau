--!strict
-- IntroScene (Agent A, 2026-11-18): the choreography of the intro story cutscene: where each of the four robbers is, which
-- way they face, what they do, where they look and what pops over their head at every moment, and the camera of every shot.
-- Everything is a function of the scene's time t (seconds), so any frame can be drawn from t alone.
-- Seats (fixed roles): 1 leader (first out, waves them in), 2 muscle (the bulkhead), 3 brain (the idea, the throw), 4 rookie
-- (the face plant, the bundle, the biggest reactions).
-- Second pass (user 2026-11-18): the crew comes in through an air duct high on the vault's west wall (Map/VaultDucts/West)
-- and that duct is what gets sealed; wider shots; livelier poses; a symbol over the head for what a face can't show.
-- Places are (x, height over the floor, z): the height is 0 on the floor, 6.1 on the duct's sill. The floor's own height
-- is found by IntroCutscene. Shot starts are in IntroConfig.Shots; this file must agree with them.

local IntroConfig = require(script.Parent:WaitForChild("IntroConfig"))
local IntroRig = require(script.Parent:WaitForChild("IntroRig"))

local IntroScene = {}

local V = Vector3.new
local function G(x: number, z: number): Vector3
	return V(x, 0, z)
end

export type Track = {
	Move: { { any } }, -- { from time, to time, from place, to place, gait?, "drop"? }  (equal times = already there at the cut)
	Face: { { any } }, -- { time, a place to face | degrees (0 = north, 90 = west, -90 = east), seconds to turn }
	Pose: { { any } }, -- { time, pose name, seconds to get into it, argument? }
	Look: { { any } }, -- { time, a point to look at | false, seconds }
	Emote: { { any } }, -- { from, to, symbol }: what pops over the head
	FaceAll: { { any } }?, -- built: Face plus the walking directions
}

local STRIDE = { sneak = 2.5, run = 4.6 } -- studs for one full cycle (two steps)
local SILL = 6.1 -- the duct's sill over the vault floor
local VENT = V(-51.6, 9, -22) -- the duct's mouth
local MOUNT = V(-6, 16, -58) -- up the money mountain
local CARD = V(-27, 12.5, -21.9) -- where the calendar card is for the crew (up, toward the camera)
-- (A, 2026-12-20, record A-2026-12-20-map-light-layout) layout B: the burn machine and its dais are 8 south: every
-- point at the machine below is 8 south of where it was
local MACHINE = V(0, 6, 30)
local BRAIN = V(-9.0, 6.4, 37.2) -- the brain's head at the machine
local DOWN = V(-47.6, 1.4, -22) -- the muscle on the floor

-- slots: where the four stand at the start of the game (the real characters' places)
function IntroScene.tracks(slots: { Vector3 }): { Track }
	local T: { Track } = {}
	-- 1: the leader
	T[1] = {
		Move = {
			{ 0.9, 1.25, V(-55.5, SILL, -22), V(-51.0, SILL, -22), "slide" },
			{ 1.25, 1.62, V(-51.0, SILL, -22), V(-46.6, 0, -22), "fall", "drop" },
			{ 2.0, 2.45, G(-46.6, -22), G(-44.0, -17.8), "sneak" },
			{ 4.2, 4.2, G(-40.6, -25.6), G(-40.6, -25.6) },
			{ 9.0, 9.0, G(-30, -30), G(-30, -30) },
			{ 10.7, 11.5, G(-33.5, -30.5), G(-44.0, -25.5), "run" },
			{ 14.0, 14.0, G(-46.4, -23.8), G(-46.4, -23.8) },
			{ 21.0, 21.0, G(-12.6, 38.4), G(-12.6, 38.4) },
			{ 25.0, 25.0, slots[1], slots[1] },
		},
		Face = {
			{ 0, -90, 0 },
			{ 2.45, G(-38, -30), 0.2 },
			{ 2.95, G(-51.4, -22), 0.22 },
			{ 4.2, G(0, -62), 0 },
			{ 6.6, G(-38.2, -23.5), 0.3 },
			{ 8.72, G(-52, -22), 0.22 },
			{ 9.0, G(-52, -22), 0 },
			{ 11.5, G(-52, -22), 0.2 },
			{ 14.0, -90, 0 },
			{ 21.0, G(-6, 28), 0 },
			{ 22.3, G(-2, 30), 0.3 },
			{ 25.0, 0, 0 },
		},
		Pose = {
			{ 0, "slide", 0 },
			{ 1.62, "land", 0.05 },
			{ 2.45, "peek", 0.2 },
			{ 2.95, "beckon", 0.2 },
			{ 4.2, "jawDrop", 0 },
			{ 5.5, "wow", 0.25 },
			{ 6.6, "pump", 0.25 },
			{ 8.6, "startle", 0.1 },
			{ 9.0, "idle", 0 },
			{ 11.5, "anxious", 0.2 },
			{ 12.5, "handsOnHead", 0.25 },
			{ 14.0, "chin", 0 },
			{ 15.5, "gulp", 0.14 },
			{ 16.3, "chin", 0.4 },
			{ 17.2, "armsCrossed", 0.35 },
			{ 18.55, "gulp", 0.2 },
			{ 21.0, "armsCrossed", 0 },
			{ 23.95, "wow", 0.2 },
			{ 24.4, "pump", 0.25 },
			{ 25.0, "idle", 0 },
			{ 25.2, "knuckles", 0.25 },
			{ 26.6, "hips", 0.3 },
		},
		Look = {
			{ 2.5, V(-40, 4, -8), 0.16 },
			{ 2.72, V(-38, 4, -40), 0.2 },
			{ 2.95, VENT, 0.2 },
			{ 4.2, MOUNT, 0 },
			{ 6.6, false, 0.2 },
			{ 12.4, DOWN, 0.2 },
			{ 13.3, false, 0.3 },
			{ 15.5, CARD, 0.15 },
			{ 16.3, false, 0.3 },
			{ 17.4, V(-46.4, 4.6, -20.2), 0.3 },
			{ 18.5, false, 0.2 },
			{ 21.0, BRAIN, 0 },
			{ 22.3, MACHINE, 0.3 },
			{ 25.0, false, 0 },
		},
		Emote = {
			{ 2.5, 2.95, "\u{1F440}" },
			{ 4.35, 5.4, "\u{1F911}" },
			{ 8.65, 9.0, "\u{2757}" },
			{ 12.45, 13.3, "\u{1F62C}" },
			{ 15.55, 16.6, "\u{1F631}" },
			{ 17.3, 18.4, "\u{23F3}" },
			{ 24.0, 24.9, "\u{1F525}" },
			{ 26.7, 29.4, "\u{1F60E}" },
		},
	}
	-- 2: the muscle
	T[2] = {
		Move = {
			{ 2.35, 2.7, V(-57.5, SILL, -22), V(-51.0, SILL, -22), "slide" },
			{ 2.7, 3.08, V(-51.0, SILL, -22), V(-46.4, 0, -23.0), "fall", "drop" },
			{ 3.45, 3.95, G(-46.4, -23.0), G(-46.6, -28.4), "sneak" },
			{ 4.2, 4.2, G(-38.2, -23.5), G(-38.2, -23.5) },
			{ 9.0, 9.0, G(-34, -33), G(-34, -33) },
			{ 9.75, 10.6, G(-38.0, -27.5), G(-49.9, -22.0), "run" },
			{ 11.72, 11.92, G(-49.9, -22.0), V(-50.3, 3.7, -22.0), "hang" },
			{ 12.35, 12.62, V(-50.3, 3.7, -22.0), V(-47.4, 0, -22.0), "fallBack", "drop" },
			{ 14.0, 14.0, G(-46.4, -27.4), G(-46.4, -27.4) },
			{ 21.0, 21.0, G(-16.0, 37.6), G(-16.0, 37.6) },
			{ 25.0, 25.0, slots[2], slots[2] },
		},
		Face = {
			{ 0, -90, 0 },
			{ 3.95, G(-30, -30), 0.2 },
			{ 4.2, G(0, -62), 0 },
			{ 6.6, G(-44, -14), 0.3 },
			{ 8.72, G(-52, -22), 0.22 },
			{ 9.0, G(-52, -22), 0 },
			{ 10.6, 90, 0.12 },
			{ 11.72, 90, 0 },
			{ 12.35, 90, 0 },
			{ 14.0, -90, 0 },
			{ 21.0, G(-10, 28), 0 },
			{ 22.3, G(-2, 30), 0.3 },
			{ 25.0, 0, 0 },
		},
		Pose = {
			{ 0, "slide", 0 },
			{ 3.08, "land", 0.05 },
			{ 3.95, "hips", 0.25 },
			{ 4.2, "jawDrop", 0 },
			{ 5.5, "wow", 0.25 },
			{ 6.6, "cheer", 0.25 },
			{ 8.6, "startle", 0.1 },
			{ 9.0, "idle", 0 },
			{ 10.6, "reachUp", 0.15 },
			{ 11.0, "push", 0.15 },
			{ 11.92, "hang", 0.04 },
			{ 12.62, "sitDazed", 0.05 },
			{ 14.0, "slump", 0 },
			{ 15.5, "gulp", 0.14 },
			{ 16.3, "slump", 0.4 },
			{ 18.55, "gulp", 0.2 },
			{ 21.0, "hips", 0 },
			{ 23.95, "wow", 0.2 },
			{ 24.35, "cheer", 0.25 },
			{ 25.0, "idle", 0 },
			{ 25.4, "flex", 0.25 },
		},
		Look = {
			{ 4.2, MOUNT, 0 },
			{ 6.6, false, 0.2 },
			{ 15.5, CARD, 0.15 },
			{ 16.3, false, 0.3 },
			{ 21.0, BRAIN, 0 },
			{ 22.3, MACHINE, 0.3 },
			{ 25.0, false, 0 },
		},
		Emote = {
			{ 3.1, 3.7, "\u{1F4A5}" },
			{ 4.4, 5.4, "\u{1F911}" },
			{ 6.7, 8.4, "\u{1F389}" },
			{ 8.65, 9.0, "\u{2757}" },
			{ 11.05, 11.7, "\u{1F4A2}" },
			{ 11.95, 12.3, "\u{1F4A6}" },
			{ 12.66, 13.9, "\u{1F4AB}" },
			{ 15.55, 16.6, "\u{1F631}" },
			{ 24.35, 24.9, "\u{1F525}" },
			{ 25.5, 29.4, "\u{1F4AA}" },
		},
	}
	-- 3: the brain
	T[3] = {
		Move = {
			{ 2.82, 3.2, V(-59.5, SILL, -22), V(-51.0, SILL, -22), "slide" },
			{ 3.2, 3.58, V(-51.0, SILL, -22), V(-46.5, 0, -21.2), "fall", "drop" },
			{ 3.9, 4.2, G(-46.5, -21.2), G(-44.8, -19.6), "sneak" },
			{ 4.2, 4.2, G(-35.8, -21.5), G(-35.8, -21.5) },
			{ 9.0, 9.0, G(-32, -36), G(-32, -36) },
			{ 10.9, 11.7, G(-32.0, -32.5), G(-41.5, -28.5), "run" },
			{ 14.0, 14.0, G(-46.4, -20.2), G(-46.4, -20.2) },
			{ 21.0, 21.0, G(-9.0, 37.2), G(-9.0, 37.2) },
			{ 25.0, 25.0, slots[3], slots[3] },
		},
		Face = {
			{ 0, -90, 0 },
			{ 4.2, G(0, -62), 0 },
			{ 7.4, G(-23.0, -25.0), 0.3 },
			{ 8.72, G(-52, -22), 0.22 },
			{ 9.0, G(-52, -22), 0 },
			{ 11.7, G(-52, -22), 0.2 },
			{ 14.0, -90, 0 },
			{ 21.0, G(-3.0, 29.5), 0 },
			{ 22.4, G(-8.0, 30), 0.2 },
			{ 25.0, 0, 0 },
		},
		Pose = {
			{ 0, "slide", 0 },
			{ 3.58, "land", 0.05 },
			{ 4.2, "jawDrop", 0 },
			{ 5.5, "wow", 0.25 },
			{ 6.7, "handsOnHead", 0.3 },
			{ 7.4, "cheer", 0.25, 1.3 },
			{ 8.6, "startle", 0.1 },
			{ 9.0, "idle", 0 },
			{ 11.7, "anxious", 0.2 },
			{ 12.5, "handsOnHead", 0.25 },
			{ 14.0, "watch", 0 },
			{ 15.5, "gulp", 0.14 },
			{ 16.3, "watch", 0.4 },
			{ 17.3, "anxious", 0.3 },
			{ 18.55, "gulp", 0.2 },
			{ 19.0, "chin", 0.2 },
			{ 19.55, "idea", 0.16 },
			{ 21.0, "point", 0.22 },
			{ 22.4, "windup", 0.24 },
			{ 22.75, "throw", 0.12 },
			{ 23.4, "point", 0.3 },
			{ 23.95, "pump", 0.25 },
			{ 25.0, "idle", 0 },
			{ 25.6, "armsCrossed", 0.25 },
		},
		Look = {
			{ 4.2, MOUNT, 0 },
			{ 6.7, false, 0.2 },
			{ 12.4, DOWN, 0.2 },
			{ 13.3, false, 0.3 },
			{ 15.5, CARD, 0.15 },
			{ 16.3, false, 0.3 },
			{ 19.15, MACHINE, 0.3 },
			{ 21.0, false, 0 },
			{ 21.7, V(-12.6, 6.4, 38.4), 0.25 },
			{ 22.3, false, 0.2 },
		},
		Emote = {
			{ 4.45, 5.4, "\u{1F911}" },
			{ 8.65, 9.0, "\u{2753}" },
			{ 12.5, 13.3, "\u{1F62C}" },
			{ 15.55, 16.6, "\u{1F631}" },
			{ 17.3, 18.4, "\u{1F630}" },
			{ 19.05, 19.5, "\u{1F914}" },
			{ 19.55, 20.0, "\u{1F4A1}" },
			{ 22.8, 23.7, "\u{1F4B8}" },
			{ 25.7, 29.4, "\u{1F60F}" },
		},
	}
	-- 4: the rookie
	T[4] = {
		Move = {
			{ 3.3, 3.7, V(-61.0, SILL, -22), V(-51.0, SILL, -22), "slide" },
			{ 3.7, 4.08, V(-51.0, SILL, -22), V(-46.2, 0, -22.4), "fall", "drop" },
			{ 4.2, 4.2, G(-33.4, -19.4), G(-33.4, -19.4) },
			{ 6.3, 7.0, G(-33.4, -19.4), G(-23.0, -25.0), "run" },
			{ 9.0, 9.0, G(-30, -38), G(-30, -38) },
			{ 11.1, 11.9, G(-41.5, -8.0), G(-46.5, -15.5), "run" },
			{ 14.0, 14.0, G(-46.4, -16.6), G(-46.4, -16.6) },
			{ 21.0, 21.0, G(-6.0, 39.0), G(-6.0, 39.0) },
			{ 25.0, 25.0, slots[4], slots[4] },
		},
		Face = {
			{ 0, -90, 0 },
			{ 4.2, G(0, -62), 0 },
			{ 7.55, G(-43.5, -14.9), 0.3 },
			{ 8.72, G(-52, -22), 0.22 },
			{ 9.0, G(-52, -22), 0 },
			{ 11.9, G(-52, -22), 0.2 },
			{ 14.0, -90, 0 },
			{ 21.0, G(-4, 28), 0 },
			{ 22.3, G(-2, 30), 0.3 },
			{ 25.0, 0, 0 },
		},
		Pose = {
			{ 0, "slide", 0 },
			{ 4.08, "faceplant", 0.04 },
			{ 4.2, "dizzy", 0 },
			{ 4.9, "jawDrop", 0.25 },
			{ 5.5, "wow", 0.25 },
			{ 7.05, "crouchGrab", 0.2 },
			{ 7.55, "holdUp", 0.22 },
			{ 8.6, "startle", 0.1 },
			{ 9.0, "idle", 0 },
			{ 11.9, "startle", 0.15 },
			{ 12.6, "biteNails", 0.3 },
			{ 14.0, "handsOnHead", 0 },
			{ 15.5, "gulp", 0.14 },
			{ 16.3, "biteNails", 0.4 },
			{ 18.55, "gulp", 0.2 },
			{ 21.0, "idle", 0 },
			{ 23.95, "wow", 0.2 },
			{ 24.3, "cheer", 0.25, 2.1 },
			{ 25.0, "idle", 0 },
			{ 25.8, "salute", 0.25 },
		},
		Look = {
			{ 4.9, MOUNT, 0.25 },
			{ 6.3, false, 0.1 },
			{ 15.5, CARD, 0.15 },
			{ 16.3, false, 0.3 },
			{ 21.0, BRAIN, 0 },
			{ 22.3, MACHINE, 0.3 },
			{ 25.0, false, 0 },
		},
		Emote = {
			{ 4.2, 4.85, "\u{1F4AB}" },
			{ 4.9, 5.45, "\u{1F60D}" },
			{ 7.6, 8.5, "\u{1F4B0}" },
			{ 8.65, 9.0, "\u{2757}" },
			{ 12.66, 13.9, "\u{1F62D}" },
			{ 15.55, 16.6, "\u{1F631}" },
			{ 24.3, 24.9, "\u{1F525}" },
			{ 25.9, 29.4, "\u{1F64C}" },
		},
	}
	-- the walking directions join the facing keys (not the slides and falls: those keep their facing)
	for _, tr in T do
		local all: { { any } } = table.clone(tr.Face)
		for _, s in tr.Move do
			if s[2] > s[1] and STRIDE[s[5]] then
				table.insert(all, { s[1], s[4], 0.2 })
			end
		end
		table.sort(all, function(a, b)
			return a[1] < b[1]
		end)
		tr.FaceAll = all
	end
	return T
end

-- ===== reading a track at time t =====
local function yawTo(from: Vector3, to: Vector3): number -- radians; 0 = north (-Z), positive = turned left (west)
	return math.atan2(-(to.X - from.X), -(to.Z - from.Z))
end
local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

-- place (y = height over the floor), whether it is moving, the gait, the distance covered in this stretch, the time to
-- the stretch's nearer end and the time since its start
local function placeAt(tr: Track, t: number): (Vector3, boolean, string?, number, number, number)
	local move = tr.Move
	local pos = move[1][3] :: Vector3
	for _, s in move do
		if t < s[1] then
			break
		end
		if t < s[2] then
			local a = (t - s[1]) / (s[2] - s[1])
			local from, to = s[3] :: Vector3, s[4] :: Vector3
			local edge = math.min(t - s[1], s[2] - t)
			if s[6] == "drop" then
				-- a fall: steady across, faster and faster down
				local flat = from:Lerp(to, a)
				return V(flat.X, from.Y + (to.Y - from.Y) * a * a, flat.Z), true, s[5], (to - from).Magnitude * a, edge, t - s[1]
			end
			local e = if STRIDE[s[5]] then a + (IntroRig.smooth(a) - a) * 0.5 else a
			return from:Lerp(to, e), true, s[5], (to - from).Magnitude * e, edge, t - s[1]
		end
		pos = s[4]
	end
	return pos, false, nil, 0, 0, 0
end

local function facingOf(key: { any }, pos: Vector3): number
	local f = key[2]
	if typeof(f) == "number" then
		return math.rad(f)
	end
	local d = (f :: Vector3) - pos
	if d.X * d.X + d.Z * d.Z < 0.01 then
		return 0
	end
	return yawTo(pos, f)
end

local function yawAt(tr: Track, t: number, pos: Vector3): number
	local keys = tr.FaceAll or tr.Face
	local k = 1
	for i, key in keys do
		if key[1] <= t then
			k = i
		else
			break
		end
	end
	local cur = keys[k]
	local yaw = facingOf(cur, pos)
	local dur = cur[3] :: number
	if k > 1 and dur > 0 and t - cur[1] < dur then
		local prev = facingOf(keys[k - 1], pos)
		local w = IntroRig.smooth((t - cur[1]) / dur)
		yaw = prev + wrap(yaw - prev) * w
	end
	return yaw
end

local function poseAt(tr: Track, t: number): IntroRig.Pose
	local keys = tr.Pose
	local k = 1
	for i, key in keys do
		if key[1] <= t then
			k = i
		else
			break
		end
	end
	local cur = keys[k]
	local fn = IntroRig.Poses[cur[2]] or IntroRig.Poses.idle
	local pose = fn(t - cur[1], cur[4])
	local dur = cur[3] :: number
	if k > 1 and dur > 0 and t - cur[1] < dur then
		local pk = keys[k - 1]
		local pfn = IntroRig.Poses[pk[2]] or IntroRig.Poses.idle
		pose = IntroRig.blend(pfn(t - pk[1], pk[4]), pose, IntroRig.backOut((t - cur[1]) / dur))
	end
	return pose
end

-- yaw (left) and pitch (up), in degrees, the head needs to look at the key's point
local function lookOf(key: { any }, pos: Vector3, yaw: number, eye: number): (number, number)
	local target = key[2]
	if typeof(target) ~= "Vector3" then
		return 0, 0
	end
	local d = target - V(pos.X, eye, pos.Z)
	local flat = math.sqrt(d.X * d.X + d.Z * d.Z)
	if flat < 0.05 then
		return 0, 0
	end
	return math.deg(wrap(yawTo(pos, target) - yaw)), math.clamp(math.deg(math.atan2(d.Y, flat)), -40, 50)
end

-- seat's place (x, height over the floor, z), facing (radians) and pose at time t. eye = the head's height in the world.
function IntroScene.actorAt(tr: Track, t: number, seat: number, eye: number): (Vector3, number, IntroRig.Pose)
	local pos, moving, gait, dist, edge, since = placeAt(tr, t)
	local yaw = yawAt(tr, t, pos)
	local pose = poseAt(tr, t)
	if moving and gait then
		local fn = IntroRig.Poses[gait]
		if fn then
			if STRIDE[gait] then
				local phase = dist / STRIDE[gait] * 2 * math.pi + seat * 1.7
				pose = IntroRig.blend(pose, fn(since, phase), IntroRig.smooth(edge / 0.14))
			else
				pose = IntroRig.blend(pose, fn(since, nil), IntroRig.smooth(since / 0.06)) -- a slide, a fall, a jump: at once
			end
		end
	end
	-- the head
	local keys = tr.Look
	local k = 0
	for i, key in keys do
		if key[1] <= t then
			k = i
		else
			break
		end
	end
	if k > 0 then
		local cur = keys[k]
		local ly, lp = lookOf(cur, pos, yaw, eye)
		local dur = cur[3] :: number
		if dur > 0 and t - cur[1] < dur then
			local py, pp = 0, 0
			if k > 1 then
				py, pp = lookOf(keys[k - 1], pos, yaw, eye)
			end
			local w = IntroRig.smooth((t - cur[1]) / dur)
			ly, lp = py + (ly - py) * w, pp + (lp - pp) * w
		end
		if ly ~= 0 or lp ~= 0 then
			pose = table.clone(pose)
			IntroRig.look(pose, ly, lp)
		end
	end
	return pos, yaw, pose
end

-- the symbol over the seat's head at time t: text, seconds since it popped, seconds until it goes
function IntroScene.emoteAt(tr: Track, t: number): (string?, number, number)
	for _, e in tr.Emote do
		if t >= e[1] and t < e[2] then
			return e[3], t - e[1], e[2] - t
		end
	end
	return nil, 0, 0
end

-- ===== the camera: A at the shot's first frame, B at its last; { position, aim, field of view } =====
-- Second pass: every shot stands further back than the first version, so the room is in the picture too.
IntroScene.Shots = {
	Arrive = { A = { V(-37.5, 4.2, -29.0), V(-50.5, 7.4, -21.8), 62 }, B = { V(-35.0, 4.8, -30.5), V(-48.8, 5.6, -21.5), 66 }, Ease = "smooth", Grade = "Night" },
	Faces = { A = { V(-29.6, 2.9, -31.2), V(-37.0, 5.4, -22.5), 64 }, B = { V(-30.4, 3.0, -30.4), V(-37.0, 5.2, -22.5), 60 }, Ease = "out", Grade = "Vault" },
	Mountain = { A = { V(-44.5, 3.4, -13.8), V(-12, 13, -52), 66 }, B = { V(-43.0, 3.8, -15.0), V(-12, 12, -52), 62 }, Ease = "smooth", Grade = "Vault" },
	Sealed = { A = { V(-42.5, 8.5, -16.5), V(-51.2, 12.5, -22), 50 }, B = { V(-43.2, 7.4, -17.2), V(-51.2, 8.4, -22), 46 }, Ease = "out", Grade = "Alarm" },
	Blocked = { A = { V(-31.0, 4.4, -12.0), V(-47.5, 5.6, -23.5), 60 }, B = { V(-32.2, 4.4, -13.0), V(-47.5, 5.4, -23.5), 57 }, Ease = "smooth", Grade = "Alarm" },
	Deadline = { A = { V(-27.5, 4.6, -21.9), V(-46.4, 6.8, -21.9), 54 }, B = { V(-29.5, 4.6, -21.9), V(-46.4, 6.6, -21.9), 52 }, Ease = "linear", Grade = "Alarm" },
	Idea = { A = { V(-31.5, 5.0, -12.3), V(-46.4, 5.0, -20.2), 48 }, B = { V(-33.0, 5.0, -13.1), V(-46.4, 5.0, -20.2), 43 }, Ease = "out", Grade = "Alarm", AimSeat = 3, AimUp = -0.4 },
	Machine = { A = { V(0, 5.2, -17), V(0, 6.6, 30), 34 }, B = { V(0, 5.6, -10.5), V(0, 6.8, 30), 30 }, Ease = "out", Grade = "Casino" },
	Plan = { A = { V(-8.9, 7.4, 20.6), V(-5.8, 5.2, 32.6), 66 }, B = { V(-8.3, 7.2, 21.3), V(-5.4, 5.2, 32.3), 63 }, Ease = "smooth", Grade = "Casino" },
	Ready = { A = { V(0, 3.8, -9.6), V(0, 8.0, 4), 60 }, B = { V(0, 3.7, -8.6), V(0, 7.8, 4), 57 }, Ease = "out", Grade = "Casino" }, -- (A-match, 2026-11-25) the crew at the spawn, now z 4 (was 46), seen through the vault door (checked in Play; a pulled-back lens showed more of the door's yellow, so this one stays)
} :: { [string]: any }

-- a ColorCorrection look for each kind of shot (the casino's own light is very bright and even: the look makes the mood)
IntroScene.Grades = {
	Night = { Brightness = 0.04, Contrast = 0.04, Saturation = -0.08, Tint = Color3.fromRGB(222, 228, 255) },
	Vault = { Brightness = -0.1, Contrast = 0.1, Saturation = 0.05, Tint = Color3.fromRGB(255, 246, 226) },
	Alarm = { Brightness = -0.15, Contrast = 0.16, Saturation = -0.1, Tint = Color3.fromRGB(255, 214, 214) },
	Casino = { Brightness = -0.05, Contrast = 0.06, Saturation = 0.1, Tint = Color3.fromRGB(255, 255, 255) },
} :: { [string]: any }

-- the shot at time t: its name, its definition and how far through it we are (0..1)
function IntroScene.shotAt(t: number): (string, any, number)
	local list = IntroConfig.Shots
	local k = 1
	for i, s in list do
		if (s[1] :: number) <= t then
			k = i
		else
			break
		end
	end
	local from = list[k][1] :: number
	local to = if list[k + 1] then list[k + 1][1] :: number else IntroConfig.Length
	local name = list[k][2] :: string
	return name, IntroScene.Shots[name], math.clamp((t - from) / math.max(0.01, to - from), 0, 1)
end

-- camera position, aim and field of view. heads: the actors' head positions by seat (for a shot that follows one).
function IntroScene.cameraAt(t: number, heads: { Vector3 }): (Vector3, Vector3, number, string)
	local name, shot, x = IntroScene.shotAt(t)
	local e = x
	if shot.Ease == "smooth" then
		e = IntroRig.smooth(x)
	elseif shot.Ease == "out" then
		e = 1 - (1 - x) ^ 3
	end
	local a, b = shot.A, shot.B
	local pos = (a[1] :: Vector3):Lerp(b[1], e)
	local aim = (a[2] :: Vector3):Lerp(b[2], e)
	if shot.AimSeat and heads[shot.AimSeat] then
		aim = heads[shot.AimSeat] + V(0, shot.AimUp or 0, 0)
	end
	return pos, aim, a[3] + (b[3] - a[3]) * e, name
end

return IntroScene
