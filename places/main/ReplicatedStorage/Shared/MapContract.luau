--!strict
-- MapContract (Agent B, 2026-12-17, Christmas update XU-03, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/
-- Weekend Heist/Christmas Update 2026 - Master Plan, section 4.2 contract 2): the names a heist map must hold so that the
-- code which runs the casino today runs it too. Taken from the 2026-12-17 census of every server and client lookup of
-- Workspace.Casino. The mounted map is a Folder in Workspace named "Casino" (ServerScriptService/MapBoot renames the
-- Workshop when it mounts it), so every path below is under that folder.
--   * Required: a script waits for it with no timeout, or nothing works without it (a missing one hangs the server, a
--     client system or the loop). MapBoot never mounts a map that misses one: the casino stays.
--   * Gameplay: the code copes without it, but a feature is missing there (Why says which).
--   * Christmas: the Workshop's anchors (A's names, record A-2026-12-17-xmas-master-plan request 3): Map/Anchors/<name>,
--     a BasePart or an Attachment. Missing = a warning until the boss and the escape use them (M2).
-- Check(folder, mapId?) -> { Ok, Missing = { string }, Warnings = { string } }; pure, it changes nothing. Report(folder,
-- mapId?) prints it. Command bar: require(game.ReplicatedStorage.Shared.MapContract).Report(game.ServerStorage.Maps.Workshop, "Workshop")
-- Not in the contract: Vault/Mountain and Vault/MountainPool (Systems/VaultSystem builds them at runtime on MountainCenter).
-- RACK V2 (B, 2026-12-18, record B-2026-12-18-rack-viewer): with ReleaseFlags.RackV2 on, BagRack is not expected (no
-- bags), and ToolRackV2 below holds the one long TOOLS rack that ServerScriptService/RackLayoutV2 lays out on the casino.

local CollectionService = game:GetService("CollectionService")

local ReleaseFlags = require(script.Parent:WaitForChild("ReleaseFlags"))

export type Anchor = { Path: string, Class: string?, Level: string, Maps: string?, Why: string }
export type Report = { Ok: boolean, Missing: { string }, Warnings: { string } }

local MapContract = {}

