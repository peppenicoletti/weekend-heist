--!strict
-- LobbyPadMarker (Agent A, 2026-11-29, record A-2026-11-29-tutorial-pad-highlight; vault note "Weekend Heist - Tutorial",
-- ## Lobby guide). User 2026-11-29: "per il tutorial puoi evidenziare in un altra maniera l'entrare nella piattaforma per
-- fare la partita?". From the before/options mockups the user chose "a + c aggiungendo la scritta di c in a", and the
-- floating arrows kept (green at first; then "mi sa che il colore blu era meglio": the guide's blue, Lobby.Color).
-- On this client only, the lobby guide's pad (TutorialClient picks it) gets:
--   * a glowing zone: walls rising from the pad's edges, fading upward and breathing, with a neon line at their foot;
--   * a "GO HERE!" pill on top of the pad's counter label ("0/4 STEP ON TO START") and a double chevron under that
--     label, pointing down into the zone, both bobbing: one column over the pad, with each piece in free space (seen
--     from the spawn, 2026-11-29). Their BillboardGuis live in PlayerGui: MainMenu turns off every BillboardGui added
--     under Workspace while InMenu, and the lobby keeps InMenu on;
--   * while the pad is off screen, the same pill at the screen's edge with three big chevrons pointing toward it, lit
--     in turn toward the pad and pulsing (user: "deve essere piu insistente anche quando guarda da altri lati", "piu
--     denso piu frecce"; the floating arrows are denser too, TutorialConfig.Lobby.Marker.Arrows).
-- TutorialClient calls Marker.update(padModel or nil, dt) every frame. Settings: TutorialConfig.Lobby.Color / .Marker.
-- Reduce effects (player attribute ReduceEffects) keeps every cue but stops the motion.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("TutorialConfig")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any
local Lobby = Config.Lobby
local C = Lobby.Marker
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local CHEVRON = Config.Guide.Arrow -- a bold chevron, white with a black outline, tip up: tinted
local FONT = Font.new("rbxasset://fonts/families/FredokaOne.json")
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local TINT: Color3 = Lobby.Color

local Marker = {}

local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true
end
local function wave(t: number, speed: number): number
	return 0.5 + 0.5 * math.sin(t * speed)
end
local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(class)
	for k, v in props do
		(inst :: any)[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end
local function quiet(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
end

-- ===== the glowing zone (parts under the camera: local only) =====
local zone = new("Model", { Name = "WH_LobbyPadZone" })
local fills: { Frame } = {}
type Side = { wall: BasePart, line: BasePart }
local sides: { Side } = {}
for i = 1, 4 do
	local wall = new("Part", { Name = "Wall" .. i, Transparency = 1, Size = Vector3.new(1, 1, 0.05) }, zone)
	quiet(wall)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local sg = new("SurfaceGui", { Face = face, LightInfluence = 0, Brightness = C.WallBrightness, CanvasSize = Vector2.new(256, 128) }, wall)
		local f = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = TINT, BorderSizePixel = 0 }, sg)
		new("UIGradient", {
			Rotation = 90, -- solid at the foot, gone at the top
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.55, 0.75),
				NumberSequenceKeypoint.new(1, 0.15),
			}),
		}, f)
		table.insert(fills, f)
	end
	local line = new("Part", { Name = "Line" .. i, Material = Enum.Material.Neon, Color = TINT, Size = Vector3.new(1, 0.25, 0.3) }, zone)
	quiet(line)
	sides[i] = { wall = wall, line = line }
end

-- ===== "GO HERE!" over the pad's counter label, the double chevron under it =====
local anchor = new("Attachment", { Name = "WH_LobbyPadMarker" }) -- the chevrons' centre
local pillAnchor = new("Attachment", { Name = "WH_LobbyPadPill" }) -- the pill's foot
local function pillOf(parent: Instance, props: { [string]: any }): (Frame, TextLabel, UIStroke, UIStroke)
	local pill = new("Frame", props, parent)
	pill.Name = "Pill"
	pill.BackgroundColor3 = C.Pill
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, pill)
	local edge = new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, pill)
	local text = new("TextLabel", {
		Name = "Text", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), FontFace = FONT, Text = C.Text,
		TextScaled = true, TextColor3 = WHITE,
	}, pill)
	new("UIPadding", { PaddingTop = UDim.new(0.16, 0), PaddingBottom = UDim.new(0.16, 0), PaddingLeft = UDim.new(0.08, 0), PaddingRight = UDim.new(0.08, 0) }, text)
	local ink = new("UIStroke", { Thickness = 2, Color = BLACK }, text)
	return pill, text, edge, ink
