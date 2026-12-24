--!strict
-- GiftClient (Agent A, 2026-12-15, record A-2026-12-15-playtime-gifts; user: "fai piccola icona per il gift, con regali
-- graduali in base al play time fino ad arrivare a mezz'ora, il regalo dopo che si sta sbloccando non si vede", "c'e l icona
-- dei regali a tempo che fa animazioni quando e pronto col timer nell icona"; mockups r_icon / r_heist / r_rewards approved:
-- "Approve, build them"; vault note "Weekend Heist - Retention Rewards"). The heist's playtime gifts on screen
-- (Systems/PlaytimeGifts gives them; the ladder is Shared/RetentionConfig.HeistGifts):
--   * the icon right of the LOOTED plate (HeistHud.Mountain; past HUD's RAID BONUS chip when it sits beside the plate), as
--     tall as the plate: a gift in a gold ring that fills toward the next gift, the time left inside, a badge with what comes
--     next (hand +25%, bag +25%, 2X, gems, tokens). Last HOT s: it beats and glows. Due: rays, the box jumps, "OPEN"; it
--     opens by itself after AUTO_OPEN s when no scene is up, or at once on a tap. All opened: grey with a check until the
--     next heist. Only in a heist, never in a scene, the tutorial, or while the HUD (the plate) is hidden.
--   * tap / click on it (in the heist: V, then click) opens the PLAYTIME GIFTS window: the 8 gifts, opened ones grey with a
--     check, the next one with a gold border, its time and bar; the boosts won so far in the footer. X, a click outside or
--     the icon again closes it.
--   * an opened gift (Remotes.PlaytimeGifts "Opened"): Feedback's licensed cues (Gem / Milestone / Good, random pitch inside
--     Feedback.play), a HUD notice and a pop of the icon; during a scene they wait for its end. Never a blocking pop-up.
-- (A, 2026-12-17, record A-2026-12-16-fix-gifts) The window's minutes are the server's scaled ones (PGiftMins: crews
-- end sooner); a gift neither opens by itself nor celebrates while an event's warning is up (and AFTER_WARN s after it),
-- so the warning stays readable (readiness S1); "Finished" (the win opened the rest) shows one gems notice.
-- Design px: the icon follows the plate's height, the window Device.windowScale. ReduceEffects drops the motion.
-- (B, 2026-12-19, phone UI; user: the game is unplayable on phones) the window registers itself with Shared/PromptGate (the
-- attribute GateWindow): no automatic card while it is open, and a card up leaves when it opens (Shared/NudgeCard; a
-- HAVING FUN? card stood beside its X). A compact screen's line under PLAYTIME GIFTS (cut after "...STOPS WHEN YOU" on a
-- 780 x 360 phone) wraps onto two lines of SUB_PX px or more on screen, the window's size unchanged (fitSub).
-- (B, 2026-12-19, phone icons; user: the icons and windows are still too big on phones) a phone (touch + compact screen):
-- the window keeps its size; the X gets a clear tap area of TAP_PX px or more on screen (CloseTap; the drawn X stays),
-- each gift's value wraps onto two lines of PHONE_PX px or more inside its slot (the picture a little smaller and higher;
-- "CAPACITY +15%" drew 9 px on one line), the line under the title and the footer read PHONE_PX px or more (the footer on
-- two lines at most; past them, the boosts alone). PC, gamepad and tablets as before (fitPhone).
-- (B, 2026-12-19, phone icons 2; tester: the window ended 2 px over the screen's bottom with its shadow, and the line under
-- the title ended 0.3 px over the gifts, into their outline) a phone: the room under the line, between the rows and for
-- the footer follows the texts' size at the window's scale (phoneRoom), and the window takes the largest scale (never over
-- the one it had) that keeps it whole with its shadow 8 px or more over the screen's bottom, the line under the title 3 px
-- or more over the gifts' outline and every text 11 px or more (fitWindow). PC, gamepad and tablets as before.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService") -- (B, 2026-12-19, readiness UI-S13) the gamepad's selection in the window
local TextService = game:GetService("TextService") -- (B, 2026-12-19, readiness UI-S4) the badge's width

local player = Players.LocalPlayer
local pg = player:WaitForChild("PlayerGui") :: PlayerGui
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = (require(Shared:WaitForChild("RetentionConfig")) :: any).HeistGifts
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local icons = ReplicatedStorage:WaitForChild("UiIcons")
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no bags, so the BAG gifts read CAPACITY (they add
-- to LoopState's carried capacity, the held tool's now)
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("PlaytimeGifts", math.huge) :: RemoteEvent

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local GOLD, LIME, LAVENDER = hex("FFD84A"), hex("8CFF00"), hex("C9B6EF")
local TRACK, PLATE = hex("3B1A66"), hex("1A0733")
local GREY_TRACK, GREY_PLATE, GREY_ART = hex("4A4458"), hex("2A2633"), hex("8C8698")
local SLOT, SLOT_DONE, SLOT_BIG, BIG_EDGE = hex("2B0F4D"), hex("231E2C"), hex("4A1834"), hex("FF9A2E")
local RAYS = "rbxassetid://93979830959052" -- the game's own rays (FolkStudUI.ART.rays)
local AUTO_OPEN = 1.2 -- s a due gift says OPEN before it opens by itself
local HOT = 10 -- s: the last ones beat
local D = 100 -- the icon's design size
local MIN_TAP = 46 -- px: the icon's smallest size on screen (a touch target)

local LADDER: { any } = Config.Ladder
local N = #LADDER
-- each kind: the badge colour, the badge's picture, the window's picture
local KIND: { [string]: { Color: Color3, Badge: string, Slot: string } } = {
	Tokens = { Color = hex("FFC93A"), Badge = "token", Slot = "token" },
	Grab = { Color = hex("FF8A30"), Badge = "hand", Slot = "hand" },
	Gems = { Color = hex("3FC6FF"), Badge = "gem", Slot = "gem" },
	Bag = { Color = hex("5BD12A"), Badge = "bag", Slot = "bag" },
	X2 = { Color = hex("FF5FA8"), Badge = "token", Slot = "token" },
	Big = { Color = hex("FFC93A"), Badge = "gem", Slot = "gift" },
}

------------------------------------------------------------------------------------------------------------------------
-- helpers

local function art(key: string): string
	local v = icons:GetAttribute(key)
	return if typeof(v) == "string" then v else ""
end

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0
	end
	o.Parent = parent
	return o
end

local function round(o: Instance, r: number?)
	new("UICorner", { CornerRadius = if r then UDim.new(0, r) else UDim.new(0.5, 0) }, o)
end

local function outline(o: Instance, t: number, c: Color3?): UIStroke
	return new("UIStroke", { Thickness = t, Color = c or BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Round }, o)
end

-- a FredokaOne label with the kit's black outline (scaled to its box, at most `size`)
local function label(parent: Instance, name: string, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = size,
		TextColor3 = color, TextScaled = true }, parent)
	new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.max(8, math.floor(size * 0.5)) }, l)
	new("UIStroke", { Thickness = math.clamp(size * 0.12, 1.5, 3.5), Color = BLACK, LineJoinMode = Enum.LineJoinMode.Round }, l)
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end

