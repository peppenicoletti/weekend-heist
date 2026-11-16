--!strict
-- BurnMachineAnimator (Agent B): plays the burn machine's baked animations on every client.
-- State comes from server attributes on each machine Model under Workspace.Casino.BurnMachines:
--   Burning (bool, MachineSystem)            -> loop "BurningLoop", otherwise loop "Idle"
--   BatchesCompleted (number, MachineSystem) -> one-shot "Complete" (batch paid out) or, when that batch
--                                               emptied the machine, one-shot "Jackpot"
-- Clip changes crossfade over CROSSFADE seconds so nothing pops. Far machines update less often (LOD).
-- Out of the camera's view (Agent A, 2026-11-13, performance audit) the clips, crossfades, one-shots and lights run
-- exactly as before, only the parts are not placed; the first frame back in view places the current pose. The view test
-- uses a sphere of VIEW_RADIUS studs, wider than the machine, so its shadows from the furnace glow never freeze on screen.
--
-- v2 (user 2026-11-13; Lv 6 since the user's fix the same day): when THIS player reaches HOT MACHINES Lv 6 (LoopState attribute Up_BurnSpeed >= STAGES[2].Level), the
--   machine evolves for this client only (HOT MACHINES is a personal upgrade). A client copy of
--   ReplicatedStorage.Assets.BurnMachineV2 (the user's new model; clips Idle / Burning / Jackpot in
--   Shared.BurnMachineV2.Data) stands on v1's AnimOrigin; v1 is hidden locally (LocalTransparencyModifier) and no longer
--   animated. Burning loops while the machine burns, sped up to fit the estimated burn time (the user's notes: 10 s
--   clip, AdjustSpeed(10 / duration)); Jackpot plays when a batch empties the machine, then Idle. VFX the GLB can't
--   carry (user's list): embers + smoke + fire light while burning, coins + stars at the jackpot.
--   Evolution (user's choices): right after the Upgrade window closes the camera flies to the machine (~4 s): the old
--   machine charges up (gold glow, sparks, rising sound, shake), a white-gold flash with a shockwave, flying coins and
--   rays, the new one pops out and plays Jackpot, then the camera comes back. Player attribute InCutscene is true
--   meanwhile (the tool viewmodel hides).
--   v1's FX on v2 (user 2026-11-13: "use the first machine's VFX, those rings, put them on this one and multiply
--   them"): copies of v1's FX meshes (FX_Aura spinning fire rings, embers, bursts, floor ring, sparks) stand around v2
--   at several heights (V1_FX_COPIES) and play v1's own clips: Idle, BurningLoop while burning, Complete when a batch
--   pays out, Jackpot when the machine empties. Loops are phase-shifted per copy, flipped copies spin the other way,
--   one-shots go off bottom to top. While the machine burns the rings keep spinning in BurningLoop for the whole burn
--   (user fix 2026-11-13): batches that finish mid-burn (auto-deposit feeds a full machine in small batches) no longer
--   restart them on the one-shot Complete, and a new deposit brings them back at once, even during a jackpot. The
--   evolved machines stay busy (rings, Burning clip, embers) while the server burns OR A's conveyor still feeds items in
--   (client attribute FeedLeft from DepositFx): at x2-x3 the server finishes long before the last item has ridden in.
--   The jackpot then waits for the last item.
-- v3 (user 2026-11-13): at the last HOT MACHINES level (Lv 11) the machine evolves again, into the user's Infernal Forge
--   (ReplicatedStorage.Assets.BurnMachineV3, clips in Shared.BurnMachineV3.Data). Stages are listed in STAGES: v2 at
--   Lv 6, v3 at Lv 11; a player who reaches both in one Upgrade visit sees one shot, straight to v3. v3 plays
--   Activation when a burn starts, then Burning; Jackpot then Cooldown when the machine empties. VFX (user's choice):
--   the multiplied v1 rings sized for v3, plus forge fire at the model's own VFX points (sparks out of the furnace
--   mouth, embers at the crown, a glowing core, coins + a fire fountain at the jackpot). The shot to v3 is the infernal
--   version of v2's: red-orange glow and flash, magma shockwaves, glowing embers instead of coins, a fire pillar,
--   lower sounds, stronger shake.
-- Growth + VFX (user 2026-11-14): the machine grows with every HOT MACHINES level (x1 at Lv 1 to x1.4 at Lv 11, this
--   client only, a bouncy pop once the Upgrade window closes; v1, v2 and v3 alike). New VFX on top of the old ones:
--   v3 makes a crater when it lands from its big jump (magma, rim rocks, cracks, flying rocks, dust; gone in ~3.6 s),
--   dust on its small hops, lava cracks spreading on the floor while it burns; v2 lands its jackpot jump with golden
--   shockwaves and a coin splash and throws golden lightning arcs while it burns; both send a light pillar up to the
--   ceiling at every jackpot; craters / impacts / jackpots shake the local camera a little within SHAKE_RANGE.
-- Upgraded BURN machine (Agent A, user 2026-11-14): A's Blender model (ReplicatedStorage.Assets.BurnMachineUpgrade, clips
--   in Shared.BurnMachineUpgrade.Data, baked by the repo's assets/props/BurnMachineUpgrade/bake_anim_data.py) is the
--   second transformation, added without replacing anything: v1, gold v2 (Lv 6), this one (Lv 8, theme Blaze), infernal
--   v3 (Lv 11). Its own clips: Idle (bulbs, flames), Burning (lever, buttons, the reels spin and stop on flames, bulb chase,
--   roaring flames, throbbing cabinet), Jackpot (crouch, jump, landing with blazeImpact, flare). It shows v3's point VFX
--   (its Att_* nodes) without the lava, and the v1 rings. Effects that belong to one machine are keyed by its theme
--   (Gold = v2, Infernal = v3), not by its stage number.
-- Levels and sizes (Agent A, user 2026-11-14: "every upgrade bigger than the one before", evolutions spread over the 11
--   levels; order changed the same day: A's upgraded BURN machine first, B's gold machine second): v1 Lv 1-3, upgraded
--   BURN Lv 4-6, gold Lv 7-9, infernal Lv 10-11. Each stage has a Size (x its template, on top of the level growth, VFX
--   included) so that every evolution is at least 6% taller and 10% bigger (sqrt of height x width) than the level
--   before, and no narrower: heights 7.96 / 8.28 / 8.60 / 9.18 / 9.51 / 9.84 / 11.86 / 12.24 / 12.62 / 13.40 / 13.80
--   studs at Lv 1..11. The BURN MACHINE sign and the cash count follow the machine's top (placeLabels) and the evolution
--   shot frames the bigger machine.
-- Wider infernal machine + fitted conveyors (Agent A, user 2026-11-14): v3 is widened when its data loads (STAGES Widen:
--   the structure x1.35 in width, the detail groups keep their proportions; B's data modules untouched), its Size re-tuned
--   (13.40 x 10.30 / 13.80 x 10.60 studs at Lv 10 / 11 after the swap). placeFeed tells A's DepositFx how far the shown
--   machine's sides are at belt height (machine attributes FeedXMinus / FeedXPlus), so the side conveyors stop there.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Anim = require(Shared:WaitForChild("BurnMachineAnim"))
local MachineSFX = require(Shared:WaitForChild("MachineSFX"))
local GltfNodeAnim = require(Shared:WaitForChild("GltfNodeAnim"))

local CROSSFADE = 0.15
local NEAR = 120 -- studs: full rate inside, 1/4 rate up to FAR, paused beyond
local FAR = 300
local VIEW_RADIUS = 16 -- studs around the machine (4 studs above its origin) that must be out of view to skip placing it
local GROWTH_MAX = 0.4 -- extra size at the last HOT MACHINES level (user 2026-11-14: +40%)
local GROWTH_LEVELS = 10 -- levels over which it grows (Lv 1 -> Lv 11)
local V1_HEIGHT = 7.96 -- studs: v1's height at growth 1 (measured 2026-11-14, rest pose)
local FLOOR_FX_MAX = 1 + GROWTH_MAX -- the floor marks (lava cracks, crater) never get bigger than at v3's old Lv 11 size,
-- so they stay on the dais however big the machine is (A, 2026-11-14)
local CEILING_FALLBACK = 24 -- light pillar height when no ceiling is found above the machine
local SHAKE_RANGE = 25 -- studs: the local camera shakes on craters / impacts / jackpots this close to the machine
local CRATER_EVERY = 3.5 -- seconds: at most one crater in this time (a fast burn jumps more often)

-- true when a sphere (centre, radius) can be on screen: inside the cone that reaches the view's corners
local function inView(cam: Camera, centre: Vector3, radius: number): boolean
	local cf = cam.CFrame
	local to = centre - cf.Position
	local d = to.Magnitude
	if d <= radius then
		return true
	end
	local vp = cam.ViewportSize
	local aspect = if vp.Y > 0 then vp.X / vp.Y else 16 / 9
	local limit = math.atan(math.tan(math.rad(cam.FieldOfView) / 2) * math.sqrt(1 + aspect * aspect)) + math.asin(radius / d)
	return limit >= math.pi or cf.LookVector:Dot(to) >= d * math.cos(limit)
end
-- the HOT MACHINES levels that evolve the machine are in STAGES (below)

local localPlayer = Players.LocalPlayer

local TEX = {
	glow = "rbxassetid://117106084018461",
	star = "rbxassetid://90562973031570",
	square = "rbxassetid://127377686150194",
}
local SND = {
	charge = "rbxassetid://9119466680", -- Creator Store (licensed), also used by the logo intro
	zap = "rbxassetid://9116274415",
	whoosh = "rbxassetid://9120714219",
}
local GOLD = Color3.fromRGB(255, 205, 70)
local GOLD_DEEP = Color3.fromRGB(255, 140, 20)
local WHITE = Color3.fromRGB(255, 250, 235)
local EMBER = Color3.fromRGB(255, 120, 30)

-- v1's FX meshes on the evolved machines, bottom to top. H = height of the ring (FX_Aura) above the machine's floor in studs, Scale = x v1's size,
-- Yaw in degrees, Phase 0..1 shifts the loops, Flip = upside down (the ring spins the other way; flat groups only).
-- v1's ring is an open arc, so each level has a second arc turned 180 degrees: together they close the ring.
local V1_FX_ALL = { "FX_Aura", "FX_Ember", "FX_Burst", "FX_Ring", "FX_Spark" }
type FxCopyDef = { H: number, Scale: number, Yaw: number, Phase: number, Flip: boolean, Groups: { string } }
local V1_FX_COPIES_V2: { FxCopyDef } = {
	{ H = 1.31, Scale = 1.25, Yaw = 0, Phase = 0, Flip = false, Groups = V1_FX_ALL }, -- like v1, a bit wider
	{ H = 1.31, Scale = 1.25, Yaw = 180, Phase = 0, Flip = false, Groups = { "FX_Aura" } },
	{ H = 3.2, Scale = 1.15, Yaw = 120, Phase = 0.33, Flip = true, Groups = { "FX_Aura", "FX_Ring" } },
	{ H = 3.2, Scale = 1.15, Yaw = 300, Phase = 0.33, Flip = true, Groups = { "FX_Aura" } },
	{ H = 5.0, Scale = 1.05, Yaw = 240, Phase = 0.66, Flip = false, Groups = { "FX_Aura", "FX_Ring", "FX_Burst" } },
	{ H = 5.0, Scale = 1.05, Yaw = 60, Phase = 0.66, Flip = false, Groups = { "FX_Aura" } },
	{ H = 6.75, Scale = 0.55, Yaw = 60, Phase = 0.5, Flip = true, Groups = { "FX_Aura" } }, -- round the crown
}
-- the upgraded BURN machine (Blaze) is wider and taller than v2 (base 5.7 x 4.3 studs, 8.2 tall at growth 1): the rings
-- sit at the base, the reels, the BURN sign and round the emblem flame
local V1_FX_COPIES_BLAZE: { FxCopyDef } = {
	{ H = 1.2, Scale = 1.5, Yaw = 0, Phase = 0, Flip = false, Groups = V1_FX_ALL },
	{ H = 1.2, Scale = 1.5, Yaw = 180, Phase = 0, Flip = false, Groups = { "FX_Aura" } },
	{ H = 3.6, Scale = 1.35, Yaw = 120, Phase = 0.33, Flip = true, Groups = { "FX_Aura", "FX_Ring" } },
	{ H = 3.6, Scale = 1.35, Yaw = 300, Phase = 0.33, Flip = true, Groups = { "FX_Aura" } },
	{ H = 5.9, Scale = 1.25, Yaw = 240, Phase = 0.66, Flip = false, Groups = { "FX_Aura", "FX_Ring", "FX_Burst" } },
	{ H = 5.9, Scale = 1.25, Yaw = 60, Phase = 0.66, Flip = false, Groups = { "FX_Aura" } },
	{ H = 8.0, Scale = 0.6, Yaw = 60, Phase = 0.5, Flip = true, Groups = { "FX_Aura" } }, -- round the emblem flame
}
local V1_AURA_HEIGHT = 1.05 -- studs above v1's origin where its ring turns (at v1's own scale)
local FX_STAGGER = 0.08 -- seconds between the copies' one-shots
-- v3 is narrower (body 2.7 x 1.9 studs, base 3.7 x 2.7): base ring, the model's own Att_RingCenter (2.96), the sign,
-- the crown flame (between it and the two fire towers)
local V1_FX_COPIES_V3: { FxCopyDef } = {
	{ H = 1.0, Scale = 1.15, Yaw = 0, Phase = 0, Flip = false, Groups = V1_FX_ALL },
	{ H = 1.0, Scale = 1.15, Yaw = 180, Phase = 0, Flip = false, Groups = { "FX_Aura" } },
	{ H = 2.96, Scale = 0.95, Yaw = 120, Phase = 0.33, Flip = true, Groups = { "FX_Aura", "FX_Ring" } },
	{ H = 2.96, Scale = 0.95, Yaw = 300, Phase = 0.33, Flip = true, Groups = { "FX_Aura" } },
	{ H = 4.5, Scale = 0.95, Yaw = 240, Phase = 0.66, Flip = false, Groups = { "FX_Aura", "FX_Ring", "FX_Burst" } },
	{ H = 4.5, Scale = 0.95, Yaw = 60, Phase = 0.66, Flip = false, Groups = { "FX_Aura" } },
	{ H = 6.55, Scale = 0.45, Yaw = 60, Phase = 0.5, Flip = true, Groups = { "FX_Aura" } },
}

-- Evolved machines (stage 1 = v1, the model in the place). Level = HOT MACHINES level (Up_BurnSpeed) that shows the
-- stage. Clip names are the stage's own; Start / End are optional one-shots before the Burning loop / after Jackpot.
-- Theme = look of the evolution shot that leads to this stage.
type StageDef = {
	Level: number,
	Template: string, -- ReplicatedStorage.Assets.<Template>
	Data: string, -- Shared.<Data>.Data
	Idle: string,
	Burning: string,
	Jackpot: string,
	Start: string?,
	End: string?,
	Fx: { FxCopyDef },
	Theme: string,
	JumpNode: string, -- node whose height is the machine's jump (its landings make craters / impacts)
	Height: number, -- studs at growth 1 and Size 1 (template AnimScale, rest pose; measured 2026-11-14)
	Size: number?, -- x the template's size, on top of the level growth (and its VFX with it)
	Widen: { X: number, Keep: { string } }?, -- wider in X when its data loads (see widen)
}
-- v3's detail groups that keep their proportions when it is widened (they only move outward with the structure)
local V3_KEEP = {
	"Reel_1", "Reel_2", "Reel_3", "Text_BURN", "Text_JACKPOT", "CrownEmblem", "Fire_Crown", "Fire_TowerL", "Fire_TowerR",
	"Fire_BaseFL", "Fire_BaseFR", "Fire_BaseBL", "Fire_BaseR", "CoreFlame_0", "CoreFlame_1", "CoreFlame_2", "LeverHousing", "LeverArm",
	"Chain_L1", "Chain_L2", "Chain_R", "Gear_L_Main", "Gear_L_Small", "Gear_R_Main", "Gear_R_Small", "Banner",
}
local STAGES: { [number]: StageDef } = {
	-- one evolution every 3 levels; Size makes each one start bigger than the level before (see the header). Order (user
	-- 2026-11-14): A's upgraded BURN machine is the first evolution, B's gold machine the second, the infernal the last
	[2] = {
		Level = 4, Template = "BurnMachineUpgrade", Data = "BurnMachineUpgrade", Idle = "Idle", Burning = "Burning", Jackpot = "Jackpot",
		Fx = V1_FX_COPIES_BLAZE, Theme = "Blaze", JumpNode = "BurnMachine", Height = 8.2, Size = 1.0,
	},
	[3] = {
		Level = 7, Template = "BurnMachineV2", Data = "BurnMachineV2", Idle = "Idle", Burning = "Burning", Jackpot = "Jackpot",
		Fx = V1_FX_COPIES_V2, Theme = "Gold", JumpNode = "Body", Height = 7.19,
		Size = 1.33, -- narrow: tall enough to be bigger than, and as wide as, the BURN machine at Lv 6
	},
	[4] = {
		Level = 10, Template = "BurnMachineV3", Data = "BurnMachineV3", Idle = "Idle", Burning = "Burning", Jackpot = "Jackpot",
		Start = "Activation", End = "Cooldown", Fx = V1_FX_COPIES_V3, Theme = "Infernal", JumpNode = "BurnMachine", Height = 7.04,
		Size = 1.4, -- widened (5.4 studs wide at growth 1, was 4.1); bigger than the gold machine at Lv 9
		Widen = { X = 1.35, Keep = V3_KEEP },
	},
}

type Theme = {
	Glow: Color3, -- highlight fill, charge light
	Edge: Color3, -- highlight outline, sparks
	Flash: Color3,
	Waves: { Color3 }, -- one floor shockwave each
	Chips: { Color3 }, -- flying coins / embers
	Embers: boolean, -- glowing cubes instead of coins
	Rays: { Color3 },
	Shake: number,
	Pitch: number,
	Coins: boolean, -- coin cascade sound
	Pillar: boolean, -- column of fire at the burst
}
local THEMES: { [string]: Theme } = {
	Gold = {
		Glow = GOLD, Edge = WHITE, Flash = Color3.fromRGB(255, 244, 210), Waves = { GOLD, WHITE }, Chips = { WHITE, GOLD, GOLD },
		Embers = false, Rays = { GOLD, WHITE }, Shake = 1, Pitch = 1, Coins = true, Pillar = false,
	},
	Infernal = {
		Glow = Color3.fromRGB(255, 70, 15), Edge = Color3.fromRGB(255, 190, 70), Flash = Color3.fromRGB(255, 110, 40),
		Waves = { Color3.fromRGB(200, 25, 5), Color3.fromRGB(255, 90, 15), Color3.fromRGB(255, 190, 60) },
		Chips = { Color3.fromRGB(255, 80, 15), Color3.fromRGB(255, 160, 40), Color3.fromRGB(190, 20, 5) },
		Embers = true, Rays = { Color3.fromRGB(255, 190, 70), Color3.fromRGB(255, 60, 15) }, Shake = 1.6, Pitch = 0.8, Coins = false,
		Pillar = true,
	},
	Blaze = {
		Glow = Color3.fromRGB(255, 130, 20), Edge = Color3.fromRGB(255, 225, 110), Flash = Color3.fromRGB(255, 205, 130),
		Waves = { Color3.fromRGB(255, 110, 20), GOLD, WHITE }, Chips = { GOLD, Color3.fromRGB(255, 130, 20), GOLD_DEEP },
		Embers = false, Rays = { GOLD, Color3.fromRGB(255, 110, 20) }, Shake = 1.3, Pitch = 0.9, Coins = true, Pillar = true,
	},
}

----------------------------------------------------------------------------------------------------
-- v2 assets (client copies), effects folder
----------------------------------------------------------------------------------------------------

-- one copy of v1's FX meshes around v2, animated with v1's clips
type FxCopy = {
	Model: Model,
	Rig: Anim.Rig,
	Pose: Anim.Pose,
	Phase: number,
	Root: BasePart, -- the copy's origin part (moved when the machine grows)
	Def: FxCopyDef,
	V1Scale: number, -- v1's own AnimScale (the copies are sized from it)
}

-- one segment of a lava crack on the floor (v3), in the machine's floor plane at growth 1
type LavaCrack = { Part: Part, Start: Vector2, Dir: Vector2, Len: number, Order: number, Phase: number }

-- an evolved machine (v2 or v3) shown to this player instead of v1
type EvoMachine = {
	Model: Model,
	Rig: any,
	A: any, -- that stage's GltfNodeAnim
	Def: StageDef,
	Stage: number,
	Base: number, -- AnimScale now (TemplateScale x Growth)
	TemplateScale: number, -- AnimScale of the template
	Growth: number, -- size now: the HOT MACHINES level growth (1 .. 1 + GROWTH_MAX) x Size
	Size: number, -- the stage's Size
	Points: { { A: Attachment, Base: Vector3 } }, -- VFX attachments on the root, positions at growth 1
	JumpIdx: number?, -- index of Def.JumpNode
	AirPeak: number, -- highest jump height since it left the floor
	LastCrater: number,
	Lava: { LavaCrack },
	LavaGrow: number, -- 0..1, how far the cracks have spread
	NextArc: number, -- os.clock() of v2's next lightning arc
	Spark: Attachment?, -- moved to an arc's end to throw sparks there
	SparkFx: ParticleEmitter?,
	Dust: ParticleEmitter?,
	Clip: string,
	Time: number,
	Loop: boolean,
	Next: string?, -- one-shot that follows this one-shot (v3: Jackpot -> Cooldown)
	Speed: number,
	Pose: any,
	From: any,
	Out: any,
	Fade: number,
	Embers: { ParticleEmitter }, -- on while burning
	FireLight: PointLight?, -- on while burning
	Glow: PointLight?, -- always on (v3's core)
	Coins: ParticleEmitter?,
	Stars: ParticleEmitter?,
	Burst: { ParticleEmitter }, -- jackpot only (v3's fire fountain)
	LastPuff: number, -- os.clock() of the last small puff for a batch finished mid-burn
	Busy: boolean, -- busy() when last checked
	PendingJackpot: boolean, -- the server finished while items were still riding in: jackpot with the last one
	Fx: { FxCopy },
	FxClip: string, -- v1 clip name
	FxTime: number,
	FxLoop: boolean,
}

type Player = {
	Rig: Anim.Rig,
	BaseScale: number, -- v1's AnimScale (Rig.Scale = BaseScale x growth)
	Clip: string,
	Time: number,
	Loop: boolean,
	Pose: Anim.Pose,
	From: Anim.Pose,
	Out: Anim.Pose,
	Fade: number, -- seconds left in the crossfade (0 = none)
	Skip: number,
	Acc: number,
	Conns: { RBXScriptConnection },
	Sfx: MachineSFX.Controller?, -- slot-machine sounds (MachineSFX), same events as the clips
	Evo: EvoMachine?, -- the evolved machine (v2 / v3) shown to this player instead of v1
}

local players: { [Model]: Player } = {}
local shown = 1 -- stage this client shows (1 = v1)
local growth = 1 -- the machine's size now (x its normal size)
local growthTarget = 1 -- the size this player's HOT MACHINES level asks for

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_BurnMachineV2"
fxFolder.Parent = workspace

-- A (user 2026-11-14, "model the last upgrade wider"): the user's GLB is not at hand and v3's meshes are merged per
-- material across both sides, so the widening happens on the rig when the data loads (B's modules are untouched): the
-- root is stretched by Widen.X in X, so the structure (base, body, sign frame, crown, lights) gets wider, and the detail
-- groups in Widen.Keep are scaled back by the same factor, so they keep their proportions and only move outward.
local function widen(a: any, w: { X: number, Keep: { string } })
	local keep: { [string]: boolean } = {}
	for _, name in w.Keep do
		keep[name] = true
	end
	for i, n in a.Nodes do
		local f = if n.P == 0 then w.X elseif keep[n.N] then 1 / w.X else nil
		if f then
			n.S = { n.S[1] * f, n.S[2], n.S[3] }
			for _, clip in a.Clips do
				local tr = clip.Tracks[i]
				if tr and tr.S then
					local v = tr.S.v
					for k = 1, #v, 3 do
						v[k] *= f
					end
				end
			end
		end
	end
end

-- rest-pose boxes of a stage's meshes (glTF units, in the root's frame), for the conveyors' fit (placeFeed)
type RestBox = { Min: Vector3, Max: Vector3 }
local function restBoxes(a: any): { RestBox }
	local nodes = a.Nodes
	local kids: { [number]: { number } } = {}
	for i, n in nodes do
		kids[n.P] = kids[n.P] or {}
		table.insert(kids[n.P], i)
	end
	local boxes: { RestBox } = {}
	local function visit(i: number, ppos: Vector3, prot: CFrame, pscl: Vector3, isRoot: boolean)
		local n = nodes[i]
		local lp = Vector3.new(n.T[1], n.T[2], n.T[3])
		local lr = CFrame.new(0, 0, 0, n.R[1], n.R[2], n.R[3], n.R[4])
		local ls = Vector3.new(n.S[1], n.S[2], n.S[3])
		local pos = if isRoot then lp else ppos + prot:VectorToWorldSpace(lp * pscl)
		local rot = if isRoot then lr else prot * lr
		local scl = if isRoot then ls else pscl * ls
		if n.M then
			local me = a.Meshes[n.M]
			local c = pos + rot:VectorToWorldSpace(Vector3.new(me.C[1], me.C[2], me.C[3]) * scl)
			local h = Vector3.new(me.Z[1], me.Z[2], me.Z[3]) * scl / 2
			local rx, uy, lz = rot.RightVector, rot.UpVector, rot.LookVector
			local e = Vector3.new(
				math.abs(rx.X * h.X) + math.abs(uy.X * h.Y) + math.abs(lz.X * h.Z),
				math.abs(rx.Y * h.X) + math.abs(uy.Y * h.Y) + math.abs(lz.Y * h.Z),
				math.abs(rx.Z * h.X) + math.abs(uy.Z * h.Y) + math.abs(lz.Z * h.Z)
			)
			table.insert(boxes, { Min = c - e, Max = c + e })
		end
		for _, c in kids[i] or {} do
			visit(c, pos, rot, scl, false)
		end
	end
	for _, r in kids[0] or {} do
		visit(r, Vector3.zero, CFrame.identity, Vector3.one, true)
	end
	return boxes
end

-- a stage's template + clips, loaded once (nil while its assets are missing)
type StageAssets = { Anim: any, Template: Model, Boxes: { RestBox } }
local stageCache: { [number]: StageAssets } = {}
local function stageReady(stage: number): StageAssets?
	local cached = stageCache[stage]
	if cached then
		return cached
	end
	local def = STAGES[stage]
	if not def then
		return nil
	end
	local holder = Shared:FindFirstChild(def.Data)
	local data = holder and holder:FindFirstChild("Data")
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild(def.Template)
	if not data or not template or not template:IsA("Model") then
		return nil
	end
	local ok, a = pcall(GltfNodeAnim.new, data)
	if not ok then
		warn("[BurnMachineAnimator] " .. def.Data .. " data: " .. tostring(a))
		return nil
	end
	if def.Widen then
		widen(a, def.Widen)
	end
	local entry: StageAssets = { Anim = a, Template = template, Boxes = restBoxes(a) }
	stageCache[stage] = entry
	return entry
end

local function seq(...: number): NumberSequence
	local v = { ... }
	local kp = {}
	for i = 1, #v, 2 do
		table.insert(kp, NumberSequenceKeypoint.new(v[i], v[i + 1]))
	end
	return NumberSequence.new(kp)
end

local function firstPart(model: Model, joint: string): BasePart?
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d.Name:find("_" .. joint .. "_") then
			return d
		end
	end
	return nil
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.LightEmission = 1
	e.Enabled = false
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function hasPrefix(name: string, prefixes: { string }): boolean
	for _, prefix in prefixes do
		if name:sub(1, #prefix) == prefix then
			return true
		end
	end
	return false
end

local function playSound(id: string, volume: number, speed: number, at: Instance?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	local sfx = SoundService:FindFirstChild("SFX")
	if sfx and sfx:IsA("SoundGroup") then
		s.SoundGroup = sfx
	end
	s.Parent = at or SoundService
	s:Play()
	s.Ended:Once(function()
		s:Destroy()
	end)
	task.delay(8, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

-- an evolved machine looks busy while the server burns OR A's conveyor still feeds it (FeedLeft: client attribute set by
-- DepositFx, items that still have to enter the furnace)
local function busy(model: Model): boolean
	local feed = model:GetAttribute("FeedLeft")
	return model:GetAttribute("Burning") == true or (typeof(feed) == "number" and feed > 0)
end

local function evoBaseLoop(m: EvoMachine, model: Model): string
	return if busy(model) then m.Def.Burning else m.Def.Idle
end

local function v1FxLoop(model: Model): string
	return if busy(model) then "BurningLoop" else "Idle"
end

-- the Burning clip (len s) is stretched to the burn: BurnTimeLeft (server) is how long the furnace still burns, and the
-- conveyor lasts exactly as long (since 2026-11-15 that time grows with the items deposited, MachineSystem.batchSeconds).
-- Without it (older server), about 4 items a second.
local function burnSpeed(machine: Model, len: number): number
	local t = machine:GetAttribute("BurnTimeLeft")
	local estimate: number
	if typeof(t) == "number" and t > 0.2 then
		estimate = t
	else
		local left = machine:GetAttribute("ItemsLeft")
		estimate = math.max(3, (if typeof(left) == "number" then left else 12) / 4)
	end
	return math.clamp(len / math.max(1, estimate), 0.8, 2.5)
end

local function playEvo(m: EvoMachine, clip: string, loop: boolean, nextClip: string?)
	if m.Clip == clip and m.Loop == loop and loop then
		return
	end
	m.A.CopyPose(m.Out, m.From)
	m.Fade = CROSSFADE
	m.Clip = clip
	m.Loop = loop
	m.Next = nextClip
	m.Time = 0
end

local function setBurningFx(m: EvoMachine, on: boolean)
	for _, e in m.Embers do
		e.Enabled = on
	end
	if m.FireLight then
		m.FireLight.Enabled = on
	end
end

local function jackpotFx(m: EvoMachine, scale: number)
	for _, e in m.Burst do
		e:Emit(math.floor(40 * scale))
	end
	if m.Coins then
		m.Coins:Emit(math.floor(28 * scale))
	end
	if m.Stars then
		m.Stars:Emit(math.floor(18 * scale))
	end
end

-- v1's FX copies: same clip for all; start (seconds) lets the evolution jump straight to the jackpot burst
local function playFx(m: EvoMachine, clip: string, loop: boolean, start: number?)
	if loop and m.FxLoop and m.FxClip == clip then
		return
	end
	m.FxClip = clip
	m.FxLoop = loop
	m.FxTime = start or 0
end

local function stepFx(m: EvoMachine, dt: number, machine: Model, visible: boolean)
	if #m.Fx == 0 then
		return
	end
	local dur = Anim.Clips[m.FxClip].Duration
	m.FxTime += dt
	if m.FxLoop then
		m.FxTime %= dur
	elseif m.FxTime >= dur + (#m.Fx - 1) * FX_STAGGER then
		playFx(m, v1FxLoop(machine), true)
		dur = Anim.Clips[m.FxClip].Duration
	end
	if not visible then
		return -- out of view: the copies' time moved on above; their pose is sampled from it once back in view
	end
	for i, c in m.Fx do
		local t = if m.FxLoop then (m.FxTime + c.Phase * dur) % dur else math.clamp(m.FxTime - (i - 1) * FX_STAGGER, 0, dur)
		Anim.Sample(c.Pose, m.FxClip, t, c.Rig) -- only the FX nodes
		Anim.Apply(c.Rig, c.Pose)
	end
end

local function hideV1(p: Player, on: boolean)
	local visual = p.Rig.Model:FindFirstChild("Visual")
	for _, d in (visual or p.Rig.Model):GetDescendants() do
		-- showing again (Studio replay): A's DepositFx keeps the FX_ parts hidden on its own, leave those alone
		if d:IsA("BasePart") and (on or not d.Name:find("^FX_")) then
			d.LocalTransparencyModifier = if on then 1 else 0
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Spectacle VFX (user 2026-11-14): craters, lava, lightning, impacts, light pillars, camera shake
----------------------------------------------------------------------------------------------------

local function fxPart(name: string, size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.Material = Enum.Material.Neon
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Transparency = transparency
	if shape then
		part.Shape = shape
	end
	part.Parent = fxFolder
	return part
end

-- a flat ring on the floor that grows and fades
local function shockRing(c: Vector3, y: number, color: Color3, size: number, duration: number)
	local disc = fxPart("ShockRing", Vector3.new(0.1, 1, 1), CFrame.new(c.X, y + 0.08, c.Z) * CFrame.Angles(0, 0, math.rad(90)), color, 0.2, Enum.PartType.Cylinder)
	local t = TweenService:Create(disc, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.1, size, size), Transparency = 1 })
	t.Completed:Once(function()
		disc:Destroy()
	end)
	t:Play()
end

-- coins (gold discs) or rocks thrown out from a ring round `c`, falling, bouncing and fading by `life` seconds
local function flyChips(c: Vector3, floorY: number, count: number, colors: { Color3 }, coins: boolean, size: number, speed: NumberRange, life: number, ring: number)
	local rng = Random.new()
	local chips = {}
	for i = 1, count do
		local a = rng:NextNumber(0, math.pi * 2)
		local from = c + Vector3.new(math.cos(a) * ring, 0, math.sin(a) * ring)
		local color = colors[(i % #colors) + 1]
		local part: Part
		if coins then
			part = fxPart("Coin", Vector3.new(0.12, 0.7, 0.7) * size, CFrame.new(from), color, 0, Enum.PartType.Cylinder)
			part.Material = Enum.Material.SmoothPlastic
		else
			local s = rng:NextNumber(0.5, 1) * size
			part = fxPart("Rock", Vector3.new(s, s * rng:NextNumber(0.6, 1), s), CFrame.new(from), color, 0)
			if i % 3 ~= 0 then
				part.Material = Enum.Material.Slate -- every third one stays glowing (molten)
			end
		end
		local dir = Vector3.new(math.cos(a) * rng:NextNumber(0.4, 1), rng:NextNumber(0.6, 1.4), math.sin(a) * rng:NextNumber(0.4, 1)).Unit
		table.insert(chips, { Part = part, Vel = dir * rng:NextNumber(speed.Min, speed.Max), Spin = Vector3.new(rng:NextNumber(-10, 10), rng:NextNumber(-10, 10), rng:NextNumber(-10, 10)), Rot = CFrame.new() })
	end
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		local t = os.clock() - start
		for _, ch in chips do
			ch.Vel += Vector3.new(0, -45 * dt, 0)
			ch.Rot *= CFrame.Angles(ch.Spin.X * dt, ch.Spin.Y * dt, ch.Spin.Z * dt)
			local pos = ch.Part.Position + ch.Vel * dt
			if pos.Y < floorY + 0.3 then
				pos = Vector3.new(pos.X, floorY + 0.3, pos.Z)
				ch.Vel = Vector3.new(ch.Vel.X * 0.5, math.abs(ch.Vel.Y) * 0.3, ch.Vel.Z * 0.5)
			end
			ch.Part.CFrame = CFrame.new(pos) * ch.Rot
			ch.Part.Transparency = math.clamp((t - life + 0.5) / 0.5, 0, 1)
		end
		if t > life then
			conn:Disconnect()
			for _, ch in chips do
				ch.Part:Destroy()
			end
		end
	end)
end

-- camera shake for the local player near the machine. The offset is taken off again before the camera scripts run, so
-- it never builds up in the camera's own state.
local shakeAmp, shakeStart, shakeEnd = 0, 0, 0
local shakeOffset: CFrame? = nil
local function shakeNear(at: Vector3, degrees: number, duration: number)
	if localPlayer:GetAttribute("InCutscene") == true or localPlayer:GetAttribute("InMenu") == true then
		return
	end
	local character = localPlayer.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	local d = (hrp.Position - at).Magnitude
	if d > SHAKE_RANGE then
		return
	end
	local a = degrees * (1 - 0.6 * d / SHAKE_RANGE)
	local now = os.clock()
	local left = if shakeEnd > now then (shakeEnd - now) / math.max(0.01, shakeEnd - shakeStart) else 0
	if a >= shakeAmp * left then
		shakeAmp, shakeStart, shakeEnd = a, now, now + duration
	end
end
RunService:BindToRenderStep("WH_BurnShakeUndo", Enum.RenderPriority.Camera.Value - 1, function()
	local offset = shakeOffset
	if offset then
		shakeOffset = nil
		local cam = workspace.CurrentCamera
		if cam.CameraType ~= Enum.CameraType.Scriptable then
			cam.CFrame = cam.CFrame * offset:Inverse()
		end
	end
end)
RunService:BindToRenderStep("WH_BurnShake", Enum.RenderPriority.Camera.Value + 1, function()
	local now = os.clock()
	if now >= shakeEnd then
		return
	end
	local cam = workspace.CurrentCamera
	if cam.CameraType == Enum.CameraType.Scriptable then
		return
	end
	local k = (shakeEnd - now) / math.max(0.01, shakeEnd - shakeStart)
	local a = math.rad(shakeAmp * k * k)
	local offset = CFrame.Angles((math.random() - 0.5) * 2 * a, (math.random() - 0.5) * 2 * a, 0)
	shakeOffset = offset
	cam.CFrame = cam.CFrame * offset
end)

-- a jagged bolt of light from a to b, gone in a blink
local function lightningArc(a: Vector3, b: Vector3, color: Color3, width: number)
	local dir = b - a
	local len = dir.Magnitude
	if len < 0.1 then
		return
	end
	local side = dir:Cross(Vector3.yAxis)
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
	local up = side:Cross(dir).Unit
	local pts = { a }
	for i = 1, 5 do
		local off = (side * (math.random() - 0.5) + up * (math.random() - 0.5)) * len * 0.22
		table.insert(pts, a + dir * (i / 6) + off)
	end
	table.insert(pts, b)
	local segs = {}
	for i = 1, #pts - 1 do
		local p0, p1 = pts[i], pts[i + 1]
		table.insert(segs, fxPart("Arc", Vector3.new(width, width, (p1 - p0).Magnitude + width), CFrame.lookAt((p0 + p1) / 2, p1), color, 0))
	end
	task.delay(0.08, function()
		for _, s in segs do
			s.Transparency = 0.5
		end
	end)
	task.delay(0.15, function()
		for _, s in segs do
			s:Destroy()
		end
	end)
end

-- v2 while burning: golden bolts from the cabinet's top corners down to the floor beside it, sparks where they land
local function arcStep(m: EvoMachine, visible: boolean)
	if not m.Busy or not visible or os.clock() < m.NextArc then
		return
	end
	m.NextArc = os.clock() + 0.25 + math.random() * 0.45
	local root = (m.Model.PrimaryPart :: BasePart).CFrame
	local f = m.Growth
	local sx = if math.random() < 0.5 then -1 else 1
	local from = root * Vector3.new(sx * (1.5 + math.random() * 0.6) * f, (3.6 + math.random() * 2.8) * f, (math.random() - 0.5) * 2.2 * f)
	local to = root * Vector3.new(sx * (2.4 + math.random() * 1.4) * f, 0.05, (math.random() - 0.3) * 3.2 * f)
	lightningArc(from, to, if math.random() < 0.6 then GOLD else WHITE, 0.09 * f)
	if m.Spark and m.SparkFx then
		m.Spark.WorldPosition = to
		m.SparkFx:Emit(6)
	end
end

-- v3 while burning: glowing cracks spread across the floor round the base, segment by segment; they shrink back after
local function lavaStep(m: EvoMachine, dt: number, visible: boolean)
	if #m.Lava == 0 then
		return
	end
	local target = if m.Busy then 1 else 0
	if m.LavaGrow == target and target == 0 then
		return -- hidden and staying hidden
	end
	if m.LavaGrow < target then
		m.LavaGrow = math.min(target, m.LavaGrow + dt * 0.35)
	elseif m.LavaGrow > target then
		m.LavaGrow = math.max(target, m.LavaGrow - dt * 1.2)
	end
	if not visible and m.LavaGrow > 0 then
		return
	end
	local g = m.LavaGrow
	local root = (m.Model.PrimaryPart :: BasePart).CFrame
	local f = math.min(m.Growth, FLOOR_FX_MAX)
	local now = os.clock()
	for _, c in m.Lava do
		local k = math.clamp(g * 3 - (c.Order - 1), 0, 1)
		if k <= 0.02 then
			if c.Part.Transparency < 1 then
				c.Part.Transparency = 1
			end
		else
			local len = c.Len * k * f
			local mid = c.Start * f + c.Dir * (len / 2)
			c.Part.Size = Vector3.new(0.16 * f, 0.05, math.max(0.05, len))
			c.Part.CFrame = root * CFrame.new(mid.X, 0.03, mid.Y) * CFrame.Angles(0, math.atan2(c.Dir.X, c.Dir.Y), 0)
			c.Part.Transparency = 0.05 + 0.35 * (0.5 + 0.5 * math.sin(now * 3 + c.Phase))
		end
	end
end

-- v3 lands from its big jump: a crater (scorch, magma, rim rocks, cracks), shockwave, flying rocks, dust, flash, shake.
-- Purely visual and temporary: everything fades and is gone in about 3.6 s.
local function craterFx(m: EvoMachine)
	local root = m.Model.PrimaryPart :: BasePart
	local c = root.Position
	local y = c.Y
	local f = math.min(m.Growth, FLOOR_FX_MAX)
	local rng = Random.new()
	local parts: { Part } = {}
	local function keep(p: Part): Part
		table.insert(parts, p)
		return p
	end
	local flat = CFrame.Angles(0, 0, math.rad(90))
	local scorch = keep(fxPart("CraterScorch", Vector3.new(0.06, 10 * f, 10 * f), CFrame.new(c.X, y + 0.02, c.Z) * flat, Color3.fromRGB(28, 20, 18), 0.05, Enum.PartType.Cylinder))
	scorch.Material = Enum.Material.Slate
	local pool = keep(fxPart("CraterMagma", Vector3.new(0.07, 0.5, 0.5), CFrame.new(c.X, y + 0.04, c.Z) * flat, Color3.fromRGB(255, 80, 15), 0.1, Enum.PartType.Cylinder))
	TweenService:Create(pool, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.07, 7.5 * f, 7.5 * f) }):Play()
	for i = 1, 16 do
		local a = i / 16 * math.pi * 2 + rng:NextNumber(-0.15, 0.15)
		local r = rng:NextNumber(3.6, 4.6) * f
		local s = rng:NextNumber(0.6, 1.3) * f
		local pos = Vector3.new(c.X + math.cos(a) * r, y, c.Z + math.sin(a) * r)
		local cf = CFrame.new(pos) * CFrame.Angles(0, -a, 0) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(15, 35)))
		local rock = keep(fxPart("CraterRock", Vector3.new(s * 1.3, s, s), cf - Vector3.new(0, s, 0), Color3.fromRGB(58, 44, 40), 0))
		rock.Material = Enum.Material.Slate
		TweenService:Create(rock, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = cf + Vector3.new(0, s * 0.05, 0) }):Play()
	end
	for _ = 1, 10 do
		local a = rng:NextNumber(0, math.pi * 2)
		local len = rng:NextNumber(3, 6.5) * f
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		local mid = Vector3.new(c.X, y + 0.05, c.Z) + d * (3 * f + len / 2)
		keep(fxPart("CraterCrack", Vector3.new(0.18 * f, 0.06, len), CFrame.lookAt(mid, mid + d), Color3.fromRGB(255, 110, 25), 0.1))
	end
	shockRing(c, y, Color3.fromRGB(255, 140, 50), 26 * f, 0.6)
	shockRing(c, y + 0.05, Color3.fromRGB(255, 220, 140), 16 * f, 0.4)
	if m.Dust then
		m.Dust:Emit(40)
	end
	flyChips(c + Vector3.new(0, 0.6, 0), y, 14, { Color3.fromRGB(60, 46, 42), Color3.fromRGB(90, 70, 60), Color3.fromRGB(255, 90, 20) }, false, 0.55 * f, NumberRange.new(14, 22), 1.4, 2.6 * f)
	local flash = Instance.new("PointLight")
	flash.Color = Color3.fromRGB(255, 120, 40)
	flash.Range = 24
	flash.Brightness = 6
	flash.Shadows = false
	flash.Parent = pool
	TweenService:Create(flash, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
	shakeNear(c, 1.3, 0.55)
	task.delay(2.2, function()
		for _, p in parts do
			TweenService:Create(p, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
		end
	end)
	task.delay(3.6, function()
		for _, p in parts do
			p:Destroy()
		end
	end)
end

-- v2 lands its jackpot jump: golden shockwaves, a splash of coins, stars, a little shake
local function goldenImpact(m: EvoMachine)
	local c = (m.Model.PrimaryPart :: BasePart).Position
	local f = m.Growth
	shockRing(c, c.Y, GOLD, 22 * f, 0.55)
	shockRing(c, c.Y + 0.05, WHITE, 15 * f, 0.4)
	flyChips(c + Vector3.new(0, 1.2 * f, 0), c.Y, 18, { GOLD, GOLD, WHITE }, true, f, NumberRange.new(13, 21), 1.5, 1.8 * f)
	if m.Stars then
		m.Stars:Emit(16)
	end
	shakeNear(c, 0.7, 0.4)
end

-- the upgraded BURN machine (Blaze) lands its jackpot jump: fiery shockwaves, a splash of coins, dust, stars, a shake
local function blazeImpact(m: EvoMachine)
	local c = (m.Model.PrimaryPart :: BasePart).Position
	local f = m.Growth
	shockRing(c, c.Y, Color3.fromRGB(255, 120, 25), 24 * f, 0.55)
	shockRing(c, c.Y + 0.05, Color3.fromRGB(255, 215, 90), 16 * f, 0.4)
	flyChips(c + Vector3.new(0, 1.2 * f, 0), c.Y, 18, { GOLD, GOLD, Color3.fromRGB(255, 120, 25) }, true, f, NumberRange.new(13, 21), 1.5, 1.8 * f)
	if m.Dust then
		m.Dust:Emit(24)
	end
	if m.Stars then
		m.Stars:Emit(16)
	end
	shakeNear(c, 0.9, 0.45)
end

-- the machine's jump node touched the floor again after a jump `peak` high (glTF units)
local function onLanding(m: EvoMachine, peak: number)
	local theme = m.Def.Theme
	if theme == "Infernal" then
		if peak >= 0.5 and os.clock() - m.LastCrater >= CRATER_EVERY then
			m.LastCrater = os.clock()
			craterFx(m)
		elseif peak >= 0.03 and m.Dust then
			m.Dust:Emit(math.floor(math.clamp(peak * 40, 3, 16)))
		end
	elseif theme == "Gold" and m.Clip == m.Def.Jackpot and peak >= 0.2 then
		goldenImpact(m)
	elseif theme == "Blaze" and m.Clip == m.Def.Jackpot then
		if peak >= 0.5 then
			blazeImpact(m)
		elseif peak >= 0.05 and m.Dust then
			m.Dust:Emit(math.floor(math.clamp(peak * 60, 4, 12)))
		end
	end
end

-- every jackpot: a pillar of light from the machine up to the ceiling, stars at both ends, a flash, a little shake
local function lightPillar(m: EvoMachine)
	local root = m.Model.PrimaryPart :: BasePart
	local base = root.Position
	local f = m.Growth
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { fxFolder, workspace:FindFirstChild("Casino") and workspace.Casino:FindFirstChild("BurnMachines") or fxFolder }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local hit = workspace:Raycast(base + Vector3.new(0, 1, 0), Vector3.new(0, 80, 0), params)
	local h = if hit then hit.Position.Y - base.Y else CEILING_FALLBACK
	local cols = if m.Def.Theme == "Gold" then { GOLD, WHITE } else { Color3.fromRGB(255, 110, 25), Color3.fromRGB(255, 215, 130) }
	local cf = CFrame.new(base.X, base.Y + h / 2, base.Z) * CFrame.Angles(0, 0, math.rad(90))
	local outer = fxPart("PillarGlow", Vector3.new(h, 0.5, 0.5), cf, cols[1], 0.55, Enum.PartType.Cylinder)
	local core = fxPart("PillarCore", Vector3.new(h, 0.3, 0.3), cf, cols[2], 0.05, Enum.PartType.Cylinder)
	TweenService:Create(outer, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(h, 6 * f, 6 * f) }):Play()
	TweenService:Create(core, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(h, 2.4 * f, 2.4 * f) }):Play()
	task.delay(0.25, function()
		TweenService:Create(outer, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(h, 8 * f, 8 * f), Transparency = 1 }):Play()
		TweenService:Create(core, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(h, 0.2, 0.2), Transparency = 1 }):Play()
	end)
	local light = Instance.new("PointLight")
	light.Color = cols[2]
	light.Range = 40
	light.Brightness = 5
	light.Shadows = false
	light.Parent = core
	TweenService:Create(light, TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
	for _, yy in { h - 0.5, 0.6 } do
		local a = Instance.new("Attachment")
		a.WorldPosition = base + Vector3.new(0, yy, 0)
		a.Parent = workspace.Terrain
		local e = emitter(a, {
			Texture = TEX.star, Color = ColorSequence.new(cols[2], cols[1]), Size = seq(0, 0.7, 1, 0), Lifetime = NumberRange.new(0.6, 1.2),
			Speed = NumberRange.new(6, 14), SpreadAngle = Vector2.new(180, 180), Drag = 2,
		})
		e:Emit(if yy > 1 then 40 else 25)
		task.delay(1.5, function()
			a:Destroy()
		end)
	end
	task.delay(1.6, function()
		outer:Destroy()
		core:Destroy()
	end)
	shakeNear(base, 0.6, 0.45)
end

-- places a copy of v1's FX round the machine at its current growth
local function placeFxCopy(m: EvoMachine, c: FxCopy)
	local d = c.Def
	local f = m.Growth
	local lift = V1_AURA_HEIGHT * d.Scale
	c.Root.CFrame = (m.Model.PrimaryPart :: BasePart).CFrame
		* CFrame.new(0, (if d.Flip then d.H + lift else d.H - lift) * f, 0)
		* CFrame.Angles(if d.Flip then math.pi else 0, math.rad(d.Yaw), 0)
	c.Rig.Scale = c.V1Scale * d.Scale * f
end

-- v2's own VFX: embers + fire light from the fire grate and smoke out of the crown while burning, coins + stars from
-- the JACKPOT sign
local function addV2Fx(m: EvoMachine)
	local model = m.Model
	local flames = firstPart(model, "Flames")
	if flames then
		local a = Instance.new("Attachment")
		a.Name = "Embers"
		a.Position = Vector3.new(0, 0.3, 0)
		a.Parent = flames
		table.insert(m.Embers, emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), EMBER),
			Size = seq(0, 0.22, 1, 0), Transparency = seq(0, 0, 0.8, 0.2, 1, 1), Lifetime = NumberRange.new(0.8, 1.5),
			Rate = 22, Speed = NumberRange.new(2.5, 5), SpreadAngle = Vector2.new(30, 30), EmissionDirection = Enum.NormalId.Top,
			Acceleration = Vector3.new(0, 3, 0), Drag = 1.2,
		}))
		local light = Instance.new("PointLight")
		light.Color = EMBER
		light.Range = 11
		light.Brightness = 2
		light.Shadows = false
		light.Enabled = false
		light.Parent = flames
		m.FireLight = light
	end
	local crown = firstPart(model, "Crown")
	if crown then
		local a = Instance.new("Attachment")
		a.Name = "Smoke"
		a.Position = Vector3.new(0, 0.6, 0)
		a.Parent = crown
		local smoke = emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(70, 60, 60), Color3.fromRGB(40, 36, 36)),
			LightEmission = 0, Size = seq(0, 0.6, 1, 2.6), Transparency = seq(0, 0.55, 1, 1), Lifetime = NumberRange.new(1.6, 2.4),
			Rate = 5, Speed = NumberRange.new(1.5, 2.6), SpreadAngle = Vector2.new(15, 15), EmissionDirection = Enum.NormalId.Top,
			Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
		})
		table.insert(m.Embers, smoke)
	end
	-- jackpot: coins and stars out of the JACKPOT sign
	local sign = firstPart(model, "Jackpot")
	if sign then
		local a = Instance.new("Attachment")
		a.Name = "JackpotFx"
		a.Parent = sign
		m.Coins = emitter(a, {
			Texture = TEX.square, Color = ColorSequence.new(GOLD, GOLD_DEEP), LightEmission = 0.4, Size = seq(0, 0.32, 1, 0.26),
			Lifetime = NumberRange.new(1.0, 1.6), Speed = NumberRange.new(8, 15), SpreadAngle = Vector2.new(70, 70),
			EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, -28, 0), Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-360, 360),
		})
		m.Stars = emitter(a, {
			Texture = TEX.star, Color = ColorSequence.new(WHITE, GOLD), Size = seq(0, 0.6, 1, 0), Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(4, 10), SpreadAngle = Vector2.new(180, 180), Drag = 2,
		})
	end
	-- sparks where the golden lightning arcs (arcStep) hit the floor
	local spark = Instance.new("Attachment")
	spark.Name = "ArcSpark"
	spark.Parent = model.PrimaryPart
	m.Spark = spark
	m.SparkFx = emitter(spark, {
		Texture = TEX.star, Color = ColorSequence.new(WHITE, GOLD), Size = seq(0, 0.35, 1, 0), Lifetime = NumberRange.new(0.25, 0.5),
		Speed = NumberRange.new(4, 9), SpreadAngle = Vector2.new(70, 70), EmissionDirection = Enum.NormalId.Top, Drag = 2,
		Acceleration = Vector3.new(0, -12, 0),
	})
