--!strict
-- QuestClient (Agent A, 2026-11-22, records A-2026-11-22-quests and A-2026-11-22-quests-v2; vault note "Weekend Heist -
-- Crew and Rewards", Quests): the heist's quest, one at a time, in a slim strip top right (user 2026-11-22: "le voglio
-- ancora meno ingombranti rispetto a quelle del tutorial"): a small icon over the corner, one line, a thin bar and the
-- reward beside it. The strip reuses the tutorial panel's parts (a copy of StarterGui.WH_Tutorial, built in Edit by
-- FolkStudUI.tutorial) in a smaller arrangement, so the look is the same. No camera move and no centre banner: a new
-- quest pops and flashes the strip; a finished one turns the strip lime with QUEST COMPLETE! and the reward for a moment
-- ("al massimo voglio un effetto visivo in alto a destra"). Systems/QuestSystem decides everything (player attributes
-- Quest*, Remotes/Quests "Done"). Hidden while the tutorial runs (TutStep > 0), in menus, cutscenes and once out.
-- (Agent A, 2026-11-26, record A-2026-11-26-quest-hide-button; user: "aggiungi un tasto hide sulle quest") a HIDE pill on
-- the strip's bottom-right corner folds it into a small QUESTS tab with SHOW at the top centre. It stays folded until
-- SHOW, across matches (this script lives for the whole session); a quest finished meanwhile only flashes the tab.
-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest) a "Buy" quest's tool or bag (QuestItem) gets a
-- breathing gold outline on its rack pad, seen through walls, once the tokens pay it (QuestConfig.ItemOutline); otherwise
-- the BEST BUY, when a rack sells it, always has it (fainter while the tokens do not pay it).
-- (A, 2026-12-12, record A-2026-12-12-quest-strip-breath) while that quest's tool or bag can be bought, the strip itself
-- breathes with the outline: it grows a little, turns gold and glows (QuestConfig.CardBreath).
-- (A, 2026-12-13, record A-2026-12-13-varied-quests-timed-boosts) BONUS QUESTS (QuestKind "Max" / "Challenge" with
-- QuestBonus): a pink "BONUS QUEST" tab with a shine, the boost's icon and "2x TOKENS / FOR 2 MIN" in place of the reward
-- line, a timer pill top right for a challenge (QuestLeft; red under QuestConfig.Special.Red, a tick in the last 10 s);
-- "TIME'S UP!" (Remotes/Quests "Fail") shakes the strip red. A MAX quest breathes like a "Buy" one while the tokens pay
-- its next upgrade.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService") -- (A, 2026-12-12) the item's outline
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("QuestConfig")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any
local TutorialConfig = require(Shared:WaitForChild("TutorialConfig")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local icons = ReplicatedStorage:WaitForChild("UiIcons")

-- the strip: a copy of the tutorial's panel, re-arranged
local template = game:GetService("StarterGui"):WaitForChild("WH_Tutorial") :: ScreenGui -- (the clean copy: TutorialClient changes the live one)
local gui = template:Clone()
gui.Name = "WH_Quests"
gui.ResetOnSpawn = false
gui.Enabled = false
for _, d in gui:GetDescendants() do
	if d:IsA("Script") or d:IsA("LocalScript") then
		d:Destroy()
	end
end
gui.Parent = playerGui
local root = gui:WaitForChild("Root") :: Frame
local stage = root:WaitForChild("Stage") :: Frame
local doneFrame = gui:FindFirstChild("Done")
if doneFrame and doneFrame:IsA("GuiObject") then
	doneFrame.Visible = false -- (the centre banner is not used any more)
end
for _, name in { "Skip", "SkipShadow" } do
	local o = stage:FindFirstChild(name)
	if o and o:IsA("GuiObject") then
		o.Visible = false
	end
end

-- the strip's arrangement, in the panel's design units (its Fit UIScale scales it like the tutorial's)
local W, H = 360, 92 -- (2026-11-22, UI quality pass: two rows, the quest then its bar and reward; was 340 x 58, one crowded row)
local sheet = stage:WaitForChild("Sheet") :: Frame
local sheetShadow = stage:WaitForChild("SheetShadow") :: Frame
local body = stage:WaitForChild("Body") :: TextLabel
local bar = stage:WaitForChild("Bar") :: Frame
local barShadow = stage:WaitForChild("BarShadow") :: Frame
local fill = bar:WaitForChild("Fill") :: Frame
local value = bar:WaitForChild("Value") :: TextLabel
local hint = stage:WaitForChild("Hint") :: TextLabel
local iconFrame = stage:WaitForChild("Icon") :: Frame
local BAR_X, BAR_Y, BAR_W, BAR_H = 66, 54, 196, 24
do
	root.Size = UDim2.fromOffset(W, H + 14)
	sheet.Size = UDim2.fromOffset(W, H)
	sheetShadow.Size = UDim2.fromOffset(W, H)
	for _, f in { sheet, sheetShadow } do
		local c = f:FindFirstChildOfClass("UICorner")
		if c then
			c.CornerRadius = UDim.new(0, 12)
		end
	end
	-- the icon: 40 units, over the top left corner like the tutorial's
	iconFrame.Position = UDim2.fromOffset(34, 34)
	-- the QUEST tag on the corner (the tutorial's step tag)
	local step = stage:FindFirstChild("Step")
	if step and step:IsA("Frame") then
		step.Position = UDim2.fromOffset(-10, -12)
		step.Size = UDim2.fromOffset(84, 28)
		local t = step:FindFirstChild("Text")
		if t and t:IsA("TextLabel") then
			t.Text = "QUEST"
			t.TextSize = 17
			t.Position = UDim2.fromOffset(42, 13)
		end
	end
	for _, img in iconFrame:GetChildren() do
		if img:IsA("ImageLabel") then
			img.Size = UDim2.fromOffset(50, 50)
			img.Position = UDim2.fromOffset(math.floor(img.Position.X.Offset * 0.625 + 0.5), math.floor(img.Position.Y.Offset * 0.625 + 0.5))
		end
	end
	-- (Agent A, 2026-11-26, record A-2026-11-26-quest-text-cut; user: "Sì, sistemalo") a long quest ("BUY THE INDUSTRIAL
	-- VACUUM AT THE TOOLS RACK") was cut on one line: it now wraps onto two lines in the space above the bar. The size
	-- limits are screen pixels (TextScaled works after the Fit UIScale), so the floor is low enough for a phone.
	body.Position = UDim2.fromOffset(66, 14)
	body.Size = UDim2.fromOffset(W - 78, 37)
	body.TextWrapped = true
	body.TextScaled = true
	local limit = body:FindFirstChildOfClass("UITextSizeConstraint")
	if limit then
		limit.MaxTextSize = 22
		limit.MinTextSize = 9
	end
	bar.Position = UDim2.fromOffset(BAR_X, BAR_Y)
	bar.Size = UDim2.fromOffset(BAR_W, BAR_H)
	barShadow.Position = UDim2.fromOffset(BAR_X, BAR_Y + 4)
	barShadow.Size = UDim2.fromOffset(BAR_W, BAR_H)
	for _, f in { bar, barShadow, fill } do
		local c = f:FindFirstChildOfClass("UICorner")
		if c then
			c.CornerRadius = UDim.new(0, 9)
		end
	end
	local outline = bar:FindFirstChild("Outline")
	if outline and outline:IsA("UIStroke") then
		outline.Thickness = 3
	end
	fill.Size = UDim2.fromOffset(BAR_H, BAR_H)
	value.Position = UDim2.fromOffset(BAR_W / 2, BAR_H / 2)
	value.TextSize = 17
	local vs = value:FindFirstChildOfClass("UIStroke")
	if vs then
		vs.Thickness = 2.8
	end
	hint.Position = UDim2.fromOffset(BAR_X + BAR_W + 8, BAR_Y)
	hint.Size = UDim2.fromOffset(W - (BAR_X + BAR_W + 8) - 10, BAR_H)
	-- (B, 2026-12-19, mobile HUD; user screenshot) the tutorial's Hint is anchored at its middle and every layout here places
	-- it by its top: on touch the reward line under the bar sat half its height into the bar ("+4% WALK SPEED" over
	-- "10,160/10,160"), on PC it rode half a bar above the bar's middle. Anchored at its top.
	hint.AnchorPoint = Vector2.new(0, 0)
	hint.TextColor3 = Color3.fromHex("FFD84A")
	hint.TextScaled = true
	hint.TextXAlignment = Enum.TextXAlignment.Left
	local hl = hint:FindFirstChildOfClass("UITextSizeConstraint")
	if hl then
		hl.MaxTextSize = 16
		hl.MinTextSize = 9
	end
end
-- the flash over the sheet (a new quest, a finished one)
local flash = Instance.new("Frame")
flash.Name = "Flash"
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.fromRGB(140, 255, 0)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.ZIndex = sheet.ZIndex + 1
local fc = Instance.new("UICorner")
fc.CornerRadius = UDim.new(0, 12)
fc.Parent = flash
flash.Parent = sheet
local pop = stage:FindFirstChild("Pop") :: UIScale?
local LIME = Color3.fromRGB(140, 255, 0)
local WHITE = Color3.new(1, 1, 1)

-- (A, 2026-12-13) BONUS QUESTS: the tab's look, the reward chip and the challenge's timer (moved into the Strip below)
local SPC = Config.Special or {}
local TBC = Config.TimedBoosts or {}
local PINK = { Color3.fromHex("FF8AE0"), Color3.fromHex("D1209F") }
local GOLD_HINT = Color3.fromHex("FFD84A")
local RED = Color3.fromHex("FF4A4A")
local stepTag = stage:FindFirstChild("Step") :: Frame?
local stepGrad = if stepTag then stepTag:FindFirstChildOfClass("UIGradient") else nil
local stepText = if stepTag then stepTag:FindFirstChild("Text") :: TextLabel? else nil
local stepColor = if stepGrad then stepGrad.Color else nil
local stepShine: UIGradient? = nil
if stepTag then
	local shine = Instance.new("Frame")
	shine.Name = "Shine"
	shine.Size = UDim2.fromScale(1, 1)
	shine.BackgroundColor3 = WHITE
	shine.BorderSizePixel = 0
	shine.ZIndex = stepTag.ZIndex
	shine.Visible = false
	local corner = stepTag:FindFirstChildOfClass("UICorner")
	if corner then
		corner:Clone().Parent = shine
	end
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.45), NumberSequenceKeypoint.new(0.58, 1), NumberSequenceKeypoint.new(1, 1) })
	g.Rotation = 15
	g.Offset = Vector2.new(-1, 0)
	g.Parent = shine
	shine.Parent = stepTag
	stepShine = g
end
local chip = Instance.new("Frame")
chip.Name = "BoostChip"
chip.BackgroundTransparency = 1
chip.AnchorPoint = Vector2.new(0, 0.5)
chip.Size = UDim2.fromOffset(110, 36)
chip.ZIndex = 8
chip.Visible = false
local chipIcon = Instance.new("ImageLabel")
chipIcon.Name = "Icon"
chipIcon.BackgroundTransparency = 1
chipIcon.AnchorPoint = Vector2.new(0, 0.5)
chipIcon.Position = UDim2.fromScale(0, 0.5)
chipIcon.Size = UDim2.fromOffset(26, 26)
chipIcon.ScaleType = Enum.ScaleType.Fit
chipIcon.ZIndex = 8
chipIcon.Parent = chip
local chipPop = Instance.new("UIScale")
chipPop.Name = "Pop"
chipPop.Parent = chip
local function chipLabel(name: string, color: Color3, maxSize: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = body.FontFace
	t.TextColor3 = color
	t.TextScaled = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.ZIndex = 8
	local lim = Instance.new("UITextSizeConstraint")
	lim.MaxTextSize = maxSize
	lim.MinTextSize = 8
	lim.Parent = t
	local s = Instance.new("UIStroke")
	s.Thickness = 2.4
	s.LineJoinMode = Enum.LineJoinMode.Bevel
	s.Parent = t
	t.Parent = chip
	return t
end
local chipR1 = chipLabel("R1", Color3.fromHex("FFE600"), 16)
local chipR2 = chipLabel("R2", GOLD_HINT, 12)
chip.Parent = stage
local timer = Instance.new("Frame")
timer.Name = "Timer"
timer.AnchorPoint = Vector2.new(1, 0)
timer.Position = UDim2.fromOffset(W - 8, -12)
timer.Size = UDim2.fromOffset(82, 28)
timer.BackgroundColor3 = GOLD_HINT
timer.ZIndex = 9
timer.Visible = false
local timerCorner = Instance.new("UICorner")
timerCorner.CornerRadius = UDim.new(1, 0)
timerCorner.Parent = timer
local timerOutline = Instance.new("UIStroke")
timerOutline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
timerOutline.Thickness = 3
timerOutline.LineJoinMode = Enum.LineJoinMode.Round
timerOutline.Parent = timer
local timerIn = Instance.new("Frame")
timerIn.Name = "Inner"
timerIn.Position = UDim2.fromOffset(2, 2)
timerIn.Size = UDim2.new(1, -4, 1, -4)
timerIn.BackgroundColor3 = Color3.fromHex("160628")
timerIn.ZIndex = 9
timerCorner:Clone().Parent = timerIn
timerIn.Parent = timer
local timerIcon = Instance.new("ImageLabel")
timerIcon.Name = "Clock"
timerIcon.BackgroundTransparency = 1
timerIcon.AnchorPoint = Vector2.new(0, 0.5)
timerIcon.Position = UDim2.new(0, 2, 0.5, 0)
timerIcon.Size = UDim2.fromOffset(20, 20)
local clockArt = icons:GetAttribute("clock")
timerIcon.Image = if typeof(clockArt) == "string" then clockArt else ""
timerIcon.ZIndex = 10
timerIcon.Parent = timerIn
local timerText = Instance.new("TextLabel")
timerText.Name = "Time"
timerText.BackgroundTransparency = 1
timerText.AnchorPoint = Vector2.new(0, 0.5)
timerText.Position = UDim2.new(0, 24, 0.5, 0)
timerText.Size = UDim2.new(1, -27, 1, 0)
timerText.FontFace = body.FontFace
timerText.TextSize = 17
timerText.TextColor3 = GOLD_HINT
timerText.ZIndex = 10
local timerStroke = Instance.new("UIStroke")
timerStroke.Thickness = 2.4
timerStroke.LineJoinMode = Enum.LineJoinMode.Bevel
timerStroke.Parent = timerText
timerText.Parent = timerIn
local timerPop = Instance.new("UIScale")
timerPop.Name = "Pulse"
timerPop.Parent = timer
timer.Parent = stage
local timerRed = false

-- (Agent A, 2026-11-26, record A-2026-11-26-quest-hide-button; user: "aggiungi un tasto hide sulle quest", then "nell'angolo
-- in basso a destra") HIDE / SHOW. The strip's parts go into a Strip frame, so the Stage stays the panel that HUD and
-- NoticeText stack under: folded, the Root shrinks to the tab and they move up under it.
local hidden = false -- (stays until SHOW, across matches: this script lives for the whole session; nothing is saved)
local strip = Instance.new("Frame")
strip.Name = "Strip"
strip.BackgroundTransparency = 1
strip.Size = UDim2.fromScale(1, 1)
for _, c in stage:GetChildren() do
	if c:IsA("GuiObject") then
		c.Parent = strip
	end
end
strip.Parent = stage
-- a small pressable pill in the kit's look (FolkStudUI button: black outline, a dark lip, a gradient face; this game's UI
-- has no studs), blue = neutral (FolkStudUI.COLOR.btnBlue). Hover and press scale its own UIScale from its centre.
local BLUE = { Color3.fromHex("6FD0FF"), Color3.fromHex("2193EA"), Color3.fromHex("0D4C8A") }
local function pill(parent: Instance, cx: number, cy: number, w: number, h: number, label: string, z: number): UIScale
	local b = Instance.new("Frame")
	b.Name = "Pill"
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = UDim2.fromOffset(cx, cy)
	b.Size = UDim2.fromOffset(w, h)
	b.BackgroundColor3 = BLUE[3]
	b.ZIndex = z
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = b
	local outline = Instance.new("UIStroke")
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outline.Thickness = 3
	outline.LineJoinMode = Enum.LineJoinMode.Round -- (a border outline: Round follows the corners; Bevel is for text)
	outline.Parent = b
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Size = UDim2.new(1, 0, 1, -4)
	face.BackgroundColor3 = WHITE
	face.ZIndex = z
	corner:Clone().Parent = face
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new(BLUE[1], BLUE[2])
	grad.Parent = face
	face.Parent = b
	local t = Instance.new("TextLabel")
	t.Name = "Text"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.FontFace = body.FontFace
	t.Text = label
	t.TextSize = math.floor(h * 0.62)
	t.TextColor3 = WHITE
	t.ZIndex = z + 1
	local ts = Instance.new("UIStroke")
	ts.Thickness = 2.6
	ts.LineJoinMode = Enum.LineJoinMode.Bevel
	ts.Parent = t
	t.Parent = face
	local hover = Instance.new("UIScale")
	hover.Name = "Hover"
	hover.Parent = b
	b.Parent = parent
	return hover
end
local function pressable(button: GuiButton, hover: UIScale)
	local over = false
	local function to(s: number)
		TweenService:Create(hover, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = s }):Play()
	end
	button.MouseEnter:Connect(function()
		over = true
		to(1.08)
	end)
	button.MouseLeave:Connect(function()
		over = false
		to(1)
	end)
	button.MouseButton1Down:Connect(function()
		to(0.92)
	end)
	button.MouseButton1Up:Connect(function()
		to(if over then 1.08 else 1)
	end)
end
-- HIDE: on the strip's bottom-right corner, over the border like the QUEST tag on the top left; a bigger touch target
local hideButton = Instance.new("TextButton")
hideButton.Name = "HideButton"
hideButton.Text = ""
hideButton.AutoButtonColor = false
hideButton.BackgroundTransparency = 1
hideButton.AnchorPoint = Vector2.new(0.5, 0.5)
hideButton.Position = UDim2.fromOffset(W - 34, H + 8)
hideButton.Size = UDim2.fromOffset(98, 46)
hideButton.ZIndex = 8
hideButton.Parent = strip
local hideHover = pill(hideButton, 49, 23, 70, 28, "HIDE", 8)
pressable(hideButton, hideHover)
-- folded: a small QUESTS tab at the top centre (the strip's own sheet, lip and icon); the whole tab opens it again
local TAB_W, TAB_H = 196, 42
local TAB_ROOT_H = 8 + TAB_H + 6 -- (the Root's height while folded: the tab and its lip)
local tab = Instance.new("TextButton")
tab.Name = "QuestTab"
tab.Text = ""
tab.AutoButtonColor = false
tab.BackgroundTransparency = 1
tab.AnchorPoint = Vector2.new(0.5, 0.5)
tab.Position = UDim2.fromOffset(W / 2, 8 + TAB_H / 2)
tab.Size = UDim2.fromOffset(TAB_W, TAB_H)
tab.ZIndex = 8
tab.Visible = false
local tabLip = sheetShadow:Clone()
tabLip.Name = "Lip"
tabLip.Position = UDim2.fromOffset(0, 6)
tabLip.Size = UDim2.fromScale(1, 1)
tabLip.ZIndex = 0
tabLip.Parent = tab
local tabSheet = sheet:Clone()
tabSheet.Position = UDim2.fromOffset(0, 0)
tabSheet.Size = UDim2.fromScale(1, 1)
tabSheet.ZIndex = 1
tabSheet.Parent = tab
local tabFlash = tabSheet:FindFirstChild("Flash")
local tabIcon = iconFrame:Clone()
tabIcon.Position = UDim2.fromOffset(24, TAB_H / 2)
local iconFit = tabIcon:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
iconFit.Scale = 0.72
iconFit.Parent = tabIcon
tabIcon.Parent = tab
local tabText = Instance.new("TextLabel")
tabText.Name = "Text"
tabText.BackgroundTransparency = 1
tabText.AnchorPoint = Vector2.new(0, 0.5)
tabText.Position = UDim2.fromOffset(46, TAB_H / 2)
tabText.Size = UDim2.fromOffset(80, 30)
tabText.FontFace = body.FontFace
tabText.Text = "QUESTS"
tabText.TextSize = 20
tabText.TextColor3 = WHITE
tabText.TextXAlignment = Enum.TextXAlignment.Left
tabText.ZIndex = 5
local tabStroke = Instance.new("UIStroke")
tabStroke.Thickness = 2.6
tabStroke.LineJoinMode = Enum.LineJoinMode.Bevel
tabStroke.Parent = tabText
tabText.Parent = tab
local showHover = pill(tab, TAB_W - 38, TAB_H / 2, 62, 26, "SHOW", 8)
pressable(tab, showHover)
local tabPop = Instance.new("UIScale")
tabPop.Name = "Pop"
tabPop.Parent = tab
tab.Parent = stage
local function popTab(amount: number)
	if not Feedback.reduced() then
		tabPop.Scale = amount
		TweenService:Create(tabPop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

-- (B, 2026-12-01, mobile UI audit Q1 + Q2) touch / small screens: HIDE and the folded tab get a 44 px tap height after the
-- Fit scale, the reward hint and the quest text a readable floor, and the Root grows to hold the HIDE button's bottom so the
-- HUD's top stack and the notices (NoticeText takes the Root's bottom) stay clear of it. The desktop keeps the base numbers.
local HIDE_ROOT_H = H + 14
local isTouch = false -- (A, 2026-12-13) the bonus quests' layout
local layoutKey = ""
-- (B, 2026-12-01, mobile UI round 2 R2-Q1) the strip's height: taller on touch, where the reward gets its own line under the bar
local curH = H
local bodyLimit = body:FindFirstChildOfClass("UITextSizeConstraint")
local hintLimit = hint:FindFirstChildOfClass("UITextSizeConstraint")
local function resizePill(hover: UIScale, cx: number, cy: number, w: number, h: number)
	local frame = hover.Parent :: Frame
	frame.Position = UDim2.fromOffset(cx, cy)
	frame.Size = UDim2.fromOffset(w, h)
	local face = frame:FindFirstChild("Face")
	local text = face and face:FindFirstChild("Text")
	if text and text:IsA("TextLabel") then
		text.TextSize = math.floor(h * 0.62)
	end
end
-- (B, 2026-12-19, phone UI) compact (a phone, Device.compact): HIDE goes inside the strip's right end as a chevron (CHEV_W
-- design px wide) beside the bar and the reward line, which stops short of it (B, 2026-12-19, phone UI review: the quest text
-- above keeps its full width), and the strip ends 6 px tighter under the reward
local CHEV_W = 56 -- (B, 2026-12-19, phone UI)
-- (B, 2026-12-19, phone icons; user: "the icons are still too big on mobile") a phone (touch + compact, autoPhone): the strip
-- at 80% of its scale (PHONE_SC: 0.464 on a 780 x 360 phone, 167 px wide; was 0.58, 209 px) and every text in a fixed screen
-- size, 11.5 px: the quest, the bar's number, the reward, the QUEST tag, a challenge's timer and the folded tab's word
-- (they were 8-10 px, or up to 21 px where TextScaled filled its box: a UITextSizeConstraint counts screen px, after the
-- Fit). The quest and the reward take as many lines as their translated texts need (the see-through measures below), so no
-- line is cut and a short quest makes a short strip. HIDE (the chevron) keeps a 44 x 44 px tap area, the folded tab 44 px
-- tall; the folded tab shows the quest's icon, QUESTS and a chevron pointing down (SHOW elsewhere). PC, gamepad, tablets:
-- unchanged.
local PHONE_SC = 0.8
local phoneLayout = false
local phoneTs = 25 -- the small texts' design size on a phone (applyTouchLayout sets it)
local bodyTs0, hintTs0, hintWrap0 = body.TextSize, hint.TextSize, hint.TextWrapped
-- a see-through copy of a label's text (translated like it), fixed size and wrapped in a tall box: its drawn height gives
-- the lines the text takes (applyTouchLayout sizes it)
local function measureOf(src: TextLabel, name: string): TextLabel
	local m = Instance.new("TextLabel")
	m.Name = name
	m.BackgroundTransparency = 1
	m.TextTransparency = 1
	m.FontFace = src.FontFace
	m.TextWrapped = true
	m.Text = src.Text
	m.Size = UDim2.fromOffset(W - 78, 150)
	m.Parent = root
	src:GetPropertyChangedSignal("Text"):Connect(function()
		m.Text = src.Text
	end)
	return m
end
local bodyMeasure = measureOf(body, "BodyMeasure")
local hintMeasure = measureOf(hint, "HintMeasure")
-- the lines a measure's text takes: its box is 6 lines tall, so 6 x its drawn text height over the box's (both in screen px:
-- any scale above cancels out)
local function measuredLines(m: TextLabel): number
	local ay = m.AbsoluteSize.Y
	if ay <= 0 or m.Text == "" then
		return 1
	end
	return math.clamp(math.floor(6 * m.TextBounds.Y / ay + 0.5), 1, 6)
end
local function applyTouchLayout(sc: number, touch: boolean, compact: boolean?, phone: boolean?) -- (B, 2026-12-19, phone UI: compact; phone icons: phone)
	-- (B, 2026-12-19, phone icons) a phone: the texts' design size for 11.5 screen px, and the lines the quest and the
	-- reward take (a bonus quest's reward chip: one line)
	local bts, sts = math.ceil(11.5 / sc), math.ceil(11.5 / sc)
	local n1, n2 = 1, 1
	if phone then
		bodyMeasure.TextSize = bts
		bodyMeasure.Size = UDim2.fromOffset(W - 78, 6 * bts)
		hintMeasure.TextSize = sts
		hintMeasure.Size = UDim2.fromOffset(W - BAR_X - CHEV_W - 6, 6 * sts)
		n1 = measuredLines(bodyMeasure)
		local qk = player:GetAttribute("QuestKind")
		local bonusNow = player:GetAttribute("QuestBonus") == true and (qk == "Max" or qk == "Challenge") -- (paint's test: the chip shows)
		n2 = if bonusNow then 1 else measuredLines(hintMeasure)
	end
	local key = (if touch then "t" else "d") .. (if compact then "c" else "") .. string.format("%.2f", sc) .. (if phone then string.format("p%d%d", n1, n2) else "") -- (B, 2026-12-19, phone UI: compact; phone icons: phone)
	if key == layoutKey then
		return
	end
	layoutKey = key
	isTouch = touch
	phoneLayout = phone == true -- (B, 2026-12-19, phone icons)
	phoneTs = sts
	-- (B, 2026-12-19, phone icons) a phone: the quest's lines start under the QUEST tag and the timer (both 36 tall from -14),
	-- the bar's row right under them, 14 px tall
	local bodyY = if phone then 23 else 14
	BAR_Y = if phone then bodyY + n1 * bts + 6 else 54
	BAR_H = if phone then math.max(24, math.ceil(13.5 / sc)) else 24
	bar.Position = UDim2.fromOffset(BAR_X, BAR_Y)
	barShadow.Position = UDim2.fromOffset(BAR_X, BAR_Y + 4)
	fill.Size = UDim2.fromOffset(math.max(BAR_H, fill.Size.X.Offset), BAR_H)
	-- the bar is shorter on touch so the reward ("+5 TOKENS") has room to read at 11 px
	BAR_W = if phone then W - BAR_X - CHEV_W - 10 elseif touch then 150 else 196 -- (B, 2026-12-19, phone icons: a phone's runs to the chevron)
	bar.Size = UDim2.fromOffset(BAR_W, BAR_H)
	barShadow.Size = UDim2.fromOffset(BAR_W, BAR_H)
	value.Position = UDim2.fromOffset(BAR_W / 2, BAR_H / 2)
	value.TextSize = if phone then sts elseif touch then 18 else 17 -- (B, 2026-12-19, phone icons: phone)
	-- (B, 2026-12-01, mobile UI round 2 R2-Q1) the text limits are in design units and the Fit scale shrinks them, so 11 drew
	-- about 8 px and the reward overlapped the quest text. On touch the reward gets its own line under the bar, at least
	-- 10.5 screen px tall, and the strip grows by that line. Desktop keeps the reward beside the bar, as before.
	-- (B, 2026-12-19, phone icons: measured in Studio, a UITextSizeConstraint counts screen px, after the Fit; a phone uses
	-- fixed sizes below instead)
	if touch then
		local hintH = math.max(24, math.ceil(15 / sc))
		hint.Position = UDim2.fromOffset(BAR_X, BAR_Y + BAR_H + 4)
		hint.Size = UDim2.fromOffset(W - BAR_X - 96, hintH) -- (stops short of the HIDE pill in the corner)
		curH = BAR_Y + BAR_H + 4 + hintH + 8
		if hintLimit then
			hintLimit.MinTextSize = math.ceil(10.5 / sc)
			hintLimit.MaxTextSize = math.max(16, math.ceil(10.5 / sc))
		end
	else
		hint.Position = UDim2.fromOffset(BAR_X + BAR_W + 8, BAR_Y)
		hint.Size = UDim2.fromOffset(W - (BAR_X + BAR_W + 8) - 10, BAR_H)
		curH = H
		if hintLimit then
			hintLimit.MinTextSize = 9
			hintLimit.MaxTextSize = 16
		end
	end
	-- (B, 2026-12-19, phone UI) compact: the reward line stops short of the chevron column, the strip 6 px tighter under it
	if touch and compact then
		hint.Size = UDim2.fromOffset(W - BAR_X - CHEV_W - 6, hint.Size.Y.Offset)
		curH -= 6
	end
	-- (B, 2026-12-19, phone icons) a phone: the reward's lines in a fixed 11.5 px, the strip 4 design px under them
	if phone then
		local hintH = n2 * sts + 2
		hint.Position = UDim2.fromOffset(BAR_X, BAR_Y + BAR_H + 3)
		hint.Size = UDim2.fromOffset(W - BAR_X - CHEV_W - 6, hintH)
		curH = BAR_Y + BAR_H + 3 + hintH + 4
		-- (B, 2026-12-19, phone icons; review) the touch floor above (ceil(10.5 / sc): 23 at 0.464) is a UITextSizeConstraint,
		-- which counts screen px and also lifts a fixed TextSize (measured in Studio): it drew the reward at 23 px in its
		-- 12 px box. A phone's floor is 11, under the fixed 11.5 px
		if hintLimit then
			hintLimit.MinTextSize = 11
		end
	end
	hint.TextScaled = not phone -- (B, 2026-12-19, phone icons)
	hint.TextWrapped = if phone then true else hintWrap0
	hint.TextSize = if phone then sts else hintTs0
	-- (B, 2026-12-19, phone UI review) the quest text keeps its full width on a phone too: narrowed to 234 the longest quests
	-- ("BUY THE INDUSTRIAL VACUUM AT THE TOOLS RACK") needed three lines at the 11 px floor and ran over the bar
	-- (B, 2026-12-19, phone icons) a phone: a fixed 11.5 px, the box as tall as its lines
	body.Size = UDim2.fromOffset(W - 78, if phone then n1 * bts + 4 else 37)
	body.Position = UDim2.fromOffset(66, bodyY)
	body.TextScaled = not phone
	body.TextSize = if phone then bts else bodyTs0
	for _, f in { sheet, sheetShadow } do
		f.Size = UDim2.fromOffset(W, curH)
	end
	if bodyLimit then
		bodyLimit.MinTextSize = if touch then 11 else 9
	end
	-- HIDE: a tap height of 44 px after the Fit scale, the pill grows with it
	local hideW = if touch then 104 else 98
	local hideH = if touch then math.max(46, math.ceil(44 / sc)) else 46
	hideButton.Position = UDim2.fromOffset(W - 34, curH + 8)
	hideButton.Size = UDim2.fromOffset(hideW, hideH)
	resizePill(hideHover, hideW / 2, hideH / 2, if touch then 84 else 70, if touch then 38 else 28)
	HIDE_ROOT_H = if touch then curH + 8 + math.ceil(hideH / 2) + 2 else H + 14
	-- (B, 2026-12-19, phone UI) compact: HIDE inside the strip's right end, a chevron pointing up (the strip folds up into its
	-- tab) on a tall pill, so nothing hangs under the strip and the Root ends at the lip as on PC. (B, 2026-12-19, phone UI
	-- review) the column runs beside the bar and the reward line only, from just under the quest text to the lip (80 design
	-- px: 46 px tall at a phone's 0.58), the pill on the sheet beside them, so the quest text above keeps its full width
	local hideFace = (hideHover.Parent :: Frame):FindFirstChild("Face")
	local hideText = hideFace and hideFace:FindFirstChild("Text")
	if touch and compact then
		local colTop = BAR_Y - 10 -- (B, 2026-12-19, phone UI review)
		-- (B, 2026-12-19, phone icons) a phone: the column at least 44 px tall and its tap area 44 px wide (see-through, it
		-- reaches past the sheet's right edge; the pill keeps its size)
		local tapW = CHEV_W
		if phone then
			colTop = math.min(colTop, curH + 14 - math.ceil(44 / sc))
			tapW = math.max(CHEV_W, math.ceil(44 / sc))
		end
		local colH = curH + 14 - colTop
		hideButton.Position = UDim2.fromOffset(W - CHEV_W / 2, colTop + colH / 2)
		hideButton.Size = UDim2.fromOffset(tapW, colH)
		resizePill(hideHover, tapW / 2, (BAR_Y + curH + 8) / 2 - colTop, CHEV_W - 14, math.min(56, curH - BAR_Y)) -- (B, 2026-12-19, phone UI review; phone icons: tapW)
		HIDE_ROOT_H = curH + 14
	end
	if hideText and hideText:IsA("TextLabel") then
		hideText.Text = if touch and compact then "<" else "HIDE"
		hideText.Rotation = if touch and compact then 90 else 0 -- ("<" turned a quarter clockwise points up)
		if touch and compact then
			hideText.TextSize = 34
		end
	end
	-- (B, 2026-12-19, phone icons) a phone: the QUEST tag's word and a challenge's timer at 11.5 px (applyBonus sizes the tag)
	if stepText then
		stepText.TextSize = if phone then sts else 17
	end
	if stepTag then
		stepTag.Position = UDim2.fromOffset(-10, if phone then -14 else -12)
	end
	timer.Position = UDim2.fromOffset(W - 8, if phone then -14 else -12)
	timer.Size = if phone then UDim2.fromOffset(sts + 64, sts + 11) else UDim2.fromOffset(82, 28)
	timerIcon.Size = if phone then UDim2.fromOffset(sts - 1, sts - 1) else UDim2.fromOffset(20, 20)
	timerText.Position = UDim2.new(0, if phone then sts + 3 else 24, 0.5, 0)
	timerText.Size = UDim2.new(1, if phone then -(sts + 6) else -27, 1, 0)
	timerText.TextSize = if phone then sts else 17
	-- a bonus quest's reward chip on a phone: one line of 11-12 px (paintBonus shows the boost only)
	local r1Limit = chipR1:FindFirstChildOfClass("UITextSizeConstraint")
	if r1Limit then
		r1Limit.MinTextSize = if phone then 11 else 8
		r1Limit.MaxTextSize = if phone then 12 else 16
	end
	-- the folded tab: the same 44 px, a wider tab for the bigger SHOW pill and text
	-- (B, 2026-12-19, phone icons) a phone: QUESTS at 11.5 px and a chevron pointing down for SHOW (the open strip's chevron
	-- points up), the tab only as wide as they need (210 design px: 97 px; was 137 px); the whole tab stays the tap area
	TAB_W = if phone then 46 + 104 + 8 + (CHEV_W - 14) + 10 elseif touch then 236 else 196
	TAB_H = if touch then math.max(42, math.ceil(44 / sc)) else 42
	TAB_ROOT_H = 8 + TAB_H + 6
	tab.Position = UDim2.fromOffset(W / 2, 8 + TAB_H / 2)
	tab.Size = UDim2.fromOffset(TAB_W, TAB_H)
	tabIcon.Position = UDim2.fromOffset(24, TAB_H / 2)
	tabText.Position = UDim2.fromOffset(46, TAB_H / 2)
	tabText.Size = if phone then UDim2.fromOffset(104, math.ceil(sts * 1.4)) elseif touch then UDim2.fromOffset(110, 34) else UDim2.fromOffset(80, 30)
	tabText.TextSize = if phone then sts elseif touch then 22 else 20
	if phone then
		resizePill(showHover, TAB_W - 10 - (CHEV_W - 14) / 2, TAB_H / 2, CHEV_W - 14, 56)
	else
		resizePill(showHover, TAB_W - (if touch then 50 else 38), TAB_H / 2, if touch then 84 else 62, if touch then 38 else 26)
	end
	local showFace = (showHover.Parent :: Frame):FindFirstChild("Face")
	local showText = showFace and showFace:FindFirstChild("Text")
	if showText and showText:IsA("TextLabel") then
		showText.Text = if phone then "<" else "SHOW"
		showText.Rotation = if phone then -90 else 0 -- ("<" turned a quarter anticlockwise points down)
	end
end

-- (A, 2026-12-13) a bonus quest's layout: the pink tab, and the reward chip in place of the reward line (desktop: beside a
-- shorter bar, on two lines; touch: on the reward's own line under the bar, one line)
local bonusKey = ""
local function applyBonus(on: boolean)
	local key = layoutKey .. (if on then "b" else "n")
	if key == bonusKey then
		return
	end
	bonusKey = key
	if not isTouch then
		BAR_W = if on then 170 else 196
		bar.Size = UDim2.fromOffset(BAR_W, BAR_H)
		barShadow.Size = UDim2.fromOffset(BAR_W, BAR_H)
		value.Position = UDim2.fromOffset(BAR_W / 2, BAR_H / 2)
		hint.Position = UDim2.fromOffset(BAR_X + BAR_W + 8, BAR_Y)
		hint.Size = UDim2.fromOffset(W - (BAR_X + BAR_W + 8) - 10, BAR_H)
		local x = BAR_X + BAR_W + 6
		chip.Position = UDim2.fromOffset(x, BAR_Y + BAR_H / 2)
		chip.Size = UDim2.fromOffset(W - x - 6, 36)
		chipR1.Position = UDim2.fromOffset(29, 0)
		chipR1.Size = UDim2.new(1, -29, 0, 20)
		chipR2.Position = UDim2.fromOffset(29, 20)
		chipR2.Size = UDim2.new(1, -29, 0, 15)
		chipR2.Visible = true
	else
		chip.Position = UDim2.fromOffset(hint.Position.X.Offset, hint.Position.Y.Offset + hint.Size.Y.Offset / 2)
		chip.Size = UDim2.fromOffset(hint.Size.X.Offset, hint.Size.Y.Offset)
		chipR1.Position = UDim2.fromOffset(29, 0)
		chipR1.Size = UDim2.new(1, -29, 1, 0)
		chipR2.Visible = false
	end
	hint.Visible = not on
	chip.Visible = on
	if stepTag and stepText then
		local tw = if phoneLayout then (if on then 232 else 128) else (if on then 150 else 84) -- (B, 2026-12-19, phone icons: the tag holds its 11.5 px word)
		local th = if phoneLayout then phoneTs + 11 else 28
		stepTag.Size = UDim2.fromOffset(tw, th)
		stepText.Position = UDim2.fromOffset(tw / 2, th / 2 - 1)
		stepText.RichText = on
		stepText.Text = if on then '<font color="#FFF36B">★</font> ' .. string.upper(Config.Text.Bonus or "BONUS QUEST") else "QUEST"
		if stepGrad and stepColor then
			stepGrad.Color = if on then ColorSequence.new(PINK[1], PINK[2]) else stepColor
		end
	end
	if stepShine then
		(stepShine.Parent :: Frame).Visible = on
	end
end

-- the tutorial's jingle for a finished quest (licensed, TutorialConfig.Sounds), softer here
local jingle: Sound? = nil
do
	local def = TutorialConfig.Sounds and TutorialConfig.Sounds.Done
	if def then
		local s = Instance.new("Sound")
		s.Name = "WH_QuestDone"
		s.SoundId = def.Id
		s.Volume = def.Volume * 0.55
		local group = SoundService:FindFirstChild("SFX")
		if group and group:IsA("SoundGroup") then
			s.SoundGroup = group
		end
		s.Parent = SoundService
		jingle = s
	end
end

local ICON: { [string]: { string | boolean } } = {
	Tool = { "handTool", false }, Bag = { "bag", false }, Weapon = { "gear", false }, Upgrade = { "upgrade", false },
	BagLevel = { "bagUpgrade", true }, Vault = { "vault", false },
	Earn = { "token", false }, Fill = { "bag", false }, Burn = { "fire", false }, Collect = { "gem", false },
	MaxTool = { "upgrade", false }, MaxLine = { "upgrade", false }, FillTimed = { "bag", false }, GoldTimed = { "gem", false }, -- (A, 2026-12-13)
}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: the ladder's CAPACITY step (QuestSub "Capacity",
-- Systems/QuestSystem) shows the CAPACITY rows' icon
if Config.RackV2 == true then
	ICON.Capacity = { "bag", false }
end

local function num(name: string): number
	local v = player:GetAttribute(name)
	return if typeof(v) == "number" then v else 0
end
local function str(name: string): string
	local v = player:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end
local function fmt(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- (A, 2026-12-13) a bonus quest's chip and timer
-- "2X TOKENS FOR 2 MIN" -> "2X TOKENS", "FOR 2 MIN"
local function splitReward(t: string): (string, string)
	local a, b = string.match(t, "^(.-) (FOR .+)$")
	return a or t, b or ""
end
local function chipArt(kind: string)
	local tb = TBC[kind]
	local image = if tb then icons:GetAttribute(tb.Art) else nil
	chipIcon.Image = if typeof(image) == "string" then image else ""
end
local lastLeft = -1
local function paintBonus(on: boolean, kind: string)
	if on then
		chipArt(str("QuestBoostKind"))
		local r1, r2 = splitReward(string.upper(str("QuestReward")))
		chipR1.Text = if isTouch and r2 ~= "" and not phoneLayout then r1 .. " " .. r2 else r1 -- (B, 2026-12-19, phone icons: a phone's one 11 px line, the boost only)
		chipR2.Text = r2
		chipR1.TextColor3 = Color3.fromHex("FFE600")
	end
	local left = player:GetAttribute("QuestLeft")
	local timed = on and kind == "Challenge" and typeof(left) == "number" and left >= 0
	timer.Visible = timed
	if timed then
		local s = math.max(0, math.floor(left :: number))
		timerText.Text = string.format("%d:%02d", s // 60, s % 60)
		local red = s <= (SPC.Red or 30)
		timer.BackgroundColor3 = if red then RED else GOLD_HINT
		timerIn.BackgroundColor3 = if red then Color3.fromHex("3A0612") else Color3.fromHex("160628")
		timerText.TextColor3 = if red then Color3.fromHex("FF6A6A") else GOLD_HINT
		timerRed = red
		if s > 0 and s <= 10 and lastLeft > s and not hidden then
			Feedback.play("QuestTick", { speed = 1.3 })
		end
		lastLeft = s
	else
		timerRed = false
		lastLeft = -1
	end
end

-- (B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar; user: "synca la percentuale di burn bruciato delle quest con
-- quello del looted") the vault quest shows the HUD's LOOTED number: Shared/LootedDisplay of 1 - VaultSpots / TotalSpots,
-- the highest this heist, 99 while anything is left, started over like HUD refreshMountain (new TotalSpots, full vault, a
-- big drop). Kept on every VaultSpots change, so the highest value matches the HUD's. Was BurnedSpots / TotalSpots.
local LootedDisplay = require(Shared:WaitForChild("LootedDisplay")) :: any
local lootBest, lootReal, lootTotal = 0, 0, -1
local function lootedPct(): number
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	local total = if loop then loop:GetAttribute("TotalSpots") else nil
	local left = if loop then loop:GetAttribute("VaultSpots") else nil
	if typeof(total) ~= "number" or typeof(left) ~= "number" or total <= 0 then
		return 0
	end
	left = math.clamp(left, 0, total)
	local real = 1 - left / total
	if total ~= lootTotal or left >= total or real < lootReal - 0.2 then
		lootTotal, lootBest = total, 0
	end
	lootReal = real
	local shown = math.max(lootBest, LootedDisplay.Percent(real))
	if shown >= 100 and left > 0 then
		shown = 99
	end
	lootBest = shown
	return shown
end
task.spawn(function()
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	while not loop do -- (the server makes it when the heist starts; no infinite-yield warning meanwhile)
		ReplicatedStorage.ChildAdded:Wait()
		loop = ReplicatedStorage:FindFirstChild("LoopState")
	end
	for _, name in { "VaultSpots", "TotalSpots" } do
		loop:GetAttributeChangedSignal(name):Connect(lootedPct)
	end
	lootedPct()
end)

local function visible(): boolean
	local tut = player:GetAttribute("TutStep")
	return str("QuestKind") ~= "" and player:GetAttribute("InGame") == true and player:GetAttribute("InMenu") ~= true
		and player:GetAttribute("InCutscene") ~= true and player:GetAttribute("Eliminated") ~= true
		and not (typeof(tut) == "number" and tut > 0)
end

local function setIcon(key: string)
	local ic = ICON[key] or ICON.Tool
	local image = icons:GetAttribute(ic[1] :: string)
	if typeof(image) ~= "string" then
		return
	end
	for _, holder in { iconFrame, tabIcon } do -- (the folded tab shows the same icon)
		for _, img in holder:GetChildren() do
			if img:IsA("ImageLabel") then
				img.Image = image
				if img.Name == "Ink" then
					img.Visible = not (ic[2] == true) or img.Position.Y.Offset >= 3 -- thin art: only the soft shadow copy
				end
			end
		end
	end
end

local function setBar(frac: number, text: string)
	frac = math.clamp(frac, 0, 1)
	fill.Visible = frac > 0
	TweenService:Create(fill, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(math.max(BAR_H, math.floor(frac * BAR_W + 0.5)), BAR_H) }):Play()
	value.Text = text
end

local function bounce(amount: number)
	if pop and not Feedback.reduced() then
		pop.Scale = amount
		TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end
local function flashSheet(strength: number, color: Color3?)
	flash.BackgroundColor3 = color or LIME -- (A, 2026-12-13: pink / red for the bonus quests)
	flash.BackgroundTransparency = 1 - strength
	TweenService:Create(flash, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
end

local doneUntil = 0
local shownKey = ""
-- (A, 2026-12-03, record A-2026-12-03-four-adjustments; user picked "quest progress tick") a soft tick each time the bar
-- passes a new tenth of the same quest, a little higher toward the end; once per tenth (the best reached), never on a
-- new quest's first paint, never while folded. The completion keeps its own chime.
local tickKey = ""
local tickBest = 0
-- (B, 2026-12-19, phone UI) the staggered heist start on a small screen (paint)
local QUEST_DELAY = 1.5
local wasInGame, startArmed, startHold = false, false, 0
-- (B, 2026-12-19, phone UI; user: "unplayable on phones, too full"; the strip was 8.6% of a 780 x 360 screen) a phone (touch
-- + Device.compact) folded the strip into its QUESTS tab by itself (OFF since 2026-12-20: AUTO_FOLD below; the rest of
-- this note is how it worked): AUTO_IDLE s after it shows or last changed; a change (a
-- new quest, the bar passing a new tenth, QUEST COMPLETE!, TIME'S UP!) opens a folded strip for AUTO_PEEK s, a tap on the
-- tab opens it (until HIDE since 12-20, below). A fold with HIDE stays the player's (hidden): only SHOW opens it, as before. It never folds by
-- itself in the first heist's tutorial (TutStep > 0, the tutorial panel or its banner up), on the first quest after the
-- tutorial in this session (it is the tutorial's guidance then) or while QUEST COMPLETE! / TIME'S UP! shows. The PC, the
-- gamepad and tablets keep the strip as it was (open until HIDE).
-- (B, 2026-12-20, record B-2026-12-20-quest-stay-open; user: "se uno apre le quest rimangano aperte e se vuole richiuderle
-- le richiude lui da solo con il tasto nascondi") a strip the PLAYER opened from its tab (folded by itself or with HIDE)
-- stays open until the player taps HIDE (the chevron): manualOpen. The fold by itself (a heist's start, a new quest, a new
-- tenth) applies only until the player's first tap on the tab: from then on, for the rest of the session (across matches,
-- like `hidden`), the strip is either open until HIDE or hidden until the tab. AUTO_MANUAL no longer has an effect.
local AUTO_IDLE, AUTO_PEEK, AUTO_MANUAL = 6, 4, 8
local manualOpen = false -- (B, 2026-12-20) the player opened the strip from its tab: no fold by itself until HIDE
-- (B, 2026-12-20, later; record B-2026-12-20-quest-open-buff-small; user: "le quest lasciale aperte di default poi se uno le
-- vuole chiudere le chiude, sempre da mobile") a phone's strip no longer folds by itself at all: open by default, closed only
-- with HIDE (the chevron), reopened with its tab, as on the PC. The fold machinery above stays, switched off here.
local AUTO_FOLD = false
local autoFolded = false
local autoUntil = 0 -- (os.clock) the strip stays open until then
local autoKey, autoStep = "", -1
local tutGuidePending = false -- the tutorial just ended: the next quest shown is its guidance
local tutGuideKey: string? = nil
local lastTut: any = player:GetAttribute("TutStep")
player:GetAttributeChangedSignal("TutStep"):Connect(function()
	local t = player:GetAttribute("TutStep")
	if typeof(lastTut) == "number" and lastTut > 0 and not (typeof(t) == "number" and t > 0) then
		tutGuidePending = true
	end
	lastTut = t
end)
local function autoPhone(): boolean
	return Device.input() == "touch" and Device.compact()
end
-- the fold drawn: only the tab, and the Root shrinks to it so the HUD's top stack moves up under it
local function applyFold()
	local folded = hidden or autoFolded
	strip.Visible = not folded
	tab.Visible = folded
	local rootH = if folded then TAB_ROOT_H else HIDE_ROOT_H -- (B, 2026-12-01, mobile UI audit Q2: the Root holds the HIDE button's bottom on touch)
	if root.Size.Y.Offset ~= rootH then
		root.Size = UDim2.fromOffset(W, rootH)
	end
end
local function autoHeld(): boolean
	local tut = player:GetAttribute("TutStep")
	if typeof(tut) == "number" and tut > 0 then
		return true
	end
	local tg = playerGui:FindFirstChild("WH_Tutorial") -- (TutorialClient: on while its panel or its banner shows)
	if tg and tg:IsA("ScreenGui") and tg.Enabled then
		return true
	end
	return tutGuidePending or tutGuideKey ~= nil or os.clock() < doneUntil
end
-- opens a strip folded by itself and keeps it open at least `seconds`
local function autoWake(seconds: number)
	autoUntil = math.max(autoUntil, os.clock() + seconds)
	if autoFolded then
		autoFolded = false
		applyFold()
		if not hidden then
			bounce(0.9)
		end
	end
end
local function autoUpdate(show: boolean)
	local fold = autoFolded
	if hidden or not autoPhone() then
		fold = false
	elseif manualOpen or not AUTO_FOLD then
		fold = false -- (B, 2026-12-20) the player opened it: it stays until HIDE; (later) no fold by itself on a phone at all
	elseif autoHeld() then
		fold = false
		autoUntil = math.max(autoUntil, os.clock() + AUTO_PEEK)
	elseif show and not fold and os.clock() >= autoUntil then
		fold = true
	end
	if fold ~= autoFolded then
		autoFolded = fold
		if fold then
			popTab(0.85)
		end
	end
	applyFold()
end
-- a new quest or the bar's new tenth (paint): a folded strip opens for AUTO_PEEK s, an open one stays AUTO_IDLE s from now;
-- (B, 2026-12-19, phone UI) review: the tenth is the best reached on this quest (the tick's tickBest rule): tokens spent
-- and earned back past a tenth already shown do not open the strip again (it popped open and bounced after each purchase)
local function autoChange(key: string, step: number)
	if tutGuidePending then
		tutGuidePending = false
		tutGuideKey = key
	elseif tutGuideKey ~= nil and key ~= tutGuideKey then
		tutGuideKey = nil
	end
	if key ~= autoKey or step > autoStep then
		autoKey, autoStep = key, step
		autoWake(if autoFolded then AUTO_PEEK else AUTO_IDLE)
	end
end
-- a tap on the tab: open (a fold with HIDE is opened by setHidden); (B, 2026-12-20) it stays open until HIDE (manualOpen)
local function autoTap()
	manualOpen = true
	autoUntil = os.clock() + AUTO_MANUAL
	if autoFolded then
		autoFolded = false
		Feedback.play("Open")
		applyFold()
		bounce(0.9)
	end
end
-- (A, 2026-12-22, live error "missing argument #3") the kind each QuestSub goes with. QuestSystem sets QuestSub first and
-- QuestKind last, so for a moment the new sub is read with the old kind ("Buy" with "MaxLine", whose text has two %s)
local SUB_KIND: { [string]: string } = {
	Tool = "Buy", Bag = "Buy", Weapon = "Buy", Upgrade = "Buy", BagLevel = "Buy", Capacity = "Buy", Vault = "Vault",
	Earn = "Grind", Fill = "Grind", Burn = "Grind", Collect = "Grind", FillTimed = "Challenge", GoldTimed = "Challenge",
	MaxTool = "Max", MaxLine = "Max",
}
local pairSince: number? = nil
local function paint()
	-- (Agent A, 2026-11-24, HUD layout) the strip sits at the top centre, where the BURN THE VAULT bar was
	root.AnchorPoint = Vector2.new(0.5, 0)
	root.Position = if Device.compact() then UDim2.new(0.5, 0, 0, 8) else UDim2.new(0.5, 0, 0, 16)
	-- the tutorial panel's screen fit (FolkStudUI.live sets it on that panel; this copy is fitted here)
	local fit = root:FindFirstChild("Fit")
	local sc = Device.hudScale() * 1.12 -- (a little over the tutorial's scale: the strip is small, its text must stay readable)
	-- (B, 2026-12-19, phone UI) a small screen: no x1.12, and at most 210 px wide (W = 360 design px)
	local compact = Device.compact()
	if compact then
		sc = math.min(Device.hudScale() * (if autoPhone() then PHONE_SC else 1), 210 / W) -- (B, 2026-12-19, phone icons: 80% on a phone)
	end
	if fit and fit:IsA("UIScale") then
		if fit.Scale ~= sc then
			fit.Scale = sc
		end
	end
	applyTouchLayout(sc, Device.input() == "touch" or compact, compact, autoPhone()) -- (B, 2026-12-01, mobile UI audit Q1; B, 2026-12-19, phone UI: compact)
	local show = visible()
	-- (B, 2026-12-19, phone UI) a small screen's heist start comes in steps: the strip shows QUEST_DELAY s after it first could
	-- this heist (InGame came on: after the intro, the tutorial or a menu), not in the same second as the rest of the HUD
	local inGame = player:GetAttribute("InGame") == true
	if inGame ~= wasInGame then
		wasInGame = inGame
		startArmed = inGame
	end
	if show and startArmed then
		startArmed = false
		-- (B, 2026-12-19, phone UI) a new heist starts with the strip open (auto-fold above)
		autoFolded = false
		autoUntil = os.clock() + (if compact then QUEST_DELAY else 0) + AUTO_IDLE
		tutGuideKey = nil
		if compact then
			startHold = os.clock() + QUEST_DELAY
			task.delay(QUEST_DELAY + 0.05, paint)
		end
	end
	if show and os.clock() < startHold then
		show = false
	end
	gui.Enabled = show
	stage.Visible = show
	-- folded (HIDE): only the tab, and the Root shrinks to it so the HUD's top stack moves up under it
	-- (B, 2026-12-19, phone UI) or folded by itself on a phone: autoUpdate decides, applyFold draws it
	autoUpdate(show)
	if not show or os.clock() < doneUntil then
		return -- (QUEST COMPLETE! stays a moment)
	end
	local kind, sub = str("QuestKind"), str("QuestSub")
	if (SUB_KIND[sub] or kind) ~= kind then
		-- (half-replicated quest: the strip keeps the last one and QuestKind's own change repaints it; still apart after
		-- 1 s, the sub decides, so the strip never stays on an old quest)
		pairSince = pairSince or os.clock()
		if os.clock() - pairSince < 1 then
			return
		end
		kind = SUB_KIND[sub]
	else
		pairSince = nil
	end
	local text, countText = "", ""
	local count, need = 0, 0
	-- (A, 2026-12-13) a bonus quest: the pink tab, the boost's chip, a challenge's timer
	local bonus = player:GetAttribute("QuestBonus") == true and (kind == "Max" or kind == "Challenge")
	applyBonus(bonus)
	paintBonus(bonus, kind)
	if kind == "Vault" then
		-- (B, 2026-12-07) the HUD's LOOTED number (lootedPct above); was BurnedSpots / TotalSpots
		need = num("QuestShare")
		count = math.min(lootedPct(), need)
		text = string.format(Config.Text.Vault, need)
		countText = string.format("%d%%/%d%%", count, need)
	elseif kind == "Grind" or kind == "Challenge" then
		need = math.max(1, num("QuestNeed"))
		count = math.min(num("QuestCount"), need)
		text = if sub == "FillTimed" and need == 1 and Config.Text.FillTimedOne then Config.Text.FillTimedOne else string.format(Config.Text[sub] or "%s", fmt(need))
		countText = string.format("%s/%s", fmt(count), fmt(need))
	elseif kind == "Max" then -- (A, 2026-12-13) MAX YOUR TOOL: levels bought on its lines
		need = math.max(1, num("QuestNeed"))
		count = math.min(num("QuestCount"), need)
		text = if sub == "MaxLine" then string.format(Config.Text.MaxLine, str("QuestLine"), str("QuestName")) else string.format(Config.Text.MaxTool, str("QuestName"))
		-- (independent review) its upgrades are bought with the tool in hand: say so while another one is equipped
		local qt = string.match(str("QuestMaxTool"), "^[^:]+")
		if qt and str("Tool") ~= qt and Config.Text.MaxEquip then
			text = string.format(Config.Text.MaxEquip, str("QuestName"))
		end
		local unit = if sub == "MaxLine" then Config.Text.MaxLineUnit else Config.Text.MaxUnit
		countText = if BAR_W >= 160 and not phoneLayout then string.format("%s/%s %s", fmt(count), fmt(need), unit) else string.format("%s/%s", fmt(count), fmt(need)) -- (B, 2026-12-19, phone icons: no unit on a phone, it ran past the bar)
	else
		text = string.format(Config.Text[sub] or "Buy the %s", str("QuestName"))
		need = math.max(1, num("QuestCost"))
		count = math.min(num("Tokens"), need)
		countText = string.format("%s/%s", fmt(count), fmt(need))
		-- (2026-11-22) no "(press Q)": the rail's Q badge says it
	end
	body.Text = string.upper(text)
	body.TextColor3 = WHITE
	-- (B, 2026-12-05, five-item list) no second "+": a boost reward already reads "+4% WALK SPEED" (it showed "++4%")
	local rewardText = string.upper(str("QuestReward"))
	hint.Text = if string.sub(rewardText, 1, 1) == "+" then rewardText else "+" .. rewardText
	setIcon(if kind == "Vault" then "Vault" else sub)
	setBar(count / need, countText)
	-- a new quest: a small bounce and flash of the strip (no camera move)
	local key = kind .. ":" .. sub .. ":" .. tostring(num("QuestNo"))
	local step = math.clamp(math.floor(count / need * 10 + 1e-6), 0, 10)
	if key ~= tickKey then
		tickKey = key
		tickBest = step
	elseif step > tickBest then
		tickBest = step
		if step < 10 and not hidden then
			Feedback.play("QuestTick", { speed = 1 + 0.035 * step })
		end
	end
	autoChange(key, step) -- (B, 2026-12-19, phone UI) a new quest or a new tenth opens a strip folded by itself
	if key ~= shownKey then
		local first = shownKey == ""
		shownKey = key
		if not first and not hidden then
			bounce(0.9)
			if bonus then -- (A, 2026-12-13) a bonus quest comes in pink, its chip pops, a ding
				flashSheet(0.45, PINK[1])
				Feedback.pop(chipPop, 0.3)
				Feedback.play("Milestone", { volume = 0.5 })
			else
				flashSheet(0.35)
			end
		end
	end
end

for _, name in { "QuestKind", "QuestSub", "QuestName", "QuestCost", "QuestShare", "QuestCount", "QuestNeed", "QuestReward", "QuestNo",
	"Tokens", "InGame", "InMenu", "InCutscene", "Eliminated", "TutStep", "QuestBonus", "QuestBoostKind", "QuestBoostMult", "QuestLeft", "QuestLine", "QuestMaxTool", "Tool" } do
	player:GetAttributeChangedSignal(name):Connect(paint)
end
Device.Changed:Connect(paint)
-- (B, 2026-12-19, phone icons) a phone's strip follows its texts' lines: the measures redraw once a text (or its translation) changes
for _, m in { bodyMeasure, hintMeasure } do
	for _, prop in { "TextBounds", "AbsoluteSize" } do -- (a property set is read back a frame later)
		m:GetPropertyChangedSignal(prop):Connect(function()
			if autoPhone() then
				paint()
			end
		end)
	end
end
task.spawn(function()
	while true do
		task.wait(0.5)
		paint() -- (the vault's share comes from the shared state)
	end
end)
-- (A, 2026-12-13) a challenge's timer pulses while red; the BONUS tab's shine sweeps across it now and then
RunService.RenderStepped:Connect(function()
	if timerRed and timer.Visible and not Feedback.reduced() then
		timerPop.Scale = 1 + 0.07 * math.max(0, math.sin(os.clock() * 2 * math.pi))
	elseif timerPop.Scale ~= 1 then
		timerPop.Scale = 1
	end
end)
task.spawn(function()
	while true do
		task.wait(2.6)
		local sh = stepShine
		if sh and (sh.Parent :: Frame).Visible and gui.Enabled and not hidden and not Feedback.reduced() then
			sh.Offset = Vector2.new(-1, 0)
			TweenService:Create(sh, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { Offset = Vector2.new(1, 0) }):Play()
		end
	end
end)

local function playJingle()
	-- -- (A, 2026-11-29 sound pass) a finished quest is a short chime + ching now; the full jackpot jingle is kept for real jackpots
	Feedback.play("Success")
	Feedback.play("Ching", { speed = 1.15 })
end

-- HIDE folds the strip into the tab, the tab (SHOW) opens it again
local function setHidden(v: boolean)
	if hidden == v then
		return
	end
	hidden = v
	if v then
		manualOpen = false -- (B, 2026-12-20) the player closed it (hidden now: only the tab opens it, and that sets manualOpen again)
	end
	for _, hover in { hideHover, showHover } do
		TweenService:Create(hover, TweenInfo.new(0), { Scale = 1 }):Play() -- (a tap leaves no hover behind)
	end
	Feedback.play(if v then "Close" else "Open")
	paint()
	if v then
		popTab(0.85)
	else
		bounce(0.9)
	end
end
hideButton.Activated:Connect(function()
	setHidden(true)
end)
tab.Activated:Connect(function()
	autoTap() -- (B, 2026-12-19, phone UI) open on a phone, folded by itself or with HIDE; (B, 2026-12-20) until HIDE
	setHidden(false)
end)

-- a finished quest: the strip itself turns lime, QUEST COMPLETE! and the reward, then the next quest
local function showDone(rewardText: string, boostKind: string?)
	-- (B, 2026-12-19, phone UI) the staggered heist start (paint's startHold, set on a small screen only): QUEST COMPLETE!
	-- (the strip, or the folded tab's flash and jingle) waits for the strip's own turn instead of showing it early
	local holdLeft = startHold - os.clock()
	if holdLeft > 0 then
		task.delay(holdLeft + 0.05, showDone, rewardText, boostKind)
		return
	end
	if hidden then
		-- (user 2026-11-26: quests folded with HIDE stay folded) only the tab flashes lime, with the jingle
		if visible() then
			if tabFlash and tabFlash:IsA("Frame") then
				tabFlash.BackgroundTransparency = 0.35
				TweenService:Create(tabFlash, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
			end
			popTab(0.85)
			playJingle()
		end
		return
	end
	doneUntil = os.clock() + 2.2
	if not visible() then
		return
	end
	gui.Enabled = true
	stage.Visible = true
	autoWake(AUTO_PEEK) -- (B, 2026-12-19, phone UI) a strip folded by itself opens for QUEST COMPLETE!
	body.Text = Config.Text.Done
	body.TextColor3 = LIME
	hint.Text = rewardText
	-- (A, 2026-12-13) a bonus quest's boost: its chip says what was won ("2X TOKENS / FOR 2 MIN!"), with coins
	applyBonus(boostKind ~= nil and TBC[boostKind] ~= nil) -- (independent review: a plain reward shown in the bonus layout went unseen)
	if boostKind and TBC[boostKind] then
		chipArt(boostKind)
		local r1, r2 = splitReward(string.upper(rewardText))
		chipR1.Text = if phoneLayout and r2 ~= "" then r1 .. "!" elseif isTouch and r2 ~= "" then r1 .. " " .. r2 .. "!" else r1 -- (B, 2026-12-19, phone icons: phone)
		chipR2.Text = if r2 ~= "" then r2 .. "!" else ""
		chipR1.TextColor3 = LIME
		timer.Visible = false
		timerRed = false
		Feedback.pop(chipPop, 0.45)
		Feedback.play("Cascade", { volume = 0.7 })
	end
	setBar(1, "DONE")
	bounce(0.85)
	flashSheet(0.6)
	playJingle()
	task.delay(2.25, function()
		if os.clock() >= doneUntil then
			shownKey = "" -- (the next quest comes in quietly: the finish already flashed)
			paint()
		end
	end)
end
-- (A, 2026-12-13) a timed challenge out of time: the strip shakes and flashes red with TIME'S UP! for a moment
local function showFail(text: string)
	if not visible() then
		return
	end
	if hidden then
		popTab(0.85)
		Feedback.play("Refuse")
		return
	end
	doneUntil = os.clock() + 1.6
	autoWake(AUTO_PEEK) -- (B, 2026-12-19, phone UI) a strip folded by itself opens for TIME'S UP!
	body.Text = string.upper(text)
	body.TextColor3 = Color3.fromHex("FFB0B0")
	setBar(0, "0/" .. fmt(math.max(1, num("QuestNeed"))))
	flashSheet(0.5, RED)
	Feedback.shake(strip, 6)
	Feedback.play("Refuse")
	task.delay(1.65, function()
		if os.clock() >= doneUntil then
			paint()
		end
	end)
end
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Quests", 60)
	if remote and remote:IsA("RemoteEvent") then
		remote.OnClientEvent:Connect(function(what: unknown, rewardText: unknown, boostKind: unknown)
			if what == "Done" then
				-- (A, 2026-12-15, record A-2026-12-15-popup-pacing) the notice that came with it first (the purchase): QUEST
				-- COMPLETE! a beat later, once that notice has shown 0.9 s (Shared/PromptGate), and the next quest behind it
				local text = if typeof(rewardText) == "string" then rewardText else ""
				local boost = if typeof(boostKind) == "string" then boostKind else nil
				local gate = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any
				doneUntil = math.max(doneUntil, os.clock() + 1.2)
				task.delay(0.15, function()
					local wait = 0.9 - gate.sinceNotice()
					if wait > 0 then
						task.wait(wait)
					end
					showDone(text, boost)
				end)
			elseif what == "Fail" then -- (A, 2026-12-13)
				showFail(if typeof(rewardText) == "string" then rewardText else "")
			end
		end)
	end
end)

-- ===== the gold outline on a rack's item (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest) =====
-- User: once the next tool or bag of the quest can be bought, "evidenziare tramite outline anche quelli"; then "e anche il
-- best buy deve essere sempre evidenziato anche se non si hanno abbastanza soldi". One gold outline seen through walls
-- that breathes, on a rack pad's item (the pad's DisplayModel):
-- - the quest's tool or bag while the strip shows its "Buy" quest (not folded with HIDE) and the tokens pay it;
-- - otherwise the BEST BUY (attribute BestBuy, Shared/Advisor) when a rack sells it (a tool, bag or weapon): full while
--   the tokens pay it, in ItemOutline.Locked (paler, fainter) while they do not. An upgrade's BEST BUY stays marked in
--   the Upgrade window only.
-- Not in the tutorial (it has its own guide), cutscenes or once out. While the tokens pay the quest's item it is also the
-- BEST BUY (QuestSystem), so the two meet on one item.
local Advisor = require(Shared:WaitForChild("Advisor")) :: any
local IO = Config.ItemOutline
local LOCK = IO.Locked
local RACKS: { [string]: { string } } = { Tool = { "ToolRack", "ToolId" }, Bag = { "BagRack", "BagId" }, Weapon = { "ArmoryRack", "WeaponId" } }
if Config.RackV2 == true then
	RACKS.Bag = nil -- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RackV2: no bag rack to outline
end
local itemHL = Instance.new("Highlight")
itemHL.Name = "WH_QuestItemOutline"
itemHL.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
itemHL.FillColor = IO.Color
itemHL.OutlineColor = IO.Color
itemHL.FillTransparency = 1
itemHL.OutlineTransparency = 1
itemHL.Enabled = false
local itemKey = ""
local itemModel: Instance? = nil
local itemLook = 0
local itemAlpha = 0
local itemPay = 0
local bestKey, bestCost, bestLook = "", math.huge, 0
-- the DisplayModel on the pad selling it ("Kind:Id")
local function findItem(key: string): Instance?
	local kind, id = string.match(key, "^(%a+):([^:]+)")
	local rack = if kind then RACKS[kind] else nil
	local casino = workspace:FindFirstChild("Casino")
	local folder = if casino and rack then casino:FindFirstChild(rack[1]) else nil
	if not folder then
		return nil
	end
	for _, pad in folder:GetChildren() do
		if pad:GetAttribute(rack[2]) == id then
			return pad:FindFirstChild("DisplayModel")
		end
	end
	return nil
end
-- the BEST BUY as "Kind:Id" when a rack sells it, and its price (looked up when it changes, else every 5 s)
local function best(): (string, number)
	local key = str("BestBuy")
	local kind, id = string.match(key, "^(%a+):([^:]+)")
	if not kind or not RACKS[kind] then
		return "", 0
	end
	if key ~= bestKey or os.clock() >= bestLook then
		bestKey, bestLook, bestCost = key, os.clock() + 5, math.huge
		local ok, options = pcall(Advisor.Options, player)
		if ok and type(options) == "table" then
			for _, o in options do
				if Advisor.Key(o) == key then
					bestCost = o.Cost
					break
				end
			end
		end
	end
	return kind .. ":" .. id, bestCost
end
local function inHeist(): boolean -- free to walk to a rack (not in the tutorial, a cutscene, or out)
	local tut = player:GetAttribute("TutStep")
	return player:GetAttribute("InGame") == true and player:GetAttribute("InCutscene") ~= true
		and player:GetAttribute("Eliminated") ~= true and not (typeof(tut) == "number" and tut > 0)
end
RunService.RenderStepped:Connect(function(dt: number)
	local key, pay = "", false
	local quest = str("QuestItem")
	if quest ~= "" and not hidden and visible() and str("QuestKind") == "Buy" and num("Tokens") >= num("QuestCost")
		and os.clock() >= doneUntil then
		key, pay = quest, true
	elseif inHeist() then
		local bk, cost = best()
		key, pay = bk, bk ~= "" and num("Tokens") >= cost
	end
	-- (Agent A, 2026-12-24, record A-2026-12-24-rack-viewer-look) not while the rack viewer is open: its gold fill hid the
	-- colours of the item in view
	local want = key ~= "" and player:GetAttribute("InRackView") ~= true
	if key ~= itemKey then
		itemKey = key
		itemModel = nil
		itemLook = 0
	end
	if want and (not itemModel or not itemModel.Parent) and os.clock() >= itemLook then
		itemLook = os.clock() + 1 -- (a pad streamed out or its display rebuilt: looked for again in a second)
		itemModel = findItem(key)
	end
	local model = if itemModel and itemModel.Parent then itemModel else nil
	if itemHL.Adornee ~= model and (model or itemAlpha < 0.02) then
		itemHL.Adornee = model
	end
	itemAlpha += ((if want and model then 1 else 0) - itemAlpha) * (1 - math.exp(-dt * 6))
	itemPay += ((if pay then 1 else 0) - itemPay) * (1 - math.exp(-dt * 4))
	if itemAlpha < 0.02 and not (want and model) then
		itemAlpha = 0
		itemHL.Enabled = false
		return
	end
	if not itemHL.Parent then
		itemHL.Parent = workspace.CurrentCamera
	end
	local col = LOCK.Color:Lerp(IO.Color, itemPay)
	itemHL.OutlineColor, itemHL.FillColor = col, col
	local function mix(locked: number, full: number): number
		return locked + (full - locked) * itemPay
	end
	local oIn, oOut = mix(LOCK.Breath[1], IO.Breath[1]), mix(LOCK.Breath[2], IO.Breath[2])
	local fIn, fOut = mix(LOCK.Fill[1], IO.Fill[1]), mix(LOCK.Fill[2], IO.Fill[2])
	local b = if Feedback.reduced() then 1 else 0.5 + 0.5 * math.sin(os.clock() * 2 * math.pi / IO.Period)
	itemHL.OutlineTransparency = 1 - itemAlpha * (1 - (oOut + (oIn - oOut) * b))
	itemHL.FillTransparency = 1 - itemAlpha * (1 - (fIn + (fOut - fIn) * b))
	itemHL.Enabled = itemHL.Adornee ~= nil
end)

-- ===== the strip breathes while its tool or bag can be bought (A, 2026-12-12, record A-2026-12-12-quest-strip-breath) =====
-- User: "puoi aggiungere animazione respiro sul ui della task quando puoi comprare tool o bag? si deve notare abbastanza".
-- While the strip shows a "Buy" quest for a tool or bag (QuestItem: the ladder and the tool quests) and the tokens pay its
-- price (QuestCost: QuestSystem sets it from Advisor's live price on every update), the strip pulses in step with the
-- item's gold outline (the same Period and phase): it grows from its centre (its own UIScale), a burning gold tint comes
-- over its sheet (solid; the breath brightens it with a white shine) and a gold rim on a black edge glows round it (plates behind it: a UIStroke on a see-through frame draws
-- nothing; the gold plate is a child of the black one, so it is always drawn over it); the reward line turns white. It
-- fades out once bought, no longer paid, folded with HIDE or while QUEST COMPLETE! shows. Reduce effects: no growing, a
-- still tint and rim. Nothing runs but the check while it is off. QuestConfig.CardBreath.
local CB = Config.CardBreath
strip.AnchorPoint = Vector2.new(0.5, 0.5) -- (the same place: it fills the Stage; scaled from its centre now)
strip.Position = UDim2.fromScale(0.5, 0.5)
local stripScale = Instance.new("UIScale")
stripScale.Name = "Breath"
stripScale.Parent = strip
local function goldGradient(parent: Instance)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(CB.Light, CB.Deep)
	g.Parent = parent
end
local function plate(name: string, radius: number, color: Color3): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = f
	return f
end
local buyTint = plate("BuyTint", 12, WHITE)
buyTint.Size = UDim2.fromScale(1, 1)
buyTint.ZIndex = flash.ZIndex
goldGradient(buyTint)
buyTint.Parent = sheet
local buyShine = plate("BuyShine", 12, WHITE) -- (the breath brightens the gold: no purple shows through)
buyShine.Size = UDim2.fromScale(1, 1)
buyShine.ZIndex = flash.ZIndex
buyShine.Parent = buyTint
local RIM, EDGE = CB.RimWidth, CB.Edge
local buyEdge = plate("BuyEdge", 12 + RIM + EDGE, Color3.new(0, 0, 0))
buyEdge.ZIndex = 0 -- (under the sheet and its lip)
buyEdge.Visible = false
local buyRim = plate("BuyRim", 12 + RIM, WHITE)
buyRim.Position = UDim2.fromOffset(EDGE, EDGE)
buyRim.Size = UDim2.new(1, -2 * EDGE, 1, -2 * EDGE)
buyRim.ZIndex = 0
goldGradient(buyRim)
buyRim.Parent = buyEdge
buyEdge.Parent = strip
local HINT = hint.TextColor3
local buyAlpha = 0
RunService.RenderStepped:Connect(function(dt: number)
	local qk = str("QuestKind") -- (A, 2026-12-13) a MAX quest's next upgrade breathes too
	local want = (str("QuestItem") ~= "" and qk == "Buy" or qk == "Max" and num("QuestCost") > 0) and not hidden
		and os.clock() >= doneUntil and num("Tokens") >= num("QuestCost") and visible()
	buyAlpha += ((if want then 1 else 0) - buyAlpha) * (1 - math.exp(-dt * 6))
	if not want and buyAlpha < 0.01 then
		if buyAlpha ~= 0 or buyEdge.Visible then
			buyAlpha = 0
			stripScale.Scale = 1
			buyTint.BackgroundTransparency = 1
			buyShine.BackgroundTransparency = 1
			buyEdge.Visible = false
			hint.TextColor3 = HINT
			chipR2.TextColor3 = GOLD_HINT
			if os.clock() >= doneUntil then
				chipR1.TextColor3 = Color3.fromHex("FFE600")
			end
		end
		return
	end
	buyEdge.Visible = true
	-- round the sheet and its lip (taller on touch)
	local top = sheet.Position.Y.Offset
	local out = RIM + EDGE
	local size = UDim2.fromOffset(sheet.Size.X.Offset + 2 * out, sheetShadow.Position.Y.Offset + sheetShadow.Size.Y.Offset - top + 2 * out)
	if buyEdge.Size ~= size then
		buyEdge.Position = UDim2.fromOffset(sheet.Position.X.Offset - out, top - out)
		buyEdge.Size = size
	end
	local reduced = Feedback.reduced()
	local b = if reduced then CB.Still else 0.5 + 0.5 * math.sin(os.clock() * 2 * math.pi / IO.Period)
	stripScale.Scale = if reduced then 1 else 1 + CB.Grow * b * buyAlpha
	buyTint.BackgroundTransparency = 1 - buyAlpha * (1 - (CB.Tint[1] + (CB.Tint[2] - CB.Tint[1]) * b))
	buyShine.BackgroundTransparency = 1 - buyAlpha * (1 - (CB.Shine[1] + (CB.Shine[2] - CB.Shine[1]) * b))
	buyEdge.BackgroundTransparency = 1 - buyAlpha
	buyRim.BackgroundTransparency = 1 - buyAlpha * (1 - (CB.Rim[1] + (CB.Rim[2] - CB.Rim[1]) * b))
	hint.TextColor3 = HINT:Lerp(WHITE, buyAlpha)
	-- (independent review) a MAX quest's chip turns white on the gold too, as the reward line does
	if qk == "Max" and os.clock() >= doneUntil then
		chipR1.TextColor3 = Color3.fromHex("FFE600"):Lerp(WHITE, buyAlpha)
		chipR2.TextColor3 = GOLD_HINT:Lerp(WHITE, buyAlpha)
	end
end)

paint()
