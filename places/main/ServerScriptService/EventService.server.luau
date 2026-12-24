--!strict
-- EventService (Agent B, 2026-11-16): wires the world events (record B-2026-11-16-world-events): LifeSystem (health, out of
-- the game, game over), EnemySystem (guards, juggernaut) and EventSystem (schedule, rains, loot piles).
-- Remotes (in ReplicatedStorage.Remotes): EventFx (server -> clients, every effect and message of the events) and
-- EventAction (client -> server: "Started" when PLAY is pressed, "Collect" {drop ids}, "PlayAgain" on the game-over
-- screen, "Lobby" from the in-game LOBBY button or the game-over screen's RETURN TO LOBBY: this player goes to another
-- server's lobby, LifeSystem.ToLobby, 2026-11-18). State attributes: ReplicatedStorage.EventState.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- first, before anything yields: LifeSystem loads the characters itself (a player who is out must not respawn)
Players.CharacterAutoLoads = false

local Systems = script.Parent:WaitForChild("Systems")
local LifeSystem = require(Systems:WaitForChild("LifeSystem"))

local stateFolder = Instance.new("Folder")
stateFolder.Name = "EventState"
local fx = Instance.new("RemoteEvent")
fx.Name = "EventFx"
local action = Instance.new("RemoteEvent")
action.Name = "EventAction"

-- (B, 2026-12-17, Christmas update XU-02, record B-2026-12-17-xmas-m1-foundations) the three Inits read the map once (the
-- spawn, the guard doors, the floors): only after ServerScriptService/MapBoot has mounted it (Shared/MapRoot). LifeSystem
-- loads the characters of players who joined meanwhile.
require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapRoot")).Await()
LifeSystem.Init(fx, stateFolder)

local EnemySystem = require(Systems:WaitForChild("EnemySystem"))
local EventSystem = require(Systems:WaitForChild("EventSystem"))
EnemySystem.Init(fx)
EventSystem.Init(fx, stateFolder)
-- extra lives on HARD / IMPOSSIBLE (B, 2026-11-20, record B-2026-11-20-difficulty-balance): a knock-out spends one if left
LifeSystem.SetReviveHook(require(Systems:WaitForChild("DifficultySystem")).TakeLife)

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
fx.Parent = remotes
action.Parent = remotes
stateFolder.Parent = ReplicatedStorage

-- client messages: rate-limited per player
local budget: { [Player]: { n: number, at: number } } = {}
action.OnServerEvent:Connect(function(player: Player, kind: unknown, arg: unknown)
	local now = os.clock()
	local b = budget[player]
	if not b or now - b.at >= 1 then
		b = { n = 0, at = now }
		budget[player] = b
	end
	b.n += 1
	if b.n > 25 then
		return
	end
	if kind == "Started" then
		LifeSystem.MarkStarted(player)
	elseif kind == "Collect" then
		EventSystem.Collect(player, arg)
	elseif kind == "PlayAgain" then
		LifeSystem.PlayAgain(player)
	elseif kind == "Lobby" then
		-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup) Studio only, popup mode: the LOBBY button ends the heist for
		-- good, as the trip's travel save does on Roblox servers (HeistSave collect, MatchFlow.LeftOnPurpose), which Studio
		-- never reaches (it cannot teleport)
		if RunService:IsStudio() then
			local okSave, HeistSave = pcall(require, Systems:WaitForChild("HeistSave"))
			if okSave and type(HeistSave.PopupOnly) == "function" and HeistSave.PopupOnly() then
				pcall(HeistSave.Abandon, player)
			end
		end
		LifeSystem.ToLobby(player)
	elseif kind == "Abandon" then
		-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots) the settings' ABANDON: this player's
		-- saved copy of the heist ends (Systems/HeistSave empties its slot), then the same trip to the lobby
		local okSave, HeistSave = pcall(require, Systems:WaitForChild("HeistSave"))
		if okSave then
			pcall(HeistSave.Abandon, player)
		end
		LifeSystem.ToLobby(player)
	end
end)
Players.PlayerRemoving:Connect(function(p)
	budget[p] = nil
end)

RunService.Heartbeat:Connect(function(dt)
	LifeSystem.Step(dt)
	EnemySystem.Step(dt)
	EventSystem.Step(dt)
end)
