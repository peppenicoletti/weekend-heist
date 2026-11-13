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
local Systems = script.Parent:WaitForChild("Systems")
local LoopState = require(Systems.LoopState)
local VaultSystem = require(Systems.VaultSystem)
local MachineSystem = require(Systems.MachineSystem)
local UpgradeSystem = require(Systems.UpgradeSystem)
local PickupFx = require(Systems.PickupFx)

local casino = workspace:WaitForChild("Casino") :: Folder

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

LoopState.Init(VaultSystem.Init(casino))
MachineSystem.Init(casino)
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

-- walk speed comes from the General upgrade, also after a respawn
local function applyWalkSpeed(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = LoopState.GetStat(player, "WalkSpeed", 16)
	end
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
local function autoDeposit(dt: number)
	feedTimer += dt -- checked every frame: the deposit must feel instant (user 2026-11-12)
	for _, player in Players:GetPlayers() do
		local data = LoopState.GetPlayer(player)
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if data and data.Bag > 0 and root and root:IsA("BasePart") then
			local pad = padUnder(root.Position)
			local model = if pad then machinesFolder:FindFirstChild(pad:GetAttribute("FeedMachine")) else nil
			if model and model:IsA("Model") then
				local moved, items = MachineSystem.DepositInto(player, model, true)
				if moved > 0 and items then
					-- the items moved by kind (user 2026-11-13: a full bag can be thousands of items, so counts keep the
					-- message small); every client builds and shuffles its own list for the conveyor
					depositFx:FireAllClients(player, model, { Cash = items.Cash or 0, Gold = items.Gold or 0, Diamond = items.Diamond or 0 })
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
