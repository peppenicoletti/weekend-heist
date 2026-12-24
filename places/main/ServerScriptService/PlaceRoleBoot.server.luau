--!strict
-- PlaceRoleBoot (Agent B, 2026-11-30, record B-2026-11-30-two-places): what each place keeps of the one file
-- (ReplicatedStorage/Shared/PlaceRole). Publishes the role as the ReplicatedStorage attribute PlaceRole.
--   * Lobby place: the casino leaves the world once the server scripts have started. They take their references at start
--     (Main makes ReplicatedStorage.Remotes only after the casino is there), so the casino is parked in ServerStorage
--     (WH_ParkedMap), not destroyed: the heist systems stay idle and nothing errors, and no client ever loads it.
--   * Heist place: a server that is not a crew's match server (there should be none: the heist place is reached by
--     teleport only) sends its players to the lobby place.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local PlaceRole = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlaceRole"))

local PARK_WAIT = 60 -- s at most for Main's start (ReplicatedStorage.Remotes)
local SETTLE = 1 -- s more for the other scripts' starts (they find the casino at once)

local role = PlaceRole.Get()
ReplicatedStorage:SetAttribute("PlaceRole", role)

if role == "Lobby" then
	ReplicatedStorage:WaitForChild("Remotes", PARK_WAIT)
	task.wait(SETTLE)
	local casino = workspace:FindFirstChild("Casino")
	if casino then
		local park = Instance.new("Folder")
		park.Name = "WH_ParkedMap"
		park.Parent = ServerStorage
		casino.Parent = park
		print("[PlaceRole] lobby place: the casino is parked")
	end
elseif role == "Heist" then
	local Systems = script.Parent:WaitForChild("Systems")
	local MatchFlow = require(Systems:WaitForChild("MatchFlow"))
	if not MatchFlow.IsMatchServer() then
		local LoopState = require(Systems:WaitForChild("LoopState"))
		local sent: { [Player]: boolean } = {}
		local function away(p: Player)
			if sent[p] then
				return
			end
			sent[p] = true
			LoopState.Notify(p, "This server is for crews only: taking you to the lobby", "info")
			task.wait(2)
			if p.Parent and not MatchFlow.SendToLobby({ p }, nil) and p.Parent and MatchFlow.CanTeleport() then
				p:Kick("Couldn't reach the lobby: please join the game again")
			end
		end
		Players.PlayerAdded:Connect(away)
		Players.PlayerRemoving:Connect(function(p)
			sent[p] = nil
		end)
		for _, p in Players:GetPlayers() do
			task.spawn(away, p)
		end
	end
end
