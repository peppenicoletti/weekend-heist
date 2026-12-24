--!strict
-- NudgeCard (Agent A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; user: "applica tutto, fallo in modo non
-- estremamente disturbante, devono essere introdotte in modo scorrevole col gameplay, tramite pop up ben fatti", then
-- "assicurati che abbiamo belle animazioni smooth"; mockups approved 2026-12-12; vault note "Weekend Heist - Social
-- Prompts"). The small card that slides in at the screen's right edge before a Roblox prompt (favorite, notify me,
-- invite): a picture badge, a title, one gold line, one action button and a red X; a lime bar drains while it waits
-- (paused under the mouse). Nothing opens unless the player presses the button (or F / the gamepad's View button).
--   NudgeCard.ask(o): yields until the card is gone and says why: "Action" (the button, F or View), "Close" (the X),
--   "Timeout" (the bar ran out) or "Abort" (o.Abort() turned true, a newer card, or NudgeCard.dismiss()).
--   o = { Icon (UiIcons name), Badge ("gold" | "blue" | "pink" | "lime"), Title, Sub, Button, Width? (button, design px),
--         Where ("heist" | "lobby"), Seconds?, Abort? () -> boolean }
-- Look: the game's kit (FredokaOne caps, black outlines, lime action, red close) on the purple of the game's panels;
-- design pixels at 1080p times Device.hudScale(). Motion: slide-in with a soft overshoot, the badge picture pops then
-- bobs, the button breathes, slide-out; ReduceEffects (Feedback.reduced) keeps only the fades. ScreenGui WH_Nudge.
-- (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts; user: "la comeback tomorrow e bring your crew secondo me
-- dovrebbero apparire anche quando premi esc in modo che si veda in una buona maniera nello sfondo"; mockups approved
-- 2026-12-14) o.Emoji: one emoji as the badge's picture instead of a UiIcons picture (the RATE card's thumbs up).
-- NudgeCard.sides(o): two tall cards at the screen's left and right edges, beside Roblox's Esc menu (see the block at the
-- end). ScreenGui WH_NudgeSides.
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys; the lobby's gem goal card, StarterPlayerScripts/LobbyGoalClient)
-- o.Progress = { Have, Need, Was?, Text? }: a bar in place of the gold line, blue up to Was, light blue from Was to Have
-- (it grows in), Text on it. o.Aside: a short line right of the button (gold; o.AsideLime / AsideWhite). o.ButtonColor: the
-- button's colour, a badge colour name (lime by default).
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; Shared/PromptGate) a card up holds every other automatic pop-up
-- (PromptGate.setCard), and a card with a button frees a locked mouse while it is up (the user: "quando si apre un pop up
-- come quello dei favorite si sblocca in automatico il mouse"), as the REVIVE card does: a hidden Modal button; the mouse
-- locks again when the card goes. The Esc menu's side cards do the same while they take clicks (h.live).
-- (B, 2026-12-19, phone UI; user: the game is unplayable on phones, the screen too full) on a compact screen the heist's
-- card is drawn at 75% of the HUD's scale in the top-right card slot (slotPlace: the pass card's spot, which hides while a
-- card is up), clear of the quest strip and the touch buttons; its touch taps stay 44 px. The lobby's card as before.
-- (B, 2026-12-19, phone UI; user: the game is unplayable on phones; a HAVING FUN? card stood beside the open PLAYTIME GIFTS
-- window's X, two pop-ups at once) never a card over a window, on every device (Shared/PromptGate's rule: one automatic
-- card or window at a time): NudgeCard.ask shows nothing ("Abort") while PromptGate.windowOpen() is true (the gate's
-- list, the kit's windows, a window registered with the GateWindow attribute), and a card up leaves at once in a quick
-- fade ("Abort") when one opens. Its caller's own rules decide whether it comes back (only once the window has closed
-- and the gate is free again).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService") -- (B, 2026-12-19, phone UI) the top bar (slotPlace)

local Shared = script.Parent
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Gate = require(Shared:WaitForChild("PromptGate")) :: any

local NudgeCard = {}

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local PALS: { [string]: { Color3 } } = { -- top, bottom, lip
	gold = { hex("FFF07A"), hex("FFB41F"), hex("8A5A00") },
	blue = { hex("6FD0FF"), hex("2193EA"), hex("0D4C8A") },
	pink = { hex("FF9AD0"), hex("E2398F"), hex("7A1048") },
	lime = { hex("A6F25A"), hex("58C21F"), hex("2B7410") },
}
local W, H = 530, 166 -- the card, design px at 1080p
local PAD = 30 -- room inside the canvas for the X and the shadow
local LINE = 5.5 -- outline
local ACTION = "WH_NudgeCard"
local SLIDE = 70

local icons = ReplicatedStorage:FindFirstChild("UiIcons")
local function icon(name: string): string
	local v = icons and icons:GetAttribute(name)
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

