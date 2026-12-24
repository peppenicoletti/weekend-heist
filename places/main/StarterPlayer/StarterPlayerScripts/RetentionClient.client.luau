--!strict
-- RetentionClient (Agent A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; user: "applica tutto, fallo in modo
-- non estremamente disturbante, devono essere introdotte in modo scorrevole col gameplay, tramite pop up ben fatti";
-- mockups approved 2026-12-12; vault note "Weekend Heist - Social Prompts"). The small HUD chips of the retention touches
-- (numbers and rules: ServerScriptService/Systems/Retention, Shared/RetentionConfig). ScreenGui WH_RetentionHud.
--   * GIFT IN m:ss (a bar to the next playtime gift; the clock runs only while the player moves): under the heist's
--     LOOTED plate (HeistHud.Mountain), above the lobby's left rail (WH_LobbyRail.Root). When the gift's time is reached
--     it is claimed by itself (Remotes.Retention "Gift"; not during a cutscene or a tutorial step): the chip pops, "+N"
--     floats up, a gems notice and the Gem sound.
--   * (A, 2026-12-13, record A-2026-12-12-active-buff-icons) the heist chips TOKENS +25% (favorite), TOKENS +X% (friends
--     in the crew) and 2X GEMS (WEEKEND RUSH) left: PerkBadges' buff tray (bottom right, icons with a tooltip) shows them.
--     Only the gift can still sit right of the LOOTED plate (when there is no room under it).
--   * In the lobby under the left rail: WEEKEND RUSH, 2X GEMS (time left, or time to its start from a day before); a tap
--     opens the RSVP of the next event, else Roblox's notifications opt-in, else a notice (asked by the player: outside
--     the one-ask budget of SocialPrompts).
--     (A, 2026-12-19, record A-2026-12-19-phone-popups-movement) On touch the chip has no button, so a thumb put on it
--     still moves the character; a short tap shows the notice, a second one within 4 s opens the prompt.
--   * "FavBuff" from the server (the favorite buff given): a thank-you notice.
-- The chips follow the HUD: hidden while its region is hidden (a window open), in a cutscene and during a tutorial step.
-- Sizes are design pixels at 1080p times Device.hudScale(); ReduceEffects (Feedback.reduced) drops the pops.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SocialService = game:GetService("SocialService")
local ExperienceNotificationService = game:GetService("ExperienceNotificationService")

local player = Players.LocalPlayer
local pg = player:WaitForChild("PlayerGui")
local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Retention", math.huge) :: RemoteEvent
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("RetentionConfig")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Gate = require(Shared:WaitForChild("PromptGate")) :: any -- (B, 2026-12-19, phone UI) the WEEKEND RUSH tap's Roblox prompts

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local GOLD = hex("FFD84A")
local GEM = hex("7FE6FF")
local CHIP_H = 62
local GAP = 10
local IS_STUDIO = RunService:IsStudio()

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

