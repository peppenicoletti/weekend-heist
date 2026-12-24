--!strict
-- TutorialGuide (Agent A, 2026-11-18/19, record A-2026-11-18-tutorial-highlights-trail; vault note "Weekend Heist -
-- Tutorial"): the tutorial's guidance on this client. TutorialClient calls Guide.update(view, dt) every frame.
-- User 2026-11-19 (second round): better, more noticeable highlights; the arrow at chest height and clearer, like other
-- games' tutorials; the furnace's spot in front of it; the button to press spotlit with everything else dimmed; very
-- easy to follow for every kind of player.
--   * Arrows: bold chevrons floating at chest height from just ahead of the player to the target's Goal. Each always
--     faces the camera and is turned on screen to point along the way (a ribbon seen in first person lies almost edge-on
--     and smears). The way runs straight when it is clear and bends only around obstacles (PathfindingService waypoints,
--     simplified by sphere casts; recomputed when the target changes, when the way gets blocked and every few seconds
--     while walking). The arrows march toward the target. They go once the player is there (Arrive / Zone).
--   * Spot to reach: a rippling ring on the floor, a tall light pillar and sparkles at the Goal.
--   * Highlights on the step's targets (TutorialConfig.Targets[..].Highlight, paths under Workspace.Casino or from
--     Workspace when they start with "Workspace."): a pulsing
--     warm-white fill and a white outline, seen through walls on the way, soft and occluded once there.
--   * Spotlight (the upgrade step): the screen is dimmed except the button to press, which gets a gold ring, a ripple, a
--     light sweep, a tapping hand and a caption: the UPGRADES button, then the TOOL tab, then the upgrade's row. Inside
--     the window the dimmed area swallows clicks for SpotBlockSeconds, so a stray click buys nothing else.
--   * A cue under the crosshair at the mountain in the first mission ("CLICK THE CASH!").
-- (2026-11-29, record A-2026-11-29-tutorial-pad-highlight) a target may set Color (its arrows' tint: the lobby's
-- TutorialConfig.Lobby.Color), NoGoal (no ring, pillar or sparkles: the lobby pads have their own marker, TutorialClient/LobbyPadMarker) and
-- ArrowStop (studs before the goal where the arrows have faded out: the lobby pad's glowing wall), and its own
-- ArrowSpacing / ArrowCount / ArrowSize / ArrowAhead (the lobby's denser arrows: user "piu denso piu frecce").
-- Everything is local (under the camera, Terrain and PlayerGui). Reduce effects (player attribute ReduceEffects) keeps
-- every cue but stops their motion.
-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest) Guide.update's third argument shows the money
-- mountain's breathing white outline, seen through walls (TutorialConfig.Outline; TutorialClient decides when).
-- (A, 2026-12-13, record A-2026-12-12-pile-tool-guidance) the way goes round the physical gamepass displays (Guide.Avoid).
-- (A, 2026-12-20, record A-2026-12-20-tutorial-dim-clues) the focus (view.focus, TutorialConfig.Focus): the rest of the
-- screen dimmed round a world spot, a button or the crosshair, with a caption; and the bills in reach glow.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TutorialConfig"))
local M = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local G = Config.Guide
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Guide = {}
-- view: what to show now. target: a key of TutorialConfig.Targets (arrow, spot, highlights). spot: the upgrade step's
-- spotlight. cue: a line under the crosshair. caption texts come from TutorialClient (they depend on the device).
export type View = { target: string?, spot: boolean?, cue: string?, openCaption: string?, focus: any?, cash: Vector3? } -- focus: TutorialClient's (2026-12-20)

local REPATH_MIN = 0.7 -- s between two route computes
local REPATH_EVERY = 3.5 -- s: recomputed anyway while the player moves
local REPATH_MOVED = 6 -- studs moved since the last compute for that
local BLOCKED_AFTER = 0.5 -- s the next corner may stay out of sight before the route is recomputed
local CLEARANCE = 0.9 -- studs: the sphere cast's radius (the ribbon keeps clear of corners)

local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true
end
local function wave(t: number, speed: number): number
	return 0.5 + 0.5 * math.sin(t * speed)
end
local function fitScale(): number
	return require(ReplicatedStorage.Shared:WaitForChild("Device")).hudScale()
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
rayParams.RespectCanCollide = true
local lastFilter = -10
local function refreshFilter()
	local list: { Instance } = { workspace.CurrentCamera }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	rayParams.FilterDescendantsInstances = list
end
-- the floor under a point (nil: none within reach)
local function floorAt(p: Vector3, up: number, down: number): Vector3?
	local r = workspace:Raycast(p + Vector3.new(0, up, 0), Vector3.new(0, -(up + down), 0), rayParams)
	return if r then r.Position else nil
end
local function feet(): Vector3?
	local ch = player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return nil
	end
	return floorAt(root.Position, 0, 9) or (root.Position - Vector3.new(0, hum.HipHeight + root.Size.Y / 2, 0))
end
local function flat(a: Vector3, b: Vector3): number
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end
-- is the straight way between two chest-height points free?
local function clear(a: Vector3, b: Vector3): boolean
	local d = b - a
	if d.Magnitude < 0.1 then
		return true
	end
	return workspace:Spherecast(a, CLEARANCE, d, rayParams) == nil
end

-- is the player at the target already (within Arrive of its Goal, or inside its Zone)?
function Guide.there(key: string): boolean
	local t = Config.Targets[key]
	local at = feet()
	if not t or not at then
		return false
	end
	if flat(at, t.Goal) <= t.Arrive then
		return true
	end
	local z = t.Zone
	if z then
		local d = at - z[1]
		return math.abs(d.X) <= z[2].X / 2 and math.abs(d.Y) <= z[2].Y / 2 and math.abs(d.Z) <= z[2].Z / 2
	end
	return false
end

-- (A, 2026-12-22, record A-2026-12-22-tutorial-smooth-focus) the smooth focus (TutorialConfig.Focus.Smooth): its state, and
-- whether it is on (read every frame: in Studio the ReplicatedStorage attribute DevTutSmooth switches it live)
local SM: any = if (Config :: any).Focus then (Config :: any).Focus.Smooth else nil
local sm: any = { on = false, p = 0, near = 1, from = { 0, 0, 0, 0 }, t0 = 0, last = -math.huge, feather = 0, core = 0,
	cap = "", capA = 0, cx = 0, cy = 0, under = false, spentAt = -math.huge, dying = {},
	studio = game:GetService("RunService"):IsStudio() }
function sm.isOn(): boolean
	if not SM or (Config :: any).Focus.Enabled ~= true then
		return false
	end
	return SM.Enabled == true or (sm.studio and ReplicatedStorage:GetAttribute("DevTutSmooth") == true)
end
function sm.ease(u: number): number
	return u * u * (3 - 2 * u)
end
;(Guide :: any).smooth = sm.isOn -- (TutorialClient: the camera turns and the walks)

-- ===== highlights on the targets =====
local lit: { Highlight } = {}
local litKey: string? = nil
local litWant = 0
local litRetry = 0
local function find(path: string): Instance?
	local at: Instance? = workspace:FindFirstChild("Casino")
	local names = string.split(path, ".")
	if names[1] == "Workspace" then -- the lobby's pads (2026-11-21): a path from Workspace itself
		at = workspace
		table.remove(names, 1)
	end
	for _, name in names do
		at = if at then at:FindFirstChild(name) else nil
	end
	return at
end
-- Proxy (perf audit 2026-11-21 #1, user): a Highlight redraws every part it adorns, and the vault mountain has 15-21k.
-- A target with Proxy = n glows on a client-only model of plain boxes over the n exposed pieces nearest its Goal (the
-- pile's front, where the player grabs) instead: the same glow there, a small fraction of the cost. A piece taken by
-- anyone takes its box with it. The boxes are a little larger than the pieces (Occluded mode once there), nearly
-- invisible, and never collide, touch or answer queries (the grab and the guide's rays pass through them).
local PROXY_REACH = 45 -- studs from the Goal searched for pieces
local proxyModel: Model? = nil
local proxyConn: RBXScriptConnection? = nil
local proxyOf: { [Instance]: BasePart } = {}
local function clearProxy()
	if proxyConn then
		proxyConn:Disconnect()
		proxyConn = nil
	end
	if proxyModel then
		proxyModel:Destroy()
		proxyModel = nil
	end
	table.clear(proxyOf)
end
local function buildProxy(src: Model, goal: Vector3, count: number): Model?
	clearProxy()
	local near = {}
	for _, c in src:GetChildren() do
		if c:IsA("BasePart") and c:GetAttribute("Grabbable") ~= false then
			local d = (c.Position - goal).Magnitude
			if d <= PROXY_REACH then
				table.insert(near, { Part = c, D = d })
			end
		end
	end
	if #near == 0 then
		return nil -- not built or not streamed yet: tried again in a second
	end
	table.sort(near, function(a, b)
		return a.D < b.D
	end)
	local m = Instance.new("Model")
	m.Name = "WH_TutorialProxy"
	for i = 1, math.min(count, #near) do
		local piece = near[i].Part
		local box = Instance.new("Part")
		box.Name = "Proxy"
		box.Anchored = true
		box.CanCollide = false
		box.CanQuery = false
		box.CanTouch = false
		box.CastShadow = false
		box.Transparency = 0.99 -- a Highlight skips fully transparent parts
		box.Size = piece.Size * 1.04
		box.CFrame = piece.CFrame
		box.Parent = m
		proxyOf[piece] = box
	end
	proxyConn = src.ChildRemoved:Connect(function(piece)
		local box = proxyOf[piece]
		if box then
			proxyOf[piece] = nil
			box:Destroy()
		end
	end)
	m.Parent = workspace.CurrentCamera
	proxyModel = m
	return m
end

local function setHighlights(key: string?)
	local t = if key then Config.Targets[key] else nil
	if key == litKey and (#lit >= litWant or os.clock() < litRetry) then
		return
	end
	local fade = key ~= litKey and sm.isOn() -- (2026-12-22) the last target's glow fades out while the next one's comes
	litKey = key
	for _, h in lit do
		if fade then
			table.insert(sm.dying, { h, h.FillTransparency, h.OutlineTransparency, os.clock() })
		else
			h:Destroy()
		end
	end
	if fade then
		sm.litAt = os.clock()
	end
	table.clear(lit)
	clearProxy()
	litWant = if t and t.Highlight then #t.Highlight else 0
	litRetry = os.clock() + 1 -- a target still loading is tried again in a second
	if not t or not t.Highlight then
		return
	end
	local proxyCount = (t :: any).Proxy :: number?
	for _, path in t.Highlight do
		local inst = find(path)
		if inst and proxyCount and inst:IsA("Model") then
			inst = buildProxy(inst, t.Goal, proxyCount)
		end
		if inst and (inst:IsA("Model") or inst:IsA("BasePart")) then
			local h = Instance.new("Highlight")
			h.Name = "WH_TutorialHighlight"
			h.Adornee = inst
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			h.FillColor = G.Fill
			h.OutlineColor = G.Outline
			h.FillTransparency = G.FillFar[2]
			h.OutlineTransparency = 0
			h.Parent = workspace.CurrentCamera
			table.insert(lit, h)
		end
	end
end
local function pulseHighlights(t: number, near: boolean)
	local range = if near then G.FillNear else G.FillFar
	local w = if reduced() then 0.5 else wave(t, 4.2)
	local depth = if near then Enum.HighlightDepthMode.Occluded else Enum.HighlightDepthMode.AlwaysOnTop
	local now = os.clock() -- (2026-12-22, the smooth focus) a: the glow coming in
	local a = if sm.litAt then sm.ease(math.clamp((now - sm.litAt) / SM.Glow, 0, 1)) else 1
	for _, h in lit do
		h.FillTransparency = 1 - (1 - range[2] - (range[1] - range[2]) * w) * a
		h.OutlineTransparency = 1 - a
		h.DepthMode = depth
	end
	if a >= 1 then
		sm.litAt = nil
	end
	for i = #sm.dying, 1, -1 do
		local d = sm.dying[i]
		local left = 1 - (now - d[4]) / SM.Glow
		if left <= 0 then
			d[1]:Destroy()
			table.remove(sm.dying, i)
		else
			d[1].FillTransparency = 1 - (1 - d[2]) * left
			d[1].OutlineTransparency = 1 - (1 - d[3]) * left
		end
	end
end

-- ===== the spot to reach: ring, light pillar, sparkles =====
local goalPart = Instance.new("Part")
goalPart.Name = "WH_TutorialGoal"
goalPart.Anchored = true
goalPart.CanCollide = false
goalPart.CanQuery = false
goalPart.CanTouch = false
goalPart.CastShadow = false
goalPart.Transparency = 1
goalPart.Size = Vector3.new(G.RingSize, 0.05, G.RingSize)
local surface = Instance.new("SurfaceGui")
surface.Face = Enum.NormalId.Top
surface.LightInfluence = 0
surface.Brightness = 2.5
surface.CanvasSize = Vector2.new(256, 256)
surface.Parent = goalPart
local function ringImage(name: string, size: number): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.BackgroundTransparency = 1
	img.Image = G.Ring
	img.ImageColor3 = G.Color
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.Size = UDim2.fromScale(size, size)
	img.Parent = surface
	return img
end
local ringMain = ringImage("Ring", 0.7)
local ripples = { ringImage("Ripple1", 0.4), ringImage("Ripple2", 0.4) }
local pillarBase = Instance.new("Attachment")
pillarBase.Name = "PillarBase"
pillarBase.Parent = goalPart
local pillarTop = Instance.new("Attachment")
pillarTop.Name = "PillarTop"
pillarTop.Position = Vector3.new(0, G.PillarHeight, 0)
pillarTop.Parent = goalPart
local function pillarBeam(name: string, width: number, bottom: number): Beam
	local b = Instance.new("Beam")
	b.Name = name
	b.Attachment0 = pillarBase
	b.Attachment1 = pillarTop
	b.Texture = G.Column
	b.TextureMode = Enum.TextureMode.Stretch
	b.TextureLength = 1
	b.TextureSpeed = 0
	b.FaceCamera = true
	b.Segments = 1
	b.Width0 = width
	b.Width1 = width * 0.75
	b.Color = ColorSequence.new(G.Color)
	b.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, bottom),
		NumberSequenceKeypoint.new(0.55, bottom + (1 - bottom) * 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	b.LightEmission = 1
	b.LightInfluence = 0
	b.Brightness = 2
	b.Parent = goalPart
	return b
end
local pillarCore = pillarBeam("PillarCore", G.PillarWidth, 0.25)
local pillarHalo = pillarBeam("PillarHalo", G.PillarWidth * 2.2, 0.72)
local sparkles = Instance.new("ParticleEmitter")
sparkles.Name = "Sparkles"
sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
sparkles.Rate = 16
sparkles.Lifetime = NumberRange.new(0.9, 1.6)
sparkles.Speed = NumberRange.new(4, 8)
sparkles.EmissionDirection = Enum.NormalId.Top
sparkles.SpreadAngle = Vector2.new(14, 14)
sparkles.Acceleration = Vector3.new(0, 3, 0)
sparkles.Rotation = NumberRange.new(0, 360)
sparkles.RotSpeed = NumberRange.new(-90, 90)
sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(0.25, 0.75), NumberSequenceKeypoint.new(1, 0) })
sparkles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.7, 0.1), NumberSequenceKeypoint.new(1, 1) })
sparkles.Color = ColorSequence.new(Color3.new(1, 1, 1), G.Color)
sparkles.LightEmission = 1
sparkles.LightInfluence = 0
sparkles.Enabled = false
sparkles.Parent = goalPart
goalPart.Parent = workspace.CurrentCamera
local goalShown = false
local function showGoal(at: Vector3?)
	local on = at ~= nil
	if at then
		goalPart.CFrame = CFrame.new(at + Vector3.new(0, 0.05, 0))
	elseif goalShown then
		goalPart.CFrame = CFrame.new(0, -500, 0)
	end
	if on ~= goalShown then
		goalShown = on
		surface.Enabled = on
		pillarCore.Enabled = on
		pillarHalo.Enabled = on
	end
	sparkles.Enabled = on and not reduced()
end
goalShown = true
showGoal(nil)
local function animateGoal(t: number)
	if not goalShown then
		return
	end
	if reduced() then
		ringMain.ImageTransparency = 0.05
		for _, r in ripples do
			r.ImageTransparency = 1
		end
		return
	end
	local w = wave(t, 4.2)
	ringMain.ImageTransparency = 0.25 * (1 - w)
	for k, r in ripples do
		local f = ((t / 1.3) + (k - 1) * 0.5) % 1
		local s = 0.45 + 0.55 * f
		r.Size = UDim2.fromScale(s, s)
		r.ImageTransparency = 0.15 + 0.85 * f
	end
	pillarCore.Width0 = G.PillarWidth * (0.9 + 0.2 * w)
	pillarHalo.Width0 = G.PillarWidth * 2.2 * (0.9 + 0.2 * w)
end

-- ===== the arrows =====
type Arrow = { att: Attachment, gui: BillboardGui, img: ImageLabel, stamp: number }
local arrows: { Arrow } = {}
local POOL = math.max(G.ArrowCount, 32) + 2 -- (2026-11-29) room for a target's own ArrowCount (the lobby's denser arrows)
local function arrow(i: number): Arrow
	local a = arrows[i]
	if not a then
		local att = Instance.new("Attachment")
		att.Name = "WH_TutorialArrow" .. i
		att.Parent = workspace.Terrain
		local gui = Instance.new("BillboardGui")
		gui.Name = "Arrow"
		gui.Size = UDim2.fromScale(G.ArrowSize, G.ArrowSize)
		gui.LightInfluence = 0
		gui.Brightness = G.ArrowBrightness
		gui.MaxDistance = 400
		gui.Enabled = false
		gui.Adornee = att
		gui.Parent = att
		local img = Instance.new("ImageLabel")
		img.Name = "Image"
		img.BackgroundTransparency = 1
		img.Image = G.Arrow
		img.ImageColor3 = G.Color
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromScale(1, 1)
		img.Parent = gui
		a = { att = att, gui = gui, img = img, stamp = 0 }
		arrows[i] = a
	end
	return a
