--!strict
-- PoliceRig (Agent B, 2026-11-16, record B-2026-11-16-world-events): plays the guards' animations from the user's
-- PoliceNPC package (data: Shared.Events.PoliceAnimData; models: Assets.Events.PoliceMale / PoliceFemale) by writing each
-- joint's Motor6D.Transform every frame on the client. No Animation assets: nothing to publish, works on live servers.
--   * Locomotion from the root's ground speed, like the package's PoliceAnimator: Idle under 0.5, Walk (x speed/5,
--     0.6..1.8) under 11, Run (x speed/13, 0.8..1.6) above; 0.2 s cross-fades.
--   * Actions from the model's attributes (set by the server, EnemySystem): Act = "Shoot" (raise, aim, first shot at the
--     Fire marker 0.56 s, then ShootLoop from AimReady 0.86 s) or "Death" (fall, hold at End 1.45 s); ActAt = the server
--     time it began, so late joiners see the same moment. Fired() puts the loop back on its Fire marker at every shot.
--   * Keys interpolate per number (Euler degrees and studs) with the key's easing: L linear, C cubic in-out, K hold.

local PoliceAnimData = require(script.Parent:WaitForChild("PoliceAnimData"))

local PARTS: { string } = PoliceAnimData.Parts
local NP = #PARTS
local MARKERS = PoliceAnimData.Markers
local FADE = 0.2

export type Clip = { Length: number, Loop: boolean, Keys: { { T: number, E: string, P: { number } } } }
export type Rig = {
	Model: Model, Root: BasePart?, Clips: { [string]: Clip }, Motors: { Motor6D? },
	Loco: string, LocoT: number, LocoRate: number, Prev: string?, PrevT: number, PrevRate: number, PrevW: number,
	Act: string?, ActT: number, ActW: number, FadeAct: string?, FadeT: number, LoopRate: number,
	SeenAct: string, SeenAt: number, A: { number }, B: { number },
}

local PoliceRig = {}

local function ease(e: string, a: number): number
	if e == "L" then
		return a
	elseif e == "K" then
		return 0
	end
	if a < 0.5 then
		return 4 * a * a * a
	end
	return 1 - ((-2 * a + 2) ^ 3) / 2
end

-- the clip's pose at time t (all parts, 6 numbers each) into out
local function sample(clip: Clip, t: number, out: { number })
	local keys = clip.Keys
	local n = #keys
	if clip.Loop then
		t = t % clip.Length
	else
		t = math.clamp(t, 0, clip.Length)
	end
	local i = n
	for k = 2, n do
		if keys[k].T > t then
			i = k - 1
			break
		end
	end
	local a = keys[i]
	local b = keys[i + 1]
	local nextT
	if b then
		nextT = b.T
	elseif clip.Loop then
		b = keys[1]
		nextT = clip.Length
	else
		b = a
		nextT = a.T
	end
	local alpha = if nextT > a.T then ease(a.E, math.clamp((t - a.T) / (nextT - a.T), 0, 1)) else 0
	local pa, pb = a.P, b.P
	for j = 1, NP * 6 do
		out[j] = pa[j] + (pb[j] - pa[j]) * alpha
	end
end

local function mix(a: { number }, b: { number }, w: number)
	if w <= 0 then
		return
	end
	for j = 1, NP * 6 do
		a[j] += (b[j] - a[j]) * w
	end
end

function PoliceRig.new(model: Model, loopRate: number?): Rig
	local variant = model:GetAttribute("Variant")
	local V = PoliceAnimData.Variants[if typeof(variant) == "string" then variant else "Male"] or PoliceAnimData.Variants.Male
	local motors: { Motor6D? } = {}
	for i, name in PARTS do
		local part = model:FindFirstChild(name)
		local m: Motor6D? = nil
		if part then
			for _, c in part:GetChildren() do
				if c:IsA("Motor6D") then
					m = c
					break
				end
			end
		end
		motors[i] = m
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	return {
		Model = model, Root = if root and root:IsA("BasePart") then root else nil, Clips = V.Anims, Motors = motors,
		Loco = "Idle", LocoT = math.random() * 6, LocoRate = 1, Prev = nil, PrevT = 0, PrevRate = 1, PrevW = 0,
		Act = nil, ActT = 0, ActW = 0, FadeAct = nil, FadeT = 0, LoopRate = loopRate or 1,
		SeenAct = "", SeenAt = -1, A = table.create(NP * 6, 0), B = table.create(NP * 6, 0),
	}
