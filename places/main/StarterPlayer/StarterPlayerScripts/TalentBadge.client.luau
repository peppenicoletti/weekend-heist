--!strict
-- TalentBadge (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): in the game, a small badge of the equipped final
-- talent (left side, under the tokens and gems): its icon, its name and a bar. Mani d'oro and Fornace turbo: the charge
-- (player attribute TalCharge, 0..1); while a bonus runs (TalUntil, server time) the bar counts it down and reads ATTIVO.
-- Adrenalina has no charge: it waits for a won raid. Shown only while the game HUD (PlayerGui.HeistHud) is on, so menus,
-- the lobby and cutscenes hide it too. Purely visual: the server does everything (TalentSystem).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TalentConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TalentConfig"))
-- (Agent A, 2026-11-22, feedback cues) the moment the bonus goes ACTIVE pops, flashes and sounds
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any
local badgeActive = false
-- the bar slides instead of jumping every 0.1 s (Agent A, 2026-11-22)
local fillTween: Tween? = nil
local function setFill(bar: Frame, x: number)
	if math.abs(bar.Size.X.Scale - x) < 0.002 then
		return
	end
	if fillTween then
		fillTween:Cancel()
	end
	local tw = game:GetService("TweenService"):Create(bar, TweenInfo.new(0.15, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(x, 1) })
	fillTween = tw
	tw:Play()
end
local N = TalentConfig.Nodes

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local GOLD = { hex("FFE600"), hex("FF8A00") }
local LIME = { hex("A8FF00"), hex("2BE000") }
-- how long each final's bonus lasts (the bar's full length while ATTIVO)
local SPAN = { ManiDoro = N.ManiDoro.Window, Adrenalina = N.Adrenalina.Duration, Fornace = 3 }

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
local function label(parent: Instance, name: string, x: number, y: number, w: number, h: number, size: number, align: Enum.TextXAlignment): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = "", TextColor3 = WHITE, TextScaled = true,
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), TextXAlignment = align, ZIndex = 4 }, parent)
	new("UITextSizeConstraint", { MaxTextSize = size }, l)
	new("UIStroke", { Thickness = 2.5, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end

local gui = new("ScreenGui", { Name = "WH_TalentBadge", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 6, Enabled = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 24, 0.69, 0), Size = UDim2.fromOffset(240, 76) }, gui)
local fit = new("UIScale", { Name = "Fit" }, root)
local plate = new("Frame", { Name = "Plate", BackgroundColor3 = BLACK, BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1), ZIndex = 1 }, root)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, plate)
new("UIStroke", { Thickness = 3, Color = BLACK }, plate)
local icon = new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 9), Size = UDim2.fromOffset(58, 58), ScaleType = Enum.ScaleType.Fit, ZIndex = 3 }, root)
local title = label(root, "Title", 74, 6, 158, 26, 21, Enum.TextXAlignment.Left)
local bar = new("Frame", { Name = "Bar", BackgroundColor3 = BLACK, BackgroundTransparency = 0.2, Position = UDim2.fromOffset(74, 40), Size = UDim2.fromOffset(156, 24), ZIndex = 2 }, root)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, bar)
new("UIStroke", { Thickness = 2, Color = BLACK }, bar)
local fill = new("Frame", { Name = "Fill", BackgroundColor3 = WHITE, Size = UDim2.fromScale(0, 1), ZIndex = 3 }, bar)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, fill)
local grad = new("UIGradient", { Rotation = 90, Color = ColorSequence.new(GOLD[1], GOLD[2]) }, fill)
local state = label(bar, "State", 6, 2, 144, 20, 14, Enum.TextXAlignment.Center)
local stateLimit = state:FindFirstChildOfClass("UITextSizeConstraint") -- (B, 2026-12-19, readiness UI-S5) raised on a phone below
-- (B, 2026-12-19, phone UI; user: "unplayable on phones, too full"; tester at 780 x 360: this 240 x 76 plate right of the
-- rail's SETTINGS tile took 9.6 points of the screen's central half and drew over the GAME OVER panel) a phone (touch +
-- Device.compact) gets a CHIP px chip in place of the plate: the talent's icon over a thin bar with the charge's number
-- (64%, 3/5 deposits, 12s while ACTIVE, RAID for Adrenalina), no name. The talent is not an ability (the server runs it): a
-- tap on the chip shows its name and state in a small tip left of it for TIP_SECONDS. Its spot (placeChip): the right
-- column, right-aligned to the safe edge (this gui is DeviceSafeInsets: IgnoreGuiInset), under the top-right card slot
-- (the pass chip and the heist's NudgeCard, both from y 40) and above RELOAD (DeviceControls: over Roblox's jump button;
-- its room kept only while it is drawn, round 4 below); off while the R$ picker is open, while a card fills its spot, or
-- where no spot is free. The PC, the gamepad and tablets keep the plate.
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) :: any
local CHIP = 46 -- px on the screen (a 44 px tap)
local CHIP_EDGE = 10 -- px in from the safe area's right edge
local CHIP_TOP = 132 -- px from the screen's top: under the card slot (y 40 + about 90)
local TIP_SECONDS = 2.5
-- (B, 2026-12-19, phone UI round 4; tester at the Galaxy A16 preset, 780 x 360: the chip never showed, 4 px short of RELOAD's
-- kept room; after a switch to 667 x 375 mid-Play it stayed off, the disabled gui's AbsoluteSize not refreshing) placeChip
-- measures in HeistHud's space (refGui) and runs again on a viewport change. RELOAD's room (any touch pad button drawn in
-- the chip's column: its real rect) is kept only while that button shows; then 6 px gaps, then a CHIP_SMALL chip; then a
-- spot left of the top-right card slot, level with its top, clear of the quest strip (open or folded), the cards, the
-- Blitz chip and the screen's central half; only then off. A phone's chip is off too while the player is knocked down.
local CHIP_SMALL = 40 -- px
local chipSize = CHIP -- the chip's size now (sizeChip)
local chipOn = false
local chip = new("TextButton", { Name = "Chip", Text = "", AutoButtonColor = false, BackgroundColor3 = BLACK, BackgroundTransparency = 0.35,
	Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 1 }, root)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, chip)
new("UIStroke", { Thickness = 2.5, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, chip)
local chipIcon = new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 3),
	Size = UDim2.fromOffset(26, 26), ScaleType = Enum.ScaleType.Fit, ZIndex = 3 }, chip)
