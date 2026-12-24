--!strict
-- Weekend Heist server entry point: wires the core loop systems together.
-- Machine and kiosk actions arrive through ProximityPrompts (attribute "Action") and are validated
-- here: the prompt must be inside Workspace.Casino, enabled, and within InteractRange of the character,
-- with a per-player, per-action cooldown.
-- Grabbing bundles from the vault mountain uses the GrabBundle RemoteEvent (client sends a slot id;
-- VaultSystem validates everything). The grabber gets every picked item through GrabFx; the other players get a
-- lighter effect through GrabFxOthers (Systems/PickupFx, user 2026-11-13).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Systems = script.Parent:WaitForChild("Systems")
local LoopState = require(Systems.LoopState)
local VaultSystem = require(Systems.VaultSystem)
local MachineSystem = require(Systems.MachineSystem)
local UpgradeSystem = require(Systems.UpgradeSystem)
local PickupFx = require(Systems.PickupFx)
local TestHeist = require(Systems.TestHeist) -- (A, 2026-11-28, record A-2026-11-28-test-heist) the switchable test heist
local TalentSystem = require(Systems.TalentSystem) -- the walk speed's talent bonus (Agent B, 2026-11-18)

-- (B, 2026-12-17, Christmas update XU-02, record B-2026-12-17-xmas-m1-foundations) the map this server runs: the casino,
-- or the Workshop that ServerScriptService/MapBoot mounted as Workspace.Casino (Shared/MapRoot). Taken once it is mounted,
-- so every use below (the mountain, the machines, the prompt check, the feed pads) is on the right one.
local casino = require(ReplicatedStorage.Shared.MapRoot).Await() :: Folder
local ModeConfig = require(ReplicatedStorage.Shared.Christmas.ModeConfig) -- (B, 2026-12-17)
local XmasEconomy = require(ReplicatedStorage.Shared.Christmas.XmasEconomy) -- (B, 2026-12-18, XU-31)

-- (B, 2026-12-18, XU-31, record B-2026-12-18-xu31-blitz-pile-mix) the mountain the game mode wants: its depth bands
-- (XmasEconomy.Bands: the Blitz folds the packs of 100 into packs of 25; the casino's are Economy.Bands) and its size
-- factor on the crew's pieces (XmasEconomy.VaultScale; 1 = the casino's). MapBoot publishes the mode before the map is
-- mounted, so the boot build below already has it; lockCrew and prebuild take the locked mode's.
local function modeBands(): { any }
	return XmasEconomy.Bands(ModeConfig.CurrentId())
end
local function modeScale(): number
	return XmasEconomy.VaultScale(ModeConfig.CurrentId())
end

-- Remotes are created by the server, in one folder, from one list.
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local grabRemote = Instance.new("RemoteEvent")
grabRemote.Name = "GrabBundle"
grabRemote.Parent = remotes
local grabFx = Instance.new("RemoteEvent")
grabFx.Name = "GrabFx"
grabFx.Parent = remotes
local grabFxOthers = Instance.new("UnreliableRemoteEvent") -- server -> the other players: (grabber, centre, count, gold, diamond), a light pickup effect (PickupFx)
grabFxOthers.Name = "GrabFxOthers"
grabFxOthers.Parent = remotes
local buyUpgrade = Instance.new("RemoteEvent") -- client -> server: the Upgrade window's buy button (arg: upgrade id)
buyUpgrade.Name = "BuyUpgrade"
buyUpgrade.Parent = remotes
local depositFx = Instance.new("RemoteEvent") -- server -> all clients: (player, machine model, items moved by kind) for the conveyor feed
depositFx.Name = "DepositFx"
depositFx.Parent = remotes