local function commas(n: number): string
	local s = tostring(math.floor(n + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (s:gsub("^,", ""))
end

local function short(n: number): string
	n = math.floor(n + 0.5)
	if n >= 1e6 then
		return (string.format("%.1fM", n / 1e6):gsub("%.0M$", "M"))
	elseif n >= 1e4 then
		return string.format("%dK", math.floor(n / 1000 + 0.5))
	elseif n >= 1000 then
		return (string.format("%.1fK", n / 1000):gsub("%.0K$", "K"))
	end
	return tostring(n)
end

local function clock(s: number): string
	s = math.max(0, math.ceil(s - 1e-6))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function pct(x: number): string
	return string.format("%d%%", math.floor(x * 100 + 0.5))
end

local function attrNum(k: string): number?
	local v = player:GetAttribute(k)
	return if typeof(v) == "number" and v == v then v else nil
end

-- gift i's minute in this heist (the server scales the ladder by crew size and difficulty: PGiftMins)
local function minuteOf(i: number): number
	local s = player:GetAttribute("PGiftMins")
	local v = if typeof(s) == "string" then tonumber((string.split(s, ","))[i]) else nil
	return v or LADDER[i].Minute
end

local function reduced(): boolean
	return Feedback.reduced() == true
end

-- the share of a kind won once gift i is opened (GRAB +50% at the second one)
local function cumulative(i: number, kind: string): number
	local sum = 0
	for j = 1, math.min(i, N) do
		if LADDER[j].Kind == kind then
			sum += LADDER[j].Add or 0
		end
	end
	return sum
end

-- the badge: what the next gift adds
local function badgeValue(g: any, val: number?): string
	if g.Kind == "Tokens" then
		return if val then "+" .. short(val) else "+1 MIN"
	elseif g.Kind == "Grab" or g.Kind == "Bag" then
		return "+" .. pct(g.Add or 0)
	elseif g.Kind == "X2" then
		return "2X"
	end
	return tostring(g.Gems or 0)
end

-- the window: the line under each gift
local got: { [number]: number } = {} -- tokens given by the gifts opened while this client watched
local function slotValue(i: number, g: any, val: number?): string
	if g.Kind == "Tokens" then
		local n = got[i] or val
		return if n then "+" .. short(n) else "TOKENS"
	elseif g.Kind == "Grab" then
		return "GRAB +" .. pct(cumulative(i, "Grab"))
	elseif g.Kind == "Bag" then
		return (if RACK_V2 then "CAPACITY +" else "BAG +") .. pct(cumulative(i, "Bag"))
	elseif g.Kind == "Gems" then
		return string.format("%d GEMS", g.Gems or 0)
	elseif g.Kind == "X2" then
		return string.format("2X %d MIN", math.floor((g.Seconds or 180) / 60 + 0.5))
	end
	return "BIG GIFT"
end

-- the notice, its kind and its cue for an opened gift
local function toastFor(i: number, tokens: number, gems: number): (string, string, string)
	local g = LADDER[i]
	if g.Kind == "Tokens" then
		return string.format("+%s TOKENS: PLAYTIME GIFT", commas(tokens)), "good", "Good"
	elseif g.Kind == "Grab" then
		return string.format("GRAB +%s UNTIL THE HEIST ENDS", pct(cumulative(i, "Grab"))), "good", "Good"
	elseif g.Kind == "Bag" then
		return string.format(if RACK_V2 then "CAPACITY +%s UNTIL THE HEIST ENDS" else "BAG +%s UNTIL THE HEIST ENDS", pct(cumulative(i, "Bag"))), "good", "Good"
	elseif g.Kind == "Gems" then
		return string.format("+%d GEMS: PLAYTIME GIFT", gems), "gems", "Gem"
	elseif g.Kind == "X2" then
		return string.format("2X TOKENS FOR %d MIN", math.floor((g.Seconds or 180) / 60 + 0.5)), "good", "Good"
	end
	return string.format("BIG GIFT! +%d GEMS +%s TOKENS", gems, commas(tokens)), "gems", "Milestone"
end

local function inHeist(): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true
end

-- a cutscene, the victory scene, a scripted camera or the tutorial (RetentionClient's rule)
local function sceneOn(): boolean
	local cam = workspace.CurrentCamera
	if (cam and cam.CameraType == Enum.CameraType.Scriptable) or player:GetAttribute("InCutscene") == true
		or player:GetAttribute("EventCutscene") == true then
		return true
	end
	local step = player:GetAttribute("TutStep")
	return typeof(step) == "number" and step > 0
end

local function seen(o: Instance?): boolean
	if not o or not o:IsA("GuiObject") or not o.Visible or o.AbsoluteSize.X < 2 then
		return false
	end
	local sg = o:FindFirstAncestorWhichIsA("ScreenGui")
	if not sg or not sg.Enabled then
		return false
	end
	local p = o.Parent
	while p and p ~= sg do
		if p:IsA("GuiObject") and not p.Visible then
			return false
		end
		p = p.Parent
	end
	return true
end

------------------------------------------------------------------------------------------------------------------------
-- the icon

local gui = new("ScreenGui", { Name = "WH_GiftHud", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 5,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, pg) :: ScreenGui

-- a GuiObject's top-left in this gui (AbsolutePosition counts from under Roblox's top bar; this gui ignores the inset)
local function rect(o: GuiObject): (Vector2, Vector2)
	return o.AbsolutePosition - gui.AbsolutePosition, o.AbsoluteSize
end

local root = new("Frame", { Name = "Gift", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
	Size = UDim2.fromOffset(D, D), Visible = false }, gui) :: Frame
local fit = new("UIScale", { Name = "Fit" }, root) :: UIScale
local body = new("Frame", { Name = "Body", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, root) :: Frame
local pop = new("UIScale", { Name = "Pop" }, body) :: UIScale
local rays = new("ImageLabel", { Name = "Rays", BackgroundTransparency = 1, Image = RAYS, ImageColor3 = GOLD, ImageTransparency = 0.2,
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(2.4, 2.4), Visible = false,
	ZIndex = 1 }, body) :: ImageLabel
local glow = new("Frame", { Name = "Glow", BackgroundColor3 = GOLD, BackgroundTransparency = 0.6, AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.24, 1.24), Visible = false, ZIndex = 1 }, body) :: Frame
round(glow)
local disc = new("Frame", { Name = "Disc", BackgroundColor3 = TRACK, AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 2 }, body) :: Frame
round(disc)
outline(disc, 4)
-- the ring: two halves, each a gold disc cut by a hard gradient, filling clockwise from 12 o'clock
local HARD = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(0.501, 1), NumberSequenceKeypoint.new(1, 1) })
local fills: { Frame } = {}
local function half(name: string, x: number): UIGradient
	local clip = new("Frame", { Name = name, BackgroundTransparency = 1, ClipsDescendants = true, Position = UDim2.fromScale(x, 0),
		Size = UDim2.fromScale(0.5, 1), ZIndex = 2 }, disc)
	local c = new("Frame", { Name = "Fill", BackgroundColor3 = GOLD, Position = UDim2.fromScale(-2 * x, 0), Size = UDim2.fromScale(2, 1),
		ZIndex = 2 }, clip)
	round(c)
	table.insert(fills, c)
	return new("UIGradient", { Transparency = HARD }, c)
end
local gradR = half("R", 0.5)
local gradL = half("L", 0)
local function setRing(p: number)
	local r = math.clamp(p, 0, 1) * 360
	gradR.Rotation = math.clamp(r, 0, 180)
	gradL.Rotation = math.clamp(r, 180, 360)
end
setRing(0)
local inner = new("Frame", { Name = "Inner", BackgroundColor3 = PLATE, AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.78, 0.78), ZIndex = 3 }, disc) :: Frame
round(inner)
outline(inner, 3)
local BOX_AT = UDim2.fromScale(0.5, 0.37)
local box = new("ImageLabel", { Name = "Box", BackgroundTransparency = 1, Image = art("gift"), ScaleType = Enum.ScaleType.Fit,
	AnchorPoint = Vector2.new(0.5, 0.5), Position = BOX_AT, Size = UDim2.fromScale(0.52, 0.52), ZIndex = 4 }, inner) :: ImageLabel
