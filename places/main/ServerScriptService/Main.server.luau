--!strict
-- Weekend Heist server entry point: wires the core loop systems together.
-- Machine and kiosk actions arrive through ProximityPrompts (attribute "Action") and are validated
-- here: the prompt must be inside Workspace.Casino, enabled, and within InteractRange of the character,
-- with a per-player, per-action cooldown.
-- Grabbing bundles from the vault mountain uses the GrabBundle RemoteEvent (client sends a slot id;
-- VaultSystem validates everything). GrabFx relays server-built effect data to all clients.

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
local buyUpgrade = Instance.new("RemoteEvent") -- client -> server: the Upgrade window's buy button (arg: upgrade id)
buyUpgrade.Name = "BuyUpgrade"
buyUpgrade.Parent = remotes

LoopState.Init(VaultSystem.Init(casino))
MachineSystem.Init(casino)
remotes.Parent = ReplicatedStorage

Players.PlayerAdded:Connect(LoopState.AddPlayer)
Players.PlayerRemoving:Connect(function(player)
	local returned = LoopState.RemovePlayer(player)
	VaultSystem.RemovePlayer(player)
	if returned > 0 then
		VaultSystem.Restore(returned)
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

grabRemote.OnServerEvent:Connect(function(player: Player, slotId: unknown)
	local taken, kinds = VaultSystem.Grab(player, slotId)
	if taken and #taken > 0 then
		grabFx:FireAllClients(player, taken, kinds)
	end
end)

LoopState.OnCompleted(function()
	for _, player in Players:GetPlayers() do
		LoopState.Notify(player, "All the vault money is burned!")
	end
end)

RunService.Heartbeat:Connect(function(dt)
	MachineSystem.Step(dt)
	LoopState.Flush(dt)
end)
