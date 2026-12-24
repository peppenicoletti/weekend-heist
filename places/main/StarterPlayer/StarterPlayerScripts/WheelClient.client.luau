--!strict
-- WheelClient (Agent B, 2026-11-28, record B-2026-11-28-spin-wheel): the lobby's LUCKY WHEEL on this client (server:
-- ServerScriptService/WheelService; prizes and odds: Shared.WheelConfig).
--   * The wall wheel (Workspace.Lobby.Wheel.Spinner) turns for this player's own spins only (B, 2026-12-07, record
--     B-2026-12-07-wheel-per-player: every player has their own wheel, all can spin at once, nobody waits for or watches
--     another player's spin): the server's "Result" gives Target / Turns / At / Time, and the wheel turns from where it
--     rests on this client. One ease-out curve, the pointer flapper pushed by each peg and springing back, a tick for every
--     peg, chasing bulbs. The parts move on this client only (BulkMoveTo); the server never moves them.
--   * The prompt (E) opens a full-screen window (B, 2026-11-29, record B-2026-11-29-wheel-gui): a 2D copy of the wheel
--     that turns with the wall wheel, GET SPINS (your spins, the free-spin timer, BUY 1 SPIN with the price read from
--     Roblox, only when the player attribute WheelPaid is true), the odds of every prize (they add up to 100%) and SPIN.
--   * After this player's spin, the prize card shows when the wheel stops.

