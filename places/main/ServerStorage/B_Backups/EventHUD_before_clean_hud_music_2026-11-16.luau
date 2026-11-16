--!strict
-- EventHUD (Agent B, 2026-11-16, record B-2026-11-16-world-events): the world events' tactical HUD, built and driven by
-- EventController (user 2026-11-16: "metti un timer per il prossimo evento, migliora la ui degli eventi rendi tutto piu
-- fluido e piu tecnico"; answers: "HUD tattico", the timer shows a good / bad hint).
--   * One panel under the vault bar that morphs between modes (size tween, a sweep line on every change):
--       NEXT     idle: T-mm:ss.d to the next event's warning, segments filling up, a BONUS / HOSTILE hint chip
--                (EventState NextAt / NextSpan / NextIn / NextKind / NextPaused, EventSystem's forecast).
--       WARNING  the event's name, T- to its start, segments draining, the border pulsing.
--       RAIN     time left, segments draining, the value picked up rolling up.
--       RAID     hostiles left / total, one segment per guard, RAID n.
--       BOSS     the juggernaut's health (smooth fill, ghost trail, 10 % ticks), LV n, ENRAGED / STUNNED chips.
--   * Title(): the big centre title, a band whose accent rules open from the middle.
--   * Health(): the health readout above the slots (segmented bar, ghost trail), shown when hurt or in a bad event.
--   * Everything eases with dt (the same speed at any frame rate); texts, colours and sizes are written only when they
--     change.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig"))

local MONO = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
local MONO_MED = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Medium)
local HEAD = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
local hex = Color3.fromHex
local PANEL, TEXT, DIM, LINE = hex("0B0F17"), hex("EAF0FA"), hex("8D9AB2"), hex("2A3446")
local GOOD, BAD, AMBER = hex("3DFF8A"), hex("FF3B4A"), hex("FFB23B")
local ACCENT: { [string]: Color3 } = { TokenRain = hex("FFC830"), GemRain = hex("3FD3FF"), GuardRaid = hex("FF3B4A"), Juggernaut = hex("B45CFF") }
local SEGS = 15
local SIZE = { NEXT = Vector2.new(330, 62), EVENT = Vector2.new(470, 62), BOSS = Vector2.new(470, 80) }
local TOP = 95 -- the panel's top, just under the vault bar
local QUINT = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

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

local function text(parent: Instance, name: string, font: Font, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = mk("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = font, TextSize = size, TextColor3 = color, Text = "", TextXAlignment = Enum.TextXAlignment.Left }, parent)
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end

local function setText(l: TextLabel, s: string)
	if l.Text ~= s then
		l.Text = s
	end
end

local function setColor(o: any, prop: string, c: Color3)
	if o[prop] ~= c then
		o[prop] = c
	end
end

-- T-mm:ss.d
local function clock(sec: number): string
	sec = math.max(0, sec)
	local ds = math.floor(sec * 10)
	return string.format("T-%02d:%02d.%d", ds // 600, (ds // 10) % 60, ds % 10)
end

local function ease(dt: number, rate: number): number
	return 1 - math.exp(-dt * rate)
end

-- four L-shaped corner brackets just outside a frame
local function brackets(parent: GuiObject, color: Color3, z: number): { Frame }
	local list = {}
	for _, c in { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } do
		local x, y = c[1], c[2]
		local ox, oy = if x == 0 then -3 else 3, if y == 0 then -3 else 3
		table.insert(list, mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = color, AnchorPoint = Vector2.new(x, y), Position = UDim2.new(x, ox, y, oy), Size = UDim2.fromOffset(12, 2), ZIndex = z }, parent))
		table.insert(list, mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = color, AnchorPoint = Vector2.new(x, y), Position = UDim2.new(x, ox, y, oy), Size = UDim2.fromOffset(2, 12), ZIndex = z }, parent))
	end
	return list
end