local check = new("Frame", { Name = "Check", BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.76), Size = UDim2.fromScale(0.36, 0.36), Visible = false, ZIndex = 5 }, inner) :: Frame
round(check)
outline(check, 3)
new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, Image = art("check"), ScaleType = Enum.ScaleType.Fit,
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.76, 0.76), ZIndex = 6 }, check)
local timer = label(inner, "Time", 28, WHITE, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.76),
	Size = UDim2.fromScale(0.96, 0.34), ZIndex = 5 })
-- the badge: what comes next
local badge = new("Frame", { Name = "Badge", BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.fromScale(0.46, 0.02), Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 7 }, body) :: Frame
round(badge)
outline(badge, 3)
local badgeTint = new("UIGradient", { Rotation = 90 }, badge) :: UIGradient
new("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingRight = UDim.new(0, 9) }, badge)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
	Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, badge)
local badgeArt = new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit,
	Size = UDim2.fromOffset(30, 30), LayoutOrder = 1, ZIndex = 8 }, badge) :: ImageLabel
local badgeText = new("TextLabel", { Name = "Value", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = 24,
	TextColor3 = WHITE, Size = UDim2.fromOffset(0, 30), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2, ZIndex = 8 }, badge) :: TextLabel
new("UIStroke", { Thickness = 2.5, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Round }, badgeText)
local hit = new("TextButton", { Name = "Hit", BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 10 }, root) :: TextButton

local mode = "" -- count | hot | due | done
local function look(m: string)
	if m == mode then
		return
	end
	mode = m
	local done, due = m == "done", m == "due"
	disc.BackgroundColor3 = if done then GREY_TRACK else TRACK
	for _, f in fills do
		f.BackgroundColor3 = if done then GREY_ART else GOLD
	end
	inner.BackgroundColor3 = if done then GREY_PLATE elseif due then GOLD else PLATE
	box.ImageColor3 = if done then GREY_ART else WHITE
	check.Visible = done
	timer.Visible = not done
	timer.TextColor3 = if m == "hot" then GOLD else WHITE
	rays.Visible = due and not reduced()
	glow.Visible = due or m == "hot"
	glow.BackgroundTransparency = 0.6
	if done then
		badge.Visible = false
		setRing(1)
	end
	if not due then
		box.Position = BOX_AT
		box.Rotation = 0
	end
end

local shownNo, shownVal = -1, -1
local function paintBadge(no: number, val: number?)
	local g = LADDER[no]
	if not g then
		badge.Visible = false
		return
	end
	local k = KIND[g.Kind] or KIND.Tokens
	badge.Visible = true
	badge.BackgroundColor3 = WHITE
	badgeTint.Color = ColorSequence.new(k.Color:Lerp(WHITE, 0.28), k.Color)
	badgeArt.Image = art(k.Badge)
	badgeText.Text = badgeValue(g, val)
end

-- the icon pops and a copy of the box flies out of it
local function burst()
	if reduced() then
		return
	end
	pop.Scale = 1.25
	TweenService:Create(pop, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	local ghost = new("ImageLabel", { Name = "Ghost", BackgroundTransparency = 1, Image = box.Image, ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.4), Size = UDim2.fromScale(0.42, 0.42), ZIndex = 9 }, body)
	TweenService:Create(ghost, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = UDim2.fromScale(1.4, 1.4), ImageTransparency = 1, Rotation = 18 }):Play()
	task.delay(0.55, function()
		ghost:Destroy()
	end)
end

-- (B, 2026-12-19, phone UI) a phone: an opened gift's tokens show on the badge ("+120", in the tokens' colour) for BADGE_HOLD
-- s instead of a centre notice (HUD floats them by the token counter too); then the next gift's badge comes back
local BADGE_HOLD = 1.6 -- (B, 2026-12-19, phone UI)
local badgeHold = 0 -- (B, 2026-12-19, phone UI) the os.clock() until which the badge keeps the tokens
local function popBadge(tokens: number) -- (B, 2026-12-19, phone UI)
	badgeHold = os.clock() + BADGE_HOLD
	shownNo = -1 -- (repainted when the hold ends)
	local k = KIND.Tokens
	badge.Visible = true
	badgeTint.Color = ColorSequence.new(k.Color:Lerp(WHITE, 0.28), k.Color)
	badgeArt.Image = art(k.Badge)
	badgeText.Text = "+" .. short(tokens)
end

------------------------------------------------------------------------------------------------------------------------
-- the PLAYTIME GIFTS window (built the first time it opens)

