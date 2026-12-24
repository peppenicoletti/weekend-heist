--!strict
-- UpgradeMachineService (Agent A, 2026-11-14): when the UPGRADE machine (Workspace.Casino.UpgradeMachine) plays its
-- confirmation. Rule (user): a player's Upgrade window session ends with the confirmation only if at least one purchase
-- was confirmed by the server AND that window was closed, in either order; several purchases in one session give one
-- confirmation; opening and closing without buying, or failed purchases, give none. Every player sees it (user).
-- Remote ReplicatedStorage.Remotes.UpgradeMachine:
--   client -> server  ("Window", open)   this player's Upgrade window (PlayerGui.FolkUpgrade) opened or closed
--   server -> clients ("Confirm", userId) play the confirmation (StarterPlayerScripts.UpgradeMachine)
-- A confirmed purchase is the player's UpgradeCount attribute (LoopState) going up: the purchase logic is not touched.
-- Remote events from one client arrive in order, so a purchase sent before the close is already counted when the close
-- arrives; a purchase that is still on its way within GRACE seconds after the close also counts for that session.
-- Confirmations close together (other players) never queue up: at most one waits for the current one to finish.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GRACE = 3.0 -- s after a close in which a purchase still in flight belongs to that session
local LENGTH = 2.4 -- s, the confirmation's length on the clients (a new one waits for it)

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local remote = Instance.new("RemoteEvent")
remote.Name = "UpgradeMachine"
remote.Parent = remotes

type Session = { Open: boolean, Start: number, ClosedAt: number? }
local sessions: { [Player]: Session } = {}
local lastConfirm = -math.huge
local waiting = false

local function count(player: Player): number
	local n = player:GetAttribute("UpgradeCount")
	return if typeof(n) == "number" then n else 0
end

local function confirm(player: Player)
	local now = os.clock()
	local left = LENGTH - (now - lastConfirm)
	if left <= 0 then
		lastConfirm = now
		remote:FireAllClients("Confirm", player.UserId)
	elseif not waiting then
		-- one is playing: this one follows it, later ones in the meantime merge into it
		waiting = true
		task.delay(left, function()
			waiting = false
			lastConfirm = os.clock()
			remote:FireAllClients("Confirm", player.UserId)
		end)
	end
end

remote.OnServerEvent:Connect(function(player: Player, kind: unknown, open: unknown)
	if kind ~= "Window" or typeof(open) ~= "boolean" then
		return
	end
	local s = sessions[player]
	if open then
		sessions[player] = { Open = true, Start = count(player), ClosedAt = nil }
	elseif s and s.Open then
		s.Open = false
		if count(player) > s.Start then
			sessions[player] = nil
			confirm(player)
		else
			s.ClosedAt = os.clock() -- nothing confirmed yet: a purchase may still be on its way
		end
	end
end)

local function watch(player: Player)
	player:GetAttributeChangedSignal("UpgradeCount"):Connect(function()
		local s = sessions[player]
		if s and not s.Open and s.ClosedAt and os.clock() - s.ClosedAt <= GRACE and count(player) > s.Start then
			sessions[player] = nil
			confirm(player)
		end
	end)
end
for _, p in Players:GetPlayers() do
	watch(p)
end
Players.PlayerAdded:Connect(watch)
Players.PlayerRemoving:Connect(function(player)
	sessions[player] = nil
end)