local ContextActionService = game:GetService("ContextActionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("WheelConfig"))
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig"))
local Icons = ReplicatedStorage:WaitForChild("UiIcons")
-- (B, 2026-12-01, mobile UI audit W1/W2/K7) the device rules (touch / small screen layout) and the kit's HUD cover
local Device = require(Shared:WaitForChild("Device"))
local Kit = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local remote = remotes:WaitForChild("Wheel") :: RemoteEvent
local shopRemote = remotes:WaitForChild("RobuxShop") :: RemoteEvent

local wheel = workspace:WaitForChild("Lobby"):WaitForChild("Wheel") :: Model
local spinner = wheel:WaitForChild("Spinner") :: Model
local frameModel = wheel:WaitForChild("Frame") :: Model
local flapper = frameModel:WaitForChild("Flapper") :: Model
local bulbFolder = frameModel:WaitForChild("Bulbs")
local prompt = wheel:WaitForChild("PromptPart"):WaitForChild("WheelPrompt") :: ProximityPrompt
local status = wheel:WaitForChild("Sign"):WaitForChild("Board"):WaitForChild("Status") :: TextLabel
local WF = wheel:GetPivot() -- local x = the viewer's right, y = up, z = toward the viewer

local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local RAYS = "rbxassetid://93979830959052"
local COLOR: { [string]: { Color3 } } = {
	lime = { hex("8CFF00"), hex("12E600"), hex("00A81A") }, gold = { hex("FFE600"), hex("FF8A00"), hex("B85A00") },
	red = { hex("FF1F2A"), hex("D8000F"), hex("9E0008") }, purple = { hex("CC00FF"), hex("8A00F0"), hex("5E00B0") },
	blue = { hex("00BFFF"), hex("0062FF"), hex("003BB3") }, orange = { hex("FFA200"), hex("D96A00"), hex("8F4600") },
	jackpot = { hex("FFD400"), hex("3A1F75"), hex("12082A") }, grey = { hex("A7A7BC"), hex("6E6E86"), hex("44445A") },
}

----------------------------------------------------------------------------------------------------
-- the wall wheel
----------------------------------------------------------------------------------------------------
local spinParts: { BasePart } = {}
local spinOffsets: { CFrame } = {}
for _, d in spinner:GetDescendants() do
	if d:IsA("BasePart") and not d:FindFirstAncestorOfClass("ViewportFrame") then
		table.insert(spinParts, d)
		table.insert(spinOffsets, WF:ToObjectSpace(d.CFrame))
	end
end
local spinCFs: { CFrame } = table.create(#spinParts)

local pin = flapper:WaitForChild("Pin") :: BasePart
local hinge = WF * CFrame.new(WF:PointToObjectSpace(pin.Position))
local flapParts: { BasePart } = {}
local flapOffsets: { CFrame } = {}
for _, d in flapper:GetDescendants() do
	if d:IsA("BasePart") then
		table.insert(flapParts, d)
		table.insert(flapOffsets, hinge:ToObjectSpace(d.CFrame))
	end
end
local flapCFs: { CFrame } = table.create(#flapParts)

local HINGE_Y = WF:PointToObjectSpace(pin.Position).Y
local FLAP_LEN = 1.9 -- hinge to tip
local PEG_R, PEG_HALF = 4.18, 0.15
local DEG = Config.Degrees
-- the window's 2D wheel (built below) follows the wall wheel: its turning face, its pointer, its rim bulbs
local guiSpin: GuiObject? = nil
local guiPointer: GuiObject? = nil
local guiBulbs: { GuiObject } = {}

local angle = (wheel:GetAttribute("Angle") :: number?) or 0
local function setAngle(a: number)
	angle = a
	local rot = WF * CFrame.Angles(0, 0, -math.rad(a))
	for i, off in spinOffsets do
		spinCFs[i] = rot * off
	end
	workspace:BulkMoveTo(spinParts, spinCFs, Enum.BulkMoveMode.FireCFrameChanged)
	if guiSpin then
		guiSpin.Rotation = a
	end
end
local function setFlap(deg: number)
	local h = hinge * CFrame.Angles(0, 0, math.rad(deg))
	for i, off in flapOffsets do
		flapCFs[i] = h * off
	end
	workspace:BulkMoveTo(flapParts, flapCFs, Enum.BulkMoveMode.FireCFrameChanged)
end

-- where the nearest peg holds the flapper's tip (degrees, 0 = hanging free). Pegs sit on each slice's leading edge.
local function flapContact(a: number): number
	local pa = (a - DEG / 2) % DEG
	if pa > DEG / 2 then
		pa -= DEG
	end
	local r = math.rad(pa)
	local xp, yp = PEG_R * math.sin(r), PEG_R * math.cos(r)
	local s = math.clamp((xp + 0.32) / FLAP_LEN, -1, 1)
	local d = math.asin(s)
	if d <= 0 then
		return 0
	end
	local yTip = HINGE_Y - FLAP_LEN * math.cos(d)
	if yp + PEG_HALF < yTip then
		return 0 -- the peg has dropped under the tip: it slipped off
	end
	return math.deg(d)
end

-- sounds (licensed: the game's own and Pro Sound Effects)
local function sound(id: string, vol: number, speed: number?, parent: Instance?): Sound
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = vol
	s.PlaybackSpeed = speed or 1
	s.Parent = parent or SoundService
	return s
end
-- (B, 2026-12-17, record B-2026-12-17-licensed-audio) the peg tick was the old GrabClink, an ElevenLabs
-- free-plan clip (not licensed for a game that sells): now Gambling Chips 1 (Pro Sound Effects, Roblox-licensed), the
-- Jackpot Gauntlet's reel tick, cut to its first clack (0.04-0.12 s, measured from the waveform)
local TICK_ID = "rbxassetid://9114551884"
local ticks: { Sound } = {}
for i = 1, 4 do
	local t = sound(TICK_ID, 0.35, 1.7, pin)
	t.PlaybackRegionsEnabled = true
	t.PlaybackRegion = NumberRange.new(0.04, 0.12)
	t.RollOffMaxDistance = 60
	t.RollOffMinDistance = 8
	ticks[i] = t
end
local tickN, lastTick = 0, 0
local function tick(strength: number)
	local now = os.clock()
	if now - lastTick < 0.03 then
		return
	end
	lastTick = now
	tickN = tickN % #ticks + 1
	local t = ticks[tickN]
	t.Volume = 0.18 + 0.3 * strength
	t.PlaybackSpeed = 1.55 + math.random() * 0.3
	t.TimePosition = 0.04
	t:Play()
end
local whoosh = sound("rbxassetid://9120972444", 0.6, 0.9)
local smallWin = sound("rbxassetid://131274456707506", 0.6)
local bigWin = sound("rbxassetid://9119220836", 0.75)
local coins = sound("rbxassetid://95449607399192", 0.45)

-- bulbs: a slow marquee at rest, a fast chase while turning, a flash on the stop
local bulbs: { BasePart } = {}
for i = 1, 24 do
	local b = bulbFolder:FindFirstChild("Bulb" .. i) :: BasePart?
	if b then
		bulbs[i] = b
	end
end
local BULB_A, BULB_B, BULB_OFF = hex("FFF3B0"), hex("FF5CF0"), hex("5A2A6E")
local flashUntil, flashColor = 0, BULB_A
local function paintBulbs(now: number, turning: boolean)
	local flash = now < flashUntil
	local on = math.floor(now * 8) % 2 == 0
	local fast = math.floor(now * 18)
	local slow = math.floor(now / 0.6) % 2
	local function col(i: number): Color3
		if flash then
			return if on then flashColor else BULB_OFF
		elseif turning then
			local k = (i + fast) % 3
			return if k == 0 then BULB_A elseif k == 1 then BULB_B else BULB_OFF
		end
		return if (i + slow) % 2 == 0 then BULB_A else BULB_B
	end
	for i, b in bulbs do
		b.Color = col(i)
	end
	for i, g in guiBulbs do
		g.BackgroundColor3 = col(i)
	end
end

-- the motion: one loop while something moves (the wheel, the flapper's spring, the bulbs near the player)
local spin: { From: number, To: number, At: number, Time: number }? = nil
local flapD, flapV = 0, 0
local lastPeg: number? = nil
local function near(): boolean
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - WF.Position).Magnitude < 140
end

setAngle(angle)
setFlap(0)

RunService.RenderStepped:Connect(function(dt: number)
	if not near() then
		return
	end
	local now = workspace:GetServerTimeNow()
	local turning = false
	local s = spin
	if s then
		local x = math.clamp((now - s.At) / s.Time, 0, 1)
		local e = 1 - (1 - x) ^ 3 -- friction: fast at the push, a long slow crawl to the stop
		setAngle(s.From + (s.To - s.From) * e)
		turning = x < 1
		local speed = 3 * (1 - x) ^ 2 * (s.To - s.From) / s.Time -- degrees per second
		local peg = math.floor((angle - DEG / 2 + 4) / DEG)
		if lastPeg and peg ~= lastPeg then
			tick(math.clamp(speed / 900, 0.15, 1))
		end
		lastPeg = peg
		if x >= 1 then
			spin = nil
			lastPeg = nil
		end
	end
	-- the flapper: pushed by a peg it rests on, otherwise a damped spring back to hanging
	local contact = flapContact(angle)
	if contact >= flapD then
		flapV = (contact - flapD) / math.max(dt, 1 / 240)
		flapD = contact
	else
		local k = 1500
		local c = 2 * 0.3 * math.sqrt(k)
		flapV += (-k * flapD - c * flapV) * dt
		flapD = math.max(flapD + flapV * dt, contact - 9)
	end
	setFlap(flapD)
	if guiPointer then
		guiPointer.Rotation = -flapD -- the 2D pointer tips the same way
	end
	paintBulbs(os.clock(), turning)
end)

-- this player's spin (from WheelService's "Result"): from where the wheel rests here to Target, after Turns full turns
local function startSpin(r: { [string]: any })
	local at, target = tonumber(r.At), tonumber(r.Target)
	if not (at and target) then
		return
	end
	local t = tonumber(r.Time) or Config.SpinTime
	local turns = math.clamp(math.floor(tonumber(r.Turns) or Config.Turns[1]), 1, 20)
	local from = angle
	local to = from + turns * 360 + (target - from % 360) % 360
	if workspace:GetServerTimeNow() > at + t then
		setAngle(to % 360) -- it already stopped
		return
	end
	spin = { From = from, To = to, At = at, Time = t }
	lastPeg = nil
	if near() then
		whoosh:Play()
	end
end

----------------------------------------------------------------------------------------------------
-- the window (B, 2026-11-29, record B-2026-11-29-wheel-gui): full screen, drawn on a CW x CH canvas scaled to the screen.
-- A 2D copy of the wheel in the middle turns with the wall wheel (same angle, pegs and flapper: setAngle and the motion
-- loop above), GET SPINS on the left, WHEEL ODDS on the right, SPIN under the wheel; the world behind is blurred.
-- The wheel face is made of thin radial strips (no images): 15 per slice, each with a gradient from the rim to the hub.
----------------------------------------------------------------------------------------------------
local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	if o:IsA("GuiObject") then
		(o :: GuiObject).BorderSizePixel = 0
	end
	for k, v in props do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end
local function corner(o: Instance, r: number)
	new("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end
local function outline(o: Instance, t: number, col: Color3?)
	return new("UIStroke", { Thickness = t, Color = col or BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Round }, o)
end
local function grad(o: GuiObject, a: Color3, b: Color3, rot: number?)
	o.BackgroundColor3 = WHITE
	return new("UIGradient", { Color = ColorSequence.new(a, b), Rotation = rot or 90 }, o)
end
local function text(parent: Instance, name: string, str: string, size: number, pos: UDim2, sz: UDim2, col: Color3?, align: Enum.TextXAlignment?): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = col or WHITE,
		Position = pos, Size = sz, TextXAlignment = align or Enum.TextXAlignment.Center, TextWrapped = true, ZIndex = 5,
	}, parent)
	new("UIStroke", { Thickness = math.max(2, size / 12), Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end
-- a chunky button: face with a gradient, a darker lip under it, a black outline
local function button(parent: Instance, name: string, x: number, y: number, w: number, h: number, palette: { Color3 }): (TextButton, Frame)
	local lip = new("Frame", { Name = name .. "Lip", Position = UDim2.fromOffset(x, y + 8), Size = UDim2.fromOffset(w, h), BackgroundColor3 = palette[3], ZIndex = 3 }, parent)
	corner(lip, 22)
	outline(lip, 4)
	local b = new("TextButton", { Name = name, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Text = "", AutoButtonColor = false, ZIndex = 4 }, parent)
	corner(b, 22)
	outline(b, 4)
	grad(b, palette[1], palette[2])
	return b, lip
end
local function paint(b: GuiObject, lip: Frame, palette: { Color3 })
	local g = b:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(palette[1], palette[2])
	end
	lip.BackgroundColor3 = palette[3]
end
local function press(b: GuiButton)
	-- (B, 2026-12-01, mobile UI audit W1) the rest position is read at the press (the compact layout moves the buttons after they are built)
	local base = b.Position
	local down = false
	b.MouseButton1Down:Connect(function()
		if not down then
			base = b.Position
			down = true
			b.Position = base + UDim2.fromOffset(0, 5)
		end
	end)
	b.MouseButton1Up:Connect(function()
		if down then
			down = false
			b.Position = base
		end
	end)
	b.MouseLeave:Connect(function()
		if down then
			down = false
			b.Position = base
		end
	end)
end
local function disc(parent: Instance, name: string, size: number, x: number, y: number, color: Color3, z: number): Frame
	local f = new("Frame", { Name = name, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(size, size), BackgroundColor3 = color, ZIndex = z }, parent)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
	return f
end
local function icon(parent: Instance, key: string, x: number, y: number, size: number): ImageLabel
	return new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = Icons:GetAttribute(key) or "", Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(size, size), ScaleType = Enum.ScaleType.Fit, ZIndex = 5 }, parent)
end

local playerGui = player:WaitForChild("PlayerGui")
local gui = new("ScreenGui", { Name = "WH_Wheel", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 55, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
-- (B, 2026-12-01, mobile UI audit K7) a kit window: while it is open the kit hides the lobby HUD (rail, banner, pass card) that ghosted through
gui:SetAttribute("FolkStud", "lobby")
pcall(Kit.coverWatch, gui)
new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, gui)
local backdrop = new("Frame", { Name = "Backdrop", Size = UDim2.fromScale(1, 1), BackgroundColor3 = hex("12031E"), ZIndex = 1 }, gui)
-- dark at the sides (the lobby HUD's gem counter would show a prize before the wheel stops), lighter in the middle
new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.02), NumberSequenceKeypoint.new(0.22, 0.12), NumberSequenceKeypoint.new(0.5, 0.42), NumberSequenceKeypoint.new(0.78, 0.12), NumberSequenceKeypoint.new(1, 0.02) }) }, backdrop)
local CW, CH = 1600, 900
local canvas = new("Frame", { Name = "Canvas", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(CW, CH), BackgroundTransparency = 1, ZIndex = 2 }, gui)
local uiScale = new("UIScale", {}, canvas)