end

-- v1's FX meshes (cloned from this machine's v1 Visual), several copies around the evolved machine; added after its
-- BuildRig, so the machine's rig never touches them
local function addV1Fx(m: EvoMachine, p: Player, copies: { FxCopyDef })
	local model = m.Model
	local root = model.PrimaryPart :: BasePart
	local visual = p.Rig.Model:FindFirstChild("Visual") or p.Rig.Model
	for i, c in copies do
		local fxModel = Instance.new("Model")
		fxModel.Name = "V1Fx" .. i
		local fxRoot = Instance.new("Part")
		fxRoot.Name = "Root"
		fxRoot.Anchored, fxRoot.CanCollide, fxRoot.CanQuery, fxRoot.CanTouch = true, false, false, false
		fxRoot.Transparency = 1
		fxRoot.Size = Vector3.new(0.2, 0.2, 0.2)
		fxRoot.CFrame = root.CFrame -- placed for the growth by placeFxCopy below
		fxRoot.Parent = fxModel
		local origin = Instance.new("Attachment")
		origin.Name = "AnimOrigin"
		origin.Parent = fxRoot
		fxModel.PrimaryPart = fxRoot
		fxModel:SetAttribute("AnimScale", p.BaseScale * c.Scale)
		for _, d in visual:GetDescendants() do
			if d:IsA("MeshPart") and hasPrefix(d.Name, c.Groups) then
				local part = d:Clone()
				part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
				part.LocalTransparencyModifier = 0
				part.Transparency = 1
				part.Parent = fxModel
			end
		end
		fxModel.Parent = model
		local fxRig = Anim.BuildRig(fxModel)
		if fxRig and #fxRig.PartList > 0 then
			for _, part in fxRig.PartList do
				fxRig.Hidden[part] = true -- clones start invisible; the first Apply shows what the pose shows
			end
			local copy: FxCopy = { Model = fxModel, Rig = fxRig, Pose = Anim.NewPose(), Phase = c.Phase, Root = fxRoot, Def = c, V1Scale = p.BaseScale }
			placeFxCopy(m, copy)
			table.insert(m.Fx, copy)
		else
			fxModel:Destroy()
		end
	end
