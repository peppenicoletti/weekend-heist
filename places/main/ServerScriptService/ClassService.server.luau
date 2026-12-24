--!strict
-- ClassService (Agent B, 2026-12-15, record B-2026-12-15-classes; vault "00 Projects/Weekend Heist/Classes - Design"):
-- the CLASSES' remotes and wiring; the rules are Systems/ClassSystem.
--   * Makes ReplicatedStorage.ClassRemotes at start (never saved in the place): RemoteFunction ClassRequest
--     (InvokeServer(action, args) -> { ok, err?, state?, result? }) and RemoteEvent ClassState (pushes "State" / "Result").
--   * PlayerData.OnLoaded -> ClassSystem.Loaded (the Class / ClassTier attributes, in the lobby AND in a heist: the perks
--     follow the active class everywhere; the window itself answers only in the lobby).
--   * PlayerData.Start stays with TalentService (it connects the gem listener first).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- (B, 2026-12-17, record B-2026-12-17-update1-gate) UPDATE 1 not released (Shared/ReleaseFlags.Update1 false: every live
-- server until the update's publish): no ClassRemotes, no Class / ClassTier attributes, no perks, no spins
if not (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).Update1 then
	local staleRemotes = ReplicatedStorage:FindFirstChild("ClassRemotes")
	if staleRemotes then
		staleRemotes:Destroy()
	end
	return
end

local Systems = script.Parent:WaitForChild("Systems")
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local ClassSystem = require(Systems:WaitForChild("ClassSystem"))

local stale = ReplicatedStorage:FindFirstChild("ClassRemotes")
if stale then
	stale:Destroy() -- (a copy left in the place by a test would carry no handler)
end
local folder = Instance.new("Folder")
folder.Name = "ClassRemotes"
local request = Instance.new("RemoteFunction")
request.Name = "ClassRequest"
request.Parent = folder
local statePush = Instance.new("RemoteEvent")
statePush.Name = "ClassState"
statePush.Parent = folder

ClassSystem.Init(request, statePush)
request.OnServerInvoke = function(player: Player, action: unknown, args: unknown)
	return ClassSystem.Request(player, action, args)
end
folder.Parent = ReplicatedStorage -- parented last: a client that finds it finds it answering

PlayerData.OnLoaded(ClassSystem.Loaded)
Players.PlayerAdded:Connect(ClassSystem.Added)
for _, p in Players:GetPlayers() do
	task.spawn(ClassSystem.Added, p)
end
Players.PlayerRemoving:Connect(ClassSystem.Forget)