-- title, the line under it (the jackpot, or a refusal for a moment), close
local title = text(canvas, "Title", Config.Name, 86, UDim2.fromOffset(300, 2), UDim2.fromOffset(1000, 100))
title.ZIndex = 6;
(title:FindFirstChildOfClass("UIStroke") :: UIStroke).Thickness = 8
new("UIGradient", { Color = ColorSequence.new(hex("FFF7B8"), hex("FFB000")), Rotation = 90 }, title)
local subtitle = text(canvas, "Subtitle", "", 32, UDim2.fromOffset(250, 98), UDim2.fromOffset(1100, 42))
subtitle.RichText = true
subtitle.ZIndex = 6
local close = new("TextButton", { Name = "Close", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(CW - 52, 54), Size = UDim2.fromOffset(86, 86), Text = "", AutoButtonColor = false, ZIndex = 8 }, canvas)
corner(close, 20)
outline(close, 5)
grad(close, COLOR.red[1], COLOR.red[3])
text(close, "X", "X", 54, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1)).ZIndex = 9

-- the wheel
local CX, CY, R = CW / 2, 470, 270
local function at(r: number, deg: number): (number, number)
	local q = math.rad(deg)
	return r * math.sin(q), -r * math.cos(q)
end
local shadow = disc(canvas, "WheelShadow", 2 * R + 80, CX, CY + 16, BLACK, 2)
shadow.BackgroundTransparency = 0.45
local rim = disc(canvas, "Rim", 2 * R + 62, CX, CY, WHITE, 3)
grad(rim, hex("FFE45C"), hex("C26A00"), 45)
outline(rim, 6)
local rimIn = disc(canvas, "RimInner", 2 * R + 14, CX, CY, hex("2B0B45"), 3)
outline(rimIn, 4)
for i = 1, 24 do
	local x, y = at(R + 22, (i - 1) * 15 + 7.5)
	local bulb = disc(canvas, "Bulb" .. i, 16, CX + x, CY + y, BULB_A, 4)
	outline(bulb, 2)
	guiBulbs[i] = bulb
end
local spinF = new("Frame", { Name = "Spin", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(CX, CY), Size = UDim2.fromOffset(2 * R, 2 * R), BackgroundColor3 = hex("1A0830"), Rotation = angle, ZIndex = 4 }, canvas)
new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, spinF)
local SPOKES, R0 = 15, 44
local function slicePal(s: Config.Slice): { Color3 }
	if s.Color == "jackpot" then
		return { hex("6A3FC2"), hex("3A1F75"), hex("12082A") }
	end
	return COLOR[s.Color] or COLOR.blue
end
for i, s in Config.Slices do
	local pal = slicePal(s)
	local c0 = (i - 1) * DEG - DEG / 2
	local seq = ColorSequence.new({
		ColorSequenceKeypoint.new(0, pal[3]),
		ColorSequenceKeypoint.new(0.1, pal[2]),
		ColorSequenceKeypoint.new(0.6, pal[1]),
		ColorSequenceKeypoint.new(1, pal[1]:Lerp(WHITE, 0.3)),
	})
	for k = 1, SPOKES do
		local deg = c0 + (k - 0.5) * DEG / SPOKES
		local x, y = at((R0 + R) / 2, deg)
		local strip = new("Frame", { Name = "W" .. i .. "_" .. k, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(R + x, R + y), Size = UDim2.fromOffset(12, R - R0 + 1), Rotation = deg, BackgroundColor3 = WHITE, ZIndex = 5 }, spinF)
		new("UIGradient", { Color = seq, Rotation = 90 }, strip)
	end
