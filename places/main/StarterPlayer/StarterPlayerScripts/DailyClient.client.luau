--!strict
-- DailyClient (Agent B, 2026-11-28, record B-2026-11-28-daily-rewards; window rebuilt 2026-11-29 in the game's own window
-- style, record B-2026-11-29-daily-ui-kit): the 7-day daily reward on this client (server: ServerScriptService/DailyService;
-- prizes: Shared.DailyConfig).
--   * The window is one of the game's windows (ReplicatedStorage.FolkStudUI, the window family A built and the user
--     approved on 2026-11-22): plum body, black outline and lip, gold header with the gift and the title, the X inside the
--     corner, a timer pill, shop-style day cards (gloss, lip, shadow, outlined stickers, text with drop shadows, tags) and
--     a lime CLAIM button with a lip. FolkStudUI.live / show fit it to the screen, pop it, blur the world, hide the HUD
--     around it, play its sounds and drive the gamepad (gui attribute FolkStud = "lobby").
--   * Seven day cards (Day 7 is the big one): claimed ones are dimmed with a check; today's card has a breathing gold
--     ring, bobs, with turning rays and a TODAY! tag; CLAIM, or the time to the next reward. Opening, the cards drop in
--     one by one; CLAIM closes the window at once (user 2026-11-30) and the prize flies from the card to the corner,
--     with confetti.
--   * The DAILY button sits in the lobby's top-right stats panel (this player's own copy of WH_LobbyStats.Root.Stage, left
--     of the gems), so it shows and scales with the lobby HUD only. A red "!" bounces on it while a reward is waiting.
--   * It opens by itself the first time this session reaches the lobby while a reward is waiting.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DailyConfig"))
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any -- (A, 2026-11-29 sound pass)
local Kit = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Icons = ReplicatedStorage:WaitForChild("UiIcons")
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) -- (B, 2026-12-01, mobile UI audit D1/D2)
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Daily") :: RemoteEvent
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local FONT = Kit.FONT
local K = Kit.COLOR
local RAYS = Kit.ART.rays
local GOLD_TEXT, LAV = hex("FFD84A"), hex("D6C8FF")
local DAYS = #Config.Days

----------------------------------------------------------------------------------------------------
-- the kit's drawing rules (its own helpers are local to FolkStudUI): the same outlines, text stroke and drop shadows,
-- outlined stickers, cards with a gloss and a lip, buttons with a lip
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
local function round(o: Instance, r: number)
	new("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end
local function ink(o: Instance, t: number?, col: Color3?): UIStroke
	return new("UIStroke", { Name = "Outline", Thickness = t or 4, Color = col or BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
local function grad(o: GuiObject, a: any, b: Color3?, rot: number?): UIGradient
	o.BackgroundColor3 = WHITE
	return new("UIGradient", { Rotation = rot or 90, Color = if typeof(a) == "ColorSequence" then a else ColorSequence.new(a, b or a) }, o)
end
local function rect(parent: Instance, name: string, x: number, y: number, w: number, h: number, r: number?, z: number?, col: Color3?): Frame
	local f = new("Frame", { Name = name, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), ZIndex = z or 2, BackgroundColor3 = col or WHITE }, parent)
	if r then
		round(f, r)
	end
	return f
end
-- a label that hugs its text, centred (or left / right) on cx, cy; 30 px and up get a hard black drop shadow
local function text(parent: Instance, name: string, str: string, cx: number, cy: number, size: number, z: number?, col: Color3?, align: string?): TextLabel
	local a = if align == "left" then 0 elseif align == "right" then 1 else 0.5
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = col or WHITE, ZIndex = z or 5,
		AnchorPoint = Vector2.new(a, 0.5), Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(0, size * 1.3), AutomaticSize = Enum.AutomaticSize.X,
	}, parent)
	new("UIStroke", { Name = "UIStroke", Thickness = 3.7, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	if size >= 30 then
		local d = l:Clone()
		d.Name = name .. "Drop"
		d.Position = UDim2.fromOffset(cx, cy + 4)
		d.TextColor3 = BLACK
		d.Parent = parent
		l.Parent = nil
		l.Parent = parent
	end
	return l
end
-- a line squeezed into a width
local function fitText(parent: Instance, name: string, str: string, cx: number, cy: number, w: number, size: number, z: number, col: Color3?): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextScaled = true, TextColor3 = col or WHITE, ZIndex = z,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(w, size * 1.3),
	}, parent)
	new("UITextSizeConstraint", { MaxTextSize = size }, l)
	new("UIStroke", { Name = "UIStroke", Thickness = 3, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end
local function art(parent: Instance, name: string, id: string, cx: number, cy: number, size: number, z: number, tr: number?): ImageLabel
	return new("ImageLabel", {
		Name = name, BackgroundTransparency = 1, Image = id, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(size, size), ZIndex = z, ImageTransparency = tr or 0,
	}, parent)
end
-- art with a black outline and a drop shadow (black copies underneath), in a holder that can turn and scale (UIScale)
local function sticker(parent: Instance, name: string, id: string, cx: number, cy: number, size: number, z: number): (Frame, ImageLabel)
	local h = new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(0, 0), ZIndex = z }, parent)
	for _, d in { { 0, 7, 0.5 }, { -3, 0 }, { 3, 0 }, { 0, -3 }, { 0, 3 } } do
		art(h, "Ink", id, d[1], d[2], size, z, d[3]).ImageColor3 = BLACK
	end
	new("UIScale", { Name = "Scale" }, h)
	return h, art(h, "Art", id, 0, 0, size, z)
end
-- pressable: outline, a darker lip under a gradient face; FolkStudUI.live gives it the hover / press pop and its action
local function button(parent: Instance, name: string, x: number, y: number, w: number, h: number, r: number, pal: { Color3 }, z: number, action: string?, lip: number?): TextButton
	local b = new("TextButton", {
		Name = name, Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x + w / 2, y + h / 2),
		Size = UDim2.fromOffset(w, h), BackgroundColor3 = pal[3], ZIndex = z,
	}, parent)
	round(b, r)
	ink(b, 4)
	local face = new("Frame", { Name = "Face", Size = UDim2.new(1, 0, 1, -(lip or 5)), ZIndex = z }, b)
	round(face, r - 1)
	grad(face, pal[1], pal[2])
	new("UIScale", { Name = "Pop" }, b)
	b:SetAttribute("Pressable", true)
	if action then
		b:SetAttribute("Action", action)
	end
	return b
