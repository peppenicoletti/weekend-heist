--!strict
-- UpgradeMachineAnimator (Agent B): the upgrade machine (Workspace.Casino.UpgradeKiosk, B's animated GLB, clips Idle /
-- LeverPull / Upgrade in Shared.UpgradeMachineAnim) on this client.
-- 2026-11-15 (user): the old machine is back in the north-east corner, at the size of A's v4 machine (x1.435), with
-- better animations and VFX. WHEN it celebrates is A's rule (ServerScriptService.UpgradeMachineService): a purchase
-- confirmed by the server and the Upgrade window closed, once per window session, seen by every player; the server
-- fires Remotes.UpgradeMachine "Confirm". A's StarterPlayerScripts.UpgradeMachine still reports this player's window to
-- the server; it animates nothing here (it binds to a model called UpgradeMachine: A's v4, now in ServerStorage/Backups).
--   Idle     loops, with a slow breathing; sparkles and a warm glow round the sign (UpgradeMachineVFX).
--   Hello    when this player walks up (within HELLO_IN studs): a little springy bounce and a sprinkle of sparkles.
--   Upgrade  on "Confirm": the baked clip (lever, hop, spinning reels) with a dip when it lands from the hop (0.9 s) and
--            a springy pop when the reels stop (1.8 s); VFX timed on the clip (UpgradeMachineVFX: sparks, shockwaves,
--            light pillar, flying arrows, coins, confetti) and a small camera shake for this player within SHAKE_RANGE.
-- It is placed every frame within NEAR studs whether in view or not, so turning the camera to it never shows the pose
-- jumping (the "scatto" A fixed on v4); 1/4 rate up to FAR, paused beyond.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Anim = require(Shared:WaitForChild("UpgradeMachineAnim"))
local VFX = require(Shared:WaitForChild("UpgradeMachineVFX"))
local MachineSFX = require(Shared:WaitForChild("MachineSFX"))

local CROSSFADE = 0.15
local NEAR, FAR = 120, 300
local HELLO_IN, HELLO_OUT = 13, 18 -- studs: the hello plays on walking in, and re-arms after walking back out
local HELLO_EVERY = 6 -- s, at most one hello in this time
local SHAKE_RANGE = 25 -- studs
local BREATH_PERIOD, BREATH = 2.4, 0.008

local casino = workspace:WaitForChild("Casino")
local localPlayer = Players.LocalPlayer

local rig: Anim.Rig? = nil
local model: Model? = nil
local baseScale = 1
local clip, loop, time = "Idle", true, 0
local pose, from, out = Anim.NewPose(), Anim.NewPose(), Anim.NewPose()
local fade, skip, acc = 0, 0, 0
local breath = 0
local helloT = -1 -- seconds into the hello bounce (-1 = none)
local helloArmed, helloLast = true, -math.huge
local shook = false -- this Upgrade's camera shake done

local vfx: VFX.Controller? = nil -- effects timed on the clips (UpgradeMachineVFX)
local sfx: MachineSFX.Controller? = nil -- slot-machine sounds timed on the clips (MachineSFX)

-- (A, 2026-11-29 sound pass) the purchaser's UpgradeCount (Player attribute) when the server confirms: the only level the
-- client knows (the Confirm message carries just the userId); drives the UpgradeWin pitch ladder in MachineSFX
local confirmLevel: number? = nil
local function play(name: string, isLoop: boolean)
	Anim.CopyPose(out, from)
	fade = CROSSFADE
	clip, loop, time = name, isLoop, 0
	shook = false
	if not isLoop and vfx then
		vfx.Play(name)
	end
	if not isLoop and sfx then
		sfx.Play(name, if name == "Upgrade" then confirmLevel else nil) -- (A, 2026-11-29 sound pass) win ladder
	end
end

local conns: { RBXScriptConnection } = {}
local function bind(m: Model)
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	model, rig = m, nil
	if vfx then
		vfx.Destroy()
		vfx = nil
	end
	if sfx then
		sfx.Destroy()
		sfx = nil
	end
	local function tryRig()
		if not rig then
			rig = Anim.BuildRig(m)
			if rig then
				baseScale = rig.Scale
			end
		end
		if rig and not vfx then
			vfx = VFX.new(m)
		end
		if rig and not sfx and m.PrimaryPart then
			sfx = MachineSFX.new(m.PrimaryPart, MachineSFX.Timelines.Upgrade)
		end
	end
	tryRig()
	table.insert(conns, m.DescendantAdded:Connect(function()
		task.defer(tryRig)
	end))
end

local function watchKiosk()
	local k = casino:FindFirstChild("UpgradeKiosk")
	if k and k:IsA("Model") and k ~= model then
		bind(k)
	end
end
watchKiosk()
casino.ChildAdded:Connect(function()
	task.defer(watchKiosk)
end)

-- A's server says when: one celebration at a time (it spaces them 2.4 s apart; the clip is 3.2 s)
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("UpgradeMachine")
	if not remote:IsA("RemoteEvent") then
		return
	end
	remote.OnClientEvent:Connect(function(kind: unknown, userId: unknown)
		if kind ~= "Confirm" then
			return
		end
		local buyer = if typeof(userId) == "number" then game:GetService("Players"):GetPlayerByUserId(userId) else nil
		local count = if buyer then buyer:GetAttribute("UpgradeCount") else nil
		confirmLevel = if typeof(count) == "number" then count else nil
		if clip == "Upgrade" and time < 2.6 then
			return
		end
		play("Upgrade", false)
	end)
end)