end
for i = 1, #Config.Slices do
	local deg = (i - 1) * DEG - DEG / 2
	local x, y = at((R0 + R) / 2, deg)
	new("Frame", { Name = "Line" .. i, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(R + x, R + y), Size = UDim2.fromOffset(10, R - R0), Rotation = deg, BackgroundColor3 = hex("2B0B45"), ZIndex = 6 }, spinF)
	local px, py = at(R - 13, deg)
	local peg = disc(spinF, "Peg" .. i, 16, R + px, R + py, hex("FFE45C"), 8)
	outline(peg, 3)
end
-- each slice, from the rim in: the amount, its unit, the icon (texts out where the slice is wide, with room between them)
for i, s in Config.Slices do
	local deg = (i - 1) * DEG
	local x, y = at(136, deg)
	new("ImageLabel", { Name = "SIcon" .. i, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(R + x, R + y), Size = UDim2.fromOffset(56, 56), Rotation = deg, BackgroundTransparency = 1, Image = Icons:GetAttribute(s.Icon) or "", ScaleType = Enum.ScaleType.Fit, ZIndex = 7 }, spinF)
	local gold = s.Color == "jackpot"
	x, y = at(230, deg)
	local lb = text(spinF, "SLabel" .. i, s.Label, 40, UDim2.fromOffset(R + x, R + y), UDim2.fromOffset(92, 40), if gold then COLOR.gold[1] else WHITE)
	lb.AnchorPoint = Vector2.new(0.5, 0.5)
	lb.Rotation = deg
	lb.TextScaled = true
	lb.ZIndex = 7
	new("UITextSizeConstraint", { MaxTextSize = 40 }, lb)
	x, y = at(188, deg)
	local un = text(spinF, "SUnit" .. i, s.Unit, 20, UDim2.fromOffset(R + x, R + y), UDim2.fromOffset(80, 20), if gold then COLOR.gold[1] else WHITE)
	un.AnchorPoint = Vector2.new(0.5, 0.5)
	un.Rotation = deg
	un.TextScaled = true
	un.ZIndex = 7
	new("UITextSizeConstraint", { MaxTextSize = 20 }, un)