end
local function paintButton(b: GuiObject, pal: { Color3 })
	b.BackgroundColor3 = pal[3]
	local face = b:FindFirstChild("Face")
	local g = face and face:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(pal[1], pal[2])
	end
end
-- a small slanted tag (TODAY! / TOMORROW): red with white text, or gold with dark text
local tagSize = 17 -- (B, 2026-12-01, mobile UI audit D1) the tag's text size: 11 px on screen on a small touch screen (applyCompact below)
local tagPhone = false -- (B, 2026-12-19, phone icons 2) a phone (touch + compact): the tag 6 design px taller than its text (applyCompact)
local function setTag(t: Frame, str: string, col: Color3, dark: boolean)
	local w = 22 + math.ceil(#str * 10.5 * tagSize / 17)
	local h = if tagPhone then math.max(30, tagSize + 6) else math.max(30, math.ceil(tagSize * 1.35)) -- (B, 2026-12-19, phone icons 2: tagPhone)
	t.Size = UDim2.fromOffset(w, h)
	t.BackgroundColor3 = col
	local l = t:FindFirstChild("Text") :: TextLabel
	l.Text = str
	l.TextSize = tagSize
	l.Size = UDim2.fromOffset(0, tagSize * 1.3)
	l.Position = UDim2.fromOffset(w / 2, h / 2 - 1)
	l.TextColor3 = if dark then Kit.INK_DARK else WHITE
	local st = l:FindFirstChildOfClass("UIStroke")
	if st then
		st.Enabled = not dark
	end
end

local function sound(id: string, vol: number): Sound
	-- -- (A, 2026-11-29 sound pass) every sound in the UI group (the EFFECTS slider reaches it); pitch is set per play (Feedback.pitch())
	return new("Sound", { SoundId = id, Volume = vol, SoundGroup = Feedback.groupFor("UI") }, SoundService)
end
local sClaim = sound("rbxassetid://131274456707506", 0.7)
local sBig = sound("rbxassetid://9119220836", 0.75)
local sCoins = sound("rbxassetid://95449607399192", 0.45)

----------------------------------------------------------------------------------------------------
-- the window (a kit screen: Root with the Fit scale, Stage with the Pop scale)
----------------------------------------------------------------------------------------------------
local RW, RH = 1100, 610
local WX, WY, WW, WH = 20, 20, 1060, 570
local gui = new("ScreenGui", { Name = "WH_Daily", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 57, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
gui:SetAttribute("FolkStud", "lobby")
gui:SetAttribute("NeedW", RW + 64)
gui:SetAttribute("NeedH", RH + 90)
new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, gui)
local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(RW, RH) }, gui)
new("UIScale", { Name = "Fit" }, root)
local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, root)
new("UIScale", { Name = "Pop" }, s)

