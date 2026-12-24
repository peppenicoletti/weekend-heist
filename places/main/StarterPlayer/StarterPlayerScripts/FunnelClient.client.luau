--!strict
-- FunnelClient (Agent A, 2026-11-28, record A-2026-11-28-detailed-funnels-light-first; vault note "Weekend Heist -
-- Analytics"): tells ServerScriptService/FunnelService the three onboarding moments only this client sees. The server
-- checks each one against its own state and logs it once. Nothing here changes the game.
--   * Loaded: the game finished loading (game.Loaded).
--   * LobbyReached: the lobby HUD (PlayerGui.WH_LobbyRail) is on, InLobby is set and the camera follows the character,
--     for 1 s in a row (MainMenu has handed over from the vault intro).
--   * ChooseShown: the pad leader's choice window opened (Remotes/Lobby "Choose").
-- On a match server only Loaded is sent (the server ignores it there).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local funnel = remotes:WaitForChild("Funnel", math.huge)
if not funnel:IsA("RemoteEvent") then
	return
end
local function send(stepName: string)
	(funnel :: RemoteEvent):FireServer(stepName)
end

task.spawn(function()
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	send("Loaded")
end)

if ReplicatedStorage:GetAttribute("ServerKind") == "Match" then
	return
end

task.spawn(function()
	local playerGui = player:WaitForChild("PlayerGui")
	local since: number? = nil
	while true do
		task.wait(0.25)
		local rail = playerGui:FindFirstChild("WH_LobbyRail")
		local camera = workspace.CurrentCamera
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local ok = player:GetAttribute("InLobby") == true
			and rail ~= nil and rail:IsA("ScreenGui") and rail.Enabled
			and camera ~= nil and camera.CameraType == Enum.CameraType.Custom
			and humanoid ~= nil and camera.CameraSubject == humanoid
		if ok then
			local t = since or os.clock()
			since = t
			if os.clock() - t >= 1 then
				send("LobbyReached")
				return
			end
		else
			since = nil
		end
	end
end)

task.spawn(function()
	local lobby = remotes:WaitForChild("Lobby", math.huge)
	if not lobby:IsA("RemoteEvent") then
		return
	end
	local sent = false
	lobby.OnClientEvent:Connect(function(kind: unknown)
		if kind == "Choose" and not sent then
			sent = true
			send("ChooseShown")
		end
	end)
end)