local chipBar = new("Frame", { Name = "Bar", BackgroundColor3 = BLACK, BackgroundTransparency = 0.2, Position = UDim2.fromOffset(4, CHIP - 16),
	Size = UDim2.fromOffset(CHIP - 8, 13), ZIndex = 2 }, chip)
new("UICorner", { CornerRadius = UDim.new(0, 6) }, chipBar)
local chipFill = new("Frame", { Name = "Fill", BackgroundColor3 = WHITE, Size = UDim2.fromScale(0, 1), ZIndex = 3 }, chipBar)
new("UICorner", { CornerRadius = UDim.new(0, 6) }, chipFill)
local chipGrad = new("UIGradient", { Rotation = 90, Color = ColorSequence.new(GOLD[1], GOLD[2]) }, chipFill)
local chipText = new("TextLabel", { Name = "State", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextColor3 = WHITE, TextSize = 12,
	Size = UDim2.fromScale(1, 1), ZIndex = 4 }, chipBar)
new("UIStroke", { Thickness = 1.8, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, chipText)
local tip = new("TextLabel", { Name = "Tip", BackgroundColor3 = BLACK, BackgroundTransparency = 0.25, FontFace = FONT, Text = "", TextColor3 = WHITE,
	TextSize = 12, TextXAlignment = Enum.TextXAlignment.Right, AutomaticSize = Enum.AutomaticSize.XY, AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(0, -6, 0.5, 0), Size = UDim2.fromOffset(0, 0), Visible = false, ZIndex = 5 }, root)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, tip)