end
guiSpin = spinF
local hub = disc(canvas, "Hub", 150, CX, CY, WHITE, 9)
grad(hub, hex("FFE45C"), hex("C26A00"), 45)
outline(hub, 5)
local hubIn = disc(hub, "Inner", 116, 75, 75, hex("2B0B45"), 10)
outline(hubIn, 3)
new("ImageLabel", { Name = "Logo", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(92, 92), BackgroundTransparency = 1, Image = Icons:GetAttribute("ticket") or "", ScaleType = Enum.ScaleType.Fit, ZIndex = 11 }, hubIn)
-- the pointer: hinged at its cap, the tip pushed by the pegs (guiPointer.Rotation, from the wall wheel's flapper)
local pointer = new("Frame", { Name = "Pointer", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(CX, CY - R - 34), Size = UDim2.fromOffset(60, 60), BackgroundTransparency = 1, ZIndex = 12 }, canvas)
local tip = new("Frame", { Name = "Tip", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(30, 52), Size = UDim2.fromOffset(36, 36), Rotation = 45, ZIndex = 12 }, pointer) -- the tip reaches the pegs, not the amount
corner(tip, 6)
outline(tip, 5)
grad(tip, hex("FFF3A0"), hex("E08A00"), 45)
local cap = disc(pointer, "Cap", 40, 30, 30, WHITE, 13)
grad(cap, hex("FFF3A0"), hex("E08A00"))
outline(cap, 5)
guiPointer = pointer

-- side panels
local function panelBox(name: string, x: number, y: number, w: number, h: number): Frame
	local p = new("Frame", { Name = name, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundColor3 = hex("1B0A33"), BackgroundTransparency = 0.1, ZIndex = 3 }, canvas)
	corner(p, 26)
	outline(p, 4)
	return p
end

-- GET SPINS (left)
local leftPanel = panelBox("GetSpins", 40, 200, 380, 560)
text(leftPanel, "Title", "GET SPINS", 46, UDim2.fromOffset(0, 8), UDim2.new(1, 0, 0, 58)).ZIndex = 6
local function card(name: string, y: number): Frame
	local c = new("Frame", { Name = name, Position = UDim2.fromOffset(16, y), Size = UDim2.new(1, -32, 0, 124), BackgroundColor3 = hex("2C1150"), ZIndex = 4 }, leftPanel)
	corner(c, 18)
	outline(c, 3)
	return c
end
local cSpins = card("YourSpins", 76)
icon(cSpins, "ticket", 12, 20, 84)
local spinsLabel = text(cSpins, "Label", "YOUR SPINS", 26, UDim2.fromOffset(110, 14), UDim2.new(1, -122, 0, 32), hex("D6C8FF"), Enum.TextXAlignment.Left)
local spinsCount = text(cSpins, "Count", "...", 62, UDim2.fromOffset(110, 46), UDim2.new(1, -122, 0, 66), WHITE, Enum.TextXAlignment.Left)
local cFree = card("FreeSpin", 214)
icon(cFree, "clock", 12, 20, 84)
local freeLabel = text(cFree, "Label", "FREE SPIN", 26, UDim2.fromOffset(110, 14), UDim2.new(1, -122, 0, 32), hex("D6C8FF"), Enum.TextXAlignment.Left)
local freeText = text(cFree, "Timer", "...", 56, UDim2.fromOffset(110, 46), UDim2.new(1, -122, 0, 66), WHITE, Enum.TextXAlignment.Left)
local cBuy = card("Buy", 352)
icon(cBuy, "ticket", 12, 20, 84)
local buyLabel = text(cBuy, "Label", "1 SPIN", 38, UDim2.fromOffset(104, 0), UDim2.fromOffset(96, 124), WHITE, Enum.TextXAlignment.Left)
local buyBtn, buyLip = button(cBuy, "BuyButton", 196, 26, 136, 64, COLOR.lime)
local priceText = text(buyBtn, "Price", "R$ --", 34, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
priceText.ZIndex = 6
press(buyBtn)
local noteLeft = text(leftPanel, "Note", "1 FREE SPIN EVERY HOUR\nYour spins are saved", 22, UDim2.fromOffset(16, 488), UDim2.new(1, -32, 0, 60), hex("D6C8FF"))

-- WHEEL ODDS (right): every slice, most likely first; the colour of the pill says how rare it is
local oddsPanel = panelBox("Odds", CW - 440, 150, 400, 704)
text(oddsPanel, "Title", "WHEEL ODDS", 46, UDim2.fromOffset(0, 6), UDim2.new(1, 0, 0, 58)).ZIndex = 6
local order: { number } = {}
for i in Config.Slices do
	table.insert(order, i)
end
table.sort(order, function(x: number, y: number): boolean
	local cx, cy = Config.Slices[x].Chance, Config.Slices[y].Chance
	if cx ~= cy then
		return cx > cy
	end
	return x < y
end)
local function tier(c: number): { Color3 }
	if c >= 12 then
		return COLOR.lime
	elseif c >= 8 then
		return COLOR.blue
	elseif c >= 5 then
		return COLOR.purple
	elseif c >= 3 then
		return COLOR.orange
	end
	return COLOR.red
end
local oddsRows: { { name: TextLabel, pill: Frame, chance: TextLabel } } = {} -- (B, 2026-12-01, mobile UI audit W2) kept for the touch layout
for n, i in order do
	local s = Config.Slices[i]
	local row = new("Frame", { Name = "Odd" .. i, Position = UDim2.fromOffset(14, 66 + (n - 1) * 50), Size = UDim2.new(1, -28, 0, 44), BackgroundColor3 = hex("2C1150"), ZIndex = 4 }, oddsPanel)
	corner(row, 12)
	outline(row, 2, if s.Big then COLOR.gold[1] else BLACK)
	icon(row, s.Icon, 6, 2, 40)
	local nm = text(row, "Name", s.Name, 24, UDim2.fromOffset(54, 0), UDim2.new(1, -150, 1, 0), WHITE, Enum.TextXAlignment.Left)
	nm.TextScaled = true
	new("UITextSizeConstraint", { MaxTextSize = 24 }, nm)
	local pill = new("Frame", { Name = "Pill", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.fromOffset(84, 34), ZIndex = 5 }, row)
	corner(pill, 10)
	outline(pill, 2)
	local t = tier(s.Chance)
	grad(pill, t[1], t[2])
	local chanceLabel = text(pill, "Chance", Config.Percent(s), 24, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
	chanceLabel.ZIndex = 6
	table.insert(oddsRows, { name = nm, pill = pill, chance = chanceLabel })
end
local footnote = text(oddsPanel, "Footnote", "Every spin, free or bought, has these odds.", 18, UDim2.fromOffset(14, 668), UDim2.new(1, -28, 0, 28), hex("B9A8E8"))

-- SPIN (under the wheel) with the number of spins on a badge
local spinBtn, spinLip = button(canvas, "SpinButton", CX - 200, 792, 400, 96, COLOR.gold)
local spinText = text(spinBtn, "Label", "SPIN!", 56, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
spinText.ZIndex = 6
press(spinBtn)
local badge = disc(spinBtn, "Badge", 58, 396, 6, COLOR.red[2], 7)
outline(badge, 4)
local badgeText = text(badge, "Count", "0", 30, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
badgeText.ZIndex = 8

-- the prize card (its own layer: it shows even if the window was closed meanwhile)
local prizeGui = new("ScreenGui", { Name = "WH_WheelPrize", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 70, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
-- (B, 2026-12-01, mobile UI audit K7) same as WH_Wheel: the lobby HUD hides while the prize card shows
prizeGui:SetAttribute("FolkStud", "lobby")
pcall(Kit.coverWatch, prizeGui)
new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, prizeGui)
local shade = new("Frame", { Name = "Shade", Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BackgroundTransparency = 0.45 }, prizeGui)
local holder = new("Frame", { Name = "Holder", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(540, 470), BackgroundTransparency = 1 }, prizeGui)
local prizeScale = new("UIScale", {}, holder)
local rays = new("ImageLabel", { Name = "Rays", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45), Size = UDim2.fromOffset(820, 820), BackgroundTransparency = 1, Image = RAYS, ImageTransparency = 0.25, ZIndex = 1 }, holder)
local card = new("Frame", { Name = "Card", Size = UDim2.fromScale(1, 1), ZIndex = 2 }, holder)
corner(card, 34)
outline(card, 6)
local cardGrad = grad(card, COLOR.blue[2], COLOR.blue[3])
local wonPlate = new("Frame", { Name = "Won", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(270, 0), Size = UDim2.fromOffset(330, 76), ZIndex = 4 }, card)
corner(wonPlate, 26)
outline(wonPlate, 5)
grad(wonPlate, COLOR.gold[1], COLOR.gold[2])
local wonText = text(wonPlate, "Text", "YOU GOT!", 44, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1))
wonText.ZIndex = 5
local prizeIcon = new("ImageLabel", { Name = "Icon", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(270, 160), Size = UDim2.fromOffset(190, 190), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, ZIndex = 4 }, card)
local prizeName = text(card, "Prize", "", 58, UDim2.fromOffset(20, 262), UDim2.fromOffset(500, 70))
local prizeSub = text(card, "Sub", "", 26, UDim2.fromOffset(30, 330), UDim2.fromOffset(480, 40), hex("E8E0FF"))
local collect, collectLip = button(card, "Collect", 140, 392, 260, 82, COLOR.lime)
text(collect, "Label", "COLLECT", 40, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1)).ZIndex = 6
press(collect)

----------------------------------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------------------------------
local open = false
local busyUntil = 0 -- os.clock(): a spin was asked or is turning for this player
local toastUntil, toastMsg = 0, ""
local pendingExtra = 0 -- spins won by a spin still turning: counted only once it stops (no spoiler)

local function clock(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%d:%02d", sec // 60, sec % 60)
end
local function freeLeft(): number
	local nf = player:GetAttribute("WheelNextFree") :: number?
	if typeof(nf) ~= "number" then
		return math.huge -- not loaded yet
	end
	return nf - workspace:GetServerTimeNow()
end
local function spinsLeft(): number
	local n = player:GetAttribute("WheelSpins")
	return if typeof(n) == "number" then n else 0
end
local function showToast(msg: string)
	toastMsg = msg
	toastUntil = os.clock() + 2.8
end

-- (B, 2026-11-28, record B-2026-11-28-wheel-compliance) per-player odds: a gear prize this player already owns pays
-- WheelConfig.GearOwnedGems gems instead (WheelService), so its slice shows that prize, with the same chance, on this
-- player's wall wheel, 2D wheel and odds list; it switches as soon as the gear is bought (player attribute Gear = "id,id")
-- (B, 2026-12-01, mobile UI audit W2) on a small touch screen the segment units are shorter, so the text can be 11 px or more
local unitTight = false
local UNIT_SHORT: { [string]: string } = { TOKENS = "TOKEN", GAUNTLET = "GEAR" }
local function unitWord(u: string): string
	return if unitTight then (UNIT_SHORT[u] or u) else u
end
local function ownsGear(id: string): boolean
	local g = player:GetAttribute("Gear")
	return typeof(g) == "string" and string.find("," .. g .. ",", "," .. id .. ",", 1, true) ~= nil
end
local function gearLine(): string
	for _, s in Config.Slices do
		if s.Kind == "Gear" and s.Gear then
			if ownsGear(s.Gear) then
				return string.format('You own the Gauntlet: its slice pays <font color="#FFE45C">%d GEMS</font>', Config.GearOwnedGems)
			end
			return 'Land on the <font color="#FFE45C">' .. s.Name .. "</font> to win it!"
		end
	end
	return "1 FREE SPIN EVERY HOUR"
end
local function localizeGear()
	for i, s in Config.Slices do
		if s.Kind == "Gear" and s.Gear then
			local owned = ownsGear(s.Gear)
			local iconId = Icons:GetAttribute(if owned then "gemChest" else s.Icon) or ""
			local row = oddsPanel:FindFirstChild("Odd" .. i)
			if row then
				local nm = row:FindFirstChild("Name") :: TextLabel?
				if nm then
					nm.Text = if owned then Config.GearOwnedGems .. " GEMS" else s.Name
				end
				local ic = row:FindFirstChild("Icon") :: ImageLabel?
				if ic then
					ic.Image = iconId
				end
			end
			local sIcon = spinF:FindFirstChild("SIcon" .. i) :: ImageLabel?
			if sIcon then
				sIcon.Image = iconId
			end
			local sLabel = spinF:FindFirstChild("SLabel" .. i) :: TextLabel?
			if sLabel then
				sLabel.Text = if owned then tostring(Config.GearOwnedGems) else s.Label
			end
			local sUnit = spinF:FindFirstChild("SUnit" .. i) :: TextLabel?
			if sUnit then
				sUnit.Text = if owned then "GEMS" else unitWord(s.Unit)
			end
			local m = spinner:FindFirstChild("Slices") and spinner.Slices:FindFirstChild("Slice" .. i)
			local label = m and m:FindFirstChild("Label")
			local sg = label and label:FindFirstChildOfClass("SurfaceGui")
			if sg then
				local a = sg:FindFirstChild("Amount") :: TextLabel?
				local u = sg:FindFirstChild("Unit") :: TextLabel?
				local ic = sg:FindFirstChild("Icon") :: ImageLabel?
				if a then
					a.Text = if owned then tostring(Config.GearOwnedGems) else s.Label
				end
				if u then
					u.Text = if owned then "GEMS" else s.Unit
				end
				if ic then
					ic.Image = iconId
				end
			end
		end
	end
end
localizeGear()
player:GetAttributeChangedSignal("Gear"):Connect(localizeGear)

local price: number? = nil
task.spawn(function()
	local item = ShopConfig.ByKey[Config.ProductKey]
	if not item or item.Id <= 0 then
		return
	end
	for try = 1, 3 do
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(item.Id, Enum.InfoType.Product)
		end)
		if ok and info and typeof(info.PriceInRobux) == "number" then
			price = info.PriceInRobux
			return
		end
		task.wait(try * 2)
	end
end)

local function refresh()
	local left = freeLeft()
	local spins = math.max(0, spinsLeft() - pendingExtra)
	local loaded = left ~= math.huge
	local mine = os.clock() < busyUntil
	-- the sign over the wall wheel (this player's own line)
	if not loaded then
		status.Text = "1 FREE SPIN EVERY HOUR"
		status.TextColor3 = COLOR.lime[1]
	elseif left <= 0 then
		status.Text = "FREE SPIN READY!"
		status.TextColor3 = if math.floor(os.clock() * 2) % 2 == 0 then COLOR.lime[1] else WHITE
	elseif spins > 0 then
		status.Text = string.format("%d SPIN%s READY", spins, if spins == 1 then "" else "S")
		status.TextColor3 = COLOR.gold[1]
	else
		status.Text = "FREE SPIN IN " .. clock(left)
		status.TextColor3 = WHITE
	end
	if not open then
		return
	end
	-- the window
	if os.clock() < toastUntil then
		subtitle.Text = toastMsg
		subtitle.TextColor3 = hex("FF7A7A")
	else
		subtitle.Text = gearLine()
		subtitle.TextColor3 = WHITE
	end
	spinsCount.Text = if loaded then tostring(spins) else "..."
	if not loaded then
		freeText.Text, freeText.TextColor3 = "...", WHITE
	elseif left <= 0 then
		freeText.Text, freeText.TextColor3 = "READY!", COLOR.lime[1]
	else
		freeText.Text, freeText.TextColor3 = clock(left), WHITE
	end
	badge.Visible = loaded and spins > 0
	badgeText.Text = tostring(spins)
	local can = loaded and (left <= 0 or spins > 0)
	if mine then
		spinText.Text = "SPINNING..."
		paint(spinBtn, spinLip, COLOR.purple)
	elseif not can then
		spinText.Text = "NO SPINS"
		paint(spinBtn, spinLip, COLOR.grey)
	elseif left <= 0 then
		spinText.Text = "FREE SPIN!"
		paint(spinBtn, spinLip, COLOR.lime)
	else
		spinText.Text = "SPIN!"
		paint(spinBtn, spinLip, COLOR.gold)
	end
	if player:GetAttribute("WheelPaid") == true then
		priceText.Text = if price then "R$ " .. price else "R$ --"
		paint(buyBtn, buyLip, COLOR.lime)
	else
		priceText.Text = "N/A"
		paint(buyBtn, buyLip, COLOR.grey)
	end
end

----------------------------------------------------------------------------------------------------
-- opening and closing: the window pops in over a blurred world, movement is held
----------------------------------------------------------------------------------------------------
local camera = workspace.CurrentCamera
local SINK = "WH_WheelSink"
local scaleK = 1
local prizeK = 1
local relayout: () -> () = function() end -- (B, 2026-12-01, mobile UI audit W1/W2) the touch layout, set below
local function fit()
	local v = camera.ViewportSize
	scaleK = math.clamp(math.min(v.X / CW, v.Y / CH), 0.3, 1.6)
	uiScale.Scale = scaleK
	prizeK = math.clamp(math.min(v.X / 900, v.Y / 700), 0.45, 1.2)
	prizeScale.Scale = prizeK
	relayout()
end
camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
Device.Changed:Connect(fit)
fit()
local blur = new("BlurEffect", { Name = "WH_WheelBlur", Size = 0, Enabled = false }, camera)
local LEFT_POS, RIGHT_POS = leftPanel.Position, oddsPanel.Position

-- (B, 2026-12-01, mobile UI audit W1, W2) touch / small screens: the canvas is drawn at 0.3-0.45, so the buttons are enlarged to 44 px
-- on screen (Close, BUY, SPIN, COLLECT), the texts to 11 px (10 px for the footnotes) and the segment units are shortened.
-- Everything is computed from the canvas scale, so with room (a big tablet / desktop) nothing changes.
relayout = function()
	local k = scaleK
	local touch = Device.input() == "touch" or Device.compact()
	local f11, f10, tap = math.ceil(11 / k), math.ceil(10 / k), math.ceil(44 / k) + 2
	local function fl(base: number, floor: number): number
		return if touch then math.max(base, floor) else base
	end
	unitTight = touch and k < 0.8
	-- W1: Close (the corner stays inside the canvas)
	local cs = fl(86, tap)
	close.Size = UDim2.fromOffset(cs, cs)
	close.Position = if cs > 86 then UDim2.fromOffset(CW - 8 - cs / 2, 8 + cs / 2) else UDim2.fromOffset(CW - 52, 54)
	-- GET SPINS: labels, the BUY card (taller for a 44 px button), the note under it
	local lab = fl(26, f11)
	for _, l in { spinsLabel, freeLabel } do
		l.TextSize = lab
		l.Position = UDim2.fromOffset(110, if touch then 10 else 14)
		l.Size = UDim2.new(1, -122, 0, math.ceil(lab * 1.2))
	end
	local bh = fl(64, tap)
	local ch = math.max(124, bh + 8 + 14)
	local bx, bw = if touch then 198 else 196, if touch then 142 else 136
	local by = (ch - bh - 8) / 2
	cBuy.Size = UDim2.new(1, -32, 0, ch)
	buyBtn.Position, buyBtn.Size = UDim2.fromOffset(bx, by), UDim2.fromOffset(bw, bh)
	buyLip.Position, buyLip.Size = UDim2.fromOffset(bx, by + 8), UDim2.fromOffset(bw, bh)
	buyLabel.Size = UDim2.fromOffset(96, ch)
	local buyIcon = cBuy:FindFirstChild("Icon") :: GuiObject?
	if buyIcon then
		buyIcon.Position = UDim2.fromOffset(12, (ch - 84) / 2)
	end
	local noteSz = fl(22, f10)
	local noteY = 352 + ch + 12
	local noteH = math.ceil(noteSz * 2.7)
	noteLeft.TextSize = noteSz
	noteLeft.Position = UDim2.fromOffset(16, noteY)
	noteLeft.Size = UDim2.new(1, -32, 0, noteH)
	leftPanel.Size = UDim2.fromOffset(380, if touch then math.max(560, noteY + noteH + 14) else 560)
	-- W2: the odds list (wider so the longest name still fits at 11 px; it grows to the left, its right edge stays)
	local ns = fl(24, f11)
	local oddsW = if touch then math.max(400, math.ceil(262 * ns / 30) + 8 + 150 + 28) else 400
	oddsPanel.AnchorPoint = Vector2.new(1, 0)
	RIGHT_POS = UDim2.fromOffset(CW - 40, 150)
	oddsPanel.Position = RIGHT_POS
	oddsPanel.Size = UDim2.fromOffset(oddsW, 704)
	for _, r in oddsRows do
		local con = r.name:FindFirstChildOfClass("UITextSizeConstraint")
		if con then
			con.MaxTextSize = ns
		end
		r.chance.TextSize = ns
		r.pill.Size = UDim2.fromOffset(84, if touch then math.min(42, math.max(34, ns + 8)) else 34)
	end
	local fs = fl(18, f10)
	footnote.TextSize = fs
	footnote.Text = if fs > 20 then "Same odds for every spin." else "Every spin, free or bought, has these odds."
	footnote.Size = UDim2.new(1, -28, 0, math.max(28, math.ceil(fs * 1.25)))
	-- W2: the wheel's segment texts (the unit under the amount; a wider amount box for JACKPOT)
	local us = fl(20, f11)
	for i, sl in Config.Slices do
		local un = spinF:FindFirstChild("SUnit" .. i)
		if un then
			local x, y = at(if us > 20 then 194 else 188, (i - 1) * DEG)
			un.Position = UDim2.fromOffset(R + x, R + y)
			un.Size = UDim2.fromOffset(if touch then 92 else 80, us)
			local uc = un:FindFirstChildOfClass("UITextSizeConstraint")
			if uc then
				uc.MaxTextSize = us
			end
			if not (sl.Kind == "Gear" and sl.Gear and ownsGear(sl.Gear)) then
				un.Text = unitWord(sl.Unit)
			end
		end
		local lb = spinF:FindFirstChild("SLabel" .. i)
		if lb then
			lb.Size = UDim2.fromOffset(if touch then 112 else 92, 40)
		end
	end
	-- W1: SPIN keeps its bottom edge on the canvas and grows upward
	local sh = fl(96, tap)
	local sy = 888 - sh
	spinBtn.Position, spinBtn.Size = UDim2.fromOffset(CX - 200, sy), UDim2.fromOffset(400, sh)
	spinLip.Position, spinLip.Size = UDim2.fromOffset(CX - 200, sy + 8), UDim2.fromOffset(400, sh)
	-- W1: COLLECT on the prize card (drawn at prizeK)
	local kh = math.min(100, fl(82, math.ceil(44 / prizeK) + 2))
	collect.Position, collect.Size = UDim2.fromOffset(140, 474 - kh), UDim2.fromOffset(260, kh)
	collectLip.Position, collectLip.Size = UDim2.fromOffset(140, 474 - kh + 8), UDim2.fromOffset(260, kh)
end
relayout()

-- (B, 2026-12-19, readiness 5 / UI-S13) the gamepad's starting button: SPIN only while it is the FREE spin (none of the
-- player's own spins is used, nothing is bought), else the X; never BUY 1 SPIN (Robux)
local function padFocus()
	if open and Device.input() == "gamepad" then
		game:GetService("GuiService").SelectedObject = if freeLeft() <= 0 then spinBtn else close
	end
end
local function closeWindow()
	if not open then
		return
	end
	open = false
	gui.Enabled = false
	local sel = game:GetService("GuiService").SelectedObject -- (B, 2026-12-19, readiness 5) the focus goes with the window
	if sel and sel:IsDescendantOf(gui) then
		game:GetService("GuiService").SelectedObject = nil
	end
	prompt.Enabled = true
	ContextActionService:UnbindAction(SINK)
	local t = TweenService:Create(blur, TweenInfo.new(0.25), { Size = 0 })
	t:Play()
	t.Completed:Connect(function()
		if not open then
			blur.Enabled = false
		end
	end)
end

local function openWindow()
	if open or player:GetAttribute("InLobby") ~= true then
		return
	end
	open = true
	prompt.Enabled = false
	ContextActionService:BindActionAtPriority(SINK, function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 50,
		Enum.PlayerActions.CharacterForward, Enum.PlayerActions.CharacterBackward, Enum.PlayerActions.CharacterLeft,
		Enum.PlayerActions.CharacterRight, Enum.PlayerActions.CharacterJump)
	camera = workspace.CurrentCamera
	blur.Parent = camera
	blur.Enabled = true
	TweenService:Create(blur, TweenInfo.new(0.3), { Size = 18 }):Play()
	fit()
	uiScale.Scale = scaleK * 0.85
	TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = scaleK }):Play()
	leftPanel.Position = LEFT_POS - UDim2.fromOffset(480, 0)
	oddsPanel.Position = RIGHT_POS + UDim2.fromOffset(480, 0)
	local slide = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(leftPanel, slide, { Position = LEFT_POS }):Play()
	TweenService:Create(oddsPanel, slide, { Position = RIGHT_POS }):Play()
	gui.Enabled = true
	refresh()
	padFocus() -- (B, 2026-12-19, readiness 5)
end

ProximityPromptService.PromptTriggered:Connect(function(p: ProximityPrompt)
	if p == prompt then
		openWindow()
	end
end)
close.Activated:Connect(closeWindow)
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if open and (input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonB) then
		closeWindow()
	end
end)
player:GetAttributeChangedSignal("InLobby"):Connect(function()
	if player:GetAttribute("InLobby") ~= true then
		closeWindow()
	end
end)

spinBtn.Activated:Connect(function()
	if os.clock() < busyUntil or spin ~= nil then
		return -- this player's own wheel is still turning
	end
	local left, spins = freeLeft(), spinsLeft()
	if left > 0 and spins <= 0 then
		if left ~= math.huge then
			showToast("Next free spin in " .. clock(left) .. ", or buy one")
		end
		return
	end
	busyUntil = os.clock() + 2 -- until the answer
	remote:FireServer("Spin")
	refresh()
end)
buyBtn.Activated:Connect(function()
	if player:GetAttribute("WheelPaid") ~= true then
		showToast("Spins can't be bought on this account")
		return
	end
	shopRemote:FireServer("Buy", Config.ProductKey)
end)

----------------------------------------------------------------------------------------------------
-- the prize
----------------------------------------------------------------------------------------------------
local function confetti()
	for i = 1, 36 do
		local c = Color3.fromHSV(math.random(), 0.85, 1)
		local f = new("Frame", {
			Name = "Bit", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5 + (math.random() - 0.5) * 0.25, 0.42),
			Size = UDim2.fromOffset(math.random(10, 18), math.random(16, 26)), BackgroundColor3 = c, Rotation = math.random(0, 360), ZIndex = 10,
		}, prizeGui)
		local tx = 0.5 + (math.random() - 0.5) * 1.1
		local up = TweenService:Create(f, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = UDim2.fromScale(tx * 0.6 + 0.2, 0.18 + math.random() * 0.15) })
		local down = TweenService:Create(f, TweenInfo.new(1.6 + math.random(), Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromScale(tx, 1.15), Rotation = f.Rotation + math.random(-540, 540) })
		up:Play()
		up.Completed:Connect(function()
			down:Play()
		end)
		task.delay(3.2, function()
			f:Destroy()
		end)
	end