local wgui = new("ScreenGui", { Name = "WH_GiftWindow", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 20,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, pg) :: ScreenGui
wgui:SetAttribute("GateWindow", true) -- (B, 2026-12-19, phone UI) a window for the shared gate (PromptGate.windowOpen)
type Slot = { Frame: Frame, Stroke: UIStroke, Top: TextLabel, Art: ImageLabel, Value: TextLabel, Check: Frame, Bar: Frame, Fill: Frame }
local slots: { Slot } = {}
local holder: Frame? = nil
local holderFit: UIScale? = nil
local holderPop: UIScale? = nil
local grid: UIGridLayout? = nil
local footer: TextLabel? = nil
local subLabel: TextLabel? = nil -- (B, 2026-12-19, phone UI) the line under the title (fitSub)
local modal: TextButton? = nil
local closeButton: TextButton? = nil -- (B, 2026-12-19, readiness UI-S13) the X: a gamepad's first selection
local isOpen = false
local SW, SH, GAP, PAD, HEAD, SUB, FOOT = 96, 128, 10, 22, 62, 38, 44
-- (B, 2026-12-19, phone UI) the line under PLAYTIME GIFTS; a compact screen wraps it onto two lines of SUB_PX px or more on
-- screen (fitSub), else SUB_SHORT (the same meaning) when the full line would need a third
local SUB_TEXT = "PLAY THE HEIST TO OPEN THEM: THE CLOCK STOPS WHEN YOU STAND STILL"
local SUB_SHORT = "PLAY TO OPEN THEM: STANDING STILL STOPS THE CLOCK"
local SUB_PX = 10.5
local PHONE_PX = 11 -- (B, 2026-12-19, phone icons) a phone: the window's smallest text on screen
local TAP_PX = 46 -- (B, 2026-12-19, phone icons) a phone: the X's tap area on screen
local closeTap: TextButton? = nil -- (B, 2026-12-19, phone icons) the X's clear tap area (fitPhone)
local footPx = 0 -- (B, 2026-12-19, phone icons) a phone: the footer's design size (two lines at most); 0 elsewhere
local footRoom = 0 -- (B, 2026-12-19, phone icons) the footer's width for that measure (design px)
local GAP_PHONE = 6 -- (B, 2026-12-19, phone icons 2) a phone: between the two rows of gifts (design px; GAP elsewhere)
local subBand = SUB - 2 -- (B, 2026-12-19, phone icons 2) the line under the title: its box's height (fitWindow: two lines on a phone)
local setOpen: (on: boolean) -> ()

local function buildWindow()
	local back = new("TextButton", { Name = "Back", BackgroundColor3 = BLACK, BackgroundTransparency = 0.55, Text = "", AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1), ZIndex = 1 }, wgui) :: TextButton
	back.Activated:Connect(function()
		setOpen(false)
	end)
	modal = back
	local h = new("Frame", { Name = "Window", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(900, 300), ZIndex = 2 }, wgui) :: Frame
	holder = h
	holderFit = new("UIScale", { Name = "Fit" }, h)
	local popper = new("Frame", { Name = "Pop", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 2 }, h) :: Frame
	holderPop = new("UIScale", { Name = "Pop" }, popper)
	local shadow = new("Frame", { Name = "Shadow", BackgroundColor3 = hex("110320"), Position = UDim2.fromOffset(0, 9),
		Size = UDim2.fromScale(1, 1), ZIndex = 2 }, popper)
	round(shadow, 22)
	local panel = new("TextButton", { Name = "Panel", BackgroundColor3 = WHITE, Text = "", AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1), ZIndex = 3 }, popper) :: TextButton -- (a button: a click on it does not close the window)
	round(panel, 22)
	outline(panel, 5)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(hex("3D1670"), hex("260A42")) }, panel)
	-- the gold head (a square strip under its lower corners)
	local headColor = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE56B")), ColorSequenceKeypoint.new(0.6, hex("FFB41F")),
		ColorSequenceKeypoint.new(1, hex("FFB41F")) })
	new("Frame", { Name = "HeadBase", BackgroundColor3 = hex("FFB41F"), Position = UDim2.fromOffset(0, HEAD - 24),
		Size = UDim2.new(1, 0, 0, 24), ZIndex = 4 }, panel)
	local head = new("Frame", { Name = "Head", BackgroundColor3 = WHITE, Size = UDim2.new(1, 0, 0, HEAD), ZIndex = 4 }, panel)
	round(head, 20)
	new("UIGradient", { Rotation = 90, Color = headColor }, head)
	new("Frame", { Name = "Line", BackgroundColor3 = BLACK, Position = UDim2.fromOffset(0, HEAD - 2), Size = UDim2.new(1, 0, 0, 4), ZIndex = 5 }, panel)
	new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = art("gift"), ScaleType = Enum.ScaleType.Fit,
		Position = UDim2.fromOffset(14, 5), Size = UDim2.fromOffset(52, 52), ZIndex = 6 }, head)
	label(head, "Title", 36, WHITE, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -160, 0, 44), ZIndex = 6, Text = "PLAYTIME GIFTS" })
	-- the X
	local x = new("TextButton", { Name = "Close", BackgroundColor3 = WHITE, Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -6, 0, 6), Size = UDim2.fromOffset(48, 48), ZIndex = 8 }, panel) :: TextButton
	round(x)
	outline(x, 4)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(hex("FF7A6A"), hex("E3292B")) }, x)
	label(x, "X", 28, WHITE, { Size = UDim2.fromScale(1, 1), Text = "X", ZIndex = 9 })
	closeButton = x -- (B, 2026-12-19, readiness UI-S13)
	-- (B, 2026-12-19, phone icons) a phone: a clear tap area over the X (fitPhone sizes and shows it; the drawn X stays)
	local xt = new("TextButton", { Name = "CloseTap", BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Selectable = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 10,
		Visible = false }, x) :: TextButton
	xt.Activated:Connect(function()
		setOpen(false)
	end)
	closeTap = xt
	x.Activated:Connect(function()
		setOpen(false)
	end)
	subLabel = label(panel, "Sub", 18, GOLD, { Position = UDim2.fromOffset(PAD, HEAD + 8), Size = UDim2.new(1, -2 * PAD, 0, 24), ZIndex = 5,
		Text = SUB_TEXT }) -- (B, 2026-12-19, phone UI) kept for fitSub
	local list = new("Frame", { Name = "Slots", BackgroundTransparency = 1, Position = UDim2.fromOffset(PAD, HEAD + SUB),
		Size = UDim2.new(1, -2 * PAD, 1, -(HEAD + SUB + FOOT)), ZIndex = 5 }, panel) :: Frame
	grid = new("UIGridLayout", { CellSize = UDim2.fromOffset(SW, SH), CellPadding = UDim2.fromOffset(GAP, GAP),
		HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, FillDirectionMaxCells = N }, list)
	for i, g in LADDER do
		local k = KIND[g.Kind] or KIND.Tokens
		local f = new("Frame", { Name = "Gift" .. i, LayoutOrder = i, BackgroundColor3 = SLOT, ZIndex = 5 }, list) :: Frame
		round(f, 14)
		local st = outline(f, 3)
		local top = label(f, "Top", 18, LAVENDER, { Position = UDim2.fromOffset(4, 6), Size = UDim2.new(1, -8, 0, 20), ZIndex = 6 })
		local a = new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, Image = art(k.Slot), ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 57), Size = UDim2.fromOffset(54, 54), ZIndex = 6 }, f) :: ImageLabel
		local v = label(f, "Value", 18, WHITE, { Position = UDim2.fromOffset(3, 88), Size = UDim2.new(1, -6, 0, 22), ZIndex = 6 })
		local bar = new("Frame", { Name = "Bar", BackgroundColor3 = PLATE, Position = UDim2.new(0, 10, 1, -15), Size = UDim2.new(1, -20, 0, 9),
			Visible = false, ZIndex = 6 }, f) :: Frame
		round(bar, 5)
		outline(bar, 2)
		local fill = new("Frame", { Name = "Fill", BackgroundColor3 = LIME, Size = UDim2.fromScale(0, 1), ZIndex = 7 }, bar) :: Frame
		round(fill, 5)
		local ck = new("Frame", { Name = "Check", BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -8, 0, 8),
			Size = UDim2.fromOffset(30, 30), Visible = false, ZIndex = 8 }, f) :: Frame
		round(ck)
		outline(ck, 3)
		new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, Image = art("check"), ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(22, 22), ZIndex = 9 }, ck)
		slots[i] = { Frame = f, Stroke = st, Top = top, Art = a, Value = v, Check = ck, Bar = bar, Fill = fill }
	end
	footer = label(panel, "Foot", 17, LAVENDER, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, PAD, 1, -12),
		Size = UDim2.new(1, -2 * PAD, 0, 22), ZIndex = 5 })
end