local function text(parent: Instance, name: string, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = size, TextColor3 = color,
		TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
	}, parent)
	new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.floor(size * 0.6) }, l)
	new("UIStroke", { Thickness = math.clamp(size * 0.11, 1.5, 3), Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end

local gui = new("ScreenGui", {
	Name = "WH_RetentionHud", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 5,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, pg) :: ScreenGui

type Chip = {
	Frame: Frame, Scale: UIScale, Pop: UIScale, Icon: ImageLabel, L1: TextLabel, L2: TextLabel, Bar: Frame, Fill: Frame,
	Width: number, Shown: boolean, Button: TextButton?,
}

-- (review 2026-12-12) a phone: the second line at 21 (12+ px at the 0.58 floor) and chips 15% wider for it; taps 44+ px
local PHONE = Device.kind() == "phone"

local function chip(name: string, iconName: string, width: number, withBar: boolean, tappable: boolean): Chip
	width = if PHONE then math.floor(width * 1.15) else width
	-- a clear holder (fit scale) with the lip under the body (siblings: a child would draw over its parent)
	local f = new("Frame", {
		Name = name, BackgroundTransparency = 1, Size = UDim2.fromOffset(width, CHIP_H), Visible = false,
	}, gui) :: Frame
	local scale = new("UIScale", { Name = "Fit", Scale = 1 }, f) :: UIScale
	-- the pop lives on an inner stage so it does not fight the fit scale
	local stage = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, f)
	local pop = new("UIScale", { Name = "Pop", Scale = 1 }, stage) :: UIScale
	local lip = new("Frame", { Name = "Lip", BackgroundColor3 = hex("110320"), Position = UDim2.fromOffset(0, 6), Size = UDim2.fromScale(1, 1) }, stage)
	corner(lip, 20)
	new("UIStroke", { Thickness = 4, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, lip)
	local body = new("Frame", { Name = "Body", BackgroundColor3 = hex("1E0838"), Size = UDim2.fromScale(1, 1), ZIndex = 2 }, stage)
	corner(body, 20)
	new("UIStroke", { Thickness = 4, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, body)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(hex("2C0E52"), hex("1A0630")) }, body)
	body.BackgroundColor3 = WHITE
	local img = new("ImageLabel", {
		Name = "Icon", BackgroundTransparency = 1, Image = icon(iconName), Position = UDim2.fromOffset(8, 6),
		Size = UDim2.fromOffset(50, 50), ScaleType = Enum.ScaleType.Fit, ZIndex = 3,
	}, stage) :: ImageLabel
	local l1 = text(stage, "L1", 21, WHITE, { Position = UDim2.fromOffset(64, 5), Size = UDim2.new(1, -76, 0, 27), ZIndex = 3 })
	local l2 = text(stage, "L2", if PHONE then 21 else 17, GOLD, { Position = UDim2.fromOffset(64, 32), Size = UDim2.new(1, -76, 0, 22), ZIndex = 3 })
	if PHONE then
		local k = l2:FindFirstChildOfClass("UITextSizeConstraint")
		if k then
			k.MinTextSize = 17
		end
	end
	local bar = new("Frame", { Name = "Bar", BackgroundColor3 = hex("1B0732"), Position = UDim2.fromOffset(64, 37), Size = UDim2.new(1, -78, 0, 13), ZIndex = 3, Visible = withBar }, stage) :: Frame
	corner(bar, 7)
	new("UIStroke", { Thickness = 2, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, bar)
	local fill = new("Frame", { Name = "Fill", BackgroundColor3 = WHITE, Size = UDim2.fromScale(0, 1), ZIndex = 4 }, bar) :: Frame
	corner(fill, 7)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(hex("FFE56B"), hex("FFB41F")) }, fill)
	l2.Visible = not withBar
	local button: TextButton? = nil
	if tappable then
		button = new("TextButton", {
			Name = "Tap", BackgroundTransparency = 1, Text = "", ZIndex = 6,
			Position = UDim2.fromOffset(0, if PHONE then -8 else 0), Size = UDim2.new(1, 0, 1, if PHONE then 16 else 0),
		}, f)
	end
	return {
		Frame = f, Scale = scale, Pop = pop, Icon = img, L1 = l1, L2 = l2, Bar = bar, Fill = fill, Width = width,
		Shown = false, Button = button,
	}
end

local gift = chip("Gift", "gift", 236, true, false)
local fav = chip("Favorite", "heart", 244, false, false)
local friends = chip("Friends", "friends", 254, false, false)
local rush = chip("Rush", "fire", 214, false, false)
local rushLobby = chip("RushLobby", "fire", 296, false, true)

local function reduced(): boolean
	return Feedback.reduced() == true
end

local function popIn(c: Chip)
	if reduced() then
		c.Pop.Scale = 1
		return
	end
	c.Pop.Scale = 0.55
	TweenService:Create(c.Pop, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

local function punch(c: Chip)
	if reduced() then
		return
	end
	c.Pop.Scale = 1.18
	TweenService:Create(c.Pop, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

local function show(c: Chip, on: boolean)
	if c.Shown == on then
		return
	end
	c.Shown = on
	c.Frame.Visible = on
	if on then
		popIn(c)
	end
end

-- m:ss, or 4H 12M, or 1D 04H
local function span(s: number): string
	s = math.max(0, math.floor(s))
	if s >= 86400 then
		return string.format("%dD %02dH", s // 86400, (s % 86400) // 3600)
	elseif s >= 3600 then
		return string.format("%dH %02dM", s // 3600, (s % 3600) // 60)
	end
	return string.format("%d:%02d", s // 60, s % 60)
end

-- a GuiObject's top-left as an offset in this gui (AbsolutePosition counts from below Roblox's top bar in every
-- ScreenGui; this gui ignores the inset, so its own AbsolutePosition is (0, -inset): measured 2026-12-12)
local function rect(o: GuiObject): (Vector2, Vector2)
	return o.AbsolutePosition - gui.AbsolutePosition, o.AbsoluteSize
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

local function sceneOn(): boolean
	local cam = workspace.CurrentCamera
	if (cam and cam.CameraType == Enum.CameraType.Scriptable) or player:GetAttribute("InCutscene") == true
		or player:GetAttribute("EventCutscene") == true then
		return true
	end
	local step = player:GetAttribute("TutStep")
	return typeof(step) == "number" and step > 0
end

local function inHeist(): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true
end

local function now(): number
	return workspace:GetServerTimeNow()
end

-- ===== the playtime gift =====
local function giftFactor(): number
	return if IS_STUDIO and ReplicatedStorage:GetAttribute("DevGiftFast") == true then 6 else 60
end

local function giftFrom(at: number): number -- the previous gift's time (the bar's start)
	local f = giftFactor()
	local prev = 0
	for _, m in Config.Gifts.Minutes do
		local t = m * f
		if t >= at then
			break
		end
		prev = t
	end
	return prev
end

local lastClaim = -math.huge
local function giftTick()
	local at = player:GetAttribute("GiftAt")
	local play = player:GetAttribute("GiftPlay")
	if typeof(at) ~= "number" or typeof(play) ~= "number" then
		show(gift, false)
		return false
	end
	local left = at - play
	if left <= 0 then
		gift.L1.Text = "GIFT READY!"
		gift.Fill.Size = UDim2.fromScale(1, 1)
		if not sceneOn() and os.clock() - lastClaim > 3 then
			lastClaim = os.clock()
			remote:FireServer("Gift")
		end
	else
		gift.L1.Text = "GIFT IN " .. span(left)
		local from = giftFrom(at)
		gift.Fill.Size = UDim2.fromScale(math.clamp((play - from) / math.max(1, at - from), 0, 1), 1)
	end
	return true
end

-- ===== placement =====
local function fit(c: Chip, s: number)
	c.Scale.Scale = s
end

local function place(c: Chip, x: number, y: number)
	c.Frame.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
end

local function heistLayout(s: number, hasGift: boolean)
	local hud = pg:FindFirstChild("HeistHud")
	local plate = hud and hud:FindFirstChild("Mountain")
	local ok = not sceneOn() and plate ~= nil and seen(plate)
	show(rushLobby, false)
	if not ok then
		show(gift, false)
		show(fav, false)
		show(friends, false)
		show(rush, false)
		return
	end
	local pos, size = rect(plate :: GuiObject)
	local h = CHIP_H * s
	-- (review 2026-12-12) what else sits by the plate: HUD's RAID BONUS chip (under it, or beside it on a phone) and
	-- UpgradeRail (12 px under it on a phone). The gift goes under them, or first in the boosts row when there is no room.
	local below = pos.Y + size.Y
	local x = pos.X + size.X + GAP * s
	local raid = (hud :: Instance):FindFirstChild("RaidBonus")
	if raid and seen(raid) then
		local rp, rs = rect(raid :: GuiObject)
		if rp.Y >= pos.Y + size.Y - 2 then
			below = rp.Y + rs.Y
		elseif rp.X >= pos.X + size.X - 2 then
			x = math.max(x, rp.X + rs.X + GAP * s)
		end
	end
	local railGui = pg:FindFirstChild("UpgradeRail")
	local railRoot = railGui and railGui:FindFirstChild("Root")
	local giftInRow = false
	if railRoot and seen(railRoot) then
		local rp = rect(railRoot :: GuiObject)
		local limit = rp.Y
		-- (B, 2026-12-17, record B-2026-12-17-classes-stronger) the ClassBadge docked just above SHOP (its gui's attribute
		-- AboveRail) is the bottom of the room under the plate
		local classBadge = pg:FindFirstChild("WH_ClassBadge")
		local classRoot = classBadge and classBadge:FindFirstChild("Root")
		if classBadge and classBadge:IsA("ScreenGui") and classBadge.Enabled and classBadge:GetAttribute("AboveRail") == true
			and classRoot and seen(classRoot) then
			limit = math.min(limit, rect(classRoot :: GuiObject).Y)
		end
		giftInRow = below + 8 * s + h > limit - 6 * s
	end
	show(gift, hasGift)
	if not giftInRow then
		place(gift, pos.X, below + 8 * s)
	end
	-- the gift right of the plate when there is no room under it (the buff chips that shared this row left: PerkBadges'
	-- buff tray shows the favorite, crew and weekend buffs, A 2026-12-13)
	show(fav, false)
	show(friends, false)
	show(rush, false)
	if giftInRow then
		place(gift, x, pos.Y + (size.Y - h) / 2)
	end
end

-- ===== (B, 2026-12-19, phone UI round 4) the lobby's WEEKEND RUSH chip on a phone =====
-- (user: "unplayable on phones, too full"; tester at the Galaxy A16 preset, 780 x 360: right of the rail the chip sat beside
-- the player, 10.6-11.7 points of the lobby's central half) on a phone (touch + Device.compact) it is a small chip drawn in
-- screen px: two lines in RUSH_H px (WEEKEND RUSH at 11, the gems line at 12 or 11), at most RUSH_MAX_W wide, in the right
-- column right under the top-right stats / NEXT block (WH_LobbyStats as drawn), right-aligned to it and kept out of the
-- screen's central half (shorter words first); one line (RUSH_H1) where two would touch the pass chip; else a slim line
-- under the top banner (WH_LobbyTop); else hidden. Never over the rail, the stats, the banner, the pass chip, a card, PLAY,
-- the XMAS tile or banner, the gift chip, the thumbstick's corner or the jump button: every rect is read as drawn, in this
-- gui's space. The PC, the gamepad and tablets keep the chip as it was.
local TextService = game:GetService("TextService")
local RUSH_H, RUSH_H1, RUSH_MAX_W = 30, 22, 170
local rlStage = rushLobby.Frame:FindFirstChild("Stage") :: Frame
local rlLip = rlStage:FindFirstChild("Lip") :: Frame
local rlBody = rlStage:FindFirstChild("Body") :: Frame
local rlHome: { [Instance]: { [string]: any } } = {} -- the home look's values, put back off the phone
local function keep(o: Instance?, props: { string })
	if o then
		local t = {}
		for _, p in props do
			t[p] = (o :: any)[p]
		end
		rlHome[o] = t
	end
end
keep(rushLobby.Frame, { "Size" })
keep(rlLip, { "Position", "Size" })
keep(rlBody, { "Size" })
keep(rushLobby.Icon, { "Position", "Size" })
for _, l in { rushLobby.L1, rushLobby.L2 } do
	keep(l, { "Position", "Size", "Visible" })
	keep(l:FindFirstChildOfClass("UIStroke"), { "Thickness" })
	keep(l:FindFirstChildOfClass("UITextSizeConstraint"), { "MinTextSize", "MaxTextSize" })
end
for _, o in { rlLip, rlBody } do
	keep(o:FindFirstChildOfClass("UICorner"), { "CornerRadius" })
	keep(o:FindFirstChildOfClass("UIStroke"), { "Thickness" })
end
keep(rushLobby.Button, { "Position", "Size" })
local rushCompact = false -- the phone look is on (its Fit stays 1: screen px)
local rushKey = ""
local function setProps(o: Instance?, props: { [string]: any })
	if o then
		for k, v in props do
			if (o :: any)[k] ~= v then
				(o :: any)[k] = v
			end
		end
	end
end
-- a label's words at exactly `size` px (TextScaled between equal limits)
local function textAt(l: TextLabel, size: number)
	setProps(l:FindFirstChildOfClass("UITextSizeConstraint"), { MinTextSize = size, MaxTextSize = size })
end
-- the phone look, w x h px (two lines at RUSH_H, one at RUSH_H1), or the home look (compact false)
local function rushLook(compact: boolean, w: number?, h: number?)
	if not compact then
		if rushCompact then
			rushCompact = false
			rushKey = ""
			for o, t in rlHome do
				setProps(o, t)
			end
			rushLobby.Scale.Scale = Device.hudScale() -- (this tick too: the heartbeat's fit ran before)
		end
		return
	end
	rushCompact = true
	if rushLobby.Scale.Scale ~= 1 then
		rushLobby.Scale.Scale = 1
	end
	if not w or not h then
		return
	end
	local key = string.format("%d:%d", w, h)
	if key == rushKey then
		return
	end
	rushKey = key
	local two = h >= RUSH_H
	local ic = if two then 22 else 16
	local tx = ic + 8
	setProps(rushLobby.Frame, { Size = UDim2.fromOffset(w, h) })
	setProps(rlLip, { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -2) })
	setProps(rlBody, { Size = UDim2.new(1, 0, 1, -2) })
	for _, o in { rlLip, rlBody } do
		setProps(o:FindFirstChildOfClass("UICorner"), { CornerRadius = UDim.new(0, 9) })
		setProps(o:FindFirstChildOfClass("UIStroke"), { Thickness = 2 })
	end
	setProps(rushLobby.Icon, { Position = UDim2.fromOffset(4, math.floor((h - 2 - ic) / 2)), Size = UDim2.fromOffset(ic, ic) })
	setProps(rushLobby.L1, { Visible = two, Position = UDim2.fromOffset(tx, 2), Size = UDim2.new(1, -tx - 5, 0, 12) })
	setProps(rushLobby.L2, { Visible = true, Position = UDim2.fromOffset(tx, if two then 14 else 2),
		Size = UDim2.new(1, -tx - 5, 0, if two then 13 else h - 6) })
	textAt(rushLobby.L1, 11)
	for _, l in { rushLobby.L1, rushLobby.L2 } do
		setProps(l:FindFirstChildOfClass("UIStroke"), { Thickness = 1.5 })
	end
	local pad = math.ceil((44 - h) / 2) -- (the Tap button keeps a 44 px tap for a mouse; it is hidden on touch)
	setProps(rushLobby.Button, { Position = UDim2.fromOffset(0, -pad), Size = UDim2.new(1, 0, 1, pad * 2) })
end
-- a line's width in px at `size` (+3: the 1.5 px outline each side)
local measured: { [string]: number } = {}
local measuredN = 0
local function textW(str: string, size: number): number
	local key = size .. "|" .. str
	local v = measured[key]
	if not v then
		local ok, r = pcall(function()
			return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(2000, 100)).X
		end)
		v = (if ok then math.ceil(r) else math.ceil(#str * size * 0.62)) + 3
		if measuredN > 200 then
			table.clear(measured)
			measuredN = 0
		end
		measured[key] = v
		measuredN += 1
	end
	return v :: number
end
-- what a lobby screen draws now (its Root's and Stage's visible parts), { x0, y0, x1, y1 } in this gui's space
local function drawnRect(name: string): { number }?
	local g = pg:FindFirstChild(name)
	local r = g and g:FindFirstChild("Root")
	if not (g and g:IsA("ScreenGui") and g.Enabled and r and r:IsA("GuiObject") and r.Visible) then
		return nil
	end
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	local function add(o: Instance)
		if o:IsA("GuiObject") and o.Visible and o.Name ~= "Stage" and o.AbsoluteSize.X > 2 and o.AbsoluteSize.Y > 2 then
			local p, z = rect(o)
			x0, y0 = math.min(x0, p.X), math.min(y0, p.Y)
			x1, y1 = math.max(x1, p.X + z.X), math.max(y1, p.Y + z.Y)
		end
	end
	for _, c in r:GetChildren() do
		add(c)
	end
	local st = r:FindFirstChild("Stage")
	if st and st:IsA("GuiObject") and st.Visible then
		for _, c in st:GetChildren() do
			add(c)
		end
	end
	if x0 == math.huge then
		return nil
	end
	return { x0 - 2, y0 - 2, x1 + 2, y1 + 2 } -- (+2: the outlines)
end
-- Roblox's jump button's top as a distance from the bottom edge, read inside TouchGui (PassAdvisor's rule); else its usual place
local function jumpReserve(): number
	local tg = pg:FindFirstChild("TouchGui")
	local jb = tg and tg:FindFirstChild("JumpButton", true)
	if tg and tg:IsA("ScreenGui") and tg.Enabled and jb and jb:IsA("GuiObject") and jb.Visible and jb.AbsoluteSize.Y > 0 then
		local outer: Instance = jb
		while outer.Parent and outer.Parent ~= tg do
			outer = outer.Parent :: Instance
		end
		if outer ~= jb and outer:IsA("GuiObject") and outer.Size == UDim2.fromScale(1, 1) and outer.Position.Y == UDim.new(0, 0) then
			local shift = if tg.ScreenInsets == Enum.ScreenInsets.None then math.max(0, tg.AbsoluteSize.Y - gui.AbsoluteSize.Y) else 0
			local r = outer.AbsolutePosition.Y + outer.AbsoluteSize.Y - jb.AbsolutePosition.Y - shift
			if r > 0 then
				return r
			end
		end
	end
	local v = gui.AbsoluteSize
	return if math.min(v.X, v.Y) <= 500 then 90 else 210
end
-- places the phone chip with its words; false where no spot is free (secs: time left, or to the start)
local function rushPhone(live: boolean, secs: number): boolean
	local gw, gh = gui.AbsoluteSize.X, gui.AbsoluteSize.Y
	if gw <= 0 or gh <= 0 then
		return false
	end
	local mult = Config.Weekend.GemMultiplier
	local when = span(secs)
	local lines: { string } = if live
		then { string.format("%dX GEMS: %s LEFT", mult, when), string.format("%dX GEMS: %s", mult, when) }
		else { string.format("%dX GEMS IN %s", mult, when) }
	local short = lines[#lines]
	local obs: { { number } } = {}
	local function add(r: { number }?, m: number)
		if r then
			table.insert(obs, { r[1] - m, r[2] - m, r[3] + m, r[4] + m })
		end
	end
	local function addObj(o: GuiObject, m: number)
		local p, z = rect(o)
		add({ p.X, p.Y, p.X + z.X, p.Y + z.Y }, m)
	end
	local stats = drawnRect("WH_LobbyStats")
	local banner = drawnRect("WH_LobbyTop")
	add(stats, 4)
	add(banner, 3)
	add(drawnRect("WH_LobbyRail"), 6)
	add(drawnRect("WH_LobbyPlay"), 6)
	add(drawnRect("WH_XmasTile"), 6)
	add(drawnRect("WH_XmasBanner"), 4)
	local pc = pg:FindFirstChild("WH_PassCard")
	local pr = pc and pc:FindFirstChild("Root")
	if pr and seen(pr) then
		addObj(pr :: GuiObject, 4)
	end
	local ng = pg:FindFirstChild("WH_Nudge")
	if ng and ng:IsA("ScreenGui") and ng.Enabled then
		for _, c in ng:GetChildren() do
			local body = if c:IsA("CanvasGroup") and c.Visible and c.GroupTransparency < 0.95 then c:FindFirstChild("Body") else nil
			if body and body:IsA("GuiObject") and body.Visible and body.AbsoluteSize.Y > 0 then
				addObj(body, 4)
			end
		end
	end
	if gift.Shown and gift.Frame.Visible then
		addObj(gift.Frame, 4)
	end
	table.insert(obs, { -1, gh * 0.45, gw * 0.4, gh + 1 }) -- the thumbstick's corner (it comes where the thumb lands)
	table.insert(obs, { gw - 170, gh - jumpReserve() - 8, gw + 1, gh + 1 }) -- Roblox's jump button
	local cx0, cy0, cx1, cy1 = gw * 0.25, gh * 0.25, gw * 0.75, gh * 0.75 -- the screen's central half
	local function free(x0: number, y0: number, x1: number, y1: number): boolean
		if x0 < 4 or y0 < 4 or x1 > gw - 4 or y1 > gh - 4 then
			return false
		end
		if x0 < cx1 and x1 > cx0 and y0 < cy1 and y1 > cy0 then
			return false
		end
		for _, o in obs do
			if x0 < o[3] and x1 > o[1] and y0 < o[4] and y1 > o[2] then
				return false
			end
		end
		return true
	end
	-- the spots in turn: { anchor (1 right, 0.5 centre, 0 left), x of that anchor, top, lines }
	local spots: { { number } } = {}
	if stats then
		table.insert(spots, { 1, stats[3] - 2, stats[4] + 6, 2 })
		table.insert(spots, { 1, stats[3] - 2, stats[4] + 6, 1 })
	end
	if banner then
		local y = banner[4] + 4
		table.insert(spots, { 0.5, (banner[1] + banner[3]) / 2, y, 1 })
		table.insert(spots, { 1, banner[3] - 2, y, 1 })
		table.insert(spots, { 0, banner[1] + 2, y, 1 })
	end
	local l1w = textW("WEEKEND RUSH", 11)
	for _, sp in spots do
		local two = sp[4] == 2
		local h = if two then RUSH_H else RUSH_H1
		local tx = (if two then 22 else 16) + 8
		for _, words in (if two then lines else { "RUSH " .. short, short }) do
			for _, size in { 12, 11 } do
				local w = math.ceil(tx + math.max(textW(words, size), if two then l1w else 0) + 5)
				local x0 = sp[2] - sp[1] * w
				if w <= RUSH_MAX_W and free(x0, sp[3], x0 + w, sp[3] + h) then
					rushLook(true, w, h)
					rushLobby.L1.Text = "WEEKEND RUSH"
					rushLobby.L2.Text = words
					textAt(rushLobby.L2, size)
					place(rushLobby, x0, sp[3])
					return true
				end
			end
		end
	end
	return false
end

local function lobbyLayout(s: number, hasGift: boolean)
	show(fav, false)
	show(friends, false)
	show(rush, false)
	local railGui = pg:FindFirstChild("WH_LobbyRail")
	local rail = railGui and railGui:FindFirstChild("Root")
	local top = pg:FindFirstChild("WH_LobbyTop")
	local ok = not sceneOn() and rail ~= nil and seen(rail) and (top == nil or (top:IsA("ScreenGui") and top.Enabled))
	if not ok then
		show(gift, false)
		show(rushLobby, false)
		return
	end
	local pos, size = rect(rail :: GuiObject)
	local h = CHIP_H * s
	local inset = GuiService:GetGuiInset()
	-- the gift above the rail; right of the rail's top when there is no room
	local gy = pos.Y - 12 * s - h
	show(gift, hasGift)
	if gy >= inset.Y + 6 then
		place(gift, pos.X, gy)
	else
		place(gift, pos.X + size.X + GAP * s, pos.Y)
	end
	-- WEEKEND RUSH under the rail (live, or starting within a day)
	local live = ReplicatedStorage:GetAttribute("RushLive") == true
	local st = ReplicatedStorage:GetAttribute("RushStart")
	local en = ReplicatedStorage:GetAttribute("RushEnd")
	local t = now()
	local soon = not live and typeof(st) == "number" and st - t <= Config.Weekend.ShowBefore and st > t
	local on = (live and typeof(en) == "number") or soon
	-- (B, 2026-12-19, phone UI round 4) a phone: the compact chip in a free spot (rushPhone above), hidden where none is free
	local phone = Device.input() == "touch" and Device.compact()
	rushLook(phone)
	if on and phone then
		on = rushPhone(live, if live then (en :: number) - t else (st :: number) - t)
	end
	show(rushLobby, on)
	-- (A, 2026-12-19) on touch the Tap button hides: the chip lets the thumbstick's touches through (the tap below)
	local tapB = rushLobby.Button
	if tapB then
		tapB.Visible = Device.input() ~= "touch"
	end
	if on and not phone then -- (B, 2026-12-19, phone UI round 4: a phone's chip is placed by rushPhone)
		rushLobby.L1.Text = "WEEKEND RUSH"
		rushLobby.L2.Text = if live
			then string.format("%dX GEMS: %s LEFT", Config.Weekend.GemMultiplier, span((en :: number) - t))
			else string.format("%dX GEMS IN %s", Config.Weekend.GemMultiplier, span((st :: number) - t))
		-- (B, 2026-12-19, mobile HUD) the rail's bottom is its last tile's: on a phone the root keeps its one-column height
		-- (its tiles in two columns), so the chip went under the screen's bottom (667x375) or half under it (780x360). On
		-- touch it sits right of the rail, level with that tile's bottom: under the rail it was on the thumbstick.
		local bottom = pos.Y + size.Y
		local stage = (rail :: Instance):FindFirstChild("Stage")
		local lowest = -math.huge
		for _, t in (if stage then stage:GetChildren() else {}) do
			if t:IsA("GuiObject") and t.Visible and t.Name:sub(1, 4) == "Tile" and not t.Name:find("Shadow", 1, true) then
				local tp, ts = rect(t)
				lowest = math.max(lowest, tp.Y + ts.Y)
			end
		end
		if lowest > -math.huge then
			bottom = math.min(bottom, lowest)
		end
		local ry = bottom + 16 * s
		local vh = gui.AbsoluteSize.Y
		if ry + h > vh - 8 or Device.input() == "touch" then
			place(rushLobby, pos.X + size.X + GAP * s, bottom - h)
		else
			place(rushLobby, pos.X, ry)
		end
	end
end

local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc < 0.2 then
		return
	end
	acc = 0
	local s = Device.hudScale()
	for _, c in { gift, fav, friends, rush, rushLobby } do
		fit(c, if c == rushLobby and rushCompact then 1 else s) -- (B, 2026-12-19, phone UI round 4: the phone chip in screen px)
	end
	local hasGift = giftTick()
	if inHeist() then
		heistLayout(s, hasGift)
	elseif player:GetAttribute("InLobby") == true then
		lobbyLayout(s, hasGift)
	else
		for _, c in { gift, fav, friends, rush, rushLobby } do
			show(c, false)
		end
	end
end)

-- ===== the lobby's WEEKEND RUSH tap: the next event's RSVP, else the notifications opt-in, else a notice =====
local tapping = false
local function rushTap()
	if tapping then
		return
	end
	tapping = true
	Feedback.play("Click")
	punch(rushLobby)
	local id: string? = nil
	local ok, events = pcall(function()
		return SocialService:GetUpcomingExperienceEventsAsync()
	end)
	if ok and type(events) == "table" then
		for _, e in events do
			if type(e) == "table" and e.HasEnded ~= true and e.Id ~= nil and e.UserRsvpStatus == Enum.RsvpStatus.None then
				id = tostring(e.Id)
				break
			end
		end
	end
	local okC, can = pcall(function()
		return ExperienceNotificationService:CanPromptOptInAsync()
	end)
	if id then
		-- (B, 2026-12-19, phone UI) the shared gate holds the automatic pop-ups while Roblox's prompt is open, as for
		-- SocialPromptClient's prompts (PromptGate.nativeBegin): the RSVP prompt yields until it closes; the opt-in until
		-- OptInPromptClosed (the gate stops counting a prompt after its NATIVE_MAX s by itself)
		local stop = Gate.nativeBegin()
		pcall(function()
			SocialService:PromptRsvpToEventAsync(id :: string)
		end)
		stop()
	elseif okC and can == true then
		local stop = Gate.nativeBegin() -- (B, 2026-12-19, phone UI)
		local closed = ExperienceNotificationService.OptInPromptClosed:Connect(function()
			stop()
		end)
		task.delay(120, function()
			closed:Disconnect()
			stop()
		end)
		local okP = pcall(function()
			ExperienceNotificationService:PromptOptIn()
		end)
		if not okP then
			closed:Disconnect()
			stop()
		end
	else
		Feedback.notice(string.format("%dX GEMS IN EVERY HEIST ALL WEEKEND", Config.Weekend.GemMultiplier), "info")
	end
	task.wait(1)
	tapping = false
end
local tapButton = rushLobby.Button
if tapButton then
	tapButton.Activated:Connect(rushTap) -- mouse and gamepad (on touch the button is hidden)
end

-- (A, 2026-12-19, record A-2026-12-19-phone-popups-movement; user: no pop-up may stop a phone player from moving) On
-- touch the chip has no button, so the touches on it reach Roblox's thumbstick. The Tap button sank them: a thumb put
-- there to walk did not move the character and opened Roblox's modal RSVP / opt-in prompt instead. Here a short tap
-- on the chip (no drag) counts: the first one shows the notice, a second one within ARM_S runs rushTap.
local TAP_S, TAP_PX, ARM_S = 0.35, 14, 4
local touches: { [InputObject]: { At: Vector2, T: number } } = {}
local armedUntil = 0
local function onChip(p: Vector3): boolean
	local f = rushLobby.Frame
	if not rushLobby.Shown or not f.Visible then
		return false
	end
	local a, z = f.AbsolutePosition, f.AbsoluteSize
	return p.X >= a.X and p.X <= a.X + z.X and p.Y >= a.Y and p.Y <= a.Y + z.Y
end
UserInputService.InputBegan:Connect(function(input: InputObject)
	if input.UserInputType ~= Enum.UserInputType.Touch or (tapButton and tapButton.Visible) then
		return -- the visible button takes its own taps
	end
	if onChip(input.Position) then
		touches[input] = { At = Vector2.new(input.Position.X, input.Position.Y), T = os.clock() }
	end
end)
UserInputService.InputEnded:Connect(function(input: InputObject)
	local t = touches[input]
	if not t then
		return
	end
	touches[input] = nil
	local p = Vector2.new(input.Position.X, input.Position.Y)
	if os.clock() - t.T > TAP_S or (p - t.At).Magnitude > TAP_PX or not onChip(input.Position) then
		return -- a drag (the thumbstick) or a long press: not a tap
	end
	if os.clock() < armedUntil then
		armedUntil = 0
		task.spawn(rushTap)
	else
		armedUntil = os.clock() + ARM_S
		Feedback.play("Click")
		punch(rushLobby)
		Feedback.notice(string.format("%dX GEMS ALL WEEKEND! TAP AGAIN FOR A REMINDER", Config.Weekend.GemMultiplier), "info")
	end
end)

-- ===== messages from the server =====
remote.OnClientEvent:Connect(function(what: any, a: any, b: any)
	if what == "Gift" then
		local gems = tonumber(b) or 0
		if gems > 0 then
			Feedback.play("Gem")
			Feedback.notice(string.format("+%d GEMS: PLAYTIME GIFT", gems), "gems")
			if gift.Shown then
				punch(gift)
				Feedback.float(gift.Icon, "+" .. gems, GEM)
			end
		end
	elseif what == "FavBuff" then
		local bonus = tonumber(a) or 0
		local secs = tonumber(b) or 0
		Feedback.play("Success")
		Feedback.notice(string.format("THANKS! +%d%% TOKENS FOR %d MIN", math.floor(bonus * 100 + 0.5), math.floor(secs / 60 + 0.5)), "good")
	end
end)
