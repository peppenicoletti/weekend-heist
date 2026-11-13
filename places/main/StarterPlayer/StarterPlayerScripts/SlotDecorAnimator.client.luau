--!strict
-- SlotDecorAnimator (Agent B): plays the decorative 4-colour slot machines' idle clip ("SlotIdle", 13 s: reels spin,
-- lever pulls) on this client. Every Model tagged "SlotDecor4" (CollectionService) is animated with its own random
-- start time so the casino never moves in sync. Only the moving parts are touched each frame; machines farther than
-- FAR studs pause, between NEAR and FAR they update at a lower rate.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Anim = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SlotMachine4Anim"))

local CLIP = "SlotIdle"
local NEAR, FAR = 60, 140
local TAG = "SlotDecor4"

type Entry = { Rig: Anim.Rig, Time: number, Acc: number, Skip: number }
local entries: { [Model]: Entry } = {}
local pending: { [Model]: boolean } = {}
local pose = Anim.NewPose()
local rng = Random.new()

local function attach(model: Instance)
	if not model:IsA("Model") or entries[model] or pending[model] then
		return
	end
	local rig = Anim.BuildRig(model, true)
	if not rig or #rig.PartList == 0 then
		-- streamed model not complete yet: retry when parts arrive
		pending[model] = true
		local conn: RBXScriptConnection
		conn = model.DescendantAdded:Connect(function()
			task.defer(function()
				if pending[model] and Anim.BuildRig(model, true) then
					pending[model] = nil
					conn:Disconnect()
					attach(model)
				end
			end)
		end)
		return
	end
	entries[model] = { Rig = rig, Time = rng:NextNumber(0, Anim.Clips[CLIP].Duration), Acc = 0, Skip = rng:NextInteger(0, 3) }
end

for _, m in CollectionService:GetTagged(TAG) do
	task.spawn(attach, m)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(attach)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(m)
	if m:IsA("Model") then
		entries[m] = nil
		pending[m] = nil
	end
end)

RunService.RenderStepped:Connect(function(dt)
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	local duration = Anim.Clips[CLIP].Duration
	for model, e in entries do
		e.Acc += dt
		if not model.Parent then
			entries[model] = nil
			continue
		end
		local dist = (e.Rig.Origin.WorldPosition - camPos).Magnitude
		if dist > FAR then
			continue
		end
		if dist > NEAR then
			e.Skip += 1
			if e.Skip < 3 then
				continue
			end
		end
		e.Skip = 0
		e.Time = (e.Time + math.min(e.Acc, 0.5)) % duration
		e.Acc = 0
		Anim.Sample(pose, CLIP, e.Time)
		Anim.Apply(e.Rig, pose)
	end
end)
