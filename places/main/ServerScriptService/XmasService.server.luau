--!strict
-- XmasService (Agent B, 2026-12-17, Christmas update XU-04, record B-2026-12-17-xmas-m1-foundations): starts
-- Systems/XmasMatch once ServerScriptService/MapBoot has mounted the map and published the mode. Nothing without
-- ReleaseFlags.Update1, nothing in the casino mode.
-- (B, 2026-12-20, record B-2026-12-20-xmas-build) on every server first (lobby and match): Systems/XmasTicket (the daily
-- ticket's attributes and give-backs at the load) and Systems/XmasCrates (the CHRISTMAS CRATE server and XmasRemotes).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

if not require(Shared:WaitForChild("ReleaseFlags")).Update1 then
	return
end
local Systems = script.Parent:WaitForChild("Systems")
require(Systems:WaitForChild("XmasTicket")).Start() -- (B, 2026-12-20)
require(Systems:WaitForChild("XmasCrates")).Start() -- (B, 2026-12-20)
require(Shared:WaitForChild("MapRoot")).Await()
require(script.Parent:WaitForChild("Systems"):WaitForChild("XmasMatch")).Start()
