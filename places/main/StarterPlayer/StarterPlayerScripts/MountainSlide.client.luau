--!strict
-- MountainSlide (Agent A, 2026-11-23, record A-2026-11-23-loose-clusters): the vault mountain's landslides. The server
-- (VaultSystem slideAround) moves a column's top item into a dug spot next to it and sends { part, from, to } per item;
-- here each part slides from its old place down to the new one (a short ease-in, like falling sand). No camera, no sound:
-- it plays in the background.
-- (A, 2026-11-29, record A-2026-11-29-invisible-bills; user: near the end "I seem to walk on invisible parts that obstruct
-- my walking or make me walk upwards on top of some invisible mountain") the slide is drawn with a local copy now. The
-- real part is never moved here: it is already where the server put it, and it is only hidden (LocalTransparencyModifier)
-- while its copy falls. Before, this script tweened the real part's CFrame; when the server parked that part for reuse
-- meanwhile (VaultSystem part pool, 2026-11-28: hidden, under the floor), this client kept it in the pile, invisible and
-- solid. Measured in a late test heist: 134 such parts, 98 of 3,721 downward probes landing on one. Copies are pooled by
-- model; a part that leaves the mountain mid-slide ends its slide at once.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local remote = ReplicatedStorage:WaitForChild("WH_MountainSlide") :: RemoteEvent
local mountain = workspace:WaitForChild("Casino"):WaitForChild("Vault"):WaitForChild("Mountain")

local ghostFolder = Instance.new("Folder")
ghostFolder.Name = "WH_SlideCopies"
ghostFolder.Parent = workspace

type Active = { Copy: BasePart, Tween: Tween, Key: string }
local active: { [BasePart]: Active } = {}
local pools: { [string]: { BasePart } } = {}

local function keyOf(part: BasePart): string
	if part:IsA("MeshPart") then
		return part.MeshId .. "|" .. part.TextureID .. "|" .. part.Name
	end
	return part.ClassName .. "|" .. part.Name
end

local function takeCopy(part: BasePart, key: string): BasePart
	local list = pools[key]
	local copy = if list then table.remove(list) else nil
	if not copy then
		local c = part:Clone()
		for name in c:GetAttributes() do
			c:SetAttribute(name, nil)
		end
		c.Anchored = true
		c.CanCollide = false
		c.CanQuery = false
		c.CanTouch = false
		c.CastShadow = false
		c.Parent = ghostFolder
		copy = c
	end
	local cp = copy :: BasePart
	cp.Size = part.Size
	cp.Color = part.Color
	cp.Material = part.Material
	cp.Transparency = 0
	cp.LocalTransparencyModifier = 0
	return cp
end

local function finish(part: BasePart)
	local info = active[part]
	if not info then
		return
	end
	active[part] = nil
	info.Tween:Cancel()
	info.Copy.Transparency = 1
	local list = pools[info.Key]
	if not list then
		list = {}
		pools[info.Key] = list
	end
	table.insert(list, info.Copy)
	if part.Parent == mountain then
		part.LocalTransparencyModifier = 0
	end
end

remote.OnClientEvent:Connect(function(list: any)
	if typeof(list) ~= "table" then
		return
	end
	for i, m in list do
		local part, from, to = m[1], m[2], m[3]
		-- only a part still in the mountain (a parked one is not drawn), and never moved here
		if typeof(part) == "Instance" and part:IsA("BasePart") and part.Parent == mountain and typeof(from) == "CFrame" and typeof(to) == "CFrame" then
			finish(part)
			local key = keyOf(part)
			local copy = takeCopy(part, key)
			copy.CFrame = from
			part.LocalTransparencyModifier = 1
			local tween = TweenService:Create(copy, TweenInfo.new(0.3 + (i % 5) * 0.03, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = to })
			local info: Active = { Copy = copy, Tween = tween, Key = key }
			active[part] = info
			tween.Completed:Once(function()
				if active[part] == info then
					finish(part)
				end
			end)
			tween:Play()
		end
	end
end)

-- a part taken or parked mid-slide: its slide ends now
mountain.ChildRemoved:Connect(function(child)
	if child:IsA("BasePart") and active[child] then
		finish(child)
	end
end)