end

-- v3 (Infernal Forge): forge fire at the VFX points the model provides (Att_* nodes, glTF units x AnimScale; front = +Z)
local function addV3Fx(m: EvoMachine)
	local root = m.Model.PrimaryPart :: BasePart
	local function point(name: string): Vector3?
		for _, n in m.A.Nodes do
			if n.N == name then
				return Vector3.new(n.T[1], n.T[2], n.T[3]) * m.TemplateScale
			end
		end
		return nil
	end
	local function at(name: string, pos: Vector3): Attachment
		local a = Instance.new("Attachment")
		a.Name = name
		a.Position = pos * m.Growth
		a.Parent = root
		table.insert(m.Points, { A = a, Base = pos }) -- moved when the machine grows
		return a
	end
	local HOT = Color3.fromRGB(255, 225, 140)
	local RED = Color3.fromRGB(255, 70, 15)
	local mouth = point("Att_FurnaceMouth")
	if mouth then
		local a = at("ForgeMouth", mouth)
		-- burning: sparks spat out of the furnace mouth (front +Z = NormalId.Back) that fall back, embers rising, fire light
		table.insert(m.Embers, emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.17, 1, 0), Lifetime = NumberRange.new(0.5, 1.0),
			Rate = 28, Speed = NumberRange.new(5, 10), SpreadAngle = Vector2.new(35, 35), EmissionDirection = Enum.NormalId.Back,
			Acceleration = Vector3.new(0, -22, 0), Drag = 0.6,
		}))
		table.insert(m.Embers, emitter(a, {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(255, 200, 110), EMBER), Size = seq(0, 0.22, 1, 0),
			Transparency = seq(0, 0, 0.8, 0.2, 1, 1), Lifetime = NumberRange.new(0.9, 1.6), Rate = 18, Speed = NumberRange.new(2.5, 5),
			SpreadAngle = Vector2.new(30, 30), EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, 3, 0), Drag = 1.2,
		}))
		local light = Instance.new("PointLight")
		light.Color = RED
		light.Range = 13
		light.Brightness = 2
		light.Shadows = false
		light.Enabled = false
		light.Parent = a
		m.FireLight = light
	end
	local core = point("Att_CoreCenter")
	if core then
		-- the infernal core always glows a little
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 60, 15)
		glow.Range = 9
		glow.Brightness = 1.2
		glow.Shadows = false
		glow.Parent = at("CoreGlow", core)
		m.Glow = glow
	end
	local crown = point("Att_CrownFlame")
	if crown then
		-- burning: embers off the crown flame, smoke above it
		table.insert(m.Embers, emitter(at("CrownEmbers", crown), {
			Texture = TEX.glow, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.2, 1, 0), Transparency = seq(0, 0, 0.8, 0.2, 1, 1),
			Lifetime = NumberRange.new(0.8, 1.4), Rate = 14, Speed = NumberRange.new(2.5, 4.5), SpreadAngle = Vector2.new(25, 25),
			EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, 3, 0), Drag = 1,
		}))
		table.insert(m.Embers, emitter(at("CrownSmoke", crown + Vector3.new(0, 0.9, 0)), {
			Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(60, 45, 45), Color3.fromRGB(30, 26, 26)),
			LightEmission = 0, Size = seq(0, 0.6, 1, 2.6), Transparency = seq(0, 0.5, 1, 1), Lifetime = NumberRange.new(1.6, 2.4),
			Rate = 5, Speed = NumberRange.new(1.5, 2.6), SpreadAngle = Vector2.new(15, 15), EmissionDirection = Enum.NormalId.Top,
			Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
		}))
	end
	local coins = point("Att_CoinSpawn")
	if coins then
		-- jackpot: gold coins and hot stars out of the front
		local a = at("JackpotFx", coins)
		m.Coins = emitter(a, {
			Texture = TEX.square, Color = ColorSequence.new(GOLD, GOLD_DEEP), LightEmission = 0.4, Size = seq(0, 0.32, 1, 0.26),
			Lifetime = NumberRange.new(1.0, 1.6), Speed = NumberRange.new(8, 15), SpreadAngle = Vector2.new(70, 70),
			EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, -28, 0), Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-360, 360),
		})
		m.Stars = emitter(a, {
			Texture = TEX.star, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.6, 1, 0), Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(4, 10), SpreadAngle = Vector2.new(180, 180), Drag = 2,
		})
	end
	local base = point("Att_BaseCenter")
	if base then
		-- jackpot: a fountain of fire sparks out of the base
		table.insert(m.Burst, emitter(at("FireFountain", base + Vector3.new(0, 0.3, 0)), {
			Texture = TEX.glow, Color = ColorSequence.new(HOT, RED), Size = seq(0, 0.35, 1, 0), Lifetime = NumberRange.new(0.7, 1.3),
			Speed = NumberRange.new(9, 16), SpreadAngle = Vector2.new(65, 65), EmissionDirection = Enum.NormalId.Top,
			Acceleration = Vector3.new(0, -24, 0), Drag = 0.5,
		}))
	end
	-- dust kicked up round the base by the hops and the crater
	m.Dust = emitter(at("DustRing", Vector3.new(0, 0.25, 0)), {
		Texture = TEX.glow, Color = ColorSequence.new(Color3.fromRGB(125, 105, 95), Color3.fromRGB(80, 70, 66)), LightEmission = 0,
		Size = seq(0, 0.9, 1, 2.6), Transparency = seq(0, 0.45, 1, 1), Lifetime = NumberRange.new(0.6, 1.2), Speed = NumberRange.new(5, 10),
		SpreadAngle = Vector2.new(85, 85), EmissionDirection = Enum.NormalId.Top, Drag = 4, Acceleration = Vector3.new(0, 1.5, 0),
		Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-60, 60),
	})
	-- lava cracks on the floor round the base (lavaStep): 11 chains of 3 segments starting just outside the base
	local rng = Random.new(7)
	for i = 1, if m.Def.Theme == "Infernal" then 11 else 0 do -- the lava is v3's own
		local angle = i / 11 * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local pos = Vector2.new(math.cos(angle), math.sin(angle)) * 2.0
		local dir = angle
		for k = 1, 3 do
			dir += rng:NextNumber(-0.6, 0.6)
			local len = rng:NextNumber(0.9, 1.8)
			local d = Vector2.new(math.cos(dir), math.sin(dir))
			local part = Instance.new("Part")
			part.Name = "LavaCrack"
			part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
			part.Material = Enum.Material.Neon
			part.Color = if k == 1 then Color3.fromRGB(255, 150, 40) else Color3.fromRGB(255, 70, 15)
			part.Size = Vector3.new(0.16, 0.05, 0.05)
			part.Transparency = 1
			part.CFrame = root.CFrame
			part.Parent = m.Model
			table.insert(m.Lava, { Part = part, Start = pos, Dir = d, Len = len, Order = k, Phase = rng:NextNumber(0, 6) })
			pos += d * len
		end
	end