-- (B, 2026-12-19, phone UI) the line under the title for the window's width w (design px) drawn at scale: a compact screen
-- wraps it onto at most two lines inside the band between the head's line and the gifts (SUB - 2 design px: the window
-- keeps its size), at SUB_PX px on screen or more (half the band at most); the full line, else SUB_SHORT. Elsewhere one
-- scaled line, as built
local function fitSub(w: number, scale: number)
	local l = subLabel
	if not l then
		return
	end
	if not Device.compact() then
		l.Text = SUB_TEXT
		l.TextScaled, l.TextWrapped = true, false
		l.Position, l.Size = UDim2.fromOffset(PAD, HEAD + 8), UDim2.new(1, -2 * PAD, 0, 24)
		return
	end
	local band = subBand -- (B, 2026-12-19, phone icons 2: a phone's two lines at its text size; SUB - 2 elsewhere)
	-- (B, 2026-12-19, phone icons) a phone (touch here: this branch is a compact screen's): PHONE_PX px or more
	local ts = math.clamp(math.ceil((if Device.input() == "touch" then PHONE_PX else SUB_PX) / math.max(scale, 0.05)), 12, math.floor(band / 2))
	local room = (w - 2 * PAD) * 0.94 -- (a margin: small text can draw a little wider than it measures)
	local ok, tall = pcall(function()
		return TextService:GetTextSize(SUB_TEXT, ts, Enum.Font.FredokaOne, Vector2.new(room, 1000)).Y
	end)
	l.Text = if ok and tall <= 2 * ts + 1 then SUB_TEXT else SUB_SHORT
	l.TextScaled, l.TextWrapped, l.TextSize = false, true, ts
	l.Position, l.Size = UDim2.fromOffset(PAD, HEAD + 2), UDim2.new(1, -2 * PAD, 0, band)
end

-- (B, 2026-12-19, phone icons; user: the icons are still too big on phones) a phone (touch + compact screen) at the
-- window's scale: the X's clear tap area TAP_PX px or more on screen; each gift's value at PHONE_PX px or more, wrapped
-- onto two lines at the slot's foot (above the bar; the picture 48 design px, 5 higher); the footer at PHONE_PX px or more
-- on two lines at most (footerText drops "NEW GIFTS EVERY HEIST" past them). Elsewhere every size as built
local function fitPhone(w: number, scale: number)
	local phone = Device.input() == "touch" and Device.compact()
	local k = math.max(scale, 0.05)
	local ts = math.ceil(PHONE_PX / k)
	local function maxText(l: TextLabel, size: number)
		local c = l:FindFirstChildOfClass("UITextSizeConstraint")
		if c then
			c.MaxTextSize = size
		end
	end
	local xt = closeTap
	if xt then
		local t = math.max(48, math.ceil(TAP_PX / k))
		xt.Visible = phone
		xt.Size = if phone then UDim2.fromOffset(t, t) else UDim2.fromScale(1, 1)
	end
	for _, s in slots do
		if phone then
			local vh = 2 * ts
			s.Art.Size, s.Art.Position = UDim2.fromOffset(48, 48), UDim2.new(0.5, 0, 0, math.min(52, 88 - vh)) -- (B, 2026-12-19, phone icons 2: over the value's lines)
			s.Value.TextScaled, s.Value.TextWrapped, s.Value.TextSize = false, true, ts
			s.Value.Position, s.Value.Size = UDim2.fromOffset(3, 112 - vh), UDim2.new(1, -6, 0, vh)
			maxText(s.Value, math.max(18, ts))
		else
			s.Art.Size, s.Art.Position = UDim2.fromOffset(54, 54), UDim2.new(0.5, 0, 0, 57)
			s.Value.TextScaled, s.Value.TextWrapped, s.Value.TextSize = true, false, 18
			s.Value.Position, s.Value.Size = UDim2.fromOffset(3, 88), UDim2.new(1, -6, 0, 22)
			maxText(s.Value, 18)
		end
	end
	local f = footer
	if f then
		if phone then
			footPx, footRoom = ts, (w - 2 * PAD) * 0.94
			f.TextScaled, f.TextWrapped, f.TextSize = false, true, ts
			f.Position, f.Size = UDim2.new(0, PAD, 1, -5), UDim2.new(1, -2 * PAD, 0, 2 * ts + 2)
			maxText(f, math.max(17, ts))
		else
			footPx = 0
			f.TextScaled, f.TextWrapped, f.TextSize = true, false, 17
			f.Position, f.Size = UDim2.new(0, PAD, 1, -12), UDim2.new(1, -2 * PAD, 0, 22)
			maxText(f, 17)
		end
	end
end

-- (B, 2026-12-19, phone icons 2) a phone's room at the window's scale: the texts' design size for PHONE_PX px on screen (12
-- at least), the room under the head's line (2, two lines, then 3 px on screen clear of the gifts' 3-px outline), the
-- footer's (the gifts' outline and 2 px on screen, two lines, 5 under them) and the window's height
local function phoneRoom(scale: number, rows: number): (number, number, number, number)
	local k = math.max(scale, 0.05)
	local ts = math.max(12, math.ceil(PHONE_PX / k))
	local sub = 2 + 2 * ts + math.ceil(3 / k) + 3
	local foot = 3 + math.ceil(2 / k) + 2 * ts + 2 + 5
	return ts, sub, foot, HEAD + sub + rows * SH + (rows - 1) * GAP_PHONE + foot
end

-- 8 gifts a row; a phone: 4 a row
local function fitWindow()
	local h, g, sc = holder, grid, holderFit
	if not h or not g or not sc then
		return
	end
	local cols = if Device.compact() then 4 else N
	local rows = math.ceil(N / cols)
	local w = 2 * PAD + cols * SW + (cols - 1) * GAP
	local ht = HEAD + SUB + rows * SH + (rows - 1) * GAP + FOOT
	g.FillDirectionMaxCells = cols
	h.Size = UDim2.fromOffset(w, ht)
	sc.Scale = Device.windowScale(w + 40, ht + 40)
	-- (B, 2026-12-19, phone UI) the X (its top 18 design px above the panel) stays 4 px under Roblox's top bar on every device:
	-- the window smaller where it must be, moved down from the middle only as far as it must (a 780 x 360 phone drew the X at
	-- y 2-40, under the bar's buttons; a PC's window sits far below the bar and keeps its place and size)
	local inset = math.max(GuiService:GetGuiInset().Y, Device.topbar().Height) -- (B, 2026-12-19, phone UI)
	local vy = Device.viewport().Y -- (B, 2026-12-19, phone UI) (this gui ignores the inset: its 0 is the screen's top)
	sc.Scale = math.max(0.2, math.min(sc.Scale, (vy - inset - 12) / (ht + 18))) -- (B, 2026-12-19, phone UI)
	-- (B, 2026-12-19, phone icons 2) a phone: from that scale down in 0.005 steps to the first whose room (phoneRoom) keeps the
	-- window whole, its shadow (9 design px under it) 8 px or more over the screen's bottom (1 px more: its place is rounded
	-- up) and inside Device.windowScale; elsewhere the room as built
	local subY, footY, gapY = SUB, FOOT, GAP -- (B, 2026-12-19, phone icons 2)
	subBand = SUB - 2 -- (B, 2026-12-19, phone icons 2)
	if Device.input() == "touch" and Device.compact() then -- (B, 2026-12-19, phone icons 2)
		local s = sc.Scale
		local ts, sb, ft, hh = phoneRoom(s, rows)
		while s > 0.2 and (inset + 5 + (27 + hh) * s > vy - 8 or s > Device.windowScale(w + 40, hh + 40)) do
			s = math.max(0.2, s - 0.005)
			ts, sb, ft, hh = phoneRoom(s, rows)
		end
		sc.Scale = s
		ht, subY, footY, gapY = hh, sb, ft, GAP_PHONE
		subBand = 2 * ts
		h.Size = UDim2.fromOffset(w, ht)
	end
	local list = g.Parent -- (B, 2026-12-19, phone icons 2) the gifts' frame: under the line's room, over the footer's
	if list and list:IsA("GuiObject") then
		list.Position = UDim2.fromOffset(PAD, HEAD + subY)
		list.Size = UDim2.new(1, -2 * PAD, 1, -(HEAD + subY + footY))
	end
	g.CellPadding = UDim2.fromOffset(GAP, gapY) -- (B, 2026-12-19, phone icons 2)
	local cy = inset + 4 + (18 + ht / 2) * sc.Scale -- (B, 2026-12-19, phone UI) the centre that puts the X's top there
	h.Position = if cy > vy / 2 then UDim2.new(0.5, 0, 0, math.ceil(cy)) else UDim2.fromScale(0.5, 0.5) -- (B, 2026-12-19, phone UI)
	fitSub(w, sc.Scale) -- (B, 2026-12-19, phone UI) the line under the title at this size
	fitPhone(w, sc.Scale) -- (B, 2026-12-19, phone icons) the X's tap area, the values and the footer at this size
