--!strict
-- BlackMarketService (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): makes Remotes/BlackMarket and wires
-- Systems/GearSystem (the Black Market's EQUIPMENT: unlocks bought with gems, saved in PlayerData). PlayerData itself is
-- started by TalentService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local PlayerData = require(Systems.PlayerData)
local GearSystem = require(Systems.GearSystem)

local remote = Instance.new("RemoteEvent")
remote.Name = "BlackMarket"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)
GearSystem.Init(remote)

PlayerData.OnLoaded(function(player: Player)
	GearSystem.Publish(player)
end)
-- Studio: DevAllGear can be switched while testing
ReplicatedStorage:GetAttributeChangedSignal("DevAllGear"):Connect(function()
	for _, p in Players:GetPlayers() do
		GearSystem.Publish(p)
	end
end)
remote.OnServerEvent:Connect(function(player: Player, action: unknown, id: unknown)
	GearSystem.Request(player, action, id)
end)
Players.PlayerRemoving:Connect(GearSystem.Forget)