new("UIPadding", { PaddingLeft = UDim.new(0, 7), PaddingRight = UDim.new(0, 7), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }, tip)
new("UIStroke", { Thickness = 1.8, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, tip)

local function refit()
	local cam = workspace.CurrentCamera
	if cam then
		-- (Agent A, 2026-11-19: the HUD's scale rule for every device lives in Shared/Device)
		-- (B, 2026-12-19, phone UI) the phone's chip draws in screen px
		fit.Scale = if chipOn then 1 else require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Device")).hudScale()
	end
end
refit()
local cam = workspace.CurrentCamera
if cam then
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
end

local icons: { [string]: string } = {}
local ui = ReplicatedStorage:WaitForChild("UiIcons", 10)
if ui then
	for k, v in ui:GetAttributes() do
		if typeof(v) == "string" then
			icons[k] = v
		end
	end
end

-- (B, 2026-12-19, mobile HUD; user screenshot) on a phone the badge at 69% of the screen's height sat over the heist rail's
-- UPGRADES / SETTINGS tiles, or just under them over the tokens counter: on a phone (and wherever it would reach the tiles)
-- it sits right of them, level with their top (UPDATE 1's ClassBadge sits right of SHOP, above it). Elsewhere it stays
-- where it was.
local HOME = root.Position
local function place()
	local rail = playerGui:FindFirstChild("UpgradeRail")
	local tile = if rail then rail:FindFirstChild("TileSETTINGS", true) else nil
	local pos, anchor = HOME, Vector2.new(0, 0.5)
	if rail and rail:IsA("ScreenGui") and rail.Enabled and tile and tile:IsA("GuiObject") and tile.Visible and tile.AbsoluteSize.Y > 0 then
		local k = fit.Scale
		local top = gui.AbsoluteSize.Y * HOME.Y.Scale + HOME.Y.Offset - 38 * k -- (the badge's top at home, in this gui's space)
		local o = tile.AbsolutePosition - gui.AbsolutePosition
		local phone = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")).compact()
		if phone or top < o.Y + tile.AbsoluteSize.Y + 6 then
			pos = UDim2.fromOffset(math.floor(o.X + tile.AbsoluteSize.X + 10 * k + 0.5), math.floor(o.Y + 0.5))
			anchor = Vector2.new(0, 0)
		end
	end
	if root.Position ~= pos then
		root.Position = pos
	end
	if root.AnchorPoint ~= anchor then
		root.AnchorPoint = anchor
	end
end

-- (B, 2026-12-19, phone UI) the plate or the chip (CHIP above): only their own parts change, never the Root's Visible
local PLATE_PARTS: { GuiObject } = { plate, icon, title, bar }
local tipUntil = 0
local function setChip(on: boolean)
	if chipOn == on then
		return
	end
	chipOn = on
	for _, p in PLATE_PARTS do
		p.Visible = not on
	end
	chip.Visible = on
	tip.Visible = false
	root.Size = if on then UDim2.fromOffset(chipSize, chipSize) else UDim2.fromOffset(240, 76) -- (B, 2026-12-19, phone UI round 4: chipSize)
	refit()
end
chip.Activated:Connect(function()
	tipUntil = os.clock() + TIP_SECONDS
	tip.Text = title.Text .. "\n" .. state.Text
	tip.Visible = true
end)
-- (B, 2026-12-19, phone UI round 4) the space every spot below is measured in: HeistHud, the same insets as this gui
-- (DeviceSafeInsets) and on whenever this shows, so a new viewport is seen while this gui is off (a disabled ScreenGui's
-- AbsoluteSize and AbsolutePosition do not refresh: 780 x 360 -> 667 x 375 mid-Play kept 685 x 338); else this gui
local function refGui(): ScreenGui
	local hud = playerGui:FindFirstChild("HeistHud")
	if hud and hud:IsA("ScreenGui") and hud.Enabled and hud.ScreenInsets == gui.ScreenInsets and hud.AbsoluteSize.Y > 0 then
		return hud
	end
	return gui
end
-- Roblox's jump button: its top as a distance from the screen's bottom edge, read inside TouchGui (PassAdvisor's rule: only
-- distances inside one gui; both guis end at the safe bottom edge), and its size; without it, where Roblox puts it
local function jumpReserve(ref: ScreenGui): (number, number)
	local tg = playerGui:FindFirstChild("TouchGui")
	local jb = tg and tg:FindFirstChild("JumpButton", true)
	if tg and tg:IsA("ScreenGui") and tg.Enabled and jb and jb:IsA("GuiObject") and jb.Visible and jb.AbsoluteSize.Y > 0 then
		local outer: Instance = jb
		while outer.Parent and outer.Parent ~= tg do
			outer = outer.Parent :: Instance
		end
		if outer ~= jb and outer:IsA("GuiObject") and outer.Size == UDim2.fromScale(1, 1) and outer.Position.Y == UDim.new(0, 0) then
			local shift = if tg.ScreenInsets == Enum.ScreenInsets.None then math.max(0, tg.AbsoluteSize.Y - ref.AbsoluteSize.Y) else 0
			local r = outer.AbsolutePosition.Y + outer.AbsoluteSize.Y - jb.AbsolutePosition.Y - shift
			if r > 0 then
				return r, jb.AbsoluteSize.X
			end
		end
	end
	local v = ref.AbsoluteSize
	local small = math.min(v.X, v.Y) <= 500
	return (if small then 90 else 210), (if small then 70 else 120)
end
-- (B, 2026-12-19, phone UI round 4) the chip's parts for a sz px chip (CHIP; CHIP_SMALL where the column is short): the icon
-- over the 13 px bar with its 12 px number
local function sizeChip(sz: number)
	if chipSize == sz then
		return
	end
	chipSize = sz
	chipIcon.Size = UDim2.fromOffset(sz - 20, sz - 20)
	chipBar.Position = UDim2.fromOffset(4, sz - 16)
	chipBar.Size = UDim2.fromOffset(sz - 8, 13)
	if chipOn then
		root.Size = UDim2.fromOffset(sz, sz)
	end
end
-- what holds the top-right card slot now: the pass chip (WH_PassCard.Root) and the heist's NudgeCard (Shared/NudgeCard: a
-- CanvasGroup per card, its Body the drawn card)
local function slotCards(): { GuiObject }
	local list: { GuiObject } = {}
	local pc = playerGui:FindFirstChild("WH_PassCard")
	local pr = pc and pc:FindFirstChild("Root")
	if pc and pc:IsA("ScreenGui") and pc.Enabled and pr and pr:IsA("GuiObject") and pr.Visible and pr.AbsoluteSize.Y > 0 then
		table.insert(list, pr)
	end
	local ng = playerGui:FindFirstChild("WH_Nudge")
	if ng and ng:IsA("ScreenGui") and ng.Enabled then
		for _, c in ng:GetChildren() do
			if c:IsA("CanvasGroup") and c.Visible and c.GroupTransparency < 0.95 then
				local body = c:FindFirstChild("Body")
				if body and body:IsA("GuiObject") and body.Visible and body.AbsoluteSize.Y > 0 then
					table.insert(list, body)
				end
			end
		end
	end
	return list
end
-- the touch pad's buttons as drawn (DeviceControls: RELOAD over the jump button, FIRE / VACUUM left of it; each hidden while
-- it has nothing to do, RELOAD with no weapon out) as { x0, y0, x1, y1 } in ref's space
local function padRects(origin: Vector2): { { number } }
	local list: { { number } } = {}
	local pad = playerGui:FindFirstChild("WH_TouchPad")
	if pad and pad:IsA("ScreenGui") and pad.Enabled then
		for _, name in { "Reload", "Use" } do
			local h = pad:FindFirstChild(name)
			if h and h:IsA("GuiObject") and h.Visible and h.AbsoluteSize.Y > 0 then
				local p = h.AbsolutePosition - origin
				table.insert(list, { p.X, p.Y, p.X + h.AbsoluteSize.X, p.Y + h.AbsoluteSize.Y })
			end
		end
	end
	return list
end
-- a drawn rect (AbsolutePosition, read against ref's) that reaches the chip's column from above: the chip goes gap px under it
local function under(o: GuiObject, origin: Vector2, top: number, right: number, sz: number, gap: number): number
	if o.Visible and o.AbsoluteSize.Y > 0 then
		local p = o.AbsolutePosition - origin
		if p.X < right and p.X + o.AbsoluteSize.X > right - sz and p.Y < top + sz then
			return math.max(top, math.ceil(p.Y + o.AbsoluteSize.Y + gap))
		end
	end
	return top
end
-- the quest strip's room at the top centre, open or folded (QuestClient: the Root keeps its 360 design px width and only its
-- height changes, the open strip the taller; BossBarClient's bar takes the same place at x 1.12), from those numbers and from
-- the Root as drawn while it shows; 12 px more at the left for the QUEST tag
local function questBox(size: Vector2, origin: Vector2): { number }
	local k = Device.hudScale() * 1.12
	local x0, x1, y1 = size.X / 2 - 180 * k, size.X / 2 + 180 * k, 8 + 130 * k
	local qs = playerGui:FindFirstChild("WH_Quests")
	local qr = qs and qs:FindFirstChild("Root")
	if qs and qs:IsA("ScreenGui") and qs.Enabled and qr and qr:IsA("GuiObject") and qr.Visible and qr.AbsoluteSize.X > 0 then
		local p = qr.AbsolutePosition - origin
		x0, x1, y1 = math.min(x0, p.X), math.max(x1, p.X + qr.AbsoluteSize.X), math.max(y1, p.Y + qr.AbsoluteSize.Y)
	end
	return { x0 - 12, -10000, x1 + 8, y1 + 8 }
end
local function setSpot(x: number, y: number, sz: number)
	sizeChip(sz)
	local pos = UDim2.fromOffset(math.floor(x + 0.5), math.floor(y + 0.5))
	if root.AnchorPoint ~= Vector2.new(1, 0) then
		root.AnchorPoint = Vector2.new(1, 0)
	end
	if root.Position ~= pos then
		root.Position = pos
	end
end
-- the right column's tries: { chip px, gap under the card slot, top at least }
local TRIES = { { CHIP, 8, CHIP_TOP }, { CHIP, 6, CHIP_TOP - 2 }, { CHIP_SMALL, 6, CHIP_TOP - 2 } }
-- the chip's spot (AnchorPoint 1, 0) in ref's space, which is this gui's; false where no spot is free
local function placeChip(): boolean
	local ref = refGui()
	local size = ref.AbsoluteSize
	if size.Y <= 0 then
		return false
	end
	local origin = ref.AbsolutePosition
	local right = size.X - CHIP_EDGE
	local cards = slotCards()
	local pads = padRects(origin)
	local floor0 = size.Y - jumpReserve(ref) - 6 -- 6 px over Roblox's jump button
	-- 1) the right column: under the card slot, 6 px over the jump button, and 6 px over a touch pad button drawn in the column
	for _, t in TRIES do
		local sz, gap, top = t[1], t[2], t[3]
		for _, c in cards do
			top = under(c, origin, top, right, sz, gap)
		end
		local floor = floor0
		for _, r in pads do
			if r[1] < right and r[3] > right - sz and r[4] > top then
				floor = math.min(floor, r[2] - 6)
			end
		end
		if top + sz <= floor then
			setSpot(right, top, sz)
			return true
		end
	end
	-- 2) left of the card slot, level with its top (with the slot empty: the pass chip's own spot, PassAdvisor's compact chip
	-- 52 px in from the right edge from y 40, 200 design px at hudScale x 0.55), 8 px from it, clear of the screen's central
	-- half, the quest strip, every card and the Blitz chip (WH_XmasHud, top centre)
	local sx, sy = math.huge, math.huge
	for _, c in cards do
		local p = c.AbsolutePosition - origin
		sx, sy = math.min(sx, p.X), math.min(sy, p.Y)
	end
	if sx == math.huge then
		sx, sy = size.X - 52 - 200 * Device.hudScale() * 0.55, 40
		local phoneHud = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
		if phoneHud.On and Device.input() == "touch" and Device.compact() then -- (A, 2026-12-22) the bigger card's spot
			sx, sy = size.X - phoneHud.PASS_RIGHT - 200 * phoneHud.PASS_SCALE, phoneHud.PASS_TOP
		end
	end
	local boxes = { { size.X * 0.25, size.Y * 0.25, size.X * 0.75, size.Y * 0.75 }, questBox(size, origin) }
	for _, c in cards do
		local p = c.AbsolutePosition - origin
		table.insert(boxes, { p.X - 4, p.Y - 4, p.X + c.AbsoluteSize.X + 4, p.Y + c.AbsoluteSize.Y + 4 })
	end
	local xh = playerGui:FindFirstChild("WH_XmasHud")
	local xr = xh and xh:FindFirstChild("Root")
	if xh and xh:IsA("ScreenGui") and xh.Enabled and xr and xr:IsA("GuiObject") and xr.Visible and xr.AbsoluteSize.Y > 0 then
		local p = xr.AbsolutePosition - origin
		table.insert(boxes, { p.X - 6, p.Y - 6, p.X + xr.AbsoluteSize.X + 6, p.Y + xr.AbsoluteSize.Y + 6 })
	end
	for _, sz in { CHIP, CHIP_SMALL } do
		local x1 = sx - 8
		local x0, y0 = x1 - sz, math.max(sy, 8)
		local y1 = y0 + sz
		local free = x0 >= 8 and y1 <= floor0
		for _, bx in boxes do
			if free and x0 < bx[3] and x1 > bx[1] and y0 < bx[4] and y1 > bx[2] then
				free = false
			end
		end
		if free then
			setSpot(x1, y0, sz)
			return true
		end
	end
	return false