end

local function fmt(n: number): string
	local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (s:gsub("^,", ""))
end

local prizeOpen = false
local function hidePrize()
	if not prizeOpen then
		return
	end
	prizeOpen = false
	prizeGui.Enabled = false
	local gs = game:GetService("GuiService") -- (B, 2026-12-19, readiness 5) the focus leaves the card: back to the window's start
	local sel = gs.SelectedObject
	if sel and sel:IsDescendantOf(prizeGui) then
		gs.SelectedObject = nil
		padFocus()
	end
end
collect.Activated:Connect(hidePrize)

local function showPrize(r: { [string]: any })
	local s = Config.Slices[r.Slice] or Config.Slices[1]
	local pal = COLOR[s.Color] or COLOR.blue
	cardGrad.Color = if s.Color == "jackpot" then ColorSequence.new(hex("4A2490"), hex("12082A")) else ColorSequence.new(pal[2], pal[3])
	rays.ImageColor3 = if s.Color == "jackpot" then COLOR.gold[1] else pal[1]
	local icon, name, sub = s.Icon, s.Name, ""
	if r.Swapped then
		icon, name = "gemChest", "+" .. fmt(r.Amount) .. " GEMS"
		sub = "You own the Jackpot Gauntlet: gems instead!"
	elseif r.Kind == "Gems" then
		name, sub = "+" .. fmt(r.Amount) .. " GEMS", "Added to your gems"
	elseif r.Kind == "Tokens" then
		name, sub = "+" .. fmt(r.Amount) .. " TOKENS", "Paid into your next heist"
	elseif r.Kind == "Boost" then
		name, sub = s.Name, "2x tokens in your heists"
	elseif r.Kind == "Spin" then
		name, sub = "EXTRA SPIN!", "Spin again!"
	elseif r.Kind == "Gear" then
		name, sub = "JACKPOT GAUNTLET!", "Yours: pick it at the Black Market"
	end
	wonText.Text = if s.Big then "BIG PRIZE!" else "YOU GOT!" -- (A, 2026-12-07, gambling review: was "JACKPOT!" / "YOU WON!")
	prizeIcon.Image = Icons:GetAttribute(icon) or ""
	prizeName.Text = name
	prizeSub.Text = sub
	prizeGui.Enabled = true
	prizeOpen = true
	if Device.input() == "gamepad" then
		game:GetService("GuiService").SelectedObject = collect -- (B, 2026-12-19, readiness 5) A takes the prize, not a spin behind it
	end
	holder.Size = UDim2.fromOffset(540, 470)
	prizeScale.Scale = 0.3
	fit()
	local target = prizeScale.Scale
	prizeScale.Scale = target * 0.3
	TweenService:Create(prizeScale, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = target }):Play()
	shade.BackgroundTransparency = 1
	TweenService:Create(shade, TweenInfo.new(0.3), { BackgroundTransparency = 0.45 }):Play()
	flashUntil, flashColor = os.clock() + 1.6, if s.Color == "jackpot" then COLOR.gold[1] else pal[1]
	if s.Big then
		bigWin.TimePosition = 0.3
		bigWin:Play()
		coins:Play()
	else
		smallWin:Play()
	end
	confetti()
	task.delay(7, function()
		if prizeOpen and prizeName.Text == name then
			hidePrize()
		end
	end)
end

remote.OnClientEvent:Connect(function(kind: string, data: any)
	if kind == "Result" and type(data) == "table" then
		local wait = math.max(0, (data.At or 0) + (data.Time or Config.SpinTime) - workspace:GetServerTimeNow())
		busyUntil = os.clock() + wait + 0.3
		pendingExtra = if data.Kind == "Spin" then (tonumber(data.Amount) or 1) else 0
		startSpin(data)
		refresh()
		task.delay(wait + 0.25, function()
			pendingExtra = 0
			showPrize(data)
			refresh()
		end)
	elseif kind == "Refused" and typeof(data) == "string" then
		busyUntil = 0
		showToast(data)
		refresh()
	end
end)
shopRemote.OnClientEvent:Connect(function(kind: string, data: any)
	if open and kind == "Refused" and typeof(data) == "string" then
		showToast(data)
	end
end)

-- rotate the rays, keep the texts current
RunService.Heartbeat:Connect(function(dt: number)
	if prizeOpen then
		rays.Rotation = (rays.Rotation + dt * 30) % 360
	end
end)
task.spawn(function()
	while true do
		refresh()
		task.wait(0.25)
	end
end)