local function corner(o: Instance, r: number)
	new("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end

local function outline(o: Instance, t: number?)
	new("UIStroke", { Thickness = t or LINE, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end

local function gradient(o: GuiObject, top: Color3, bottom: Color3)
	o.BackgroundColor3 = WHITE
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(top, bottom) }, o)
end

local function text(parent: Instance, name: string, str: string, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = color,
		TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
	}, parent)
	new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.floor(size * 0.6) }, l)
	new("UIStroke", { Thickness = math.clamp(size * 0.11, 1.5, 3.5), Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end

-- (A, 2026-12-14) a picture made of one emoji (Roblox draws emoji in colour), centred in its parent
local function emojiPic(parent: Instance, str: string, size: number): TextLabel
	return new("TextLabel", {
		Name = "Icon", BackgroundTransparency = 1, Text = str, TextScaled = true, TextColor3 = WHITE,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(size, size),
	}, parent)
end

local function tween(o: Instance, t: number, style: Enum.EasingStyle, dir: Enum.EasingDirection, props: { [string]: any }, rep: number?, rev: boolean?): Tween
	local tw = TweenService:Create(o, TweenInfo.new(t, style, dir, rep or 0, rev or false), props)
	tw:Play()
	return tw
end

local gui: ScreenGui? = nil
local function screen(): ScreenGui
	local g = gui
	if g and g.Parent then
		return g
	end
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local made = new("ScreenGui", {
		Name = "WH_Nudge", ResetOnSpawn = false, DisplayOrder = 9, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, pg) :: ScreenGui
	gui = made
	return made
end

-- where the card sits: anchor and position for the canvas (whose UIScale is s)
local function place(where: string, s: number): (Vector2, UDim2)
	-- a touch tablet too: the desktop spots hold Roblox's jump button and the touch pad buttons (review 2026-12-12)
	local phone = Device.kind() == "phone" or Device.input() == "touch"
	local inset = PAD * s
	if where == "lobby" then
		if phone then
			return Vector2.new(1, 0.5), UDim2.new(1, -28 + inset, 0.52, 0) -- (A, 2026-12-17, readiness S3; approved mockup: was -16 / 0.62, over PLAY, 2 px off screen)
		end
		return Vector2.new(1, 1), UDim2.new(1, -30 + inset, 1, -48 + inset)
	end
	if phone then
		return Vector2.new(1, 0.5), UDim2.new(1, -28 + inset, 0.45, 0) -- (A, 2026-12-17, readiness S3: was -16, the X 2 px off screen)
	end
	return Vector2.new(1, 0.5), UDim2.new(1, -24 + inset, 0.6, 0)
end

-- (B, 2026-12-19, phone UI; the phone screen budget: the top band holds the LOOTED plate left, the quest strip in the
-- centre and one card slot top-right; nothing in the screen's centre) the heist card's spot on a compact screen for the
-- card's scale k: its body's top SLOT_TOP px from the screen's top and its right edge SLOT_EDGE px in from the safe area's
-- right edge (the pass card's spot), far above the touch buttons (RELOAD's top is about 200 px down on a phone). Beside
-- the quest strip (PlayerGui.WH_Quests.Root, top centre) with SLOT_GAP px between: where that room is short (a 16:9 phone)
-- the card comes SLOT_EDGE_TIGHT px from the edge and shrinks to fit, down to SLOT_MIN; under that it goes under the
-- strip. Under Roblox's top bar when that has buttons at its right (GuiService.TopbarInset: its free part). Every
-- AbsolutePosition counts from below the top bar's inset (a screen y is AbsolutePosition.Y + GetGuiInset().Y): the rects
-- are compared there. Returns k and the canvas's position for AnchorPoint (1, 0).
local SLOT_TOP, SLOT_EDGE, SLOT_EDGE_TIGHT, SLOT_GAP, SLOT_MIN = 40, 28, 14, 8, 0.34
local function slotPlace(k: number): (number, UDim2)
	local g = screen()
	local inset = GuiService:GetGuiInset().Y
	local cam = workspace.CurrentCamera
	local vw = if cam then cam.ViewportSize.X else 1280
	local right = if g.AbsoluteSize.X > 0 then g.AbsolutePosition.X + g.AbsoluteSize.X else vw
	local edge = SLOT_EDGE
	local top = SLOT_TOP - inset
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local quests = pg and pg:FindFirstChild("WH_Quests")
	local strip = quests and quests:FindFirstChild("Root")
	if quests and quests:IsA("ScreenGui") and quests.Enabled and strip and strip:IsA("GuiObject") and strip.Visible
		and strip.AbsoluteSize.X > 0 then
		local stripRight = strip.AbsolutePosition.X + strip.AbsoluteSize.X + SLOT_GAP
		local stripBottom = strip.AbsolutePosition.Y + strip.AbsoluteSize.Y
		if top < stripBottom and right - edge - W * k < stripRight then
			local fitK = (right - SLOT_EDGE_TIGHT - stripRight) / W
			if fitK >= SLOT_MIN then
				edge, k = SLOT_EDGE_TIGHT, math.min(k, fitK)
			else
				top = stripBottom + SLOT_GAP
			end
		end
	end
	local bar = GuiService.TopbarInset
	if bar.Max.X > 0 and bar.Max.X < vw - 48 and right - edge + 15 * k > bar.Max.X then
		top = math.max(top, bar.Max.Y - inset + SLOT_GAP)
	end
	return k, UDim2.new(1, -edge + PAD * k, 0, math.floor(top - g.AbsolutePosition.Y - PAD * k + 0.5))
end

local current: { finish: (string) -> () }? = nil

function NudgeCard.dismiss()
	local c = current
	if c then
		c.finish("Abort")
	end
end

function NudgeCard.ask(o: { [string]: any }): string
	NudgeCard.dismiss()
	if Gate.windowOpen() then -- (B, 2026-12-19, phone UI) never over a window: nothing shows
		return "Abort"
	end
	local reduced = Feedback.reduced() == true
	local s = Device.hudScale()
	-- (B, 2026-12-19, phone UI) a compact screen's heist card: 75% of the HUD's scale (about 230 x 72 px on a 360-400 px
	-- high phone) in the top-right card slot (slotPlace); the lobby's card and every other screen's as before
	local slotAt: UDim2? = nil
	if (o.Where or "heist") ~= "lobby" and Device.compact() then
		s, slotAt = slotPlace(s * 0.75)
	end
	local pal = PALS[o.Badge or "gold"] or PALS.gold
	local bw = o.Width or 212
	local seconds = o.Seconds or 12

	local canvas = new("CanvasGroup", {
		Name = "Card", BackgroundTransparency = 1, Size = UDim2.fromOffset(W + 2 * PAD, H + 2 * PAD), GroupTransparency = 1,
	}, nil) :: CanvasGroup
	local scale = new("UIScale", { Scale = s }, canvas) :: UIScale
	local anchor, target = place(o.Where or "heist", s)
	if slotAt then -- (B, 2026-12-19, phone UI) the top-right card slot
		anchor, target = Vector2.new(1, 0), slotAt
	end
	canvas.AnchorPoint = anchor

	local shadow = new("Frame", { Name = "Shadow", BackgroundColor3 = hex("110320"), Position = UDim2.fromOffset(PAD, PAD + 10), Size = UDim2.fromOffset(W, H) }, canvas)
	corner(shadow, 25)
	local card = new("Frame", { Name = "Body", Position = UDim2.fromOffset(PAD, PAD), Size = UDim2.fromOffset(W, H) }, canvas) :: Frame
	corner(card, 25)
	outline(card)
	gradient(card, hex("3D1670"), hex("260A42"))
	local shine = new("Frame", { Name = "Shine", BackgroundColor3 = WHITE, BackgroundTransparency = 0.86, Position = UDim2.fromOffset(14, 8), Size = UDim2.fromOffset(W - 14 - 64, 13) }, card)
	corner(shine, 7)

	-- the badge and its picture
	local badgeLip = new("Frame", { Name = "BadgeLip", BackgroundColor3 = hex("14041F"), Position = UDim2.fromOffset(17, 27), Size = UDim2.fromOffset(116, 116) }, card)
	corner(badgeLip, 22)
	local badge = new("Frame", { Name = "Badge", Position = UDim2.fromOffset(17, 20), Size = UDim2.fromOffset(116, 116) }, card) :: Frame
	corner(badge, 22)
	outline(badge)
	gradient(badge, pal[1], pal[2])
	-- (A, 2026-12-14) o.Emoji: one emoji as the picture
	local pic: GuiObject = if o.Emoji then emojiPic(badge, tostring(o.Emoji), 88) else new("ImageLabel", {
		Name = "Icon", BackgroundTransparency = 1, Image = o.Image or icon(o.Icon or "gift"), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = if o.Image then UDim2.fromOffset(100, 100) else UDim2.fromOffset(88, 88), ScaleType = Enum.ScaleType.Fit,
	}, badge)
	if o.Image then -- (A, 2026-12-22) o.Image: a picture of its own (a friend's head) instead of a UiIcons name
		corner(pic, 16)
	end
	local picScale = new("UIScale", { Scale = if reduced then 1 else 0.35 }, pic) :: UIScale

	-- (A, 2026-12-22) a phone's small card shrinks a long line instead of dropping its last words (a friend's name, 20 letters)
	local function whole(l: TextLabel)
		local c = l:FindFirstChildOfClass("UITextSizeConstraint")
		if c then
			c.MinTextSize = 8
		end
	end
	whole(text(card, "Title", tostring(o.Title or ""), 27, WHITE, { Position = UDim2.fromOffset(150, 16), Size = UDim2.fromOffset(W - 150 - 40, 36) }))
	local prog = o.Progress
	local grow: Frame? = nil
	local growTo = 0
	if typeof(prog) == "table" and typeof(prog.Need) == "number" and prog.Need > 0 then
		local have = math.clamp((tonumber(prog.Have) or 0) / prog.Need, 0, 1)
		local was = math.clamp((tonumber(prog.Was) or 0) / prog.Need, 0, have)
		local track = new("Frame", { Name = "Progress", BackgroundColor3 = hex("1B0732"), Position = UDim2.fromOffset(150, 55), Size = UDim2.fromOffset(W - 150 - 26, 28) }, card)
		corner(track, 14)
		outline(track, 3)
		local light = new("Frame", { Name = "Gain", Size = UDim2.fromScale(if reduced then have else was, 1) }, track) :: Frame
		corner(light, 14)
		gradient(light, hex("D9F6FF"), hex("7FD8FF"))
		local base = new("Frame", { Name = "Was", Size = UDim2.fromScale(was, 1), ZIndex = 2 }, track)
		corner(base, 14)
		gradient(base, PALS.blue[1], PALS.blue[2])
		text(track, "Text", tostring(prog.Text or ""), 18, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 3, TextXAlignment = Enum.TextXAlignment.Center })
		grow, growTo = light, have
	else
		whole(text(card, "Sub", tostring(o.Sub or ""), 21, hex("FFD84A"), { Position = UDim2.fromOffset(150, 52), Size = UDim2.fromOffset(W - 150 - 22, 30) }))
	end
	local goPal = PALS[o.ButtonColor or "lime"] or PALS.lime

	-- the action button (lip + face in a holder that breathes; the face squeezes on press)
	local holder = new("Frame", { Name = "Go", BackgroundTransparency = 1, Position = UDim2.fromOffset(150, 88), Size = UDim2.fromOffset(bw, 57) }, card) :: Frame
	local breathe = new("UIScale", { Scale = 1 }, holder) :: UIScale
	local lip = new("Frame", { Name = "Lip", BackgroundColor3 = goPal[3], Position = UDim2.fromOffset(0, 7), Size = UDim2.fromOffset(bw, 50) }, holder)
	corner(lip, 15)
	outline(lip)
	local go = new("TextButton", { Name = "Button", Text = "", AutoButtonColor = false, Size = UDim2.fromOffset(bw, 50), ZIndex = 2 }, holder) :: TextButton
	corner(go, 15)
	outline(go)
	gradient(go, goPal[1], goPal[2])
	local goShine = new("Frame", { Name = "Shine", BackgroundColor3 = WHITE, BackgroundTransparency = 0.7, Position = UDim2.fromOffset(8, 4), Size = UDim2.new(1, -16, 0.28, 0), ZIndex = 2 }, go)
	corner(goShine, 9)
	local goText = text(go, "T", tostring(o.Button or "OK"), 27, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 3, TextXAlignment = Enum.TextXAlignment.Center })
	local goPad = new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, goText) :: UIPadding
	local press = new("UIScale", { Scale = 1 }, go) :: UIScale
	-- the key badge, inside the button's left end: F on a keyboard, the View button's picture on a gamepad, nothing on
	-- touch (outside the button it covered the gold line: measured 2026-12-12)
	local key = new("Frame", { Name = "Key", BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Size = UDim2.fromOffset(34, 34), ZIndex = 4 }, go) :: Frame
	corner(key, 9)
	outline(key, 3)
	local keyText = new("TextLabel", {
		Name = "Text", BackgroundTransparency = 1, FontFace = FONT, Text = "F", TextSize = 22, TextColor3 = BLACK,
		Size = UDim2.fromScale(1, 1), ZIndex = 5,
	}, key) :: TextLabel
	local keyGlyph = new("ImageLabel", {
		Name = "Glyph", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.2, 1.2), ScaleType = Enum.ScaleType.Fit, ZIndex = 5, Visible = false,
	}, key) :: ImageLabel
	local function keyLook()
		local input = Device.input()
		if input == "touch" then
			key.Visible = false
		elseif input == "gamepad" then
			local ok, img = pcall(function()
				return UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonSelect)
			end)
			key.Visible = ok and typeof(img) == "string" and img ~= ""
			keyGlyph.Image = if ok and typeof(img) == "string" then img else ""
			keyGlyph.Visible = true
			keyText.Visible = false
			key.BackgroundTransparency = 1
		else
			key.Visible = true
			keyGlyph.Visible = false
			keyText.Visible = true
			key.BackgroundTransparency = 0
		end
		goPad.PaddingLeft = UDim.new(0, if key.Visible then 44 else 12) -- the text clears the key badge
	end
	keyLook()

	if o.Aside then
		-- (A, 2026-12-22) two lines: a taller box and a smaller least size (on a phone the second line was cut)
		local two = string.find(tostring(o.Aside), "\n", 1, true) ~= nil
		local aside = text(card, "Aside", tostring(o.Aside), 22, if o.AsideLime then hex("8CFF00") elseif o.AsideWhite then WHITE else hex("FFD84A"), {
			Position = UDim2.fromOffset(150 + bw + 14, if two then 87 else 92),
			Size = UDim2.fromOffset(math.max(40, W - 150 - bw - 14 - 18), if two then 56 else 46),
		})
		local limit = aside:FindFirstChildOfClass("UITextSizeConstraint")
		if two and limit then
			limit.MinTextSize = 10
		end
	end

	-- the X
	local closeLip = new("Frame", { Name = "CloseLip", BackgroundColor3 = hex("6E0B0B"), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -8, 0, 12), Size = UDim2.fromOffset(46, 46) }, card)
	corner(closeLip, 23)
	outline(closeLip)
	local close = new("TextButton", { Name = "Close", Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -8, 0, 7), Size = UDim2.fromOffset(46, 46), ZIndex = 2 }, card) :: TextButton
	corner(close, 23)
	outline(close)
	gradient(close, hex("FF7A6A"), hex("E3292B"))
	local xText = text(close, "T", "X", 24, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 3, TextXAlignment = Enum.TextXAlignment.Center })
	xText.TextScaled = false
	local closeScale = new("UIScale", { Scale = 1 }, close) :: UIScale

	-- the timer
	local bar = new("Frame", { Name = "Timer", BackgroundColor3 = hex("1B0732"), Position = UDim2.fromOffset(20, H - 17), Size = UDim2.fromOffset(W - 40, 9) }, card)
	corner(bar, 5)
	outline(bar, 2)
	local fill = new("Frame", { Name = "Fill", BackgroundColor3 = hex("8CFF00"), Size = UDim2.fromScale(1, 1) }, bar) :: Frame
	corner(fill, 5)

	local done = false
	local result = "Abort"
	local quick = false -- (B, 2026-12-19, phone UI) a window opened: the card goes in a quick fade
	local freeMouse: Instance? = nil -- (A, 2026-12-15) the mouse is free while the card is up
	local conns: { RBXScriptConnection } = {}
	local loops: { Tween } = {}
	local finished = Instance.new("BindableEvent")
	local me = {}

	local function finish(why: string)
		if done then
			return
		end
		done = true
		result = why
		if current == me then
			current = nil
			Gate.setCard(false)
		end
		if freeMouse then
			freeMouse:Destroy()
			freeMouse = nil
		end
		ContextActionService:UnbindAction(ACTION)
		for _, c in conns do
			c:Disconnect()
		end
		for _, t in loops do
			t:Cancel()
		end
		if why == "Action" then
			Feedback.play("Click")
			if not reduced then
				tween(press, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { Scale = 0.92 })
			end
		elseif why == "Close" then
			Feedback.play("Close")
		end
		local out = 0.28
		task.delay(if why == "Action" and not reduced then 0.08 else 0, function()
			if quick then -- (B, 2026-12-19, phone UI) a window opened: gone in a blink, no slide
				tween(canvas, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { GroupTransparency = 1 })
				out = 0.1
			elseif reduced then
				tween(canvas, 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In, { GroupTransparency = 1 })
				out = 0.2
			else
				tween(canvas, out, Enum.EasingStyle.Quad, Enum.EasingDirection.In, {
					GroupTransparency = 1, Position = target + UDim2.fromOffset(SLIDE * s, 0),
				})
				tween(scale, out, Enum.EasingStyle.Quad, Enum.EasingDirection.In, { Scale = s * 0.94 })
			end
			task.delay(out + 0.05, function()
				canvas:Destroy()
			end)
		end)
		finished:Fire()
	end
	current = { finish = finish } :: any
	me = current :: any
	Gate.setCard(true)

	-- in
	canvas.Position = if reduced then target else target + UDim2.fromOffset(SLIDE * s, 0)
	scale.Scale = if reduced then s else s * 0.9
	canvas.Parent = screen()
	if o.Button then
		freeMouse = new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, screen())
	end
	Feedback.play("Open", { volume = 0.7 })
	tween(canvas, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { GroupTransparency = 0 })
	if not reduced then
		tween(canvas, 0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Position = target })
		tween(scale, 0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = s })
		task.delay(0.15, function()
			if done then
				return
			end
			tween(picScale, 0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1 })
			task.wait(0.55)
			if done then
				return
			end
			table.insert(loops, tween(picScale, 0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, { Scale = 1.07 }, -1, true))
			pic.Rotation = -5
			table.insert(loops, tween(pic, 1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, { Rotation = 5 }, -1, true))
			table.insert(loops, tween(breathe, 0.85, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, { Scale = 1.04 }, -1, true))
		end)
	end

	-- the progress bar's gain grows in (A, 2026-12-15)
	if grow and not reduced then
		task.delay(0.5, function()
			if not done and grow then
				tween(grow, 0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { Size = UDim2.fromScale(growTo, 1) })
			end
		end)
	end

	-- input
	local hovering = false
	table.insert(conns, card.MouseEnter:Connect(function()
		hovering = true
	end))
	table.insert(conns, card.MouseLeave:Connect(function()
		hovering = false
	end))
	table.insert(conns, go.MouseEnter:Connect(function()
		if not reduced then
			tween(press, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1.05 })
		end
	end))
	table.insert(conns, go.MouseLeave:Connect(function()
		tween(press, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1 })
	end))
	table.insert(conns, go.MouseButton1Down:Connect(function()
		tween(press, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { Scale = 0.93 })
	end))
	table.insert(conns, go.Activated:Connect(function()
		finish("Action")
	end))
	table.insert(conns, close.MouseEnter:Connect(function()
		if not reduced then
			tween(closeScale, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1.1 })
		end
	end))
	table.insert(conns, close.MouseLeave:Connect(function()
		tween(closeScale, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1 })
	end))
	table.insert(conns, close.Activated:Connect(function()
		finish("Close")
	end))
	-- (review 2026-12-12) touch: clear tap areas of 44+ px around the X and the button (the card is drawn at 0.58-0.7)
	if Device.input() == "touch" then
		-- (B, 2026-12-19, phone UI) the slot's smaller card keeps 44 px taps (hitD design px); the X's area sits in the
		-- canvas's top-right corner (a CanvasGroup draws only inside itself)
		local hitD = if slotAt then math.max(78, math.ceil(44 / s)) else 78
		local hitX = new("TextButton", {
			Name = "CloseHit", Text = "", BackgroundTransparency = 1, AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = close.Position, Size = UDim2.fromOffset(78, 78), ZIndex = 8,
		}, card) :: TextButton
		if slotAt then -- (B, 2026-12-19, phone UI)
			hitX.AnchorPoint = Vector2.new(1, 0)
			hitX.Position = UDim2.fromOffset(W + PAD, -PAD)
			hitX.Size = UDim2.fromOffset(hitD, hitD)
		end
		table.insert(conns, hitX.Activated:Connect(function()
			finish("Close")
		end))
		local hitGo = new("TextButton", {
			Name = "GoHit", Text = "", BackgroundTransparency = 1, AutoButtonColor = false, AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(140, 113), Size = UDim2.fromOffset(bw + 20, 76), ZIndex = 8,
		}, card) :: TextButton
		if slotAt then -- (B, 2026-12-19, phone UI) 44 px tall
			hitGo.Size = UDim2.fromOffset(bw + 20, hitD)
		end
		table.insert(conns, hitGo.MouseButton1Down:Connect(function()
			tween(press, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { Scale = 0.93 })
		end))
		table.insert(conns, hitGo.Activated:Connect(function()
			finish("Action")
		end))
	end
	table.insert(conns, UserInputService.LastInputTypeChanged:Connect(keyLook))
	ContextActionService:BindActionAtPriority(ACTION, function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			finish("Action")
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.F, Enum.KeyCode.ButtonSelect)

	-- the clock (paused under the mouse) and the abort test
	local left = seconds
	local warned = false
	local check = 0
	local paused = 0 -- the hover pause adds at most 20 s (review 2026-12-12: the server keeps an ask open 900 s)
	table.insert(conns, RunService.Heartbeat:Connect(function(dt: number)
		if done then
			return
		end
		if Gate.windowOpen() then -- (B, 2026-12-19, phone UI) a window opened (the gate looks every 0.1 s): the card leaves now
			quick = true
			finish("Abort")
			return
		end
		if hovering and paused < 20 then
			paused += dt
		else
			left -= dt
		end
		fill.Size = UDim2.fromScale(math.clamp(left / seconds, 0, 1), 1)
		if not warned and left < 3 then
			warned = true
			tween(fill, 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { BackgroundColor3 = hex("FFD84A") })
		end
		if left <= 0 then
			finish("Timeout")
			return
		end
		check += dt
		if check >= 0.25 then
			check = 0
			local abort = o.Abort
			if abort then
				local ok, stop = pcall(abort)
				if ok and stop == true then
					finish("Abort")
				end
			end
		end
	end))

	if not done then
		finished.Event:Wait()
	end
	finished:Destroy()
	return result
