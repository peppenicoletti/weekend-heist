--!strict
-- UpgradeMachineAnimator (Agent B): plays the upgrade machine's baked animations (UpgradeMachineAnim) on this client.
--   Idle       loops
--   LeverPull  once when someone opens the machine (attribute LeverPulls, set by ServerScriptService/UpgradeMachineState)
--   Upgrade    once when a player's upgrade succeeds (attribute Upgrades); it is never interrupted by LeverPull
-- Clip changes crossfade over CROSSFADE seconds. Far away the machine updates less often or pauses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Anim = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UpgradeMachineAnim"))

local CROSSFADE = 0.15
local NEAR, FAR = 120, 300

local casino = workspace:WaitForChild("Casino")

local rig: Anim.Rig? = nil
local model: Model? = nil
local clip, loop, time = "Idle", true, 0
local pose, from, out = Anim.NewPose(), Anim.NewPose(), Anim.NewPose()
local fade, skip, acc = 0, 0, 0

local function play(name: string, isLoop: boolean)
	Anim.CopyPose(out, from)
	fade = CROSSFADE
	clip, loop, time = name, isLoop, 0
end

local conns: { RBXScriptConnection } = {}
local function bind(m: Model)
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	model, rig = m, nil
	local function tryRig()
		if not rig then
			rig = Anim.BuildRig(m)
		end
	end
	tryRig()
	table.insert(conns, m.DescendantAdded:Connect(function()
		task.defer(tryRig)
	end))
	table.insert(conns, m:GetAttributeChangedSignal("LeverPulls"):Connect(function()
		if clip ~= "Upgrade" then
			play("LeverPull", false)
		end
	end))
	table.insert(conns, m:GetAttributeChangedSignal("Upgrades"):Connect(function()
		play("Upgrade", false)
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
	Anim.Apply(r, out)
end

RunService.RenderStepped:Connect(function(dt)
	local r = rig
	if not (r and r.Model.Parent) then
		return
	end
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
	step(d)
end)
