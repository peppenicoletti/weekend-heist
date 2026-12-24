--!strict
-- (A, 2026-12-22, record A-2026-12-22-gameplay-feel-build; vault "Weekend Heist - Gameplay Feel Study 2026-12"; user: "parti
-- pure le 3") the switches of the gameplay feel ideas. One per idea, so each can be tried and published alone.
--   GrabFeel        pickup thud per tool, build-up to a full load, touch (MountainGrab/GrabFeel)
--   MountainLayouts another mountain every match, gold veins and golden bundles (VaultSystem/MountainLayouts, MountainGlints)
--   Avalanches      avalanches the players cause, prototype (ServerScriptService/AvalancheService, AvalancheView)
-- LIVE = false: off on live servers and in Studio too. In Studio an idea is on while ReplicatedStorage has its attribute
-- (DevGrabFeel, DevMountainLayouts, DevAvalanches) = true, set in Edit before Play and removed after. Turn a LIVE on only
-- on the user's OK.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LIVE = {
	GrabFeel = false,
	MountainLayouts = false,
	Avalanches = false,
}

local function on(live: boolean, attribute: string): boolean
	return live or (RunService:IsStudio() and ReplicatedStorage:GetAttribute(attribute) == true)
end

return {
	LIVE = LIVE,
	GrabFeel = on(LIVE.GrabFeel, "DevGrabFeel"),
	MountainLayouts = on(LIVE.MountainLayouts, "DevMountainLayouts"),
	Avalanches = on(LIVE.Avalanches, "DevAvalanches"),
}