Kit.kitWindow(s, WX, WY, WW, WH, "Daily Rewards", Icons:GetAttribute("gift"), nil)
-- the header's pill: the time to the next day (UTC midnight)
local pill = rect(s, "Timer", WX + WW - 64 - 16 - 262, WY + 11, 262, 44, 22, 3, hex("28094A"))
ink(pill, 3)
sticker(pill, "Icon", Icons:GetAttribute("clock") or "", 24, 22, 40, 4)
local pillText = text(pill, "Value", "NEW DAY 00:00:00", 50, 22, 22, 5, WHITE, "left")
-- (B, 2026-12-19, phone UI) the timer stays in its pill, clear of the window's X: a fixed box from the clock to 8 px before
-- the pill's end, its text scaled down only when it is longer (Studio's Italian "NUOVO GIORNO 00:00:00" was 232 px from x 50
-- in the 262-px pill, into the X); "NEW DAY 00:00:00" (170 px, 180 with the phone's gap) keeps 22
local PILL_TEXT_W = 262 - 50 - 8 -- (B, 2026-12-19, phone UI)
pillText.AutomaticSize = Enum.AutomaticSize.None -- (B, 2026-12-19, phone UI)
pillText.TextXAlignment = Enum.TextXAlignment.Left -- (B, 2026-12-19, phone UI)
pillText.Size = UDim2.fromOffset(PILL_TEXT_W, 22 * 1.3) -- (B, 2026-12-19, phone UI)
pillText.TextScaled = true -- (B, 2026-12-19, phone UI)
local pillCap = new("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 15 }, pillText) :: UITextSizeConstraint -- (B, 2026-12-19, phone UI)
local subtitle = text(s, "Subtitle", "COME BACK EVERY DAY: THE PRIZES GROW UP TO DAY 7!", WX + WW / 2, WY + 100, 24, 4, GOLD_TEXT)

-- the day cards: the Robux shop's cards (gems blue, tokens orange, the spin green, the boost purple, Day 7 the offer gold)
local LOOK: { [string]: { any } } = {
	blue = { K.btnBlue, ColorSequence.new(hex("5CCAFF"), hex("1D72D8")) },
	gold = { K.btnOrange, ColorSequence.new(hex("FFC44A"), hex("E87D10")) },
	orange = { K.btnOrange, ColorSequence.new(hex("FFC44A"), hex("E87D10")) },
	lime = { K.btnLime, ColorSequence.new(hex("6FE35A"), hex("239A2A")) },
	purple = { K.btnPurple, ColorSequence.new(hex("8E4FE0"), hex("5A22A8")) },
	jackpot = { K.btnGold, ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE36B")), ColorSequenceKeypoint.new(0.7, hex("FF9A1A")), ColorSequenceKeypoint.new(1, hex("FF6A3A")) }) },
}
type Card = { [string]: any }
local cards: { Card } = {}
local CW, CH, BIG, GAP = 124, 262, 200, 14
local CY = WY + 128
local x = WX + 16
for i = 1, DAYS do
	local show = Config.Show[i]
	local look = LOOK[show.Color] or LOOK.purple
	local pal, seq = look[1], look[2]
	local w = if i == DAYS then BIG else CW
	local base = UDim2.fromOffset(x + w / 2, CY + CH / 2)
	local rays = art(s, "Rays" .. i, RAYS, x + w / 2, CY + CH / 2, w + 170, 2, 0.15)
	rays.ImageColor3 = hex("FFE36B")
	rays.Visible = false
	rays:SetAttribute("Spin", true)
	-- the card moves and scales as one (holder), its shadow with it
	local f = new("Frame", { Name = "Day" .. i, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = base, Size = UDim2.fromOffset(w, CH), ZIndex = 3 }, s)
	local sc = new("UIScale", { Name = "Scale" }, f)
	local ring = rect(f, "Ring", -7, -7, w + 14, CH + 14, 22, 3)
	ring.BackgroundTransparency = 1
	local ringStroke = ink(ring, 5, hex("FFE36B"))
	ringStroke.Name = "Ring"
	ringStroke:SetAttribute("Pulse", NumberRange.new(0, 0.7))
	ringStroke.Enabled = false
	local sh = rect(f, "Shadow", 0, 6, w, CH, 16, 3, BLACK)
	sh.BackgroundTransparency = 0.55
	local card = rect(f, "Card", 0, 0, w, CH, 16, 4, pal[3])
	ink(card, 4)
	grad(rect(card, "Face", 0, 0, w, CH - 6, 15, 4), seq)
	rect(card, "Gloss", 10, 7, w - 20, 13, 7, 5, WHITE).BackgroundTransparency = 0.8
	local dayLabel = text(card, "Day", "DAY " .. i, w / 2, 30, 22, 7)
	local iconSize = if i == DAYS then 128 else 84
	local iconHolder, iconArt = sticker(card, "Icon", Icons:GetAttribute(show.Icon) or "", w / 2, if i == DAYS then 110 else 106, iconSize, 6)
	text(card, "Amount", show.Text, w / 2, 184, if i == DAYS then 34 else 36, 7)
	-- (B, 2026-12-19, phone UI) the amount fits its card: a box the card's width less 16, its text scaled down only when it
	-- is longer (Studio's Italian "GRANDE PREMIO" was 238 px on the 200-px Day 7 card); every English amount keeps 34 / 36
	for _, n in { "Amount", "AmountDrop" } do
		local l = card:FindFirstChild(n)
		if l and l:IsA("TextLabel") then
			new("UITextSizeConstraint", { MaxTextSize = l.TextSize, MinTextSize = 18 }, l)
			l.AutomaticSize = Enum.AutomaticSize.None
			l.Size = UDim2.fromOffset(w - 16, l.Size.Y.Offset)
			l.TextScaled = true
		end
	end
	local subLabel = fitText(card, "Sub", show.Sub, w / 2, 224, w - 16, 17, 7)
	local dim = rect(card, "Dim", 0, 0, w, CH, 16, 8, BLACK)
	dim.BackgroundTransparency = 1
	local check = sticker(card, "Check", Icons:GetAttribute("check") or "", w / 2, 114, 96, 9)
	check.Visible = false
	local tag = rect(f, "Tag", -8, -14, 85, 30, 8, 10, K.btnRed[2])
	ink(tag, 3)
	tag.Rotation = -6
	tag:SetAttribute("Wiggle", -6)
	local tagText = text(tag, "Text", "TODAY!", 42, 14, 17, 11)
	tag.Visible = false
	cards[i] = { W = w, CardFrame = card, SubLabel = subLabel, SubText = show.Sub, DayLabel = dayLabel, TagText = tagText, Frame = f, Scale = sc, Ring = ringStroke, Check = check, Dim = dim, Tag = tag, Rays = rays, Icon = iconHolder, Art = iconArt, Base = base }
	x += w + GAP
end

-- CLAIM (or the time to the next reward), the toast over it, the note under it
local claim = button(s, "Claim", WX + WW / 2 - 230, WY + WH - 134, 460, 88, 14, K.btnLime, 5, "claim", 6)
local claimText = text(claim, "Label", "CLAIM!", 230, 40, 44, 7)
local claimDrop = claim:FindFirstChild("LabelDrop") :: TextLabel?
local toast = text(s, "Toast", "", WX + WW / 2, WY + WH - 154, 22, 9, hex("FF7A7A"))
toast.Visible = false
local note = text(s, "Note", "Miss two days in a row and the streak starts again from DAY 1", WX + WW / 2, WY + WH - 22, 18, 4, LAV)

----------------------------------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------------------------------
local open = false
local busyUntil = 0
local toastUntil = 0
local function state(): (number, boolean, boolean)
	local d = player:GetAttribute("DailyDay")
	local r = player:GetAttribute("DailyReady")
	if typeof(d) ~= "number" then
		return 1, false, false -- not loaded yet
	end
	return d, r == true, true
end
local function clock(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%02d:%02d:%02d", sec // 3600, (sec % 3600) // 60, sec % 60)
end
local function resetLeft(): number
	local reset = player:GetAttribute("DailyReset")
	return if typeof(reset) == "number" then reset - workspace:GetServerTimeNow() else 0
end

local function paintCards()
	local day, ready, loaded = state()
	local claimed = if ready then day - 1 elseif day == 1 then DAYS else day - 1
	if not loaded then
		claimed = 0
	end
	for i, c in cards do
		local done = i <= claimed
		local today = loaded and ready and i == day
		local tomorrow = loaded and not ready and i == day
		c.Dim.BackgroundTransparency = if done then 0.45 else 1
		c.Check.Visible = done
		c.Check.Rotation = 0
		c.Check.Scale.Scale = 1
		c.Ring.Enabled = today
		c.Rays.Visible = today
		c.Tag.Visible = today or tomorrow
		if today then
			setTag(c.Tag, "TODAY!", K.btnRed[2], false)
		elseif tomorrow then
			setTag(c.Tag, "TOMORROW", K.btnGold[2], true)
		end
	end
end

local function setClaimText(str: string, size: number)
	claimText.Text = str
	claimText.TextSize = size
	if claimDrop then
		claimDrop.TextSize = size
	end
end
local pillGap = " " -- (B, 2026-12-01, mobile UI audit D2) wider between NEW DAY and the time on a small touch screen
local pillPhone = false -- (B, 2026-12-19, phone icons) a phone: the time alone (applyCompact)
local function refresh()
	local day, ready, loaded = state()
	pillText.Text = (if pillPhone then "" else "NEW DAY" .. pillGap) .. clock(resetLeft()) -- (B, 2026-12-19, phone icons: pillPhone)
	if os.clock() < busyUntil then
		setClaimText("...", 44)
	elseif not loaded then
		setClaimText("LOADING...", 40)
		paintButton(claim, K.btnGrey)
	elseif ready then
		setClaimText(if day == DAYS then "CLAIM MEGA PRIZE!" else "CLAIM DAY " .. day .. "!", if day == DAYS then 38 else 44)
		paintButton(claim, K.btnLime)
	else
		setClaimText("NEXT IN " .. clock(resetLeft()), 38)
		paintButton(claim, K.btnGrey)
	end
	toast.Visible = os.clock() < toastUntil
end

----------------------------------------------------------------------------------------------------
-- open / close: the kit's show (pop, blur, sounds, the HUD around hides), the cards dropping in one by one
----------------------------------------------------------------------------------------------------
local SINK = "WH_DailySink"
local function closeWindow()
	if not open then
		return
	end
	open = false
	ContextActionService:UnbindAction(SINK)
	Kit.show(gui, false)
end

local function openWindow()
	if open or player:GetAttribute("InLobby") ~= true then
		return
	end
	open = true
	paintCards()
	refresh()
	ContextActionService:BindActionAtPriority(SINK, function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 40, Enum.PlayerActions.CharacterJump)
	for _, c in cards do
		c.Scale.Scale = 0
	end
	Kit.show(gui, true)
	for i, c in cards do
		task.delay(0.12 + i * 0.06, function()
			TweenService:Create(c.Scale, TweenInfo.new(0.38, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end)
	end
end

UserInputService.InputBegan:Connect(function(input: InputObject)
	if open and input.KeyCode == Enum.KeyCode.Backspace then
		closeWindow()
	end
end)

----------------------------------------------------------------------------------------------------
-- claiming: the card pops, a check is stamped, the prize flies to the corner, confetti, then the window closes
----------------------------------------------------------------------------------------------------
local fly = new("ScreenGui", { Name = "WH_DailyFx", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 58 }, playerGui)

local function confetti(from: Vector2)
	local v = camera.ViewportSize
	for _ = 1, 34 do
		local f = new("Frame", {
			Name = "Bit", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(from.X, from.Y),
			Size = UDim2.fromOffset(math.random(8, 15), math.random(14, 24)), BackgroundColor3 = Color3.fromHSV(math.random(), 0.85, 1),
			Rotation = math.random(0, 360), ZIndex = 10,
		}, fly)
		local up = UDim2.fromOffset(from.X + math.random(-260, 260), from.Y - math.random(80, 260))
		local down = UDim2.fromOffset(up.X.Offset + math.random(-80, 80), v.Y + 40)
		local t1 = TweenService:Create(f, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = up })
		local t2 = TweenService:Create(f, TweenInfo.new(1.4 + math.random(), Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = down, Rotation = f.Rotation + math.random(-600, 600) })
		t1:Play()
		t1.Completed:Connect(function()
			t2:Play()
		end)
		task.delay(3, function()
			f:Destroy()
		end)
	end
end

-- (B, 2026-11-30, record B-2026-11-30-daily-instant-close) where the claimed card was on screen at the click: the window
-- closes at once, the prize and the confetti still start from there
local clickArt: Vector2? = nil
local clickCard: Vector2? = nil

local function flyIcons(c: Card, from: Vector2?)
	local a = from or (c.Art.AbsolutePosition + c.Art.AbsoluteSize / 2)
	local v = camera.ViewportSize
	local goal = Vector2.new(v.X - 120, 40) -- the gems / stats corner
	for k = 1, 6 do
		local img = new("ImageLabel", {
			Name = "Fly", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Image = c.Art.Image,
			Position = UDim2.fromOffset(a.X, a.Y), Size = UDim2.fromOffset(64, 64), ZIndex = 11,
		}, fly)
		local mid = UDim2.fromOffset(a.X + math.random(-90, 90), a.Y - math.random(40, 120))
		task.delay(k * 0.05, function()
			local t1 = TweenService:Create(img, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = mid })
			t1:Play()
			t1.Completed:Wait()
			local t2 = TweenService:Create(img, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromOffset(goal.X, goal.Y), Size = UDim2.fromOffset(26, 26), ImageTransparency = 0.3 })
			t2:Play()
			t2.Completed:Wait()
			img:Destroy()
		end)
	end
end

local function celebrate(day: number)
	local c = cards[day]
	if not c then
		return
	end
	c.Scale.Scale = 1
	local pop = TweenService:Create(c.Scale, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1.14 })
	pop:Play()
	pop.Completed:Connect(function()
		TweenService:Create(c.Scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end)
	-- the check is stamped: big and turned, then down onto the card
	c.Check.Visible = true
	c.Check.Scale.Scale = 2.3
	c.Check.Rotation = -25
	TweenService:Create(c.Check.Scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(c.Check, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = 0 }):Play()
	TweenService:Create(c.Dim, TweenInfo.new(0.3), { BackgroundTransparency = 0.45 }):Play()
	c.Ring.Enabled = false
	c.Rays.Visible = false
	c.Tag.Visible = false
	flyIcons(c, clickArt)
	confetti(clickCard or (c.Frame.AbsolutePosition + c.Frame.AbsoluteSize / 2))
	clickArt, clickCard = nil, nil
	if day == DAYS then
		sBig.TimePosition = 0.3
		sBig:Play() -- (day 7: jingle + cascade stay as they were)
		sCoins.PlaybackSpeed = Feedback.pitch()
		sCoins.Volume = 0.45
		sCoins:Play()
	else
		-- -- (A, 2026-11-29 sound pass) pitch ladder by day; days 5 and 6 add a quiet coin cascade
		sClaim.PlaybackSpeed = (1.0 + 0.04 * (day - 1)) * Feedback.pitch()
		sClaim:Play()
		if day >= 5 then
			sCoins.PlaybackSpeed = Feedback.pitch()
			sCoins.Volume = 0.35
			sCoins:Play()
		end
	end
	task.delay(0.6, function()
		paintCards()
		refresh()
	end)
	-- (the window closed on the click: onClaim; user 2026-11-30 "si chiude in maniera istantanea appena clicchi claim")
end

local function onClaim()
	local _, ready, loaded = state()
	if not loaded or not ready or os.clock() < busyUntil then
		return
	end
	busyUntil = os.clock() + 2
	local day = state()
	local c = cards[day]
	if c then
		clickArt = c.Art.AbsolutePosition + c.Art.AbsoluteSize / 2
		clickCard = c.Frame.AbsolutePosition + c.Frame.AbsoluteSize / 2
	end
	remote:FireServer("Claim")
	closeWindow() -- at once (user 2026-11-30)
end

remote.OnClientEvent:Connect(function(kind: string, data: any)
	if kind == "Claimed" and type(data) == "table" then
		busyUntil = 0
		celebrate(tonumber(data.Day) or 1)
	elseif kind == "Refused" and typeof(data) == "string" then
		busyUntil = 0
		toast.Text = data
		toastUntil = os.clock() + 2.8
		clickArt, clickCard = nil, nil
		if not open then
			openWindow() -- the claim was refused after the window closed: show why
		end
		refresh()
	end
end)

-- (B, 2026-12-01, mobile UI audit D1, D2) small touch screens: the window is drawn at about 0.5, so its small texts get a design size
-- that is 11 px on screen (10 px for the note), the Day 3 / Day 7 lines are shortened to fit, the CLAIM button is 44 px tall and the
-- timer pill has a gap. Computed from the kit's fit scale (root.Fit), so a big screen keeps the design sizes.
local claimBottom = WY + WH - 134 + 88
-- (B, 2026-12-19, phone icons; user: "the icons are still too big on mobile") a phone (touch + compact): the window draws at
-- 0.88 of its old scale (FolkStudUI PHONE_WIN: about 0.43 on a 780 x 360 phone) and every card text at a fixed screen size,
-- wrapped, never cut and never under 11 px: the reward 11.2 px (all of it, on up to 4 lines up from the card's bottom), the
-- amount 13 px (up to 3 lines over it), the day 11 px; the icon takes the room left between them (from 56 up to its own
-- size; at most under the amount's first line). The lines a text takes are read off the label itself (its drawn text height
-- in a box of 4 / 3 lines: the translation as drawn), again whenever that changes. Before: the size constraints count
-- screen px, so the rewards shrank to 9-10 px ("150 GEMME + 2 GIRI") and the 18 px amount floor wrapped "15 MIN" /
-- "GRANDE PREMIO" onto a second line that the box cut. Also on a phone: the
-- timer pill shows the time alone (NUOVO GIORNO 00:00:00 does not fit its pill at 11 px) and the note 11 px (was 10).
-- PC, gamepad and tablets: unchanged.
-- (B, 2026-12-19, phone icons 2; tester: the Day 5 DOMANI tag covered the top 2.7 px of GIORNO 5) a phone: the tag 6 design
-- px taller than its text (was 1.35x) and every card's DAY n line lower, under the tag as it wiggles (phoneDayY); the icon
-- starts under that line. PC, gamepad and tablets: unchanged.
local TextService = game:GetService("TextService")
local phoneL, phoneAS = 26, 31 -- (applyCompact sets them: 11.2 / 13 px)
-- the lines a wrapped label's text takes in its box of `most` lines: its drawn text height over the box's (screen px, so any
-- scale cancels out); not drawn yet (a card at scale 0 as it drops in): the English text's lines
local function linesIn(l: TextLabel, ts: number, width: number, most: number): number
	local ay = l.AbsoluteSize.Y
	local ty = l.TextBounds.Y
	if ay > 1 and ty > 0 then
		return math.clamp(math.floor(most * ty / ay + 0.5), 1, most)
	end
	local b = TextService:GetTextSize(l.Text, ts, Enum.Font.FredokaOne, Vector2.new(width, 10000))
	return math.clamp(math.ceil(b.Y / ts - 0.01), 1, most)
end
local function iconSize(c: Card, size: number)
	for _, im in c.Icon:GetChildren() do
		if im:IsA("ImageLabel") then
			im.Size = UDim2.fromOffset(size, size)
		end
	end
end
local phoneCards = false
-- (B, 2026-12-19, phone icons 2; tester: on a 780 x 360 phone the Day 5 DOMANI tag covered the top 2.7 px of GIORNO 5) a
-- phone: the DAY n line's centre (design px), one height for every card, so its text's top clears the tag's bottom edge
-- (its 3-px outline included; paintCards draws the tag tagSize + 6 tall there) by 1.5 px on screen while the tag wiggles
-- (FolkStudUI: -6 +/- 4 degrees), over a small card's whole inner width (any translation of DAY n) and for the widest tag
-- (TOMORROW's); never above the 30 it had. The icon starts 5 design px under that text
local phoneDay = 30
local function phoneDayY(sc: number, dayTs: number, tagTs: number): number
	local tw = 22 + math.ceil(8 * 10.5 * tagTs / 17)
	local th = math.max(30, tagTs + 6)
	local cx, cy = -8 + tw / 2, -14 + th / 2
	local hw, hh = tw / 2 + 3, th / 2 + 3
	local low = -math.huge
	for _, deg in { -10, -2 } do
		local sn, cs = math.sin(math.rad(deg)), math.cos(math.rad(deg))
		for _, x in { 4, CW - 4 } do
			local u = math.clamp((x - cx + hh * sn) / cs, -hw, hw)
			low = math.max(low, cy + u * sn + hh * cs)
		end
	end
	return math.max(30, math.ceil(low + 1.5 / math.max(sc, 0.05) + dayTs / 2))
end
local function layPhoneCard(c: Card, i: number, L: number, AS: number)
	local w = c.W
	local inner = w - 8
	local card = c.CardFrame
	local bottom = CH - 8
	local str: string = c.SubText
	if str == "WHEEL SPIN" then
		str = "SPIN"
	end
	local sub: TextLabel = c.SubLabel
	sub.Text = str
	sub.TextScaled = false
	sub.TextWrapped = true
	sub.TextSize = L
	sub.TextYAlignment = Enum.TextYAlignment.Bottom
	sub.Size = UDim2.fromOffset(inner, 4 * L)
	sub.Position = UDim2.fromOffset(w / 2, bottom - 2 * L)
	if c.SubB then
		c.SubB.Visible = false
	end
	local aBottom = bottom - linesIn(sub, L, inner, 4) * L - 4
	for _, n in { "Amount", "AmountDrop" } do
		local l = card:FindFirstChild(n)
		if l and l:IsA("TextLabel") then
			l.TextScaled = false
			l.TextWrapped = true
			l.TextSize = AS
			-- (B, 2026-12-19, phone icons; review) its UITextSizeConstraint's floor (18, built for the scaled text) counts screen px
			-- and also lifts a fixed TextSize (measured in Studio): the 13 px amount drew at 18 and ran past its box. 11 here
			-- (restoreCard puts 18 back)
			local con = l:FindFirstChildOfClass("UITextSizeConstraint")
			if con then
				con.MinTextSize = 11
			end
			l.TextYAlignment = Enum.TextYAlignment.Bottom
			l.Size = UDim2.fromOffset(inner, 3 * AS)
			l.Position = UDim2.fromOffset(w / 2, aBottom - 1.5 * AS + (if n == "AmountDrop" then 4 else 0))
		end
	end
	local amount = card:FindFirstChild("Amount")
	local aTop = aBottom - (if amount and amount:IsA("TextLabel") then linesIn(amount, AS, inner, 3) else 1) * AS
	c.DayLabel.Position = UDim2.fromOffset(w / 2, phoneDay) -- (B, 2026-12-19, phone icons 2: under the tag)
	local top = phoneDay + c.DayLabel.TextSize / 2 + 5 -- (B, 2026-12-19, phone icons 2: was 30 + the label's box / 2 + 4)
	local low = aTop + math.floor(AS * 0.6) -- (the icon may reach under the amount's first line, as on PC)
	local size = math.clamp(low - top, 56, if i == DAYS then 128 else 84)
	iconSize(c, size)
	local cy = math.clamp(if i == DAYS then 110 else 106, top + size / 2, math.max(top + size / 2, low - size / 2))
	c.Icon.Position = UDim2.fromOffset(w / 2, cy)
	-- the lines read again once the labels are drawn (a property set is read back a frame later; a translation; the drop-in)
	if not c.PhoneHooked then
		c.PhoneHooked = true
		local function again()
			if phoneCards and not c.PhoneQueued then
				c.PhoneQueued = true
				task.defer(function()
					c.PhoneQueued = false
					if phoneCards and c.Scale.Scale >= 0.999 then
						layPhoneCard(c, i, phoneL, phoneAS)
					end
				end)
			end
		end
		for _, l in { sub, amount } do
			if l then
				l:GetPropertyChangedSignal("TextBounds"):Connect(again)
				l:GetPropertyChangedSignal("AbsoluteSize"):Connect(again)
			end
		end
	end
end
local function restoreCard(c: Card, i: number)
	local w = c.W
	local sub: TextLabel = c.SubLabel
	sub.TextScaled = true
	sub.TextWrapped = false
	sub.TextYAlignment = Enum.TextYAlignment.Center
	local ts = if i == DAYS then 34 else 36
	for _, n in { "Amount", "AmountDrop" } do
		local l = c.CardFrame:FindFirstChild(n)
		if l and l:IsA("TextLabel") then
			l.TextScaled = true
			l.TextWrapped = false
			l.TextSize = ts
			local con = l:FindFirstChildOfClass("UITextSizeConstraint")
			if con then
				con.MinTextSize = 18 -- (B, 2026-12-19, phone icons; review) as built (layPhoneCard sets 11)
			end
			l.TextYAlignment = Enum.TextYAlignment.Center
			l.Size = UDim2.fromOffset(w - 16, ts * 1.3)
			l.Position = UDim2.fromOffset(w / 2, 184 + (if n == "AmountDrop" then 4 else 0))
		end
	end
	iconSize(c, if i == DAYS then 128 else 84)
	c.Icon.Position = UDim2.fromOffset(w / 2, if i == DAYS then 110 else 106)
	c.DayLabel.Position = UDim2.fromOffset(w / 2, 30) -- (B, 2026-12-19, phone icons 2) as built (layPhoneCard moves it)
end
local function applyCompact()
	local sc = root.Fit.Scale
	if sc <= 0.1 then
		return
	end
	local touch = Device.compact() or Device.input() == "touch"
	local tight = touch and sc < 0.75
	local f11, f10 = math.ceil(11 / sc), math.ceil(10 / sc)
	local function fl(base: number, floor: number): number
		return if touch then math.max(base, floor) else base
	end
	local function setLabel(l: TextLabel, size: number)
		l.TextSize = size
		l.Size = UDim2.fromOffset(0, size * 1.3)
	end
	local sz = fl(17, f11)
	local phone = Device.input() == "touch" and Device.compact() -- (B, 2026-12-19, phone icons)
	local L, AS = math.ceil(11.2 / sc), math.ceil(13 / sc)
	phoneL, phoneAS = L, AS
	phoneDay = if phone then phoneDayY(sc, fl(22, f11), fl(17, f11)) else 30 -- (B, 2026-12-19, phone icons 2)
	for i, c in cards do
		if phone then -- (B, 2026-12-19, phone icons)
			setLabel(c.DayLabel, fl(22, f11))
			layPhoneCard(c, i, L, AS)
			continue
		end
		if phoneCards then
			restoreCard(c, i)
		end
		local w = c.W
		local str: string = c.SubText
		local second: string? = nil
		if tight then
			if str == "WHEEL SPIN" then
				str = "SPIN"
			end
			if i == DAYS then
				local a, b = string.match(str, "^(.*)%s+(%+ .*)$") -- "150 GEMS + 2 SPINS" / "+ 2x 30 MIN"
				if a and b then
					str, second = a, b
				end
			end
		end
		local sub: TextLabel = c.SubLabel
		sub.Text = str
		sub.Size = UDim2.fromOffset(if tight then w - 8 else w - 16, sz * 1.3)
		local con = sub:FindFirstChildOfClass("UITextSizeConstraint")
		if con then
			con.MaxTextSize = sz
		end
		if second then
			local sb: TextLabel? = c.SubB
			if not sb then
				sb = fitText(c.CardFrame, "Sub2", second, w / 2, 0, w - 8, sz, 7)
				c.SubB = sb
			end
			local b2 = sb :: TextLabel
			b2.Text = second
			b2.Visible = true
			b2.Size = UDim2.fromOffset(w - 8, sz * 1.3)
			local con2 = b2:FindFirstChildOfClass("UITextSizeConstraint")
			if con2 then
				con2.MaxTextSize = sz
			end
			sub.Position = UDim2.fromOffset(w / 2, 218)
			b2.Position = UDim2.fromOffset(w / 2, 218 + sz * 1.12)
		else
			local sb: TextLabel? = c.SubB
			if sb then
				sb.Visible = false
			end
			sub.Position = UDim2.fromOffset(w / 2, 224)
		end
		setLabel(c.DayLabel, fl(22, f11))
	end
	phoneCards = phone -- (B, 2026-12-19, phone icons)
	setLabel(subtitle, fl(24, f11))
	-- (B, 2026-12-19, phone UI) the timer: the size is the cap of its fixed box (see the pill)
	local pts = fl(22, f11)
	pillText.TextSize = pts
	pillText.Size = UDim2.fromOffset(PILL_TEXT_W, pts * 1.3)
	pillCap.MaxTextSize = pts
	pillCap.MinTextSize = math.floor(pts * 0.7)
	-- (B, 2026-12-19, phone icons) a phone: the time alone at a fixed 11.5 px (refresh drops NEW DAY)
	pillPhone = phone
	pillText.TextScaled = not phone
	if phone then
		pillText.TextSize = math.ceil(11.5 / sc)
		pillCap.MinTextSize = 11 -- (B, 2026-12-19, phone icons; review) the floor above (18 screen px) lifted the fixed 11.5 px time to 18
		pillText.Size = UDim2.fromOffset(PILL_TEXT_W, pillText.TextSize * 1.3)
	end
	setLabel(toast, fl(22, f11))
	setLabel(note, fl(18, if phone then f11 else f10)) -- (B, 2026-12-19, phone icons: 11 px on a phone)
	pillGap = if tight then "   " else " "
	local ts = fl(17, f11)
	if ts ~= tagSize or tagPhone ~= phone then -- (B, 2026-12-19, phone icons 2: tagPhone)
		tagSize = ts
		tagPhone = phone
		paintCards()
	end
	-- CLAIM: 44 px tall on screen, its bottom edge stays, the toast above it moves up with it
	local ch = if touch then math.min(120, math.max(88, math.ceil(44 / sc) + 2)) else 88
	claim.Size = UDim2.fromOffset(460, ch)
	claim.Position = UDim2.fromOffset(WX + WW / 2, claimBottom - ch / 2)
	claimText.Position = UDim2.fromOffset(230, ch / 2 - 4)
	if claimDrop then
		claimDrop.Position = UDim2.fromOffset(230, ch / 2)
	end
	toast.Position = UDim2.fromOffset(WX + WW / 2, claimBottom - ch - 20)
	refresh()
end

-- the kit's runtime: fit, hover / press pops, the actions, the gamepad (B closes), idle life (rays, tags, the ring)
Kit.live(gui, { close = closeWindow, claim = onClaim })
root.Fit:GetPropertyChangedSignal("Scale"):Connect(applyCompact)
gui:GetPropertyChangedSignal("Enabled"):Connect(function()
	if gui.Enabled then
		applyCompact()
	end
end)
Device.Changed:Connect(applyCompact)
applyCompact()

----------------------------------------------------------------------------------------------------
-- the DAILY button in the lobby's top-right stats panel (the kit's button look: lip, gradient face, outlined sticker)
----------------------------------------------------------------------------------------------------
local tile: TextButton? = nil
local badge: Frame? = nil
local function makeTile(parent: Instance): TextButton
	local b = new("TextButton", { Name = "DailyButton", Position = UDim2.fromOffset(26, -2), Size = UDim2.fromOffset(70, 70), Text = "", AutoButtonColor = false, BackgroundColor3 = K.btnPurple[3], ZIndex = 20 }, parent)
	round(b, 16)
	ink(b, 4)
	local face = new("Frame", { Name = "Face", Size = UDim2.new(1, 0, 1, -5), ZIndex = 20 }, b)
	round(face, 15)
	grad(face, K.btnPurple[1], K.btnPurple[2])
	rect(face, "Gloss", 7, 5, 56, 8, 4, 21, WHITE).BackgroundTransparency = 0.75
	local tileIcon = sticker(b, "Icon", Icons:GetAttribute("gift") or "", 35, 27, 46, 21)
	local tileLabel = text(b, "Label", "DAILY", 35, 52, 16, 23)
	local bd = new("Frame", { Name = "Badge", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -4, 0, 4), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = K.btnRed[2], ZIndex = 23 }, b)
	round(bd, 14)
	ink(bd, 3)
	text(bd, "Mark", "!", 14, 13, 20, 24)
	new("UIScale", {}, bd)
	local pop = new("UIScale", { Name = "Pop" }, b)
	b.MouseEnter:Connect(function()
		TweenService:Create(pop, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.08 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(pop, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end)
	b.Activated:Connect(openWindow)
	badge = bd
	-- (B, 2026-12-01, mobile UI round 2 R2-D1) on phones the 70 design px button is only about 40 screen px; a transparent hit area sticks out of it so the tap target reaches 44 px, the art stays as it is
	local hit = new("TextButton", { Name = "DailyHit", BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 19, Visible = false }, b)
	hit.Activated:Connect(openWindow)
	local function fitHit()
		local phone = Device.compact() or Device.input() == "touch"
		local sc = 1
		local a = b.Parent
		while a do
			local f = a:FindFirstChild("Fit")
			if f and f:IsA("UIScale") then
				sc = f.Scale
				break
			end
			a = a.Parent
		end
		-- (B, 2026-12-19, phone icons) a phone: DAILY at 11 px at least; a word too long for the tile and the 8 px to the gem
		-- plate on either side (Studio's Italian GIORNALIERO: 67 px at 11, the room 40) hides, the gift alone, centred
		local onPhone = Device.input() == "touch" and Device.compact() and sc > 0
		local ls = if onPhone then math.max(16, math.ceil(11 / sc)) else 16
		if tileLabel.TextSize ~= ls then
			tileLabel.TextSize = ls
			tileLabel.Size = UDim2.fromOffset(0, ls * 1.3)
		end
		local k = if b.AbsoluteSize.X > 0 then b.AbsoluteSize.X / 70 else sc
		local fits = not onPhone or tileLabel.TextBounds.X <= (70 + 16) * k + 0.5
		tileLabel.Visible = fits
		tileIcon.Position = UDim2.fromOffset(35, if fits then 27 else 31)
		local need = if phone and sc > 0 then math.ceil((44 / sc - 70) / 2) + 1 else 0 -- design px to add per side
		if need <= 0 then
			hit.Visible = false
			return
		end
		-- the stats plate starts 8 design px to the right, so the right side stops at 7; the left side takes the rest
		local right = math.min(need, 7)
		local left = math.min(need + (need - right), 24)
		-- (B, 2026-12-19, phone icons) the stats draw at 0.464 on a phone now (14 per side): 8 left the tap 40 px tall; up to 18
		-- keeps it 44 (its bottom reaches into the NEXT plate under the tile, which has no tap)
		local vert = math.min(need, 18)
		hit.Position = UDim2.fromOffset(-left, -vert)
		hit.Size = UDim2.fromOffset(70 + left + right, 70 + vert * 2)
		hit.Visible = true
	end
	fitHit()
	Device.Changed:Connect(fitHit)
	b:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHit)
	tileLabel:GetPropertyChangedSignal("TextBounds"):Connect(fitHit) -- (B, 2026-12-19, phone icons: a translation that arrives late)
	return b
end

local function ensureTile()
	if tile and tile.Parent then
		return
	end
	local stats = playerGui:FindFirstChild("WH_LobbyStats")
	local stage = stats and stats:FindFirstChild("Root") and stats.Root:FindFirstChild("Stage")
	if stage then
		tile = makeTile(stage)
	end
end

----------------------------------------------------------------------------------------------------
-- auto-open: the first time this session reaches the lobby while a reward is waiting
----------------------------------------------------------------------------------------------------
-- "in the lobby" = InLobby and the lobby HUD on screen (the loading cover is gone; InMenu stays true in the lobby)
local function lobbyShown(): boolean
	if player:GetAttribute("InLobby") ~= true then
		return false
	end
	local stats = playerGui:FindFirstChild("WH_LobbyStats") :: ScreenGui?
	local r = stats and stats:FindFirstChild("Root") :: GuiObject?
	return stats ~= nil and stats.Enabled and r ~= nil and r.Visible
end
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; vault note "Weekend Heist - Prompt Pacing") the auto-open waits on the
-- shared gate (Shared/PromptGate, a Reward that takes the screen): 4 s after the lobby HUD, off the pad, no other card,
-- window or Roblox prompt, 8 s after any pop-up (the banked toast first); it holds the lower priorities (the goal card,
-- the lobby cards) until it has opened. Only on arriving in the lobby with the reward waiting: PLAY pressed or the pad
-- first leaves it for the next return, and a day that turns over in the lobby leaves only the button's badge.
-- (Config.AutoOpenDelay is no longer used.)
local Gate = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any
local autoDone = false
local arrivedReady: boolean? = nil -- the reward was waiting when the lobby came on screen (this visit)
local autoWaiting = false
local function tryAuto()
	if autoDone or open or autoWaiting then
		return
	end
	-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest; user: no popup at the first visit) the
	-- server claims a first visit's Day 1 quietly (DailyService); the window still opens from the lobby button
	if player:GetAttribute("DailyFirstVisit") == true then
		return
	end
	local _, ready, loaded = state()
	if not loaded then
		return
	end
	if not lobbyShown() then
		arrivedReady = nil
		return
	end
	if arrivedReady == nil then
		arrivedReady = ready
	end
	if not ready or not arrivedReady then
		return
	end
	autoWaiting = true
	task.spawn(function()
		local pulse = player:GetAttribute("LobbyPlayPulse")
		local ok = Gate.wait(Gate.P.Reward, {
			blocking = true, within = 90, hold = 0.3, name = "daily",
			abort = function()
				return not lobbyShown() or open or player:GetAttribute("LobbyPlayPulse") ~= pulse
					or player:GetAttribute("PadName") ~= nil
			end,
		})
		autoWaiting = false
		local _, r2 = state()
		if ok and r2 and lobbyShown() and not open and player:GetAttribute("DailyFirstVisit") ~= true then
			autoDone = true
			local release = Gate.claim("daily")
			openWindow()
			task.spawn(function()
				while open do
					task.wait(0.25)
				end
				release()
			end)
		elseif not open then
			arrivedReady = false -- PLAY, the pad or no calm moment: the next return to the lobby (the badge stays)
		end
	end)
end
player:GetAttributeChangedSignal("InLobby"):Connect(function()
	if player:GetAttribute("InLobby") ~= true then
		closeWindow()
	end
end)

----------------------------------------------------------------------------------------------------
-- every frame: today's card bobs and its icon rocks, the button's badge bounces (rays, tags and the ring: the kit)
----------------------------------------------------------------------------------------------------
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	local day, ready, loaded = state()
	if open then
		for i, c in cards do
			if loaded and ready and i == day then
				c.Frame.Position = c.Base + UDim2.fromOffset(0, math.sin(now * 3.2) * 5)
				c.Icon.Rotation = math.sin(now * 2.4) * 6
			elseif c.Frame.Position ~= c.Base then
				c.Frame.Position = c.Base
				c.Icon.Rotation = 0
			end
		end
	end
	local t = tile
	if t then
		t.Visible = player:GetAttribute("InLobby") == true
		local bd = badge
		if bd then
			bd.Visible = loaded and ready
			local sc = bd:FindFirstChildOfClass("UIScale")
			if sc then
				sc.Scale = 1 + 0.14 * math.max(0, math.sin(now * 5))
			end
		end
		-- a little wiggle every few seconds while a reward waits
		local phase = now % 3
		t.Rotation = if loaded and ready and phase < 0.5 then math.sin(phase * 25) * 7 * (1 - phase * 2) else 0
	end
end)

task.spawn(function()
	while true do
		ensureTile()
		tryAuto()
		if open then
			refresh()
		end
		task.wait(0.5)
	end
end)