-- (A, 2026-12-15, record A-2026-12-14-match-scene-light; user: "quasi istantanea la transizione dalla fine del timer del pad
-- in lobby fino alla vista della cutscene iniziale") the mountain is built in the background: the Remotes and the loop state
-- come at once (they waited for the build, about 5 s at a server's start, and every arriving player waited with them).
-- LoopState starts with a placeholder of 1 (never 0: an empty vault would read as burned) and takes the real totals when
-- the build ends (ResetVault, as after a crew's rebuild). Meanwhile VaultSystem refuses every take (its `building` flag),
-- its Rebuild waits for the build, and the story scene's clock waits for it (Systems/IntroCast reads this script's
-- server-only attribute MountainBuilt), so the scene always shows the whole mountain.
script:SetAttribute("MountainBuilt", false)
LoopState.Init(1, 1)
VaultSystem.SetBands(modeBands()) -- (B, 2026-12-18, XU-31)
task.spawn(function()
	local ok, total, count = pcall(VaultSystem.Init, casino)
	if not ok then
		warn("[Main] mountain build: " .. tostring(total))
	elseif not LoopState.ResetVault(total, count) then
		warn("[Main] mountain build: the vault changed during the build, its totals stay placeholders")
	end
	script:SetAttribute("MountainBuilt", true)
end)
MachineSystem.Init(casino)
TestHeist.Init(remotes) -- (A, 2026-11-28) Remotes/TestHeist and the /testmode chat command
remotes.Parent = ReplicatedStorage

Players.PlayerAdded:Connect(LoopState.AddPlayer)
Players.PlayerRemoving:Connect(function(player)
	local returned, returnedItems = LoopState.RemovePlayer(player)
	VaultSystem.RemovePlayer(player)
	if returned > 0 then
		VaultSystem.Restore(returned, returnedItems) -- the same items go back, so the item counts stay right
	end
end)
for _, player in Players:GetPlayers() do
	LoopState.AddPlayer(player)
end

-- Economy v5 (Agent A, 2026-11-16; user: "the number of players at the very start decides how big it is"): when the first
-- player starts (PLAY, or walking away from the spawn: LifeSystem sets InGame), the crew is the number of players in the
-- server. Every price follows it (Economy.Track); a crew of 2+ gets a bigger mountain, rebuilt now while nothing has
-- been taken. Fixed for the whole match.
-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "delay caricare la montagna") the crew's mountain is built
-- ahead, when the crew leaves the lobby (prebuild below): lockCrew then only rebuilds when the crew changed since
local prebuiltFor = 1 -- the crew size the mountain in place was built for (Init builds a crew of 1's)
local prebuiltScale = 1 -- (B, 2026-12-18, XU-31) its size factor (Init builds at 1)
local prebuilding = false
local function lockCrew()
	while prebuilding do
		task.wait(0.1)
	end
	if LoopState.GetCrew() > 0 then
		return
	end
	-- (B, 2026-11-27, release review #8) the players who departed into this heist (LobbyService's server-only attribute
	-- DepartCrew), not everybody on the server: after a failed teleport a lobby's crew plays here with the rest of the lobby
	-- around it. Without a departure (no lobby, a Studio shortcut) it is the server's players, as before.
	local lobbyScript = script.Parent:FindFirstChild("LobbyService")
	local departed = if lobbyScript then lobbyScript:GetAttribute("DepartCrew") else nil
	local players = if typeof(departed) == "number" and departed > 0 then departed else #Players:GetPlayers()
	local crewSize = math.clamp(players, 1, Economy.MaxCrew)
	local crew = LoopState.SetCrew(crewSize)
	-- (B, 2026-12-18, XU-31) the locked mode's bands for this and every later rebuild; a rebuild also when the mountain in
	-- place has other bands or another size factor than the locked mode wants
	local wanted, scale = modeBands(), modeScale()
	VaultSystem.SetBands(wanted)
	if crew and (crewSize ~= prebuiltFor or scale ~= prebuiltScale or VaultSystem.BuiltBands() ~= wanted) and LoopState.IsVaultUntouched() then
		local total, count = VaultSystem.Rebuild(Economy.VaultPieces * crew.Vault * scale, crew.Height)
		LoopState.ResetVault(total, count)
		prebuiltFor = crewSize
		prebuiltScale = scale
	end
	task.spawn(TestHeist.Start) -- (A, 2026-11-28, record A-2026-11-28-test-heist) a test heist starts once the crew is locked
end
local function watchStart(player: Player)
	if player:GetAttribute("InGame") == true then
		task.defer(lockCrew)
		return
	end
	player:GetAttributeChangedSignal("InGame"):Connect(function()
		if player:GetAttribute("InGame") == true then
			lockCrew()
		end
	end)
end
Players.PlayerAdded:Connect(watchStart)
for _, player in Players:GetPlayers() do
	watchStart(player)
end
-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "delay caricare la montagna") the crew that leaves the lobby
-- (LobbyService's DepartCrew: a pad's departure here, or a match server's crew arriving) gets its mountain built at once,
-- under the loading screen and the story intro. The crew is still locked at the first start (lockCrew, B's rule: a
-- disconnect during the intro counts), which rebuilds only if the crew changed meanwhile. Before, a crew of 2+ found the
-- mountain missing for seconds right when play started.
do
	local lobbyScript = script.Parent:FindFirstChild("LobbyService")
	local again = false
	local function prebuild()
		if prebuilding then
			again = true
			return
		end
		local n = if lobbyScript then lobbyScript:GetAttribute("DepartCrew") else nil
		if typeof(n) ~= "number" or n < 1 or LoopState.GetCrew() > 0 or not LoopState.IsVaultUntouched() then
			return
		end
		local size = math.clamp(math.floor(n), 1, Economy.MaxCrew)
		local wanted, scale = modeBands(), modeScale() -- (B, 2026-12-18, XU-31)
		if size == prebuiltFor and scale == prebuiltScale and VaultSystem.BuiltBands() == wanted then
			return
		end
		prebuilding = true
		local crew = Economy.CrewFor(size)
		local ok, err = pcall(function()
			VaultSystem.SetBands(wanted)
			local total, count = VaultSystem.Rebuild(Economy.VaultPieces * crew.Vault * scale, crew.Height)
			LoopState.ResetVault(total, count)
			prebuiltFor = size
			prebuiltScale = scale
		end)
		prebuilding = false
		if not ok then
			warn("[Main] mountain prebuild: " .. tostring(err))
		end
		if again then
			again = false
			task.defer(prebuild)
		end
	end
	if lobbyScript then
		lobbyScript:GetAttributeChangedSignal("DepartCrew"):Connect(function()
			task.defer(prebuild)
		end)
	end
end

local cooldowns: { [string]: number } = {
	Deposit = 0.3,
}

local handlers: { [string]: (Player, ProximityPrompt) -> () } = {
	Deposit = function(player, prompt)
		MachineSystem.Deposit(player, prompt)
	end,
}

local lastUse: { [Player]: { [string]: number } } = {}

local function promptPosition(prompt: ProximityPrompt): Vector3?
	local parent = prompt.Parent
	if parent and parent:IsA("BasePart") then
		return parent.Position
	elseif parent and parent:IsA("Attachment") then
		return parent.WorldPosition
	end
	return nil
end

local function inRange(player: Player, prompt: ProximityPrompt): boolean
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local position = promptPosition(prompt)
	if not root or not root:IsA("BasePart") or not position then
		return false
	end
	-- InteractRange is a little larger than the prompts' MaxActivationDistance to absorb latency.
	return (root.Position - position).Magnitude <= LoopConfig.InteractRange
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	local action = prompt:GetAttribute("Action")
	if typeof(action) ~= "string" then
		return
	end
	local handler = handlers[action]
	if not handler or not prompt.Enabled or not prompt:IsDescendantOf(casino) then
		return
	end
	if not inRange(player, prompt) then
		return
	end
	local now = os.clock()
	local times = lastUse[player]
	if not times then
		times = {}
		lastUse[player] = times
	end
	if now - (times[action] or 0) < (cooldowns[action] or 0.3) then
		return
	end
	times[action] = now
	handler(player, prompt)
end)

Players.PlayerRemoving:Connect(function(player)
	lastUse[player] = nil
end)

-- Upgrade purchases come from the stud Upgrade window (the kiosk prompt only opens it, client side).
-- The server validates everything: id, cooldown, tokens (inside UpgradeSystem).
local lastBuy: { [Player]: number } = {}
buyUpgrade.OnServerEvent:Connect(function(player: Player, upgradeId: unknown)
	if typeof(upgradeId) ~= "string" or #upgradeId > 40 then
		return
	end
	local now = os.clock()
	if now - (lastBuy[player] or 0) < 0.3 then
		return
	end
	lastBuy[player] = now
	UpgradeSystem.Buy(player, upgradeId)
end)

-- walk speed comes from the General upgrade, also after a respawn; talents (Agent B, 2026-11-18: Adrenalina) add to it
local function applyWalkSpeed(player: Player)
	TalentSystem.ApplyWalkSpeed(player)
end
local function watchCharacter(player: Player)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid")
		applyWalkSpeed(player)
	end)
	applyWalkSpeed(player)
