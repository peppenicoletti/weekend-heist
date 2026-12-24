--!strict
-- ClassClient (Agent B, 2026-12-15, record B-2026-12-15-classes; vault note "Classes - Design", sections 3-6): the hideout
-- lobby's CLASSES window. User: the classes UI only in the lobby, in the game's own style (FolkStudUI, like the Robux shop and
-- the skill tree); +1 SLOT keeps a second class, only the selected slot is active and a spin rerolls only that slot; no
-- Fast Rolls, no 2x Luck.
--   * StarterGui/WH_LobbyClasses is built in Edit by FolkStudUI.classes (disabled); the rail's CLASSES tile
--     (WH_LobbyRail.TileCLASSES, FolkStudUI.classesTile) opens it. Child modules: ClassWindow (the window, the spin's
--     presentation, the close rules) and ClassScene (the 3D stage, the avatar on it, the camera, movement and touch controls).
--   * The server decides everything (ReplicatedStorage.ClassRemotes, ServerScriptService ClassService): this client only
--     asks and shows.
--   * Nothing at all in the heist place (Shared/PlaceRole "Heist").
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- (B, 2026-12-17, record B-2026-12-17-update1-gate) UPDATE 1 not released (Shared/ReleaseFlags): no CLASSES window
-- (ServerScriptService/Update1Gate takes it and the rail's CLASSES tile out of StarterGui)
if not (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).Update1 then
	return
end

local okRole, role = pcall(function()
	return (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlaceRole")) :: any).Get()

end)
if okRole and role == "Heist" then
	local g = playerGui:FindFirstChild("WH_LobbyClasses")
	if g and g:IsA("ScreenGui") then
		g.Enabled = false
	end
	return
end

local gui = playerGui:WaitForChild("WH_LobbyClasses", 60)
if not (gui and gui:IsA("ScreenGui")) then
	warn("ClassClient: StarterGui/WH_LobbyClasses is missing: no CLASSES window")
	return
end
local rail = playerGui:WaitForChild("WH_LobbyRail", 60)
local ok, err = pcall(function()
	(require(script:WaitForChild("ClassWindow")) :: any).start(gui, if rail and rail:IsA("ScreenGui") then rail else nil)
end)
if not ok then
	warn("ClassClient: " .. tostring(err))
end
