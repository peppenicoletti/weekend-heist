--!strict
-- EventService (Agent B, 2026-11-16): wires the world events (record B-2026-11-16-world-events): LifeSystem (health, out of
-- the game, game over), EnemySystem (guards, juggernaut) and EventSystem (schedule, rains, loot piles).
-- Remotes (in ReplicatedStorage.Remotes): EventFx (server -> clients, every effect and message of the events) and
-- EventAction (client -> server: "Started" when PLAY is pressed, "Collect" {drop ids}, "PlayAgain" on the game-over
-- screen). State attributes: ReplicatedStorage.EventState.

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

LifeSystem.Init(fx, stateFolder)

local EnemySystem = require(Systems:WaitForChild("EnemySystem"))
local EventSystem = require(Systems:WaitForChild("EventSystem"))
EnemySystem.Init(fx)
EventSystem.Init(fx, stateFolder)

local remotes = ReplicatedStorage:WaitForChild("Remotes")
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