end
Players.PlayerAdded:Connect(watchCharacter)
for _, player in Players:GetPlayers() do
	watchCharacter(player)
end
Players.PlayerRemoving:Connect(function(player)
	lastBuy[player] = nil
end)

grabRemote.OnServerEvent:Connect(function(player: Player, slotId: unknown, extra: unknown, requestId: unknown)
	local taken, kinds = VaultSystem.Grab(player, slotId, extra)
	-- The client's request id goes back with the answer, so the grabber settles that grab's prediction at once
	-- (user 2026-11-12: no "+N" jump). It is only echoed, never trusted.
	local rid = if typeof(requestId) == "number" and requestId == requestId and requestId % 1 == 0 and math.abs(requestId) < 2 ^ 31
		then requestId
		else nil
	if taken and #taken > 0 then
		-- the grabber sees every item as before; the other players get a lighter effect (user 2026-11-13)
		PickupFx.Send(player, taken, kinds, rid)
	elseif rid then
		grabFx:FireClient(player, player, {}, {}, rid) -- refused: an empty answer undoes the predicted pickup now
	end
end)

LoopState.OnCompleted(function()
	if ModeConfig.IsXmas() then
		return -- (B, 2026-12-17) a Christmas mode's end has its own notices (Systems/XmasMatch)
	end
	for _, player in Players:GetPlayers() do
		LoopState.Notify(player, "All the vault money is burned!")
	end
end)

