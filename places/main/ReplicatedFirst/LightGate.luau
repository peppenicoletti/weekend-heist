--!strict
-- LightGate (Agent A, 2026-12-10, record A-2026-12-10-lights-loading-priority; user: "le luci non vengono caricate in tutti
-- dispositivi ... capita, devono sempre avere la priorita quando si e in un qualsiasi caricamento, una delle cose primarie da
-- caricare"). Used by MainMenu's goLobby (the lobby) and enterHeist (the casino); started by ReplicatedFirst/WH_LightReady
-- from the first frame.
-- (A, 2026-12-14, record A-2026-12-14-light-where-you-land; user: "anche shred the cash ha lampade ed è al chiuso, non puoi
-- ottenere un buon risultato rimuovendo tutta l'attesa?") no light wait. Measured in Studio Play (LightingStyle Soft, 4 runs,
-- PrintWindow captures): the lamps' light shows 265-320 rendered frames after this client's first frame, wherever the
-- camera and its Focus are (on the lobby from the first frame, on the casino, or moved between them). A light added later
-- shows at once, and once the light is in, a Focus jump of 330 studs and back keeps it. So the wait of 2026-12-10 (the
-- Focus within 100 studs of the destination for 480 frames and 4 s, counted again after every Focus jump and after the
-- lamps' arrival) held the cover for nothing on most paths, and it is gone, with its Focus hold.
-- WARMUP_FRAMES: how many frames since this client's first frame a loading still waits for. 0 = no wait (2026-12-14).
-- The engine's own warm-up needs about 330 (5.5 s at 60 fps, 22 s at 15 fps): with 330, a join's cover would hide it,
-- overlapping the loading, and cost nothing once the client has run that long (a trip, a heist arrival).
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")

local WARMUP_FRAMES = 0

local LightGate = {}

local started = false
local frame = 0

function LightGate.Start()
	if started then
		return
	end
	started = true
	RunService:BindToRenderStep("WH_LightGate", Enum.RenderPriority.Last.Value, function()
		frame += 1
	end)
end

-- the light is in: this client has rendered WARMUP_FRAMES frames (the place `_at` no longer matters, see above)
function LightGate.Ready(_at: Vector3?): boolean
	return frame >= WARMUP_FRAMES
end

-- under a cover: returns once Ready (at once with WARMUP_FRAMES 0), or after maxSeconds; onStep runs every frame meanwhile
function LightGate.Wait(at: Vector3?, maxSeconds: number, onStep: (() -> ())?): boolean
	LightGate.Start()
	local t0, f0 = os.clock(), frame
	while not LightGate.Ready(at) and os.clock() - t0 < maxSeconds do
		RunService.RenderStepped:Wait()
		if onStep then
			onStep()
		end
	end
	local ok = LightGate.Ready(at)
	-- for tests: how long the last wait held the cover
	ReplicatedFirst:SetAttribute("WH_LightGateLast", string.format("%.1f s, %d frames, %s", os.clock() - t0, frame - f0, if ok then "lit" else "timeout"))
	return ok
end

return LightGate