end

local function buildEvo(p: Player, stage: number): EvoMachine?
	local assets = stageReady(stage)
	if not assets then
		return nil
	end
	local def = STAGES[stage]
	local A = assets.Anim
	local model = assets.Template:Clone()
	model.Name = def.Template .. "_" .. p.Rig.Model.Name
	local root = model.PrimaryPart :: BasePart
	root.CFrame = p.Rig.Origin.WorldCFrame
	model.Parent = fxFolder
	local rig = A.BuildRig(model)
	if not rig then
		model:Destroy()
		return nil
	end
	local machine = p.Rig.Model
	local burning = busy(machine)
	local templateScale = rig.Scale
	local size = def.Size or 1
	rig.Scale = templateScale * growth * size
	local jumpIdx: number? = nil
	for i, n in A.Nodes do
		if n.N == def.JumpNode then
			jumpIdx = i
		end
	end
	local m: EvoMachine = {
		Model = model, Rig = rig, A = A, Def = def, Stage = stage, Base = rig.Scale, TemplateScale = templateScale, Growth = growth * size, Size = size,
		Points = {}, JumpIdx = jumpIdx, AirPeak = 0, LastCrater = 0, Lava = {}, LavaGrow = 0, NextArc = 0, Spark = nil,
		SparkFx = nil, Dust = nil,
		Clip = if burning then def.Burning else def.Idle, Time = 0, Loop = true, Next = nil,
		Speed = if burning then burnSpeed(machine, A.Clips[def.Burning].Duration) else 1,
		Pose = A.NewPose(), From = A.NewPose(), Out = A.NewPose(), Fade = 0,
		Embers = {}, FireLight = nil, Glow = nil, Coins = nil, Stars = nil, Burst = {}, LastPuff = 0, Busy = burning, PendingJackpot = false,
		Fx = {}, FxClip = v1FxLoop(machine), FxTime = 0, FxLoop = true,
	}
	if def.Theme == "Gold" then
		addV2Fx(m)
	else
		addV3Fx(m) -- fire at the model's Att_* points: v3 and the upgraded BURN machine
	end
	addV1Fx(m, p, def.Fx)
	setBurningFx(m, burning)
	return m
