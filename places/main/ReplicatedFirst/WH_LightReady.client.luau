--!strict
-- WH_LightReady (Agent A, 2026-11-26, record A-2026-11-26-looted-yields-light; user: "la luce deve essere sempre caricata
-- appena entro, nonostante quante animazioni o cutscene skippate", then "fai in modo che non si puo skippare niente finche
-- la luce e caricata"). Measured in Studio: a map lamp's light shows only some 4 s after the lamp streams in, whatever the
-- camera or its Focus does (a lobby reached sooner after skips stayed dark; at a low frame rate, or with Studio minimised,
-- much longer). This sets the ReplicatedFirst attribute WH_LightReady once the map's lamps have all been in for
-- READY_SECONDS and READY_FRAMES. Until then nothing can be skipped (MainMenu's vault intro, IntroCutscene's SKIP) and
-- MainMenu's covers stay up. MAX_WAIT from the start caps it.
-- (A, 2026-11-28, record A-2026-11-28-detailed-funnels-light-first; user: "la luce sia in lobby che in partita sia una delle
-- prime cose che vengono sempre caricate, anche se non si e ancora col personaggio all interno della mappa") The lamps are
-- the two always-loaded models Workspace.Lobby.Lights and Workspace.Casino.Map.Lights (ModelStreamingMode Persistent: sent
-- right after the join, wherever the character is, never streamed out). Only their lights count here now: the other map
-- lights (on big models that stream with the area) kept pushing the ready moment back (25.8 s in Studio, with every lamp
-- already in at 7.4 s). WH_LightReadyAt = time() when it was set (for tests).
local RunService = game:GetService("RunService")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
-- (A, 2026-12-10, record A-2026-12-10-lights-loading-priority) LightGate follows the camera's Focus from the first frame: the
-- engine lights only around it, so the loadings (MainMenu goLobby / enterHeist) wait on LightGate at their destination. This
-- attribute stays the first-light gate for the skips.
require(script.Parent:WaitForChild("LightGate")).Start()

local READY_SECONDS = 6 -- (second measure: 150 frames were not always enough; the light came at 140-340 frames)
local READY_FRAMES = 360
local MAX_WAIT = 30

local t0 = os.clock()
local frame, lastFrame, lastAt, seen = 0, 0, os.clock(), 0
-- a light inside Workspace.Lobby.Lights or Workspace.Casino.Map.Lights
local function isLamp(d: Instance): boolean
	if not d:IsA("Light") then
		return false
	end
	local a = d.Parent
	while a and a ~= workspace do
		if a.Name == "Lights" then
			local p = a.Parent
			if p and p.Name == "Lobby" and p.Parent == workspace then
				return true
			end
			local casino = p and p.Parent
			if p and p.Name == "Map" and casino and casino.Name == "Casino" and casino.Parent == workspace then
				return true
			end
		end
		a = a.Parent
	end
	return false
end
local added = workspace.DescendantAdded:Connect(function(d)
	if isLamp(d) then
		seen += 1
		lastAt, lastFrame = os.clock(), frame
	end
end)
for _, d in workspace:GetDescendants() do
	if isLamp(d) then
		seen += 1
	end
end
local conn: RBXScriptConnection
conn = RunService.RenderStepped:Connect(function()
	frame += 1
	local now = os.clock()
	if (seen > 0 and now - lastAt >= READY_SECONDS and frame - lastFrame >= READY_FRAMES) or now - t0 >= MAX_WAIT then
		ReplicatedFirst:SetAttribute("WH_LightReadyAt", time())
		ReplicatedFirst:SetAttribute("WH_LightReady", true)
		conn:Disconnect()
		added:Disconnect()
	end
end)