MapContract.Anchors = {
	-- required on every map
	{ Path = "Vault", Class = "Folder", Level = "Required", Why = "VaultSystem.Init and ToolService wait for it with no timeout" },
	{ Path = "Vault/VaultFloor", Class = "BasePart", Level = "Required", Why = "the mountain stands on it (VaultSystem.Init reads its Size.Y)" },
	{ Path = "Vault/VaultFloor/MountainCenter", Class = "Attachment", Level = "Required", Why = "the mountain's centre (VaultSystem.Init, radius 57); without the mountain ToolController, MountainGrab, MountainSlide and PiggyPopClient never start" },
	{ Path = "BurnMachines", Class = "Folder", Level = "Required", Why = "MachineSystem.Init waits for it before ReplicatedStorage.Remotes exists (the whole server hangs); the clients' MachineSounds, BurnMachineAnimator and DepositFx wait for it" },
	{ Path = "Map", Class = "Folder", Level = "Required", Why = "holds MoneyBurn, Floors, RaidArea and Lights" },
	{ Path = "Map/MoneyBurn", Level = "Required", Why = "the client's FurnaceUpgrade waits for it with no timeout" },
	{ Path = "SpawnLocation", Class = "SpawnLocation", Level = "Required", Maps = "Workshop", Why = "the crew's arrival (LobbyService), the start distance (LifeSystem) and respawns: the casino's spawn sits outside its folder and is parked with it" },
	-- gameplay
	{ Path = "ToolRack", Class = "Model", Level = "Gameplay", Why = "the TOOLS rack: pad Models with attribute ToolId, Plate/Display and Plate/PromptSpot attachments, a ProximityPrompt with Action = \"ToolRack\" (without it ToolController starts 10 s late)" },
	{ Path = "BagRack", Class = "Model", Level = "Gameplay", Why = "the BAGS rack: pad Models with attribute BagId and a prompt with Action = \"BagRack\"" },
	{ Path = "ArmoryRack", Class = "Folder", Level = "Gameplay", Why = "the ARMORY rack: pad Models with attribute WeaponId and a prompt with Action = \"ArmoryRack\"" },
	{ Path = "Map/Floors", Class = "Folder", Level = "Gameplay", Why = "token and gem rains drop only on its BaseParts (EventSystem)" },
	{ Path = "Map/RaidArea", Class = "Folder", Level = "Gameplay", Maps = "Casino", Why = "guard raids: BaseParts named GuardDoor on the east / west walls (inward = -sign(X)) with a room 15 studs behind each; without them one fake door at casino coordinates (no raids in the Christmas modes: ModeConfig Raids)" },
	{ Path = "Map/Lights", Class = "Model", Level = "Gameplay", Why = "the lamps, a Persistent model (WH_LightReady waits for them, GraphicsQuality LOW dims them)" },
	{ Path = "Map/EquipArmory", Class = "Folder", Level = "Gameplay", Why = "the racks' wall plaques (RackDisplay: BAGS 1/8, TOOLS 3/9, WEAPONS 0/4)" },
	-- the Workshop's anchors (M2: Santa's Challenge, the escape)
	{ Path = "Map/Anchors/SantaEntry", Level = "Christmas", Maps = "Workshop", Why = "where Santa comes in (XU-11)" },
	{ Path = "Map/Anchors/BossArena", Level = "Christmas", Maps = "Workshop", Why = "the centre of Santa's fight (XU-11)" },
	{ Path = "Map/Anchors/BossRespawn", Level = "Christmas", Maps = "Workshop", Why = "where a knocked-out player comes back during the boss" },
	{ Path = "Map/Anchors/EscapeCam", Level = "Christmas", Maps = "Workshop", Why = "the escape cutscene's first camera (XU-20)" },
	{ Path = "Map/Anchors/SleighStart", Level = "Christmas", Maps = "Workshop", Why = "the sleigh's start (XU-20)" },
	{ Path = "Map/Anchors/SleighEnd", Level = "Christmas", Maps = "Workshop", Why = "the sleigh's end (XU-20)" },
} :: { Anchor }

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") RACK V2 has no bags:
-- ServerScriptService/RackLayoutV2 removes the casino's BAGS rack and a map without one is not worth a warning. Off: the
-- BagRack anchor stays, as today.
if ReleaseFlags.RackV2 then
	for i = #MapContract.Anchors, 1, -1 do
		if MapContract.Anchors[i].Path == "BagRack" then
			table.remove(MapContract.Anchors, i)
		end
	end
end