-- Auto-deposit (user 2026-11-12): standing on a feed pad (a part with attribute FeedMachine = machine name, e.g. the
-- Money Burn dais) moves the bag into that machine. The server checks the character's position itself.
local feedPads: { BasePart } = {}
for _, d in casino:GetDescendants() do
	if d:IsA("BasePart") and typeof(d:GetAttribute("FeedMachine")) == "string" then
		table.insert(feedPads, d)
	end
end
local machinesFolder = casino:WaitForChild("BurnMachines")
local function padUnder(position: Vector3): BasePart?
	for _, pad in feedPads do
		local rel = pad.CFrame:PointToObjectSpace(position)
		if math.abs(rel.X) <= pad.Size.X / 2 + 0.5 and math.abs(rel.Z) <= pad.Size.Z / 2 + 0.5 and rel.Y >= 0 and rel.Y <= 9 then
			return pad
		end
	end
	return nil
end
local feedTimer = 0
-- Stepping onto a feed pad with an empty bag says so once per step on (Agent A, 2026-11-21: nothing happened, with no
-- reason shown). Not after a deposit: only a player who arrives empty-handed.
local onFeedPad: { [Player]: boolean } = {}
Players.PlayerRemoving:Connect(function(p) onFeedPad[p] = nil end)
local function autoDeposit(dt: number)
	feedTimer += dt -- checked every frame: the deposit must feel instant (user 2026-11-12)
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("InLobby") == true then
			continue -- (B, 2026-11-27, release review #11) nothing is deposited from the hideout lobby
		end
		local data = LoopState.GetPlayer(player)
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local padHere: BasePart? = nil
		if data and root and root:IsA("BasePart") then
			padHere = padUnder(root.Position)
			local onPad = padHere ~= nil
			if onPad and not onFeedPad[player] and data.Bag <= 0 then
				LoopState.Notify(player, "Your bag is empty: grab cash in the vault", "bad:emptypad") -- (A, 2026-11-22, user: text only, no sound)
			end
			onFeedPad[player] = onPad or nil
		end
		if data and data.Bag > 0 and root and root:IsA("BasePart") then
			local pad = padHere -- (found above, once per frame)
			local model = if pad then machinesFolder:FindFirstChild(pad:GetAttribute("FeedMachine")) else nil
			if model and model:IsA("Model") then
				local moved, items = MachineSystem.DepositInto(player, model, true)
				if moved > 0 and items then
					-- the items moved by kind (user 2026-11-13: a full bag can be thousands of items, so counts keep the
					-- message small); every client builds and shuffles its own list for the conveyor
					local counts = {}
					for kind in Economy.Kinds do -- every kind, cash packs included (Economy v5)
						counts[kind] = items[kind] or 0
					end
					depositFx:FireAllClients(player, model, counts)
				end
			end
		end
	end
end

RunService.Heartbeat:Connect(function(dt)
	MachineSystem.Step(dt)
	LoopState.Flush(dt)
	autoDeposit(dt)
end)
