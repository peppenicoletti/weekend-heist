--!strict
-- EventHUD (Agent B, 2026-11-16, record B-2026-11-16-world-events): the world events' HUD, built and driven by
-- EventController. Clean "soft pill" style (user 2026-11-16: "questa gui del timer non mi piace deve essere piu clean non
-- cosi meccanica"; answer: "Pillola morbida"; it replaced the tactical panel).
--   * One rounded pill under the vault bar: an emoji icon, plain Builder Sans text, a simple time, a soft hint chip, and a
--     thin rounded line along its bottom for progress. Modes:
--       NEXT     "Next event  2:41  ● Bonus / ▲ Danger", the line fills up as the event gets close
--                (EventState NextAt / NextIn / NextSpan / NextKind / NextPaused, EventSystem's forecast).
--       WARNING  "Token Rain  starts in 0:08", the line drains, the outline glows softly in the event's colour.
--       RAIN     "Token Rain  0:14  +156", the line drains with the time left.
--       RAID     "Guard Raid  7 / 10 left", the line shows the guards left.
--       BOSS     "Juggernaut  1,300 HP  Lv 2", the line is its health (smooth, with a light trail); Enraged / Stunned chips.
--     Mode changes crossfade the content (no snapping); the pill fades and slides in and out.
--   * Title(): a big clean centre title with a soft shadow that pops in and fades.
--   * Health(): a small pill above the slots with a heart, the number and a thin rounded bar (green / amber / red).
--   * Everything eases with dt; texts, colours and sizes are written only when they change.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig"))

local BOLD = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
local HEAVY = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
local MEDIUM = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium)
local hex = Color3.fromHex
local PILL, WHITE, SOFT = hex("12151C"), Color3.new(1, 1, 1), hex("B9C2D3")
local GOOD, BAD, AMBER = hex("4BE38A"), hex("FF5A64"), hex("FFC14D")
local ACCENT: { [string]: Color3 } = { TokenRain = hex("FFD15C"), GemRain = hex("5CD6FF"), GuardRaid = hex("FF5A64"), Juggernaut = hex("B57BFF") }
local ICON: { [string]: string } = { NEXT = "\u{23F1}\u{FE0F}", TokenRain = "\u{1F4B0}", GemRain = "\u{1F48E}", GuardRaid = "\u{1F6A8}", Juggernaut = "\u{1F480}" }
local NAME: { [string]: string } = { TokenRain = "Token Rain", GemRain = "Gem Rain", GuardRaid = "Guard Raid", Juggernaut = "Juggernaut" }
local TOP = 98 -- the pill's top, under the vault bar
local HEIGHT = 42

export type Deps = {
	State: Instance, -- ReplicatedStorage.EventState
	InMenu: () -> boolean,
	BossModel: () -> Model?,
	Collected: () -> { [string]: number },
	Fmt: (number) -> string,
}

local EventHUD = {}
EventHUD.__index = EventHUD

local function mk(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function label(parent: Instance, name: string, font: Font, size: number, color: Color3, order: number): TextLabel
	return mk("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = font, TextSize = size, TextColor3 = color, Text = "",
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, HEIGHT - 8), LayoutOrder = order, ZIndex = 12,
	}, parent)
end

local function setText(l: TextLabel, s: string)
	if l.Text ~= s then
		l.Text = s
	end
end

-- a row slot: hidden when empty, so the row's spacing stays even
local function setSlot(l: TextLabel, s: string)
	setText(l, s)
	local on = s ~= ""
	if l.Visible ~= on then
		l.Visible = on
	end
end

local function setProp(o: any, prop: string, v: any)
	if o[prop] ~= v then
		o[prop] = v
	end
end

-- m:ss (events are minutes apart)
local function clock(sec: number): string
	local s = math.max(0, math.ceil(sec))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function ease(dt: number, rate: number): number
	return 1 - math.exp(-dt * rate)
end