end
local arrowsShown = false
-- (Agent A, 2026-12-10, record A-2026-12-10-tutorial-camera-play-button; user: "ogni volta che lo preme le freccie hanno una
-- sorta di animazione che evidenzia o anima le freccie che puntano la direzione") the lobby's PLAY button calls
-- Guide.pulse(): the way is computed again from where the player stands now, and once the arrows are drawn bright waves
-- run along them toward the goal while the whole ribbon glows a moment (TutorialConfig.Lobby.Play.Pulse). Reduce effects:
-- the glow only, no waves.
local PULSE: any = (Config :: any).Lobby and (Config :: any).Lobby.Play and (Config :: any).Lobby.Play.Pulse
local PULSE_WHITE = Color3.new(1, 1, 1)
local pulseAt = -math.huge
local pulseWant = 0 -- os.clock() of a pulse asked for and not drawn yet (0: none)
local repath = false
function Guide.pulse()
	pulseWant = os.clock()
	repath = true
end
-- (2026-12-10) one pop per arrow the first wave passes: TutorialClient plays it (Lobby.Play.Pop)
local POP: any = (Config :: any).Lobby and (Config :: any).Lobby.Play and (Config :: any).Lobby.Play.Pop
Guide.onPop = nil :: ((number) -> ())? -- set by TutorialClient; gets the pop's number in this pulse (1, 2, ...)
local popFront, popQueue, popsDone, lastPop = 0, 0, 0, -math.huge
local function hideArrow()
	if arrowsShown then
		arrowsShown = false
		for _, a in arrows do
			a.gui.Enabled = false
		end
	end
end
local frame = 0
local poly: { Vector3 } = {}
local cum: { number } = {}

local route: { Vector3 } = {} -- chest-height points still ahead: corners, then the goal
local routeKey: string? = nil
local routeGoal: Vector3? = nil -- on the floor
local routeAt = 0
local routeFrom = Vector3.zero
local nextIdx = 1
local computing = false
local computeAt = 0
local blockedSince: number? = nil
local lastLook = 0
-- (A, 2026-12-13, record A-2026-12-12-pile-tool-guidance; user: "il direzionamento da pila a tool e viceversa sia piu
-- ottimale, aggirando gamepass fisici") the way goes round the physical gamepass displays (TutorialConfig.Guide.Avoid):
-- under each one lies a client-only slab, Margin studs wider on every side, whose PathfindingModifier label costs Cost to
-- cross, so the route takes the open side instead of squeezing past (the AUTO BURN display stood 2.0 studs from the way
-- to the TOOLS rack); and a straight shortcut between the route's points (simplify, the corners left behind, Guide.way's
-- clear way) keeps Margin - Slack studs from them too. The slab is invisible and never collides or touches, but keeps
-- CanQuery on (with it off a modifier changed no route, tested 2026-12-13) and rises only Top studs over the floor: the
-- grab's rays see only the pile, and the guide's and the camera's own rays respect CanCollide.
local AV = G.Avoid
local avoidBoxes: { { number } } = {} -- each display's flat footprint: x0, x1, z0, z1 (world axes)
local avoidDone: { [string]: boolean } = {} -- by display name: a stand that streams out and back in is a new model (no duplicate slab, no old model kept)
local avoidFolder: Folder? = nil
local avoidAt = -10
local function avoidUpdate()
	if not AV or os.clock() - avoidAt < 2 then
		return
	end
	avoidAt = os.clock()
	local holder = find(AV.Path)
	if not holder then
		return
	end
	for _, m in holder:GetChildren() do
		local c = if avoidDone[m.Name] then nil else m:FindFirstChild(AV.Part)
		if c and c:IsA("BasePart") then
			local cf, s = c.CFrame, c.Size
			local hx = math.abs(cf.RightVector.X) * s.X / 2 + math.abs(cf.UpVector.X) * s.Y / 2 + math.abs(cf.LookVector.X) * s.Z / 2
			local hz = math.abs(cf.RightVector.Z) * s.X / 2 + math.abs(cf.UpVector.Z) * s.Y / 2 + math.abs(cf.LookVector.Z) * s.Z / 2
			local p = cf.Position
			-- the floor round it: the lowest of four rays just outside its sides
			local fy: number? = nil
			for _, o in { Vector3.new(hx + 1, 0, 0), Vector3.new(-hx - 1, 0, 0), Vector3.new(0, 0, hz + 1), Vector3.new(0, 0, -hz - 1) } do
				local f = floorAt(p + o, 2, 12)
				if f and (fy == nil or f.Y < fy) then
					fy = f.Y
				end
			end
			if fy then
				avoidDone[m.Name] = true
				table.insert(avoidBoxes, { p.X - hx, p.X + hx, p.Z - hz, p.Z + hz })
				local folder = avoidFolder
				if not folder or not folder.Parent then
					folder = Instance.new("Folder")
					folder.Name = "WH_GuideAvoid"
					folder.Parent = workspace
					avoidFolder = folder
				end
				local slab = Instance.new("Part")
				slab.Name = m.Name
				slab.Anchored = true
				slab.CanCollide = false
				slab.CanTouch = false
				slab.CanQuery = true
				slab.CastShadow = false
				slab.Transparency = 1
				slab.Size = Vector3.new(2 * (hx + AV.Margin), AV.Top + AV.Depth, 2 * (hz + AV.Margin))
				slab.CFrame = CFrame.new(p.X, fy + (AV.Top - AV.Depth) / 2, p.Z)
				local mod = Instance.new("PathfindingModifier")
				mod.Label = AV.Label
				mod.Parent = slab
				slab.Parent = folder
			end
		end
	end
end
-- the flat distance from the segment a-b to a footprint (0 when they cross)
local function segBoxDist(a: Vector3, b: Vector3, box: { number }): number
	local ax, az, bx, bz = a.X, a.Z, b.X, b.Z
	local x0, x1, z0, z1 = box[1], box[2], box[3], box[4]
	local dx, dz = bx - ax, bz - az
	local t0, t1 = 0, 1
	local crosses = true
	for _, e in { { -dx, ax - x0 }, { dx, x1 - ax }, { -dz, az - z0 }, { dz, z1 - az } } do
		local pe, qe = e[1], e[2]
		if pe == 0 then
			if qe < 0 then
				crosses = false
				break
			end
		else
			local r = qe / pe
			if pe < 0 then
				t0 = math.max(t0, r)
			else
				t1 = math.min(t1, r)
			end
			if t0 > t1 then
				crosses = false
				break
			end
		end
	end
	if crosses then
		return 0
	end
	local function toBox(x: number, z: number): number
		local ex = math.max(x0 - x, 0, x - x1)
		local ez = math.max(z0 - z, 0, z - z1)
		return math.sqrt(ex * ex + ez * ez)
	end
	local best = math.min(toBox(ax, az), toBox(bx, bz))
	local l2 = dx * dx + dz * dz
	if l2 > 1e-6 then
		for _, k in { { x0, z0 }, { x0, z1 }, { x1, z0 }, { x1, z1 } } do
			local t = math.clamp(((k[1] - ax) * dx + (k[2] - az) * dz) / l2, 0, 1)
			local ex, ez = ax + dx * t - k[1], az + dz * t - k[2]
			best = math.min(best, math.sqrt(ex * ex + ez * ez))
		end
	end
	return best
end
-- clear(), and wide of the pass displays as well
local function wide(a: Vector3, b: Vector3): boolean
	if not clear(a, b) then
		return false
	end
	if AV then
		local keep = AV.Margin - AV.Slack
		for _, box in avoidBoxes do
			if segBoxDist(a, b, box) < keep then
				return false
			end
		end
	end
	return true
end
task.defer(avoidUpdate)
local path = PathfindingService:CreatePath({
	AgentRadius = 1.6,
	AgentHeight = 5,
	AgentCanJump = true,
	AgentCanClimb = false,
	WaypointSpacing = 5,
	Costs = if AV then { [AV.Label] = AV.Cost } else nil,
})

local function lift(p: Vector3): Vector3
	local f = floorAt(p, 2.5, 5)
	return (f or p) + Vector3.new(0, G.ArrowHeight, 0)
end
-- the fewest of these points that still keep the way clear
local function simplify(p: { Vector3 }): { Vector3 }
	local out = { p[1] }
	local i, casts = 1, 0
	while i < #p do
		local j = #p
		while j > i + 1 do
			casts += 1
			if casts > 240 then
				j = i + 1
				break
			end
			if wide(p[i], p[j]) then
				break
			end
			j -= 1
		end
		table.insert(out, p[j])
		i = j
	end
	return out
end

local function compute(key: string, goal: Vector3)
	if computing then
		return
	end
	local start = feet()
	if not start then
		return
	end
	computing = true
	computeAt = os.clock()
	avoidUpdate()
	task.spawn(function()
		local pts: { Vector3 } = {}
		local ok = pcall(function()
			path:ComputeAsync(start, goal)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			for _, w in path:GetWaypoints() do
				table.insert(pts, lift(w.Position))
			end
		end
		if #pts < 2 then
			pts = { lift(start), lift(goal) } -- no route found: straight
		end
		pts[#pts] = lift(goal)
		computing = false
		if routeKey ~= key then
			return
		end
		local s = simplify(pts)
		table.remove(s, 1) -- the player's own place
		route = s
		nextIdx = 1
		routeAt = os.clock()
		routeFrom = start
		blockedSince = nil
	end)
end

-- (Agent A, 2026-11-26, record A-2026-11-26-guide-camera-route) for TutorialClient's camera turn: where the way to this
-- target goes next. nil until the route for this target is ready; else the next point to walk to (a corner, or the goal
-- itself), at chest height, and true once that point is the goal and the straight way to it is clear.
function Guide.way(key: string): (Vector3?, boolean)
	if key ~= routeKey or #route < 1 then
		return nil, false
	end
	local i = math.clamp(nextIdx, 1, #route)
	if i < #route then
		return route[i], false
	end
	local at = feet()
	return route[#route], at ~= nil and wide(at + Vector3.new(0, G.ArrowHeight, 0), route[#route])
end

-- (A, 2026-12-22, the smooth focus) the point this many studs ahead on the way, and the corner it leads to; nil: the goal is
-- nearer than that
function Guide.ahead(key: string, studs: number): (Vector3?, Vector3?)
	local at = feet()
	if key ~= routeKey or not at then
		return nil, nil
	end
	local from, left = at + Vector3.new(0, G.ArrowHeight, 0), studs
	for i = math.max(nextIdx, 1), #route do
		local seg = route[i] - from
		if seg.Magnitude >= left then
			return from + seg.Unit * left, route[i]
		end
		from, left = route[i], left - seg.Magnitude
	end
	return nil, nil
end

local function updateArrow(key: string?)
	local target = if key then Config.Targets[key] else nil
	if os.clock() - lastFilter > 2 then
		lastFilter = os.clock()
		refreshFilter()
	end
	if not key or not target then
		routeKey, routeGoal = nil, nil
		route = {}
		hideArrow()
		showGoal(nil)
		return
	end
	if key ~= routeKey then
		routeKey = key
		route = {}
		nextIdx = 1
		hideArrow()
		routeGoal = floorAt(target.Goal, 6, 10) or target.Goal
		computeAt = 0 -- a compute still running for the old target is thrown away when it ends
	end
	local goal = routeGoal :: Vector3
	if repath then -- (2026-12-10) a PLAY press: the way from here
		repath = false
		route = {}
		nextIdx = 1
		computeAt = 0
	end
	local at = feet()
	if not at or Guide.there(key) then
		hideArrow()
		showGoal(nil)
		return
	end
	showGoal(if (target :: any).NoGoal then nil else goal) -- (2026-11-29) NoGoal: no ring, pillar or sparkles
	local now = os.clock()
	if #route < 1 then
		hideArrow()
		if now - computeAt > REPATH_MIN then
			compute(key, goal)
		end
		return
	end
	local chest = at + Vector3.new(0, G.ArrowHeight, 0)
	-- corners behind the player go: the one after the next is in sight, or the next one is reached
	if now - lastLook > 0.12 then
		lastLook = now
		while nextIdx < #route and (flat(chest, route[nextIdx]) < 2.5 or wide(chest, route[nextIdx + 1])) do
			nextIdx += 1
		end
		if clear(chest, route[nextIdx]) then
			blockedSince = nil
		else
			blockedSince = blockedSince or now
		end
		local stale = now - routeAt > REPATH_EVERY and flat(at, routeFrom) > REPATH_MOVED
		local blocked = blockedSince ~= nil and now - blockedSince > BLOCKED_AFTER
		if now - computeAt > REPATH_MIN and (stale or blocked) then
			compute(key, goal)
		end
	end
	-- the way still to go: from just ahead of the player through the route's points to the goal
	local first = route[nextIdx]
	local toFirst = Vector3.new(first.X - chest.X, 0, first.Z - chest.Z)
	local gap = toFirst.Magnitude
	if gap < 0.05 then
		hideArrow()
		return
	end
	local ahead = math.min((target :: any).ArrowAhead or G.ArrowAhead, gap * 0.5)
	table.clear(poly)
	table.clear(cum)
	poly[1] = chest + toFirst.Unit * ahead + Vector3.new(0, (first.Y - chest.Y) * (ahead / gap), 0)
	cum[1] = 0
	for i = nextIdx, #route do
		local n = #poly + 1
		poly[n] = route[i]
		cum[n] = cum[n - 1] + (route[i] - poly[n - 1]).Magnitude
	end
	local total = cum[#cum]
	-- the arrows sit every ArrowSpacing studs counted from the goal (so they stay put in the world while the player
	-- walks) and march toward it; only the ones within reach ahead of the player are drawn
	local spacing = (target :: any).ArrowSpacing or G.ArrowSpacing
	local reach = math.min((target :: any).ArrowCount or G.ArrowCount, POOL - 2) * spacing
	local phase = if reduced() then 0 else (now * G.ArrowSpeed) % spacing
	local kMax = math.floor((total + phase) / spacing)
	local kMin = math.max(0, math.ceil((total - reach + phase) / spacing))
	local cam = workspace.CurrentCamera
	local tint: Color3 = (target :: any).Color or G.Color -- (2026-11-29) the target's own arrow colour
	local stop: number = (target :: any).ArrowStop or 0 -- (2026-11-29) the arrows end this far before the goal
	frame += 1
	-- (2026-12-10) a PLAY pulse: it starts when the arrows are first drawn after the press (the way may still be computing)
	local pulseT, boostBase = -1, 0
	if PULSE then
		if pulseWant > 0 then
			if now - pulseWant <= 1.5 then
				pulseAt = now
				popFront, popQueue, popsDone = 0, 0, 0
			end
			pulseWant = 0
		end
		local pe = now - pulseAt
		if pe >= 0 and pe < PULSE.Seconds then
			pulseT = pe
			boostBase = PULSE.Base * (1 - pe / PULSE.Seconds)
		end
	end
	local front = if pulseT >= 0 and POP then pulseT * PULSE.Speed else -1 -- studs the first wave has run
	local crossed = 0
	local seg = 2
	for k = kMax, kMin, -1 do
		local left = k * spacing - phase -- studs left to the goal
		local d = total - left -- studs from the way's start
		while seg < #poly and cum[seg] < d do
			seg += 1
		end
		local a, b = poly[seg - 1], poly[seg]
		local len = cum[seg] - cum[seg - 1]
		local at3 = if len > 1e-4 then a:Lerp(b, math.clamp((d - cum[seg - 1]) / len, 0, 1)) else b
		local alpha = math.min(
			math.clamp(d / G.ArrowFade, 0, 1), -- fading in ahead of the player
			math.clamp((reach - d) / (spacing * 1.5), 0, 1), -- the farthest ones
			math.clamp((left - stop) / 3, 0, 1) -- into the ring at the goal (or at ArrowStop)
		)
		local boost = boostBase
		if front >= 0 and alpha > 0.02 and d > popFront and d <= front then
			crossed += 1 -- the first wave reached this arrow this frame
		end
		if pulseT >= 0 and not reduced() then
			for w = 0, PULSE.Waves - 1 do
				local x = (d - (pulseT - w * PULSE.Gap) * PULSE.Speed) / PULSE.Width
				boost = math.max(boost, math.exp(-x * x))
			end
		end
		local ar = arrow(k % POOL + 1)
		ar.stamp = frame
		local p0 = cam:WorldToViewportPoint(at3)
		local along = if len > 1e-4 then (b - a) / len else Vector3.new(0, 0, -1)
		local p1 = cam:WorldToViewportPoint(at3 + along * 0.6)
		if alpha > 0.02 and p0.Z > 0.2 and p1.Z > 0.2 then
			ar.att.WorldPosition = at3
			local dx, dy = p1.X - p0.X, p1.Y - p0.Y
			if dx * dx + dy * dy > 1e-6 then
				ar.img.Rotation = math.deg(math.atan2(dx, -dy)) -- the tile's tip is up
			end
			ar.img.ImageTransparency = 1 - alpha
			local col = if boost > 0.01 then tint:Lerp(PULSE_WHITE, PULSE.Glow * boost) else tint
			if ar.img.ImageColor3 ~= col then
				ar.img.ImageColor3 = col
			end
			local bright = if boost > 0.01 then G.ArrowBrightness + PULSE.Bright * boost else G.ArrowBrightness
			if ar.gui.Brightness ~= bright then
				ar.gui.Brightness = bright
			end
			local grow = if boost > 0.01 then 1 + PULSE.Grow * boost else 1
			local size = ((target :: any).ArrowSize or G.ArrowSize) * (0.7 + 0.3 * alpha) * grow
			ar.gui.Size = UDim2.fromScale(size, size)
			ar.gui.Enabled = true
		else
			ar.gui.Enabled = false
		end
	end
	for _, ar in arrows do
		if ar.stamp ~= frame then
			ar.gui.Enabled = false
		end
	end
	arrowsShown = true
	if front >= 0 then
		popFront = front
		popQueue += crossed
	else
		popQueue = 0
	end
	if popQueue > 0 and Guide.onPop and popsDone < (POP.Max or 10) and now - lastPop >= (POP.Gap or 0.07) then
		popQueue -= 1
		popsDone += 1
		lastPop = now
		task.spawn(Guide.onPop :: any, popsDone)
	end
end

-- ===== the spotlight on a button =====
local icons = ReplicatedStorage:WaitForChild("UiIcons")
local handIcon = icons:GetAttribute("hand")
local spotGui = M.tutorialSpot(playerGui, {
	pointer = if typeof(handIcon) == "string" then handIcon else nil,
	corner = G.SpotCorner, color = G.Color,
})
local dims = { spotGui:WaitForChild("Top") :: Frame, spotGui:WaitForChild("Bottom") :: Frame, spotGui:WaitForChild("Left") :: Frame, spotGui:WaitForChild("Right") :: Frame }
local spotCorner = spotGui:WaitForChild("Corner") :: ImageLabel
local spotHole = spotGui:WaitForChild("Hole") :: Frame
local spotRing = spotHole:WaitForChild("Ring") :: Frame
local spotRingInk = spotHole:WaitForChild("RingInk") :: Frame
local spotRipple = spotHole:WaitForChild("Ripple") :: Frame
local spotShine = spotHole:WaitForChild("Shine") :: Frame
local spotShineGrad = spotShine:WaitForChild("UIGradient") :: UIGradient
local spotPointer = spotGui:WaitForChild("Pointer") :: Frame
local spotCaption = spotGui:WaitForChild("Caption") :: Frame
local captionLabel = spotCaption:WaitForChild("Label") :: TextLabel
local cueFrame = spotGui:WaitForChild("Cue") :: Frame
local cueLabel = cueFrame:WaitForChild("Label") :: TextLabel
local cueDrop = cueFrame:FindFirstChild("LabelDrop") :: TextLabel?
-- (2026-12-20, the focus) the dark reaches past the device's safe area: on a notched phone the strips at its edges stayed
-- bright. The frames run SPOT_EXT px past the screen's edges.
local SPOT_EXT = 0
if (Config :: any).Focus and (Config :: any).Focus.Enabled == true then
	pcall(function()
		spotGui.ClipToDeviceSafeArea = false
	end)
	SPOT_EXT = 2000
end

-- (2026-12-20) a focus spot also has rect (its hole in screen px, before pad), key (what it is while rect moves), plain
-- (no ring, ripple or sweep: a spot on the world) and dim (its dark); target and click are nil on the world
type Spot = { target: GuiObject?, click: GuiObject?, caption: string, block: boolean, pad: number, rect: { number }?, key: any?, plain: boolean?, dim: number?, side: string?, part: any?, near: number?, clear: GuiObject? }
local spotTarget: any = nil
local spotPlain = false
local spotDimNow = G.SpotDim
local spotSince = 0
local spotAlpha = 0
local cur = { x = 0, y = 0, w = 0, h = 0 }

local function setText(label: TextLabel, drop: TextLabel?, s: string)
	if label.Text ~= s then
		label.Text = s
		if drop then
			drop.Text = s
		end
	end
end
local function corners(frame: Instance, r: number)
	local c = frame:FindFirstChildOfClass("UICorner")
	if c then
		c.CornerRadius = UDim.new(0, r)
	end
end

-- ===== the focus: the rest of the screen dimmed, with a short clue (A, 2026-12-20, record A-2026-12-20-tutorial-dim-clues) =====
-- User 2026-12-20: "usare la tecnica dell'oscurazione dello schermo con text clues anche per andare in diversi punti della
-- mappa durante il tutorial, come nella parte degli upgrade del tutorial, non devi mettere uno sfondo preciso per
-- evidenziare basta oscurare il resto dello schermo, fai questo specialmente quando si sta comprando un tool nel tutorial,
-- ma fallo per tutti movimenti e azioni cruciali del tutorial, con text clues"; then "dove puoi evidenzia anche gli
-- obbiettivi come burn machine, il tool, tasti e banconote nel pile". The upgrade step's spotlight; TutorialClient says what
-- stays lit (view.focus, TutorialConfig.Focus):
--   * parts: models, parts or attachments in the world (the hole is their box on screen, padded); point + box: a world box
--     (the way's next corner, the pad's item). No ring on the world: its own Highlight glows in the hole.
--   * gui: a GuiObject (the rack's prompt card, the rack viewer's BUY), lit with the upgrade step's ring; hand: the tapping
--     hand on it; block: clicks elsewhere are swallowed for Guide.SpotBlockSeconds (inside a window, as in the upgrade step)
--   * center: the crosshair (the first grabs and scoops; the cue under it is the clue); cash: the crosshair's hit, round
--     which the bills in reach glow (updateCash)
-- A world spot off screen: a small hole at the screen's edge toward it, with Focus.Text.Turn. Close up (its box over
-- Focus.Full of the screen): no dim, the player is there. World and centre focus hide while a window is open (an enabled
-- ScreenGui with a DisplayOrder in Focus.WindowOrders). Outside a window the dark frames never take input, so the touch
-- thumbstick, the touch buttons and the clicks in the world work under them (rule of 2026-12-19).
export type Focus = { key: string, parts: { Instance }?, point: Vector3?, box: Vector3?, gui: GuiObject?, center: boolean?, caption: string?, hand: boolean?, block: boolean?, cash: Vector3?, side: string?, corner: Vector3? } -- side "left": the caption left of the hole; corner: the way's corner lit in the target's place (2026-12-22)
local FC: any = (Config :: any).Focus
local fx: any = { out = {}, winAt = 0, win = false }
;(Guide :: any).focusOn = false -- the last frame drew a focus (TutorialClient)
;(Guide :: any).keepClear = nil -- a GuiObject a focus caption never covers (TutorialClient: the mission panel)
local function windowOpen(): boolean
	local now = os.clock()
	if now - fx.winAt > (if sm.isOn() then SM.WindowEvery else 0.25) then
		fx.winAt = now
		fx.win = false
		local lo, hi = FC.WindowOrders[1], FC.WindowOrders[2]
		-- (as LobbyPadMarker) only the kit's lobby and upgrade windows (attribute FolkStud): WH_PassSpotCards (35, the pass
		-- cards' screen) is on all the time
		for _, g in playerGui:GetChildren() do
			if g ~= spotGui and g:IsA("ScreenGui") and g.Enabled and g.DisplayOrder >= lo and g.DisplayOrder <= hi then
				local kind = g:GetAttribute("FolkStud")
				if kind == "lobby" or kind == "upgrade" then
					fx.win = true
					break
				end
			end
		end
	end
	return fx.win
end
local function addBox(pts: { Vector3 }, cf: CFrame, size: Vector3)
	local h = size / 2
	for sx = -1, 1, 2 do
		for sy = -1, 1, 2 do
			for sz = -1, 1, 2 do
				table.insert(pts, cf * Vector3.new(h.X * sx, h.Y * sy, h.Z * sz))
			end
		end
	end
end
local function focusPoints(f: Focus): { Vector3 }?
	local pts: { Vector3 } = {}
	if f.point then
		addBox(pts, CFrame.new(f.point), f.box or FC.ItemBox)
	end
	for _, it in f.parts or {} do
		if it.Parent then
			if it:IsA("Model") then
				local cf, size = it:GetBoundingBox()
				addBox(pts, cf, size)
			elseif it:IsA("BasePart") then
				addBox(pts, it.CFrame, it.Size)
			elseif it:IsA("Attachment") then
				addBox(pts, CFrame.new(it.WorldPosition), f.box or FC.ItemBox)
			end
		end
	end
	return if #pts > 0 then pts else nil
end
-- the hole (x, y, w, h in the spotlight's pixels) and whether it is the off-screen edge one; nil: no dim
local function focusRect(f: Focus, s: number): ({ number }?, boolean)
	local cam = workspace.CurrentCamera
	local view = cam.ViewportSize
	if f.gui then
		local g = f.gui
		if not g.Parent or not g.Visible or g.AbsoluteSize.X <= 0 then
			return nil, false
		end
		local p = g.AbsolutePosition + GuiService:GetGuiInset()
		return { p.X, p.Y, g.AbsoluteSize.X, g.AbsoluteSize.Y }, false
	end
	if f.center then
		local h = math.min(view.X, view.Y) * FC.Center
		local w = h * 1.35
		return { view.X / 2 - w / 2, view.Y / 2 - h / 2, w, h }, false
	end
	local pts = focusPoints(f)
	if not pts then
		return nil, false
	end
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	local front, back = 0, 0
	local sum = Vector3.zero
	for _, p in pts do
		sum += p
		local v = cam:WorldToViewportPoint(p)
		if v.Z > 0.1 then
			front += 1
			minX, minY = math.min(minX, v.X), math.min(minY, v.Y)
			maxX, maxY = math.max(maxX, v.X), math.max(maxY, v.Y)
		else
			back += 1
		end
	end
	local o = cam.CFrame:PointToObjectSpace(sum / #pts)
	-- (a box partly behind the camera: its points in front, when its middle is in front; else the edge toward it)
	if front > 0 and (back == 0 or o.Z < 0) and maxX > 0 and maxY > 0 and minX < view.X and minY < view.Y then
		local w, h = maxX - minX, maxY - minY
		fx.fill = math.max(w / view.X, h / view.Y)
		if w > view.X * FC.Full or h > view.Y * FC.Full then
			return nil, false -- it fills the screen: there
		end
		local pad = FC.Pad * s
		local cx, cy = (minX + maxX) / 2, (minY + maxY) / 2
		w, h = math.max(w + pad * 2, FC.Min[1] * s), math.max(h + pad * 2, FC.Min[2] * s)
		return { cx - w / 2, cy - h / 2, w, h }, false
	end
	-- off screen: a small hole at the edge toward it (left or right when it is behind the camera)
	local d = if o.Z > 0 then Vector2.new(if o.X >= 0 then 1 else -1, 0) else Vector2.new(o.X, -o.Y)
	if d.Magnitude < 1e-3 then
		d = Vector2.new(1, 0)
	end
	local u = d.Unit
	local e = FC.Edge * s
	local hw, hh = view.X / 2 - e / 2 - FC.EdgeMargin * s, view.Y / 2 - e / 2 - FC.EdgeMargin * s
	local k = math.min(if math.abs(u.X) > 1e-3 then hw / math.abs(u.X) else math.huge, if math.abs(u.Y) > 1e-3 then hh / math.abs(u.Y) else math.huge)
	local c = Vector2.new(view.X / 2, view.Y / 2) + u * k
	return { c.X - e / 2, c.Y - e / 2, e, e }, true
end
local function focusSpot(f: Focus?): Spot?
	if not f or not FC or FC.Enabled ~= true then
		return nil
	end
	if not f.gui and windowOpen() then
		return nil
	end
	local rect, edge = focusRect(f, fitScale())
	if not rect then
		return nil
	end
	local sp = fx.out
	sp.rect, sp.key, sp.target = rect, f.key, f.gui
	sp.click = if f.hand then f.gui else nil
	sp.caption = if edge then FC.Text.Turn else (f.caption or "")
	sp.block = f.block == true
	sp.pad = if f.gui then 8 else 0
	sp.plain = f.gui == nil -- (user 2026-12-20) a button gets the upgrade step's ring; the world is only left undimmed
	sp.dim = if f.gui then G.SpotDim else FC.Dim
	sp.side = f.side
	sp.part, sp.near = nil, 1
	if sm.isOn() then -- (2026-12-22) part: which bit is lit (the hole glides when it changes); near: the dark thins out close up
		local now = os.clock()
		sp.part = if edge then "edge" elseif f.corner then f.corner else "goal"
		if not f.gui and not f.center and not edge then
			sp.near = math.clamp((FC.Full - fx.fill) / (FC.Full - SM.Near), 0, 1)
		end
		fx.edgeAt = if edge then (fx.edgeAt or now) else nil
		if edge and now - fx.edgeAt < SM.TurnText then
			sp.caption = f.caption or "" -- (the camera is turning to it)
		end
	end
	return sp
end

-- ===== the smooth spot (A, 2026-12-22, record A-2026-12-22-tutorial-smooth-focus) =====
-- updateSpot's hole, ring, hand and caption, with a soft edge (the Corner image becomes Smooth.Soft and lies over the
-- hole's edge; the four frames start past it), a dark that fades in and out, a hole that glides to the next thing and
-- waits Grace s for it, and a caption that cross-fades. A pressed button's spot goes at once, before the server answers.
sm.image, sm.slice = spotCorner.Image, spotCorner.SliceCenter
if SM then
	task.spawn(function()
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync({ SM.Soft })
		end)
	end)
end
-- the caption pill as one: every part keeps its own transparency
function sm.fade(a: number)
	if not sm.faders then
		local list: { any } = { { spotCaption, "BackgroundTransparency", spotCaption.BackgroundTransparency } }
		for _, d in spotCaption:GetDescendants() do
			if d:IsA("GuiObject") then
				table.insert(list, { d, "BackgroundTransparency", d.BackgroundTransparency })
			end
			if d:IsA("TextLabel") then
				table.insert(list, { d, "TextTransparency", d.TextTransparency })
			elseif d:IsA("ImageLabel") then
				table.insert(list, { d, "ImageTransparency", d.ImageTransparency })
			elseif d:IsA("UIStroke") then
				table.insert(list, { d, "Transparency", d.Transparency })
			end
		end
		sm.faders = list
	end
	for _, f in sm.faders do
		local obj: any = f[1]
		obj[f[2] ] = 1 - (1 - f[3]) * a
	end
end
function sm.watch(btn: GuiObject?)
	if btn == sm.of then
		return
	end
	if sm.conn then
		sm.conn:Disconnect()
		sm.conn = nil
	end
	sm.of = btn
	if btn and btn:IsA("GuiButton") then
		sm.conn = btn.Activated:Connect(function()
			sm.spent, sm.spentAt = sm.key, os.clock()
		end)
	end
end
function sm.switch(on: boolean)
	sm.on = on
	spotCorner.Image = if on then SM.Soft else sm.image
	spotCorner.SliceCenter = if on then SM.SoftSlice else sm.slice
	sm.p, sm.near, sm.cap, sm.capA = spotAlpha, 1, "", 0
	if not on then
		sm.watch(nil)
		sm.shield(false, 0, 0, 0, 0, Vector2.zero, 0)
		if sm.faders then
			sm.fade(1)
		end
	end
end
-- the clicks swallowed round a button (Spot.block): up to the button itself, under the soft edge too
function sm.shield(on: boolean, x: number, y: number, w: number, h: number, view: Vector2, ext: number)
	if not on then
		for _, f in sm.shields or {} do
			f.Visible = false
		end
		return
	end
	if not sm.shields then
		sm.shields = {}
		for i = 1, 4 do
			local f = Instance.new("Frame")
			f.Name = "Shield" .. i
			f.BackgroundTransparency = 1
			f.BorderSizePixel = 0
			f.Active = true
			f.Parent = spotGui
			sm.shields[i] = f
		end
	end
	local a, b, c, d = sm.shields[1], sm.shields[2], sm.shields[3], sm.shields[4]
	a.Position, a.Size = UDim2.fromOffset(-ext, -ext), UDim2.fromOffset(view.X + ext * 2, math.max(0, y + ext))
	b.Position, b.Size = UDim2.fromOffset(-ext, y + h), UDim2.fromOffset(view.X + ext * 2, math.max(0, view.Y - y - h + ext))
	c.Position, c.Size = UDim2.fromOffset(-ext, y), UDim2.fromOffset(math.max(0, x + ext), h)
	d.Position, d.Size = UDim2.fromOffset(x + w, y), UDim2.fromOffset(math.max(0, view.X - x - w + ext), h)
	for _, f in sm.shields do
		f.Visible = true
	end
end
-- the dark's strength this frame; the spot still wanted (nil: gone, or its button was just pressed)
function sm.begin(spot: Spot?, dt: number): Spot?
	local now = os.clock()
	if spot then
		local id: any = spot.key or spot.target
		if id ~= sm.spent then
			sm.spent = nil
		elseif now - sm.spentAt < SM.Spent then
			spot = nil
		else
			sm.spent = nil -- (the server said no: it shows again)
		end
	end
	sm.watch(if spot then spot.click else nil)
	if not spot then
		fx.edgeAt = nil -- (the next one off screen starts without "THIS WAY!")
	end
	if spot then
		sm.last = now
		spotPlain = spot.plain == true
		spotDimNow += ((spot.dim or G.SpotDim) - spotDimNow) * (1 - math.exp(-dt * 10))
		sm.near += ((spot.near or 1) - sm.near) * (1 - math.exp(-dt * 12))
	end
	-- (no wait under a window, or once the tutorial shows nothing: a cutscene, SKIP, the end)
	local want = spot ~= nil or (sm.spent == nil and sm.live and now - sm.last < SM.Grace and not windowOpen())
	sm.p = math.clamp(sm.p + (if want then dt / SM.FadeIn else -dt / SM.FadeOut), 0, 1)
	spotAlpha = sm.ease(sm.p)
	if sm.p <= 0 then
		spotTarget, sm.key, sm.part, sm.cap, sm.capA, sm.under = nil, nil, nil, "", 0, false
		sm.shield(false, 0, 0, 0, 0, Vector2.zero, 0)
		spotHole.Visible, spotPointer.Visible, spotCaption.Visible, spotCorner.Visible = false, false, false, false
		for _, d in dims do
			d.Visible = false
			d.Active = false
		end
	end
	return spot
end
-- the hole on its way to (tx, ty, tw, th), then on it
function sm.move(spot: Spot, tx: number, ty: number, tw: number, th: number, s: number, dt: number)
	local now = os.clock()
	local id: any = spot.key or spot.target
	local fresh = spotTarget == nil
	if id ~= spotTarget or spot.part ~= sm.part then
		if fresh then -- it closes in from a wider frame
			local g = SM.Grow * s
			sm.from = { tx - g, ty - g, tw + g * 2, th + g * 2 }
		else
			sm.from = { cur.x, cur.y, cur.w, cur.h }
		end
		sm.t0 = now
		if id ~= spotTarget then
			spotSince = now
		end
		spotTarget, sm.key, sm.part = id, id, spot.part
	end
	local u = math.clamp((now - sm.t0) / SM.Glide, 0, 1)
	if u < 1 then
		local e, f = sm.ease(u), sm.from
		cur.x, cur.y = f[1] + (tx - f[1]) * e, f[2] + (ty - f[2]) * e
		cur.w, cur.h = f[3] + (tw - f[3]) * e, f[4] + (th - f[4]) * e
	else
		local k = 1 - math.exp(-dt * 30)
		cur.x += (tx - cur.x) * k
		cur.y += (ty - cur.y) * k
		cur.w += (tw - cur.w) * k
		cur.h += (th - cur.h) * k
	end
	local feather = if spotPlain then math.min(math.min(tw, th) * SM.World, SM.WorldMax * s) else SM.Feather * s
	local core = if spotPlain then feather * SM.WorldCore else 0
	local k = if fresh then 1 else 1 - math.exp(-dt * 12)
	sm.feather += (feather - sm.feather) * k
	sm.core += (core - sm.core) * k
end
-- (2026-12-22, phone test) on a touch screen a world caption stays above the jump button's top, so off the thumbstick and
-- the token count beside it ("GO TO THE CASH BUCKET" lay over both on a 666 x 374 phone); nil: no touch controls shown
function sm.touchTop(): number?
	local j = sm.jump
	if not (j and j:IsDescendantOf(playerGui)) then
		local g = playerGui:FindFirstChild("TouchGui")
		j = g and g:FindFirstChild("JumpButton", true)
		sm.jump = j
	end
	local g = j and j:FindFirstAncestorOfClass("ScreenGui")
	if g and g.Enabled and j.Visible and j.AbsoluteSize.Y > 0 then
		return j.AbsolutePosition.Y - 14
	end
	return nil
end
-- the caption: a new text comes once the old one is gone, at its own place; the same text glides along
function sm.caption(spot: Spot?, cx: number, cy: number, s: number, still: boolean, t: number, dt: number)
	local want = if spot then spot.caption else sm.cap
	if want ~= sm.cap and sm.capA <= 0 then
		sm.cap = want
		if want ~= "" then
			setText(captionLabel, nil, want)
		end
	end
	local up = sm.cap ~= "" and want == sm.cap
	local gone = sm.capA <= 0
	sm.capA = math.clamp(sm.capA + (if up then dt / SM.CapIn else -dt / SM.CapOut), 0, 1)
	if sm.capA <= 0 then
		spotCaption.Visible = false
		return
	end
	if spot then
		local k = if gone or sm.capA < 0.4 then 1 else 1 - math.exp(-dt * 16)
		sm.cx += (cx - sm.cx) * k
		sm.cy += (cy - sm.cy) * k
	end
	local a = sm.ease(sm.capA)
	local fit = spotCaption:FindFirstChild("Fit")
	if fit and fit:IsA("UIScale") then
		fit.Scale = s * (0.9 + 0.1 * a) * (1 + (if still then 0 else 0.04 * wave(t, 6)))
	end
	spotCaption.Position = UDim2.fromOffset(sm.cx, sm.cy)
	sm.fade(a * spotAlpha)
	spotCaption.Visible = true
end

-- the bills in reach (same record; user: "evidenzia anche gli obbiettivi come ... banconote nel pile"): while the first
-- grabs' and scoops' cue shows, the Focus.Cash.Max grabbable pieces nearest the crosshair's hit (within Radius studs) glow
-- in the guide's colours: client copies, Shrink times their size and hidden inside them (a Highlight skips see-through
-- parts), under one Highlight seen through what is round them. Looked at every Every s; a piece taken drops out.
local cash: any = { of = {}, box = {}, at = 0, alpha = 0, pile = nil, params = OverlapParams.new(), model = Instance.new("Model"), hl = Instance.new("Highlight") }
cash.params.FilterType = Enum.RaycastFilterType.Include
cash.model.Name = "WH_TutorialCash"
cash.hl.Name = "WH_TutorialCashGlow"
cash.hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
cash.hl.FillColor = G.Fill
cash.hl.OutlineColor = G.Outline
cash.hl.FillTransparency = 1
cash.hl.OutlineTransparency = 1
cash.hl.Enabled = false
cash.hl.Adornee = cash.model
local function updateCash(at: Vector3?, t: number, dt: number)
	local CH = if FC and FC.Enabled == true then FC.Cash else nil
	local want = CH ~= nil and at ~= nil
	local now = os.clock()
	if want and at and now - cash.at >= CH.Every then
		cash.at = now
		local pile = find(FC.Lit.Pile)
		if pile ~= cash.pile then
			cash.pile = pile
			cash.params.FilterDescendantsInstances = if pile then { pile } else {}
		end
		local keep = {}
		-- (2026-12-22, the smooth focus) can: TutorialClient's, the bills the tool in hand can take from here
		local can = if sm.isOn() then (Guide :: any).takeable else nil
		local take = if can then can() else nil
		if pile then
			local near: { BasePart } = {}
			for _, p in workspace:GetPartBoundsInRadius(at, CH.Radius, cash.params) do
				if p:GetAttribute("Grabbable") == true and (take == nil or take(p)) then
					table.insert(near, p)
				end
			end
			table.sort(near, function(p: BasePart, q: BasePart): boolean
				return (p.Position - at).Magnitude < (q.Position - at).Magnitude
			end)
			for i = 1, math.min(if can then SM.Bills else CH.Max, #near) do
				local p = near[i]
				local c = cash.of[p]
				if not c then
					local ok, copy = pcall(function()
						return p:Clone()
					end)
					c = if ok then copy else nil
					if c then
						c:ClearAllChildren()
						for name in c:GetAttributes() do
							c:SetAttribute(name, nil)
						end
						for _, tag in c:GetTags() do -- (a copy is no cash: no script that follows a tag may take it up)
							c:RemoveTag(tag)
						end
						c.Name = "Bill"
						c.Anchored, c.CanCollide, c.CanQuery, c.CanTouch, c.CastShadow = true, false, false, false, false
						c.Transparency = 0
						cash.of[p] = c
						c.Parent = cash.model
					end
				end
				if c then
					if cash.box[p] then
						cash.box[p][3] = 1
					elseif can then -- (2026-12-22) a thick line round each bill (a Highlight's is one thin line round them all)
						local box = Instance.new("SelectionBox")
						box.LineThickness = SM.Line
						box.Color3 = G.Outline
						box.SurfaceTransparency = 1
						box.Transparency = 1
						box.Adornee = p
						box.Parent = c
						cash.box[p] = { box, 0, 1 }
					end
					keep[p] = true
					c.Size = p.Size * CH.Shrink
					c.CFrame = p.CFrame
				end
			end
		end
		for p, c in cash.of do
			if not keep[p] then
				local b = cash.box[p]
				if b and sm.isOn() and p.Parent and p:GetAttribute("Grabbable") == true then
					b[3] = 0 -- (2026-12-22) only looked away from: it fades; one taken goes at once
				else
					c:Destroy()
					cash.of[p], cash.box[p] = nil, nil
				end
			end
		end
	end
	local show = want and next(cash.of) ~= nil
	cash.alpha += ((if show then 1 else 0) - cash.alpha) * (1 - math.exp(-dt * 10))
	if not show and cash.alpha < 0.02 then
		cash.alpha = 0
		if cash.model.Parent then
			cash.hl.Enabled = false
			cash.hl.Parent = nil
			cash.model.Parent = nil
			for p, c in cash.of do
				c:Destroy()
				cash.of[p] = nil
			end
			table.clear(cash.box)
		end
		return
	end
	if cash.model.Parent == nil then
		cash.model.Parent = workspace.CurrentCamera
		cash.hl.Parent = workspace.CurrentCamera
	end
	local w = if reduced() then 0.5 else wave(t, 4.2)
	local fill = G.FillFar[2] + (G.FillFar[1] - G.FillFar[2]) * w
	cash.hl.FillTransparency = 1 - cash.alpha * (1 - fill)
	cash.hl.OutlineTransparency = 1 - cash.alpha
	cash.hl.Enabled = true
	for p, b in cash.box do -- (2026-12-22) { line, how much of it shows, where that goes }
		b[2] += (b[3] - b[2]) * (1 - math.exp(-dt * 14))
		if not sm.on then -- (switched off meanwhile)
			b[1]:Destroy()
			cash.box[p] = nil
		elseif b[3] == 0 and b[2] < 0.05 then
			cash.of[p]:Destroy()
			cash.of[p], cash.box[p] = nil, nil
		else
			b[1].Transparency = 1 - cash.alpha * b[2] * (0.75 + 0.25 * w)
		end
	end
end

-- what the upgrade step needs pressed now (nil: nothing to point at)
local function upgradeSpot(openCaption: string): Spot?
	local win = playerGui:FindFirstChild("FolkUpgrade")
	if not (win and win:IsA("ScreenGui") and win.Enabled) then
		local rail = playerGui:FindFirstChild("UpgradeRail")
		local tile = rail and rail:FindFirstChild("TileUPGRADES", true)
		if rail and rail:IsA("ScreenGui") and rail.Enabled and tile and tile:IsA("GuiObject") and tile.Visible then
			return { target = tile, click = tile, caption = openCaption, block = false, pad = 12 }
		end
		return nil
	end
	local root = win:FindFirstChild("Root")
	local stage = root and root:FindFirstChild("Stage")
	local sec = stage and stage:FindFirstChild("SecTool")
	if not stage or not sec or not sec:IsA("ScrollingFrame") then
		return nil
	end
	if not sec.Visible then
		local tab = stage:FindFirstChild("TabTool")
		if tab and tab:IsA("GuiObject") and tab.Visible then
			return { target = tab, click = tab, caption = Config.Spot.Tab, block = true, pad = 8 }
		end
		return nil
	end
	for _, id in Config.Upgrades do
		local lv = player:GetAttribute("Up_" .. id)
		if typeof(lv) == "number" and lv < 2 then
			local row = sec:FindFirstChild("Row" .. id)
			local buy = row and row:FindFirstChild("Buy")
			if row and row:IsA("GuiObject") and row.Visible and buy and buy:IsA("GuiObject") and buy.Visible then
				-- the row scrolled out of sight comes back
				local top, bottom = sec.AbsolutePosition.Y, sec.AbsolutePosition.Y + sec.AbsoluteSize.Y
				if row.AbsolutePosition.Y < top - 2 or row.AbsolutePosition.Y + row.AbsoluteSize.Y > bottom + 2 then
					sec.CanvasPosition = Vector2.new(0, math.max(0, row.Position.Y.Offset - 4))
				end
				return { target = row, click = buy, caption = Config.Spot.Buy, block = true, pad = 8, clear = stage:FindFirstChild("TokenPill") :: any }
			end
			return nil
		end
	end
	return nil
end

local function updateSpot(spot: Spot?, t: number, dt: number)
	local k = 1 - math.exp(-dt * 14)
	local smooth = sm.isOn() -- (2026-12-22) the smooth spot, above
	if smooth ~= sm.on then
		sm.switch(smooth)
	end
	if smooth then
		spot = sm.begin(spot, dt)
		if sm.p <= 0 then
			return
		end
	elseif not spot then
		spotTarget = nil
		spotAlpha += (0 - spotAlpha) * (1 - math.exp(-dt * 18))
		if spotAlpha < 0.02 then
			spotAlpha = 0
			spotHole.Visible = false
			spotPointer.Visible = false
			spotCaption.Visible = false
			spotCorner.Visible = false
			for _, d in dims do
				d.Visible = false
				d.Active = false
			end
			return
		end
	else
		spotAlpha += (1 - spotAlpha) * k
		spotPlain = spot.plain == true -- (2026-12-20) kept while it fades out
		spotDimNow += ((spot.dim or G.SpotDim) - spotDimNow) * k
	end
	local s = fitScale()
	local inset = GuiService:GetGuiInset()
	local view = workspace.CurrentCamera.ViewportSize
	if spot then
		local pad = spot.pad * s
		local tx, ty, tw, th
		if spot.rect then -- (2026-12-20) the focus: its hole in the spotlight's pixels
			tx, ty, tw, th = spot.rect[1] - pad, spot.rect[2] - pad, spot.rect[3] + pad * 2, spot.rect[4] + pad * 2
		else
			local target = spot.target :: GuiObject
			local p, size = target.AbsolutePosition + inset, target.AbsoluteSize
			tx, ty, tw, th = p.X - pad, p.Y - pad, size.X + pad * 2, size.Y + pad * 2
		end
		local id = spot.key or spot.target
		if smooth then
			sm.move(spot, tx, ty, tw, th, s, dt)
			k = 0 -- (it moved the hole)
		elseif id ~= spotTarget then
			if spotTarget == nil and spotAlpha < 0.1 then
				-- it closes in on the button from a wider frame
				local grow = 90 * s
				cur.x, cur.y, cur.w, cur.h = tx - grow, ty - grow, tw + grow * 2, th + grow * 2
			end
			spotTarget = id
			spotSince = os.clock()
		end
		cur.x += (tx - cur.x) * k
		cur.y += (ty - cur.y) * k
		cur.w += (tw - cur.w) * k
		cur.h += (th - cur.h) * k
	end
	local x, y = math.floor(cur.x + 0.5), math.floor(cur.y + 0.5)
	local w, h = math.max(0, math.floor(cur.w + 0.5)), math.max(0, math.floor(cur.h + 0.5))
	local dim = 1 - (1 - spotDimNow) * spotAlpha * (if smooth then sm.near else 1)
	-- (2026-12-22) the soft edge: fe px of fade from in px inside the hole outward (its image not there yet: a plain edge)
	local soft = smooth and spotCorner.IsLoaded
	local fe = if soft then math.max(2, math.floor(sm.feather + 0.5)) else 0
	local out = if soft then fe - math.floor(math.min(sm.core, w * 0.4, h * 0.4) + 0.5) else 0
	local ox, oy, ow, oh = x - out, y - out, w + out * 2, h + out * 2
	local block = spot ~= nil and spot.block and os.clock() - spotSince < G.SpotBlockSeconds
	local top, bottom, left, right = dims[1], dims[2], dims[3], dims[4]
	local ext = SPOT_EXT -- (2026-12-20) 0, or past the screen's edges (the focus)
	top.Position, top.Size = UDim2.fromOffset(-ext, -ext), UDim2.fromOffset(view.X + ext * 2, math.max(0, oy + ext))
	bottom.Position, bottom.Size = UDim2.fromOffset(-ext, oy + oh), UDim2.fromOffset(view.X + ext * 2, math.max(0, view.Y - oy - oh + ext))
	left.Position, left.Size = UDim2.fromOffset(-ext, oy), UDim2.fromOffset(math.max(0, ox + ext), oh)
	right.Position, right.Size = UDim2.fromOffset(ox + ow, oy), UDim2.fromOffset(math.max(0, view.X - ox - ow + ext), oh)
	for _, d in dims do
		d.BackgroundTransparency = dim
		d.Visible = true
		d.Active = block
	end
	if smooth then
		sm.shield(block, x, y, w, h, view, ext)
	end
	local r = if spotPlain then math.clamp(math.min(w, h) * 0.3, 12, 40) else math.clamp(math.min(w, h) * 0.22, 8, 26)
	spotCorner.Position, spotCorner.Size = UDim2.fromOffset(ox, oy), UDim2.fromOffset(ow, oh)
	spotCorner.SliceScale = if soft then fe / SM.SoftCorner else r / 30
	spotCorner.ImageTransparency = dim
	spotCorner.Visible = true
	spotHole.Position, spotHole.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
	spotHole.Visible = true
	corners(spotRing, r)
	corners(spotRingInk, r)
	corners(spotShine, r)
	local still = reduced()
	local pulse = if still then 1 else wave(t, 6)
	local ringStroke = spotRing:FindFirstChildOfClass("UIStroke")
	local inkStroke = spotRingInk:FindFirstChildOfClass("UIStroke")
	if ringStroke and inkStroke then
		-- (2026-12-20) a focus on the world has no ring (user: only the rest of the screen dimmed)
		ringStroke.Thickness = (4 + 2 * pulse) * s
		ringStroke.Transparency = if spotPlain then 1 else 1 - spotAlpha
		inkStroke.Thickness = ringStroke.Thickness + 3 * s
		inkStroke.Transparency = if spotPlain then 1 else 1 - spotAlpha
	end
	local rippleStroke = spotRipple:FindFirstChildOfClass("UIStroke")
	if rippleStroke then
		if still or spotPlain then
			spotRipple.Visible = false
		else
			local f = (t / 1.1) % 1
			local grow = 46 * s * f
			spotRipple.Visible = true
			spotRipple.Size = UDim2.new(1, grow, 1, grow)
			corners(spotRipple, r + grow / 2)
			rippleStroke.Thickness = (5 * (1 - f) + 1) * s
			rippleStroke.Transparency = 1 - (1 - f) * 0.85 * spotAlpha
		end
	end
	if still or spotPlain then
		spotShine.Visible = false
	else
		local c = (t / 1.7) % 1 -- the sweep crosses in the first 0.6 s of every 1.7 s
		local q = math.clamp(c / 0.36, 0, 1)
		q = q * q * (3 - 2 * q)
		spotShine.Visible = c < 0.36
		spotShineGrad.Offset = Vector2.new(-1 + 2 * q, 0)
	end
	if not spot then
		spotPointer.Visible = false
		if smooth then
			sm.caption(nil, 0, 0, s, still, t, dt)
		else
			spotCaption.Visible = false
		end
		return
	end
	-- the hand taps the thing to click (2026-12-20: a focus without one has none)
	local cp, cs = Vector2.new(x, y), Vector2.new(w, h)
	if spot.click then
		cp, cs = spot.click.AbsolutePosition + inset, spot.click.AbsoluteSize
		local tap = if still then 0 else math.abs(math.sin(t * 5.2)) ^ 0.7
		local tip = cp + Vector2.new(cs.X * 0.68, cs.Y * 0.68) + Vector2.new(1, 1) * (16 * s * tap)
		spotPointer.Position = UDim2.fromOffset(tip.X, tip.Y)
		spotPointer.Visible = not smooth or spotAlpha > 0.35
		local fit = spotPointer:FindFirstChild("Fit")
		if fit and fit:IsA("UIScale") then
			fit.Scale = s
		end
	else
		spotPointer.Visible = false
	end
	if spot.caption == "" and not smooth then
		spotCaption.Visible = false
		return
	end
	-- the caption (a pill): above the hole over the thing to click, or under the hole, or beside it at a side edge (the
	-- game's block, with UPGRADES, is at the left edge since 2026-11-21: the caption goes right of the whole block, level
	-- with the hole, so it covers no other tile; Agent B)
	if not smooth then
		setText(captionLabel, nil, spot.caption)
	end
	local cfit = spotCaption:FindFirstChild("Fit")
	if not smooth and cfit and cfit:IsA("UIScale") then
		cfit.Scale = s * (1 + (if still then 0 else 0.04 * wave(t, 6)))
	end
	local halfW, halfH = spotCaption.AbsoluteSize.X / 2, spotCaption.AbsoluteSize.Y / 2
	local cx, cy = cp.X + cs.X / 2, y - halfH - 12 * s
	local room = if smooth and sm.under then 30 * s else 0 -- (2026-12-22) under the hole it stays there until there is room above
	if x + w / 2 > view.X - 220 * s then
		cx, cy = x - halfW - 16 * s, y + h / 2
	elseif x + w / 2 < 220 * s then
		local edge = x + w
		local node: Instance? = spot.target
		while node and node.Parent and not node.Parent:IsA("LayerCollector") do
			node = node.Parent
		end
		if node and node:IsA("GuiObject") and node.AbsoluteSize.X > 0 then
			edge = math.max(edge, node.AbsolutePosition.X + inset.X + node.AbsoluteSize.X)
		end
		cx, cy = edge + halfW + 12 * s, y + h / 2
	elseif cy - halfH < 8 + room then
		cy = y + h + halfH + 12 * s
	end
	if spot.side == "left" then -- (2026-12-20) the rack viewer's BUY: above it the pill covered the item's last stat
		cx, cy = x - halfW - 16 * s, y + h / 2
	end
	-- (2026-12-20) a focus's caption never covers the mission panel (under the hole then)
	local clear = (Guide :: any).keepClear :: GuiObject?
	if spot.rect and clear and clear.Parent and clear.AbsoluteSize.X > 0 then
		local p = clear.AbsolutePosition + inset
		local q = p + clear.AbsoluteSize
		if cx + halfW > p.X and cx - halfW < q.X and cy + halfH > p.Y and cy - halfH < q.Y + room then
			cx, cy = cp.X + cs.X / 2, y + h + halfH + 12 * s
		end
	end
	if smooth and spot.clear and spot.clear.AbsoluteSize.X > 0 then -- (2026-12-22) UPGRADES v3: left of the token balance, not over it
		local p = spot.clear.AbsolutePosition + inset
		local q = p + spot.clear.AbsoluteSize
		if cx + halfW > p.X and cx - halfW < q.X and cy + halfH > p.Y and cy - halfH < q.Y then
			cx = p.X - halfW - 8 * s
		end
	end
	cx = math.clamp(cx, halfW + 8, view.X - halfW - 8)
	cy = math.clamp(cy, halfH + 8, view.Y - halfH - 8) -- (2026-12-20) a focus hole may sit at the screen's edge
	if smooth then
		sm.under = cy > y + h
		local low = if spot.rect then sm.touchTop() else nil
		if low and cy + halfH > low + inset.Y then
			cy = low + inset.Y - halfH
		end
		sm.caption(spot, cx, cy, s, still, t, dt)
		return
	end
	spotCaption.Position = UDim2.fromOffset(cx, cy)
	spotCaption.Visible = true
end

-- the cue under the crosshair
local cueAlpha = 0
local function updateCue(text: string?, t: number, dt: number)
	-- (2026-12-22, the smooth focus) a new text comes once the old one has gone
	local swap = text ~= nil and cueFrame.Visible and cueLabel.Text ~= text and cueAlpha > 0.08 and sm.isOn()
	cueAlpha += ((if text and not swap then 1 else 0) - cueAlpha) * (1 - math.exp(-dt * (if swap then 26 else 10)))
	if cueAlpha < 0.02 then
		cueFrame.Visible = false
		return
	end
	if text and not swap then
		setText(cueLabel, cueDrop, text)
	end
	local view = workspace.CurrentCamera.ViewportSize
	local s = fitScale()
	cueFrame.Position = UDim2.fromOffset(view.X / 2, view.Y / 2 + 84 * s)
	local fit = cueFrame:FindFirstChild("Fit")
	if fit and fit:IsA("UIScale") then
		fit.Scale = s * (0.9 + 0.1 * cueAlpha) * (1 + (if reduced() then 0 else 0.05 * wave(t, 7)))
	end
	local tr = 1 - cueAlpha
	cueLabel.TextTransparency = tr
	local st = cueLabel:FindFirstChildOfClass("UIStroke")
	if st then
		st.Transparency = tr
	end
	if cueDrop then
		cueDrop.TextTransparency = tr
		local ds = cueDrop:FindFirstChildOfClass("UIStroke")
		if ds then
			ds.Transparency = tr
		end
	end
	cueFrame.Visible = true
end

-- ===== the mountain's outline (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest) =====
-- A Highlight draws nothing on a part with any Transparency (so the proxy above shows no glow), so the outline adorns
-- opaque columns built here and sunk under the pile's surface: unseen, but with the pile's silhouette. Built over a few
-- frames within OL.Budget ms each (the pile has 15-21k pieces) and removed the same way once it has faded out.
-- While it shows, the pieces are followed per cell (taken, revealed, and Sweep a frame looked at again for slides:
-- VaultSystem moves a sliding piece instead of taking it out). A cell whose highest piece went lower brings the columns
-- round it down to Sink under what is left, at once, so none can stick out of a fresh hole. A full rebuild comes only
-- when VaultSystem replaced the pile, or after Refit pieces came or went (at most every Rebuild seconds). (Independent
-- review 2026-12-12: the first version rebuilt on a changed piece count every 5 s, too often while a crew dug, and
-- never when a take revealed a piece under it.)
local OL = (Config :: any).Outline
local olHL = Instance.new("Highlight")
olHL.Name = "WH_MountainOutline"
olHL.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
olHL.FillColor = OL.Color
olHL.OutlineColor = OL.Color
olHL.FillTransparency = 1
olHL.OutlineTransparency = 1
olHL.Enabled = false
local olModel: Model? = nil -- the columns shown
local olSrc: Instance? = nil -- the pile they come from
local olBuilding = false
local olCheck = 0
local olAlpha = 0
local olWant = false
local olCells: { [number]: BasePart } = {} -- cell -> the shown column over it
local olKeyOf: { [Instance]: number } = {} -- piece -> its cell
local olTopOf: { [Instance]: number } = {} -- piece -> its top (world Y)
local olInCell: { [number]: { [Instance]: number } } = {} -- cell -> its pieces' tops
local olList: { BasePart } = {} -- the pieces followed, for the sweep
local olSweep = 1
local olDirty: { [number]: boolean } = {} -- cells whose highest point may have gone down
local olChanges = 0 -- pieces that came or went since the last build started
local olConns: { RBXScriptConnection } = {}
local olWatched: Instance? = nil
local function olKey(ix: number, iz: number): number
	return (ix + 512) * 1024 + (iz + 512)
end
local function olTop(c: BasePart): number -- the piece's highest point (world Y)
	local cf, sz = c.CFrame, c.Size
	return cf.Y + 0.5 * (math.abs(cf.RightVector.Y) * sz.X + math.abs(cf.UpVector.Y) * sz.Y + math.abs(cf.LookVector.Y) * sz.Z)
end
-- follow a piece (again): its cell and top; a piece that left a cell or went lower marks that cell
local function olTrack(c: BasePart)
	local at = c.Position
	local k = olKey(math.floor(at.X / OL.Cell), math.floor(at.Z / OL.Cell))
	local top = olTop(c)
	local was = olKeyOf[c]
	if was then
		local wasTop = olTopOf[c]
		if was == k and wasTop and math.abs(wasTop - top) < 0.01 then
			return
		end
		local set = olInCell[was]
		if set then
			set[c] = nil
		end
		olDirty[was] = true
	else
		table.insert(olList, c)
	end
	olKeyOf[c], olTopOf[c] = k, top
	local set = olInCell[k]
	if not set then
		set = {}
		olInCell[k] = set
	end
	set[c] = top
end
local function olUntrack(c: Instance)
	local k = olKeyOf[c]
	if not k then
		return
	end
	olKeyOf[c], olTopOf[c] = nil, nil
	local set = olInCell[k]
	if set then
		set[c] = nil
	end
	olDirty[k] = true
end
-- the columns over a cell's 3 x 3 come down to cap (a column stands under its 3 x 3's lowest point)
local function olLower(k: number, cap: number)
	local ix, iz = k // 1024 - 512, k % 1024 - 512
	local floorY = OL.Floor :: number
	for dx = -1, 1 do
		for dz = -1, 1 do
			local nk = olKey(ix + dx, iz + dz)
			local p = olCells[nk]
			if p then
				if not p.Parent then
					olCells[nk] = nil
				elseif p.Position.Y + p.Size.Y / 2 > cap then
					if cap - floorY < OL.MinHeight then
						olCells[nk] = nil
						p:Destroy()
					else
						local at = p.Position
						p.Size = Vector3.new(p.Size.X, cap - floorY, p.Size.Z)
						p.CFrame = CFrame.new(at.X, (cap + floorY) / 2, at.Z)
					end
				end
			end
		end
	end
end
local function olFlush() -- each marked cell: the columns round it under what is left in it
	for k in olDirty do
		local hi = OL.Floor :: number
		local set = olInCell[k]
		if set then
			for _, top in set do
				if top > hi then
					hi = top
				end
			end
		end
		olLower(k, hi - OL.Sink)
	end
	table.clear(olDirty)
end
local function olUnwatch()
	for _, c in olConns do
		c:Disconnect()
	end
	table.clear(olConns)
	olWatched = nil
end
local function olForget()
	olCells = {}
	olList = {}
	olSweep = 1
	table.clear(olKeyOf)
	table.clear(olTopOf)
	table.clear(olInCell)
	table.clear(olDirty)
end
local function olWatch(src: Instance)
	olUnwatch()
	olWatched = src
	table.insert(olConns, src.ChildRemoved:Connect(function(c: Instance)
		if olKeyOf[c] then
			olUntrack(c)
			olChanges += 1
		end
	end))
	table.insert(olConns, src.ChildAdded:Connect(function(c: Instance)
		if c:IsA("BasePart") then
			olTrack(c)
			olChanges += 1
		end
	end))
end
-- an old model goes a few parts a frame (not some 1,000 parts out of the world in one frame)
local function olDrop(m: Model)
	task.spawn(function()
		local budget, t0 = OL.Budget / 1000, os.clock()
		for i, p in m:GetChildren() do
			p:Destroy()
			if i % 16 == 0 and os.clock() - t0 > budget then
				task.wait()
				t0 = os.clock()
			end
		end
		m:Destroy()
	end)
end
local function olBuild(src: Instance)
	olBuilding = true
	olSrc = src
	if olWatched ~= src then
		olForget()
		olWatch(src)
	end
	olChanges = 0
	task.spawn(function()
		local cell, floorY, step = OL.Cell :: number, OL.Floor :: number, OL.Step :: number
		local budget, t0 = OL.Budget / 1000, os.clock()
		local function stop(m: Model?): boolean
			if olWant and olSrc == src and src.Parent then
				return false
			end
			if m then
				olDrop(m)
			end
			if olSrc == src then
				olSrc = nil
			end
			olBuilding = false
			return true
		end
		local function pace(m: Model?): boolean -- the frame's time is used up: wait; true once stopped
			if os.clock() - t0 < budget then
				return false
			end
			task.wait()
			t0 = os.clock()
			return stop(m)
		end
		-- every piece followed (again)
		for i, c in src:GetChildren() do
			if c:IsA("BasePart") and c.Parent == src then
				olTrack(c)
			end
			if i % 64 == 0 and pace(nil) then
				return
			end
		end
		-- the highest point in each cell
		local tops: { [number]: number } = {}
		for k, set in olInCell do
			local hi = nil
			for _, top in set do
				if not hi or top > hi then
					hi = top
				end
			end
			tops[k] = hi
		end
		-- each column: the lowest of its 3 x 3 cells' highest points, Sink under it (an empty neighbour: the floor), in
		-- Step steps; rows along X of the same height become one part
		local rows: { [number]: { { number } } } = {}
		for k in tops do
			local ix, iz = k // 1024 - 512, k % 1024 - 512
			local low = math.huge
			for dx = -1, 1 do
				for dz = -1, 1 do
					low = math.min(low, tops[olKey(ix + dx, iz + dz)] or floorY)
				end
			end
			local top = math.floor((low - OL.Sink) / step) * step
			if top - floorY >= OL.MinHeight then
				local row = rows[iz]
				if not row then
					row = {}
					rows[iz] = row
				end
				table.insert(row, { ix, top })
			end
		end
		table.clear(olDirty) -- the new columns already stand under what is there now
		local m = Instance.new("Model")
		m.Name = "WH_MountainColumns"
		m.Parent = workspace.CurrentCamera
		local cells: { [number]: BasePart } = {}
		local made = 0
		for iz, row in rows do
			table.sort(row, function(p, q)
				return p[1] < q[1]
			end)
			local i = 1
			while i <= #row do
				local j = i
				while j < #row and row[j + 1][1] == row[j][1] + 1 and row[j + 1][2] == row[i][2] do
					j += 1
				end
				local top = row[i][2]
				local p = Instance.new("Part")
				p.Name = "Column"
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				p.CastShadow = false
				p.Material = Enum.Material.SmoothPlastic
				p.Color = OL.Inner
				p.Size = Vector3.new((j - i + 1) * cell, top - floorY, cell)
				p.CFrame = CFrame.new((row[i][1] + (j - i + 1) / 2) * cell, (top + floorY) / 2, (iz + 0.5) * cell)
				p.Parent = m
				for x = i, j do
					cells[olKey(row[x][1], iz)] = p
				end
				made += 1
				if made % 8 == 0 and pace(m) then
					return
				end
				i = j + 1
			end
		end
		if stop(m) then
			return
		end
		local old = olModel
		olModel = m
		olCells = cells -- (cells marked while it was made are brought down on the next frame)
		olHL.Adornee = m
		olHL.Parent = workspace.CurrentCamera
		if old then
			olDrop(old)
		end
		olBuilding = false
	end)
end
local function updateOutline(want: boolean, t: number, dt: number)
	olWant = want
	if want and not olBuilding then
		local src = find(OL.Path)
		local now = os.clock()
		if src and src ~= olSrc then
			olCheck = now + OL.Rebuild
			olBuild(src)
		elseif src and olChanges >= OL.Refit and now >= olCheck then
			olCheck = now + OL.Rebuild
			olBuild(src)
		end
	end
	if olModel and not olBuilding then
		-- the sweep: Sweep pieces a frame looked at again (a slide moves a piece without taking it out)
		local n = #olList
		for _ = 1, math.min(OL.Sweep, n) do
			if olSweep > n then
				olSweep = 1
			end
			local c = olList[olSweep]
			if olKeyOf[c] and c.Parent == olSrc then
				olTrack(c)
				olSweep += 1
			else
				if olKeyOf[c] then
					olUntrack(c)
				end
				olList[olSweep] = olList[n] -- no longer followed: out of the list
				olList[n] = nil
				n -= 1
			end
		end
		olFlush()
	end
	olAlpha += ((if want and olModel then 1 else 0) - olAlpha) * (1 - math.exp(-dt * 6))
	if not want and olAlpha < 0.02 then
		olAlpha = 0
		olHL.Enabled = false
		if not olBuilding and (olModel or olWatched) then
			olHL.Adornee = nil
			if olModel then
				olDrop(olModel)
			end
			olModel = nil
			olSrc = nil
			olUnwatch()
			olForget()
			olChanges = 0
		end
		return
	end
	-- the breath: in (strongest) and out over Period seconds
	local b = if reduced() then 1 else wave(t, 2 * math.pi / OL.Period)
	olHL.OutlineTransparency = 1 - olAlpha * (1 - (OL.Breath[2] + (OL.Breath[1] - OL.Breath[2]) * b))
	olHL.FillTransparency = 1 - olAlpha * (1 - (OL.Fill[1] + (OL.Fill[2] - OL.Fill[1]) * b))
	olHL.Enabled = olModel ~= nil
end

-- ===== every frame =====
function Guide.update(view: View?, dt: number, outline: boolean?)
	local t = os.clock()
	updateOutline(outline == true, t, dt)
	local key: string? = if view and view.target and Config.Targets[view.target] then view.target else nil
	setHighlights(key)
	pulseHighlights(t, key ~= nil and Guide.there(key))
	updateArrow(key)
	animateGoal(t)
	-- (2026-12-20) the upgrade step's spot, else the focus (TutorialClient), and the bills in reach
	local focus = if view then view.focus else nil
	sm.live = view ~= nil
	local spot = if view and view.spot then upgradeSpot(view.openCaption or "") elseif focus then focusSpot(focus) else nil
	updateSpot(spot, t, dt)
	;(Guide :: any).focusOn = spot ~= nil and spot == fx.out
	updateCash(if focus and focus.cash then focus.cash elseif view then view.cash else nil, t, dt)
	-- (2026-12-22, smooth) no text under the crosshair over an open window
	updateCue(if view and not (sm.isOn() and windowOpen()) then view.cue else nil, t, dt)
	spotGui.Enabled = spotAlpha > 0 or cueFrame.Visible
end

return Guide