----------------------------------------------------------------------------------------------------
-- camera shake (this player, near the machine). The offset is taken off again before the camera scripts run.
----------------------------------------------------------------------------------------------------
local shakeAmp, shakeStart, shakeEnd = 0, 0, 0
local shakeOffset: CFrame? = nil
local function shakeNear(at: Vector3, degrees: number, duration: number)
	if localPlayer:GetAttribute("InCutscene") == true or localPlayer:GetAttribute("InMenu") == true then
		return
	end
	-- (Agent A, 2026-11-22) no camera shake with Reduce effects or the OS reduced motion
	if localPlayer:GetAttribute("ReduceEffects") == true or game:GetService("GuiService").ReducedMotionEnabled then
		return
	end
	local character = localPlayer.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if not (hrp and hrp:IsA("BasePart")) then
		return
	end
	local d = (hrp.Position - at).Magnitude
	if d > SHAKE_RANGE then
		return
	end
	local now = os.clock()
	shakeAmp, shakeStart, shakeEnd = degrees * (1 - 0.6 * d / SHAKE_RANGE), now, now + duration
end
RunService:BindToRenderStep("WH_UpgradeShakeUndo", Enum.RenderPriority.Camera.Value - 1, function()
	local offset = shakeOffset
	if offset then
		shakeOffset = nil
		local cam = workspace.CurrentCamera
		if cam.CameraType ~= Enum.CameraType.Scriptable then
			cam.CFrame = cam.CFrame * offset:Inverse()
		end
	end
end)
RunService:BindToRenderStep("WH_UpgradeShake", Enum.RenderPriority.Camera.Value + 1, function()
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

----------------------------------------------------------------------------------------------------
-- size curves (the rig's AnimScale: every part's size and place follow it, from the floor)
----------------------------------------------------------------------------------------------------
local function bump(t: number, centre: number, half: number): number
	local d = math.abs(t - centre) / half
	return if d >= 1 then 0 else 0.5 + 0.5 * math.cos(d * math.pi)
end
-- Upgrade: dips when it lands from the hop, swells and springs back when the reels stop
local function upgradeSize(t: number): number
	local s = 1 - 0.035 * bump(t, 0.95, 0.12)
	if t >= 1.75 then
		local u = t - 1.75
		if u < 0.08 then
			s += 0.08 * (u / 0.08)
		else
			s += 0.08 * math.exp(-(u - 0.08) * 5) * math.cos((u - 0.08) * 14)
		end
	end
	return s
end
-- hello: a springy little bounce
local function helloSize(t: number): number
	return 1 + 0.045 * math.exp(-t * 6) * math.sin(t * 18)
end

local function step(dt: number)
	local r = rig
	if not r then
		return
	end
	local c = Anim.Clips[clip]
	time += dt
	if time >= c.Duration then
		if loop then
			time %= c.Duration
		else
			Anim.Sample(pose, clip, c.Duration)
			Anim.CopyPose(pose, out)
			play("Idle", true)
		end
	end
	Anim.Sample(pose, clip, time)
	if fade > 0 then
		fade = math.max(0, fade - dt)
		local f = 1 - fade / CROSSFADE
		f = f * f * (3 - 2 * f)
		Anim.Blend(from, pose, f, out)
	else
		Anim.CopyPose(pose, out)
	end
	-- size: idle breathing, the Upgrade's dip and pop, the hello bounce
	breath = (breath + dt) % BREATH_PERIOD
	local mult = 1 + BREATH * math.sin(breath / BREATH_PERIOD * math.pi * 2)
	if clip == "Upgrade" then
		mult *= upgradeSize(time)
		if not shook and time >= 1.8 then
			shook = true
			shakeNear(r.Origin.WorldPosition, 0.5, 0.4)
		end
	end
	if helloT >= 0 then
		helloT += dt
		if helloT > 0.75 then
			helloT = -1
		else
			mult *= helloSize(helloT)
		end
	end
	r.Scale = baseScale * mult
	Anim.Apply(r, out)
end

-- hello: when this player walks up to the machine (not during a celebration)
local function checkHello(r: Anim.Rig)
	local character = localPlayer.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if not (hrp and hrp:IsA("BasePart")) then
		return
	end
	local o = r.Origin.WorldPosition
	local d = Vector2.new(hrp.Position.X - o.X, hrp.Position.Z - o.Z).Magnitude
	if helloArmed and d <= HELLO_IN then
		helloArmed = false
		if clip ~= "Upgrade" and os.clock() - helloLast >= HELLO_EVERY then
			helloLast = os.clock()
			helloT = 0
			if vfx then
				vfx.Hello()
			end
		end
	elseif not helloArmed and d >= HELLO_OUT then
		helloArmed = true
	end
end

RunService.RenderStepped:Connect(function(dt)
	local r = rig
	if not (r and r.Model.Parent) then
		return
	end
	checkHello(r)
	acc += dt
	local cam = workspace.CurrentCamera
	local dist = if cam then (r.Origin.WorldPosition - cam.CFrame.Position).Magnitude else 0
	if dist > FAR then
		return
	end
	if dist > NEAR then
		skip += 1
		if skip < 4 then
			return
		end
	end
	skip = 0
	local d = math.min(acc, 0.25)
	acc = 0
	step(d) -- in view or not: no pose jump when the camera turns to it
end)
