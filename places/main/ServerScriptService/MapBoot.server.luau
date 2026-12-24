--!strict
-- MapBoot (Agent B, 2026-12-17, Christmas update XU-02, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/Weekend
-- Heist/Christmas Update 2026 - Master Plan, section 4.1): mounts this server's heist map once, at boot, and publishes it
-- (ReplicatedStorage attributes MountedMap and HeistMode; Shared/MapRoot reads them).
--   * ReleaseFlags.Update1 off (live servers until the update), or the lobby place: MountedMap = "Casino", nothing moves.
--   * The map: Studio = the DevMatchServer JSON's map / mode (MatchFlow's test switch), else the ServerStorage attributes
--     DevMap / DevMode, else the casino. A crew's match server = its match record (MatchFlow.ReadMatch, no claim), else the
--     first arrival's hints (MatchFlow.HintOf). Anything else: the casino.
--   * The Workshop: ServerStorage/Maps/Workshop (A's map, XU-15) must pass Shared/MapContract.Check; then the casino and
--     Workspace.SpawnLocation go to ServerStorage.WH_ParkedMap (PlaceRoleBoot's parking: never destroyed, never sent to a
--     client) and the Workshop is moved into Workspace renamed "Casino" (attribute MapId = "Workshop"), so every
--     WaitForChild("Casino") keeps working. Studio only: with no Maps/Workshop, a runtime copy of the casino (plus a copy of
--     its spawn) is the stand-in, so the server loop can be tested before the map exists; nothing is saved in the place.
--   * A crew's match server decides only after the record's read (a yield): the casino is parked first, so a client that
--     joins meanwhile never binds the wrong map (its WaitForChild("Casino") waits for the right one).
--   * Any failure (no map, a contract miss, an error): the casino is mounted (put back if parked) and a warning printed;
--     MountedMap is always set.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ReleaseFlags = require(Shared:WaitForChild("ReleaseFlags"))
local PlaceRole = require(Shared:WaitForChild("PlaceRole"))
local MapRoot = require(Shared:WaitForChild("MapRoot"))
local MapContract = require(Shared:WaitForChild("MapContract"))
local ModeConfig = require(Shared:WaitForChild("Christmas"):WaitForChild("ModeConfig"))

local IS_STUDIO = RunService:IsStudio()
local HINT_WAIT = 60 -- s for a first arrival when the match record is gone
local ATTR = MapRoot.Attribute

local casino = workspace:FindFirstChild("Casino")
local casinoSpawn = workspace:FindFirstChild("SpawnLocation")

local function publish(mapId: string, modeId: string?)
	if ReleaseFlags.Update1 then
		ReplicatedStorage:SetAttribute("HeistMode", ModeConfig.ForMap(mapId, modeId))
	end
	ReplicatedStorage:SetAttribute(ATTR, mapId)
end

if not ReleaseFlags.Update1 or PlaceRole.Get() == "Lobby" then
	-- today's behaviour: the casino stays where it is (the lobby place parks it later, PlaceRoleBoot)
	ReplicatedStorage:SetAttribute(ATTR, "Casino")
	return
end

ReplicatedStorage:SetAttribute(ATTR, "") -- deciding (MapRoot.Await waits)

local parkFolder: Folder? = nil
local function parked(): Folder
	if not parkFolder then
		local f = ServerStorage:FindFirstChild("WH_ParkedMap")
		if not (f and f:IsA("Folder")) then
			local nf = Instance.new("Folder")
			nf.Name = "WH_ParkedMap"
			nf.Parent = ServerStorage
			f = nf
		end
		parkFolder = f :: Folder
	end
	return parkFolder :: Folder
end

local function parkCasino()
	if casino and casino.Parent == workspace then
		casino.Parent = parked()
	end
	if casinoSpawn and casinoSpawn.Parent == workspace then
		casinoSpawn.Parent = parked()
	end
end

local function unparkCasino()
	if casino and casino.Parent ~= workspace then
		casino.Parent = workspace
	end
	if casinoSpawn and casinoSpawn.Parent ~= workspace then
		casinoSpawn.Parent = workspace
	end
end

local function text(v: any): string?
	return if typeof(v) == "string" and v ~= "" and #v <= 32 then v else nil
end

-- the map and mode this server should run (may yield on a crew's match server)
local function wanted(): (string, string?)
	if IS_STUDIO then
		local dev = ReplicatedStorage:GetAttribute("DevMatchServer")
		if typeof(dev) == "string" and dev ~= "" and dev ~= "false" then
			local ok, t = pcall(function()
				return HttpService:JSONDecode(dev)
			end)
			if ok and typeof(t) == "table" and text(t.map) then
				return text(t.map) :: string, text(t.mode)
			end
		end
		local map = text(ServerStorage:GetAttribute("DevMap"))
		if map then
			return map, text(ServerStorage:GetAttribute("DevMode"))
		end
		return "Casino", nil
	end
	local MatchFlow = require(script.Parent:WaitForChild("Systems"):WaitForChild("MatchFlow"))
	if not MatchFlow.IsMatchServer() then
		return "Casino", nil
	end
	parkCasino() -- no client may bind the wrong map while the record is read
	local rec = MatchFlow.ReadMatch(game.PrivateServerId)
	if typeof(rec) == "table" then
		return text(rec.map) or "Casino", text(rec.mode)
	end
	-- no record (expired, or the memory store failed): the first arrival's hints, if they name this server
	local first = Players:GetPlayers()[1]
	if not first then
		local got: Player? = nil
		local conn = Players.PlayerAdded:Connect(function(p)
			got = got or p
		end)
		local t0 = os.clock()
		while not got and os.clock() - t0 < HINT_WAIT do
			task.wait(0.1)
		end
		conn:Disconnect()
		first = got
	end
	local info = if first then MatchFlow.HintOf(first) else nil
	if info then
		return text(info.Map) or "Casino", text(info.Mode)
	end
	return "Casino", nil
end

local mountedWorkshop: Instance? = nil

-- mounts the Workshop as Workspace.Casino; false + why when it can't (the casino then stays)
local function mountWorkshop(): (boolean, string?)
	local maps = ServerStorage:FindFirstChild("Maps")
	local source = if maps then maps:FindFirstChild("Workshop") else nil
	local folder: Instance? = nil
	if source then
		folder = source
	elseif IS_STUDIO and casino then
		-- the Studio stand-in: a copy of the casino and of its spawn (nothing is saved: Play only)
		local copy = casino:Clone()
		copy:SetAttribute("StandIn", true)
		if casinoSpawn then
			casinoSpawn:Clone().Parent = copy
		end
		folder = copy
	else
		return false, "no ServerStorage/Maps/Workshop"
	end
	local map = folder :: Instance
	local report = MapContract.Check(map, "Workshop")
	if not report.Ok then
		if map ~= source then
			map:Destroy()
		end
		return false, "the map contract fails: " .. table.concat(report.Missing, " | ")
	end
	for _, w in report.Warnings do
		if not string.find(w, "^Map/Anchors/") then
			warn("[MapBoot] Workshop: " .. w)
		end
	end
	parkCasino()
	map.Name = MapRoot.FolderName
	map:SetAttribute("MapId", "Workshop")
	mountedWorkshop = map
	map.Parent = workspace
	return true, nil
end

local ok, err = pcall(function()
	local mapId, modeId = wanted()
	if mapId == "Workshop" and ModeConfig.Enabled then
		local mounted, why = mountWorkshop()
		if mounted then
			publish("Workshop", modeId)
			local standIn = mountedWorkshop ~= nil and mountedWorkshop:GetAttribute("StandIn") == true
			print("[MapBoot] the Workshop is mounted (" .. (if standIn then "Studio stand-in: a copy of the casino" else "ServerStorage/Maps/Workshop") .. "), mode " .. ModeConfig.CurrentId())
			return
		end
		warn("[MapBoot] the Workshop could not be mounted, the casino runs instead: " .. tostring(why))
	elseif mapId ~= "Casino" then
		warn("[MapBoot] unknown map " .. tostring(mapId) .. ": the casino runs")
	end
	unparkCasino()
	publish("Casino", nil)
end)
if not ok then
	warn("[MapBoot] " .. tostring(err) .. ": the casino runs")
	pcall(function()
		if mountedWorkshop and mountedWorkshop.Parent == workspace then
			mountedWorkshop.Parent = parked() -- never two folders named Casino in Workspace
		end
		unparkCasino()
	end)
	publish("Casino", nil)
end