end

local function footerText(): string
	local parts = {}
	local grab, bag, x2 = attrNum("PGiftGrab"), attrNum("PGiftBag"), attrNum("PGiftX2Left")
	if grab then
		table.insert(parts, "GRAB +" .. pct(grab))
	end
	if bag then
		table.insert(parts, (if RACK_V2 then "CAPACITY +" else "BAG +") .. pct(bag))
	end
	if x2 then
		table.insert(parts, "2X TOKENS " .. clock(x2))
	end
	local s = "NEW GIFTS EVERY HEIST"
	if #parts > 0 then
		s ..= "   \u{00B7}   NOW: " .. table.concat(parts, "   ")
		-- (B, 2026-12-19, phone icons) a phone: two lines at most at the footer's size (fitPhone); past them, the boosts alone
		if footPx > 0 then
			local ok, tall = pcall(function()
				return TextService:GetTextSize(s, footPx, Enum.Font.FredokaOne, Vector2.new(footRoom, 1000)).Y
			end)
			if ok and tall > 2 * footPx + 1 then
				s = "NOW: " .. table.concat(parts, "   ")
			end
		end
	end
	return s
end

local lastPlay, lastPlayAt = -1, 0
-- the clock now: the server's whole seconds, glided between its ticks while it runs (never past the next whole second)
local function playNow(now: number): number
	local p = attrNum("PGiftPlay") or 0
	if p ~= lastPlay then
		lastPlay = p
		lastPlayAt = now
	end
	local since = now - lastPlayAt
	return p + (if since < 1.5 then math.min(0.95, since) else 0)
end

local function refreshWindow(now: number)
	if not isOpen or #slots == 0 then
		return
	end
	local no = attrNum("PGiftNo") or 1
	local at, from, val = attrNum("PGiftAt"), attrNum("PGiftFrom") or 0, attrNum("PGiftVal")
	local play = playNow(now)
	for i, s in slots do
		local g = LADDER[i]
		local opened, current = i < no, i == no
		s.Frame.BackgroundColor3 = if opened then SLOT_DONE elseif g.Kind == "Big" then SLOT_BIG else SLOT
		s.Stroke.Color = if current then GOLD elseif g.Kind == "Big" and not opened then BIG_EDGE else BLACK
		s.Stroke.Thickness = if current then 4 else 3
		s.Art.ImageColor3 = if opened then GREY_ART else WHITE
		s.Art.ImageTransparency = if opened then 0.35 else 0
		s.Check.Visible = opened
		s.Bar.Visible = current and at ~= nil
		if current and at then
			local left = at - play
			s.Top.Text = if left <= 0 then "OPEN!" else clock(left)
			s.Top.TextColor3 = LIME
			s.Fill.Size = UDim2.fromScale(math.clamp((play - from) / math.max(1, at - from), 0, 1), 1)
		else
			s.Top.Text = string.format("%d MIN", minuteOf(i))
			s.Top.TextColor3 = if opened then GREY_ART else LAVENDER
		end
		s.Value.Text = slotValue(i, g, if current then val else nil)
		s.Value.TextColor3 = if opened then GREY_ART else WHITE
	end
	if footer then
		footer.Text = footerText()
	end
end

