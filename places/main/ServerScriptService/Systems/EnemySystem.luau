--!strict
-- EnemySystem (Agent B, 2026-11-16): the GUARD RAID guards and the JUGGERNAUT (record B-2026-11-16-world-events).
-- Guards (2026-11-16): the user's PoliceNPC package, Assets.Events.PoliceMale / PoliceFemale (half each), animated on the
-- clients by Shared.Events.PoliceRig from the model attributes Act / ActAt / AimAt set here. Every GrabberEvery-th guard is
-- a GRABBER (the melee thief below); the others are SHOOTERS (bursts of pistol shots, see thinkShooter).
-- Juggernaut (2026-11-16): the user's PoliceJuggernaut package, Assets.Events.PoliceJuggernaut (riot police with a shield),
-- animated with its own VFX on the clients by Shared.Events.JuggernautRig from the model attributes Act / ActAt / ActW /
-- ActR / ActF / ActDur / RunAt / RunDur / EndAt, SlamCenter, FireCenter and the telegraph sizes set here (the old R15
-- placeholder stays only as a fallback if the model is missing).
--   * Guards come through the GUARD ACCESS doors of the map's RAID AREA (Workspace.Casino.Map.RaidArea.GuardDoor),
--     chase the nearest player in the game (a little keener on full bags), raise the baton (WindUp, shown to everyone),
--     then strike if the player is still in reach: Damage, and a share of the bag goes into the guard's sack
--     (LoopState.StealFromBag). Attack tokens: at most MaxPerTarget guards have the turn to strike one player; the others
--     hold their own spot on a ring 8-11 studs around them and take a turn when a striker falls or leaves.
--     KO: the sack drops on the floor (EventSystem's loot piles) and every player who hit the guard gets KoTokens.
--   * The juggernaut walks slowly after the nearest player: a ground SLAM when someone is close (circle telegraph on its
--     fist's spot, damage and knock back at the pop, from the same numbers that drew it), a CHARGE at players farther away
--     (line telegraph, then it runs the line; anyone in its width is hit once; a charge that hits nobody leaves it STUNNED,
--     taking double damage) and a suppressive FIRE at mid range (a zone on the player's spot, then both guns hit anyone
--     still inside every tick; it alternates with the charge). Under EnrageAt health it gets faster and its attacks come
--     sooner. No timer (user): it hunts until KO; the KO showers every player in the game with gems.
--   * Brains think at 10 Hz (staggered); a charge is checked every frame. Paths: PathfindingService per enemy size,
--     recomputed for moving targets, straight MoveTo when the line is clear; stuck enemies repath, then go back to a door.
--   * Damage comes from WeaponSystem (EnemySystem.Damage / FromPart / MeleeTarget). Model attributes for the clients:
--     WH_Enemy (kind), Health, MaxHealth, Dead, Enraged; the sack part LootSack has attribute Money.
--   * EventFx to clients: ("WindUp", model), ("Swing", model, hit), ("Steal", model, player, money), ("EnemyHit", model,
--     amount), ("KO", model, hitDir?), ("Telegraph", data), ("Slam", center, radius), ("ChargeUp", model), ("Charge", model),
--     ("Enrage", model), ("Spawn", model, kind), ("FireUp", model, center, radius, lead, duration), ("Stun", model, time).
--   * Entrances (A, 2026-11-17, record A-2026-11-17-events-balance-cutscenes; see "entrances" below): with an Entry the
--     enemies of an event all come through ONE GUARD ACCESS door, which bursts (door attributes BreachKind / BreachAt, drawn
--     by the clients' EventCutscenes), and they do nothing to the players until the entrance cutscene has ended. The
--     juggernaut runs through the door, plays its Roar act and sprints down the room. Enemy parts are in the collision
--     group WH_Enemy, which does not collide with the door parts (WH_GuardDoor): players still cannot walk through.

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local EventConfig = require(ReplicatedStorage.Shared.Events.EventConfig)
local LoopState = require(script.Parent.LoopState)
local LifeSystem = require(script.Parent.LifeSystem)

local G = EventConfig.Guard
local J = EventConfig.Juggernaut
local CUT = EventConfig.Cutscene
local ENEMY_GROUP, DOOR_GROUP = "WH_Enemy", "WH_GuardDoor" -- enemies pass the GUARD ACCESS door colliders; players do not

local EnemySystem = {}

export type Enemy = {
	Kind: string, -- "Guard" | "Juggernaut"
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Health: number,
	MaxHealth: number,
	Radius: number,
	State: string,
	StateUntil: number,
	Target: Player?,
	RetargetAt: number,
	NextThink: number,
	NextAttack: number,
	NextSlam: number,
	NextCharge: number,
	Engaged: boolean,
	Dead: boolean,
	Enraged: boolean,
	Damagers: { [Player]: boolean },
	LootMoney: number,
	LootItems: { [string]: number },
	Sack: BasePart?,
	Path: Path,
	Waypoints: { PathWaypoint }?,
	WpIndex: number,
	PathAt: number,
	PathGoal: Vector3,
	Computing: boolean,
	ProgressPos: Vector3,
	ProgressAt: number,
	Tracks: { [string]: AnimationTrack },
	Shoulders: { Motor6D },
	ShoulderRest: { [Motor6D]: CFrame },
	Waist: Motor6D?,
	WaistRest: CFrame?,
	SlamCenter: Vector3?,
	ChargeFrom: Vector3?,
	ChargeDir: Vector3?,
	ChargeUntil: number,
	ChargeHit: { [Player]: boolean },
	HitDir: Vector3?, -- (A, 2026-12-07, fix list) the last player hit's flat direction, sent with the KO (police ragdoll)
	WalkSpeed: number,
	Ring: number, -- a guard waiting for its turn holds this spot around the player (angle, radius)
	RingRadius: number,
	Role: string, -- guards: "Shooter" | "Grabber"
	BurstEnd: number,
	NextShot: number,
	ShootRing: number,
	ShootRingRadius: number,
	Tier: { [string]: any }?, -- this raid's tier (EventConfig.Guard.Tiers): overrides G's numbers for this guard
	JT: { [string]: any }?, -- the juggernaut's resolved numbers for its level (EventConfig.Juggernaut.Tiers)
	NextFire: number,
	FireCenter: Vector3?,
	NextTick: number,
	LastRanged: string, -- "Charge" | "Fire": the juggernaut alternates them when both are ready
	Enter: { Goal: Vector3, Base: Vector3, Look: Vector3, Until: number }?, -- a guard coming through the door (State "Entering")
	HoldUntil: number, -- os.clock(): it does nothing to the players before this (the entrance cutscene)
}
-- a GUARD ACCESS door: Base = the floor point on the door's plane, Look = into the room, Side = along the door
type Door = { Inside: Vector3, Look: Vector3, Base: Vector3, Side: Vector3, Part: BasePart? }
-- how the enemies of an event come in (times are os.clock()): which door, when it bursts, when they may act
export type Entry = { Door: number, BreachAt: number, HoldUntil: number }

local enemies: { Enemy } = {}
local byModel: { [Model]: Enemy } = {}
local folder: Folder? = nil
local remote: RemoteEvent? = nil
local pending = 0 -- guards still to come through the doors
local spawnGen = 0
local koListeners: { (Enemy) -> () } = {}
local lootDropper: ((Vector3, number, { [string]: number }) -> ())? = nil
local lootReturner: ((number, { [string]: number }) -> ())? = nil
local gemShower: ((Vector3, number?) -> ())? = nil
local doors: { Door } = {}
local rng = Random.new()

local ANIM = {
	Idle = "rbxassetid://507766666", -- Roblox's default R15 animations
	Walk = "rbxassetid://507777826",
	Run = "rbxassetid://507767714",
}

local function fire(player: Player?, ...: any)
	local r = remote
	if not r then
		return
	end
	if player then
		r:FireClient(player, ...)
	else
		r:FireAllClients(...)
	end
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
local function refreshRayFilter()
	local list: { Instance } = {}
	if folder then
		table.insert(list, folder)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	rayParams.FilterDescendantsInstances = list
end

-- the floor under a point (paths go to the floor, not to a jumping player's body)
local function groundAt(pos: Vector3): Vector3
	local hit = workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -40, 0), rayParams)
	return if hit then hit.Position else pos
end

local function clearLine(a: Vector3, b: Vector3): boolean
	local d = b - a
	if d.Magnitude < 0.1 then
		return true
	end
	return workspace:Raycast(a, d, rayParams) == nil
end

-- ===== placeholder models =====
local function weldTo(part: BasePart, to: BasePart, offset: CFrame)
	part.CFrame = to.CFrame * offset
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = true
	part.CanTouch = false
	part.Massless = true
	local w = Instance.new("WeldConstraint")
	w.Part0 = to
	w.Part1 = part
	w.Parent = part
end

local function addPart(model: Model, name: string, size: Vector3, color: Color3, material: Enum.Material, to: BasePart, offset: CFrame, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = model
	weldTo(p, to, offset)
	return p
end

local function rig(colors: { [string]: Color3 }): Model
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = colors.Head
	desc.TorsoColor = colors.Torso
	desc.LeftArmColor = colors.Arms
	desc.RightArmColor = colors.Arms
	desc.LeftLegColor = colors.Legs
	desc.RightLegColor = colors.Legs
	local model = Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	for _, d in model:GetDescendants() do
		if d:IsA("LocalScript") or d:IsA("Script") then
			d:Destroy() -- (the Animate script is for player characters)
		end
	end
	return model
end

local function buildPlaceholderGuard(): Model
	local m = rig({ Head = Color3.fromRGB(234, 184, 146), Torso = Color3.fromRGB(32, 44, 92), Arms = Color3.fromRGB(32, 44, 92), Legs = Color3.fromRGB(22, 24, 38) })
	m.Name = "Guard"
	local head = m:FindFirstChild("Head") :: BasePart
	local upper = m:FindFirstChild("UpperTorso") :: BasePart
	local lower = m:FindFirstChild("LowerTorso") :: BasePart
	local hand = m:FindFirstChild("RightHand") :: BasePart
	local navy, black, gold = Color3.fromRGB(16, 22, 50), Color3.fromRGB(18, 18, 22), Color3.fromRGB(255, 196, 40)
	-- police cap, sunglasses, badge, belt, baton
	addPart(m, "Cap", Vector3.new(1.3, 0.42, 1.3), navy, Enum.Material.SmoothPlastic, head, CFrame.new(0, 0.62, 0.02))
	addPart(m, "CapBrim", Vector3.new(1.32, 0.1, 0.55), black, Enum.Material.SmoothPlastic, head, CFrame.new(0, 0.42, -0.72))
	addPart(m, "CapBadge", Vector3.new(0.3, 0.26, 0.06), gold, Enum.Material.Metal, head, CFrame.new(0, 0.66, -0.66))
	addPart(m, "Shades", Vector3.new(1.0, 0.2, 0.08), black, Enum.Material.Glass, head, CFrame.new(0, 0.12, -0.6))
	addPart(m, "Badge", Vector3.new(0.34, 0.34, 0.08), gold, Enum.Material.Metal, upper, CFrame.new(-0.42, 0.28, -0.52) * CFrame.Angles(0, 0, math.rad(45)))
	addPart(m, "Belt", Vector3.new(2.05, 0.28, 1.08), black, Enum.Material.SmoothPlastic, lower, CFrame.new(0, 0.12, 0))
	local baton = addPart(m, "Baton", Vector3.new(2.3, 0.26, 0.26), black, Enum.Material.SmoothPlastic, hand, CFrame.new(0, -0.15, -0.75) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
	local tip = Instance.new("Attachment")
	tip.Name = "BatonTip"
	tip.Position = Vector3.new(1.1, 0, 0)
	tip.Parent = baton
	return m
end

-- a guard: the user's police (male or female, at random); the old placeholder only if the models are missing
local function buildGuard(): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local ev = assets and assets:FindFirstChild("Events")
	local pick = ev and ev:FindFirstChild(if rng:NextNumber() < 0.5 then "PoliceMale" else "PoliceFemale")
	if pick and pick:IsA("Model") then
		local m = pick:Clone()
		m.Name = "Guard"
		m:SetAttribute("Act", "")
		m:SetAttribute("AimAt", 0)
		return m
	end
	return buildPlaceholderGuard()
end

local function buildPlaceholderJuggernaut(): Model
	local m = rig({ Head = Color3.fromRGB(70, 60, 56), Torso = Color3.fromRGB(46, 46, 54), Arms = Color3.fromRGB(58, 58, 68), Legs = Color3.fromRGB(34, 34, 40) })
	m.Name = "Juggernaut"
	local head = m:FindFirstChild("Head") :: BasePart
	local upper = m:FindFirstChild("UpperTorso") :: BasePart
	local lower = m:FindFirstChild("LowerTorso") :: BasePart
	local steel, dark, red, gold = Color3.fromRGB(88, 92, 104), Color3.fromRGB(28, 28, 34), Color3.fromRGB(255, 40, 30), Color3.fromRGB(255, 184, 40)
	-- armour: helmet with a red visor, chest plate with a glowing core, shoulder pads, gauntlets, belt
	addPart(m, "Helmet", Vector3.new(1.55, 1.45, 1.55), steel, Enum.Material.DiamondPlate, head, CFrame.new(0, 0.12, 0.02))
	addPart(m, "Visor", Vector3.new(1.2, 0.18, 0.12), red, Enum.Material.Neon, head, CFrame.new(0, 0.18, -0.8))
	addPart(m, "Chest", Vector3.new(2.3, 1.7, 1.35), steel, Enum.Material.DiamondPlate, upper, CFrame.new(0, 0.1, -0.02))
	addPart(m, "Core", Vector3.new(0.6, 0.6, 0.12), gold, Enum.Material.Neon, upper, CFrame.new(0, 0.25, -0.72) * CFrame.Angles(0, 0, math.rad(45)))
	for _, side in { { "Left", -1 }, { "Right", 1 } } do
		local arm = m:FindFirstChild(side[1] .. "UpperArm") :: BasePart
		local handPart = m:FindFirstChild(side[1] .. "Hand") :: BasePart
		addPart(m, side[1] .. "Pad", Vector3.new(1.45, 0.7, 1.45), steel, Enum.Material.DiamondPlate, arm, CFrame.new(0.15 * side[2] :: number, 0.45, 0))
		addPart(m, side[1] .. "Fist", Vector3.new(1.05, 1.05, 1.05), dark, Enum.Material.Metal, handPart, CFrame.new(0, -0.1, 0))
	end
	addPart(m, "Belt", Vector3.new(2.2, 0.4, 1.2), dark, Enum.Material.Metal, lower, CFrame.new(0, 0.1, 0))
	return m
end

-- the juggernaut: the user's PoliceJuggernaut (attribute Rig = "Juggernaut"); the old placeholder only if it is missing
local function buildJuggernaut(): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local ev = assets and assets:FindFirstChild("Events")
	local src = ev and ev:FindFirstChild("PoliceJuggernaut")
	if src and src:IsA("Model") then
		local m = src:Clone()
		m.Name = "Juggernaut"
		return m
	end
	return buildPlaceholderJuggernaut()
end

-- ===== animation helpers =====
local function setupAnim(e: Enemy)
	local clientRig = e.Model:GetAttribute("Rig") ~= nil -- police / juggernaut: animated on the clients
	local animator = e.Humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = e.Humanoid
	for name, id in (if clientRig then {} else ANIM) do
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(a)
		end)
		if ok and track then
			track.Looped = true
			track.Priority = if name == "Idle" then Enum.AnimationPriority.Idle else Enum.AnimationPriority.Movement
			e.Tracks[name] = track
		end
	end
	if e.Tracks.Idle then
		e.Tracks.Idle:Play()
	end
	for _, side in { "Left", "Right" } do
		local arm = e.Model:FindFirstChild(side .. "UpperArm")
		local m = arm and arm:FindFirstChild(side .. "Shoulder")
		if m and m:IsA("Motor6D") then
			table.insert(e.Shoulders, m)
			e.ShoulderRest[m] = m.C0
		end
	end
	local upper = e.Model:FindFirstChild("UpperTorso")
	local waist = upper and upper:FindFirstChild("Waist")
	if waist and waist:IsA("Motor6D") then
		e.Waist = waist
		e.WaistRest = waist.C0
	end
end

local function stepAnim(e: Enemy)
	local speed = flat(e.Root.AssemblyLinearVelocity).Magnitude / e.Model:GetScale()
	local walk, run = e.Tracks.Walk, e.Tracks.Run
	if speed > 0.6 then
		local useRun = speed > 11 and run ~= nil
		local t = if useRun then run else walk
		local other = if useRun then walk else run
		if other and other.IsPlaying then
			other:Stop(0.15)
		end
		if t then
			if not t.IsPlaying then
				t:Play(0.15)
			end
			t:AdjustSpeed(if useRun then speed / 16 else speed / 8)
		end
	else
		if walk and walk.IsPlaying then
			walk:Stop(0.2)
		end
		if run and run.IsPlaying then
			run:Stop(0.2)
		end
	end
end

-- arms: rotation about the shoulder's X axis (R15: positive swings the arm forward, about -2.6 holds it up and back over
-- the head for a wind-up)
local function arms(e: Enemy, which: string, angle: number, time: number)
	for _, m in e.Shoulders do
		local isRight = m.Name == "RightShoulder"
		if which == "both" or (which == "right" and isRight) then
			local rest = e.ShoulderRest[m]
			TweenService:Create(m, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { C0 = rest * CFrame.Angles(angle, 0, 0) }):Play()
		end
	end
end

local function lean(e: Enemy, angle: number, time: number)
	local w, rest = e.Waist, e.WaistRest
	if w and rest then
		TweenService:Create(w, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { C0 = rest * CFrame.Angles(angle, 0, 0) }):Play()
	end
end

local function face(e: Enemy, point: Vector3)
	local root = e.Root
	local to = flat(point - root.Position)
	if to.Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + to)
	end
end

local function stop(e: Enemy)
	e.Humanoid:MoveTo(e.Root.Position)
	e.Waypoints = nil
end

-- ===== movement =====
local function moveToward(e: Enemy, goal: Vector3, now: number)
	local root = e.Root
	local pos = root.Position
	local dist = flat(goal - pos).Magnitude
	-- close and nothing in between: straight there
	if dist < 16 and clearLine(pos, goal + Vector3.new(0, 2, 0)) then
		e.Waypoints = nil
		e.Humanoid:MoveTo(goal)
	else
		if (not e.Waypoints or now - e.PathAt > 0.8 or (e.PathGoal - goal).Magnitude > 6) and not e.Computing then
			e.Computing = true
			local from = pos
			task.spawn(function()
				local ok = pcall(function()
					e.Path:ComputeAsync(from, goal)
				end)
				e.Computing = false
				e.PathAt = os.clock()
				e.PathGoal = goal
				if ok and e.Path.Status == Enum.PathStatus.Success then
					e.Waypoints = e.Path:GetWaypoints()
					e.WpIndex = 2
				else
					e.Waypoints = nil
					if not e.Dead and e.State == "Chase" then
						e.Humanoid:MoveTo(goal) -- no path: straight at it, then try again
					end
				end
			end)
		end
		local wps = e.Waypoints
		if wps then
			local wp = wps[e.WpIndex]
			while wp and flat(wp.Position - pos).Magnitude < 2.5 * e.Model:GetScale() do
				e.WpIndex += 1
				wp = wps[e.WpIndex]
			end
			e.Humanoid:MoveTo(if wp then wp.Position else goal)
		end
	end
	-- stuck: no progress for a while while still far from the goal -> repath (a guard hops); far too long -> back to a
	-- door. Standing next to the goal is not stuck (playtest 2026-11-16: guards beside their target kept jumping and
	-- climbed on each other).
	if (pos - e.ProgressPos).Magnitude > 1.5 or dist < 4 * e.Model:GetScale() then
		e.ProgressPos = pos
		e.ProgressAt = now
	elseif now - e.ProgressAt > 2.5 then
		e.Waypoints = nil
		e.Humanoid.Jump = e.Kind == "Guard"
		if now - e.ProgressAt > 9 and #doors > 0 then
			local d = doors[rng:NextInteger(1, #doors)]
			e.Model:PivotTo(CFrame.lookAt(d.Inside + Vector3.new(0, 3 * e.Model:GetScale(), 0), d.Inside + Vector3.new(0, 3 * e.Model:GetScale(), 0) + d.Look))
			e.ProgressPos = e.Root.Position
			e.ProgressAt = now
		end
	end
end

-- the player to chase: the nearest one in the game (guards also like full bags); keeps the current one unless another is
-- clearly closer
local function pickTarget(e: Enemy): Player?
	local best, bestScore = nil, math.huge
	local pos = e.Root.Position
	for _, p in LifeSystem.ActivePlayers() do
		local r = LifeSystem.RootOf(p)
		if r then
			local d = (r.Position - pos).Magnitude
			local score = d
			if e.Kind == "Guard" then
				score -= math.min(12, (p:GetAttribute("BagSpace") or 0) :: number * 0.02)
			end
			if p == e.Target then
				score *= 0.75
			end
			if score < bestScore then
				best, bestScore = p, score
			end
		end
	end
	return best
end

-- ===== guards =====
-- attack tokens (LihFolk "NPC AI and Behaviour"): at most MaxPerTarget guards have the turn to strike one player; the
-- others hold a spot on a ring around them, and take a turn when one of the strikers falls or leaves (playtest
-- 2026-11-16 with 12 guards: without this they all piled onto the player)
local tokens: { [Player]: { [Enemy]: boolean } } = {}
local function dropToken(e: Enemy)
	for _, set in tokens do
		set[e] = nil
	end
end
local function takeToken(e: Enemy, target: Player): boolean
	local set = tokens[target]
	if not set then
		set = {}
		tokens[target] = set
	end
	local n = 0
	for g in set do
		if g.Dead or g.Target ~= target or not g.Model.Parent then
			set[g] = nil
		elseif g ~= e then
			n += 1
		end
	end
	if set[e] then
		return true
	end
	if n < G.MaxPerTarget then
		set[e] = true
		return true
	end
	return false
end

-- a guard number from its raid's tier (EventConfig.Guard.Tiers), else EventConfig.Guard
local function T(e: Enemy, key: string): any
	local t = e.Tier
	local v = if t then t[key] else nil
	if v ~= nil then
		return v
	end
	return (G :: any)[key]
end

local function updateSack(e: Enemy)
	local items = 0
	for _, n in e.LootItems do
		items += n
	end
	if items <= 0 then
		return
	end
	local upper = e.Model:FindFirstChild("UpperTorso") :: BasePart?
	if not upper then
		return
	end
	local s = 0.9 + math.min(1.5, items ^ (1 / 3) * 0.16)
	local sack = e.Sack
	if not sack or not sack.Parent then
		local p = Instance.new("Part")
		p.Name = "LootSack"
		p.Shape = Enum.PartType.Ball
		p.Color = Color3.fromRGB(150, 110, 60)
		p.Material = Enum.Material.Fabric
		p.Size = Vector3.one * s
		p.Parent = e.Model
		weldTo(p, upper, CFrame.new(0, 0.2, 0.55 + s / 2))
		sack = p
		e.Sack = p
	else
		local w = sack:FindFirstChildOfClass("WeldConstraint")
		if w then
			w.Enabled = false
		end
		sack.Size = Vector3.one * s
		sack.CFrame = upper.CFrame * CFrame.new(0, 0.2, 0.55 + s / 2)
		if w then
			w.Enabled = true
		end
	end
	sack:SetAttribute("Money", e.LootMoney)
end

local function strike(e: Enemy, now: number)
	e.State = "Chase"
	e.NextAttack = now + T(e, "Cooldown") -- (A, 2026-12-07, fix list 2) the raid's tier first: EventSystem scales it with the crew's weapons
	arms(e, "right", 0.5, 0.09)
	task.delay(0.12, function()
		if not e.Dead then
			arms(e, "right", 0, 0.25)
		end
	end)
	local target = e.Target
	local hit = false
	if target and LifeSystem.IsActive(target) then
		local r = LifeSystem.RootOf(target)
		if r and flat(r.Position - e.Root.Position).Magnitude <= G.Reach + 1.2 and math.abs(r.Position.Y - e.Root.Position.Y) < 6 then
			hit = LifeSystem.Damage(target, T(e, "Damage"), e.Root.Position)
			if hit then
				-- Fodera blindata (talent, 2026-11-18): the guard takes a smaller share
				local share = require(script.Parent.TalentSystem).StealShare(target, T(e, "StealShare"))
				local money, items = LoopState.StealFromBag(target, share)
				if money > 0 then
					require(script.Parent.TalentSystem).NoteClassSteal(target) -- (B, 2026-12-17) RUNNER / BODYGUARD show they cut it
					e.LootMoney += money
					for k, n in items do
						e.LootItems[k] = (e.LootItems[k] or 0) + n
					end
					updateSack(e)
					fire(nil, "Steal", e.Model, target, money)
				end
			end
		end
	end
	fire(nil, "Swing", e.Model, hit)
end

-- ===== shooters =====
local shootTokens: { [Player]: { [Enemy]: boolean } } = {}
local function takeShootToken(e: Enemy, target: Player): boolean
	local set = shootTokens[target]
	if not set then
		set = {}
		shootTokens[target] = set
	end
	local n = 0
	for g in set do
		if g.Dead or g.Target ~= target or g.State ~= "Shooting" then
			set[g] = nil
		elseif g ~= e then
			n += 1
		end
	end
	if n < T(e, "ShootersPerTarget") then
		set[e] = true
		return true
	end
	return false
end

local shotParams = RaycastParams.new()
shotParams.FilterType = Enum.RaycastFilterType.Exclude
shotParams.IgnoreWater = true

-- one pistol shot at the target: from the guard's chest, inside a cone that widens when the target runs; any player it
-- meets is hit (the guards' own folder and the loot piles are ignored)
local function guardShot(e: Enemy, target: Player)
	local troot = LifeSystem.RootOf(target)
	if not troot then
		return
	end
	local root = e.Root
	local from = root.Position + Vector3.new(0, 1.4, 0) + flat(root.CFrame.LookVector) * 1.1
	local aim = troot.Position + Vector3.new(0, 0.6, 0)
	local d = aim - from
	local dist = d.Magnitude
	if dist < 0.1 then
		return
	end
	local speed = flat(troot.AssemblyLinearVelocity).Magnitude
	local spread = math.rad(math.min(G.ShotSpreadMax, T(e, "ShotSpread") + speed * G.ShotSpreadPerSpeed))
	local cone = CFrame.lookAt(Vector3.zero, d.Unit) * CFrame.Angles(0, 0, rng:NextNumber(0, math.pi * 2)) * CFrame.Angles(rng:NextNumber(0, spread), 0, 0)
	local dir = cone.LookVector
	local list: { Instance } = {}
	if folder then
		table.insert(list, folder)
	end
	local piles = workspace:FindFirstChild("WH_LootPiles")
	if piles then
		table.insert(list, piles)
	end
	shotParams.FilterDescendantsInstances = list
	local res = workspace:Raycast(from, dir * (dist + 25), shotParams)
	local hitPos = if res then res.Position else from + dir * (dist + 25)
	local victim: Player? = nil
	if res then
		local model = res.Instance:FindFirstAncestorOfClass("Model")
		victim = if model then Players:GetPlayerFromCharacter(model) else nil
	end
	local hit = false
	if victim then
		hit = LifeSystem.Damage(victim, T(e, "ShotDamage"), from)
	end
	fire(nil, "GuardShot", e.Model, hitPos, hit, if res then res.Normal else nil)
end

local function endBurst(e: Enemy, now: number)
	e.State = "Chase"
	e.Model:SetAttribute("Act", "")
	e.Model:SetAttribute("AimAt", 0)
	local cd = T(e, "BurstCooldown")
	e.NextAttack = now + rng:NextNumber(cd[1], cd[2])
	for _, set in shootTokens do
		set[e] = nil
	end
end

local function thinkShooter(e: Enemy, now: number)
	if e.State == "Shooting" then
		local target = e.Target
		local troot = if target then LifeSystem.RootOf(target) else nil
		if not target or not troot or not LifeSystem.IsActive(target) or now >= e.BurstEnd
			or not clearLine(e.Root.Position + Vector3.new(0, 1.5, 0), troot.Position) then
			endBurst(e, now)
			return
		end
		stop(e)
		face(e, troot.Position)
		if now >= e.NextShot then
			e.NextShot = now + T(e, "ShotInterval")
			guardShot(e, target)
		end
		return
	end
	local target = e.Target
	if not target or not LifeSystem.IsActive(target) or now >= e.RetargetAt then
		e.Target = pickTarget(e)
		e.RetargetAt = now + 1
		target = e.Target
	end
	if not target then
		stop(e)
		return
	end
	local troot = LifeSystem.RootOf(target)
	if not troot then
		return
	end
	local root = e.Root
	local d = flat(troot.Position - root.Position).Magnitude
	local sees = d <= G.ShootRange and clearLine(root.Position + Vector3.new(0, 1.5, 0), troot.Position)
	if sees and now >= e.NextAttack and takeShootToken(e, target) then
		-- a burst: stop, raise the pistol (everyone sees the red laser), first shot on the animation's Fire marker
		e.State = "Shooting"
		e.BurstEnd = now + rng:NextNumber(G.BurstTime[1], G.BurstTime[2])
		e.NextShot = now + G.FirstShot
		stop(e)
		face(e, troot.Position)
		e.Model:SetAttribute("AimAt", target.UserId)
		e.Model:SetAttribute("Act", "Shoot")
		e.Model:SetAttribute("ActAt", workspace:GetServerTimeNow())
		return
	end
	-- no turn yet: hold a spot on a wide ring around the player, facing them; too far or no line: go closer
	if sees then
		local goal = troot.Position + Vector3.new(math.cos(e.ShootRing), 0, math.sin(e.ShootRing)) * e.ShootRingRadius
		local left = flat(goal - root.Position).Magnitude
		if left < 2 or (d >= G.ShootMin and d <= G.ShootRange - 2 and left < 5) then
			stop(e)
			face(e, troot.Position)
			e.ProgressAt = now
			return
		end
		if now - e.ProgressAt > 2 then
			e.ShootRing += 0.7 -- that spot is blocked: try the next one
			e.ProgressAt = now
		end
		moveToward(e, groundAt(goal), now)
	else
		moveToward(e, groundAt(troot.Position), now)
	end
end

local function thinkGuard(e: Enemy, now: number)
	if e.Role == "Shooter" then
		thinkShooter(e, now)
		return
	end
	if e.State == "WindUp" then
		if now >= e.StateUntil then
			strike(e, now)
		end
		return
	end
	local target = e.Target
	if not target or not LifeSystem.IsActive(target) or now >= e.RetargetAt then
		e.Target = pickTarget(e)
		e.RetargetAt = now + 1
		target = e.Target
	end
	if not target then
		e.Engaged = false
		stop(e)
		return
	end
	local troot = LifeSystem.RootOf(target)
	if not troot then
		return
	end
	local root = e.Root
	local d = flat(troot.Position - root.Position).Magnitude
	local turn = false
	if d <= G.Reach + 4 then
		turn = takeToken(e, target)
	else
		dropToken(e)
	end
	e.Engaged = turn
	if turn then
		if d <= G.Reach and now >= e.NextAttack and math.abs(troot.Position.Y - root.Position.Y) < 6 then
			e.State = "WindUp"
			e.StateUntil = now + G.WindUp
			stop(e)
			face(e, troot.Position)
			arms(e, "right", -2.6, G.WindUp * 0.8)
			fire(nil, "WindUp", e.Model)
			return
		end
		-- in reach and waiting for the next strike: stand and face the player (no pushing into them)
		if d <= G.Reach - 0.8 then
			stop(e)
			face(e, troot.Position)
			return
		end
		moveToward(e, groundAt(troot.Position), now)
		return
	end
	-- not its turn: hold its own spot on a ring around the player, facing them
	local goal = troot.Position
	if d < e.RingRadius + 6 then
		goal = troot.Position + Vector3.new(math.cos(e.Ring), 0, math.sin(e.Ring)) * e.RingRadius
		local left = flat(goal - root.Position).Magnitude
		if left < 1.5 then
			stop(e)
			face(e, troot.Position)
			e.ProgressAt = now
			return
		end
		if now - e.ProgressAt > 2 then
			e.Ring += 0.8 -- that spot is blocked (a prop, another guard): try the next one
			e.ProgressAt = now
		end
	end
	moveToward(e, groundAt(goal), now)
end

-- ===== juggernaut =====
-- the juggernaut's numbers for its level: the tier's keys over EventConfig.Juggernaut's (Slam / Charge key by key)
local function resolveJ(tier: { [string]: any }?): { [string]: any }
	local t = tier or {}
	local slam = table.clone(J.Slam)
	for k, v in (t.Slam or {}) :: any do
		slam[k] = v
	end
	local charge = table.clone(J.Charge)
	for k, v in (t.Charge or {}) :: any do
		charge[k] = v
	end
	local fireT = table.clone(J.Fire)
	for k, v in (t.Fire or {}) :: any do
		fireT[k] = v
	end
	local stun = table.clone(J.Stun)
	for k, v in (t.Stun or {}) :: any do
		stun[k] = v
	end
	return {
		Fire = fireT, Stun = stun,
		Slam = slam, Charge = charge, WalkSpeed = t.WalkSpeed or J.WalkSpeed, EnragedSpeed = t.EnragedSpeed or J.EnragedSpeed,
		EnragedCooldown = t.EnragedCooldown or J.EnragedCooldown, EnrageAt = J.EnrageAt, Gems = t.Gems or J.Gems.PerPlayer,
	}
end
local DEFAULT_JT = resolveJ(nil)
local function JT(e: Enemy): { [string]: any }
	return e.JT or DEFAULT_JT
end

-- the clients' animation cue (JuggernautRig): what it is doing, since when (server time), plus that action's numbers
local function setAct(e: Enemy, act: string, extra: { [string]: any }?)
	local m = e.Model
	m:SetAttribute("Act", act)
	m:SetAttribute("ActAt", workspace:GetServerTimeNow())
	for k, v in (extra or {}) :: any do
		m:SetAttribute(k, v)
	end
end

local function cooldownMul(e: Enemy): number
	return if e.Enraged then JT(e).EnragedCooldown else 1
end

local function slamPop(e: Enemy, now: number)
	local center = e.SlamCenter or e.Root.Position
	local S = JT(e).Slam
	for _, p in LifeSystem.ActivePlayers() do
		local r = LifeSystem.RootOf(p)
		if r then
			local rel = flat(r.Position - center)
			if rel.Magnitude <= S.Radius + 0.8 and math.abs(r.Position.Y - center.Y) < 9 then
				if LifeSystem.Damage(p, S.Damage, center) then
					local dir = if rel.Magnitude > 0.1 then rel.Unit else flat(e.Root.CFrame.LookVector).Unit
					LifeSystem.Knock(p, dir * S.Knock + Vector3.new(0, S.Knock * 0.45, 0))
				end
			end
		end
	end
	arms(e, "both", 0.3, 0.08)
	task.delay(0.25, function()
		if not e.Dead then
			arms(e, "both", 0, 0.4)
		end
	end)
	fire(nil, "Slam", center, S.Radius, e.Model:GetAttribute("Rig") == "Juggernaut") -- true: the model shows its own debris
	e.NextSlam = now + S.Cooldown * cooldownMul(e)
	e.State = "Recover"
	e.StateUntil = now + S.Recover
end

local function chargeEnd(e: Enemy, now: number)
	e.Humanoid.WalkSpeed = e.WalkSpeed
	stop(e)
	lean(e, 0, 0.3)
	e.NextCharge = now + JT(e).Charge.Cooldown * cooldownMul(e)
	if next(e.ChargeHit) == nil and not e.Dead then
		-- a charge that hit nobody (user 2026-11-16, "Carica a vuoto"): dazed, taking double damage
		local st = JT(e).Stun
		e.State = "Stunned"
		e.StateUntil = now + st.Duration
		setAct(e, "Stun", { ActDur = st.Duration })
		fire(nil, "Stun", e.Model, st.Duration)
		return
	end
	e.Model:SetAttribute("EndAt", workspace:GetServerTimeNow())
	e.State = "Recover"
	e.StateUntil = now + JT(e).Charge.Recover
end

-- FIRE: every Tick while firing, anyone inside the zone takes the damage (no knock back)
local function fireTick(e: Enemy, now: number)
	local F = JT(e).Fire
	local center = e.FireCenter
	if not center then
		return
	end
	while now >= e.NextTick and e.NextTick < e.StateUntil do
		e.NextTick += F.Tick
		for _, p in LifeSystem.ActivePlayers() do
			local r = LifeSystem.RootOf(p)
			if r and flat(r.Position - center).Magnitude <= F.Radius + 0.8 and math.abs(r.Position.Y - center.Y) < 9 then
				LifeSystem.Damage(p, F.Damage, e.Root.Position)
			end
		end
	end
end

local function stepCharge(e: Enemy, now: number)
	local C = JT(e).Charge
	local from, dir = e.ChargeFrom, e.ChargeDir
	if not from or not dir then
		chargeEnd(e, now)
		return
	end
	local root = e.Root
	local along = flat(root.Position - from):Dot(dir)
	for _, p in LifeSystem.ActivePlayers() do
		if not e.ChargeHit[p] then
			local r = LifeSystem.RootOf(p)
			if r then
				local rel = flat(r.Position - root.Position)
				local fwd = rel:Dot(dir)
				local side = (rel - dir * fwd).Magnitude
				if side <= C.Width / 2 + 0.8 and fwd > -3 and fwd < 5 and math.abs(r.Position.Y - root.Position.Y) < 9 then
					e.ChargeHit[p] = true
					if LifeSystem.Damage(p, C.Damage, root.Position) then
						local sideDir = rel - dir * fwd
						sideDir = if sideDir.Magnitude > 0.1 then sideDir.Unit else Vector3.new(-dir.Z, 0, dir.X)
						LifeSystem.Knock(p, (dir * 0.6 + sideDir * 0.8).Unit * C.Knock + Vector3.new(0, C.Knock * 0.4, 0))
					end
				end
			end
		end
	end
	local blocked = now - e.ProgressAt > 0.35
	if (root.Position - e.ProgressPos).Magnitude > 0.8 then
		e.ProgressPos = root.Position
		e.ProgressAt = now
	end
	if now >= e.ChargeUntil or along >= C.Length - 1.5 or blocked then
		chargeEnd(e, now)
	end
end

local function thinkJuggernaut(e: Enemy, now: number)
	local S, C = JT(e).Slam, JT(e).Charge
	if e.State == "SlamWindUp" then
		if now >= e.StateUntil then
			slamPop(e, now)
		end
		return
	elseif e.State == "ChargeWindUp" then
		if now >= e.StateUntil then
			e.State = "Charging"
			local from, dir = e.ChargeFrom :: Vector3, e.ChargeDir :: Vector3
			e.Humanoid.WalkSpeed = C.Speed
			e.Humanoid:MoveTo(from + dir * (C.Length + 4))
			e.ChargeUntil = now + C.Length / C.Speed + 0.4
			e.ChargeHit = {}
			e.ProgressPos = e.Root.Position
			e.ProgressAt = now
			e.Model:SetAttribute("RunAt", workspace:GetServerTimeNow())
			fire(nil, "Charge", e.Model)
		end
		return
	elseif e.State == "Charging" then
		return -- every frame in Step
	elseif e.State == "FireLead" then
		if now >= e.StateUntil then
			e.State = "Firing"
			e.StateUntil = now + JT(e).Fire.Duration
			e.NextTick = now
		end
		return
	elseif e.State == "Firing" then
		fireTick(e, now)
		if now >= e.StateUntil then
			local F = JT(e).Fire
			e.State = "Recover"
			e.StateUntil = now + F.Recover
			e.NextFire = now + F.Cooldown * cooldownMul(e)
		end
		return
	elseif e.State == "Recover" or e.State == "Stunned" then
		if now < e.StateUntil then
			return
		end
		e.State = "Chase"
		e.Model:SetAttribute("Act", "")
	end
	if not e.Target or not LifeSystem.IsActive(e.Target :: Player) or now >= e.RetargetAt then
		e.Target = pickTarget(e)
		e.RetargetAt = now + 2
	end
	local target = e.Target
	if not target then
		stop(e)
		return
	end
	local troot = LifeSystem.RootOf(target)
	if not troot then
		return
	end
	local root = e.Root
	local d = flat(troot.Position - root.Position).Magnitude
	if d <= S.Trigger and now >= e.NextSlam then
		e.State = "SlamWindUp"
		e.StateUntil = now + S.WindUp
		stop(e)
		face(e, troot.Position)
		local off = e.Model:GetAttribute("SlamOffset")
		local center = if typeof(off) == "Vector3" then groundAt(root.CFrame:PointToWorldSpace(off * e.Model:GetScale())) else groundAt(root.Position)
		e.SlamCenter = center
		arms(e, "both", -2.9, S.WindUp * 0.85)
		e.Model:SetAttribute("SlamCenter", center)
		setAct(e, "Slam", { ActW = S.WindUp, ActR = S.Recover })
		fire(nil, "Telegraph", { Shape = "Circle", Center = center, Radius = S.Radius, Duration = S.WindUp, Color = "red", Soft = typeof(off) == "Vector3" })
		return
	end
	local F = JT(e).Fire
	local canCharge = d >= C.MinDist and d <= C.MaxDist and now >= e.NextCharge
	local canFire = d >= F.MinDist and d <= F.MaxDist and now >= e.NextFire
	if canCharge and canFire then
		if e.LastRanged == "Charge" then
			canCharge = false
		else
			canFire = false
		end
	end
	if (canCharge or canFire) and not clearLine(root.Position, troot.Position) then
		canCharge, canFire = false, false
	end
	if canFire then
		local center = groundAt(troot.Position)
		e.State = "FireLead"
		e.StateUntil = now + F.Lead
		e.FireCenter = center
		e.LastRanged = "Fire"
		stop(e)
		face(e, center)
		e.Model:SetAttribute("FireCenter", center)
		setAct(e, "Fire", { ActW = F.Lead, ActF = F.Duration, ActR = F.Recover })
		fire(nil, "Telegraph", { Shape = "Circle", Center = center, Radius = F.Radius, Duration = F.Lead, Color = "red", Soft = true })
		fire(nil, "FireUp", e.Model, center, F.Radius, F.Lead, F.Duration)
		return
	end
	if canCharge then
		local dir = flat(troot.Position - root.Position).Unit
		local from = groundAt(root.Position)
		e.State = "ChargeWindUp"
		e.StateUntil = now + C.WindUp
		e.ChargeFrom = from
		e.ChargeDir = dir
		e.LastRanged = "Charge"
		stop(e)
		face(e, root.Position + dir)
		setAct(e, "Charge", { ActW = C.WindUp, ActR = C.Recover, RunAt = 0, RunDur = C.Length / C.Speed, EndAt = 0 })
		lean(e, -0.5, C.WindUp * 0.8)
		arms(e, "both", 0.6, C.WindUp * 0.8)
		fire(nil, "Telegraph", { Shape = "Line", From = from, Dir = dir, Length = C.Length, Width = C.Width, Duration = C.WindUp, Color = "red", Soft = e.Model:GetAttribute("Rig") == "Juggernaut" })
		fire(nil, "ChargeUp", e.Model)
		return
	end
	moveToward(e, groundAt(troot.Position), now)
end

local function enrage(e: Enemy)
	e.Enraged = true
	e.WalkSpeed = JT(e).EnragedSpeed
	if e.State ~= "Charging" then
		e.Humanoid.WalkSpeed = JT(e).EnragedSpeed
	end
	e.Model:SetAttribute("Enraged", true)
	local core = e.Model:FindFirstChild("Core")
	if core and core:IsA("BasePart") then
		core.Color = Color3.fromRGB(255, 40, 30)
	end
	for _, d in e.Model:GetDescendants() do
		if d:IsA("BasePart") and string.find(d.Name, "Glow", 1, true) then
			d.Color = Color3.fromRGB(255, 40, 30) -- the shoulder lights go all red
		end
	end
	fire(nil, "Enrage", e.Model)
end

-- ===== life and death =====
local function remove(e: Enemy)
	byModel[e.Model] = nil
	local i = table.find(enemies, e)
	if i then
		table.remove(enemies, i)
	end
end

local function ko(e: Enemy)
	if e.Dead then
		return
	end
	dropToken(e)
	for _, set in shootTokens do
		set[e] = nil
	end
	e.Dead = true
	e.State = "Dead"
	e.Model:SetAttribute("Dead", true)
	e.Model:SetAttribute("Health", 0)
	for _, t in e.Tracks do
		t:Stop()
	end
	local pos = e.Root.Position
	local rigKind = e.Model:GetAttribute("Rig")
	if rigKind == "Police" then
		e.Root.Anchored = true
		e.Model:SetAttribute("AimAt", 0)
		e.Model:SetAttribute("Act", "Death")
		e.Model:SetAttribute("ActAt", workspace:GetServerTimeNow())
	elseif rigKind == "Juggernaut" then
		e.Root.Anchored = true
		setAct(e, "Death")
	end
	e.Humanoid.Health = 0
	fire(nil, "KO", e.Model, e.HitDir) -- (A, 2026-12-07) + the hit's direction, for the clients' police ragdoll
	if e.LootMoney > 0 then
		local dropper = lootDropper
		if dropper then
			dropper(groundAt(pos), e.LootMoney, e.LootItems)
		end
		e.LootMoney = 0
		e.LootItems = {}
		if e.Sack then
			e.Sack:Destroy()
			e.Sack = nil
		end
	end
	if e.Kind == "Guard" then
		for p in e.Damagers do
			if p.Parent then
				LoopState.AddCurrency(p, G.KoTokens, 0)
				fire(p, "Reward", G.KoTokens, 0)
			end
		end
	else
		local shower = gemShower
		if shower then
			shower(groundAt(pos), JT(e).Gems)
		end
	end
	for _, cb in koListeners do
		task.spawn(cb, e)
	end
	local model = e.Model
	-- the juggernaut's Death clip hits the floor at 2.75 s
	task.delay(if rigKind == "Juggernaut" then 4.6 else 3, function()
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				TweenService:Create(d, TweenInfo.new(0.8), { Transparency = 1 }):Play()
			end
		end
		task.wait(0.9)
		remove(e)
		model:Destroy()
	end)
end

function EnemySystem.Damage(e: Enemy, amount: number, player: Player?): boolean
	if e.Dead or amount <= 0 then
		return false
	end
	-- (Agent A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades; user: "damage multiplier che arriva fino al doppio")
	-- the General upgrade DAMAGE BOOST: a player's hits deal x DamageMult (player attribute, x1 .. x2)
	if player then
		local mult = player:GetAttribute("DamageMult")
		if typeof(mult) == "number" and mult > 0 then
			amount *= mult
		end
		-- (B, 2026-12-17, record B-2026-12-17-classes-stronger) the class's Damage perk (ENFORCER +50%) on top; the
		-- DamageMult attribute (a published upgrade value) is never written
		local classDamage = require(script.Parent.TalentSystem).ClassPerk(player, "Damage")
		if classDamage > 0 then
			amount *= 1 + math.min(classDamage, 1)
		end
	end
	if e.State == "Stunned" then
		amount *= JT(e).Stun.DamageMul
	end
	e.Health = math.max(0, e.Health - amount)
	e.Model:SetAttribute("Health", e.Health)
	if e.Health > 0 then
		e.Humanoid.Health = e.Health
	end
	if player then
		e.Damagers[player] = true
		-- (A, 2026-12-07, record A-2026-12-07-fix-list) where the hit came from: the KO pushes the ragdoll that way
		local character = player.Character
		local from = character and character:FindFirstChild("HumanoidRootPart")
		if from and from:IsA("BasePart") then
			local d = e.Root.Position - from.Position
			d = Vector3.new(d.X, 0, d.Z)
			if d.Magnitude > 0.05 then
				e.HitDir = d.Unit
			end
		end
		if e.Kind == "Guard" and (not e.Target or not LifeSystem.IsActive(e.Target :: Player)) and LifeSystem.IsActive(player) then
			e.Target = player -- whoever hits a free guard gets its attention
		end
	end
	fire(nil, "EnemyHit", e.Model, amount)
	if e.Kind == "Juggernaut" and not e.Enraged and e.Health <= e.MaxHealth * JT(e).EnrageAt then
		enrage(e)
	end
	if e.Health <= 0 then
		ko(e)
	end
	return true
end

-- the enemy a hit part belongs to (any part of its model)
function EnemySystem.FromPart(part: Instance?): Enemy?
	local inst = part
	while inst and inst ~= workspace do
		if inst:IsA("Model") then
			local e = byModel[inst]
			if e then
				return if e.Dead then nil else e
			end
		end
		inst = inst.Parent
	end
	return nil
end

-- melee: the nearest living enemy within `range` (+ its size) and `arc` degrees of `dir` from `from`; returns it and the
-- point where the hit shows
function EnemySystem.MeleeTarget(from: Vector3, dir: Vector3, range: number, arc: number): (Enemy?, Vector3?)
	local best, bestD, bestPoint = nil, math.huge, nil
	local fdir = flat(dir)
	if fdir.Magnitude < 0.05 then
		return nil, nil
	end
	fdir = fdir.Unit
	local cosArc = math.cos(math.rad(arc))
	for _, e in enemies do
		if not e.Dead then
			local scale = e.Model:GetScale()
			local center = e.Root.Position
			local rel = flat(center - from)
			local d = rel.Magnitude
			local height = math.abs(center.Y - from.Y)
			if d - e.Radius <= range and height <= 4 * scale and (d < e.Radius + 0.5 or rel.Unit:Dot(fdir) >= cosArc) and d < bestD then
				best, bestD = e, d
				local toward = if d > 0.1 then rel.Unit else fdir
				bestPoint = center - toward * math.min(e.Radius, d) + Vector3.new(0, math.clamp(from.Y - center.Y, -1.5 * scale, 1.5 * scale), 0)
			end
		end
	end
	return best, bestPoint
end

local function makeEnemy(kind: string, model: Model, health: number, door: Door, spawnAt: Vector3?): Enemy?
	local hum = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not hum or not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil
	end
	local scale = model:GetScale()
	hum.MaxHealth = health
	hum.Health = health
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.BreakJointsOnDeath = model:GetAttribute("Rig") == nil -- the police and the juggernaut play their own death animation
	hum.RequiresNeck = false
	local walk = if kind == "Guard" then G.WalkSpeed else J.WalkSpeed
	hum.WalkSpeed = walk
	hum:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	model:SetAttribute("WH_Enemy", kind)
	model:SetAttribute("Health", health)
	model:SetAttribute("MaxHealth", health)
	local up = Vector3.new(0, 3 * scale, 0)
	local at = spawnAt or door.Inside
	model:PivotTo(CFrame.lookAt(at + up, at + up + door.Look))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = ENEMY_GROUP
		end
	end
	model.Parent = folder
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d:CanSetNetworkOwnership() then
			d:SetNetworkOwner(nil)
		end
	end
	local now = os.clock()
	local path = PathfindingService:CreatePath({
		AgentRadius = if kind == "Guard" then 2 else 4.2,
		AgentHeight = if kind == "Guard" then 5.5 else 13,
		AgentCanJump = kind == "Guard",
		WaypointSpacing = 5,
	})
	local e: Enemy = {
		Kind = kind, Model = model, Humanoid = hum, Root = root, Health = health, MaxHealth = health,
		Radius = 1.4, -- melee reach margin around the body (the juggernaut's is set below)
		State = "Chase", StateUntil = 0, Target = nil, RetargetAt = 0, NextThink = now + rng:NextNumber(0, 0.1),
		NextAttack = now + 0.8, NextSlam = now + 2, NextCharge = now + 4, Engaged = false, Dead = false, Enraged = false,
		Damagers = {}, LootMoney = 0, LootItems = {}, Sack = nil, Path = path, Waypoints = nil, WpIndex = 2, PathAt = 0,
		PathGoal = root.Position, Computing = false, ProgressPos = root.Position, ProgressAt = now, Tracks = {},
		Shoulders = {}, ShoulderRest = {}, Waist = nil, WaistRest = nil, SlamCenter = nil, ChargeFrom = nil, ChargeDir = nil,
		ChargeUntil = 0, ChargeHit = {}, WalkSpeed = walk, NextFire = now + 6, FireCenter = nil, NextTick = 0, LastRanged = "Fire",
		Ring = rng:NextNumber(0, math.pi * 2), RingRadius = rng:NextNumber(8, 11),
		Role = "Grabber", BurstEnd = 0, NextShot = 0, ShootRing = rng:NextNumber(0, math.pi * 2),
		ShootRingRadius = rng:NextNumber(G.ShooterRing[1], G.ShooterRing[2]),
		Enter = nil, HoldUntil = 0,
	}
	if kind == "Juggernaut" then
		local br = model:GetAttribute("BodyRadius") -- model units (the police juggernaut: 1.15, ~4.6 studs with its shield)
		e.Radius = if typeof(br) == "number" then br * scale else 2.2 * scale / 1.2 -- placeholder: about 4.4 studs at 2.4
	end
	setupAnim(e)
	table.insert(enemies, e)
	byModel[model] = e
	fire(nil, "Spawn", model, kind)
	return e
end

-- ===== entrances (A, 2026-11-17: record A-2026-11-17-events-balance-cutscenes) =====
-- User: "la scena taglia alla porta da dove dovrebbero entrare, che viene sfondata dai poliziotti ... il juggernaut
-- sfonda la porta, fa un ruggito e inizia a correre". With an Entry the enemies of an event all use ONE door: they
-- appear in the guard room behind it (out of sight), the door bursts at Entry.BreachAt and they come through it; they
-- do nothing to the players before Entry.HoldUntil (the cutscene's end). The numbers are EventConfig.Cutscene.
local function enterGuard(e: Enemy, door: Door, i: number, holdUntil: number)
	e.State = "Entering"
	e.HoldUntil = holdUntil
	-- a fan of spots 14-22 studs inside: they do not pile up in the doorway and the first ones run for the whole cutscene
	local depth = 14 + ((i - 1) % 3) * 4
	local across = (((i - 1) * 2) % 5 - 2) * 2.6
	local goal = door.Base + door.Look * depth + door.Side * across
	e.Enter = { Goal = goal, Base = door.Base, Look = door.Look, Until = os.clock() + 4 }
	e.Humanoid:MoveTo(goal)
end

local function thinkEnter(e: Enemy, now: number)
	local en = e.Enter
	local pos = e.Root.Position
	if en and now < en.Until and flat(en.Goal - pos).Magnitude > 2.5 then
		-- still on its way; once the cutscene is over a guard that is through the doorway goes for the players at once
		if now < e.HoldUntil or (pos - en.Base):Dot(en.Look) < 4 then
			e.Humanoid:MoveTo(en.Goal)
			return
		end
	elseif now < e.HoldUntil then
		stop(e) -- on its spot: waits for the cutscene to end
		return
	end
	e.State = "Chase"
	e.Enter = nil
	e.ProgressPos = pos
	e.ProgressAt = now
	e.NextAttack = now + 0.6
end

-- the juggernaut's entrance, on the cutscene's clock: it runs through the door, roars, sprints, then the fight starts
local function enterJuggernaut(e: Enemy, door: Door, entry: Entry)
	local K = CUT.Juggernaut
	e.State = "Entering"
	e.HoldUntil = entry.HoldUntil
	local t0 = entry.BreachAt - K.Breach -- os.clock() of the cutscene's first frame
	local function at(t: number): boolean -- waits for cutscene time t; false when the boss is gone meanwhile
		local w = t0 + t - os.clock()
		if w > 0 then
			task.wait(w)
		end
		return not e.Dead and e.Model.Parent ~= nil and e.State == "Entering"
	end
	task.spawn(function()
		-- 1. it runs at the door so that its shield meets it at Breach, and on to its roaring spot
		if not at(K.Breach - math.max(0, CUT.Door.BossBack - e.Radius) / K.RunSpeed) then
			return
		end
		e.Humanoid.WalkSpeed = K.RunSpeed
		e.Humanoid:MoveTo(door.Base + door.Look * K.RoarStop)
		-- 2. the roar (JuggernautRig plays the Roar clip from the Act attribute)
		if not at(K.Roar) then
			return
		end
		stop(e)
		face(e, e.Root.Position + door.Look * 10)
		-- ActAt a little ahead (Lead = how far behind a client is): the clients have the cue before the clip starts, see
		-- it from its first frame as the boss stops, and time the scream on it
		setAct(e, "Roar", { ActDur = K.RoarTime, ActAt = workspace:GetServerTimeNow() + CUT.Lead })
		-- 3. it starts running down the room
		if not at(K.Sprint) then
			return
		end
		e.Model:SetAttribute("Act", "")
		e.Humanoid.WalkSpeed = K.SprintSpeed
		e.Humanoid:MoveTo(e.Root.Position + door.Look * 70)
		-- 4. the cutscene is over (on every client: Grace): the fight starts
		if not at(K.Length + CUT.Grace) then
			return
		end
		local now = os.clock()
		e.Humanoid.WalkSpeed = e.WalkSpeed
		e.State = "Chase"
		e.ProgressPos = e.Root.Position
		e.ProgressAt = now
		e.NextSlam = now + 1.5
		e.NextCharge = now + 3
		e.NextFire = now + 5
	end)
end

-- one of the doors, for an event's Entry
function EnemySystem.PickDoor(): number
	return rng:NextInteger(1, math.max(1, #doors))
end

-- the door bursts at server time `at`: the clients draw it from the part's attributes; from then on shots pass through
-- the doorway (players still cannot walk in: the part keeps its collision for them). Returns the door's position.
function EnemySystem.BreachDoor(index: number, kind: string, at: number): Vector3?
	local d = doors[index]
	local part = d and d.Part
	if not part then
		return nil
	end
	part:SetAttribute("BreachKind", kind)
	part:SetAttribute("BreachAt", at)
	task.delay(math.max(0, at - workspace:GetServerTimeNow()), function()
		if part:GetAttribute("BreachAt") == at then
			part.CanQuery = false
		end
	end)
	return part.Position
end

-- the event is over: every broken door is whole again
function EnemySystem.RestoreDoors()
	for _, d in doors do
		local part = d.Part
		if part and part:GetAttribute("BreachAt") ~= nil then
			part:SetAttribute("BreachAt", nil)
			part.CanQuery = true
		end
	end
end

-- ===== spawning =====
function EnemySystem.SpawnGuards(count: number, health: number, tier: { [string]: any }?, entry: Entry?)
	spawnGen += 1
	local gen = spawnGen
	pending += count
	task.spawn(function()
		if entry then
			-- the first guard starts its run so that it is in the doorway just as the door bursts
			local lead = entry.BreachAt - CUT.Door.Back / G.WalkSpeed + 0.1 - os.clock()
			if lead > 0 then
				task.wait(lead)
			end
		end
		for i = 1, count do
			if gen ~= spawnGen then
				break
			end
			-- with an Entry every guard uses its door; without one they alternate between the doors, as before
			local door = if entry then doors[entry.Door] else doors[(i - 1) % math.max(1, #doors) + 1]
			if door then
				local through = entry ~= nil and door.Part ~= nil
				local ok, model = pcall(buildGuard)
				pending -= 1
				if ok and model then
					local at = if through then door.Base - door.Look * CUT.Door.Back + door.Side * (((i - 1) % 3) - 1) * 3 else nil
					local e = makeEnemy("Guard", model, health, door, at)
					if e then
						e.Tier = tier
						-- (A, 2026-12-07, fix list 2) a tier WalkSpeed (EventSystem: the crew's weapons) over G.WalkSpeed
						if tier and type(tier.WalkSpeed) == "number" then
							e.WalkSpeed = tier.WalkSpeed
							e.Humanoid.WalkSpeed = tier.WalkSpeed
						end
						model:SetAttribute("ShotInterval", if tier and tier.ShotInterval then tier.ShotInterval else G.ShotInterval)
						e.Role = if i % G.GrabberEvery == 0 then "Grabber" else "Shooter"
						model:SetAttribute("Role", e.Role)
						if through and entry then
							enterGuard(e, door, i, entry.HoldUntil)
						end
					end
				end
			else
				pending -= 1
			end
			task.wait(G.SpawnGap)
		end
	end)
end

function EnemySystem.SpawnJuggernaut(health: number, tier: { [string]: any }?, level: number?, entry: Entry?)
	pending += 1
	local gen = spawnGen
	task.spawn(function()
		local door = if entry then doors[entry.Door] else doors[rng:NextInteger(1, math.max(1, #doors))]
		local ok, model = pcall(buildJuggernaut)
		pending -= 1
		if gen ~= spawnGen then
			if ok and model then
				model:Destroy()
			end
			return
		end
		if ok and model and door then
			local jt = resolveJ(tier)
			local ms = model:GetAttribute("ModelScale")
			local scale = if typeof(ms) == "number" then ms else J.Scale
			model:ScaleTo(scale)
			local hip = model:GetAttribute("HipHeight")
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum and typeof(hip) == "number" then
				hum.HipHeight = hip * scale
			end
			-- the level and the telegraph sizes, before the clients see the model (JuggernautRig fits its telegraphs to them)
			model:SetAttribute("Level", level or 1)
			model:SetAttribute("SlamRadius", jt.Slam.Radius)
			model:SetAttribute("ChargeLength", jt.Charge.Length)
			model:SetAttribute("ChargeWidth", jt.Charge.Width)
			model:SetAttribute("FireRadius", jt.Fire.Radius)
			local through = entry ~= nil and door.Part ~= nil
			local e = makeEnemy("Juggernaut", model, health, door, if through then door.Base - door.Look * CUT.Door.BossBack else nil)
			if e then
				e.JT = jt
				e.WalkSpeed = jt.WalkSpeed
				e.Humanoid.WalkSpeed = jt.WalkSpeed
				if through and entry then
					enterJuggernaut(e, door, entry)
				end
			end
		end
	end)
end

-- living enemies of a kind, plus those still coming through the doors
function EnemySystem.Remaining(kind: string): number
	local n = pending
	for _, e in enemies do
		if not e.Dead and e.Kind == kind then
			n += 1
		end
	end
	return n
end

function EnemySystem.Living(kind: string): { Enemy }
	local list = {}
	for _, e in enemies do
		if not e.Dead and e.Kind == kind then
			table.insert(list, e)
		end
	end
	return list
end

-- removes every enemy (game over / the vault is burned): their loot goes back to the vault
function EnemySystem.DespawnAll()
	spawnGen += 1
	pending = 0
	EnemySystem.RestoreDoors()
	table.clear(tokens)
	table.clear(shootTokens)
	for _, e in table.clone(enemies) do
		if e.LootMoney > 0 and lootReturner then
			(lootReturner :: any)(e.LootMoney, e.LootItems)
		end
		e.Dead = true
		remove(e)
		e.Model:Destroy()
	end
end

function EnemySystem.OnKO(listener: (Enemy) -> ())
	table.insert(koListeners, listener)
end

-- callbacks from EventSystem (no require loop): drop loot on the floor, put loot back in the vault, shower gems
function EnemySystem.SetHandlers(dropLoot: (Vector3, number, { [string]: number }) -> (), returnLoot: (number, { [string]: number }) -> (), showerGems: (Vector3) -> ())
	lootDropper = dropLoot
	lootReturner = returnLoot
	gemShower = showerGems
end

function EnemySystem.Init(r: RemoteEvent)
	remote = r
	local f = Instance.new("Folder")
	f.Name = "WH_Enemies"
	f.Parent = workspace
	folder = f
	-- the GUARD ACCESS doors of the map's raid area: enemies appear a few studs inside, facing the room
	local casino = workspace:FindFirstChild("Casino")
	local raid = casino and casino:FindFirstChild("Map") and casino.Map:FindFirstChild("RaidArea")
	-- enemies walk through the door colliders (they come in from the guard rooms behind them); players never do
	pcall(function()
		PhysicsService:RegisterCollisionGroup(ENEMY_GROUP)
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(DOOR_GROUP)
	end)
	PhysicsService:CollisionGroupSetCollidable(ENEMY_GROUP, DOOR_GROUP, false)
	if raid then
		for _, d in raid:GetChildren() do
			if d:IsA("BasePart") and d.Name == "GuardDoor" then
				local inward = Vector3.new(-math.sign(d.Position.X), 0, 0)
				local floorY = d.Position.Y - d.Size.Y / 2
				local base = Vector3.new(d.Position.X, floorY, d.Position.Z)
				d.CollisionGroup = DOOR_GROUP
				table.insert(doors, { Inside = base + inward * 8, Look = inward, Base = base, Side = Vector3.new(0, 0, 1), Part = d })
			end
		end
	end
	if #doors == 0 then
		table.insert(doors, { Inside = Vector3.new(0, 0.5, 70), Look = Vector3.new(0, 0, -1), Base = Vector3.new(0, 0.5, 78), Side = Vector3.new(1, 0, 0), Part = nil })
	end
end

local filterAt = 0
function EnemySystem.Step(_dt: number)
	local now = os.clock()
	if now >= filterAt then
		filterAt = now + 1
		refreshRayFilter()
	end
	for _, e in enemies do
		if not e.Dead then
			if e.State == "Charging" then
				stepCharge(e, now)
			end
			if now >= e.NextThink then
				e.NextThink = now + 0.1
				if not e.Root.Parent or e.Humanoid.Health <= 0 then
					ko(e)
				elseif e.State == "Entering" then
					if e.Kind == "Guard" then
						thinkEnter(e, now) -- (the juggernaut's entrance runs on its own timeline)
					end
				elseif e.Kind == "Guard" then
					thinkGuard(e, now)
				else
					thinkJuggernaut(e, now)
				end
				stepAnim(e)
			end
		end
	end
end

return EnemySystem