end-- (review 2026-12-14) true while a nudge card (NudgeCard.ask) is on screen
function NudgeCard.isUp(): boolean
	return current ~= nil
end

-- ===== The Esc menu's side cards (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts) =====
-- NudgeCard.sides(o): two tall cards, one at the screen's left edge and one at its right, centred in the strips beside
-- Roblox's Esc menu (a centred panel o.MenuWidth px wide: 840 measured at a 1269x764 window on 2026-12-14). Behind the open
-- menu they only show (the menu takes all input); where a strip is too narrow for a card at MIN_MENU scale (phones: the
-- menu covers the screen) they wait hidden and come out, smaller, when the menu closes.
--   o = { Left = spec?, Right = spec?, MenuWidth? }; spec = { Icon (UiIcons), Badge, Title, Sub, Meta, MetaLime?, Button? }
--   (no Button: that card has none). Title and Sub wrap onto two lines ("\n" breaks a line).
-- Returns h:
--   h.menu(open): open -> beside the menu (no bar); closed -> the same spots, ready for h.live
--   h.live(seconds, abort?) -> "Left" / "Right" (that card's button), "Close" (an X), "Timeout", "Menu" (h.menu(true) was
--     called meanwhile) or "Abort" (abort() turned true, or h.close()); yields. A bar drains (paused under the mouse, at
--     most +10 s); the buttons and the Xs answer only here.
--   h.set(side, spec): new texts and button for one card (the countdown); h.close(): both slide away; h.closed() -> boolean
-- Look: the nudge card's kit, upright: the badge on top, the title, a gold line, a small line, the lime button.
local VW, VH = 260, 410 -- a side card, design px at 1080p
local EDGE = 14 -- px from the screen's edge (or the menu) at the least
local MIN_MENU = 0.4 -- behind the menu, a card smaller than this is not drawn
-- (review 2026-12-14) DisplayOrder 36: over the HUD rails (10; the pass spot cards 35), under the windows (40+). The
-- ScreenGui keeps to the device's safe area (a phone's notch); the layout uses its size.