setOpen = function(on: boolean)
	if on == isOpen then
		return
	end
	if on and #slots == 0 then
		buildWindow()
	end
	isOpen = on
	wgui.Enabled = on
	-- (B, 2026-12-19, finish) every open / close counts a turn in the window's ShowTurn (as FolkStudUI.show does): a close
	-- during a cutscene (sceneOn shuts the window while EventCutscenes holds it off) is not undone at the cutscene's end
	wgui:SetAttribute("ShowTurn", (tonumber(wgui:GetAttribute("ShowTurn")) or 0) + 1)
	if modal then
		modal.Modal = on -- (the mouse stays free while it is open)
	end
	if on then
		fitWindow()
		refreshWindow(os.clock())
		Feedback.play("Open")
		local p = holderPop
		if p and not reduced() then
			p.Scale = 0.86
			TweenService:Create(p, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	else
		Feedback.play("Close")
	end
	-- (B, 2026-12-19, readiness UI-S13) a gamepad starts on the X (A closes the window; there is no Robux button in it); the
	-- selection goes with the window while it is still inside it
	if on and Device.input() == "gamepad" and closeButton then
		GuiService.SelectedObject = closeButton
	elseif not on then
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(wgui) then
			GuiService.SelectedObject = nil
		end
	end
end

------------------------------------------------------------------------------------------------------------------------
-- the clock and the openings

local dueSince: number? = nil
local lastAsk = -math.huge
local hotBeat = -1
local queue: { { number } } = {} -- gifts opened during a scene: shown after it

-- an event's warning on screen: gifts wait until it is gone and AFTER_WARN s more
local AFTER_WARN = 1.5
local warnUntil = 0
local function eventWarning(now: number): boolean
	local es = ReplicatedStorage:FindFirstChild("EventState")
	if es and es:GetAttribute("Phase") == "Warning" then
		warnUntil = now + AFTER_WARN
	end
	return now < warnUntil
end

local function celebrate(i: number, tokens: number, gems: number)
	if i == 0 then -- the win opened the rest (gems = the gems given)
		if gems > 0 then
			Feedback.play("Milestone")
			Feedback.notice(string.format("+%d GEMS: PLAYTIME GIFTS", gems), "gems")
		end
		refreshWindow(os.clock())
		return
	end
	local g = LADDER[i]
	if not g then
		return
	end
	if tokens > 0 then
		got[i] = tokens
	end
	local text, kind, cue = toastFor(i, tokens, gems)
	Feedback.play(cue)
	-- (B, 2026-12-19, phone UI) a phone: a gift's tokens pop on the icon's badge (and HUD's float by the counter), not in a
	-- centre notice; the big gift's notice keeps its gems only
	local badgeTokens = Device.compact() and tokens > 0 and (g.Kind == "Tokens" or g.Kind == "Big") -- (B, 2026-12-19, phone UI)
	if not badgeTokens then
		Feedback.notice(text, kind)
	elseif g.Kind == "Big" then
		Feedback.notice(string.format("BIG GIFT! +%d GEMS", gems), kind) -- (B, 2026-12-19, phone UI)
	end
	if badgeTokens then
		popBadge(tokens) -- (B, 2026-12-19, phone UI)
	end
	if root.Visible then
		burst()
	end
	refreshWindow(os.clock())
end

remote.OnClientEvent:Connect(function(what: any, i: any, tokens: any, gems: any)
	if what == "Finished" then -- (i = how many, tokens = the gems given)
		table.insert(queue, { 0, if typeof(i) == "number" then i else 0, if typeof(tokens) == "number" then tokens else 0 })
		return
	end
	if what ~= "Opened" or typeof(i) ~= "number" then
		return
	end
	table.insert(queue, { i, if typeof(tokens) == "number" then tokens else 0, if typeof(gems) == "number" then gems else 0 })
end)

hit.Activated:Connect(function()
	if mode == "due" then
		lastAsk = os.clock()
		remote:FireServer("Open")
		Feedback.play("Click")
	else
		setOpen(not isOpen)
	end
end)

-- (B, 2026-12-19, readiness UI-S4) the badge's width in design px (its text measured once per text and size)
local widthOf: { [string]: number } = {}
local function badgeWidth(): number
	local key = badgeText.Text .. "|" .. badgeText.TextSize
	local w = widthOf[key]
	if not w then
		local ok, v = pcall(function()
			return TextService:GetTextSize(badgeText.Text, badgeText.TextSize, Enum.Font.FredokaOne, Vector2.new(2000, 200)).X
		end)
		w = if ok then v else badgeText.TextSize * 3
		widthOf[key] = w
	end
	return 3 + 30 + 2 + w + 9 -- (the padding, the picture, the gap, the text, the padding)
end

-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the new phone HUD (Shared/PhoneHud): the icon sits in the top bar's row,
-- 6 px right of Roblox's own buttons, clear of LOOTED, the RAID chip and the quest strip. False where that row has no room
-- for it before the strip (more Roblox buttons than usual): then it goes where it was
local BADGE_AT = badge.Position
local function layoutTopBar(): boolean
	local bar = Device.topbar()
	if bar.Height < 30 then
		return false
	end
	local d = math.clamp(bar.Height - 14, 40, 44)
	local x = bar.Min.X + 6
	local devGui = pg:FindFirstChild("WH_DevButton") -- the testers' DEV button stands in the same row: right of it
	local dev = if devGui and devGui:IsA("ScreenGui") and devGui.Enabled then devGui:FindFirstChild("Dev") else nil
	if dev and dev:IsA("GuiObject") and dev.Visible then
		local dp, ds = rect(dev)
		x = math.max(x, dp.X + ds.X + 6)
	end
	local stripX = gui.AbsoluteSize.X / 2 - 90
	for _, panelName in { "WH_Quests", "WH_Tutorial" } do
		local pGui = pg:FindFirstChild(panelName)
		local pRoot = if pGui and pGui:IsA("ScreenGui") and pGui.Enabled then pGui:FindFirstChild("Root") else nil
		if pRoot and pRoot:IsA("GuiObject") and pRoot.Visible and pRoot.AbsoluteSize.X > 0 then
			stripX = math.min(stripX, (rect(pRoot)).X)
		end
	end
	if x + d > stripX - 6 then
		return false
	end
	fit.Scale = d / D
	badgeText.TextSize = math.max(24, math.ceil(12.4 / fit.Scale))
	-- the badge over the icon's right shoulder; with the strip close by, centred over the icon
	local over = badge.Visible and x + (0.46 * D + badgeWidth() + 3) * fit.Scale > stripX - 6
	badge.AnchorPoint = Vector2.new(if over then 0.5 else 0, 0.5)
	badge.Position = if over then UDim2.fromScale(0.5, 0.02) else BADGE_AT
	root.Position = UDim2.fromOffset(math.floor(x), math.floor(bar.Max.Y - 2 - d / 2))
	return true
end

local heistSince: number? = nil -- (B, 2026-12-19, phone UI) when inHeist() last turned true (layout runs every 0.1 s)
-- right of the LOOTED plate, as tall as it; false when the icon must not show
local function layout(): boolean
	-- (B, 2026-12-19, phone UI) a phone: nothing automatic in a heist's first 3 s; the icon comes 3 s after the heist starts
	if not inHeist() or sceneOn() then -- (B, 2026-12-19, phone UI, review) the intro's scene / the trip's camera: not started yet
		heistSince = nil
	elseif heistSince == nil then
		heistSince = os.clock()
	end
	if not inHeist() or sceneOn() or player:GetAttribute("PGiftNo") == nil then
		return false
	end
	if Device.compact() and os.clock() - (heistSince or 0) < 3 then -- (B, 2026-12-19, phone UI)
		return false
	end
	local hud = pg:FindFirstChild("HeistHud")
	local plate = hud and hud:FindFirstChild("Mountain")
	if not plate or not seen(plate) then
		return false
	end
	if Device.input() == "touch" and Device.compact()
		and (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).On then -- (A, 2026-12-22)
		if layoutTopBar() then
			return true
		end
		badge.AnchorPoint, badge.Position = Vector2.new(0, 0.5), BADGE_AT
	end
	local pos, size = rect(plate :: GuiObject)
	local d = math.max(size.Y, MIN_TAP)
	fit.Scale = d / D
	-- (B, 2026-12-19, readiness UI-S5) the badge's value reads about 12.4 px on screen or more (24 design px drew 11 px on a
	-- phone, where the icon is drawn at about 0.46); its box grows with it (AutomaticSize)
	local bts = math.max(24, math.ceil(12.4 / fit.Scale))
	if badgeText.TextSize ~= bts then
		badgeText.TextSize = bts
	end
	local gap = 12 * Device.hudScale()
	local x = pos.X + size.X + gap
	-- (B, 2026-12-19, phone UI) a phone: right of what LOOTED draws, not only of its 220-px region (on a phone its texts start
	-- at x 150 and run past the plate: "100%" at 50 design px ends at 254), measured in this gui's space like the plate
	if Device.compact() or Device.input() == "touch" then
		for _, o in (plate :: Instance):GetDescendants() do
			if o:IsA("GuiObject") and o.AbsoluteSize.X > 1 and seen(o) then
				local op, oz = rect(o)
				x = math.max(x, op.X + oz.X + gap)
			end
		end
	end
	local raid = (hud :: Instance):FindFirstChild("RaidBonus")
	if raid and seen(raid) then
		local rp, rs = rect(raid :: GuiObject)
		if rp.X >= pos.X + size.X - 2 and rp.Y < pos.Y + size.Y - 2 then -- (beside the plate: a phone)
			x = math.max(x, rp.X + rs.X + gap)
		end
	end
	local y = pos.Y + size.Y / 2
	-- (B, 2026-12-19, readiness UI-S4) the quest strip (WH_Quests, DisplayOrder 6 over this gui's 5) hid the icon on a phone
	-- (right of the RAID BONUS chip, or its badge under the folded tab): where the icon and its badge would run under the
	-- shown strip they go 6 px below it, right of the left rail and of what sits beside it (ClassBadge, TalentBadge), of
	-- LOOTED and of the chip, kept on the screen
	-- (B, 2026-12-19, finish) the tutorial panel (WH_Tutorial) counts like the strip. Under them the icon keeps off the zone
	-- title's spot (HeistHud.Top.ZoneTitle, where the top-centre stack of notices goes): left of it, or under it when the
	-- left has no room. A sliver of overlap with what sits beside the rail moves it those few px, not a whole column.
	local k = d / D
	local up = if badge.Visible then (34 / 2 + 3 - 0.02 * D) * k else 0 -- (the badge reaches above the icon)
	local w = (if badge.Visible then math.max(D, 0.46 * D + badgeWidth() + 3) else D) * k
	local function hits(o: GuiObject, x0: number, y0: number): boolean
		local op, oz = rect(o)
		return x0 < op.X + oz.X and x0 + w > op.X and y0 - d / 2 - up < op.Y + oz.Y and y0 + d / 2 > op.Y
	end
	local panels: { GuiObject } = {}
	for _, panelName in { "WH_Quests", "WH_Tutorial" } do
		local pGui = pg:FindFirstChild(panelName)
		local pRoot = if pGui and pGui:IsA("ScreenGui") and pGui.Enabled then pGui:FindFirstChild("Root") else nil
		local pStage = pRoot and pRoot:FindFirstChild("Stage")
		if pRoot and pRoot:IsA("GuiObject") and pRoot.Visible and pRoot.AbsoluteSize.Y > 0
			and not (pStage and pStage:IsA("GuiObject") and not pStage.Visible) then
			table.insert(panels, pRoot)
		end
	end
	local floorY: number? = nil -- the icon's centre 6 px under the lowest panel it went under
	for _ = 1, 2 do -- (under one panel, then under the other one if they stack)
		local moved = false
		for _, p in panels do
			if hits(p, x, y) then
				local qp, qz = rect(p)
				y = qp.Y + qz.Y + 6 + up + d / 2
				floorY = y
				moved = true
			end
		end
		if not moved then
			break
		end
	end
	if floorY then
		local rail, cb, tb = pg:FindFirstChild("UpgradeRail"), pg:FindFirstChild("WH_ClassBadge"), pg:FindFirstChild("WH_TalentBadge")
		local around: { Instance? } = { rail and rail:FindFirstChild("Root"), cb and cb:FindFirstChild("Root"),
			tb and tb:FindFirstChild("Root"), plate, raid }
		local function aroundHit(x0: number, y0: number): GuiObject?
			for _, o in around do
				if o and seen(o) and hits(o :: GuiObject, x0, y0) then
					return o :: GuiObject
				end
			end
			return nil
		end
		local function push(limit: number)
			for _ = 1, 6 do -- (a push can meet the next one)
				local o = aroundHit(x, y)
				if not o then
					break
				end
				local op, oz = rect(o)
				local upBy, downBy = y + d / 2 - op.Y, op.Y + oz.Y - (y - d / 2 - up) -- how far up / down clears it
				if upBy <= 4 and y - upBy >= limit - 4 then
					y -= upBy -- a sliver: up (still 2 px under the panel)
				elseif downBy <= 4 then
					y += downBy
				else
					x = op.X + oz.X + gap
				end
			end
		end
		push(floorY :: number)
		local zl, zt, zr, zb = math.huge, math.huge, -math.huge, -math.huge
		local top = (hud :: Instance):FindFirstChild("Top")
		if top and top:IsA("GuiObject") and top.Visible then
			for _, zName in { "ZonePlate", "ZoneTitle" } do
				local z = top:FindFirstChild(zName)
				if z and z:IsA("GuiObject") and z.Visible and z.AbsoluteSize.X > 0 and z.AbsoluteSize.Y > 0 then
					local zp, zz = rect(z)
					zl, zt = math.min(zl, zp.X), math.min(zt, zp.Y)
					zr, zb = math.max(zr, zp.X + zz.X), math.max(zb, zp.Y + zz.Y)
				end
			end
		end
		if zr > zl and x < zr + gap and x + w > zl - gap and y - d / 2 - up < zb and y + d / 2 > zt then
			local lx = zl - gap - w
			if lx >= 8 and not aroundHit(lx, y) then
				x = lx
			else
				y = zb + 6 + up + d / 2
				push(y)
			end
		end
		local gs = gui.AbsoluteSize
		x = math.max(0, math.min(x, gs.X - w - 8))
		y = math.min(y, gs.Y - d / 2 - 8)
	end
	root.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
	return true
end

local function update(now: number)
	local shown = layout()
	root.Visible = shown
	if not shown and isOpen then
		setOpen(false)
	end
	local warning = eventWarning(now)
	if #queue > 0 and not sceneOn() and not warning then
		local q = table.remove(queue, 1) :: { number }
		celebrate(q[1], q[2], q[3])
	end
	if not shown then
		dueSince = nil
		return
	end
	local no = attrNum("PGiftNo") or 1
	if no > N then
		look("done")
		if now < badgeHold then -- (B, 2026-12-19, phone UI) the last gift's tokens stay on the badge for their hold, then it goes
			badge.Visible = true
		elseif badgeHold > 0 then
			badgeHold = 0
			badge.Visible = false
		end
		dueSince = nil
		refreshWindow(now)
		return
	end
	local at = attrNum("PGiftAt")
	if not at then
		return
	end
	local from = attrNum("PGiftFrom") or 0
	local val = attrNum("PGiftVal") or -1
	if (no ~= shownNo or val ~= shownVal) and now >= badgeHold then -- (B, 2026-12-19, phone UI) not while it keeps a gift's tokens
		shownNo, shownVal = no, val
		paintBadge(no, if val >= 0 then val else nil)
	end
	local play = playNow(now)
	local left = at - play
	if left <= 0 then
		look("due")
		timer.Text = "OPEN"
		setRing(1)
		dueSince = dueSince or now
		if now - (dueSince :: number) >= AUTO_OPEN and now - lastAsk > 2 and not warning then
			lastAsk = now
			remote:FireServer("Open")
		end
	else
		dueSince = nil
		look(if left <= HOT then "hot" else "count")
		timer.Text = clock(left)
		setRing((play - from) / math.max(1, at - from))
		if mode == "hot" then
			local beat = math.ceil(left)
			if beat ~= hotBeat then
				hotBeat = beat
				if not reduced() then
					pop.Scale = 1.12
					TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
				end
			end
		end
	end
	refreshWindow(now)
end

local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	if root.Visible and not reduced() then
		local now = os.clock()
		if mode == "due" then
			rays.Rotation = (rays.Rotation + dt * 45) % 360
			local t = now * 7
			box.Position = UDim2.fromScale(0.5, 0.37 - 0.07 * math.abs(math.sin(t)))
			box.Rotation = math.sin(t * 2) * 7
		elseif mode == "hot" then
			glow.BackgroundTransparency = 0.62 + 0.22 * math.sin(now * 7)
		end
	end
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local ok, err = pcall(update, os.clock())
	if not ok then
		warn("[GiftClient] " .. tostring(err))
	end
end)

Device.Changed:Connect(function()
	if isOpen then
		fitWindow()
	end
end)