end

local function stepEvo(m: EvoMachine, dt: number, machine: Model, visible: boolean)
	local A = m.A
	local clip = A.Clips[m.Clip]
	local speed = if m.Clip == m.Def.Burning then m.Speed else 1
	m.Time += dt * speed
	if m.Time >= clip.Duration then
		if m.Loop then
			m.Time %= clip.Duration
			if m.Clip == m.Def.Burning then
				m.Speed = burnSpeed(machine, clip.Duration) -- the next lap fits what is left
			end
		else
			-- one-shot finished: hold its last frame as the crossfade source, then the chained one-shot or the state loop
			A.Sample(m.Pose, m.Clip, clip.Duration)
			A.CopyPose(m.Pose, m.Out)
			local nextClip = m.Next
			if nextClip then
				playEvo(m, nextClip, false)
			else
				playEvo(m, evoBaseLoop(m, machine), true)
			end
			clip = A.Clips[m.Clip]
		end
	end
	A.Sample(m.Pose, m.Clip, m.Time)
	if m.Fade > 0 then
		m.Fade = math.max(0, m.Fade - dt)
		local f = 1 - m.Fade / CROSSFADE
		f = f * f * (3 - 2 * f)
		A.Blend(m.From, m.Pose, f, m.Out)
	else
		A.CopyPose(m.Pose, m.Out)
	end
	if m.FireLight and m.FireLight.Enabled then
		m.FireLight.Brightness = 1.6 + math.noise(os.clock() * 6, 0.3) * 1.2
	end
	if m.Glow then
		m.Glow.Brightness = 1.1 + math.noise(os.clock() * 3, 2.1) * 0.7
	end
	if visible then
		A.Apply(m.Rig, m.Out)
	end
	-- landings of the jump node: crater / dust (v3), golden impact (v2)
	local jumpIdx = m.JumpIdx
	if jumpIdx then
		local y = m.Out.T[(jumpIdx - 1) * 3 + 2]
		if y > 0.02 then
			m.AirPeak = math.max(m.AirPeak, y)
		elseif m.AirPeak > 0 then
			local peak = m.AirPeak
			m.AirPeak = 0
			if visible then
				onLanding(m, peak)
			end
		end
	end
	lavaStep(m, dt, visible)
	if m.Def.Theme == "Gold" then
		arcStep(m, visible)
	end
	stepFx(m, dt, machine, visible)