function EventHUD.new(gui: ScreenGui, deps: Deps)
	local self = setmetatable({}, EventHUD) :: any
	self.Deps = deps
	self.Mode = "HIDDEN"
	self.Id = ""
	self.Shown = false
	self.T = 0
	self.Line = 0 -- shown progress (0..1), eased
	self.Trail = 0
	self.Rolled = 0
	self.Accent = SOFT

	-- ===== the pill =====
	local root = mk("CanvasGroup", { Name = "EventHUD", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, TOP - 10), Size = UDim2.fromOffset(600, HEIGHT + 8), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 10 }, gui)
	local pill = mk("Frame", { Name = "Pill", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromOffset(0, HEIGHT), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = PILL, BackgroundTransparency = 0.22, ZIndex = 10 }, root)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, pill)
	local stroke = mk("UIStroke", { Color = WHITE, Thickness = 1, Transparency = 0.86, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, pill)
	mk("UISizeConstraint", { MinSize = Vector2.new(250, HEIGHT) }, pill)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 2) }, pill)
	-- the content row (crossfaded on mode changes through its own CanvasGroup)
	local content = mk("CanvasGroup", { Name = "Content", BackgroundTransparency = 1, Size = UDim2.fromOffset(0, HEIGHT - 6), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 11 }, pill)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, content)
	local icon = label(content, "Icon", BOLD, 19, WHITE, 1)
	local title = label(content, "Title", BOLD, 17, WHITE, 2)
	local value = label(content, "Value", HEAVY, 19, WHITE, 3)
	local extra = label(content, "Extra", MEDIUM, 15, SOFT, 4)
	local chip = mk("Frame", { Name = "Chip", BackgroundColor3 = GOOD, BackgroundTransparency = 0.82, Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 5, Visible = false, ZIndex = 12 }, content)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, chip)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, chip)
	local chipText = mk("TextLabel", { Name = "Text", BackgroundTransparency = 1, FontFace = BOLD, TextSize = 13, TextColor3 = GOOD, Text = "", AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1), ZIndex = 13 }, chip)
	-- the progress line along the bottom
	local track = mk("Frame", { Name = "Line", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -4), Size = UDim2.new(1, -4, 0, 3), BackgroundColor3 = WHITE, BackgroundTransparency = 0.88, ZIndex = 12 }, pill)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
	local trail = mk("Frame", { Name = "Trail", Size = UDim2.fromScale(0, 1), BackgroundColor3 = WHITE, BackgroundTransparency = 0.55, ZIndex = 13 }, track)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, trail)
	local fill = mk("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = SOFT, ZIndex = 14 }, track)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)

	self.Root, self.Pill, self.Stroke, self.Content = root, pill, stroke, content
	self.Icon, self.TitleL, self.Value, self.Extra, self.Chip, self.ChipText = icon, title, value, extra, chip, chipText
	self.Fill, self.TrailF = fill, trail

	-- ===== centre title =====
	local band = mk("CanvasGroup", { Name = "EventTitle", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.32), Size = UDim2.fromOffset(900, 100), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 20 }, gui)
	local scale = mk("UIScale", { Scale = 1 }, band)
	local big = mk("TextLabel", { Name = "Title", BackgroundTransparency = 1, FontFace = HEAVY, TextSize = 48, TextColor3 = WHITE, Text = "", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.new(1, 0, 0, 54), ZIndex = 21 }, band)
	mk("UIStroke", { Color = hex("0B0D12"), Thickness = 3, Transparency = 0.35 }, big)
	local sub = mk("TextLabel", { Name = "Sub", BackgroundTransparency = 1, FontFace = MEDIUM, TextSize = 19, TextColor3 = WHITE, TextTransparency = 0.1, Text = "", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 62), Size = UDim2.new(1, 0, 0, 24), ZIndex = 21 }, band)
	mk("UIStroke", { Color = hex("0B0D12"), Thickness = 2, Transparency = 0.45 }, sub)
	self.Band, self.BandScale, self.BigTitle, self.BigSub = band, scale, big, sub
	self.TitleToken = 0

	-- ===== health =====
	local hp = mk("CanvasGroup", { Name = "Health", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -110), Size = UDim2.fromOffset(230, 32), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 8 }, gui)
	local hpPill = mk("Frame", { BackgroundColor3 = PILL, BackgroundTransparency = 0.22, Size = UDim2.fromScale(1, 1), ZIndex = 8 }, hp)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, hpPill)
	local hpStroke = mk("UIStroke", { Color = WHITE, Thickness = 1, Transparency = 0.86, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, hpPill)
	mk("TextLabel", { BackgroundTransparency = 1, FontFace = BOLD, TextSize = 15, TextColor3 = BAD, Text = "\u{2764}", Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0, 18, 1, 0), ZIndex = 9 }, hpPill)
	local hpNum = mk("TextLabel", { BackgroundTransparency = 1, FontFace = HEAVY, TextSize = 16, TextColor3 = WHITE, Text = "100", TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0, 36, 1, 0), ZIndex = 9 }, hpPill)
	local hpTrack = mk("Frame", { BackgroundColor3 = WHITE, BackgroundTransparency = 0.86, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 36, 0.5, 0), Size = UDim2.new(1, -86, 0, 6), ZIndex = 9 }, hpPill)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, hpTrack)
	local hpTrail = mk("Frame", { BackgroundColor3 = WHITE, BackgroundTransparency = 0.5, Size = UDim2.fromScale(1, 1), ZIndex = 10 }, hpTrack)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, hpTrail)
	local hpFill = mk("Frame", { BackgroundColor3 = GOOD, Size = UDim2.fromScale(1, 1), ZIndex = 11 }, hpTrack)
	mk("UICorner", { CornerRadius = UDim.new(1, 0) }, hpFill)
	self.Hp, self.HpStroke, self.HpNum, self.HpTrail, self.HpFill = hp, hpStroke, hpNum, hpTrail, hpFill
	self.HpTrailFrac = 1
	self.HpColorFrac = 1
	return self