local sidesGui: ScreenGui? = nil
local function sidesScreen(): ScreenGui
	local g = sidesGui
	if g and g.Parent then
		return g
	end
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local made = new("ScreenGui", {
		Name = "WH_NudgeSides", ResetOnSpawn = false, DisplayOrder = 36, IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, pg) :: ScreenGui
	sidesGui = made
	return made
end

-- a lime button with its lip, in a holder at (x, y) w wide; returns the holder, the button, its text and its press scale
local function limeButton(parent: Instance, x: number, y: number, w: number, size: number): (Frame, TextButton, TextLabel, UIScale)
	local holder = new("Frame", { Name = "Go", BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, 57) }, parent) :: Frame
	local lip = new("Frame", { Name = "Lip", BackgroundColor3 = PALS.lime[3], Position = UDim2.fromOffset(0, 7), Size = UDim2.fromOffset(w, 50) }, holder)
	corner(lip, 15)
	outline(lip)
	local go = new("TextButton", { Name = "Button", Text = "", AutoButtonColor = false, Size = UDim2.fromOffset(w, 50), ZIndex = 2 }, holder) :: TextButton
	corner(go, 15)
	outline(go)
	gradient(go, PALS.lime[1], PALS.lime[2])
	local shine = new("Frame", { Name = "Shine", BackgroundColor3 = WHITE, BackgroundTransparency = 0.7, Position = UDim2.fromOffset(8, 4), Size = UDim2.new(1, -16, 0.28, 0), ZIndex = 2 }, go)
	corner(shine, 9)
	local label = text(go, "T", "", size, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 3, TextXAlignment = Enum.TextXAlignment.Center })
	new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, label)
	local press = new("UIScale", { Scale = 1 }, go) :: UIScale
	return holder, go, label, press