function EventHUD.new(gui: ScreenGui, deps: Deps)
	local self = setmetatable({}, EventHUD) :: any
	self.Deps = deps
	self.Mode = "HIDDEN"
	self.Id = ""
	self.Accent = DIM
	self.Shown = false
	self.T = 0
	self.SegKey = ""
	self.Rolled = 0
	self.BossFrac = 1
	self.BossGhost = 1

	-- ===== the event panel =====
	local root = mk("CanvasGroup", { Name = "EventHUD", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, TOP - 14), Size = UDim2.fromOffset(SIZE.NEXT.X, SIZE.NEXT.Y), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 10 }, gui)
	local bg = mk("Frame", { Name = "Panel", BorderSizePixel = 0, BackgroundColor3 = PANEL, BackgroundTransparency = 0.12, Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8), ZIndex = 10 }, root)
	mk("UICorner", { CornerRadius = UDim.new(0, 3) }, bg)
	local stroke = mk("UIStroke", { Color = DIM, Thickness = 1.5, Transparency = 0.2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, bg)
	local topLine = mk("Frame", { Name = "TopLine", BorderSizePixel = 0, BackgroundColor3 = DIM, Size = UDim2.new(1, 0, 0, 2), ZIndex = 11 }, bg)
	mk("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.6, 0.55), NumberSequenceKeypoint.new(1, 1) }) }, topLine)
	local corners = brackets(bg, DIM, 12)
	local header = text(bg, "Header", MONO_MED, 13, DIM, { Position = UDim2.fromOffset(10, 5), Size = UDim2.new(1, -150, 0, 16), ZIndex = 12, TextTruncate = Enum.TextTruncate.AtEnd })
	local chip = mk("Frame", { Name = "Chip", BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 5), Size = UDim2.fromOffset(0, 16), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = DIM, ZIndex = 12 }, bg)
	mk("UICorner", { CornerRadius = UDim.new(0, 2) }, chip)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, chip)
	local chipText = text(chip, "Text", MONO, 12, PANEL, { Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 13 })
	local readout = text(bg, "Readout", MONO, 28, TEXT, { Position = UDim2.fromOffset(10, 20), Size = UDim2.fromOffset(190, 32), ZIndex = 12 })
	local info = text(bg, "Info", MONO_MED, 12, DIM, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 23), Size = UDim2.fromOffset(240, 14), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 12 })
	local segRow = mk("Frame", { Name = "Segments", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 41), Size = UDim2.fromOffset(240, 8), ZIndex = 12 }, bg)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, segRow)
	local segs: { Frame } = {}
	for i = 1, SEGS do
		segs[i] = mk("Frame", { Name = "S" .. i, BorderSizePixel = 0, BackgroundColor3 = LINE, Size = UDim2.fromOffset(10, 8), LayoutOrder = i, ZIndex = 12 }, segRow)
	end
	local bossBar = mk("Frame", { Name = "BossBar", BorderSizePixel = 0, BackgroundColor3 = LINE, Position = UDim2.fromOffset(10, 58), Size = UDim2.new(1, -20, 0, 10), Visible = false, ZIndex = 12 }, bg)
	local bossGhost = mk("Frame", { Name = "Ghost", BorderSizePixel = 0, BackgroundColor3 = TEXT, BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1), ZIndex = 13 }, bossBar)
	local bossFill = mk("Frame", { Name = "Fill", BorderSizePixel = 0, BackgroundColor3 = ACCENT.Juggernaut, Size = UDim2.fromScale(1, 1), ZIndex = 14 }, bossBar)
	mk("UIGradient", { Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 210)), Rotation = 90 }, bossFill)
	for i = 1, 9 do
		mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = PANEL, BackgroundTransparency = 0.25, Position = UDim2.new(i / 10, 0, 0, 0), Size = UDim2.new(0, 1, 1, 0), ZIndex = 15 }, bossBar)
	end
	local sweep = mk("Frame", { Name = "Sweep", BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1), Position = UDim2.new(0, -60, 0, 0), Size = UDim2.new(0, 60, 1, 0), BackgroundTransparency = 0.55, Visible = false, ZIndex = 16 }, bg)
	mk("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.2), NumberSequenceKeypoint.new(1, 1) }) }, sweep)

	self.Root, self.Bg, self.Stroke, self.TopLine, self.Corners = root, bg, stroke, topLine, corners
	self.Header, self.Chip, self.ChipText, self.Readout, self.Info = header, chip, chipText, readout, info
	self.Segs, self.SegRow, self.BossBar, self.BossGhostF, self.BossFillF, self.Sweep = segs, segRow, bossBar, bossGhost, bossFill, sweep

	-- ===== the centre title =====
	local band = mk("CanvasGroup", { Name = "EventTitle", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.33), Size = UDim2.fromOffset(760, 96), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 20 }, gui)
	local shade = mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = PANEL, BackgroundTransparency = 0.2, Size = UDim2.fromScale(1, 1), ZIndex = 20 }, band)
	mk("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.22, 0.1), NumberSequenceKeypoint.new(0.78, 0.1), NumberSequenceKeypoint.new(1, 1) }) }, shade)
	local rules = {}
	for _, y in { 0, 1 } do
		table.insert(rules, mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = DIM, AnchorPoint = Vector2.new(0.5, y), Position = UDim2.fromScale(0.5, y), Size = UDim2.new(0, 0, 0, 2), ZIndex = 21 }, band))
	end
	local tag = text(band, "Tag", MONO_MED, 13, DIM, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 21 })
	local title = text(band, "Title", HEAD, 44, TEXT, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 22), Size = UDim2.new(1, 0, 0, 46), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 21 })
	local sub = text(band, "Sub", MONO_MED, 15, DIM, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 68), Size = UDim2.new(1, 0, 0, 18), TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 21 })
	self.Band, self.Rules, self.TitleTag, self.TitleText, self.TitleSub = band, rules, tag, title, sub
	self.TitleToken = 0

	-- ===== the health readout =====
	local hp = mk("CanvasGroup", { Name = "Health", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -108), Size = UDim2.fromOffset(268, 34), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 8 }, gui)
	local hpBg = mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = PANEL, BackgroundTransparency = 0.12, Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8), ZIndex = 8 }, hp)
	mk("UICorner", { CornerRadius = UDim.new(0, 3) }, hpBg)
	local hpStroke = mk("UIStroke", { Color = LINE, Thickness = 1.5, Transparency = 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, hpBg)
	text(hpBg, "Tag", MONO_MED, 12, DIM, { Position = UDim2.fromOffset(9, 0), Size = UDim2.new(0, 24, 1, 0), Text = "HP", ZIndex = 9 })
	local hpNum = text(hpBg, "Value", MONO, 16, TEXT, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -9, 0, 0), Size = UDim2.new(0, 40, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, Text = "100", ZIndex = 9 })
	local hpBar = mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = LINE, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 36, 0.5, 0), Size = UDim2.new(1, -90, 0, 8), ZIndex = 9 }, hpBg)
	local hpGhost = mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = TEXT, BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1), ZIndex = 10 }, hpBar)
	local hpFill = mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = GOOD, Size = UDim2.fromScale(1, 1), ZIndex = 11 }, hpBar)
	for i = 1, 9 do
		mk("Frame", { BorderSizePixel = 0, BackgroundColor3 = PANEL, Position = UDim2.new(i / 10, 0, 0, 0), Size = UDim2.new(0, 2, 1, 0), ZIndex = 12 }, hpBar)
	end
	self.Hp, self.HpStroke, self.HpNum, self.HpGhost, self.HpFill = hp, hpStroke, hpNum, hpGhost, hpFill
	self.HpGhostFrac = 1
	return self
