--!strict
-- ClassReveal (Agent B, 2026-12-15, record B-2026-12-15-classes; vault note "Classes - Design" section 3): the class
-- reveals on the Classes stage (ReplicatedStorage/Assets/ClassStage, cloned by ClassClient). Client only.
-- The actor is a local R15 copy of the player's avatar placed at the stage's ActorSpot. It is posed in code on its own
-- Motor6Ds with Shared/Intro/IntroRig (required, never edited), like the intro: no Animation assets, nothing uploaded.
-- Props are local copies of models the game already has; each show destroys its own copies when it ends.
--
--   ClassReveal.Anticipate(actor[, stage]) -> Handle   the ready crouch while the server rolls (loops)
--   ClassReveal.Play(actor, classId, opts) -> Handle   the class's reveal (ClassConfig RevealLength, 2.5-4.0 s), then it
--        holds the hero pose until it is replaced or stopped.
--        opts = { stage: Model?, quick: boolean? (0.8 s: the hero pose only), onBeat: ((name: string) -> ())?,
--                 camera: boolean? (false: never touch the camera), reduced: boolean?, manual: boolean? (no clock:
--                 the caller draws frames with :Seek(t), for Studio checks) }
--        Beats: "anticipation", "prop", "action", "accent", "hero", "finished".
--   ClassReveal.Idle(actor, classId[, stage]) -> Handle   the class's 2 s idle loop, until stopped or replaced
--   ClassReveal.Rest(actor[, stage[, opts]]) -> Handle   (B, 2026-12-15, review fix) no class: the pose eases to a plain stand,
--        the last show's props shrink away and the Ring and the rim light ease back to the stage's own gold; loops until
--        stopped or replaced (a stopped show leaves the actor in its last pose, so an empty slot uses this)
--   Handle: :Stop()   :Skip() (to the hero pose, eased)   :Seek(t) (manual shows)   .Finished (RBXScriptSignal; fires
--        once: when the reveal reaches its end, or when the show is stopped or replaced first)   .Done (true once
--        Finished has fired: check it before :Wait())   .Length (a reveal's seconds)   .ClassId   .Kind
--   ClassReveal.Prepare(actor[, stage]) -> boolean        makes the model posable now (the calls above do it too)
--   ClassReveal.CameraOffset(stage) -> CFrame              the show's camera offset from CameraSpot (push-in, nudges,
--        shake), for a client that drives the camera itself (then pass opts.camera = false)
-- One show per actor: a new call replaces the running one. The pose blends from where it was; a Play followed by the
-- same class's Idle keeps the same props; other props shrink away. The stage's lights, Ring tint and camera ease back
-- when a show ends. The camera is moved only while it is Scriptable and a stage with a CameraSpot is given: during a
-- reveal, and while its push-in eases back in the idle after it; a stopped show never touches it again.
-- Fallbacks: no stage -> the actor's own place, no camera, no lights; a missing prop -> no prop; an R6 or unposable
-- avatar -> a simple hop, lean and turn with the props at the arm; ReduceEffects or ReducedMotion -> at most 8
-- particles, no shake, no flash.
-- Not used here (A's gambling review of 2026-12-07): JackpotGauntlet, dice, dominoes, cards, the casino pistol, the
-- RoyalFlush, Shared/MachineSFX. Sounds: ReplicatedStorage/Assets/Sounds and Shared/Feedback cues.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local IntroRig = require(Shared:WaitForChild("Intro"):WaitForChild("IntroRig") :: ModuleScript)
local ClassConfig: any = require(Shared:WaitForChild("Classes"):WaitForChild("ClassConfig") :: ModuleScript)

type Pose = IntroRig.Pose
type PoseFn = (t: number, d: any) -> Pose

local ClassReveal = {}

local EDIT = not RunService:IsRunning() -- Studio Edit: Transform does not move parts there, so frames go through C0
local V3 = Vector3.new
local IDENT = CFrame.identity
local UP = Vector3.yAxis
local sin, cos, abs, max, min, clamp, exp, rad, pi = math.sin, math.cos, math.abs, math.max, math.min, math.clamp, math.exp, math.rad, math.pi

local BLEND_IN = 0.3 -- s: a new show starts from the pose the actor was left in
local HERO = 0.6 -- s: every reveal ends on its hero pose for this long
local QUICK_LEAD = 0.2 -- s: a quick reveal starts this long before the hero beat (0.8 s in all)
local PUSH = 0.08 -- the hero beat's camera push-in (share of the distance to the actor)
local MAX_ACCESSORY = 8 -- studs: bigger accessories (wings, auras) are left off the actor
local REDUCED_PARTICLES = 8
local LOOP = 2 -- s: one idle loop
local HIDE = CFrame.new(0, -160, 0) -- under the floor: where an unused prop waits

-- ===== easing =====
local function smoother(x: number): number
	x = clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end
local function inQuad(x: number): number
	x = clamp(x, 0, 1)
	return x * x
end
local function outCubic(x: number): number
	x = clamp(x, 0, 1)
	return 1 - (1 - x) ^ 3
end
local backOut = IntroRig.backOut
local function bump(x: number): number -- 0 -> 1 -> 0 across 0..1, smooth at both ends
	if x <= 0 or x >= 1 then
		return 0
	end
	return (1 - cos(x * 2 * pi)) / 2
end
local function pulse(t: number, at: number, dur: number): number
	return bump((t - at) / dur)
end
local function prog(t: number, a: number, b: number): number
	return clamp((t - a) / (b - a), 0, 1)
end
local function arc(a: Vector3, b: Vector3, h: number, x: number): Vector3
	return a:Lerp(b, x) + UP * (4 * h * x * (1 - x))
end

-- ===== poses: IntroRig's (reused, read only) and the new ones of the classes =====
-- A Pose is IntroRig's: { [joint] = { x, y, z } } in degrees, Off = root offset in leg units. Two extra keys are read
-- here: Turn = { 0, yaw, 0 } turns the whole actor (degrees, + = to its left), Shift = { x, y, z } moves it (studs).
local RP = IntroRig.Poses
local function R(name: string, arg: number?): PoseFn
	return function(t: number): Pose
		return (RP[name] or RP.idle)(t, arg)
	end
end
local MIRROR: { [string]: string } = { LS = "RS", RS = "LS", LE = "RE", RE = "LE", LW = "RW", RW = "LW", LH = "RH", RH = "LH", LK = "RK", RK = "LK", LA = "RA", RA = "LA" }
local function mirror(p: Pose): Pose
	local out: Pose = {}
	for k, v in p do
		if k == "Off" or k == "Shift" then
			out[k] = { -v[1], v[2], v[3] }
		else
			out[MIRROR[k] or k] = { v[1], -v[2], -v[3] }
		end
	end
	return out
end
local add, look = IntroRig.add, IntroRig.look

local P: { [string]: PoseFn } = {}
-- (crouch heights: a hip and knee bend lowers the hips by about 1.1 * (2 - cos(thigh) - cos(shin)) leg units)
P.rest = R("idle") -- no class (Rest): the intro's plain breathing stand
P.ready = function(t) -- the anticipation: knees bent, arms back, rocking a little
	local b = sin(t * 7) * 0.5 + 0.5
	return {
		Off = { 0, -0.29 - 0.04 * b, 0 }, Root = { -6, 0, 0 }, Waist = { -14 - 3 * b, 0, 0 }, Neck = { 12, 0, 0 },
		LS = { -22, 0, -14 }, LE = { 36, 0, 0 }, RS = { -22, 0, 14 }, RE = { 36, 0, 0 },
		LH = { 34, 0, -6 }, LK = { -58, 0, 0 }, LA = { 30, 0, 0 }, RH = { 34, 0, 6 }, RK = { -58, 0, 0 }, RA = { 30, 0, 0 },
	}
end

-- BAGMAN
P.armsUp = function(t) -- looks up, arms open for the falling sack
	local b = sin(t * 9) * exp(-t * 3)
	return {
		Off = { 0, -0.05, 0 }, Waist = { 12, 0, 0 }, Neck = { 32, 0, 0 },
		LS = { 140, 0, -40 - 6 * b }, LE = { 26, 0, 0 }, RS = { 140, 0, 40 + 6 * b }, RE = { 26, 0, 0 },
		LH = { 6, 0, -6 }, LK = { -10, 0, 0 }, RH = { 6, 0, 6 }, RK = { -10, 0, 0 },
	}
end
P.hugSack = function(t) -- the sack lands in his arms: the knees buckle, then he comes back up
	local j = exp(-t * 5) * (1 + 0.25 * sin(t * 16))
	return {
		Off = { 0, -(0.1 + 0.62 * j), 0 }, Root = { -4, 0, 0 }, Waist = { -8 - 12 * j, 0, 0 }, Neck = { 8 + 8 * j, 0, 0 },
		LS = { 66, 0, -24 }, LE = { 44, 0, 0 }, RS = { 66, 0, 24 }, RE = { 44, 0, 0 },
		LH = { 18 + 34 * j, 0, -8 }, LK = { -30 - 66 * j, 0, 0 }, LA = { 16 + 32 * j, 0, 0 },
		RH = { 18 + 34 * j, 0, 8 }, RK = { -30 - 66 * j, 0, 0 }, RA = { 16 + 32 * j, 0, 0 },
	}
end
P.stuffSack = function(t) -- the left arm round the sack, the right hand pushes the bundle back in; a guilty glance
	local push = sin(t * 26) * exp(-t * 6)
	return {
		Off = { 0, -0.12, 0 }, Root = { -3, 0, 0 }, Waist = { -10, 0, 0 }, Neck = { -6, -24, 6 },
		LS = { 64, 0, -22 }, LE = { 46, 0, 0 }, RS = { 96 + 6 * push, 0, 14 }, RE = { 70, 0, 0 }, RW = { -30, 0, 0 },
		LH = { 20, 0, -8 }, LK = { -34, 0, 0 }, LA = { 18, 0, 0 }, RH = { 20, 0, 8 }, RK = { -34, 0, 0 }, RA = { 18, 0, 0 },
	}
end
P.sackShoulder = function(t) -- the sack on the right shoulder, the right hand up holding it
	local b = sin(t * 2.6)
	return {
		Waist = { 2 + b, -6, 6 }, Neck = { 4, 6, -4 },
		RS = { 152, 0, 32 }, RE = { 118, 0, 0 }, LS = { 14, 0, -12 }, LE = { 22, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end
P.patSack = function(t) -- the left hand reaches across to pat the sack
	return {
		Waist = { 2, -10, 6 }, Neck = { 6, 12, -4 },
		RS = { 152, 0, 32 }, RE = { 118, 0, 0 }, LS = { 104, 0, 34 }, LE = { 96, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end
P.heroBagman = function(t) -- a proud left fist pump, the sack still on the shoulder
	local p = mirror(RP.pump(t))
	p.RS = { 152, 0, 32 }
	p.RE = { 118, 0, 0 }
	p.RW = nil
	return p
end

-- PICKPOCKET
P.reachBack = function(t) -- the right hand behind his back, the head turned away
	local b = sin(t * 9)
	return {
		Off = { 0, -0.1, 0 }, Waist = { -6, -14, 0 }, Neck = { 2, 30 + 6 * b, 0 },
		RS = { -58, 0, 16 }, RE = { 54, 0, 0 }, LS = { 12, 0, -10 }, LE = { 30, 0, 0 },
		LH = { 12, 0, -5 }, LK = { -22, 0, 0 }, RH = { 12, 0, 5 }, RK = { -22, 0, 0 },
	}
end
P.flick = function() -- the hand whips up from behind: the bundle flies over his shoulder
	return {
		Off = { 0, -0.02, 0 }, Waist = { 6, -10, 0 }, Neck = { 6, 34, 0 },
		RS = { 40, 0, 44 }, RE = { 30, 0, 0 }, RW = { -30, 0, 0 }, LS = { 10, 0, -14 }, LE = { 24, 0, 0 },
		LH = { 4, 0, -5 }, RH = { 4, 0, 5 },
	}
end
P.catchCool = function(t) -- catches it without looking: the hand up in front, the head still turned away
	local b = sin(t * 3)
	return {
		Root = { 0, 0, 3 }, Waist = { 6, 8, 0 }, Neck = { 6 + b, 40, 0 },
		RS = { 116, 0, 12 }, RE = { 26, 0, 0 }, LS = { 10, 0, -12 }, LE = { 18, 0, 0 },
		LH = { 4, 0, -4 }, RH = { -2, 0, 10 }, RK = { -14, 0, 0 },
	}
end
P.shh = function(t) -- the left forefinger to the lips, leaning in; the bundle at his belly
	local b = sin(t * 4)
	return {
		Off = { 0, -0.08, 0 }, Waist = { -10 + b, 0, 0 }, Neck = { -4, -6, 0 },
		LS = { 78, 0, 24 }, LE = { 128, 0, 0 }, RS = { 36, 0, -6 }, RE = { 88, 0, 0 },
		LH = { 8, 0, -5 }, LK = { -14, 0, 0 }, RH = { 8, 0, 5 }, RK = { -14, 0, 0 },
	}
end
P.pocket = function() -- the right hand slips the bundle into the hip pocket
	return {
		Waist = { -4, 12, 0 }, Neck = { -16, -12, 0 },
		RS = { -6, 0, 22 }, RE = { 48, 0, 0 }, RW = { 0, 0, -18 }, LS = { 8, 0, -10 }, LE = { 20, 0, 0 },
		LH = { 0, 0, -5 }, RH = { 0, 0, 5 },
	}
end
P.patPocket = function(t)
	local p = P.pocket(t, nil)
	p.RE = { 48 + 14 * max(0, sin(t * 19)), 0, 0 }
	p.Neck = { -6, -4, 0 }
	return p
end
P.heroPick = function(t) -- hands on the hips, a smug tilt of the head
	local p = RP.hips(t)
	p.Neck = { 6, 12, 9 }
	p.Root = { 0, 0, -3 }
	return p
end

-- GETAWAY RUNNER
P.kick = function(t) -- the right foot kicks the backpack up
	return {
		Off = { 0, -0.08, 0 }, Root = { 8, 0, 0 }, Waist = { -6, 0, 0 }, Neck = { 6, 0, 0 },
		RH = { 78, 0, 6 }, RK = { -16, 0, 0 }, RA = { -22, 0, 0 }, LH = { -6, 0, -4 }, LK = { -18, 0, 0 }, LA = { 14, 0, 0 },
		LS = { 34, 0, -34 }, LE = { 30, 0, 0 }, RS = { -30, 0, 22 }, RE = { 20, 0, 0 },
	}
end
P.swingOn = function(t) -- both hands up to the straps as the pack lands on his back
	local h = exp(-t * 8)
	return {
		Off = { 0, 0.12 * h, 0 }, Waist = { 6, 0, 0 }, Neck = { 8, 0, 0 },
		LS = { 46, 0, 24 }, LE = { 116, 0, 0 }, RS = { 46, 0, -24 }, RE = { 116, 0, 0 },
		LH = { 4, 0, -6 }, RH = { 4, 0, 6 },
	}
end
P.straps = function(t) -- gripping the straps at the chest
	local b = sin(t * 3)
	return {
		Off = { 0, -0.04, 0 }, Waist = { 4 + b, 0, 0 }, Neck = { 6, 0, 0 },
		LS = { 40, 0, 24 }, LE = { 120, 0, 0 }, RS = { 40, 0, -24 }, RE = { 120, 0, 0 },
		LH = { 0, 0, -7 }, RH = { 0, 0, 7 },
	}
end
P.sprintSet = function(t) -- the sprinter's crouch, fingers to the floor
	local b = sin(t * 12) * 0.5
	return {
		Off = { 0, -0.76 + 0.02 * b, 0 }, Root = { -24, 0, 0 }, Waist = { -24, 0, 0 }, Neck = { 40, 0, 0 },
		LH = { 86, 0, -4 }, LK = { -96, 0, 0 }, LA = { 34, 0, 0 }, RH = { 30, 0, 4 }, RK = { -76, 0, 0 }, RA = { 40, 0, 0 },
		LS = { 54, 0, -8 }, LE = { 8, 0, 0 }, RS = { 54, 0, 8 }, RE = { 8, 0, 0 },
	}
end
P.runFast = function(t) -- a sprint on the spot (4 steps in 0.6 s)
	return RP.run(t, t * 21)
end
P.skid = function(t) -- the skid stop: leaning back on the front heel, a wobble that settles
	local w = sin(t * 15) * exp(-t * 6)
	return {
		Off = { 0, -0.34, 0 }, Root = { 14 + 8 * w, 0, 0 }, Waist = { 10 + 4 * w, 0, 0 }, Neck = { -8, 0, 0 },
		LH = { 46, 0, -6 }, LK = { -8, 0, 0 }, LA = { -22, 0, 0 }, RH = { -10, 0, 6 }, RK = { -44, 0, 0 }, RA = { 20, 0, 0 },
		LS = { 82, 0, -30 }, LE = { 20, 0, 0 }, RS = { 82, 0, 30 }, RE = { 20, 0, 0 },
	}
end
P.jog = function(t) -- the idle: a light jog on the spot
	local p = IntroRig.blend({}, RP.run(t, t * 2 * pi), 0.42)
	add(p, "LS", 0, 0, -4)
	add(p, "RS", 0, 0, 4)
	add(p, "LE", 30, 0, 0)
	add(p, "RE", 30, 0, 0)
	return p
end

-- SMUGGLER
P.rubHands = function(t) -- the purple hold: rubbing the hands, plotting
	local r = sin(t * 22) * 7
	return {
		Off = { 0, -0.06, 0 }, Waist = { -8, 0, 0 }, Neck = { -4, 0, 0 },
		LS = { 50, 0, 24 + r }, LE = { 102, 0, 0 }, RS = { 50, 0, -24 + r }, RE = { 102, 0, 0 },
		LH = { 6, 0, -5 }, LK = { -10, 0, 0 }, RH = { 6, 0, 5 }, RK = { -10, 0, 0 },
	}
end
P.coatReach = function() -- the right hand inside the coat
	return {
		Waist = { -2, 14, 0 }, Neck = { -10, -14, 0 },
		RS = { 44, 0, -46 }, RE = { 124, 0, 0 }, LS = { 14, 0, -26 }, LE = { 30, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end
P.fanOut = function(t) -- the arm sweeps out, the bundles fanned in the hand
	local x = smoother(t / 0.34)
	return {
		Waist = { 4, 14 - 22 * x, 0 }, Neck = { 6, -10 - 12 * x, 0 },
		RS = { 70, 0, -20 + 62 * x }, RE = { 60 - 30 * x, 0, 0 }, LS = { 14, 0, -20 }, LE = { 30, 0, 0 },
		LH = { 0, 0, -7 }, RH = { 0, 0, 7 },
	}
end
P.watchUp = function(t) -- watching them burn overhead
	local b = sin(t * 3)
	return {
		Waist = { 10, 0, 0 }, Neck = { 30 + b, 0, 0 },
		LS = { 22, 0, -22 }, LE = { 40, 0, 0 }, RS = { 60, 0, 22 }, RE = { 40, 0, 0 },
		LH = { 0, 0, -7 }, RH = { 0, 0, 7 },
	}
end
P.catchToken = function() -- one token caught overhead
	return {
		Off = { 0, 0.04, 0 }, Waist = { 8, 0, 0 }, Neck = { 26, 0, 0 },
		RS = { 156, 0, 18 }, RE = { 26, 0, 0 }, LS = { 22, 0, -24 }, LE = { 40, 0, 0 },
		LH = { 0, 0, -7 }, RH = { 0, 0, 7 },
	}
end
P.dust = function(t) -- dusting off the hands
	local r = sin(t * 26) * 12
	return {
		Waist = { -4, 0, 0 }, Neck = { -14, 0, 0 },
		LS = { 40 + r, 0, 16 }, LE = { 84, 0, 0 }, RS = { 40 - r, 0, -16 }, RE = { 84, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end
P.flickIdle = function(t) -- the idle: an ember flicked off the fingertips
	local ph = t % LOOP
	local f = pulse(ph, 1.05, 0.22)
	local raise = smoother(ph / 0.5) * (1 - smoother((ph - 1.5) / 0.45))
	return {
		Waist = { 2, -6 * raise, 0 }, Neck = { -4 + 6 * raise, -16 * raise, 0 },
		RS = { 14 + 34 * raise, 0, 10 + 18 * raise }, RE = { 30 + 84 * raise, 0, 0 }, RW = { -10 - 40 * f, 0, 0 },
		LS = { 50, 0, 34 }, LE = { 96, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end

-- SAFECRACKER (the safe stands at his right front; he turns to it)
P.turnSafe = function(t) -- standing, turned to the rising safe
	local b = sin(t * 3)
	return {
		Turn = { 0, -32, 0 }, Waist = { -4, -8, 0 }, Neck = { -10 + b, -10, 0 },
		LS = { 10, 0, -12 }, LE = { 24, 0, 0 }, RS = { 24, 0, 12 }, RE = { 40, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end
P.kneel = function(t) -- on the right knee, the ear to the safe, the right hand on the dial
	local b = sin(t * 2.5)
	return {
		Turn = { 0, -40, 0 }, Off = { 0, -0.95, 0 },
		Waist = { -8 + b, -16, -14 }, Neck = { 0, -14, -22 },
		LH = { 88, 0, -8 }, LK = { -88, 0, 0 }, LA = { 0, 0, 0 }, RH = { -4, 0, 8 }, RK = { -94, 0, 0 }, RA = { 46, 0, 0 },
		RS = { 64, 0, 26 }, RE = { 56, 0, 0 }, LS = { 30, 0, -8 }, LE = { 60, 0, 0 },
	}
end
P.kneelStartle = function(t) -- the safe jolts: he pulls his head back
	local j = exp(-t * 6)
	return {
		Turn = { 0, -40, 0 }, Off = { 0, -0.92 + 0.06 * j, 0 },
		Waist = { 6 + 6 * j, -12, -4 }, Neck = { 10 + 8 * j, -10, 0 },
		LH = { 88, 0, -8 }, LK = { -88, 0, 0 }, RH = { -4, 0, 8 }, RK = { -94, 0, 0 }, RA = { 46, 0, 0 },
		RS = { 40, 0, 40 }, RE = { 70, 0, 0 }, LS = { 34, 0, -30 }, LE = { 60, 0, 0 },
	}
end
P.kneelReach = function() -- the right hand up over the safe for the bar
	return {
		Turn = { 0, -40, 0 }, Off = { 0, -0.9, 0 },
		Waist = { 4, -14, -8 }, Neck = { 22, -12, 0 },
		LH = { 88, 0, -8 }, LK = { -88, 0, 0 }, RH = { -4, 0, 8 }, RK = { -94, 0, 0 }, RA = { 46, 0, 0 },
		RS = { 128, 0, 20 }, RE = { 40, 0, 0 }, LS = { 30, 0, -24 }, LE = { 50, 0, 0 },
	}
end
P.standBar = function(t) -- up again, the bar at his chest, looking at it
	local b = sin(t * 3)
	return {
		Turn = { 0, -10, 0 }, Waist = { -4, 0, 0 }, Neck = { -18 + b, 0, 0 },
		RS = { 56, 0, -6 }, RE = { 92, 0, 0 }, LS = { 30, 0, -16 }, LE = { 70, 0, 0 },
		LH = { 0, 0, -6 }, RH = { 0, 0, 6 },
	}
end
P.leanSafe = function(t) -- the idle: leaning on the safe, tapping the bar into the left palm
	local ph = t % LOOP
	local tap = pulse(ph, 0.35, 0.3) + pulse(ph, 1.05, 0.3)
	local b = sin(t * pi)
	return {
		Turn = { 0, 12, 0 }, Shift = { 0.35, 0, 0 }, Root = { 0, 0, -5 }, Waist = { 0, 6, 4 + b }, Neck = { -10, -6, 4 },
		RS = { 52, 0, -14 }, RE = { 70 + 26 * tap, 0, 0 }, LS = { 46, 0, 30 }, LE = { 86, 0, 0 },
		LH = { 0, 0, -10 }, RH = { 0, 0, 2 }, RK = { -10, 0, 0 },
	}
end

-- ENFORCER (the bat in the right hand)
P.batRest = function(t) -- wide stance, the bat resting on the right shoulder
	local b = sin(t * 2.2)
	return {
		Off = { 0, -0.06, 0 }, Waist = { 2 + b, 0, 0 }, Neck = { 0, 0, 0 },
		RS = { 34, 0, 44 }, RE = { 138, 0, 0 }, LS = { 8, 0, -16 }, LE = { 20, 0, 0 },
		LH = { 2, 0, -11 }, RH = { 2, 0, 11 },
	}
end
P.batPalm = function() -- the bat forward, its end in the left palm
	return {
		Off = { 0, -0.06, 0 }, Waist = { -4, 8, 0 }, Neck = { -10, 6, 0 },
		RS = { 42, 0, -6 }, RE = { 44, 0, 0 }, LS = { 48, 0, 20 }, LE = { 84, 0, 0 },
		LH = { 2, 0, -11 }, RH = { 2, 0, 11 },
	}
end
P.twirl = function() -- the arm out front while the bat spins
	return {
		Off = { 0, -0.04, 0 }, Waist = { 0, 6, 0 }, Neck = { -6, 0, 0 },
		RS = { 80, 0, 18 }, RE = { 12, 0, 0 }, LS = { 14, 0, -20 }, LE = { 30, 0, 0 },
		LH = { 2, 0, -11 }, RH = { 2, 0, 11 },
	}
end
P.slamUp = function() -- two hands over the head, up on the toes
	return {
		Off = { 0, 0.06, 0 }, Root = { 6, 0, 0 }, Waist = { 14, 0, 0 }, Neck = { 14, 0, 0 },
		LS = { 168, 0, 12 }, LE = { 30, 0, 0 }, RS = { 168, 0, -8 }, RE = { 30, 0, 0 },
		LH = { 2, 0, -11 }, RH = { 2, 0, 11 }, LA = { -16, 0, 0 }, RA = { -16, 0, 0 },
	}
end
P.slamDown = function(t) -- the slam: down on the podium, the knees taking it
	local j = exp(-t * 7)
	return {
		Off = { 0, -0.42 - 0.12 * j, 0 }, Root = { -10, 0, 0 }, Waist = { -32 - 6 * j, 0, 0 }, Neck = { 30, 0, 0 },
		LS = { 62, 0, 14 }, LE = { 10, 0, 0 }, RS = { 62, 0, -10 }, RE = { 10, 0, 0 },
		LH = { 50, 0, -12 }, LK = { -70, 0, 0 }, LA = { 30, 0, 0 }, RH = { 50, 0, 12 }, RK = { -70, 0, 0 }, RA = { 30, 0, 0 },
	}
end
P.heroEnforcer = function(t) -- arms crossed, the bat under one arm, a slow nod
	local p = RP.armsCrossed(t)
	p.Neck = { -6 - 14 * pulse(t, 0.12, 0.55), 0, 0 }
	p.LH = { 0, 0, -11 }
	p.RH = { 0, 0, 11 }
	return p
end
P.batIdle = function(t) -- the idle: rolling the shoulder, tapping the bat on it
	local ph = t % LOOP
	local roll = sin(ph / LOOP * 2 * pi)
	local tap = pulse(ph, 1.2, 0.3)
	return {
		Off = { 0, -0.06, 0 }, Waist = { 2, 4 * roll, 3 * roll }, Neck = { 0, -4 * roll, 0 },
		RS = { 34 + 8 * roll + 10 * tap, 0, 44 + 6 * roll }, RE = { 138 - 18 * tap, 0, 0 }, LS = { 8, 0, -16 }, LE = { 20, 0, 0 },
		LH = { 2, 0, -11 }, RH = { 2, 0, 11 },
	}
end

-- MASTERMIND (seated in the office chair: the hips high on the seat, the thighs sloping down so the feet stay on the floor)
P.seated = function(t) -- the diamond rolling across the right hand's knuckles
	local b = sin(t * 2)
	return {
		Off = { 0, -0.44, 0 }, Waist = { 8 + b, 0, 0 }, Neck = { 0, 0, 0 },
		LH = { 62, 0, -9 }, LK = { -60, 0, 0 }, RH = { 62, 0, 9 }, RK = { -60, 0, 0 },
		LS = { 26, 0, -26 }, LE = { 66, 0, 0 }, RS = { 46, 0, 4 }, RE = { 98, 0, 0 }, RW = { -10, 0, 0 },
	}
end
P.seatedRaise = function(t) -- the diamond held up to the light
	local b = sin(t * 3)
	return {
		Off = { 0, -0.44, 0 }, Waist = { 12, 0, 0 }, Neck = { 26 + b, 0, 0 },
		LH = { 62, 0, -9 }, LK = { -60, 0, 0 }, RH = { 62, 0, 9 }, RK = { -60, 0, 0 },
		LS = { 26, 0, -26 }, LE = { 66, 0, 0 }, RS = { 158, 0, 16 }, RE = { 18, 0, 0 },
	}
end
P.seatedWatch = function(t) -- lounging, the diamond at the chest, watching the gold land
	local b = sin(t * 2)
	return {
		Off = { 0, -0.44, 0 }, Waist = { 14 + b, 0, 0 }, Neck = { -6, 0, 0 },
		LH = { 62, 0, -9 }, LK = { -60, 0, 0 }, RH = { 66, 0, 4 }, RK = { -60, 0, 0 },
		LS = { 26, 0, -26 }, LE = { 66, 0, 0 }, RS = { 48, 0, 6 }, RE = { 100, 0, 0 },
	}
end
P.gather = function(t) -- up on his feet, the arms low, about to open
	local b = sin(t * 2.4)
	return {
		Waist = { -6 + b, 0, 0 }, Neck = { -4, 0, 0 },
		LS = { 20, 0, -6 }, LE = { 40, 0, 0 }, RS = { 30, 0, 6 }, RE = { 60, 0, 0 },
		LH = { 0, 0, -5 }, RH = { 0, 0, 5 },
	}
end
P.openArms = function(t) -- the hero: arms wide open, the chest out
	local b = sin(t * 9) * exp(-t * 3)
	return {
		Off = { 0, 0.04 * b, 0 }, Waist = { 12 + 3 * b, 0, 0 }, Neck = { 14, 0, 0 },
		LS = { 118, 0, -62 - 6 * b }, LE = { 14, 0, 0 }, RS = { 118, 0, 62 + 6 * b }, RE = { 14, 0, 0 },
		LH = { 0, 0, -10 }, RH = { 0, 0, 10 },
	}
end
P.seatedIdle = function(t) -- the idle: a slow sway in the chair, the diamond turning above the palm
	local b = sin(t * pi)
	return {
		Off = { 0, -0.44, 0 }, Turn = { 0, 5 * b, 0 }, Waist = { 10, 3 * b, 0 }, Neck = { -6, -3 * b, 0 },
		LH = { 62, 0, -9 }, LK = { -60, 0, 0 }, RH = { 62, 0, 9 }, RK = { -60, 0, 0 },
		LS = { 26, 0, -26 }, LE = { 66, 0, 0 }, RS = { 40, 0, 4 }, RE = { 96, 0, 0 }, RW = { -14, 0, 0 },
	}
end

-- ===== the actor =====
type Rig = {
	Model: Model,
	Root: BasePart,
	Actor: any?, -- IntroRig.Actor; nil = a simple rig (R6 or not posable)
	Base: { [string]: CFrame }, -- each joint's own C0
	C1Inv: { [string]: CFrame },
	T: { [string]: CFrame }, -- this frame's joint transforms
	Memo: { [string]: CFrame },
	FK: boolean, -- the joints chain as a standard R15 (parts are found from the pose, with no frame of lag)
	LeftFix: CFrame,
	Floor: CFrame, -- the feet, facing the camera
	Now: CFrame, -- this frame's floor (turned and shifted)
	RootCF: CFrame,
	Stand: number,
	Unit: number,
	Last: Pose,
	Driver: any?,
	Stage: Model?,
	Arm: BasePart?,
	ArmL: BasePart?,
}
local rigs: { [Model]: Rig } = setmetatable({}, { __mode = "k" }) :: any

local PARENT: { [string]: string } = { Waist = "Root", Neck = "Waist", LS = "Waist", LE = "LS", LW = "LE", RS = "Waist", RE = "RS", RW = "RE", LH = "Root", LK = "LH", LA = "LK", RH = "Root", RK = "RH", RA = "RK" }

local function flat(cf: CFrame): CFrame
	local look = cf.LookVector * V3(1, 0, 1)
	if look.Magnitude < 1e-3 then
		look = V3(0, 0, -1)
	end
	return CFrame.lookAt(cf.Position, cf.Position + look.Unit)
end
local function spotOf(stage: Model?): CFrame?
	local spot = stage and stage:FindFirstChild("ActorSpot")
	return if spot and spot:IsA("BasePart") then spot.CFrame else nil
end
local function stageOf(model: Model): Model?
	local p = model.Parent
	while p and p ~= workspace and p ~= game do
		if p:IsA("Model") and p:FindFirstChild("ActorSpot") then
			return p
		end
		p = p.Parent
	end
	return nil
end

local function partCF(rig: Rig, key: string): CFrame
	local m = rig.Memo[key]
	if m then
		return m
	end
	local actor = rig.Actor
	local j = actor and actor.Joints[key]
	if not j then
		return rig.RootCF
	end
	local cf: CFrame
	if rig.FK then
		local pk = PARENT[key]
		local parent = if pk then partCF(rig, pk) else rig.RootCF
		cf = parent * rig.Base[key] * (rig.T[key] or IDENT) * rig.C1Inv[key]
	else
		cf = (j.Part1 :: BasePart).CFrame
	end
	rig.Memo[key] = cf
	return cf
end

local function prepare(model: Model, stage: Model?): Rig?
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return nil
	end
	local rig = rigs[model]
	stage = stage or (rig and rig.Stage) or stageOf(model)
	if rig and rig.Root.Parent == model then
		if stage then
			rig.Stage = stage
			rig.Floor = spotOf(stage) or rig.Floor
		end
		return rig
	end
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	local actor: any = nil
	if hum and hum.RigType == Enum.HumanoidRigType.R15 and model:FindFirstChild("UpperTorso") and model:FindFirstChild("HumanoidRootPart") then
		-- IntroRig.build makes a posable copy; its insides move into the given model, so the caller's model stays the actor
		local was = model.Archivable
		model.Archivable = true
		local holder = Instance.new("Folder")
		local ok, built = pcall(IntroRig.build, model, holder, MAX_ACCESSORY)
		model.Archivable = was
		if ok and built then
			for _, c in model:GetChildren() do
				c:Destroy()
			end
			for _, c in built.Model:GetChildren() do
				c.Parent = model
			end
			built.Model:Destroy()
			built.Model = model
			model.PrimaryPart = built.Root
			actor = built
			root = built.Root
		end
		holder:Destroy()
	end
	local floor = spotOf(stage)
	if actor then
		local base, c1 = {}, {}
		for key, j in actor.Joints do
			base[key] = j.C0
			c1[key] = j.C1:Inverse()
		end
		local fk = true
		for key, j in actor.Joints do
			local pk = PARENT[key]
			if key == "Root" then
				fk = fk and j.Part0 == actor.Root
			elseif pk then
				local pj = actor.Joints[pk]
				fk = fk and pj ~= nil and pj.Part1 == j.Part0
			end
		end
		rig = {
			Model = model, Root = actor.Root, Actor = actor, Base = base, C1Inv = c1, T = {}, Memo = {}, FK = fk,
			LeftFix = IDENT, Floor = floor or flat(actor.Root.CFrame * CFrame.new(0, -actor.Stand, 0)), Now = IDENT,
			RootCF = IDENT, Stand = actor.Stand, Unit = actor.Unit, Last = {}, Stage = stage,
		}
		local r = rig :: Rig
		if fk and actor.Joints.LW then
			-- the left hand's axes against the avatar's, from the joints at rest (IntroRig finds the right hand's)
			r.LeftFix = partCF(r, "LW").Rotation:Inverse()
		end
		table.clear(r.Memo)
	else
		-- a simple rig: the whole body moves; the props sit at the arm
		local cf, size = model:GetBoundingBox()
		local stand = root.Position.Y - (cf.Position.Y - size.Y / 2)
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = d == root
				d.CanCollide = false
				d.CanTouch = false
				d.CanQuery = false
			elseif d:IsA("LuaSourceContainer") or d:IsA("Sound") then
				d:Destroy()
			end
		end
		local arm = model:FindFirstChild("Right Arm") or model:FindFirstChild("RightHand")
		local armL = model:FindFirstChild("Left Arm") or model:FindFirstChild("LeftHand")
		rig = {
			Model = model, Root = root, Actor = nil, Base = {}, C1Inv = {}, T = {}, Memo = {}, FK = false,
			LeftFix = IDENT, Floor = floor or flat(root.CFrame * CFrame.new(0, -stand, 0)), Now = IDENT, RootCF = root.CFrame,
			Stand = stand, Unit = clamp(stand / 3.2, 0.6, 1.6), Last = {}, Stage = stage,
			Arm = if arm and arm:IsA("BasePart") then arm else nil,
			ArmL = if armL and armL:IsA("BasePart") then armL else nil,
		}
	end
	local r = rig :: Rig
	r.Now = r.Floor
	rigs[model] = r
	return r
end

local function applyPose(rig: Rig, pose: Pose)
	rig.Last = pose
	local floor = rig.Floor
	local turn = pose.Turn
	if turn then
		floor *= CFrame.Angles(0, rad(turn[2]), 0)
	end
	local shift = pose.Shift
	if shift then
		floor *= CFrame.new(shift[1], shift[2], shift[3])
	end
	rig.Now = floor
	table.clear(rig.Memo)
	local actor = rig.Actor
	if actor then
		IntroRig.apply(actor, pose, floor)
		rig.RootCF = actor.Root.CFrame
		for key, j in actor.Joints do
			local tr = j.Transform
			rig.T[key] = tr
			if EDIT then
				j.C0 = rig.Base[key] * tr
				j.Transform = IDENT
			end
		end
	else
		local off = pose.Off
		local u = rig.Unit
		local cf = floor * CFrame.new(if off then off[1] * u else 0, rig.Stand + (if off then off[2] * u else 0), if off then off[3] * u else 0)
		local w, r = pose.Waist, pose.Root
		local pitch = (if w then w[1] * 0.5 else 0) + (if r then r[1] else 0)
		cf *= CFrame.Angles(rad(pitch), 0, rad(if r then r[3] else 0))
		rig.Root.CFrame = cf
		rig.RootCF = cf
	end
end

-- the palm, just past the fingers, in the avatar's axes (X right, Y up, Z back when the arm hangs): IntroCutscene's
-- hand props (Hand.CFrame * HandFix * CFrame.new(0, -HandReach, 0))
local function handCF(rig: Rig, left: boolean?): CFrame
	local actor = rig.Actor
	if actor then
		if left then
			return partCF(rig, "LW") * rig.LeftFix * CFrame.new(0, -actor.HandReach, 0)
		end
		return partCF(rig, "RW") * actor.HandFix * CFrame.new(0, -actor.HandReach, 0)
	end
	local arm = if left then rig.ArmL else rig.Arm
	if arm then
		return arm.CFrame * CFrame.new(0, -arm.Size.Y / 2 - 0.1, 0)
	end
	return rig.RootCF * CFrame.new(if left then -1.5 else 1.5, -1, -0.4)
end
local function torsoCF(rig: Rig): CFrame
	return if rig.Actor and rig.Actor.Joints.Waist then partCF(rig, "Waist") else rig.RootCF * CFrame.new(0, 0.5 * rig.Unit, 0)
end
local function headCF(rig: Rig): CFrame
	return if rig.Actor and rig.Actor.Joints.Neck then partCF(rig, "Neck") else rig.RootCF * CFrame.new(0, 1.5 * rig.Unit, 0)
end

-- ===== the effects budget =====
local function reducedNow(): boolean
	local lp = Players.LocalPlayer
	local ok, rm = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	return (lp ~= nil and lp:GetAttribute("ReduceEffects") == true) or (ok and rm == true)
end

-- ===== sounds (Assets/Sounds by name, Shared/Feedback cues; never in Studio Edit) =====
local soundFolder: Instance? = nil
local fbModule: any = nil
local function feedback(): any?
	if EDIT or not RunService:IsClient() then
		return nil
	end
	if fbModule == nil then
		local ok, m = pcall(function()
			return require(Shared:WaitForChild("Feedback") :: ModuleScript)
		end)
		fbModule = if ok then m else false
	end
	return if fbModule then fbModule else nil
end
local function sound(name: string, volume: number?, speed: number?, fixed: boolean?)
	local fb = feedback()
	if not fb then
		return
	end
	if not soundFolder then
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		soundFolder = assets and assets:FindFirstChild("Sounds")
	end
	local s = soundFolder and soundFolder:FindFirstChild(name)
	if s and s:IsA("Sound") then
		pcall(fb.playId, s.SoundId, s.Volume * (volume or 1), speed or 1, nil, nil, nil, fixed)
	end
end
local function cue(name: string, volume: number?, speed: number?)
	local fb = feedback()
	if fb then
		pcall(fb.play, name, { volume = volume, speed = speed })
	end
end
-- the slam: Feedback's KO pan bonk alone (its cue adds a comic falling horn), slowed into a heavy clang
local function clang(volume: number, speed: number)
	local fb = feedback()
	if fb then
		pcall(fb.playId, "rbxassetid://9117197405", volume, speed, nil, 0.9, nil, true)
	end
end

-- ===== the show (a driver) =====
type Prop = {
	Inst: PVInstance,
	Model: Model?,
	Part: BasePart?,
	Size0: Vector3, -- a part's full size
	Scale0: number, -- a model's full scale
	Box: Vector3, -- its full bounding size
	S: number, -- its scale now
	Own: boolean, -- made for this show (destroyed after it); false = the stage's own Safe / OfficeChair
	Home: CFrame?,
	Shown: boolean,
}
type Anim = { E: number, Dur: number, Fn: (x: number, e: number) -> (), Kill: { Instance } }
type Def = {
	Length: number,
	Keys: { { any } }, -- { at, PoseFn, blend seconds, "back" | nil }
	Events: { { any } }, -- { at, (d) -> () }
	Mod: ((d: any, t: number, pose: Pose) -> ())?,
	Props: ((d: any, t: number) -> ())?,
	Stage: ((d: any, t: number) -> (number, number, number))?, -- light dim, key light, vault glow
	QuickHide: { string }?,
	Idle: { Pose: PoseFn, Props: ((d: any, t: number) -> ())?, Events: { { any } }?, BlendIn: number? },
}
export type Handle = {
	Stop: (self: Handle) -> (),
	Skip: (self: Handle) -> (),
	Seek: (self: Handle, t: number) -> (),
	Finished: RBXScriptSignal,
	Done: boolean,
	Length: number,
	ClassId: string,
	Kind: string,
}

local DEF: { [string]: Def } = {}
local H: any = {} -- the classes' own helpers and places (a table keeps the chunk's locals few)

local PROP_SRC: { [string]: { path: { string }, scale: number } } = {
	Sack = { path = { "Assets", "Bags", "MoneySack" }, scale = 0.72 },
	Bundle = { path = { "Assets", "MoneyBundle" }, scale = 0.5 },
	Backpack = { path = { "Assets", "Bags", "HeistBackpack" }, scale = 0.8 },
	Token = { path = { "Assets", "Events", "Token" }, scale = 0.32 },
	GoldBar = { path = { "Assets", "GoldBar" }, scale = 0.55 },
	Bat = { path = { "Assets", "Weapons", "BaseballBat" }, scale = 1 },
	Diamond = { path = { "Assets", "Diamond" }, scale = 0.85 },
}
-- the stage's own props (ClassStage/Props); without a stage, a copy of the lobby's at this scale
local STAGE_PROP: { [string]: { name: string, scale: number } } = {
	Safe = { name = "Safe", scale = 0.6 },
	Chair = { name = "OfficeChair", scale = 0.72 }, -- the seat at the seated hips (the stage's own copy is a wider, lower boss chair)
}
local propOwner: { [Instance]: any } = setmetatable({}, { __mode = "k" }) :: any

local function findPath(root: Instance, path: { string }): Instance?
	local cur: Instance? = root
	for _, name in path do
		cur = cur and cur:FindFirstChild(name)
	end
	return cur
end
local function quiet(inst: Instance)
	for _, d in inst:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.CastShadow = false
		elseif d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("Light") or d:IsA("ProximityPrompt") or d:IsA("ClickDetector") then
			d:Destroy()
		end
	end
	if inst:IsA("BasePart") then
		inst.Anchored = true
		inst.CanCollide = false
		inst.CanTouch = false
		inst.CanQuery = false
		inst.CastShadow = false
	end
end
local function setShown(inst: Instance, shown: boolean)
	for _, d in inst:GetDescendants() do
		if d:IsA("BasePart") then
			local t0 = d:GetAttribute("ShowTransparency")
			d.Transparency = if shown then (if typeof(t0) == "number" then t0 else 0) else 1
		end
	end
end

local function getProp(d: any, name: string): Prop?
	local p = d.Props[name]
	if p ~= nil then
		return if p then p else nil
	end
	local kind = string.gsub(name, "%d+$", "")
	local made: Prop? = nil
	local stageDef = STAGE_PROP[kind]
	if stageDef then
		local stage = d.Stage
		local folder = stage and stage:FindFirstChild("Props")
		local src = folder and folder:FindFirstChild(stageDef.name)
		if src and src:IsA("Model") then
			local prev = propOwner[src]
			if prev and prev ~= d and prev.Props[name] then
				prev.Props[name] = false -- taken over by this show
			end
			propOwner[src] = d
			local _, box = src:GetBoundingBox()
			made = { Inst = src, Model = src, Size0 = Vector3.zero, Scale0 = src:GetScale(), Box = box, S = 1, Own = false, Home = src:GetPivot(), Shown = false }
			if src:GetAttribute("ClassRevealHome") == nil then
				src:SetAttribute("ClassRevealHome", src:GetPivot())
			end
			local home = src:GetAttribute("ClassRevealHome")
			if typeof(home) == "CFrame" then
				(made :: Prop).Home = home
			end
			local s0 = src:GetAttribute("ClassRevealScale")
			if typeof(s0) == "number" then
				(made :: Prop).Scale0 = s0
			else
				src:SetAttribute("ClassRevealScale", src:GetScale())
			end
		else
			local lobby = findPath(workspace, { "Lobby", "Details", "Decor", stageDef.name })
			if lobby and lobby:IsA("Model") then
				local m = lobby:Clone()
				quiet(m)
				m:ScaleTo(m:GetScale() * stageDef.scale)
				local cf0, size = m:GetBoundingBox()
				m.WorldPivot = CFrame.new(cf0.Position - V3(0, size.Y / 2, 0)) * cf0.Rotation
				m.Parent = d.Folder
				made = { Inst = m, Model = m, Size0 = Vector3.zero, Scale0 = m:GetScale(), Box = size, S = 1, Own = true, Shown = true }
			end
		end
	else
		local src = PROP_SRC[kind]
		local found = src and findPath(ReplicatedStorage, src.path)
		if src and found and (found:IsA("Model") or found:IsA("BasePart")) then
			local c = found:Clone()
			quiet(c)
			if c:IsA("Model") then
				c:ScaleTo(c:GetScale() * src.scale)
				local _, box = c:GetBoundingBox()
				made = { Inst = c, Model = c, Size0 = Vector3.zero, Scale0 = c:GetScale(), Box = box, S = 1, Own = true, Shown = true }
			elseif c:IsA("BasePart") then
				c.Size *= src.scale
				made = { Inst = c, Part = c, Size0 = c.Size, Scale0 = 1, Box = c.Size, S = 1, Own = true, Shown = true }
			end
			c.Name = "ClassProp_" .. name
			c.Parent = d.Folder
		end
	end
	d.Props[name] = made or false
	return made
end

local function hideProp(d: any, p: Prop)
	p.Shown = false
	if p.Own then
		p.Inst:PivotTo(d.Rig.Floor * HIDE)
	else
		setShown(p.Inst, false)
		if p.Home then
			p.Inst:PivotTo(p.Home)
		end
	end
end
local function setScale(p: Prop, k: number)
	if abs(k - p.S) > 0.004 then
		p.S = k
		if p.Model then
			p.Model:ScaleTo(p.Scale0 * max(k, 0.02))
		elseif p.Part then
			p.Part.Size = p.Size0 * max(k, 0.02)
		end
	end
end
-- put a prop at cf (its pivot: a bag's bottom centre, a part's centre, the bat's grip) at scale s; nil or ~0 hides it
local function place(d: any, name: string, cf: CFrame?, s: number?)
	local p = getProp(d, name)
	if not p then
		return
	end
	local k = (s or 1) * d.PropMul
	if not cf or k < 0.03 then
		if p.Shown then
			hideProp(d, p)
		end
		return
	end
	if not p.Shown then
		p.Shown = true
		if not p.Own then
			setShown(p.Inst, true)
		end
	end
	setScale(p, k)
	p.Inst:PivotTo(cf)
end
-- a CFrame at pos whose axis `axis` (in the prop's own space) points along dir
local function aim(pos: Vector3, dir: Vector3, axis: Vector3, roll: number?): CFrame
	local cf = CFrame.lookAt(pos, pos + dir) * CFrame.Angles(0, 0, roll or 0)
	return cf * CFrame.lookAt(Vector3.zero, axis):Inverse()
end

-- ===== effects =====
local TEX = {
	Spark = "rbxasset://textures/particles/sparkles_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Cash = "rbxassetid://127823361876500", -- the lobby's falling cash (Workspace/Lobby/AmbientFX/CashVolume)
}
local function holderAt(d: any, cf: CFrame, size: Vector3?): Part
	local p = Instance.new("Part")
	p.Name = "ClassFx"
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = size or V3(0.2, 0.2, 0.2)
	p.CFrame = cf
	p.Parent = d.Folder
	return p
end
local function animate(d: any, dur: number, fn: (x: number, e: number) -> (), kill: { Instance }?)
	local a: Anim = { E = 0, Dur = dur, Fn = fn, Kill = kill or {} }
	table.insert(d.Anims, a)
	fn(0, 0)
end
local function seq(c: Color3 | ColorSequence): ColorSequence
	return if typeof(c) == "ColorSequence" then c else ColorSequence.new(c :: Color3)
end
-- a one-off particle burst (count within the reduced-effects budget)
local function burst(d: any, at: Vector3, kind: string, color: Color3 | ColorSequence, count: number, scale: number?)
	local n = min(count, d.Budget)
	if n <= 0 then
		return
	end
	d.Budget -= n
	local k = scale or 1
	local h = holderAt(d, CFrame.new(at))
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Color = seq(color)
	e.LightInfluence = 0
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-180, 180)
	e.SpreadAngle = Vector2.new(180, 180)
	local life = 0.8
	if kind == "Smoke" then
		e.Texture = TEX.Smoke
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7 * k), NumberSequenceKeypoint.new(1, 2.4 * k) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
		e.Lifetime = NumberRange.new(0.5, 0.8)
		e.Speed = NumberRange.new(3 * k, 6 * k)
		e.SpreadAngle = Vector2.new(80, 15)
		e.EmissionDirection = Enum.NormalId.Top
		e.Drag = 5
		e.Acceleration = V3(0, 1.5, 0)
		life = 0.8
	elseif kind == "Fire" then
		e.Texture = TEX.Fire
		e.LightEmission = 0.9
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.3 * k), NumberSequenceKeypoint.new(1, 0.1) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
		e.Lifetime = NumberRange.new(0.35, 0.65)
		e.Speed = NumberRange.new(2 * k, 6 * k)
		e.Acceleration = V3(0, 7, 0)
		e.Drag = 3
		life = 0.7
	elseif kind == "Cash" then
		e.Texture = TEX.Cash
		e.Size = NumberSequence.new(0.45 * k)
		e.Lifetime = NumberRange.new(0.8, 1.2)
		e.Speed = NumberRange.new(6 * k, 11 * k)
		e.SpreadAngle = Vector2.new(45, 45)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = V3(0, -22, 0)
		e.LightInfluence = 1
		life = 1.25
	else -- "Spark"
		e.Texture = TEX.Spark
		e.LightEmission = 1
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5 * k), NumberSequenceKeypoint.new(1, 0) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0.6) })
		e.Lifetime = NumberRange.new(0.45, 0.9)
		e.Speed = NumberRange.new(7 * k, 14 * k)
		e.Drag = 4
		e.Acceleration = V3(0, -5, 0)
		life = 0.95
	end
	e.Parent = h
	if not EDIT then
		e:Emit(n)
	end
	animate(d, life, function() end, { h })
end
-- a glowing ring on the floor that widens and fades (16 Neon segments: the place has no ring mesh)
local function wave(d: any, cf: CFrame, color: Color3, r0: number, r1: number, dur: number, width: number?)
	if d.Reduced then
		r1 = r0 + (r1 - r0) * 0.6
	end
	local w = width or 0.22
	local segs: { Instance } = {}
	for i = 1, 16 do
		local s = Instance.new("Part")
		s.Name = "ClassWave"
		s.Anchored = true
		s.CanCollide = false
		s.CanTouch = false
		s.CanQuery = false
		s.CastShadow = false
		s.Material = Enum.Material.Neon
		s.Color = color
		s.Size = V3(0.2, 0.1, w)
		s.Parent = d.Folder
		segs[i] = s
	end
	animate(d, dur, function(x)
		local e = outCubic(x)
		local r = r0 + (r1 - r0) * e
		local len = 2 * pi * r / 16 * 1.08
		for i, s in segs do
			local a = (i - 1) / 16 * 2 * pi
			local part = s :: BasePart
			part.Size = V3(len, 0.1, w * (1 - 0.6 * x))
			part.CFrame = cf * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.06, -r)
			part.Transparency = 0.1 + 0.9 * x
		end
	end, segs)
end
-- light rays: beams from a point (a function of nothing, so it can follow a prop) to targets
local function rays(d: any, from: () -> Vector3, targets: { Vector3 }, colors: { Color3 }, dur: number, width: number)
	local h = holderAt(d, CFrame.new(from()))
	local a0 = Instance.new("Attachment")
	a0.Parent = h
	local beams: { Beam } = {}
	local ends: { Attachment } = {}
	for i, target in targets do
		local a1 = Instance.new("Attachment")
		a1.Parent = h
		a1.WorldPosition = target
		ends[i] = a1
		local b = Instance.new("Beam")
		b.Attachment0 = a0
		b.Attachment1 = a1
		b.FaceCamera = true
		b.LightEmission = 1
		b.LightInfluence = 0
		b.Segments = 1
		b.Color = ColorSequence.new(colors[(i - 1) % #colors + 1])
		b.Width0 = 0.15
		b.Width1 = 0
		b.Parent = h
		beams[i] = b
	end
	animate(d, dur, function(x)
		h.CFrame = CFrame.new(from())
		for i, a in ends do
			a.WorldPosition = targets[i]
		end
		local grow = outCubic(x / 0.25)
		local fade = 1 - smoother((x - 0.55) / 0.45)
		for i, b in beams do
			local flicker = 0.85 + 0.15 * sin(x * 30 + i * 1.7)
			b.Width0 = 0.18 * grow
			b.Width1 = width * grow * flicker
			b.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1 - 0.85 * fade), NumberSequenceKeypoint.new(1, 1) })
		end
	end, { h })
end
local function flashLight(d: any, at: Vector3, color: Color3, peak: number, range: number, dur: number)
	if d.Reduced then
		peak *= 0.4
	end
	local h = holderAt(d, CFrame.new(at))
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Shadows = false
	l.Brightness = 0
	l.Parent = h
	animate(d, dur, function(x)
		l.Brightness = peak * (if x < 0.12 then x / 0.12 else 1 - smoother((x - 0.12) / 0.88))
	end, { h })
end
-- a trail on a part (two attachments across it); returns the Trail, made once per name
local function trail(d: any, name: string, part: BasePart?, color: Color3, width: number, life: number): Trail?
	local t = d.Trails[name]
	if t ~= nil then
		return if t then t else nil
	end
	if not part then
		d.Trails[name] = false
		return nil
	end
	local a0 = Instance.new("Attachment")
	a0.Name = "ClassTrailA"
	a0.Position = V3(0, width / 2, 0)
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Name = "ClassTrailB"
	a1.Position = V3(0, -width / 2, 0)
	a1.Parent = part
	local tr = Instance.new("Trail")
	tr.Attachment0 = a0
	tr.Attachment1 = a1
	tr.Color = ColorSequence.new(color)
	tr.LightEmission = 1
	tr.LightInfluence = 0
	tr.FaceCamera = true
	tr.Lifetime = life
	tr.MinLength = 0.05
	tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) })
	tr.Enabled = false
	tr.Parent = part
	table.insert(d.Owned, a0)
	table.insert(d.Owned, a1)
	table.insert(d.Owned, tr)
	d.Trails[name] = tr
	return tr
end
local function partOf(p: Prop?): BasePart?
	if not p then
		return nil
	end
	if p.Part then
		return p.Part
	end
	local m = p.Model
	if m then
		local best: BasePart? = nil
		for _, x in m:GetDescendants() do
			if x:IsA("BasePart") and x.Transparency < 1 and (not best or x.Size.Magnitude > (best :: BasePart).Size.Magnitude) then
				best = x
			end
		end
		return best
	end
	return nil
end
local function nudge(d: any, amp: number, dur: number, kind: string?)
	table.insert(d.Shakes, { E = 0, Amp = amp, Dur = dur, Kind = kind or "shake" })
end
local function beat(d: any, name: string)
	local fn = d.Opts.onBeat
	if typeof(fn) == "function" then
		task.spawn(function()
			pcall(fn, name)
		end)
	end
end
local function colorOf(id: string): Color3
	local c = ClassConfig.ById and ClassConfig.ById[id]
	return if c and typeof(c.Color) == "Color3" then c.Color else Color3.fromRGB(255, 214, 120)
end
local function tierOf(id: string): number
	local c = ClassConfig.ById and ClassConfig.ById[id]
	return if c and typeof(c.Tier) == "number" then c.Tier else 1
end
-- a prismatic class (ClassConfig Gradient): its colours, else nil
local function gradientOf(id: string): { Color3 }?
	local c = ClassConfig.ById and ClassConfig.ById[id]
	local g = c and c.Gradient
	if typeof(g) ~= "table" then
		return nil
	end
	local out = {}
	for _, col in g do
		if typeof(col) == "Color3" then
			table.insert(out, col)
		end
	end
	return if #out >= 2 then out else nil
end
local function burstColor(id: string): Color3 | ColorSequence
	local g = gradientOf(id)
	if g then
		local kps = {}
		for i, col in g do
			table.insert(kps, ColorSequenceKeypoint.new((i - 1) / (#g - 1), col))
		end
		return ColorSequence.new(kps)
	end
	return colorOf(id)
end
local PRISM = {
	Color3.fromRGB(255, 255, 255), Color3.fromRGB(0, 229, 255), Color3.fromRGB(255, 92, 205), Color3.fromRGB(255, 197, 61),
	Color3.fromRGB(160, 120, 255), Color3.fromRGB(110, 255, 170),
}

-- in the actor's floor space (feet at the origin, facing -Z, +X = his right): a world CFrame
local function F(d: any, x: number, y: number, z: number): CFrame
	return d.Rig.Floor * CFrame.new(x, y, z)
end

-- the rarity hero beat shared by every class: a burst at the chest, a ring at the feet, a flash, the camera push
local function heroBurst(d: any)
	local rig = d.Rig
	local col = burstColor(d.ClassId)
	local chest = torsoCF(rig).Position
	burst(d, chest, "Spark", col, 26, 1)
	if tierOf(d.ClassId) >= 5 then
		burst(d, chest + UP * 1.5, "Cash", Color3.new(1, 1, 1), 14, 1)
	end
	wave(d, rig.Floor, colorOf(d.ClassId), 1.2, 5, 0.6, 0.3)
	d.Flash = 1
	beat(d, "hero")
	local tier = tierOf(d.ClassId)
	if tier >= 5 then
		cue("Success", 1.1, 0.95)
		sound("CoinCascade", 0.8)
	elseif tier >= 3 then
		cue("Success", 1, 1.1)
		sound("CoinChing", 0.7)
	else
		cue("Good", 1.2)
		sound("CoinChing", 0.7)
	end
end

-- ===== the seven classes =====
-- BAGMAN (2.5 s): arms open, a sack drops into them, knees buckle; a bundle pops out, he stuffs it back with a guilty
-- glance; the sack goes on his shoulder, two pats, a proud fist pump. Idle: bounces the sack on his shoulder.
function H.sackHug(d: any): CFrame
	local u = d.Rig.Unit
	return torsoCF(d.Rig) * CFrame.new(0, -1.5 * u, -1.25 * u)
end
function H.sackShoulder(d: any): CFrame
	local u = d.Rig.Unit
	return torsoCF(d.Rig) * CFrame.new(1.0 * u, 0.62 * u, 0.32 * u) * CFrame.Angles(rad(8), 0, rad(-16))
end
DEF.bagman = {
	Length = 2.5,
	Keys = {
		{ 0.0, P.ready, 0 },
		{ 0.12, P.armsUp, 0.2, "back" },
		{ 0.6, P.hugSack, 0.08 },
		{ 1.2, P.stuffSack, 0.14 },
		{ 1.38, P.sackShoulder, 0.22 },
		{ 1.58, P.patSack, 0.12 },
		{ 1.9, P.heroBagman, 0.3, "back" },
	},
	Mod = function(d, t, pose)
		if t >= 0.8 and t < 1.12 then
			look(pose, 10 * prog(t, 0.8, 1.1), 26 * bump(prog(t, 0.8, 1.15)))
		end
		if t >= 1.58 and t < 1.92 then
			add(pose, "LE", -22 * (pulse(t, 1.62, 0.12) + pulse(t, 1.76, 0.12)), 0, 0)
		end
	end,
	Props = function(d, t)
		local rig = d.Rig
		local u = rig.Unit
		local above = CFrame.new(headCF(rig).Position + UP * 2.6 * u) * rig.Floor.Rotation
		local hug = H.sackHug(d) * CFrame.new(0, -0.3 * exp(-max(0, t - 0.6) * 9) * (if t >= 0.6 then 1 else 0), 0)
		if t < 0.3 then
			place(d, "Sack", nil)
		elseif t < 0.42 then
			local x = prog(t, 0.3, 0.42)
			place(d, "Sack", above * CFrame.Angles(0, (1 - x) * 1.2, 0), backOut(x))
		elseif t < 0.6 then
			local x = inQuad(prog(t, 0.42, 0.6))
			place(d, "Sack", above:Lerp(hug, x) * CFrame.Angles(rad(22) * (1 - x), 0, rad(-14) * sin(x * pi)))
		elseif t < 1.36 then
			place(d, "Sack", hug)
		elseif t < 1.6 then
			local x = smoother(prog(t, 1.36, 1.6))
			local cf = hug:Lerp(H.sackShoulder(d), x)
			place(d, "Sack", cf + UP * 0.7 * u * sin(x * pi))
		else
			local h = pulse(t, 1.62, 0.12) + pulse(t, 1.76, 0.12)
			place(d, "Sack", H.sackShoulder(d) * CFrame.new(0, -0.06 * h, 0))
		end
		-- the bundle: out of the top, up, caught, pushed back in
		local top = hug * CFrame.new(0, 1.7 * u, 0)
		if t < 0.82 then
			place(d, "Bundle", nil)
		elseif t < 1.1 then
			local x = prog(t, 0.82, 1.1)
			local to = handCF(rig).Position
			place(d, "Bundle", CFrame.new(arc(top.Position, to, 1.6 * u, x)) * rig.Floor.Rotation * CFrame.Angles(x * 7, x * 4, 0), backOut(prog(t, 0.82, 0.92)))
		elseif t < 1.38 then
			local s = 1 - smoother(prog(t, 1.27, 1.38))
			local hand = handCF(rig)
			local cf = if t < 1.24 then hand else hand:Lerp(top, smoother(prog(t, 1.24, 1.36)))
			place(d, "Bundle", cf, s)
		else
			place(d, "Bundle", nil)
		end
	end,
	Events = {
		{ 0.0, function(d) beat(d, "anticipation") end },
		{ 0.3, function(d)
			beat(d, "prop")
			sound("GrabPop1", 0.9)
			burst(d, headCF(d.Rig).Position + UP * 2.6, "Smoke", Color3.fromRGB(200, 200, 210), 5, 0.6)
		end },
		{ 0.6, function(d)
			beat(d, "action")
			sound("GrabRustle1", 1)
			cue("DepositDump", 1.2, 0.9)
			burst(d, d.Rig.Floor.Position, "Smoke", Color3.fromRGB(190, 192, 200), 10, 1)
			nudge(d, 0.18, 0.3, "dip")
		end },
		{ 0.84, function() sound("GrabPop2", 0.8) end },
		{ 1.1, function(d)
			beat(d, "accent")
			sound("CoinChing", 0.8)
		end },
		{ 1.28, function() sound("GrabRustle2", 0.8) end },
		{ 1.44, function() sound("GrabRustleB1", 0.8) end },
		{ 1.64, function() sound("GrabRustleC1", 0.5) end },
		{ 1.78, function() sound("GrabRustleC2", 0.5) end },
		{ 1.9, heroBurst },
	},
	Idle = {
		Pose = function(t)
			local h = abs(sin(t * pi))
			local p = P.sackShoulder(t, nil)
			p.Off = { 0, -0.12 * (1 - h), 0 }
			p.LH = { 10 * (1 - h), 0, -6 }
			p.LK = { -22 * (1 - h), 0, 0 }
			p.RH = { 10 * (1 - h), 0, 6 }
			p.RK = { -22 * (1 - h), 0, 0 }
			p.LS = { 10, 0, -40 }
			p.LE = { 100, 0, 0 }
			p.LW = { 0, 0, 30 }
			return p
		end,
		Props = function(d, t)
			local h = abs(sin(t * pi))
			place(d, "Sack", H.sackShoulder(d) * CFrame.new(0, 0.16 * h * d.Rig.Unit, 0) * CFrame.Angles(0, 0, rad(-4) * h))
			place(d, "Bundle", nil)
		end,
		Events = { { 0.02, function() sound("GrabRustleC3", 0.25) end } },
	},
}

-- PICKPOCKET (2.5 s): glances left and right, reaches behind his back, a bundle flicks up spinning; he catches it
-- without looking, finger to the lips, slips it into a pocket and pats it. Idle: pats the pocket, shifts, glances.
DEF.pickpocket = {
	Length = 2.5,
	Keys = {
		{ 0.0, R("nervous"), 0 },
		{ 0.35, P.reachBack, 0.18 },
		{ 0.62, P.flick, 0.1, "back" },
		{ 0.85, P.catchCool, 0.22 },
		{ 1.22, P.shh, 0.16 },
		{ 1.5, P.pocket, 0.16 },
		{ 1.72, P.patPocket, 0.08 },
		{ 1.9, P.heroPick, 0.3, "back" },
	},
	Props = function(d, t)
		local rig = d.Rig
		local u = rig.Unit
		local behind = torsoCF(rig) * CFrame.new(0.9 * u, -1.1 * u, 0.7 * u)
		local tr = trail(d, "Bundle", partOf(getProp(d, "Bundle")), colorOf("pickpocket"), 0.5, 0.25)
		if tr then
			tr.Enabled = t >= 0.64 and t < 1.08 and not d.Reduced
		end
		if t < 0.55 then
			place(d, "Bundle", nil)
		elseif t < 0.65 then
			place(d, "Bundle", handCF(rig), backOut(prog(t, 0.55, 0.65)))
		elseif t < 1.05 then
			local x = prog(t, 0.65, 1.05)
			local to = handCF(rig).Position
			place(d, "Bundle", CFrame.new(arc(behind.Position, to, 3.2 * u, smoother(x))) * rig.Floor.Rotation * CFrame.Angles(x * 4 * pi, x * 2 * pi, 0))
		elseif t < 1.72 then
			place(d, "Bundle", handCF(rig), 1 - smoother(prog(t, 1.6, 1.72)))
		else
			place(d, "Bundle", nil)
		end
	end,
	Events = {
		{ 0.0, function(d) beat(d, "anticipation") end },
		{ 0.55, function(d)
			beat(d, "prop")
			sound("GrabRustleB2", 0.7)
		end },
		{ 0.65, function(d)
			beat(d, "action")
			sound("GrabPop1", 0.8)
			burst(d, handCF(d.Rig).Position, "Spark", colorOf("pickpocket"), 8, 0.5)
		end },
		{ 1.05, function(d)
			beat(d, "accent")
			sound("CoinChing", 0.8)
			burst(d, handCF(d.Rig).Position, "Spark", colorOf("pickpocket"), 10, 0.6)
		end },
		{ 1.62, function() sound("GrabRustleC3", 0.7) end },
		{ 1.76, function() sound("GrabRustleC4", 0.4) end },
		{ 1.9, heroBurst },
	},
	Idle = {
		Pose = function(t)
			local ph = t % LOOP
			local p = RP.hips(t)
			local sway = sin(t * pi)
			p.Root = { 0, 0, 3 * sway }
			p.LH = { 0, 0, -6 - 3 * sway }
			p.RH = { 0, 0, 6 - 3 * sway }
			local pat = smoother(ph / 0.3) * (1 - smoother((ph - 0.9) / 0.3))
			local tap = max(0, sin(ph * 19)) * pat
			p.RS = { -6 * pat + 10 * (1 - pat), 0, 22 * pat + 44 * (1 - pat) }
			p.RE = { 48 * pat + 104 * (1 - pat) + 14 * tap, 0, 0 }
			p.RW = { 0, 0, -18 * pat - 30 * (1 - pat) }
			look(p, 34 * sin(ph / LOOP * 2 * pi + 1.2), -6 * pat)
			return p
		end,
		Props = function(d) place(d, "Bundle", nil) end,
		Events = { { 0.3, function() sound("GrabRustleC4", 0.2) end } },
	},
}

-- GETAWAY RUNNER (3.0 s): kicks the backpack up and swings it on, two strap tugs, the sprinter's crouch, a sprint on
-- the spot, a skid stop with a lean back, taps his wrist and points ahead. Idle: a light jog on the spot.
function H.packBack(d: any): CFrame
	local u = d.Rig.Unit
	return torsoCF(d.Rig) * CFrame.new(0, -1.05 * u, 0.95 * u) * CFrame.Angles(rad(-6), pi, 0)
end
DEF.runner = {
	Length = 3.0,
	Keys = {
		{ 0.0, P.ready, 0 },
		{ 0.32, P.kick, 0.14, "back" },
		{ 0.62, P.swingOn, 0.18 },
		{ 0.8, P.straps, 0.12 },
		{ 1.18, P.sprintSet, 0.22 },
		{ 1.45, P.runFast, 0.1 },
		{ 2.05, P.skid, 0.08, "back" },
		{ 2.24, R("watch"), 0.12 },
		{ 2.4, R("point"), 0.25, "back" },
	},
	Mod = function(d, t, pose)
		if t >= 0.8 and t < 1.2 then
			local k = pulse(t, 0.84, 0.14) + pulse(t, 1.02, 0.14)
			add(pose, "LS", -16 * k, 0, 0)
			add(pose, "RS", -16 * k, 0, 0)
			add(pose, "Off", 0, -0.05 * k, 0)
		end
	end,
	Props = function(d, t)
		local rig = d.Rig
		local u = rig.Unit
		local ground = F(d, 0.3, 0, -1.35) * CFrame.Angles(0, rad(20), 0)
		if t < 0.08 then
			place(d, "Backpack", nil)
		elseif t < 0.45 then
			place(d, "Backpack", ground, backOut(prog(t, 0.08, 0.28)))
		elseif t < 0.78 then
			local x = smoother(prog(t, 0.45, 0.78))
			local back = H.packBack(d)
			local cf = ground:Lerp(back, x)
			place(d, "Backpack", (cf + UP * 2.4 * u * sin(x * pi)) * CFrame.Angles(-x * 2 * pi, 0, 0))
		else
			place(d, "Backpack", H.packBack(d))
		end
		-- speed trails on the hands and feet while he sprints
		if not d.Reduced and rig.Actor then
			local on = t >= 1.42 and t < 2.12
			for _, name in { "LeftHand", "RightHand", "LeftFoot", "RightFoot" } do
				local part = rig.Model:FindFirstChild(name)
				local tr = trail(d, name, if part and part:IsA("BasePart") then part else nil, colorOf("runner"), 0.35, 0.18)
				if tr then
					tr.Enabled = on
				end
			end
		end
	end,
	Events = {
		{ 0.0, function(d) beat(d, "anticipation") end },
		{ 0.08, function(d)
			beat(d, "prop")
			sound("GrabPop1", 0.7)
		end },
		{ 0.45, function(d)
			beat(d, "action")
			sound("GrabRustleB2", 0.9)
			burst(d, F(d, 0.3, 0.3, -1.35).Position, "Smoke", Color3.fromRGB(190, 192, 200), 5, 0.6)
		end },
		{ 0.78, function() sound("GrabRustle3", 0.8) end },
		{ 0.86, function() sound("GrabRustleC4", 0.5) end },
		{ 1.04, function() sound("GrabRustleC5", 0.5) end },
		{ 1.45, function(d)
			beat(d, "accent")
			cue("BossLow", 0.9, 2.2)
		end },
		{ 2.05, function(d)
			sound("GrabRustleB3", 0.8)
			burst(d, F(d, 0, 0.2, -0.8).Position, "Smoke", Color3.fromRGB(190, 192, 200), 9, 0.9)
			nudge(d, 0.12, 0.25, "dip")
		end },
		{ 2.3, function() cue("Click", 0.8, 1.3) end },
		{ 2.4, heroBurst },
	},
	Idle = {
		Pose = function(t) return P.jog(t, nil) end,
		Props = function(d) place(d, "Backpack", H.packBack(d)) end,
	},
}

-- SMUGGLER (3.2 s): a purple hold, three bundles out of the coat, tossed up; they burst into flame and six
-- tokens rain down; he catches one, tucks it in the coat, dusts his hands, arms crossed. Idle: flicks an ember.
function H.burnAt(d: any, i: number): Vector3
	return F(d, -1.5 + (i - 1) * 1.5, 6.6 + 0.35 * (i % 2), -2.6).Position
end
H.TOKEN_LAND = { { -1.7, -1.3 }, { 1.6, -1.6 }, { -0.7, -2.4 }, { 2.3, -0.4 }, { -2.4, 0.2 }, { 0.9, -2.7 } }
DEF.smuggler = {
	Length = 3.2,
	Keys = {
		{ 0.0, P.rubHands, 0 },
		{ 0.3, P.coatReach, 0.18 },
		{ 0.5, P.fanOut, 0.1 },
		{ 0.92, R("windup"), 0.14 },
		{ 1.1, R("throw"), 0.07, "back" },
		{ 1.36, P.watchUp, 0.22 },
		{ 1.92, P.catchToken, 0.12, "back" },
		{ 2.18, P.coatReach, 0.14 },
		{ 2.36, P.dust, 0.12 },
		{ 2.6, R("armsCrossed"), 0.3, "back" },
	},
	Stage = function(d, t)
		return 1 - 0.4 * bump(prog(t, 0, 0.6)), 1, 0
	end,
	Props = function(d, t)
		local rig = d.Rig
		local u = rig.Unit
		local release = torsoCF(rig) * CFrame.new(1.0 * u, 1.4 * u, -0.6 * u)
		for i = 1, 3 do
			local name = "Bundle" .. i
			local born = 0.55 + (i - 1) * 0.12
			if t < born then
				place(d, name, nil)
			elseif t < 1.1 then
				local fan = handCF(rig) * CFrame.Angles(0, 0, rad((i - 2) * 18)) * CFrame.new(0, 0.05 * i, 0)
				place(d, name, fan, backOut(prog(t, born, born + 0.16)))
			elseif t < 1.55 then
				local x = prog(t, 1.1, 1.55)
				local p = arc(release.Position, H.burnAt(d, i), 1.2 * u, outCubic(x))
				place(d, name, CFrame.new(p) * rig.Floor.Rotation * CFrame.Angles(x * 6 + i, x * 3, 0))
			elseif t < 1.67 then
				place(d, name, CFrame.new(H.burnAt(d, i)) * rig.Floor.Rotation * CFrame.Angles(i, 0.5, 0), 1 - smoother(prog(t, 1.55, 1.67)))
			else
				place(d, name, nil)
			end
		end
		-- the tokens: out of the flames, raining onto the podium; token 1 is caught and tucked into the coat
		for i = 1, 6 do
			local name = "Token" .. i
			local born = 1.6 + (i - 1) * 0.05
			local from = H.burnAt(d, (i - 1) % 3 + 1)
			if t < born then
				place(d, name, nil)
			elseif i == 1 then
				if t < 2.0 then
					local x = prog(t, born, 2.0)
					local p = arc(from, handCF(rig).Position, 0.8, x)
					place(d, name, CFrame.new(p) * CFrame.Angles(0, x * 12, 0), backOut(prog(t, born, born + 0.15)))
				elseif t < 2.36 then
					place(d, name, handCF(rig) * CFrame.Angles(rad(90), 0, 0), 1 - smoother(prog(t, 2.24, 2.36))) -- the coin's face along the palm
				else
					place(d, name, nil)
				end
			else
				local land = H.TOKEN_LAND[i]
				local lands = 1.95 + (i - 1) * 0.06
				local ground = F(d, land[1], 0.12, land[2])
				if t < lands then
					local x = prog(t, born, lands)
					local p = from:Lerp(ground.Position, x) + UP * (0.8 * sin(x * pi))
					place(d, name, CFrame.new(p) * CFrame.Angles(x * 3, x * 14 + i, 0), backOut(prog(t, born, born + 0.15)))
				else
					local since = t - lands
					local hop = abs(sin(since * 14)) * exp(-since * 8) * 0.35
					local settle = smoother(since / 0.25)
					-- (the token's face is its Z axis: turned 90 degrees about X it lies flat, then a yaw about the vertical)
					place(d, name, (ground + UP * hop) * CFrame.Angles(0, i * 1.3, 0) * CFrame.Angles(rad(90) * settle, 0, 0))
				end
			end
		end
	end,
	Events = {
		{ 0.0, function(d) beat(d, "anticipation") end },
		{ 0.55, function(d)
			beat(d, "prop")
			sound("GrabPop1", 0.8)
		end },
		{ 0.67, function() sound("GrabPop2", 0.8) end },
		{ 0.79, function() sound("GrabPop3", 0.8) end },
		{ 1.1, function(d)
			beat(d, "action")
			cue("BossLow", 0.8, 1.8)
		end },
		{ 1.55, function(d)
			beat(d, "accent")
			sound("FurnaceFeed", 1)
			for i = 1, 3 do
				burst(d, H.burnAt(d, i), "Fire", ColorSequence.new(Color3.fromRGB(255, 170, 60), Color3.fromRGB(164, 92, 255)), 10, 1)
			end
			burst(d, H.burnAt(d, 2), "Spark", ColorSequence.new(Color3.fromRGB(255, 150, 60), Color3.fromRGB(190, 110, 255)), 16, 0.8)
			flashLight(d, H.burnAt(d, 2), Color3.fromRGB(255, 150, 80), 6, 22, 0.7)
			d.Flash = 0.6
		end },
		{ 1.64, function() sound("CoinCascade", 0.7) end },
		{ 2.0, function() sound("CoinChing", 0.8) end },
		{ 2.26, function() sound("GrabRustleC2", 0.6) end },
		{ 2.4, function() sound("GrabRustleC5", 0.35) end },
		{ 2.6, heroBurst },
	},
	Idle = {
		Pose = function(t) return P.flickIdle(t, nil) end,
		Props = function(d)
			for i = 1, 3 do
				place(d, "Bundle" .. i, nil)
			end
			place(d, "Token1", nil)
		end,
		Events = {
			{ 1.05, function(d)
				local at = (handCF(d.Rig) * CFrame.new(0, -0.1, 0)).Position
				burst(d, at, "Spark", ColorSequence.new(Color3.fromRGB(255, 150, 60), Color3.fromRGB(190, 110, 255)), 3, 0.35)
			end },
		},
	},
}

-- SAFECRACKER (3.5 s): a gold hold, a small safe rises out of the podium, he kneels with his ear on it, three dial
-- clicks, a silent beat, the safe jolts and gold light pours out, a gold bar pops into his hand, he stands and raises
-- it. Idle: leans on the safe, taps the bar into his palm.
H.SAFE_AT = V3(2.5, 0, -0.45) -- clear of his body from the camera, inside the podium's top
function H.safeCF(d: any): CFrame
	local pos = d.Rig.Floor * H.SAFE_AT
	local face = d.Rig.Floor * V3(-0.4, 0, -3.4) -- its door turned between the camera and the actor
	local dir = (face - pos) * V3(1, 0, 1)
	return CFrame.lookAt(pos, pos + dir.Unit)
end
function H.safeTop(d: any): Vector3
	local p = getProp(d, "Safe")
	local h = if p then p.Box.Y else 3
	return (H.safeCF(d) * CFrame.new(0, h, 0)).Position
end
DEF.safecracker = {
	Length = 3.5,
	Keys = {
		{ 0.0, P.ready, 0 },
		{ 0.3, P.turnSafe, 0.22 },
		{ 0.7, P.kneel, 0.3 },
		{ 1.8, P.kneelStartle, 0.07, "back" },
		{ 2.02, P.kneelReach, 0.16 },
		{ 2.32, P.standBar, 0.36 },
		{ 2.9, R("holdUp"), 0.25, "back" },
	},
	Stage = function(d, t)
		return 1 - 0.3 * bump(prog(t, 0, 0.6)) - 0.25 * bump(prog(t, 1.45, 1.9)), 1, 0
	end,
	Mod = function(d, t, pose)
		if t >= 0.95 and t < 1.65 then
			local k = pulse(t, 1.0, 0.14) + pulse(t, 1.25, 0.14) + pulse(t, 1.5, 0.14)
			add(pose, "RW", 0, 34 * k, 0)
			add(pose, "Neck", -4 * k, 0, 0)
		end
	end,
	Props = function(d, t)
		local base = H.safeCF(d)
		if t < 0.3 then
			place(d, "Safe", nil)
		else
			local p = getProp(d, "Safe")
			local h = if p then p.Box.Y else 3
			local rise = backOut(prog(t, 0.3, 0.8))
			local cf = base * CFrame.new(0, -h * (1 - rise), 0)
			if t >= 1.8 and t < 2.3 then
				local since = t - 1.8
				local j = exp(-since * 9)
				cf *= CFrame.new(sin(since * 70) * 0.07 * j, 0.12 * j * abs(sin(since * 30)), 0) * CFrame.Angles(0, 0, rad(3) * sin(since * 55) * j)
			end
			place(d, "Safe", cf)
		end
		local top = H.safeTop(d)
		if t < 2.0 then
			place(d, "GoldBar", nil)
		elseif t < 2.3 then
			local x = prog(t, 2.0, 2.3)
			place(d, "GoldBar", CFrame.new(arc(top, handCF(d.Rig).Position, 1.4, smoother(x))) * d.Rig.Floor.Rotation * CFrame.Angles(0, x * 5, x * 3), backOut(prog(t, 2.0, 2.14)))
		else
			place(d, "GoldBar", handCF(d.Rig))
		end
	end,
	Events = {
		{ 0.0, function(d) beat(d, "anticipation") end },
		{ 0.3, function(d)
			beat(d, "prop")
			sound("GrabRiseC", 0.9)
			burst(d, (d.Rig.Floor * H.SAFE_AT), "Smoke", Color3.fromRGB(255, 220, 150), 6, 0.7)
		end },
		{ 0.78, function() sound("GrabClinkB1", 0.7) end },
		{ 1.0, function(d)
			beat(d, "accent")
			sound("GrabClinkC1", 0.9, 1.0, true)
			nudge(d, 0.07, 0.18, "dip")
		end },
		{ 1.25, function(d)
			sound("GrabClinkC2", 0.9, 1.12, true)
			nudge(d, 0.08, 0.18, "dip")
		end },
		{ 1.5, function(d)
			sound("GrabClinkC3", 0.9, 1.26, true)
			nudge(d, 0.09, 0.18, "dip")
		end },
		{ 1.8, function(d)
			beat(d, "action")
			sound("GoldC1", 0.9)
			local c = H.safeCF(d)
			local from = function()
				return (c * CFrame.new(0, 1.4, -0.4)).Position
			end
			local targets = {}
			for i = 1, 7 do
				local a = rad(-70 + (i - 1) * (140 / 6))
				table.insert(targets, (c * CFrame.new(sin(a) * 7, 1.4 + cos(a) * 6, -2.2 - abs(cos(a)) * 2)).Position)
			end
			rays(d, from, targets, { Color3.fromRGB(255, 214, 90), Color3.fromRGB(255, 236, 160) }, 1.25, 1.6)
			flashLight(d, from(), Color3.fromRGB(255, 200, 90), 5, 18, 1.3)
			burst(d, from(), "Spark", Color3.fromRGB(255, 205, 70), 14, 0.8)
			nudge(d, 0.16, 0.3, "shake")
		end },
		{ 2.0, function() sound("GoldC2", 0.9) end },
		{ 2.3, function() sound("GrabClinkC3", 0.7, 0.9) end },
		{ 2.9, function(d)
			heroBurst(d)
			sound("GoldC3", 0.9)
		end },
	},
	Idle = {
		Pose = function(t) return P.leanSafe(t, nil) end,
		Props = function(d)
			place(d, "Safe", H.safeCF(d))
			place(d, "GoldBar", handCF(d.Rig))
		end,
		Events = {
			{ 0.5, function() sound("GrabClinkC1", 0.25, 0.8) end },
			{ 1.2, function() sound("GrabClinkC1", 0.25, 0.85) end },
		},
	},
}

-- ENFORCER (3.8 s): the lights dim, bat on the shoulder, he cracks his neck, taps the bat into his palm twice,
-- twirls it and slams it on the podium (a crimson ring, a short shake), then arms crossed with the bat under one arm
-- and a slow nod. Idle: rolls his shoulder, taps the bat.
function H.batDir(d: any, v: Vector3): Vector3
	return torsoCF(d.Rig):VectorToWorldSpace(v.Unit)
end
function H.batAxis(d: any): Vector3
	local cached = d.Vars.BatAxis
	if cached then
		return cached
	end
	local axis = V3(0, 0, -1)
	local p = getProp(d, "Bat")
	local m = p and p.Model
	local h = m and m.PrimaryPart
	local tip = m and m:FindFirstChild("Tip", true)
	if h and tip and tip:IsA("Attachment") then
		local v = h.CFrame:PointToObjectSpace(tip.WorldPosition)
		if v.Magnitude > 0.1 then
			axis = v.Unit
		end
	elseif m then
		local cf = m:GetBoundingBox()
		local ref = if h then h.CFrame else m:GetPivot()
		local v = ref:PointToObjectSpace(cf.Position)
		if v.Magnitude > 0.1 then
			axis = v.Unit
		end
	end
	d.Vars.BatAxis = axis
	return axis
end
function H.batGrip(d: any, dir: Vector3, roll: number?): CFrame
	return aim(handCF(d.Rig).Position, dir, H.batAxis(d), roll)
end
H.BAT_SHOULDER = V3(0.2, 0.62, 0.78)
H.BAT_UNDERARM = V3(-0.68, -0.5, -0.52) -- tucked under the left arm, the barrel out to the side, front and down
function H.batUnder(d: any): CFrame
	local u = d.Rig.Unit
	local pos = (torsoCF(d.Rig) * CFrame.new(-0.85 * u, -0.2 * u, 0.3 * u)).Position
	return aim(pos, H.batDir(d, H.BAT_UNDERARM), H.batAxis(d))
end
DEF.enforcer = {
	Length = 3.8,
	Keys = {
		{ 0.0, P.ready, 0 },
		{ 0.18, P.batRest, 0.22 },
		{ 0.8, P.batPalm, 0.2 },
		{ 1.5, P.twirl, 0.15 },
		{ 2.0, P.slamUp, 0.2 },
		{ 2.27, P.slamDown, 0.06 },
		{ 2.62, R("armsCrossed"), 0.4 },
		{ 3.2, P.heroEnforcer, 0.3 },
	},
	Stage = function(d, t)
		local down = smoother(prog(t, 0, 0.3)) * (1 - smoother(prog(t, 2.3, 2.9)))
		return 1 - 0.5 * down, 1 - 0.15 * down, 0
	end,
	Mod = function(d, t, pose)
		if t >= 0.3 and t < 0.8 then
			local l, r = pulse(t, 0.34, 0.2), pulse(t, 0.58, 0.2)
			add(pose, "Neck", 0, 16 * l - 16 * r, 30 * l - 30 * r)
		end
		if t >= 0.85 and t < 1.5 then
			local k = pulse(t, 0.94, 0.2) + pulse(t, 1.24, 0.2)
			add(pose, "RE", 34 * k, 0, 0)
		end
	end,
	Props = function(d, t)
		local s = backOut(prog(t, 0.08, 0.28))
		if t < 0.08 then
			place(d, "Bat", nil)
			return
		end
		local tr = trail(d, "Bat", partOf(getProp(d, "Bat")), colorOf("enforcer"), 0.45, 0.2)
		if tr then
			tr.Enabled = t >= 1.5 and t < 2.4 and not d.Reduced
		end
		local cf: CFrame
		if t < 0.8 then
			cf = H.batGrip(d, H.batDir(d, H.BAT_SHOULDER))
		elseif t < 1.5 then
			local k = pulse(t, 0.94, 0.2) + pulse(t, 1.24, 0.2)
			local x = smoother(prog(t, 0.8, 1.0))
			local palm = H.batDir(d, V3(-0.8, 0.05 + 0.3 * k, -0.6))
			cf = H.batGrip(d, H.batDir(d, H.BAT_SHOULDER):Lerp(palm, x))
		elseif t < 2.0 then
			local x = smoother(prog(t, 1.55, 1.95))
			local fwd = torsoCF(d.Rig):VectorToWorldSpace(V3(0, 0, -1))
			local start = H.batDir(d, V3(-0.8, 0.3, -0.6))
			local spun = CFrame.fromAxisAngle(fwd, -x * 2 * pi):VectorToWorldSpace(start)
			cf = H.batGrip(d, spun)
		elseif t < 2.27 then
			local x = smoother(prog(t, 2.0, 2.22))
			cf = H.batGrip(d, H.batDir(d, V3(-0.8, 0.3, -0.6)):Lerp(H.batDir(d, V3(0, 0.55, 0.85)), x))
		elseif t < 2.62 then
			local x = outCubic(prog(t, 2.27, 2.34))
			cf = H.batGrip(d, H.batDir(d, V3(0, 0.55, 0.85)):Lerp(H.batDir(d, V3(0, -0.6, -0.8)), x))
		else
			local x = smoother(prog(t, 2.62, 3.0))
			local held = H.batGrip(d, H.batDir(d, V3(0, -0.6, -0.8)))
			cf = held:Lerp(H.batUnder(d), x)
		end
		place(d, "Bat", cf, s)
	end,
	Events = {
		{ 0.0, function(d)
			beat(d, "anticipation")
			cue("Close", 1.2, 0.7)
		end },
		{ 0.08, function(d)
			beat(d, "prop")
			sound("GrabClinkB2", 0.6, 0.8)
		end },
		{ 0.34, function() cue("Dud", 0.9, 0.75) end },
		{ 0.58, function() cue("Dud", 0.9, 0.7) end },
		{ 0.94, function() cue("BeltDrop", 3.5, 0.75) end },
		{ 1.24, function() cue("BeltDrop", 3.5, 0.7) end },
		{ 1.55, function(d)
			beat(d, "accent")
			cue("BossLow", 0.7, 2.4)
		end },
		{ 2.3, function(d)
			beat(d, "action")
			clang(0.6, 0.62)
			cue("DepositDump", 1.6, 0.7)
			local hit = F(d, 0.1, 0.05, -1.9)
			wave(d, hit, colorOf("enforcer"), 0.4, 5.5, 0.55, 0.35)
			burst(d, hit.Position, "Smoke", Color3.fromRGB(170, 160, 170), 10, 1)
			burst(d, hit.Position, "Spark", colorOf("enforcer"), 12, 0.8)
			flashLight(d, hit.Position + UP, colorOf("enforcer"), 5, 16, 0.5)
			nudge(d, 0.35, 0.4, "shake")
			d.Flash = 0.8
		end },
		{ 3.2, heroBurst },
	},
	Idle = {
		BlendIn = 0.5,
		Pose = function(t) return P.batIdle(t, nil) end,
		Props = function(d, t)
			local ph = t % LOOP
			local tap = pulse(ph, 1.2, 0.3)
			local cf = H.batGrip(d, H.batDir(d, H.BAT_SHOULDER + V3(0, 0.25 * tap, -0.2 * tap)))
			if t < 0.5 and d.Adopted then
				-- from under the arm (the hero pose) back up to the shoulder
				cf = H.batUnder(d):Lerp(cf, smoother(t / 0.5))
			end
			place(d, "Bat", cf)
		end,
		Events = { { 1.34, function() cue("BeltDrop", 1.6, 0.8) end } },
	},
}

-- MASTERMIND (4.0 s): the lights cut to one spotlight; an office chair turns slowly from its back to the camera: the
-- avatar sits rolling a diamond across his knuckles, raises it to the light (prismatic rays, the vault door lights up),
-- gold bars thump down around the podium, he stands, the chair rolls away, arms open. Idle: seated, a slow sway,
-- the diamond turning above the palm.
H.CHAIR_YAW = 0 -- the chair copy's own facing against the actor's (checked in Studio)
H.CHAIR_BACK = -0.1 -- studs, behind the actor's root: the backrest just behind his back
H.CHAIR_AWAY = V3(2.6, 0, 3.4)
H.BAR_LAND = { -64, -38, -13, 13, 38, 64 }
function H.chairAt(d: any, yaw: number): CFrame
	return d.Rig.Floor * CFrame.Angles(0, rad(yaw), 0) * CFrame.new(0, 0, H.CHAIR_BACK) * CFrame.Angles(0, rad(H.CHAIR_YAW), 0)
end
function H.chairYaw(t: number): number
	return 180 * (1 - smoother(prog(t, 0.3, 1.3)))
end
function H.diamondRoll(d: any, t: number): CFrame
	local hand = handCF(d.Rig)
	local x = sin(t * 4.2) * 0.32
	return hand * CFrame.new(x, 0.32, 0) * CFrame.Angles(0, 0, -t * 4.2 * 2)
end
function H.vaultTargets(d: any): { Vector3 }
	local out = {}
	local stage = d.Stage
	local ref = if stage then stage:GetPivot() else d.Rig.Floor * CFrame.Angles(0, pi, 0)
	for i = 1, 7 do
		local a = rad(-80 + (i - 1) * (160 / 6))
		table.insert(out, (ref * CFrame.new(sin(a) * 12, 7.5 + cos(a) * 6.5, -8.4)).Position)
	end
	return out
end
DEF.mastermind = {
	Length = 4.0,
	Keys = {
		{ 0.0, P.seated, 0 },
		{ 1.3, P.seatedRaise, 0.3 },
		{ 1.86, P.seatedWatch, 0.3 },
		{ 2.4, P.gather, 0.42 },
		{ 2.95, R("hips"), 0.35 },
		{ 3.4, P.openArms, 0.3, "back" },
	},
	QuickHide = { "Chair" },
	Stage = function(d, t)
		local cut = smoother(prog(t, 0, 0.25)) * (1 - smoother(prog(t, 1.55, 2.6)))
		local glow = smoother(prog(t, 1.55, 1.9)) * (1 - smoother(prog(t, 3.0, 3.8)))
		return 1 - 0.88 * cut, 1 + 0.35 * cut, glow
	end,
	Mod = function(d, t, pose)
		if t < 2.4 then
			pose.Turn = { 0, H.chairYaw(t), 0 }
		end
	end,
	Props = function(d, t)
		-- the chair turns with him, then rolls away once he is up
		if t < 2.5 then
			place(d, "Chair", H.chairAt(d, H.chairYaw(t)))
		elseif t < 3.15 then
			local x = smoother(prog(t, 2.5, 3.15))
			local cf = H.chairAt(d, 0) * CFrame.new(H.CHAIR_AWAY * x) * CFrame.Angles(0, rad(70) * x, 0)
			place(d, "Chair", cf, 1 - smoother(prog(t, 2.85, 3.15)))
		else
			place(d, "Chair", nil)
		end
		-- the diamond
		if t < 1.3 then
			place(d, "Diamond", H.diamondRoll(d, t), backOut(prog(t, 0.05, 0.3)))
		else
			local hand = handCF(d.Rig)
			local spin = CFrame.Angles(0, t * 3, 0)
			place(d, "Diamond", CFrame.new(hand.Position + UP * 0.3) * d.Rig.Floor.Rotation * spin)
		end
		-- gold bars thump down around the podium
		for i = 1, 6 do
			local name = "GoldBar" .. i
			local born = 1.86 + (i - 1) * 0.08
			local a = rad(H.BAR_LAND[i])
			local ground = F(d, sin(a) * 2.9, 0.15, -cos(a) * 2.9) * CFrame.Angles(0, a + rad(90), 0)
			if t < born then
				place(d, name, nil)
			else
				local x = prog(t, born, born + 0.22)
				if x < 1 then
					place(d, name, (ground + UP * 7 * (1 - inQuad(x))) * CFrame.Angles(0, (1 - x) * 2, 0), smoother(x / 0.3))
				else
					local since = t - born - 0.22
					local hop = abs(sin(since * 16)) * exp(-since * 9) * 0.3
					place(d, name, ground + UP * hop)
				end
			end
		end
	end,
	Events = {
		{ 0.0, function(d)
			beat(d, "anticipation")
			cue("Close", 1.3, 0.62)
		end },
		{ 0.35, function(d) beat(d, "prop") end },
		{ 1.55, function(d)
			beat(d, "accent")
			sound("DiamondChimeB", 1)
			local from = function()
				return handCF(d.Rig).Position + UP * 0.3
			end
			rays(d, from, H.vaultTargets(d), PRISM, 1.6, 2.2)
			burst(d, from(), "Spark", burstColor("mastermind"), 16, 0.7)
		end },
		{ 1.96, function() sound("GoldC1", 0.8) end },
		{ 2.08, function(d)
			beat(d, "action")
			nudge(d, 0.12, 0.25, "shake")
			cue("DepositDump", 1, 1.1)
		end },
		{ 2.1, function() sound("GoldC2", 0.8) end },
		{ 2.24, function() sound("GoldC3", 0.8) end },
		{ 2.55, function() sound("GrabRustleB4", 0.5) end },
		{ 3.4, function(d)
			heroBurst(d)
			burst(d, torsoCF(d.Rig).Position, "Spark", Color3.fromRGB(255, 205, 70), 18, 1.2)
		end },
	},
	Idle = {
		BlendIn = 0.7,
		Pose = function(t)
			return P.seatedIdle(t, nil)
		end,
		Props = function(d, t)
			-- the chair rolls back in under him as he sits down
			local x = smoother(t / 0.6)
			local home = H.chairAt(d, 0)
			local away = home * CFrame.new(H.CHAIR_AWAY) * CFrame.Angles(0, rad(70), 0)
			place(d, "Chair", away:Lerp(home, x) * CFrame.Angles(0, rad(5) * sin(t * pi), 0), smoother(t / 0.25))
			local hand = handCF(d.Rig)
			place(d, "Diamond", CFrame.new(hand.Position + UP * (0.45 + 0.06 * sin(t * 3))) * d.Rig.Floor.Rotation * CFrame.Angles(0, t * 2.2, 0))
		end,
	},
}

-- ===== the stage: lights, the Ring's tint, the vault's glow, the camera =====
type StageFx = {
	Model: Model,
	Lights: { { L: Light, B: number, C: Color3, Key: boolean, Tint: boolean } },
	Tints: { BasePart },
	Leds: { { P: BasePart, C: Color3 } },
	Spot: BasePart?,
	Dim: number,
	Key: number,
	Glow: number,
	Push: number,
	Tint: Color3?,
	Offset: CFrame,
	Owner: any?,
	CamOK: boolean,
	Dist: number, -- CameraSpot to ActorSpot (the push-in is a share of it)
	Settle: RBXScriptConnection?,
}
local stages: { [Model]: StageFx } = setmetatable({}, { __mode = "k" }) :: any

local function stageFx(stage: Model?): StageFx?
	if not stage then
		return nil
	end
	local fx = stages[stage]
	if fx then
		return fx
	end
	local lights = {}
	local folder = stage:FindFirstChild("Lights")
	if folder then
		for _, l in folder:GetDescendants() do
			if l:IsA("Light") then
				local b, c = l:GetAttribute("BaseBrightness"), l:GetAttribute("BaseColor")
				table.insert(lights, {
					L = l,
					B = if typeof(b) == "number" then b else l.Brightness,
					C = if typeof(c) == "Color3" then c else l.Color,
					Key = l:IsA("SpotLight"),
					Tint = l:GetAttribute("RarityTint") == true or (l.Parent ~= nil and l.Parent:GetAttribute("RarityTint") == true),
				})
			end
		end
	end
	local tints, leds = {}, {}
	for _, p in stage:GetDescendants() do
		if p:IsA("BasePart") then
			if p.Name == "Ring" or p:GetAttribute("RarityTint") == true then
				table.insert(tints, p)
			elseif p.Material == Enum.Material.Neon and string.find(p.Name, "LED", 1, true) then
				table.insert(leds, { P = p, C = p.Color })
			end
		end
	end
	local spot = stage:FindFirstChild("CameraSpot")
	local actorSpot = stage:FindFirstChild("ActorSpot")
	local dist = 11
	if spot and spot:IsA("BasePart") and actorSpot and actorSpot:IsA("BasePart") then
		dist = (spot.Position - actorSpot.Position).Magnitude
	end
	fx = {
		Model = stage, Lights = lights, Tints = tints, Leds = leds,
		Spot = if spot and spot:IsA("BasePart") then spot else nil,
		Dim = 1, Key = 1, Glow = 0, Push = 0, Tint = nil, Offset = IDENT, Owner = nil, CamOK = false, Dist = dist, Settle = nil,
	}
	stages[stage] = fx :: StageFx
	return fx
end

local function fxApply(fx: StageFx, t: number, flash: number, shake: CFrame, cam: boolean)
	for _, e in fx.Lights do
		e.L.Brightness = e.B * (if e.Key then fx.Key else fx.Dim)
		if e.Tint and fx.Tint then
			e.L.Color = fx.Tint
		end
	end
	if fx.Tint then
		local lit = 0.3 + 0.7 * fx.Dim
		local c = (fx.Tint :: Color3):Lerp(Color3.new(1, 1, 1), clamp(flash, 0, 1) * 0.7)
		c = Color3.new(c.R * lit, c.G * lit, c.B * lit)
		for _, p in fx.Tints do
			p.Color = c
		end
	end
	for i, e in fx.Leds do
		if fx.Glow > 0.001 then
			local hue = (t * 0.45 + i * 0.13) % 1
			e.P.Color = e.C:Lerp(Color3.fromHSV(hue, 0.5, 1), fx.Glow)
		else
			e.P.Color = e.C
		end
	end
	local spot = fx.Spot
	fx.Offset = CFrame.new(0, 0, -fx.Dist * fx.Push) * shake
	-- the camera: only while it is Scriptable, during a reveal, or while its push-in eases back in the idle after it
	if cam and fx.CamOK and spot then
		local camera = workspace.CurrentCamera
		if camera and camera.CameraType == Enum.CameraType.Scriptable then
			camera.CFrame = spot.CFrame * fx.Offset
		end
	end
end

local function settleStage(fx: StageFx)
	if fx.Settle or EDIT then
		return
	end
	local t = 0
	fx.Settle = RunService.RenderStepped:Connect(function(dt)
		t += dt
		if fx.Owner or not fx.Model.Parent then
			if fx.Settle then
				fx.Settle:Disconnect()
				fx.Settle = nil
			end
			return
		end
		local k = 1 - exp(-dt * 10)
		fx.Dim += (1 - fx.Dim) * k
		fx.Key += (1 - fx.Key) * k
		fx.Glow += (0 - fx.Glow) * k
		fx.Push += (0 - fx.Push) * k
		local done = abs(1 - fx.Dim) < 0.005 and abs(1 - fx.Key) < 0.005 and fx.Glow < 0.005 and fx.Push < 0.0005
		if done then
			fx.Dim, fx.Key, fx.Glow, fx.Push = 1, 1, 0, 0
		end
		fxApply(fx, t, 0, IDENT, false)
		if done and fx.Settle then
			fx.Settle:Disconnect()
			fx.Settle = nil
		end
	end)
end

-- ===== running a show =====
local function evalKeys(d: any, keys: { { any } }, t: number): Pose
	local k = 1
	for i, key in keys do
		if key[1] <= t then
			k = i
		else
			break
		end
	end
	local cur = keys[k]
	local pose = (cur[2] :: PoseFn)(t - cur[1], d)
	local dur = cur[3] or 0
	if k > 1 and dur > 0 and t - cur[1] < dur then
		local prev = keys[k - 1]
		local x = (t - cur[1]) / dur
		local w = if cur[4] == "back" then backOut(x) else smoother(x)
		pose = IntroRig.blend((prev[2] :: PoseFn)(t - prev[1], d), pose, w)
	end
	return pose
end

local function shakeOffset(d: any, dt: number): CFrame
	local out = IDENT
	local keep = {}
	for _, s in d.Shakes do
		s.E += dt
		local x = s.E / s.Dur
		if x < 1 then
			table.insert(keep, s)
			if s.Kind == "dip" then
				out *= CFrame.new(0, -s.Amp * bump(x), -s.Amp * 0.6 * bump(x))
			elseif not d.Reduced then
				local a = s.Amp * (1 - x) ^ 2
				out *= CFrame.new(sin(s.E * 61) * a, cos(s.E * 53) * a * 0.7, 0) * CFrame.Angles(0, 0, rad(sin(s.E * 47) * a * 4))
			end
		end
	end
	d.Shakes = keep
	return out
end

local function retireProps(d: any)
	-- the props shrink away over 0.18 s (at once in Edit or a manual show); the stage's own go back hidden to their place
	local list: { Prop } = {}
	for _, p in d.Props do
		if p and (p.Own or propOwner[p.Inst] == d) then
			table.insert(list, p)
		end
	end
	local folder = d.Folder
	local owned = d.Owned
	d.Owned = {}
	local function finish()
		for _, p in list do
			if not p.Own and propOwner[p.Inst] == d then
				setScale(p, 1)
				setShown(p.Inst, false)
				if p.Home then
					p.Inst:PivotTo(p.Home)
				end
				propOwner[p.Inst] = nil
			end
		end
		for _, x in owned do
			x:Destroy()
		end
		if folder then
			folder:Destroy()
		end
	end
	if d.Opts.manual or EDIT or #list == 0 then
		finish()
		return
	end
	local start = os.clock()
	local s0: { [Prop]: number } = {}
	for _, p in list do
		s0[p] = p.S
	end
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function()
		local x = (os.clock() - start) / 0.18
		if x >= 1 then
			if conn then
				conn:Disconnect()
			end
			finish()
			return
		end
		for _, p in list do
			if p.Shown and (p.Own or propOwner[p.Inst] == d) then
				setScale(p, (s0[p] or 1) * (1 - smoother(x)))
			end
		end
	end)
end

local function endShow(d: any, adoptBy: any?)
	if not d.Alive then
		return
	end
	d.Alive = false
	if d.Conn then
		d.Conn:Disconnect()
		d.Conn = nil
	end
	if d.Rig.Driver == d then
		d.Rig.Driver = nil
	end
	if adoptBy then
		-- the same class's next show keeps these props, effects and trails
		adoptBy.Props = d.Props
		adoptBy.Folder = d.Folder
		adoptBy.Anims = d.Anims
		adoptBy.Trails = d.Trails
		adoptBy.Owned = d.Owned
		adoptBy.Vars = d.Vars
		for _, p in d.Props do
			if p and not p.Own and propOwner[p.Inst] == d then
				propOwner[p.Inst] = adoptBy
			end
		end
		for _, tr in d.Trails do
			if tr then
				tr.Enabled = false
			end
		end
	else
		retireProps(d)
	end
	local fx = d.Fx
	if fx and fx.Owner == d then
		fx.Owner = nil
		if not adoptBy then
			fx.CamOK = false -- a stopped show leaves the camera to its owner
			if d.Opts.manual then
				fx.Dim, fx.Key, fx.Glow, fx.Push = 1, 1, 0, 0
				fxApply(fx, 0, 0, IDENT, false)
			else
				settleStage(fx)
			end
		end
	end
	if not d.Fired_ then
		d.Fired_ = true
		d.Handle.Done = true
		d.Event:Fire()
	end
	task.defer(function()
		d.Event:Destroy()
	end)
end

local function step(d: any, t: number, dt: number)
	if not d.Alive then
		return
	end
	local rig: Rig = d.Rig
	if not rig.Model.Parent or not rig.Root.Parent then
		endShow(d)
		return
	end
	local prev = d.T
	d.T = t
	local def: Def? = d.Def
	-- one-off events
	if d.Kind == "play" and def then
		for i, ev in def.Events do
			if not d.Fired[i] and ev[1] <= t then
				d.Fired[i] = true
				local ok, err = pcall(ev[2], d)
				if not ok then
					warn("[ClassReveal] " .. d.ClassId .. " event at " .. ev[1] .. ": " .. tostring(err))
				end
			end
		end
	elseif d.Kind == "idle" and def and def.Idle.Events then
		local a, b = prev % LOOP, t % LOOP
		for _, ev in def.Idle.Events :: { { any } } do
			local at = ev[1]
			if (a < at and at <= b) or (b < a and (at > a or at <= b)) then
				pcall(ev[2], d)
			end
		end
	end
	-- the pose
	local pose: Pose
	if d.Kind == "rest" then
		pose = P.rest(t, d)
	elseif d.Kind == "anticipate" or not def then
		pose = P.ready(t, d)
	elseif d.Kind == "idle" then
		pose = def.Idle.Pose(t, d)
	else
		pose = evalKeys(d, def.Keys, t)
		if def.Mod then
			def.Mod(d, t, pose)
		end
	end
	if d.From then
		local x = (t - d.FromAt) / d.BlendIn
		if x < 1 then
			pose = IntroRig.blend(d.From, pose, smoother(x))
		else
			d.From = nil
		end
	end
	applyPose(rig, pose)
	-- props
	if d.PopAt then
		d.PropMul = backOut(clamp((t - d.PopAt) / 0.25, 0, 1))
		if t - d.PopAt >= 0.25 then
			d.PopAt = nil
			d.PropMul = 1
		end
	end
	if def then
		local fn = if d.Kind == "idle" then def.Idle.Props elseif d.Kind == "play" then def.Props else nil
		if fn then
			local ok, err = pcall(fn, d, t)
			if not ok then
				warn("[ClassReveal] " .. d.ClassId .. " props: " .. tostring(err))
			end
		end
		if d.Quick and def.QuickHide then
			for _, name in def.QuickHide :: { string } do
				place(d, name, nil)
			end
		end
	end
	-- effects
	local keep = {}
	for _, a in d.Anims do
		a.E += dt
		local x = a.E / a.Dur
		if x >= 1 then
			pcall(a.Fn, 1, a.E)
			for _, inst in a.Kill do
				inst:Destroy()
			end
		else
			pcall(a.Fn, x, a.E)
			table.insert(keep, a)
		end
	end
	d.Anims = keep
	-- the stage
	local fx: StageFx? = d.Fx
	if fx then
		if fx.Owner ~= d then
			fx.Owner = d
			fx.CamOK = d.CamOK
		end
		local dim, key, glow = 1, 1, 0
		if d.Kind == "play" and def and def.Stage then
			dim, key, glow = def.Stage(d, t)
		elseif d.Kind == "anticipate" then
			dim = 0.92
		end
		local push = if d.Kind == "play" then PUSH * smoother((t - d.HeroAt) / 0.45) else 0
		local k = if d.Opts.manual then 1 else 1 - exp(-dt * 12)
		fx.Dim += (dim - fx.Dim) * k
		fx.Key += (key - fx.Key) * k
		fx.Glow += (glow - fx.Glow) * k
		fx.Push += (push - fx.Push) * k
		local g = d.Gradient
		if g then
			-- a prismatic class: the Ring and the rim light run slowly through its colours
			local f = (t * 0.35 % 1) * #g
			local i = math.floor(f)
			d.Color = g[i + 1]:Lerp(g[(i + 1) % #g + 1], smoother(f - i))
		end
		if d.Color then
			fx.Tint = if fx.Tint then (fx.Tint :: Color3):Lerp(d.Color, k) else d.Color
		end
		d.Flash = max(0, d.Flash - dt * 2.5)
		fxApply(fx, t, if d.Reduced then 0 else d.Flash, shakeOffset(d, dt), d.Kind == "play" or fx.Push > 0.0005)
	end
	-- the end of a reveal
	if d.Kind == "play" and not d.Fired_ and t >= d.Length then
		d.Fired_ = true
		d.Handle.Done = true
		beat(d, "finished")
		d.Event:Fire()
	end
end

local function newHandle(d: any): Handle
	local h = {
		Finished = d.Event.Event,
		Length = d.Length,
		ClassId = d.ClassId,
		Kind = d.Kind,
		Done = false,
	}
	d.Handle = h
	function h.Stop(_self: any)
		endShow(d)
	end
	function h.Skip(_self: any)
		if d.Alive and d.Kind == "play" and d.T < d.HeroAt - QUICK_LEAD then
			-- jump to the hero pose: the pose blends from where it is, the props pop into their places
			local target = d.HeroAt - QUICK_LEAD
			d.From = d.Rig.Last
			d.FromAt = target
			d.BlendIn = 0.25
			d.PopAt = target
			if d.Def then
				for i, ev in d.Def.Events do
					if ev[1] < target then
						d.Fired[i] = true
					end
				end
			end
			d.Offset += target - d.T
			if d.Opts.manual then
				step(d, target, 0)
			end
		end
	end
	function h.Seek(_self: any, t: number)
		if d.Alive then
			local dt = max(0, t - d.T)
			step(d, t, dt)
		end
	end
	return (h :: any) :: Handle
end

local function start(kind: string, model: Model, classId: string?, opts: { [string]: any }?): Handle
	local o = opts or {}
	local id = if typeof(classId) == "string" then classId else ""
	local def = DEF[id]
	local stage = o.stage
	if typeof(stage) ~= "Instance" or not stage:IsA("Model") then
		stage = nil
	end
	local rig = prepare(model, stage)
	local event = Instance.new("BindableEvent")
	local length = if kind == "play" and def then def.Length else math.huge
	local cfg = ClassConfig.ById and ClassConfig.ById[id]
	local speed = 1
	if kind == "play" and def and cfg and typeof(cfg.RevealLength) == "number" and cfg.RevealLength > 0 then
		speed = def.Length / cfg.RevealLength -- the config's length wins: the timeline is stretched to it
	end
	local d: any = {
		Kind = kind, ClassId = id, Def = if kind == "anticipate" then nil else def, Rig = rig, Stage = nil, Fx = nil,
		Opts = o, T = 0, Offset = 0, Clock = os.clock(), Speed = speed, Length = length,
		HeroAt = if def then def.Length - HERO else math.huge,
		From = nil, FromAt = 0, BlendIn = BLEND_IN, Props = {}, Folder = nil, Anims = {}, Trails = {}, Owned = {},
		Fired = {}, Fired_ = false, PropMul = 1, PopAt = nil, Quick = false, Reduced = false, Budget = math.huge,
		Color = nil, Gradient = nil, Flash = 0, Shakes = {}, Vars = {}, Alive = true, Event = event, Conn = nil,
		CamOK = false, Adopted = false,
	}
	local handle = newHandle(d)
	if not rig or (kind ~= "anticipate" and kind ~= "rest" and not def) then
		-- nothing to show (not a model, or an unknown class): Finished still fires, on the next frame
		d.Alive = false
		d.Fired_ = true
		handle.Done = true
		task.defer(function()
			event:Fire()
			event:Destroy()
		end)
		return handle
	end
	d.Stage = rig.Stage
	d.Fx = stageFx(rig.Stage)
	d.Reduced = o.reduced == true or reducedNow()
	d.Budget = if d.Reduced then REDUCED_PARTICLES else math.huge
	d.Color = if kind ~= "anticipate" then colorOf(id) else nil
	d.Gradient = if kind ~= "anticipate" then gradientOf(id) else nil
	local cam = workspace.CurrentCamera
	d.CamOK = o.camera ~= false and not EDIT and d.Fx ~= nil and d.Fx.Spot ~= nil and cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable
	-- the actor's running show: the same class keeps its props; anything else shrinks away
	local old = rig.Driver
	local adopt = old and old.Alive and old.ClassId == id and id ~= "" and old.Kind ~= "anticipate"
	if old then
		endShow(old, if adopt then d else nil)
	end
	if not d.Folder then
		local f = Instance.new("Folder")
		f.Name = "ClassRevealFx"
		f.Parent = rig.Stage or rig.Model.Parent or workspace
		d.Folder = f
	end
	rig.Driver = d
	d.From = if next(rig.Last) then rig.Last else nil
	local t0 = 0
	if kind == "play" and o.quick == true and def then
		t0 = d.HeroAt - QUICK_LEAD
		d.Quick = true
		d.PopAt = t0
		for i, ev in def.Events do
			if ev[1] < t0 then
				d.Fired[i] = true
			end
		end
	end
	if kind == "idle" and def then
		d.BlendIn = def.Idle.BlendIn or BLEND_IN
		if not adopt then
			d.PopAt = t0 -- props it did not have yet pop in
		end
	elseif kind == "rest" then
		d.BlendIn = 0.5 -- (its colour is colorOf(""), the Ring's and the rim light's own gold)
	end
	d.Adopted = adopt == true
	if kind == "play" then
		handle.Length = (d.Length - t0) / speed
	end
	d.Offset = t0
	d.FromAt = t0
	d.T = t0
	if not o.manual then
		d.Clock = os.clock()
		local signal = if RunService:IsClient() and not EDIT then RunService.RenderStepped else RunService.Heartbeat
		d.Conn = signal:Connect(function(dt)
			local t = d.Offset + (os.clock() - d.Clock) * d.Speed
			step(d, t, dt * d.Speed)
		end)
	end
	step(d, t0, 0) -- the first frame now: never a frame of the old pose without its props
	return handle
end

-- ===== the API =====
function ClassReveal.Prepare(actor: Model, stage: Model?): boolean
	return prepare(actor, stage) ~= nil
end

function ClassReveal.Anticipate(actor: Model, stage: Model?): Handle
	return start("anticipate", actor, "", { stage = stage })
end

function ClassReveal.Play(actor: Model, classId: string, opts: { [string]: any }?): Handle
	return start("play", actor, classId, opts)
end

function ClassReveal.Idle(actor: Model, classId: string, stage: Model?, opts: { [string]: any }?): Handle
	local o = if opts then table.clone(opts) else {}
	o.stage = stage or o.stage
	return start("idle", actor, classId, o)
end

function ClassReveal.Rest(actor: Model, stage: Model?, opts: { [string]: any }?): Handle
	local o = if opts then table.clone(opts) else {}
	o.stage = stage or o.stage
	return start("rest", actor, "", o)
end

function ClassReveal.CameraOffset(stage: Model?): CFrame
	local fx = stage and stages[stage]
	return if fx then fx.Offset else IDENT
end

-- for checks: the lengths and the hero beats of the seven reveals
function ClassReveal.Timings(): { [string]: { Length: number, Hero: number } }
	local out = {}
	for id, def in DEF do
		out[id] = { Length = def.Length, Hero = def.Length - HERO }
	end
	return out
end

return ClassReveal