end

-- the red X at a card's top right corner; returns the button and its scale
local function redX(parent: Instance): (TextButton, UIScale)
	local closeLip = new("Frame", { Name = "CloseLip", BackgroundColor3 = hex("6E0B0B"), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -8, 0, 12), Size = UDim2.fromOffset(46, 46) }, parent)
	corner(closeLip, 23)
	outline(closeLip)
	local close = new("TextButton", { Name = "Close", Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -8, 0, 7), Size = UDim2.fromOffset(46, 46), ZIndex = 2 }, parent) :: TextButton
	corner(close, 23)
	outline(close)
	gradient(close, hex("FF7A6A"), hex("E3292B"))
	local xText = text(close, "T", "X", 24, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 3, TextXAlignment = Enum.TextXAlignment.Center })
	xText.TextScaled = false
	return close, new("UIScale", { Scale = 1 }, close) :: UIScale
end

-- one tall card (not parented); returns its canvas and its parts
local function sideCard(spec: { [string]: any }, reduced: boolean): (CanvasGroup, { [string]: any })
	local pal = PALS[spec.Badge or "gold"] or PALS.gold
	local canvas = new("CanvasGroup", {
		Name = "SideCard", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(VW + 2 * PAD, VH + 2 * PAD), GroupTransparency = 1,
	}, nil) :: CanvasGroup
	local p: { [string]: any } = {}
	p.scale = new("UIScale", { Scale = 1 }, canvas)
	local shadow = new("Frame", { Name = "Shadow", BackgroundColor3 = hex("110320"), Position = UDim2.fromOffset(PAD, PAD + 10), Size = UDim2.fromOffset(VW, VH) }, canvas)
	corner(shadow, 28)
	local card = new("Frame", { Name = "Body", Position = UDim2.fromOffset(PAD, PAD), Size = UDim2.fromOffset(VW, VH) }, canvas) :: Frame
	corner(card, 28)
	outline(card)
	gradient(card, hex("3D1670"), hex("260A42"))
	p.card = card
	local shine = new("Frame", { Name = "Shine", BackgroundColor3 = WHITE, BackgroundTransparency = 0.86, Position = UDim2.fromOffset(14, 8), Size = UDim2.fromOffset(VW - 28 - 34, 13) }, card)
	corner(shine, 7)
	local B = 120
	local bx = math.floor((VW - B) / 2)
	local badgeLip = new("Frame", { Name = "BadgeLip", BackgroundColor3 = hex("14041F"), Position = UDim2.fromOffset(bx, 29), Size = UDim2.fromOffset(B, B) }, card)
	corner(badgeLip, 22)
	local badge = new("Frame", { Name = "Badge", Position = UDim2.fromOffset(bx, 22), Size = UDim2.fromOffset(B, B) }, card) :: Frame
	corner(badge, 22)
	outline(badge)
	gradient(badge, pal[1], pal[2])
	p.pic = new("ImageLabel", {
		Name = "Icon", BackgroundTransparency = 1, Image = icon(spec.Icon or "gift"), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(92, 92), ScaleType = Enum.ScaleType.Fit,
	}, badge)
	p.picScale = new("UIScale", { Scale = if reduced then 1 else 0.35 }, p.pic)
	local center = Enum.TextXAlignment.Center
	p.title = text(card, "Title", "", 31, WHITE, { Position = UDim2.fromOffset(14, 156), Size = UDim2.fromOffset(VW - 28, 68), TextXAlignment = center, TextWrapped = true })
	p.sub = text(card, "Sub", "", 23, hex("FFD84A"), { Position = UDim2.fromOffset(14, 228), Size = UDim2.fromOffset(VW - 28, 52), TextXAlignment = center, TextWrapped = true })
	p.meta = text(card, "Meta", "", 18, hex("C9B6EF"), { Position = UDim2.fromOffset(10, 284), Size = UDim2.fromOffset(VW - 20, 24), TextXAlignment = center })
	p.holder, p.go, p.goText, p.press = limeButton(card, 20, 318, VW - 40, 27)
	p.close, p.closeScale = redX(card)
	p.bar = new("Frame", { Name = "Timer", BackgroundColor3 = hex("1B0732"), Position = UDim2.fromOffset(20, VH - 21), Size = UDim2.fromOffset(VW - 40, 9), Visible = false }, card)
	corner(p.bar, 5)
	outline(p.bar, 2)
	p.fill = new("Frame", { Name = "Fill", BackgroundColor3 = hex("8CFF00"), Size = UDim2.fromScale(1, 1) }, p.bar)
	corner(p.fill, 5)
	-- touch: clear tap areas round the X and the button (the card is drawn small)
	p.hits = {}
	if Device.input() == "touch" then
		p.hits.Close = new("TextButton", { Name = "CloseHit", Text = "", BackgroundTransparency = 1, AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = p.close.Position, Size = UDim2.fromOffset(78, 78), ZIndex = 8 }, card)
		p.hits.Go = new("TextButton", { Name = "GoHit", Text = "", BackgroundTransparency = 1, AutoButtonColor = false, Position = UDim2.fromOffset(10, 306), Size = UDim2.fromOffset(VW - 20, 80), ZIndex = 8 }, card)
	end
	-- the button's hover and press, the X's hover (the instances go with the card)
	p.go.MouseEnter:Connect(function()
		if not reduced then
			tween(p.press, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1.05 })
		end
	end)
	p.go.MouseLeave:Connect(function()
		tween(p.press, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1 })
	end)
	p.go.MouseButton1Down:Connect(function()
		tween(p.press, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { Scale = 0.93 })
	end)
	p.close.MouseEnter:Connect(function()
		if not reduced then
			tween(p.closeScale, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1.1 })
		end
	end)
	p.close.MouseLeave:Connect(function()
		tween(p.closeScale, 0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1 })
	end)
	return canvas, p
