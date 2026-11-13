--!strict
-- SlotDecorAnimator (Agent B): plays the decorative 4-colour slot machines' idle clip ("SlotIdle", 13 s: reels spin,
-- lever pulls) on this client. Every Model tagged "SlotDecor4" (CollectionService) is animated with its own random
-- start time so the casino never moves in sync. Only the moving parts are touched each frame; machines farther than
-- FAR studs pause, between NEAR and FAR they update at a lower rate.
-- Performance audit (Agent A, 2026-11-13): a machine outside the camera's view waits like a far one (nobody sees it;
-- it catches up when it comes back into view), and each sample only evaluates the nodes its rig uses.
-- Lighter slots (Agent A, 2026-11-13, user's choice): every frame only within FULL studs; between FULL and NEAR about
-- 30 updates a second (MID_STEP), each machine on its own phase so they take turns.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Anim = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SlotMachine4Anim"))

local CLIP = "SlotIdle"
local NEAR, FAR = 60, 140
local FULL = 20 -- studs: closer than this, every frame
local MID_STEP = 0.03 -- s: between FULL and NEAR, about 30 updates a second (time-based, so slow devices lose nothing)
local TAG = "SlotDecor4"

type Entry = { Rig: Anim.Rig, Time: number, Acc: number, Skip: number, Centre: Vector3, Radius: number }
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
	-- bounding sphere for the view test (the decorations stand still; their reels and levers stay inside it)
	local box, size = model:GetBoundingBox()
	entries[model] = {
		Rig = rig, Time = rng:NextNumber(0, Anim.Clips[CLIP].Duration), Acc = rng:NextNumber(0, MID_STEP), Skip = rng:NextInteger(0, 3),
		Centre = box.Position, Radius = size.Magnitude / 2 + 1,
	}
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
	local camCF = cam.CFrame
	local camPos = camCF.Position
	local look = camCF.LookVector
	-- the view is inside a cone around the look direction whose half angle reaches the screen's corners
	local viewport = cam.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local halfDiagonal = math.atan(math.tan(math.rad(cam.FieldOfView) / 2) * math.sqrt(1 + aspect * aspect))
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
		-- off screen: waits like a far one (its whole bounding sphere is outside the view cone)
		local toCentre = e.Centre - camPos
		local d = toCentre.Magnitude
		if d > e.Radius then
			local limit = halfDiagonal + math.asin(e.Radius / d)
			if limit < math.pi and look:Dot(toCentre) < d * math.cos(limit) then
				continue
			end
		end
		if dist > NEAR then
			e.Skip += 1
			if e.Skip < 3 then
				continue
			end
		elseif dist > FULL and e.Acc < MID_STEP then
			continue -- about 30 updates a second (the random start phase in Acc spreads the machines over the frames)
		end
		e.Skip = 0
		e.Time = (e.Time + math.min(e.Acc, 0.5)) % duration
		e.Acc = 0
		Anim.Sample(pose, CLIP, e.Time, e.Rig) -- only the nodes this rig uses (Apply reads nothing else)
		Anim.Apply(e.Rig, pose)
	end
end)
