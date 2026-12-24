--!strict
-- MapRoot (Agent B, 2026-12-17, Christmas update XU-02, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/Weekend
-- Heist/Christmas Update 2026 - Master Plan, section 4.1): the heist map this server runs, for the server and the clients.
-- ServerScriptService/MapBoot mounts it once per server (the casino, or the Workshop renamed "Casino") and then sets the
-- ReplicatedStorage attribute MountedMap ("" while it decides). Scripts that keep the map from their start take it from
-- Await(), never from Workspace directly: a Workshop server swaps the folders at boot.
--   * Id(): "Casino" | "Workshop", nil until mounted.
--   * Get(): the mounted map folder (Workspace.Casino), nil until mounted.
--   * Await(): waits for the mount and returns the folder. If MapBoot never answers (missing or broken: the attribute stays
--     unset for FALLBACK s), Workspace.Casino as before, with a warning.
--   * Spawn(): the arrival SpawnLocation: the first one inside the mounted map, else Workspace.SpawnLocation (the casino's).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ATTR = "MountedMap"
local NAME = "Casino"
local FALLBACK = 30

local MapRoot = {}
MapRoot.Attribute = ATTR
MapRoot.FolderName = NAME

function MapRoot.Id(): string?
	local v = ReplicatedStorage:GetAttribute(ATTR)
	return if typeof(v) == "string" and v ~= "" then v else nil
end

function MapRoot.Get(): Instance?
	if not MapRoot.Id() then
		return nil
	end
	return workspace:FindFirstChild(NAME)
end

local warned = false
function MapRoot.Await(): Instance
	local t0 = os.clock()
	while not MapRoot.Id() do
		if ReplicatedStorage:GetAttribute(ATTR) == nil and os.clock() - t0 > FALLBACK then
			if not warned then
				warned = true
				warn("[MapRoot] MapBoot never set MountedMap: using Workspace.Casino")
			end
			break
		end
		task.wait()
	end
	return workspace:WaitForChild(NAME)
end

function MapRoot.Spawn(): SpawnLocation?
	local map = MapRoot.Get()
	local inside = if map then map:FindFirstChildWhichIsA("SpawnLocation", true) else nil
	if inside then
		return inside :: SpawnLocation
	end
	local top = workspace:FindFirstChild("SpawnLocation")
	if top and top:IsA("SpawnLocation") then
		return top
	end
	local any = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return if any then any :: SpawnLocation else nil
end

return MapRoot