end
local pillBoard = new("BillboardGui", {
	Name = "WH_LobbyPadPill", Adornee = pillAnchor, AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 400,
	ResetOnSpawn = false, Size = C.PillSize, SizeOffset = Vector2.new(0, 0.5), Enabled = false, -- its foot on the anchor
}, playerGui)
local pillBob = new("Frame", { Name = "Bob", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, pillBoard)
local pill, pillText, pillEdge, pillInk = pillOf(pillBob, { Size = UDim2.fromScale(1, 1) })
local board = new("BillboardGui", {
	Name = "WH_LobbyPadMarker", Adornee = anchor, AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 400,
	ResetOnSpawn = false, Size = C.ChevronSize, Enabled = false,
}, playerGui)
local bob = new("Frame", { Name = "Bob", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, board)
local chevrons: { ImageLabel } = {}
for i, y in { 0, 0.42 } do
	chevrons[i] = new("ImageLabel", {
		Name = "Chevron" .. i, BackgroundTransparency = 1, Image = CHEVRON, ImageColor3 = TINT, Rotation = 180,
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, y), Size = UDim2.fromScale(1, 0.58),
	}, bob)
end

-- ===== the pointer at the screen's edge =====
local screen = new("ScreenGui", {
	Name = "WH_LobbyPadPointer", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 12, Enabled = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)
local edgePill, _, edgePillEdge, edgePillInk = pillOf(screen, { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(170, 54) })
local edgeArrows: { ImageLabel } = {} -- 1 at the screen's edge, 3 the innermost
for i = 1, 3 do
	edgeArrows[i] = new("ImageLabel", {
		Name = "Arrow" .. i, BackgroundTransparency = 1, Image = CHEVRON, ImageColor3 = TINT, AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(66, 60),
	}, screen)
end

-- ===== showing it =====
local shownModel: Instance? = nil
local shownPad: BasePart? = nil
local boardAlpha = -1
local edgeOn = false
local pillOver = Vector3.zero
local modeGui: BillboardGui? = nil
local pillRaised: boolean? = nil
local windowAt = 0
local windowOpen = false

local function place(model: Instance, pad: BasePart)
	local W = pad.Size.X + 2 * C.Border
	local D = pad.Size.Z + 2 * C.Border
	local H = C.WallHeight
	local foot = pad.Size.Y / 2 + 0.1
	local spec = {
		{ CFrame.new(0, 0, D / 2), W },
		{ CFrame.new(0, 0, -D / 2), W },
		{ CFrame.new(W / 2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), D },
		{ CFrame.new(-W / 2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), D },
	}
	for i, s in spec do
		local at = pad.CFrame * s[1]
		sides[i].wall.Size = Vector3.new(s[2], H, 0.05)
		sides[i].wall.CFrame = at * CFrame.new(0, foot + H / 2, 0)
		sides[i].line.Size = Vector3.new(s[2] + 0.3, 0.25, 0.3)
		sides[i].line.CFrame = at * CFrame.new(0, foot + 0.02, 0)
	end
	anchor.Parent = workspace.Terrain
	anchor.WorldPosition = pad.Position + Vector3.new(0, pad.Size.Y / 2 + C.ChevronHeight, 0)
	-- the pill stands on the pad's counter label (LobbyService's Counter part carries it; pads 2-3 have it off centre)
	local counter = model:FindFirstChild("Counter")
	pillOver = if counter and counter:IsA("BasePart") then counter.Position else pad.Position + Vector3.new(0, 9, 0)
	local mode = counter and counter:FindFirstChild("ModeGui")
	modeGui = if mode and mode:IsA("BillboardGui") then mode else nil
	pillRaised = nil
	pillAnchor.Parent = workspace.Terrain
	zone.Parent = workspace.CurrentCamera
end
-- the pill's height: over the counter label, or over the crew's mode line too while LobbyService shows it
local function pillHeight()
	local raised = modeGui ~= nil and modeGui.Enabled
	if raised ~= pillRaised then
		pillRaised = raised
		pillAnchor.WorldPosition = pillOver + Vector3.new(0, C.PillAbove + (if raised then C.ModeLift else 0), 0)
	end
end

local function hide()
	if shownModel == nil and not board.Enabled and not pillBoard.Enabled and not screen.Enabled then
		return
	end
	shownModel, shownPad = nil, nil
	zone.Parent = nil
	anchor.Parent = nil
	pillAnchor.Parent = nil
	board.Enabled = false
	pillBoard.Enabled = false
	screen.Enabled = false
	edgeOn = false
	boardAlpha = -1
end

local function setBoardAlpha(a: number)
	if math.abs(a - boardAlpha) < 0.01 then
		return
	end
	boardAlpha = a
	local tr = 1 - a
	pill.BackgroundTransparency = tr
	pillText.TextTransparency = tr
	pillEdge.Transparency = tr
	pillInk.Transparency = tr
	board.Enabled = a > 0.01
	pillBoard.Enabled = a > 0.01
end

-- is a window open (TutorialConfig.Lobby.Marker.WindowOrders)? Looked at five times a second
local function windowUp(): boolean
	local now = os.clock()
	if now - windowAt > 0.2 then
		windowAt = now
		windowOpen = false
		-- (A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button) a window in the WindowOrders range that is one of the
		-- kit's lobby or upgrade windows (attribute FolkStud): WH_PassSpotCards (35, the pass cards' screen) is on all the
		-- time and hid the edge pointer for good
		local r = C.WindowOrders
		if r then
			for _, g in playerGui:GetChildren() do
				if g:IsA("ScreenGui") and g.Enabled and g.DisplayOrder >= r[1] and g.DisplayOrder <= r[2] then
					local kind = g:GetAttribute("FolkStud")
					if kind == "lobby" or kind == "upgrade" then
						windowOpen = true
						break
					end
				end
			end
		end
	end
	return windowOpen
