--[[ backup before the v2 evolution (Agent B, 2026-11-13)
--!strict
-- BurnMachineAnimator (Agent B): plays the burn machine's baked animations on every client.
-- State comes from server attributes on each machine Model under Workspace.Casino.BurnMachines:
--   Burning (bool, MachineSystem)            -> loop "BurningLoop", otherwise loop "Idle"
--   BatchesCompleted (number, MachineSystem) -> one-shot "Complete" (batch paid out) or, when that batch
--                                               emptied the machine, one-shot "Jackpot"
-- Clip changes crossfade over CROSSFADE seconds so nothing pops. Far machines update less often (LOD).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Anim = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("BurnMachineAnim"))
local MachineSFX = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MachineSFX"))

local CROSSFADE = 0.15
local NEAR = 120 -- studs: full rate inside, 1/4 rate up to FAR, paused beyond
local FAR = 300

type Player = {
	Rig: Anim.Rig,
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
}

local players: { [Model]: Player } = {}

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
	}
	players[model] = p
	table.insert(p.Conns, model:GetAttributeChangedSignal("Burning"):Connect(function()
		if model:GetAttribute("Burning") == true and p.Sfx then
			p.Sfx.Play("Start") -- cash deposited: lever + coins in
		end
		if p.Loop then
			play(p, baseLoop(model), true)
		end
	end))
	table.insert(p.Conns, model:GetAttributeChangedSignal("BatchesCompleted"):Connect(function()
		-- Burning and BatchesCompleted change in the same server step; read Burning once both have arrived.
		task.delay(0.1, function()
			if players[model] ~= p then
				return
			end
			local clip = if model:GetAttribute("Burning") == true then "Complete" else "Jackpot"
			play(p, clip, false)
			if p.Sfx then
				p.Sfx.Play(clip)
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
			players[model] = nil
		end
	end))
end

local function step(p: Player, dt: number)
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
	Anim.Apply(p.Rig, p.Out)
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
	for _, p in players do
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
		step(p, acc)
	end
end)

]]
return nil