end

-- a shot from the server: the loop goes back to its Fire marker so the recoil matches the shot
function PoliceRig.Fired(rig: Rig)
	if rig.Act == "Shoot" or rig.Act == "ShootLoop" then
		rig.Act = "ShootLoop"
		rig.ActT = MARKERS.ShootLoop.Fire
	end
end

function PoliceRig.Step(rig: Rig, dt: number)
	local model = rig.Model
	-- actions (server attributes)
	local act = model:GetAttribute("Act")
	local at = model:GetAttribute("ActAt")
	act = if typeof(act) == "string" then act else ""
	at = if typeof(at) == "number" then at else 0
	if act ~= rig.SeenAct or at ~= rig.SeenAt then
		rig.SeenAct, rig.SeenAt = act :: string, at :: number
		local since = math.max(0, workspace:GetServerTimeNow() - (at :: number))
		if rig.Act then
			rig.FadeAct, rig.FadeT = rig.Act, rig.ActT
		end
		if act == "Shoot" then
			if since >= MARKERS.Shoot.AimReady then
				rig.Act = "ShootLoop"
				rig.ActT = MARKERS.ShootLoop.Fire
			else
				rig.Act = "Shoot"
				rig.ActT = since
			end
		elseif act == "Death" then
			rig.Act = "Death"
			rig.ActT = since
		else
			rig.Act = nil
		end
	end
	-- locomotion from the root's ground speed
	local speed = 0
	local root = rig.Root
	if root then
		local v = root.AssemblyLinearVelocity
		speed = Vector3.new(v.X, 0, v.Z).Magnitude
	end
	local want, rate
	if speed < 0.5 then
		want, rate = "Idle", 1
	elseif speed < 11 then
		want, rate = "Walk", math.clamp(speed / 5, 0.6, 1.8)
	else
		want, rate = "Run", math.clamp(speed / 13, 0.8, 1.6)
	end
	if want ~= rig.Loco then
		rig.Prev, rig.PrevT, rig.PrevRate, rig.PrevW = rig.Loco, rig.LocoT, rig.LocoRate, 1
		rig.Loco = want
		rig.LocoT = 0
	end
	rig.LocoRate = rate
	rig.LocoT += dt * rate
	if rig.Prev then
		rig.PrevT += dt * rig.PrevRate
		rig.PrevW -= dt / FADE
		if rig.PrevW <= 0 then
			rig.Prev = nil
		end
	end
	-- the action's clock
	local a = rig.Act
	if a then
		rig.ActW = math.min(1, rig.ActW + dt / 0.12)
		if a == "ShootLoop" then
			rig.ActT += dt * rig.LoopRate
		else
			rig.ActT += dt
		end
		if a == "Shoot" and rig.ActT >= MARKERS.Shoot.AimReady then
			rig.Act = "ShootLoop"
			rig.ActT = MARKERS.ShootLoop.Fire + (rig.ActT - MARKERS.Shoot.AimReady) * rig.LoopRate
		elseif a == "Death" then
			rig.ActT = math.min(rig.ActT, MARKERS.Death.End)
		end
	else
		rig.ActW = math.max(0, rig.ActW - dt / FADE)
		if rig.ActW <= 0 then
			rig.FadeAct = nil
		end
	end
	-- sample and blend: locomotion, the fading previous gait, then the action on top
	local A, B = rig.A, rig.B
	local clips = rig.Clips
	sample(clips[rig.Loco], rig.LocoT, A)
	if rig.Prev then
		sample(clips[rig.Prev], rig.PrevT, B)
		mix(A, B, rig.PrevW)
	end
	local shown = rig.Act or rig.FadeAct
	if shown and rig.ActW > 0 then
		sample(clips[shown], if rig.Act then rig.ActT else rig.FadeT, B)
		mix(A, B, rig.ActW)
	end
	local rad = math.rad
	for i, m in rig.Motors do
		if m then
			local o = (i - 1) * 6
			m.Transform = CFrame.new(A[o + 4], A[o + 5], A[o + 6]) * CFrame.Angles(rad(A[o + 1]), rad(A[o + 2]), rad(A[o + 3]))
		end
	end
end

return PoliceRig