end

-- where the pointer sits: on the screen's edge (inside margins that keep it off the side rail and the top banner),
-- along the direction of the pad seen from the camera
local function edgePlace(p: Vector3, t: number, still: boolean)
	local cam = workspace.CurrentCamera
	local view = cam.ViewportSize
	local s = Device.hudScale()
	local rel = cam.CFrame:PointToObjectSpace(p)
	local d = Vector2.new(rel.X, -rel.Y)
	if rel.Z > 0 then -- behind the camera: mostly to the side the pad is on
		d = Vector2.new(if math.abs(rel.X) < 0.5 then 1 else rel.X, -rel.Y * 0.3)
	end
	d = if d.Magnitude > 1e-3 then d.Unit else Vector2.new(0, 1)
	local left, right = 180 * s, view.X - 64 * s -- (left: clear of the lobby's side rail, about 140 * s wide)
	local top, bottom = 120 * s, view.Y - 70 * s
	local c = view / 2
	local k = math.huge
	if d.X > 1e-3 then
		k = math.min(k, (right - c.X) / d.X)
	elseif d.X < -1e-3 then
		k = math.min(k, (left - c.X) / d.X)
	end
	if d.Y > 1e-3 then
		k = math.min(k, (bottom - c.Y) / d.Y)
	elseif d.Y < -1e-3 then
		k = math.min(k, (top - c.Y) / d.Y)
	end
	local e = c + d * k
	local rot = math.deg(math.atan2(d.X, -d.Y)) -- the image's tip is up
	local pulse = if still then 1 else 1 + 0.1 * wave(t, 8)
	local step = 30 * s -- between two chevrons
	local run = if still then 0 else (t * 2.4) % 1 -- the light runs from the innermost chevron to the edge, toward the pad
	for i, img in edgeArrows do
		local at = e - d * (step * (i - 1))
		img.Position = UDim2.fromOffset(at.X, at.Y)
		img.Rotation = rot
		img.Size = UDim2.fromOffset(66 * s * pulse, 60 * s * pulse)
		img.ImageTransparency = if still then 0 else 0.65 * ((run - (3 - i) / 3) % 1)
	end
	local w, h = 170 * s, 54 * s
	local q = e - d * (step * 2 + math.abs(d.X) * (w / 2 + 38 * s) + math.abs(d.Y) * (h / 2 + 34 * s)) -- the pill clear of the arrows
	q = Vector2.new(math.clamp(q.X, w / 2 + 8, view.X - w / 2 - 8), math.clamp(q.Y, h / 2 + 8, view.Y - h / 2 - 8))
	edgePill.Position = UDim2.fromOffset(q.X, q.Y)
	edgePill.Size = UDim2.fromOffset(w, h)
	edgePillEdge.Thickness = 3.5 * s
	edgePillInk.Thickness = 2.5 * s
end

-- (A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button) the lobby's PLAY button: the zone flashes and the
-- chevrons light up and bounce harder for a second (TutorialClient calls this with the arrows' pulse)
local PULSE_SECONDS = 1
local pulseAt = -math.huge
function Marker.pulse()
	pulseAt = os.clock()
end

-- every frame: the pad model to mark (TutorialClient's lobby pick) or nil
function Marker.update(model: Instance?, dt: number)
	local pad = if model then model:FindFirstChild("Pad") else nil
	if not C or C.Enabled == false or not pad or not pad:IsA("BasePart") then
		hide()
		return
	end
	if model ~= shownModel or pad ~= shownPad then
		shownModel, shownPad = model, pad
		place(model :: Instance, pad)
	end
	pillHeight()
	local t = os.clock()
	local still = reduced()
	-- the zone breathes
	local w = if still then 1 else wave(t, 3.2)
	local pk = math.clamp(1 - (t - pulseAt) / PULSE_SECONDS, 0, 1) -- (2026-12-10) a PLAY press: 1, fading to 0
	local tr = 0.35 * (1 - w) * (1 - pk)
	for _, f in fills do
		f.BackgroundTransparency = tr
	end
	-- the pill and chevrons: bobbing, the two chevrons lit in turn (falling toward the pad); hidden near the camera
	local cam = workspace.CurrentCamera
	local dist = (cam.CFrame.Position - anchor.WorldPosition).Magnitude
	local near, far = C.FadeNear[1], C.FadeNear[2]
	setBoardAlpha(math.clamp((dist - near) / (far - near), 0, 1))
	if board.Enabled then
		local b = if still then 0 else wave(t, 5 + 5 * pk)
		bob.Position = UDim2.fromScale(0, (0.1 + 0.22 * pk) * b)
		pillBob.Position = UDim2.fromScale(0, -(0.1 + 0.1 * pk) * b)
		local c = if still then 0.5 else wave(t, 6)
		chevrons[1].ImageTransparency = 1 - boardAlpha * math.min(1, 0.55 + 0.45 * c + pk)
		chevrons[2].ImageTransparency = 1 - boardAlpha * math.min(1, 0.55 + 0.45 * (1 - c) + pk)
		local px = pillBoard.AbsoluteSize.Y
		pillEdge.Thickness = math.clamp(px * 0.07, 2, 6)
		pillInk.Thickness = math.clamp(px * 0.05, 1.5, 4)
	end
	-- off screen: the pointer at the edge (a little hysteresis, so it does not flicker at the border)
	if C.Edge ~= false then -- (the chevrons' anchor decides: it is over the pad itself)
		local view = cam.ViewportSize
		local p = anchor.WorldPosition
		local v = cam:WorldToViewportPoint(p)
		local m = if edgeOn then 60 else 20
		local inside = v.Z > 0 and v.X > m and v.X < view.X - m and v.Y > m and v.Y < view.Y - m
		edgeOn = not inside
		local show = edgeOn and not windowUp() -- (a window covers the pill but not the arrow: off while one is open)
		if show then
			edgePlace(p, t, still)
		end
		screen.Enabled = show
	end
end

return Marker
