--!strict
-- MountainGlints (Agent A, 2026-12-22, record A-2026-12-22-gameplay-feel-build): small golden sparkles on the money mountain
-- above the gold veins and the golden bundles of this match's layout (VaultSystem/MountainLayouts). They sit on the surface
-- as it is now, so they sink as the player digs, and a bundle's glint goes out once its gold is gone. Client only, a few
-- emitters near the player; none with Reduce effects. The server lists the places in the attribute Glints of
-- Casino.Vault.Mountain ("x,z,kind;..."); no attribute, no glints. Off unless FeelFlags.MountainLayouts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
if (require(Shared:WaitForChild("FeelFlags")) :: any).MountainLayouts ~= true then
	return
end
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local mountain = Workspace:WaitForChild("Casino"):WaitForChild("Vault"):WaitForChild("Mountain")

local MAX_ON = 10 -- emitters lit at once
local RANGE = 70 -- studs
local TOP = 60 -- studs above the floor where the search for the surface starts
local GOLD = Color3.fromRGB(255, 205, 70)

type Glint = { X: number, Z: number, Kind: string, Seen: boolean, Gone: boolean }
local glints: { Glint } = {}
local slots: { { Holder: Attachment, Emitter: ParticleEmitter } } = {}

local base = Instance.new("Part")
base.Name = "WH_MountainGlints"
base.Anchored, base.CanCollide, base.CanQuery, base.CanTouch = true, false, false, false
base.Transparency = 1
base.Size = Vector3.one
base.CFrame = CFrame.new()
base.Parent = Workspace

for i = 1, MAX_ON do
	local a = Instance.new("Attachment")
	a.Parent = base
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(GOLD)
	e.LightEmission = 0.8
	e.Lifetime = NumberRange.new(0.7, 1.2)
	e.Speed = NumberRange.new(0.6, 1.4)
	e.SpreadAngle = Vector2.new(50, 50)
	e.Rotation = NumberRange.new(0, 360)
	e.Enabled = false
	e.Parent = a
	slots[i] = { Holder = a, Emitter = e }
end

local function read()
	table.clear(glints)
	local list = mountain:GetAttribute("Glints")
	if typeof(list) ~= "string" then
		return
	end
	for x, z, kind in string.gmatch(list, "([%-%.%d]+),([%-%.%d]+),(%a+)") do
		table.insert(glints, { X = tonumber(x) or 0, Z = tonumber(z) or 0, Kind = kind, Seen = false, Gone = false })
	end
end
read()
mountain:GetAttributeChangedSignal("Glints"):Connect(read)

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
params.FilterDescendantsInstances = { mountain }
local near = OverlapParams.new()
near.FilterType = Enum.RaycastFilterType.Include
near.FilterDescendantsInstances = { mountain }

local function step()
	local camera = Workspace.CurrentCamera
	if #glints == 0 or not camera or Feedback.reduced() then
		for _, s in slots do
			s.Emitter.Enabled = false
		end
		return
	end
	local eye = camera.CFrame.Position
	local close: { { G: Glint, D: number } } = {}
	for _, g in glints do
		local d = math.sqrt((g.X - eye.X) ^ 2 + (g.Z - eye.Z) ^ 2)
		if d <= RANGE and not g.Gone then
			table.insert(close, { G = g, D = d })
		end
	end
	table.sort(close, function(a, b)
		return a.D < b.D
	end)
	local used = 0
	for _, c in close do
		if used >= MAX_ON then
			break
		end
		local hit = Workspace:Raycast(Vector3.new(c.G.X, TOP, c.G.Z), Vector3.new(0, -TOP - 5, 0), params)
		if hit then
			local bundle = c.G.Kind == "Bundle"
			local alive = not bundle
			if bundle then
				for _, part in Workspace:GetPartBoundsInRadius(hit.Position, 4, near) do
					if part.Name == "GoldBar" then
						alive = true
						break
					end
				end
				-- (still covered by notes: it glints until the gold has shown and gone)
				if alive then
					c.G.Seen = true
				elseif c.G.Seen then
					c.G.Gone = true
				else
					alive = true
				end
			end
			if alive then
				used += 1
				local s = slots[used]
				s.Holder.WorldPosition = hit.Position + Vector3.new(0, 0.3, 0)
				s.Emitter.Rate = if bundle then 9 else 3
				s.Emitter.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.4, if bundle then 0.9 else 0.5),
					NumberSequenceKeypoint.new(1, 0),
				})
				s.Emitter.Enabled = true
			end
		end
	end
	for i = used + 1, MAX_ON do
		slots[i].Emitter.Enabled = false
	end
end

while true do
	step()
	task.wait(0.5)
end