end
-- every device: the results / GAME OVER are up, or the player is out
local function resultsUp(): boolean
	if player:GetAttribute("ResultsShown") == true or player:GetAttribute("ResultsOpen") == true or player:GetAttribute("Eliminated") == true then
		return true
	end
	local es = ReplicatedStorage:FindFirstChild("EventState")
	return es ~= nil and es:GetAttribute("GameOver") == true
end
-- a phone's R$ picker (WeaponController: WH_RobuxSlot.Picker) is open
local function pickerOpen(): boolean
	local rs = playerGui:FindFirstChild("WH_RobuxSlot")
	local pk = rs and rs:FindFirstChild("Picker")
	return rs ~= nil and rs:IsA("ScreenGui") and rs.Enabled and pk ~= nil and pk:IsA("GuiObject") and pk.Visible
end

local shownId = ""
local tipHid = false -- (B, 2026-12-19, phone UI review) this script hid the Root for the buff tooltip (only that comes back)
local acc = 0
-- (B, 2026-12-19, phone UI round 4) a new viewport (a device switch, a rotation) or input: placed again on the next frame
if cam then
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		acc = 1
	end)
end
Device.Changed:Connect(function()
	acc = 1
end)
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local eq = player:GetAttribute("TalEquipped")
	local id = if typeof(eq) == "string" then eq else ""
	local node = N[id]
	local hud = playerGui:FindFirstChild("HeistHud")
	local show = node ~= nil and node.Final == true and hud ~= nil and hud:IsA("ScreenGui") and hud.Enabled and player:GetAttribute("InGame") == true
	-- (B, 2026-12-19, phone UI) every device: off while the results / GAME OVER show (WH_Events.GameOver, DisplayOrder 4: this
	-- gui's 6 drew over it) or once out. A phone: the chip, off while the R$ picker is open or where its column has no room.
	-- Only this gui's own Enabled says so (set when it changes); the Root's Visible stays RackViewer's and the BuffTip rule's
	if show and resultsUp() then
		show = false
	end
	setChip(Device.input() == "touch" and Device.compact())
	-- (B, 2026-12-19, phone UI round 4) a phone: off while knocked down (LifeSystem's Downed; ReviveClient's local ReviveCard
	-- while its card is up) so the KO screen stays clean; read every tick, so it comes back with the revive
	if show and chipOn and (player:GetAttribute("Downed") == true or player:GetAttribute("ReviveCard") == true) then
		show = false
	end
	if show and chipOn and (pickerOpen() or not placeChip()) then
		show = false
	end
	if gui.Enabled ~= show then
		gui.Enabled = show
	end
	if not show or not node then
		if tip.Visible then
			tip.Visible = false
		end
		return
	end
	if not chipOn then
		place() -- (B, 2026-12-19, mobile HUD)
	end
	-- (B, 2026-12-19, phone UI) on a phone this badge never draws over the buff tooltip (PerkBadges' HeistHud.BuffTip,
	-- DisplayOrder 5 under this gui's 6): it hides while the tooltip is up (a tap opens it for a few seconds)
	local buffTip = hud and hud:FindFirstChild("BuffTip")
	local tipUp = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")).compact()
		and buffTip ~= nil and buffTip:IsA("GuiObject") and (buffTip :: GuiObject).Visible
	-- (B, 2026-12-19, phone UI review) only what this hid comes back: RackViewer hides this Root under the rack viewer on every
	-- device, and forcing it on every 0.1 s brought the badge back over the viewer (PC included); kept off while the viewer is up
	if tipUp and root.Visible then
		root.Visible = false
		tipHid = true
	elseif tipHid and not tipUp and player:GetAttribute("InRackView") ~= true then
		tipHid = false
		root.Visible = true
	end
	-- (B, 2026-12-19, readiness UI-S5) on a phone the State line drew 8-10 px (14 design px under the Fit scale): there it may
	-- grow to about 12 px on screen; its 144 x 20 box (TextScaled) still caps it, so it never leaves the bar
	local stateMax = if require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")).compact()
		then math.max(14, math.ceil(12 / math.max(fit.Scale, 0.1))) else 14
	if stateLimit and stateLimit.MaxTextSize ~= stateMax then
		stateLimit.MaxTextSize = stateMax
	end
	if id ~= shownId then
		shownId = id
		title.Text = node.Name
		icon.Image = icons[node.Icon] or ""
		chipIcon.Image = icon.Image -- (B, 2026-12-19, phone UI)
	end
	local untilAttr = player:GetAttribute("TalUntil")
	local left = (if typeof(untilAttr) == "number" then untilAttr else 0) - workspace:GetServerTimeNow()
	if (left > 0) ~= badgeActive then
		badgeActive = left > 0
		if badgeActive then
			local fbLabel: TextLabel = if chipOn then chipText else state -- (B, 2026-12-19, phone UI: the chip's number on a phone)
			Feedback.flash(fbLabel, LIME[1], 0.3)
			local sc = fbLabel:FindFirstChild("FbPop")
			if not (sc and sc:IsA("UIScale")) then
				sc = Instance.new("UIScale")
				sc.Name = "FbPop"
				sc.Parent = fbLabel
			end
			Feedback.pop(sc, 0.35)
			Feedback.playId("rbxassetid://9120972444", 0.3, 1.1, 0.02) -- Pro Sound Effects whoosh (the intro's)
		end
	end
	-- (B, 2026-12-19, phone UI) on a phone the chip's bar and its short words ("64%", "3/5", "12s", "RAID")
	local barFill: Frame = if chipOn then chipFill else fill
	local barGrad: UIGradient = if chipOn then chipGrad else grad
	local short = ""
	if left > 0 then
		setFill(barFill, math.clamp(left / (SPAN[id] or 10), 0, 1))
		barGrad.Color = ColorSequence.new(LIME[1], LIME[2])
		state.Text = string.format("ACTIVE %d s", math.ceil(left))
		short = string.format("%ds", math.ceil(left))
	elseif id == "Adrenalina" then
		setFill(barFill, 0)
		state.Text = "AFTER A WON RAID"
		short = "RAID"
	else
		local c = player:GetAttribute("TalCharge")
		local frac = if typeof(c) == "number" then math.clamp(c, 0, 1) else 0
		setFill(barFill, frac)
		barGrad.Color = ColorSequence.new(GOLD[1], GOLD[2])
		state.Text = if id == "Fornace" then string.format("DEPOSITS %d/%d", math.floor(frac * N.Fornace.Every + 0.5), N.Fornace.Every)
			else string.format("CHARGE %d%%", math.floor(frac * 100 + 0.5))
		short = if id == "Fornace" then string.format("%d/%d", math.floor(frac * N.Fornace.Every + 0.5), N.Fornace.Every)
			else string.format("%d%%", math.floor(frac * 100 + 0.5))
	end
	if chipText.Text ~= short then
		chipText.Text = short
	end
	-- (B, 2026-12-19, phone UI) the chip's tip: its words kept current while it shows, gone after TIP_SECONDS
	if tip.Visible then
		if not chipOn or os.clock() >= tipUntil then
			tip.Visible = false
		else
			tip.Text = node.Name .. "\n" .. state.Text
		end
	end
end)