-- (B, 2026-12-18, same record) RACK V2's TOOLS rack along the casino's whole west wall (the run between the
-- Map.EquipArmory.West pilasters, z -4.6 .. 60.6), laid out by ServerScriptService/RackLayoutV2 only while the flag is on.
-- The ToolRack pads stand evenly from FirstZ (RackNumber 1, the Cash Bucket) to LastZ (the highest number) at x PadX, each
-- keeping its own height (the 0.267 step), so RackNumber 1 is at FirstZ however many pads there are: Shared/TutorialConfig's
-- Bucket target reads it here. PadX is 0.5 nearer the hall than before (-51.4) and each pad's Display point is DisplayLift
-- higher, so the 30% bigger items (DisplaySize, the ToolRack attribute ToolService reads) clear the niche and the plate.
-- CentreZ: the EQUIPMENT sign and the TOOLS plaque.
MapContract.ToolRackV2 = table.freeze({
	FirstZ = 56.7, -- (the outer niches, 4.8 wide, end inside the counter's ends at z -3.15 / 59.15)
	LastZ = -0.7,
	PadX = -44.9, -- (A, 2026-12-20, record A-2026-12-20-map-light-layout) layout B: the west wall 6 in (was -50.9)
	CentreZ = 28,
	DisplaySize = 3.9,
	DisplayLift = 0.6,
})

local function at(folder: Instance, path: string): Instance?
	local node: Instance? = folder
	for _, name in string.split(path, "/") do
		node = if node then node:FindFirstChild(name) else nil
	end
	return node
end

function MapContract.Check(folder: Instance?, mapId: string?): Report
	local map = mapId or "Casino"
	local missing: { string } = {}
	local warnings: { string } = {}
	local function note(level: string, text: string)
		if level == "Required" then
			table.insert(missing, text)
		else
			table.insert(warnings, text)
		end
	end
	if not folder then
		return { Ok = false, Missing = { "the map folder itself" }, Warnings = {} }
	end
	for _, a in MapContract.Anchors do
		if a.Maps == nil or a.Maps == map then
			local node = at(folder, a.Path)
			if not node then
				note(a.Level, a.Path .. " is missing: " .. a.Why)
			elseif a.Class and not node:IsA(a.Class) then
				note(a.Level, a.Path .. " is a " .. node.ClassName .. ", not a " .. a.Class .. ": " .. a.Why)
			end
		end
	end
	-- the burn: a machine Model with a PrimaryPart, and a feed pad naming it (the only way to deposit)
	local machines = folder:FindFirstChild("BurnMachines")
	local machineNames: { [string]: boolean } = {}
	if machines then
		for _, m in machines:GetChildren() do
			if m:IsA("Model") and m.PrimaryPart then
				machineNames[m.Name] = true
			end
		end
		if next(machineNames) == nil then
			note("Required", "BurnMachines has no Model with a PrimaryPart: nothing can burn")
		end
	end
	local feed, furnace, scripts, nested, otherSpawns = false, false, 0, false, 0
	for _, d in folder:GetDescendants() do
		if d:IsA("SpawnLocation") and d.Enabled and d.Parent ~= folder then
			otherSpawns += 1 -- (B, 2026-12-17, review) another live spawn: LoadCharacter picks one at random
		end
		if d:IsA("BasePart") then
			local f = d:GetAttribute("FeedMachine")
			if typeof(f) == "string" and machineNames[f] then
				feed = true
			end
			if d:GetAttribute("BuyAt") == "Furnace" and CollectionService:HasTag(d, "BuyAtSpot") then
				furnace = true
			end
		elseif d:IsA("LuaSourceContainer") then
			scripts += 1
		end
		if d.Name == "Casino" and d:IsA("Folder") then
			nested = true
		end
	end
	if not feed then
		note("Required", "no BasePart with attribute FeedMachine = the name of a machine Model in BurnMachines: the bag can't be deposited (Main's feed pads)")
	end
	if not furnace then
		note("Gameplay", "no BasePart tagged BuyAtSpot with BuyAt = \"Furnace\": HOT MACHINES upgrades are refused (UpgradeSystem)")
	end
	local raid = at(folder, "Map/RaidArea")
	if raid then
		local doors = 0
		for _, d in raid:GetChildren() do
			if d.Name == "GuardDoor" and d:IsA("BasePart") then
				doors += 1
			end
		end
		if doors == 0 then
			note("Gameplay", "Map/RaidArea has no BasePart named GuardDoor: guards use one fake door at casino coordinates")
		end
	end
	local lights = at(folder, "Map/Lights")
	if lights and lights:IsA("Model") and lights.ModelStreamingMode ~= Enum.ModelStreamingMode.Persistent then
		note("Gameplay", "Map/Lights is not Persistent: WH_LightReady may finish before its lamps stream in")
	end
	if scripts > 0 then
		note("Gameplay", scripts .. " script(s) inside the map: code belongs in ServerScriptService / StarterPlayerScripts")
	end
	if nested then
		note("Required", "a Folder named Casino inside the map: client WaitForChild(\"Casino\") could bind to it")
	end
	if otherSpawns > 0 then
		note("Required", otherSpawns .. " enabled SpawnLocation(s) besides the root one: respawns would pick one at random (set Enabled = false, or use a Part)")
	end
	return { Ok = #missing == 0, Missing = missing, Warnings = warnings }
end

function MapContract.Report(folder: Instance?, mapId: string?): Report
	local r = MapContract.Check(folder, mapId)
	print(string.format("[MapContract] %s (%s): %s, %d missing, %d warnings", if folder then folder:GetFullName() else "nil",
		mapId or "Casino", if r.Ok then "OK" else "NOT OK", #r.Missing, #r.Warnings))
	for _, t in r.Missing do
		print("  MISSING  " .. t)
	end
	for _, t in r.Warnings do
		print("  warning  " .. t)
	end
	return r
end

return MapContract