end

local function fillSpec(p: { [string]: any }, spec: { [string]: any })
	p.title.Text = tostring(spec.Title or "")
	p.sub.Text = tostring(spec.Sub or "")
	p.meta.Text = tostring(spec.Meta or "")
	p.meta.TextColor3 = if spec.MetaLime then hex("8CFF00") else hex("C9B6EF")
	p.goText.Text = tostring(spec.Button or "")
	p.holder.Visible = spec.Button ~= nil
	if p.hits.Go then
		p.hits.Go.Visible = spec.Button ~= nil
	end
end

-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: "torna domani metti anche nella scritta quando premi esc ... in alto
-- insieme a your progress saves"; mockup approved) o.Top = { what is saved, the next daily gift }: one line centred in the room
-- above Roblox's menu, only while the menu is open; hidden where that room is too low for it
local MENU_H = 649 -- the menu panel's height, px (measured with MenuWidth, 2026-12-14)
local TOP_ROOM = 57 -- px over the menu at which the line has its full size
local function topLine(parent: Instance, words: { string }): (Frame, UIScale)
	local f = new("Frame", {
		Name = "TopLine", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(0, 44), AutomaticSize = Enum.AutomaticSize.X, Visible = false,
	}, parent) :: Frame
	corner(f, 22)
	outline(f, 4)
	gradient(f, hex("3D1670"), hex("260A42"))
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10),
	}, f)
	new("UIPadding", { PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 20) }, f)
	local function words1(order: number, str: string, color: Color3)
		local l = new("TextLabel", {
			Name = "T" .. order, LayoutOrder = order, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = 21, TextColor3 = color,
			Size = UDim2.fromOffset(0, 44), AutomaticSize = Enum.AutomaticSize.X,
		}, f)
		new("UIStroke", { Thickness = 2.3, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	end
	emojiPic(f, "\u{2705}", 24).LayoutOrder = 1
	words1(2, words[1], WHITE)
	new("Frame", { Name = "Gap", LayoutOrder = 3, BackgroundTransparency = 1, Size = UDim2.fromOffset(4, 4) }, f)
	new("ImageLabel", {
		Name = "Gift", LayoutOrder = 4, BackgroundTransparency = 1, Image = icon("gift"), Size = UDim2.fromOffset(28, 28), ScaleType = Enum.ScaleType.Fit,
	}, f)
	words1(5, words[2], hex("FFD84A"))
	return f, new("UIScale", { Scale = 1 }, f) :: UIScale
end

function NudgeCard.sides(o: { [string]: any }): { [string]: any }
	local reduced = Feedback.reduced() == true
	local menuW = tonumber(o.MenuWidth) or 840
	local cards: { [string]: { [string]: any } } = {}
	local h: { [string]: any } = {}
	local isMenu = true
	local over = false
	local liveDone: ((string) -> ())? = nil
	local conns: { RBXScriptConnection } = {}
	local loops: { Tween } = {}

	-- each card's scale and spot for this screen: centred in its strip when a card fits there (the same spot once the menu
	-- has closed, so nothing jumps); else hidden behind the menu and, after it, smaller at the screen's edge
	local gui = sidesScreen()
	local top: Frame?, topScale: UIScale? = nil, nil
	local topGui: ScreenGui? = nil -- its own screen, over the testers' DEV button (40) that sits at the same place
	if type(o.Top) == "table" then
		topGui = new("ScreenGui", {
			Name = "WH_NudgeTop", ResetOnSpawn = false, DisplayOrder = 45, IgnoreGuiInset = true,
			ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, gui.Parent) :: ScreenGui
		top, topScale = topLine(topGui :: ScreenGui, o.Top)
	end
	local function layoutTop() -- (A, 2026-12-22)
		if not top or not topScale or over then
			return
		end
		local room = (gui.AbsoluteSize.Y - MENU_H) / 2
		local wide = top.AbsoluteSize.X / math.max(topScale.Scale, 0.01)
		local k = math.min(room / TOP_ROOM, (gui.AbsoluteSize.X - 40) / math.max(wide, 1), 1.25)
		top.Visible = isMenu and k >= 0.6
		topScale.Scale = math.max(k, 0.1)
		top.Position = UDim2.new(0.5, 0, 0, room / 2)
	end
	local function layout()
		layoutTop()
		local cam = workspace.CurrentCamera
		local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
		if gui.AbsoluteSize.X > 0 and gui.AbsoluteSize.Y > 0 then
			vp = gui.AbsoluteSize -- the safe area (the whole window on a computer)
		end
		local s = Device.hudScale()
		local strip = (vp.X - menuW) / 2
		local fitH = vp.Y * 0.8 / VH
		local sMenu = math.max(0.1, math.min(s, (strip - 2 * EDGE) / VW, fitH))
		local sOpen, x
		if sMenu >= MIN_MENU then
			sOpen, x = sMenu, strip / 2
		else
			sOpen = math.min(s, fitH * 0.85, vp.X * 0.3 / VW)
			x = EDGE + VW * sOpen / 2
		end
		local hide = isMenu and sMenu < MIN_MENU
		for side, c in cards do
			c.s = if isMenu then sMenu else sOpen
			c.target = if side == "Left" then UDim2.fromOffset(x, vp.Y / 2) else UDim2.new(1, -x, 0, vp.Y / 2)
			local was = c.canvas.Visible
			c.canvas.Visible = not hide
			if not c.moving then
				c.canvas.Position = c.target
				c.p.scale.Scale = c.s
			end
			if c.shown and not was and not hide then
				c.canvas.GroupTransparency = 1
				tween(c.canvas, 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { GroupTransparency = 0 })
			end
		end
	end

	for _, side in { "Left", "Right" } do
		local spec = o[side]
		if type(spec) == "table" then
			local canvas, p = sideCard(spec, reduced)
			fillSpec(p, spec)
			cards[side] = { canvas = canvas, p = p, target = UDim2.new(), s = 1, moving = false, shown = false }
		end
	end
	layout()
	for side, c in cards do
		local dx = (if side == "Left" then -1 else 1) * SLIDE * c.s
		c.canvas.Position = if reduced then c.target else c.target + UDim2.fromOffset(dx, 0)
		c.canvas.Parent = gui
		c.shown = true
		tween(c.canvas, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { GroupTransparency = 0 })
		if not reduced then
			c.moving = true
			local tw = tween(c.canvas, 0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Position = c.target })
			tw.Completed:Once(function()
				c.moving = false
				if not over then
					c.canvas.Position = c.target
					c.p.scale.Scale = c.s
				end
			end)
			task.delay(0.15, function()
				if over then
					return
				end
				tween(c.p.picScale, 0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out, { Scale = 1 })
				task.wait(0.55)
				if over then
					return
				end
				table.insert(loops, tween(c.p.picScale, 0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, { Scale = 1.07 }, -1, true))
				c.p.pic.Rotation = -5
				table.insert(loops, tween(c.p.pic, 1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, { Rotation = 5 }, -1, true))
			end)
		end
	end
	table.insert(conns, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	if top then -- its width is known once the text is laid out
		table.insert(conns, top:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutTop))
	end

	function h.menu(open: boolean)
		if over then
			return
		end
		isMenu = open
		layout()
		if open then
			for _, c in cards do
				c.p.bar.Visible = false
			end
			local d = liveDone
			if d then
				d("Menu")
			end
		end
	end

	function h.set(side: string, spec: { [string]: any })
		local c = cards[side]
		if c and not over then
			fillSpec(c.p, spec)
		end
	end

	function h.closed(): boolean
		return over
	end

	function h.live(seconds: number, abort: (() -> boolean)?): string
		if over then
			return "Abort"
		end
		local result = "Abort"
		local ended = false
		local ev = Instance.new("BindableEvent")
		local lc: { RBXScriptConnection } = {}
		local hovering = 0
		local fm: Instance? = nil -- (A, 2026-12-15) the mouse is free while the cards take clicks
		local function done(why: string)
			if ended then
				return
			end
			ended = true
			result = why
			liveDone = nil
			if fm then
				fm:Destroy()
				fm = nil
			end
			for _, cn in lc do
				cn:Disconnect()
			end
			ev:Fire()
		end
		liveDone = done
		fm = new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, gui)
		for side, c in cards do
			local p = c.p
			p.bar.Visible = true
			p.fill.Size = UDim2.fromScale(1, 1)
			p.fill.BackgroundColor3 = hex("8CFF00")
			local function press()
				if p.holder.Visible then
					done(side)
				end
			end
			table.insert(lc, p.card.MouseEnter:Connect(function()
				hovering += 1
			end))
			table.insert(lc, p.card.MouseLeave:Connect(function()
				hovering = math.max(0, hovering - 1)
			end))
			table.insert(lc, p.go.Activated:Connect(press))
			table.insert(lc, p.close.Activated:Connect(function()
				done("Close")
			end))
			if p.hits.Go then
				table.insert(lc, p.hits.Go.Activated:Connect(press))
			end
			if p.hits.Close then
				table.insert(lc, p.hits.Close.Activated:Connect(function()
					done("Close")
				end))
			end
		end
		local left, paused, warned, check = seconds, 0, false, 0
		table.insert(lc, RunService.Heartbeat:Connect(function(dt: number)
			if hovering > 0 and paused < 10 then
				paused += dt
			else
				left -= dt
			end
			local f = math.clamp(left / seconds, 0, 1)
			for _, c in cards do
				c.p.fill.Size = UDim2.fromScale(f, 1)
			end
			if not warned and left < 2 then
				warned = true
				for _, c in cards do
					tween(c.p.fill, 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { BackgroundColor3 = hex("FFD84A") })
				end
			end
			if left <= 0 then
				done("Timeout")
				return
			end
			check += dt
			if abort and check >= 0.25 then
				check = 0
				local ok, stop = pcall(abort)
				if ok and stop == true then
					done("Abort")
				end
			end
		end))
		if not ended then
			ev.Event:Wait()
		end
		ev:Destroy()
		if result == "Left" or result == "Right" then
			Feedback.play("Click")
			local c = cards[result]
			if c and not reduced then
				tween(c.p.press, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, { Scale = 0.92 })
			end
		elseif result == "Close" then
			Feedback.play("Close")
		end
		return result
	end

	function h.close()
		if over then
			return
		end
		over = true
		local d = liveDone
		if d then
			d("Abort")
		end
		for _, cn in conns do
			cn:Disconnect()
		end
		for _, t in loops do
			t:Cancel()
		end
		local out = if reduced then 0.2 else 0.28
		if topGui then
			topGui:Destroy()
		end
		for side, c in cards do
			local dx = (if side == "Left" then -1 else 1) * SLIDE * c.s
			if reduced then
				tween(c.canvas, out, Enum.EasingStyle.Quad, Enum.EasingDirection.In, { GroupTransparency = 1 })
			else
				tween(c.canvas, out, Enum.EasingStyle.Quad, Enum.EasingDirection.In, {
					GroupTransparency = 1, Position = c.target + UDim2.fromOffset(dx, 0),
				})
			end
			local canvas = c.canvas
			task.delay(out + 0.05, function()
				canvas:Destroy()
			end)
		end
	end

	return h
end

return NudgeCard