end

-- the BURN MACHINE sign and the cash count (billboards on v1's Body) stay above the machine this client shows: up to
-- 14 studs tall at Lv 11. Same gaps above the top as v1 at Lv 1 (offsets 9 and 5.6 from the Body centre), never lower.
local SIGN_ABOVE, LOAD_ABOVE = 4.6, 1.1
local function placeLabels(p: Player)
	local body = p.Rig.Model.PrimaryPart
	if not body then
		return
	end
	local m = p.Evo
	local height = if m then m.Def.Height * m.Growth else V1_HEIGHT * growth
	local top = height - (body.Position.Y - p.Rig.Origin.WorldPosition.Y) -- machine top above the Body centre
	local sign = body:FindFirstChild("Sign")
	if sign and sign:IsA("BillboardGui") then
		sign.StudsOffset = Vector3.new(0, math.max(9, top + SIGN_ABOVE), 0)
	end
	local load = body:FindFirstChild("Load")
	if load and load:IsA("BillboardGui") then
		load.StudsOffsetWorldSpace = Vector3.new(0, math.max(5.6, top + LOAD_ABOVE), 0)
	end
end

-- A (user 2026-11-14): the side conveyors (A's DepositFx) stop at the sides of the machine this client shows. Published
-- as machine attributes on this client: FeedXMinus / FeedXPlus = studs from the machine's axis to its side on world -X /
-- +X at belt height (FEED_BAND studs above the floor, rest pose: where its intake slot goes); FeedClearMinus / FeedClearPlus
-- = the same from the floor up to the belt (the belt's box must stop before a wider base); nil for v1, whose slots
-- DepositFx keeps on its body.
local FEED_BAND_LO, FEED_BAND_HI = 2.25, 3.88 -- from the belt box top to the intake slot's top: what is above (the BURN
-- machine's lever at Lv 4) does not push the slot outward
local function placeFeed(p: Player)
	local model = p.Rig.Model
	local m = p.Evo
	local assets = if m then stageCache[m.Stage] else nil
	if not (m and assets) then
		for _, name in { "FeedXMinus", "FeedXPlus", "FeedClearMinus", "FeedClearPlus" } do
			model:SetAttribute(name, nil)
		end
		return
	end
	local s = m.Base -- studs per glTF unit
	local lo, hi = FEED_BAND_LO / s, FEED_BAND_HI / s
	local pos, neg, posC, negC = 0, 0, 0, 0
	for _, b in assets.Boxes do
		if b.Min.Y < hi then
			posC = math.max(posC, b.Max.X)
			negC = math.max(negC, -b.Min.X)
			if b.Max.Y > lo then
				pos = math.max(pos, b.Max.X)
				neg = math.max(neg, -b.Min.X)
			end
		end
	end
	local plusIsPos = p.Rig.Origin.WorldCFrame.RightVector.X > 0 -- the glTF +X side is on world +X
	model:SetAttribute("FeedClearPlus", (if plusIsPos then posC else negC) * s)
	model:SetAttribute("FeedClearMinus", (if plusIsPos then negC else posC) * s)
	model:SetAttribute("FeedXPlus", (if plusIsPos then pos else neg) * s)
	model:SetAttribute("FeedXMinus", (if plusIsPos then neg else pos) * s)
end

-- show stage (2 / 3 / 4) on this machine for this client, replacing v1 or the previous evolved machine
local function evolve(p: Player, stage: number)
	if p.Evo and p.Evo.Stage == stage then
		return
	end
	local m = buildEvo(p, stage)
	if m then
		if p.Evo then
			p.Evo.Model:Destroy()
		end
		p.Evo = m
		hideV1(p, true)
		placeLabels(p)
		placeFeed(p)
	end
end

-- growth (user 2026-11-14): x1 at HOT MACHINES Lv 1 .. x(1 + GROWTH_MAX) at Lv 11
local function growthFor(level: number): number
	return 1 + GROWTH_MAX * math.clamp((level - 1) / GROWTH_LEVELS, 0, 1)
end

-- sizes an evolved machine and everything placed relative to it
local function setEvoGrowth(m: EvoMachine, f: number)
	local g = f * m.Size -- the stage's own Size on top of the level growth
	m.Growth = g
	m.Base = m.TemplateScale * g
	m.Rig.Scale = m.Base
	for _, c in m.Fx do
		placeFxCopy(m, c)
	end
	for _, pt in m.Points do
		pt.A.Position = pt.Base * g
	end
end

local function applyGrowth(f: number)
	growth = f
	for _, p in players do
		p.Rig.Scale = p.BaseScale * f
		if p.Evo then
			setEvoGrowth(p.Evo, f)
		end
		placeLabels(p)
		placeFeed(p)
	end
end

-- the evolved machine starts / stops its burning look (rings, Burning clip, embers) when busy() flips
local function evoBusyChanged(p: Player, model: Model)
	local m = p.Evo
	if not m then
		return
	end
	local on = busy(model)
	if on == m.Busy then
		return
	end
	m.Busy = on
	setBurningFx(m, on)
	if not on and m.PendingJackpot then
		-- the server finished while items were still riding in: the jackpot comes with the last item
		m.PendingJackpot = false
		playEvo(m, m.Def.Jackpot, false, m.Def.End)
		jackpotFx(m, 1)
		lightPillar(m)
		playFx(m, "Jackpot", false)
		if p.Sfx then
			p.Sfx.Play("Jackpot")
		end
		return
	end
	if on then
		m.Speed = burnSpeed(model, m.A.Clips[m.Def.Burning].Duration)
		playFx(m, "BurningLoop", true) -- rings spin for the whole burn, at once (even over a jackpot one-shot)
	elseif m.FxLoop then
		playFx(m, "Idle", true)
	end
	if m.Loop then
		local start = m.Def.Start
		if on and start then
			playEvo(m, start, false) -- v3: Activation, then the Burning loop
		else
			playEvo(m, evoBaseLoop(m, model), true)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- v1 player
----------------------------------------------------------------------------------------------------

local function baseLoop(model: Model): string
	return if model:GetAttribute("Burning") == true then "BurningLoop" else "Idle"
end

local function play(p: Player, clip: string, loop: boolean)
	if p.Clip == clip and p.Loop == loop and loop then
		return
	end
	Anim.CopyPose(p.Out, p.From) -- crossfade from whatever is on screen now
	p.Fade = CROSSFADE
	p.Clip = clip
	p.Loop = loop
	p.Time = 0
end

local pending: { [Model]: boolean } = {}

local function attach(model: Model)
	if players[model] or pending[model] then
		return
	end
	-- With StreamingEnabled the model (Atomic) can arrive before PrimaryPart is set; retry until the rig is complete.
	local rig = Anim.BuildRig(model)
	if not rig then
		pending[model] = true
		local conn: RBXScriptConnection
		local function retry()
			if not model.Parent then
				conn:Disconnect()
				pending[model] = nil
				return
			end
			if Anim.BuildRig(model) then
				conn:Disconnect()
				pending[model] = nil
				attach(model)
			end
		end
		conn = model.DescendantAdded:Connect(function()
			task.defer(retry)
		end)
		task.delay(1, retry)
		return
	end
	local p: Player = {
		Rig = rig,
		BaseScale = rig.Scale,
		Clip = baseLoop(model),
		Time = 0,
		Loop = true,
		Pose = Anim.NewPose(),
		From = Anim.NewPose(),
		Out = Anim.NewPose(),
		Fade = 0,
		Skip = 0,
		Acc = 0,
		Conns = {},
		Sfx = if model.PrimaryPart then MachineSFX.new(model.PrimaryPart, MachineSFX.Timelines.Burn) else nil,
		Evo = nil,
	}
	players[model] = p
	rig.Scale = p.BaseScale * growth -- this player's HOT MACHINES size
	table.insert(p.Conns, model:GetAttributeChangedSignal("Burning"):Connect(function()
		local burning = model:GetAttribute("Burning") == true
		if burning and p.Sfx then
			p.Sfx.Play("Start") -- cash deposited: lever + coins in
		end
		if p.Evo then
			evoBusyChanged(p, model)
		elseif p.Loop then
			play(p, baseLoop(model), true)
		end
	end))
	table.insert(p.Conns, model:GetAttributeChangedSignal("FeedLeft"):Connect(function()
		evoBusyChanged(p, model)
	end))
	table.insert(p.Conns, model:GetAttributeChangedSignal("BatchesCompleted"):Connect(function()
		-- Burning and BatchesCompleted change in the same server step; read Burning once both have arrived.
		task.delay(0.1, function()
			if players[model] ~= p then
				return
			end
			local burning = model:GetAttribute("Burning") == true
			local m = p.Evo
			-- evolved machine, server done but items still riding in: the jackpot waits for the last one (evoBusyChanged)
			local pending = m ~= nil and not burning and busy(model)
			local clip = if burning or pending then "Complete" else "Jackpot"
			if p.Sfx then
				p.Sfx.Play(clip)
			end
			if m then
				-- v2 / v3 have no "Complete": a small puff (at most every 1.2 s: auto-deposit can make many small batches) and
				-- the rings keep spinning; the full Jackpot (v3: then Cooldown) once the machine is empty and fed
				if burning or pending then
					if pending then
						m.PendingJackpot = true
					end
					if os.clock() - m.LastPuff > 1.2 then
						m.LastPuff = os.clock()
						jackpotFx(m, 0.35)
					end
				else
					playEvo(m, m.Def.Jackpot, false, m.Def.End)
					jackpotFx(m, 1)
					lightPillar(m)
					playFx(m, "Jackpot", false)
				end
			else
				play(p, clip, false)
			end
		end)
	end))
	table.insert(p.Conns, model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			for _, c in p.Conns do
				c:Disconnect()
			end
			if p.Sfx then
				p.Sfx.Destroy()
			end
			if p.Evo then
				p.Evo.Model:Destroy()
			end
			players[model] = nil
		end
	end))
	if shown >= 2 then
		evolve(p, shown)
	end
end

local function step(p: Player, dt: number, visible: boolean)
	local clip = Anim.Clips[p.Clip]
	p.Time += dt
	if p.Time >= clip.Duration then
		if p.Loop then
			p.Time %= clip.Duration
		else
			-- one-shot finished: hold its last frame as the crossfade source, back to the state loop
			Anim.Sample(p.Pose, p.Clip, clip.Duration)
			Anim.CopyPose(p.Pose, p.Out)
			play(p, baseLoop(p.Rig.Model), true)
			clip = Anim.Clips[p.Clip]
		end
	end
	Anim.Sample(p.Pose, p.Clip, p.Time)
	if p.Fade > 0 then
		p.Fade = math.max(0, p.Fade - dt)
		local f = 1 - p.Fade / CROSSFADE
		f = f * f * (3 - 2 * f) -- smoothstep
		Anim.Blend(p.From, p.Pose, f, p.Out)
	else
		Anim.CopyPose(p.Pose, p.Out)
	end
	if visible then
		Anim.Apply(p.Rig, p.Out)
	end
end

local casino = workspace:WaitForChild("Casino")
local folder = casino:WaitForChild("BurnMachines")
for _, m in folder:GetChildren() do
	if m:IsA("Model") then
		task.spawn(attach, m)
	end
end
folder.ChildAdded:Connect(function(m)
	if m:IsA("Model") then
		task.wait() -- let the model's descendants replicate
		attach(m)
	end
end)

RunService.RenderStepped:Connect(function(dt)
	local cam = workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else Vector3.zero
	for model, p in players do
		local dist = (p.Rig.Origin.WorldPosition - camPos).Magnitude
		p.Acc += dt
		if dist > FAR then
			continue -- paused; time catches up when close again
		end
		if dist > NEAR then
			p.Skip += 1
			if p.Skip < 4 then
				continue
			end
		end
		p.Skip = 0
		local acc = math.min(p.Acc, 0.25) -- never jump more than a quarter second
		p.Acc = 0
		local visible = cam == nil or inView(cam, p.Rig.Origin.WorldPosition + Vector3.new(0, 4 * growth, 0), VIEW_RADIUS * growth)
		local m = p.Evo
		if m then
			stepEvo(m, acc, model, visible)
		else
			step(p, acc, visible)
		end
	end
end)

----------------------------------------------------------------------------------------------------
-- Evolution shots (HOT MACHINES Lv 6: golden explosion; Lv 11: infernal version), this client only
----------------------------------------------------------------------------------------------------

local function newFx(name: string, size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.Material = Enum.Material.Neon
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Transparency = transparency
	if shape then
		part.Shape = shape
	end
	part.Parent = fxFolder
	return part
end

local function burst(centre: Vector3, floorY: number, theme: Theme)
	-- flash on screen (white-gold / hellish orange)
	local gui = Instance.new("ScreenGui")
	gui.Name = "WH_EvolveFlash"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = theme.Flash
	frame.BorderSizePixel = 0
	frame.Parent = gui
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	local fadeFlash = TweenService:Create(frame, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 })
	fadeFlash.Completed:Once(function()
		gui:Destroy()
	end)
	fadeFlash:Play()
	-- shockwaves on the floor (gold then white / magma red, orange, yellow)
	for i, col in theme.Waves do
		local disc = newFx("Shockwave", Vector3.new(0.2, 2, 2), CFrame.new(centre.X, floorY + 0.15 + i * 0.05, centre.Z) * CFrame.Angles(0, 0, math.rad(90)), col, 0.15, Enum.PartType.Cylinder)
		local t = TweenService:Create(disc, TweenInfo.new(0.7 + i * 0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.2, 30 + i * 6, 30 + i * 6), Transparency = 1 })
		t.Completed:Once(function()
			disc:Destroy()
		end)
		t:Play()
	end
	-- flying chips with gravity: gold coins, or glowing embers for the infernal shot
	local rng = Random.new()
	local coins = {}
	for i = 1, if theme.Embers then 34 else 26 do
		local col = theme.Chips[(i % #theme.Chips) + 1]
		local c: Part
		if theme.Embers then
			local s = rng:NextNumber(0.22, 0.5)
			c = newFx("Ember", Vector3.new(s, s, s), CFrame.new(centre), col, 0)
		else
			c = newFx("Coin", Vector3.new(0.12, 0.7, 0.7), CFrame.new(centre), col, 0, Enum.PartType.Cylinder)
			c.Material = Enum.Material.SmoothPlastic
		end
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.6, 1.4), rng:NextNumber(-1, 1)).Unit
		table.insert(coins, { Part = c, Vel = dir * rng:NextNumber(16, 26), Spin = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-12, 12), rng:NextNumber(-12, 12)), Rot = CFrame.new() })
	end
	-- infernal: a column of fire shoots up out of the floor and fades
	if theme.Pillar then
		local pillar = newFx("FirePillar", Vector3.new(0.5, 3.2, 3.2), CFrame.new(centre.X, floorY + 0.25, centre.Z) * CFrame.Angles(0, 0, math.rad(90)), theme.Glow, 0.05, Enum.PartType.Cylinder)
		local rise = TweenService:Create(pillar, TweenInfo.new(0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(18, 5.5, 5.5), CFrame = CFrame.new(centre.X, floorY + 9, centre.Z) * CFrame.Angles(0, 0, math.rad(90)), Transparency = 1,
		})
		rise.Completed:Once(function()
			pillar:Destroy()
		end)
		rise:Play()
	end
	-- rays turning behind the machine
	local rays = {}
	for i = 1, 10 do
		local r = newFx("Ray", Vector3.new(0.35, 0.35, 1), CFrame.new(centre), theme.Rays[(i % 2) + 1], 0.2)
		table.insert(rays, { Part = r, Angle = i / 10 * math.pi * 2 })
	end
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function(dt)
		local t = os.clock() - start
		for _, c in coins do
			c.Vel += Vector3.new(0, -45 * dt, 0)
			c.Rot *= CFrame.Angles(c.Spin.X * dt, c.Spin.Y * dt, c.Spin.Z * dt)
			local pos = c.Part.Position + c.Vel * dt
			if pos.Y < floorY + 0.35 then
				pos = Vector3.new(pos.X, floorY + 0.35, pos.Z)
				c.Vel = Vector3.new(c.Vel.X * 0.6, math.abs(c.Vel.Y) * 0.35, c.Vel.Z * 0.6)
			end
			c.Part.CFrame = CFrame.new(pos) * c.Rot
			c.Part.Transparency = math.clamp((t - 1.2) / 0.5, 0, 1)
		end
		local grow = math.clamp(t / 0.35, 0, 1)
		for _, r in rays do
			local a = r.Angle + t * 1.4
			local len = 9 * grow
			local dir = Vector3.new(math.cos(a), math.sin(a), 0)
			r.Part.Size = Vector3.new(0.35 + 0.25 * grow, 0.35 + 0.25 * grow, math.max(0.1, len))
			r.Part.CFrame = CFrame.lookAt(centre + dir * (len / 2), centre + dir * len)
			r.Part.Transparency = 0.2 + 0.8 * math.clamp((t - 0.9) / 0.6, 0, 1)
		end
		if t > 1.8 then
			conn:Disconnect()
			for _, c in coins do
				c.Part:Destroy()
			end
			for _, r in rays do
				r.Part:Destroy()
			end
		end
	end)