end

-- ===== mode switching =====
function EventHUD:_size(v: Vector2)
	TweenService:Create(self.Root, QUINT, { Size = UDim2.fromOffset(v.X, v.Y) }):Play()
end

function EventHUD:_accent(c: Color3)
	if self.Accent == c then
		return
	end
	self.Accent = c
	self.Stroke.Color = c
	self.TopLine.BackgroundColor3 = c
	for _, f in self.Corners do
		f.BackgroundColor3 = c
	end
end

function EventHUD:_chip(s: string, c: Color3)
	setText(self.ChipText, s)
	setColor(self.Chip, "BackgroundColor3", c)
end

function EventHUD:_segs(total: number, lit: number, color: Color3, blink: boolean)
	local key = total .. "/" .. lit .. "/" .. color:ToHex() .. (if blink then "b" else "")
	if key == self.SegKey then
		return
	end
	self.SegKey = key
	for i, f in self.Segs do
		f.Visible = i <= total
		local on = i <= lit
		if on and blink and i == lit then
			f.BackgroundColor3 = LINE
		else
			f.BackgroundColor3 = if on then color else LINE
		end
	end
end

function EventHUD:_switch(mode: string, id: string)
	local was = self.Mode
	self.Mode, self.Id = mode, id
	self.SegKey = ""
	if mode == "HIDDEN" then
		if self.Shown then
			self.Shown = false
			TweenService:Create(self.Root, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0, TOP - 14) }):Play()
		end
		return
	end
	local ev = EventConfig.Events[id]
	local accent = if mode == "NEXT" then DIM else (ACCENT[id] or AMBER)
	self:_accent(accent)
	self.BossBar.Visible = mode == "BOSS"
	self:_size(if mode == "NEXT" then SIZE.NEXT elseif mode == "BOSS" then SIZE.BOSS else SIZE.EVENT)
	if mode == "NEXT" then
		setText(self.Header, "NEXT EVENT")
	else
		setText(self.Header, "EVENT // " .. (if ev then string.upper(ev.Name) else id))
	end
	setColor(self.Readout, "TextColor3", TEXT)
	setColor(self.Info, "TextColor3", DIM)
	self.Stroke.Transparency = 0.2
	if mode == "RAIN" then
		self.Rolled = 0
	elseif mode == "BOSS" then
		self.BossFrac, self.BossGhost = 1, 1
	end
	if not self.Shown then
		self.Shown = true
		self.Root.Position = UDim2.new(0.5, 0, 0, TOP - 14)
		TweenService:Create(self.Root, QUINT, { GroupTransparency = 0, Position = UDim2.new(0.5, 0, 0, TOP) }):Play()
	end
	if was ~= "HIDDEN" or mode ~= "NEXT" then
		-- a light sweep across the panel marks the change
		local sw = self.Sweep
		sw.Visible = true
		sw.Position = UDim2.new(0, -60, 0, 0)
		local tw = TweenService:Create(sw, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = UDim2.new(1, 0, 0, 0) })
		tw.Completed:Connect(function()
			sw.Visible = false
		end)
		tw:Play()
	end