end

-- ===== modes =====
function EventHUD:_chip(s: string, c: Color3?)
	if s == "" then
		setProp(self.Chip, "Visible", false)
		return
	end
	setProp(self.Chip, "Visible", true)
	setText(self.ChipText, s)
	local col = c or SOFT
	setProp(self.ChipText, "TextColor3", col)
	setProp(self.Chip, "BackgroundColor3", col)
end

function EventHUD:_decide(): (string, string)
	local d = self.Deps
	local st = d.State
	if d.InMenu() or st:GetAttribute("GameOver") == true then
		return "HIDDEN", ""
	end
	local phase = st:GetAttribute("Phase")
	local id = st:GetAttribute("Event")
	if phase == "Warning" and typeof(id) == "string" and EventConfig.Events[id] then
		return "WARNING", id
	elseif phase == "Active" and typeof(id) == "string" and EventConfig.Events[id] then
		if id == "TokenRain" or id == "GemRain" then
			return "RAIN", id
		elseif id == "GuardRaid" then
			return "RAID", id
		elseif id == "Juggernaut" then
			return "BOSS", id
		end
	elseif phase == "Idle" and (typeof(st:GetAttribute("NextAt")) == "number" or typeof(st:GetAttribute("NextIn")) == "number") then
		return "NEXT", ""
	end
	return "HIDDEN", ""
end