end

local function cutscene(p: Player, stage: number)
	local def = STAGES[stage]
	local theme = THEMES[def.Theme]
	local cam = workspace.CurrentCamera
	local origin = p.Rig.Origin.WorldCFrame
	local floorY = origin.Position.Y
	local k = growthTarget * math.max(1, def.Height * (def.Size or 1) / V1_HEIGHT) -- frame the bigger machine it grows into
	local centre = origin.Position + Vector3.new(0, 3.6 * k, 0)
	local front = -origin.LookVector -- glTF front (+Z) is the AnimOrigin's -LookVector
	front = Vector3.new(front.X, 0, front.Z)
	front = if front.Magnitude > 0.1 then front.Unit else Vector3.new(0, 0, -1)
	localPlayer:SetAttribute("InCutscene", true)
	local savedType = cam.CameraType
	local savedRot = cam.CFrame.Rotation
	cam.CameraType = Enum.CameraType.Scriptable
	local shot = CFrame.lookAt(centre + front * 13 * k + Vector3.new(0, 2.2 * k, 0), centre)
	local fly = TweenService:Create(cam, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = shot })
	fly:Play()
	fly.Completed:Wait()

	-- 1. charge: the old machine (v1 or v2) glows, sparks and light build up, the camera shakes more and more
	local hl = Instance.new("Highlight")
	hl.Adornee = if p.Evo then p.Evo.Model else p.Rig.Model
	hl.FillColor = theme.Glow
	hl.OutlineColor = theme.Edge
	hl.FillTransparency = 1
	hl.OutlineTransparency = 1
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = fxFolder
	TweenService:Create(hl, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { FillTransparency = 0.15, OutlineTransparency = 0 }):Play()
	local core = newFx("ChargeCore", Vector3.new(0.2, 0.2, 0.2), CFrame.new(centre), theme.Glow, 1)
	local light = Instance.new("PointLight")
	light.Color = theme.Glow
	light.Range = 20
	light.Brightness = 0
	light.Shadows = false
	light.Parent = core
	TweenService:Create(light, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Brightness = 8 }):Play()
	local sparks = emitter(core, {
		Texture = TEX.star, Color = ColorSequence.new(theme.Edge, theme.Glow), Size = seq(0, 0.45, 1, 0), Lifetime = NumberRange.new(0.4, 0.8),
		Rate = 0, Speed = NumberRange.new(6, 12), SpreadAngle = Vector2.new(180, 180), Drag = 3,
	})
	sparks.Enabled = true
	TweenService:Create(sparks, TweenInfo.new(1.2), { Rate = 80 }):Play()
	playSound(SND.charge, 0.7, 0.75 * theme.Pitch, nil)
	local t0 = os.clock()
	while os.clock() - t0 < 1.25 do
		local k = (os.clock() - t0) / 1.25
		local j = (0.03 + 0.12 * k) * theme.Shake
		cam.CFrame = shot * CFrame.new(math.random() * j - j / 2, math.random() * j - j / 2, 0)
		RunService.RenderStepped:Wait()
	end
	cam.CFrame = shot

	-- 2. burst: flash, shockwaves, coins, rays; the old machine disappears and the new one pops out
	sparks.Enabled = false
	sparks:Emit(40)
	playSound(SND.zap, 0.8, 0.7 * theme.Pitch, nil)
	playSound(SND.whoosh, 0.6, 0.6 * theme.Pitch, nil)
	local cascade = ReplicatedStorage:FindFirstChild("Assets") and ReplicatedStorage.Assets:FindFirstChild("Sounds") and ReplicatedStorage.Assets.Sounds:FindFirstChild("CoinCascade")
	if theme.Coins and cascade and cascade:IsA("Sound") then
		playSound(cascade.SoundId, 0.8, 1, nil)
	end
	burst(centre, floorY, theme)
	hl:Destroy()
	applyGrowth(growthTarget) -- the new machine comes out at its new size (the old one is replaced)
	evolve(p, stage)
	local m = p.Evo
	if m then
		playEvo(m, def.Jackpot, false, def.End)
		m.Fade = 0
		jackpotFx(m, 1.2)
		playFx(m, "Jackpot", false, 1.8) -- straight to v1's jackpot burst (its FX go off near the clip's end)
		-- pop: the new machine grows past its size and settles (AnimScale drives every part's size and place)
		local popStart = os.clock()
		local popConn: RBXScriptConnection
		popConn = RunService.RenderStepped:Connect(function()
			local t = (os.clock() - popStart) / 0.55
			local s
			if t < 0.6 then
				local u = t / 0.6
				s = 0.3 + (1.14 - 0.3) * (1 - (1 - u) ^ 3)
			elseif t < 1 then
				local u = (t - 0.6) / 0.4
				s = 1.14 - 0.14 * u * u * (3 - 2 * u)
			else
				s = 1
			end
			m.Rig.Scale = m.Base * s
			if t >= 1 then
				popConn:Disconnect()
			end
		end)
	end
	TweenService:Create(light, TweenInfo.new(1.4), { Brightness = 0 }):Play()
	task.delay(1.6, function()
		core:Destroy()
	end)
	-- 3. a beat on the new machine, then back to the player
	local hold = os.clock()
	while os.clock() - hold < 1.7 do
		local k = math.clamp((os.clock() - hold) / 0.4, 0, 1)
		local j = 0.18 * (1 - k) * theme.Shake
		cam.CFrame = shot * CFrame.new(math.random() * j - j / 2, math.random() * j - j / 2, 0)
		RunService.RenderStepped:Wait()
	end
	local character = localPlayer.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local back = TweenService:Create(cam, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = CFrame.new(head.Position + Vector3.new(0, 0.4, 0)) * savedRot })
		back:Play()
		back.Completed:Wait()
	end
	cam.CameraType = if savedType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else savedType
	localPlayer:SetAttribute("InCutscene", false)