end

-- which mode the event state asks for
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
		local soon = left <= 30
		setText(self.Readout, clock(left))
		setColor(self.Readout, "TextColor3", if soon then AMBER else TEXT)
		local lit = math.clamp(math.floor((1 - left / span) * 12 + 0.5), 0, 12)
		local blink = soon and math.floor(self.T * 4) % 2 == 0
		if paused then
			self:_chip("PAUSED", DIM)
			setText(self.Info, "")
		elseif kind == "Good" then
			self:_chip("\u{25CF} BONUS", GOOD)
			setText(self.Info, if soon then "INBOUND" else "FORECAST")
		elseif kind == "Bad" then
			self:_chip("\u{25B2} HOSTILE", BAD)
			setText(self.Info, if soon then "INBOUND" else "FORECAST")
		else
			self:_chip("\u{25CC} UNKNOWN", DIM)
			setText(self.Info, "")
		end
		self:_segs(12, lit, if kind == "Bad" then BAD elseif kind == "Good" then GOOD else DIM, blink)
	elseif mode == "WARNING" then
		local ev = EventConfig.Events[id]
		local left = math.max(0, ((st:GetAttribute("StartsAt") or now) :: number) - now)
		setText(self.Readout, clock(left))
		self:_chip(if ev.Good then "\u{25CF} BONUS" else "\u{25B2} HOSTILE", if ev.Good then GOOD else BAD)
		setText(self.Info, if ev.Good then "INBOUND // STAND BY" else "INCOMING // ARM UP")
		local lit = math.clamp(math.ceil(left / EventConfig.Warning * 12), 0, 12)
		self:_segs(12, lit, self.Accent, math.floor(self.T * 5) % 2 == 0)
		self.Stroke.Transparency = 0.1 + 0.55 * (0.5 + 0.5 * math.sin(self.T * 10))
	elseif mode == "RAIN" then
		local left = math.max(0, ((st:GetAttribute("EndsAt") or now) :: number) - now)
		setText(self.Readout, clock(left))
		local got = d.Collected()[if id == "TokenRain" then "Token" else "Gem"] or 0
		self.Rolled += (got - self.Rolled) * ease(dt, 10)
		if math.abs(got - self.Rolled) < 0.5 then
			self.Rolled = got
		end
		setText(self.Info, "+" .. d.Fmt(math.floor(self.Rolled + 0.5)) .. (if id == "TokenRain" then " TOKENS" else " GEMS"))
		setColor(self.Info, "TextColor3", self.Accent)
		self:_chip("COLLECT", self.Accent)
		self:_segs(12, math.clamp(math.ceil(left / EventConfig.Rain.Duration * 12), 0, 12), self.Accent, false)
	elseif mode == "RAID" then
		local left = (st:GetAttribute("GuardsLeft") or 0) :: number
		local total = math.max(1, (st:GetAttribute("GuardsTotal") or 1) :: number)
		setText(self.Readout, string.format("%02d/%02d", left, total))
		setText(self.Info, "HOSTILES REMAINING")
		setColor(self.Info, "TextColor3", DIM)
		self:_chip("RAID " .. tostring(st:GetAttribute("RaidNo") or 1), self.Accent)
		self:_segs(math.min(SEGS, total), math.min(SEGS, left), self.Accent, false)
	elseif mode == "BOSS" then
		local m = d.BossModel()
		local h = if m then (m:GetAttribute("Health") or 0) :: number else (st:GetAttribute("BossHealth") or 0) :: number
		local mx = if m then (m:GetAttribute("MaxHealth") or 1) :: number else (st:GetAttribute("BossMax") or 1) :: number
		local lv = (if m then m:GetAttribute("Level") else nil) or st:GetAttribute("BossLevel") or 1
		local frac = math.clamp(h / math.max(1, mx), 0, 1)
		self.BossFrac += (frac - self.BossFrac) * ease(dt, 14)
		self.BossGhost = if self.BossGhost > self.BossFrac then math.max(self.BossFrac, self.BossGhost - 0.35 * dt) else self.BossFrac
		local fs = UDim2.fromScale(self.BossFrac, 1)
		if self.BossFillF.Size ~= fs then
			self.BossFillF.Size = fs
		end
		local gs = UDim2.fromScale(self.BossGhost, 1)
		if self.BossGhostF.Size ~= gs then
			self.BossGhostF.Size = gs
		end
		setText(self.Readout, d.Fmt(math.ceil(h)))
		setText(self.Info, "/ " .. d.Fmt(mx) .. " HP")
		setColor(self.Info, "TextColor3", DIM)
		local enraged = m and m:GetAttribute("Enraged") == true
		local stunned = m and m:GetAttribute("Act") == "Stun"
		if stunned then
			self:_chip("LV " .. tostring(lv) .. " // STUNNED x2", AMBER)
		elseif enraged then
			self:_chip("LV " .. tostring(lv) .. " // ENRAGED", BAD)
		else
			self:_chip("LV " .. tostring(lv), self.Accent)
		end
		setColor(self.BossFillF, "BackgroundColor3", if enraged then BAD else self.Accent)
		self:_segs(0, 0, self.Accent, false)
	end