function EventHUD:_switch(mode: string, id: string)
	local wasShown = self.Shown
	self.Mode, self.Id = mode, id
	if mode == "HIDDEN" then
		if self.Shown then
			self.Shown = false
			TweenService:Create(self.Root, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0, TOP - 10) }):Play()
		end
		return
	end
	self.Accent = if mode == "NEXT" then SOFT else (ACCENT[id] or AMBER)
	setSlot(self.Icon, ICON[if mode == "NEXT" then "NEXT" else id] or "")
	setSlot(self.TitleL, if mode == "NEXT" then "Next event" else (NAME[id] or id))
	setProp(self.Stroke, "Color", WHITE)
	setProp(self.Stroke, "Transparency", 0.86)
	setProp(self.Fill, "BackgroundColor3", self.Accent)
	if mode == "RAIN" then
		self.Rolled = 0
	end
	if mode == "BOSS" then
		self.Line, self.Trail = 1, 1
	end
	if not wasShown then
		self.Shown = true
		self.Root.Position = UDim2.new(0.5, 0, 0, TOP - 10)
		TweenService:Create(self.Root, TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { GroupTransparency = 0, Position = UDim2.new(0.5, 0, 0, TOP) }):Play()
	else
		-- a soft crossfade of the content
		self.Content.GroupTransparency = 1
		TweenService:Create(self.Content, TweenInfo.new(0.3, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { GroupTransparency = 0 }):Play()
	end
end

function EventHUD:_line(target: number, dt: number, trail: boolean)
	self.Line += (target - self.Line) * ease(dt, 10)
	if math.abs(target - self.Line) < 0.001 then
		self.Line = target
	end
	setProp(self.Fill, "Size", UDim2.fromScale(math.clamp(self.Line, 0, 1), 1))
	if trail then
		self.Trail = if self.Trail > self.Line then math.max(self.Line, self.Trail - 0.3 * dt) else self.Line
	else
		self.Trail = self.Line
	end
	setProp(self.TrailF, "Size", UDim2.fromScale(math.clamp(self.Trail, 0, 1), 1))
end

function EventHUD:Step(dt: number)
	self.T += dt
	local mode, id = self:_decide()
	if mode ~= self.Mode or id ~= self.Id then
		self:_switch(mode, id)
	end
	if mode == "HIDDEN" then
		return
	end
	local d = self.Deps
	local st = d.State
	local now = workspace:GetServerTimeNow()
	if mode == "NEXT" then
		local at = st:GetAttribute("NextAt")
		local paused = st:GetAttribute("NextPaused") == true or typeof(at) ~= "number"
		local left = if paused then ((st:GetAttribute("NextIn") or 0) :: number) else math.max(0, (at :: number) - now)
		local span = math.max(1, (st:GetAttribute("NextSpan") or 420) :: number)
		local kind = st:GetAttribute("NextKind")
		setSlot(self.Value, clock(left))
		setSlot(self.Extra, "")
		if paused then
			self:_chip("Paused", SOFT)
		elseif kind == "Good" then
			self:_chip("\u{25CF} Bonus", GOOD)
		elseif kind == "Bad" then
			self:_chip("\u{25B2} Danger", BAD)
		else
			self:_chip("", nil)
		end
		setProp(self.Fill, "BackgroundColor3", if kind == "Bad" then BAD elseif kind == "Good" then GOOD else SOFT)
		self:_line(1 - left / span, dt, false)
	elseif mode == "WARNING" then
		local ev = EventConfig.Events[id]
		local left = math.max(0, ((st:GetAttribute("StartsAt") or now) :: number) - now)
		setSlot(self.Value, "")
		setSlot(self.Extra, "starts in " .. clock(left))
		setProp(self.Extra, "TextColor3", SOFT)
		self:_chip(if ev.Good then "\u{25CF} Bonus" else "\u{25B2} Danger", if ev.Good then GOOD else BAD)
		-- a soft glow of the outline in the event's colour
		setProp(self.Stroke, "Color", self.Accent)
		self.Stroke.Transparency = 0.35 + 0.35 * (0.5 + 0.5 * math.cos(self.T * 5))
		self:_line(left / EventConfig.Warning, dt, false)
	elseif mode == "RAIN" then
		local left = math.max(0, ((st:GetAttribute("EndsAt") or now) :: number) - now)
		local got = d.Collected()[if id == "TokenRain" then "Token" else "Gem"] or 0
		self.Rolled += (got - self.Rolled) * ease(dt, 10)
		if math.abs(got - self.Rolled) < 0.5 then
			self.Rolled = got
		end
		setSlot(self.Value, clock(left))
		setSlot(self.Extra, "+" .. d.Fmt(math.floor(self.Rolled + 0.5)))
		setProp(self.Extra, "TextColor3", self.Accent)
		self:_chip("", nil)
		self:_line(left / EventConfig.Rain.Duration, dt, false)
	elseif mode == "RAID" then
		local left = (st:GetAttribute("GuardsLeft") or 0) :: number
		local total = math.max(1, (st:GetAttribute("GuardsTotal") or 1) :: number)
		setSlot(self.Value, left .. " / " .. total)
		setSlot(self.Extra, "left")
		setProp(self.Extra, "TextColor3", SOFT)
		self:_chip("Raid " .. tostring(st:GetAttribute("RaidNo") or 1), self.Accent)
		self:_line(left / total, dt, true)
	elseif mode == "BOSS" then
		local m = d.BossModel()
		local h = if m then (m:GetAttribute("Health") or 0) :: number else (st:GetAttribute("BossHealth") or 0) :: number
		local mx = if m then (m:GetAttribute("MaxHealth") or 1) :: number else (st:GetAttribute("BossMax") or 1) :: number
		local lv = (if m then m:GetAttribute("Level") else nil) or st:GetAttribute("BossLevel") or 1
		setSlot(self.Value, d.Fmt(math.ceil(h)) .. " HP")
		setSlot(self.Extra, "Lv " .. tostring(lv))
		setProp(self.Extra, "TextColor3", SOFT)
		local enraged = m and m:GetAttribute("Enraged") == true
		local stunned = m and m:GetAttribute("Act") == "Stun"
		if stunned then
			self:_chip("Stunned \u{00D7}2", AMBER)
		elseif enraged then
			self:_chip("Enraged", BAD)
		else
			self:_chip("", nil)
		end
		setProp(self.Fill, "BackgroundColor3", if enraged then BAD else self.Accent)
		self:_line(math.clamp(h / math.max(1, mx), 0, 1), dt, true)
	end
end

-- ===== centre title =====
function EventHUD:Title(title: string, sub: string, color: Color3, _tag: string?)
	self.TitleToken += 1
	local my = self.TitleToken
	setText(self.BigTitle, title)
	setText(self.BigSub, sub)
	self.BigTitle.TextColor3 = color
	local band = self.Band
	band.GroupTransparency = 1
	self.BandScale.Scale = 0.9
	TweenService:Create(band, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { GroupTransparency = 0 }):Play()
	TweenService:Create(self.BandScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(2.2, function()
		if my ~= self.TitleToken then
			return
		end
		TweenService:Create(band, TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.In), { GroupTransparency = 1 }):Play()
	end)
end

-- ===== health =====
function EventHUD:Health(health: number, maxHealth: number, show: boolean, dt: number)
	local frac = if maxHealth > 0 then math.clamp(health / maxHealth, 0, 1) else 0
	setProp(self.HpFill, "Size", UDim2.fromScale(frac, 1))
	-- the colour slides from green to amber to red
	self.HpColorFrac += (frac - self.HpColorFrac) * ease(dt, 8)
	local cf = self.HpColorFrac
	local col = if cf > 0.5 then AMBER:Lerp(GOOD, math.clamp((cf - 0.5) / 0.25, 0, 1)) else BAD:Lerp(AMBER, math.clamp((cf - 0.2) / 0.3, 0, 1))
	setProp(self.HpFill, "BackgroundColor3", col)
	self.HpTrailFrac = if self.HpTrailFrac > frac then math.max(frac, self.HpTrailFrac - 0.5 * dt) else frac
	setProp(self.HpTrail, "Size", UDim2.fromScale(self.HpTrailFrac, 1))
	setText(self.HpNum, tostring(math.ceil(health)))
	local target = if show then 0 else 1
	local a = self.Hp.GroupTransparency
	if math.abs(a - target) > 0.002 then
		self.Hp.GroupTransparency = a + (target - a) * ease(dt, 8)
	elseif a ~= target then
		self.Hp.GroupTransparency = target
	end
end

function EventHUD:HealthHit()
	local s = self.HpStroke
	s.Color = BAD
	s.Transparency = 0.2
	TweenService:Create(s, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { Color = WHITE, Transparency = 0.86 }):Play()
end

return EventHUD