end

-- HOT MACHINES level -> evolve now (joining or Studio dev: no cutscene) or after the Upgrade window closes (cutscene)
local cutscenePending = false
local function burnLevel(): number
	local v = localPlayer:GetAttribute("Up_BurnSpeed")
	return if typeof(v) == "number" then v else 1
end
local function upgradeWindowOpen(): boolean
	local pg = localPlayer:FindFirstChild("PlayerGui")
	local gui = pg and pg:FindFirstChild("FolkUpgrade")
	return gui ~= nil and gui:IsA("ScreenGui") and gui.Enabled
end
-- the highest stage this level reaches whose assets are here (1 = v1)
local function targetStage(): number
	local level = burnLevel()
	local best = 1
	for stage, def in STAGES do
		if level >= def.Level and stage > best and stageReady(stage) then
			best = stage
		end
	end
	return best
end
local function onLevel(withCutscene: boolean)
	if cutscenePending or targetStage() <= shown then
		return
	end
	if not withCutscene then
		growthTarget = growthFor(burnLevel())
		applyGrowth(growthTarget)
		shown = targetStage()
		for _, p in players do
			evolve(p, shown)
		end
		return
	end
	cutscenePending = true
	task.spawn(function()
		-- wait for the window to close and the player to be in the game
		while upgradeWindowOpen() or localPlayer:GetAttribute("InMenu") == true do
			task.wait(0.1)
		end
		task.wait(0.25)
		-- read the level again now: two evolutions bought in one Upgrade visit give one shot, straight to the higher one
		growthTarget = growthFor(burnLevel())
		local stage = targetStage()
		if stage > shown then
			local target: Player? = nil
			local character = localPlayer.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local best = math.huge
			for _, p in players do
				local d = if root and root:IsA("BasePart") then (p.Rig.Origin.WorldPosition - root.Position).Magnitude else 0
				if d < best then
					best, target = d, p
				end
			end
			shown = stage
			if target then
				local ok, err = pcall(cutscene, target, stage)
				if not ok then
					warn("[BurnMachineAnimator] evolution cutscene: " .. tostring(err))
					workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
					localPlayer:SetAttribute("InCutscene", false)
				end
			end
			for _, p in players do
				evolve(p, stage)
			end
		end
		cutscenePending = false
		onLevel(true) -- the level went up again while the shot played
	end)
end
localPlayer:GetAttributeChangedSignal("Up_BurnSpeed"):Connect(function()
	onLevel(true)
end)
-- joining (or a Studio start) at any level: that size at once, no pop
task.defer(function()
	growthTarget = growthFor(burnLevel())
	applyGrowth(growthTarget)
	onLevel(false)
end)

-- growth pop: once the Upgrade window is closed (and no evolution shot is due), the machine grows to the size of the new
-- level with a little bounce
local pop: { From: number, To: number, T: number }? = nil
RunService.RenderStepped:Connect(function(dt)
	local current = pop
	if current then
		current.T += dt / 0.55
		local t = math.min(current.T, 1)
		local s = 2.4 -- ease-out-back: overshoots a little, then settles
		local e = 1 + (s + 1) * (t - 1) ^ 3 + s * (t - 1) ^ 2
		applyGrowth(current.From + (current.To - current.From) * e)
		if current.T >= 1 then
			applyGrowth(current.To)
			pop = nil
		end
		return
	end
	if cutscenePending or upgradeWindowOpen() or localPlayer:GetAttribute("InMenu") == true then
		return
	end
	growthTarget = growthFor(burnLevel())
	if math.abs(growthTarget - growth) > 1e-3 then
		pop = { From = growth, To = growthTarget, T = 0 }
	end
end)

-- Studio only: ReplicatedStorage attribute DevReplayEvolution = true (set on this client) shows the old machine again
-- and replays the evolution shot, to review it
if RunService:IsStudio() then
	ReplicatedStorage:GetAttributeChangedSignal("DevReplayEvolution"):Connect(function()
		if ReplicatedStorage:GetAttribute("DevReplayEvolution") ~= true or cutscenePending then
			return
		end
		local stage = targetStage()
		if stage < 2 then
			return
		end
		ReplicatedStorage:SetAttribute("DevReplayEvolution", false)
		-- back to the previous stage (v1 or v2), then the shot to the current one
		local prev = stage - 1
		for _, p in players do
			if prev >= 2 then
				evolve(p, prev)
			else
				if p.Evo then
					p.Evo.Model:Destroy()
					p.Evo = nil
				end
				hideV1(p, false)
				placeLabels(p)
				placeFeed(p)
			end
		end
		shown = prev
		onLevel(true)
	end)
end