end

-- ===== centre title =====
function EventHUD:Title(title: string, sub: string, color: Color3, tag: string?)
	self.TitleToken += 1
	local my = self.TitleToken
	local band = self.Band
	setText(self.TitleText, string.upper(title))
	setText(self.TitleSub, string.upper(sub))
	setText(self.TitleTag, tag or "// EVENT")
	self.TitleTag.TextColor3 = color
	for _, r in self.Rules do
		r.BackgroundColor3 = color
		r.Size = UDim2.new(0, 0, 0, 2)
		TweenService:Create(r, TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Size = UDim2.new(0.86, 0, 0, 2) }):Play()
	end
	band.GroupTransparency = 1
	band.Position = UDim2.new(0.5, 0, 0.33, 10)
	TweenService:Create(band, TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { GroupTransparency = 0, Position = UDim2.fromScale(0.5, 0.33) }):Play()
	task.delay(2.1, function()
		if my ~= self.TitleToken then
			return
		end
		TweenService:Create(band, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0.33, -8) }):Play()
	end)
end

-- ===== health =====
function EventHUD:Health(health: number, maxHealth: number, show: boolean, dt: number)
	local frac = if maxHealth > 0 then math.clamp(health / maxHealth, 0, 1) else 0
	local fill = self.HpFill
	local fs = UDim2.fromScale(frac, 1)
	if fill.Size ~= fs then
		fill.Size = fs
	end
	setColor(fill, "BackgroundColor3", if frac > 0.5 then GOOD elseif frac > 0.25 then AMBER else BAD)
	self.HpGhostFrac = if self.HpGhostFrac > frac then math.max(frac, self.HpGhostFrac - 0.6 * dt) else frac
	local gs = UDim2.fromScale(self.HpGhostFrac, 1)
	if self.HpGhost.Size ~= gs then
		self.HpGhost.Size = gs
	end
	setText(self.HpNum, tostring(math.ceil(health)))
	local target = if show then 0 else 1
	local a = self.Hp.GroupTransparency
	if math.abs(a - target) > 0.002 then
		self.Hp.GroupTransparency = a + (target - a) * ease(dt, 9)
	elseif a ~= target then
		self.Hp.GroupTransparency = target
	end
end

function EventHUD:HealthHit()
	local s = self.HpStroke
	s.Color = BAD
	TweenService:Create(s, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Color = LINE }):Play()
end

return EventHUD
