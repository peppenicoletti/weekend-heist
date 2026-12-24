--!strict
-- TutorialService (Agent A, 2026-11-18, record A-2026-11-18-tutorial-missions): starts Systems/TutorialSystem (the first
-- heist's tutorial) and makes its remote, Remotes/Tutorial: client -> server "Skip"; server -> client "Done".

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TutorialSystem = require(script.Parent:WaitForChild("Systems"):WaitForChild("TutorialSystem"))

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local remote = Instance.new("RemoteEvent")
remote.Name = "Tutorial"
remote.Parent = remotes

TutorialSystem.Start(remote)
