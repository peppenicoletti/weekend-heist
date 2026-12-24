--!strict
-- NoticeText (Agent A, 2026-11-24, user: "sostituisci le scritte pillola di quando succede qualcosa con scritte piu grandi
-- e meglio gradite dalla prospettiva di un player ... falle piu engaging ... togliere del tutto il background a pillola";
-- approved before/after mockup). The look of a notice when something happens: big outlined words with no background (the
-- kit's title look: Fredoka One, a thick black outline and a hard black drop copy), a short headline in the kind's colour
-- with the detail in white under it, the icon beside the headline. In: a Back-eased pop with a small tilt that settles
-- (and a shine across good news); out: a short rise and fade. Reduced motion: fade only.
-- Placed in the top-centre stack each time one shows: 8 px under the heist objective block (and under the zone title
-- and the event line when they show); on a small screen it keeps to the middle band, so it never reaches the quest panel
-- or the left tiles (HUD layout audit's zone map, 2026-11-24).
--   NoticeText.split(message) -> headline, detail?   "Not enough tokens: X costs 4500" -> "NOT ENOUGH TOKENS!", "X COSTS 4,500"
--   NoticeText.new(holder) -> banner   holder: a CanvasGroup (its UIScale "Fit", if any, is the caller's); the banner
--                                      sizes it to 1000 x 200 design px and builds its parts inside a "Body" frame
--   banner:show(message, kind[, icon][, hold]) -> seconds on screen   kind "good" | "bad" | "info" | "gems"; icon an
--                                      image id; hold the seconds before it leaves (default 1.6, a refusal 2.1, +0.4
--                                      with a detail line)
--   banner.body                        the frame to shake on a refusal (the holder keeps its placement)
--   banner.slim                        (B, 2026-12-19, phone UI) set true (HUD): on a small screen (Device.compact), with no
--                                      window open, the words are ONE line under the top stack, never lower than 30% of
--                                      the screen; elsewhere, and for a banner without it (CrewClient), as before
-- Client only.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device"))
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing) every banner that shows tells the shared gate (Shared/PromptGate): the
-- gap before the next automatic pop-up; a good / gems one is a reward moment
local Gate = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any

local NoticeText = {}

local player = Players.LocalPlayer
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)

-- headline fill, top to bottom
local PALETTE: { [string]: { Color3 } } = {
	good = { Color3.fromHex("D8FF73"), Color3.fromHex("5ED400") }, -- done
	bad = { Color3.fromHex("FF7A55"), Color3.fromHex("E8141F") }, -- refused
	info = { Color3.fromHex("FFF27A"), Color3.fromHex("FFB61A") },
	gems = { Color3.fromHex("9CF6FF"), Color3.fromHex("22B8FF") },
}
NoticeText.Palette = PALETTE

-- design px (the holder's UIScale turns them into screen px)
local W, H = 1000, 200
local CX = W / 2
local HEAD, HEAD_MIN = 60, 36
local SUB, SUB_MIN = 28, 20
local ICON = 68
local ICON_GAP = 10
local TOP = 30 -- headline top inside the body (room for the pop's overshoot and tilt: the CanvasGroup clips)
local SLIM = 34 -- (B, 2026-12-19, phone UI) banner.slim's line at most (design px: about 20 px at a phone's 0.58, under 30 px with its outline, drop and icon)

local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
end

local function width(text: string, size: number): number
	return TextService:GetTextSize(text, size, Enum.Font.FredokaOne, Vector2.new(100000, 1000)).X
end

local function commas(s: string): string
	return (string.gsub(s, "%d%d%d%d+", function(d: string)
		local r = string.reverse((string.gsub(string.reverse(d), "(%d%d%d)", "%1,")))
		return (string.gsub(r, "^,", ""))
	end))
end

-- the words before ": " (or a trailing "(...)", or the first "! ") are the headline; the rest is the detail
function NoticeText.split(message: string): (string, string?)
	local m = string.upper(commas(message))
	local head, detail = string.match(m, "^(.-)%s*%((.-)%)%s*$")
	if not head or head == "" then
		head, detail = string.match(m, "^(.-):%s+(.+)$")
	end
	if not head or head == "" then
		head, detail = string.match(m, "^(.-!)%s+(.+)$")
	end
	if not head or head == "" then
		head, detail = m, nil
	end
	local h = head :: string
	if not string.match(h, "[!%?%.]$") then
		h ..= "!"
	end
	return h, detail
end

local function label(parent: Instance, name: string, z: number, colour: Color3, stroke: number?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = FONT
	l.TextColor3 = colour
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.ZIndex = z
	l.Text = ""
	if stroke then
		local s = Instance.new("UIStroke")
		s.Thickness = stroke
		s.Color = BLACK
		s.LineJoinMode = Enum.LineJoinMode.Round
		s.Parent = l
	end
	l.Parent = parent
	return l
end

-- the bottom (absolute px) of a GuiObject that is on screen, else nil
local function bottomOf(g: Instance?): number?
	if not g or not g:IsA("GuiObject") or not g.Visible or g.AbsoluteSize.Y < 2 then
		return nil
	end
	local a = g.Parent
	while a and a:IsA("GuiObject") do
		if not a.Visible then
			return nil
		end
		a = a.Parent
	end
	local sg = g:FindFirstAncestorOfClass("ScreenGui")
	if sg and not sg.Enabled then
		return nil
	end
	if g:IsA("TextLabel") and (g.Text == "" or g.TextTransparency > 0.9) then
		return nil
	end
	return g.AbsolutePosition.Y + g.AbsoluteSize.Y
end

-- (B, 2026-12-01, mobile UI round 2 R2-H2) the lowest edge of a panel and everything drawn inside it (the quest strip's HIDE button
-- hangs outside the strip's own Root frame on a tablet), nil when the panel is not on screen. Decorative bits more than 120 px under
-- the panel's own bottom are ignored.
local function treeBottom(root: Instance): number?
	local best = bottomOf(root)
	if not best then
		return nil
	end
	local limit = best + 120
	for _, d in root:GetDescendants() do
		if d:IsA("GuiObject") then
			local b = bottomOf(d)
			if b and b > best and b < limit then
				best = b
			end
		end
	end
	return best
end

-- (B, 2026-12-01, mobile UI round 2 R2-H2) a phone or a tablet: the arrangements below leave the desktop and the gamepad as they were
local function phoneLike(): boolean
	return Device.compact() or Device.input() == "touch"
end

-- (B, 2026-12-01, mobile UI round 2 R2-H2) a window or the revive card is open: the kit's windows (ScreenGuis with FolkStud "lobby" /
-- "upgrade", the upgrades window, the furnace window, the daily reward, the results panel), the game settings window, the wheel and the
-- revive card. A window that has a Root which is hidden does not count.
local function isWindowGui(g: Instance): boolean
	if not (g:IsA("ScreenGui") and g.Enabled and g.Name ~= "WH_Notice") then
		return false
	end
	local kind = g:GetAttribute("FolkStud")
	local n = g.Name
	if n == "WH_Revive" or n == "WH_Wheel" or n == "WH_GameSettings" or kind == "lobby" or kind == "upgrade" then
		local root = g:FindFirstChild("Root")
		return not (root and root:IsA("GuiObject") and not root.Visible)
	end
	return false
end
local function windowOpen(): boolean
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return false
	end
	for _, g in pg:GetChildren() do
		if isWindowGui(g) then
			return true
		end
	end
	return false
end

-- (B, 2026-12-01, mobile UI round 2 R2-H2b) the highest drawn edge of the open windows (absolute px), nil when none shows.
-- Full-screen shades and the decorations around a window (rays, glows, shines, sparkles) do not count.
local SKIP_DECOR = { "Ray", "Glow", "Shine", "Spark" }
local function drawn(d: GuiObject): boolean
	local a: Instance? = d
	while a and a:IsA("GuiObject") do
		if not (a :: GuiObject).Visible then
			return false
		end
		a = a.Parent
	end
	if d:IsA("TextLabel") or d:IsA("TextButton") then
		local t = d :: any
		if t.Text ~= "" and t.TextTransparency < 0.95 then
			return true
		end
	end
	if (d:IsA("ImageLabel") or d:IsA("ImageButton")) and (d :: any).Image ~= "" and (d :: any).ImageTransparency < 0.95 then
		return true
	end
	return d.BackgroundTransparency < 0.95
end
local function openWindowTop(): number?
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return nil
	end
	local full = Device.viewport().Y * 0.9
	local best: number? = nil
	for _, g in pg:GetChildren() do
		if isWindowGui(g) then
			for _, d in g:GetDescendants() do
				if d:IsA("GuiObject") and d.AbsoluteSize.X > 2 and d.AbsoluteSize.Y > 2 and d.AbsoluteSize.Y < full then
					local skip = false
					for _, word in SKIP_DECOR do
						if string.find(d.Name, word, 1, true) then
							skip = true
							break
						end
					end
					if not skip and drawn(d) then
						local y = d.AbsolutePosition.Y
						if not best or y < best then
							best = y
						end
					end
				end
			end
		end
	end
	return best
end

local eventLine: Instance? = nil
-- where a notice's top goes (absolute px, the same origin as AbsolutePosition)
local function stackBottom(): number
	local pg = player:FindFirstChildOfClass("PlayerGui")
	local bottom: number? = nil
	local function take(g: Instance?)
		local b = bottomOf(g)
		if b and (not bottom or b > bottom) then
			bottom = b
		end
	end
	local hud = pg and pg:FindFirstChild("HeistHud")
	if hud and hud:IsA("ScreenGui") and hud.Enabled then
		local top = hud:FindFirstChild("Top")
		if top then
			for _, name in { "Objective", "Bar", "BarShadow", "DifficultyTag", "ZoneTitle" } do
				take(top:FindFirstChild(name))
			end
		end
		-- (Agent A, 2026-11-24, HUD layout) the quest / tutorial panel took the bar's place at the top centre: under it too
		for _, name in { "WH_Tutorial", "WH_Quests" } do
			local g = pg and pg:FindFirstChild(name)
			local r = g and g:IsA("ScreenGui") and g:FindFirstChild("Root")
			local st = r and r:FindFirstChild("Stage")
			if r and st and st:IsA("GuiObject") and st.Visible then
				if phoneLike() then
					-- (B, 2026-12-01, mobile UI round 2 R2-H2) under everything the panel draws (its HIDE button too), not only its Root
					local tb = treeBottom(r)
					if tb and (not bottom or tb > bottom) then
						bottom = tb
					end
				else
					take(r)
				end
			end
		end
		-- the event line (EventController) sits under the same stack while an event runs
		if pg and (not eventLine or not eventLine.Parent) then
			eventLine = nil
			for _, sg in pg:GetChildren() do
				local line = sg:IsA("ScreenGui") and sg:FindFirstChild("EventLine")
				if line then
					eventLine = line
					break
				end
			end
		end
		take(eventLine)
	end
	if not bottom and pg then
		-- the lobby: under its top block when it shows
		local lobby = pg:FindFirstChild("WH_LobbyTop")
		local root = lobby and lobby:FindFirstChild("Root")
		take(root)
	end
	if bottom then
		return bottom :: number
	end
	local inset = GuiService:GetGuiInset()
	return Device.viewport().Y * 0.16 - inset.Y
end

export type Banner = {
	holder: CanvasGroup,
	body: Frame,
	show: (self: Banner, message: string, kind: string, icon: string?, holdFor: number?, alert: boolean?) -> number,
}

function NoticeText.new(holder: CanvasGroup): Banner
	-- the old pill parts, kept but hidden
	for _, c in holder:GetChildren() do
		if c:IsA("GuiObject") then
			c.Visible = false
		end
	end
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Size = UDim2.fromOffset(W, H)
	holder.GroupTransparency = 1

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.AnchorPoint = Vector2.new(0.5, 0.5)
	body.Position = UDim2.fromScale(0.5, 0.5)
	body.Size = UDim2.fromOffset(W, H)
	body.Parent = holder
	local pop = Instance.new("UIScale")
	pop.Name = "Pop"
	pop.Parent = body

	local titleDrop = label(body, "TitleDrop", 1, BLACK, 5.5)
	local title = label(body, "Title", 3, WHITE, 5.5)
	local fill = Instance.new("UIGradient")
	fill.Rotation = 90
	fill.Parent = title
	local shine = label(body, "Shine", 4, WHITE, nil)
	local glint = Instance.new("UIGradient")
	glint.Rotation = 20
	glint.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.3),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	glint.Parent = shine
	shine.Visible = false
	local subDrop = label(body, "SubDrop", 1, BLACK, 4)
	local sub = label(body, "Sub", 3, WHITE, 4)
	local function image(name: string, z: number): ImageLabel
		local i = Instance.new("ImageLabel")
		i.Name = name
		i.BackgroundTransparency = 1
		i.AnchorPoint = Vector2.new(0.5, 0.5)
		i.Size = UDim2.fromOffset(ICON, ICON)
		i.Rotation = -8
		i.ZIndex = z
		i.Visible = false
		i.Parent = body
		return i
	end
	local iconDrop = image("IconDrop", 1)
	iconDrop.ImageColor3 = BLACK
	local icon = image("Icon", 3)

	local turn = 0
	local tweens: { Tween } = {}
	local function run(obj: Instance, info: TweenInfo, goal: { [string]: any })
		local tw = TweenService:Create(obj, info, goal)
		table.insert(tweens, tw)
		tw:Play()
		return tw
	end

	local banner = { holder = holder, body = body } :: any

	function banner.show(_self: Banner, message: string, kind: string, iconImage: string?, holdFor: number?, alert: boolean?): number
		turn += 1
		Gate.noticeShown(kind, alert)
		local myTurn = turn
		for _, tw in tweens do
			tw:Cancel()
		end
		table.clear(tweens)

		-- room: the middle band (the quest panel and the left tiles stay clear on a small screen)
		local fit = holder:FindFirstChildOfClass("UIScale")
		local k = if fit then math.max(fit.Scale, 0.1) else 1
		local vp = Device.viewport()
		local band = if Device.compact() then vp.X * 0.34 else math.min(760, vp.X * 0.6)
		-- (B, 2026-12-19, phone UI) banner.slim on a small screen: one line under the quest strip, nearly as wide as the screen's
		-- middle half (still short of the pass card, below)
		local slimWanted = banner.slim == true and Device.compact()
		if slimWanted then
			band = vp.X * 0.46
		end
		-- (B, 2026-12-01, mobile UI audit N1) on touch the band also stops short of the pass card at the right (a tablet's 760 px
		-- reached it: the toast's words crossed the card's name); the quest strip is cleared by stackBottom (its Root now holds HIDE)
		-- (B, 2026-12-19, phone UI) only where the card's rect meets the words' rows: its rect is read here and the limit used once
		-- the words are placed (below); the phone lobby's chip at the bottom right no longer narrows a notice at the top
		local pcRect: Rect? = nil
		if Device.input() == "touch" or Device.compact() then
			local pcGui = player:FindFirstChildOfClass("PlayerGui")
			local pcLayer = pcGui and pcGui:FindFirstChild("WH_PassCard")
			local pcRoot = pcLayer and pcLayer:IsA("ScreenGui") and pcLayer.Enabled and pcLayer:FindFirstChild("Root")
			local pcCard = pcRoot and pcRoot:FindFirstChild("Card")
			if pcRoot and pcRoot:IsA("GuiObject") and pcCard and pcCard:IsA("GuiObject") and pcCard.Visible and pcRoot.AbsoluteSize.X > 0 then
				pcRect = Rect.new(pcRoot.AbsolutePosition, pcRoot.AbsolutePosition + pcRoot.AbsoluteSize) -- (B, 2026-12-19, phone UI)
			end
		end
		local maxW = math.min(840, band / k)

		local head, detail = NoticeText.split(message)
		local hasIcon = typeof(iconImage) == "string" and iconImage ~= ""
		local layer = holder:FindFirstAncestorOfClass("ScreenGui")
		local originY = if layer then layer.AbsolutePosition.Y else 0
		-- (B, 2026-12-01, mobile UI round 2 R2-H2b) on a phone or tablet with a window (or the revive card) open, the words go into
		-- the free band over it: from the screen's top, right of Roblox's own buttons, down to the window's top edge. Smaller to
		-- fit, the detail line dropped if it would be unreadable; when even the headline is not readable there they go to the
		-- screen's bottom (R2-H2) instead. Before, they lay over the window's title and tabs (GEM RAIN INCOMING over HOT MACHINES).
		local bar: { top: number, bottom: number, left: number, right: number }? = nil
		if layer and phoneLike() and windowOpen() then
			local winTop = openWindowTop()
			local tbi = GuiService.TopbarInset
			local left = if tbi.Width > 0 then tbi.Min.X + 6 else 8
			local right = (if tbi.Width > 0 then tbi.Max.X else vp.X) - 8
			local top = layer.AbsolutePosition.Y + 3
			if winTop and winTop - 3 - top >= 22 and right - left >= 200 then
				bar = { top = top, bottom = winTop - 3, left = left, right = right }
			end
		end
		local contentLow = 0 -- (B, 2026-12-01, R2-H2) the lowest design px of the words inside the holder
		-- lays the words out at f times the design sizes in mw design px; oneLine: no second line and no size floors (the
		-- caller checks they stay readable); withDetail: the white line under the headline. Returns the sizes used.
		local function layout(mw: number, f: number, oneLine: boolean, withDetail: boolean): (number, number?)
			local room = math.max(120, mw - (if hasIcon then ICON + ICON_GAP else 0))
			local headMax = math.max(1, math.floor(HEAD * f))
			local hs = headMax
			local hw = width(head, hs)
			local headLines = 1
			if hw > room then
				hs = math.max(1, math.floor(headMax * room / hw))
				if not oneLine and hs < HEAD_MIN then
					hs = HEAD_MIN
					headLines = 2
				end
				hw = math.min(width(head, hs), room)
			end
			local headH = math.floor(hs * 1.08) * headLines
			local headY = TOP + headH / 2
			contentLow = TOP + headH + 6
			local tx = if hasIcon then CX + (ICON + ICON_GAP) / 2 else CX
			for _, l in { title, titleDrop, shine } do
				l.Text = head
				l.TextSize = hs
				l.TextWrapped = headLines > 1
				l.Size = UDim2.fromOffset(if headLines > 1 then room else hw + 40, headH + 8)
				l.Position = UDim2.fromOffset(tx, if l == titleDrop then headY + 6 else headY)
			end
			local leftEdge = tx - hw / 2
			icon.Visible = hasIcon
			iconDrop.Visible = hasIcon
			if hasIcon then
				icon.Image = iconImage :: string
				iconDrop.Image = iconImage :: string
				local ix = leftEdge - ICON_GAP - ICON / 2
				local iy = TOP + math.min(headH, hs * 1.08) / 2 + 2
				icon.Position = UDim2.fromOffset(ix, iy)
				iconDrop.Position = UDim2.fromOffset(ix, iy + 6)
			end
			local showDetail = detail ~= nil and withDetail
			sub.Visible = showDetail
			subDrop.Visible = showDetail
			local used: number? = nil
			if showDetail then
				local subMax = math.max(1, math.floor(SUB * f))
				local ss = subMax
				local sw = width(detail :: string, ss)
				local subLines = 1
				if sw > mw then
					ss = math.max(1, math.floor(subMax * mw / sw))
					if not oneLine and ss < SUB_MIN then
						ss = SUB_MIN
						subLines = 2
					end
				end
				used = ss
				local subH = math.floor(ss * 1.12) * subLines
				local subY = TOP + headH + 10 + subH / 2
				contentLow = subY + subH / 2 + 6
				for _, l in { sub, subDrop } do
					l.Text = detail :: string
					l.TextSize = ss
					l.TextWrapped = subLines > 1
					l.Size = UDim2.fromOffset(mw, subH + 6)
					l.Position = UDim2.fromOffset(CX, if l == subDrop then subY + 3 else subY)
				end
			end
			return hs, used
		end
		-- (B, 2026-12-19, phone UI) banner.slim on a small screen: ONE line, the headline and, when it still reads at 15 px, the
		-- detail after it; at most SLIM design px, never under 13 px on screen; the icon shrinks to the line
		local function slimLayout(mw: number)
			local is = math.floor(SLIM * 1.15)
			local room = math.max(120, mw - (if hasIcon then is + ICON_GAP else 0))
			local text = head
			if detail ~= nil then
				local both = head .. " " .. (detail :: string)
				if SLIM * math.min(1, room / width(both, SLIM)) * k >= 15 then
					text = both
				end
			end
			local hs = SLIM
			local hw = width(text, hs)
			if hw > room then
				hs = math.max(math.ceil(13 / k), math.floor(SLIM * room / hw))
				hw = math.min(width(text, hs), room)
			end
			local headH = math.floor(hs * 1.08)
			local headY = TOP + headH / 2
			contentLow = TOP + headH + 6
			local tx = if hasIcon then CX + (is + ICON_GAP) / 2 else CX
			for _, l in { title, titleDrop, shine } do
				l.Text = text
				l.TextSize = hs
				l.TextWrapped = false
				l.Size = UDim2.fromOffset(hw + 40, headH + 8)
				l.Position = UDim2.fromOffset(tx, if l == titleDrop then headY + 6 else headY)
			end
			icon.Visible = hasIcon
			iconDrop.Visible = hasIcon
			if hasIcon then
				icon.Image = iconImage :: string
				iconDrop.Image = iconImage :: string
				local ix = tx - hw / 2 - ICON_GAP - is / 2
				for _, i in { icon, iconDrop } do
					i.Size = UDim2.fromOffset(is, is)
				end
				icon.Position = UDim2.fromOffset(ix, headY)
				iconDrop.Position = UDim2.fromOffset(ix, headY + 4)
			end
			sub.Visible = false
			subDrop.Visible = false
		end
		if bar then
			local b = bar :: any
			local mw = math.min(840, (b.right - b.left) / k)
			local availH = (b.bottom - b.top) / k
			-- the largest sizes that fit the band's height
			local function fitted(withDetail: boolean): (number, number?)
				local f = 1
				for _ = 1, 4 do
					layout(mw, f, true, withDetail)
					local need = contentLow - TOP
					if need <= availH then
						break
					end
					f *= availH / need
				end
				return layout(mw, f, true, withDetail)
			end
			local hs, ss = fitted(true)
			if detail ~= nil and (ss == nil or ss * k < 10) then
				hs = fitted(false) -- the detail would be unreadable up there: the headline alone, as big as the band allows
			end
			if hs * k < 13 then
				bar = nil -- the headline would not be readable up there either
			end
		end
		-- (B, 2026-12-19, phone UI) banner.slim on a small screen with no window open: ONE line (slimLayout); the icon's size
		-- comes back for the other layouts
		local slim = slimWanted and not bar and not windowOpen()
		for _, i in { icon, iconDrop } do
			i.Size = UDim2.fromOffset(ICON, ICON)
		end
		if slim then
			slimLayout(maxW)
		elseif not bar then
			layout(maxW, 1, false, true)
		end
		local pal = PALETTE[kind] or PALETTE.info
		fill.Color = ColorSequence.new(pal[1], pal[2])

		-- placement: 8 px under the top-centre stack (the layer's origin may sit under the top bar)
		-- (B, 2026-12-01, mobile UI round 2 R2-H2) on a phone or tablet, while a window or the revive card is open the words go to the
		-- band over it (R2-H2b, above) or else to the bottom of the screen; otherwise under the top stack as before
		local placedVp = vp
		local function place(low: boolean)
			if low and bar and layer then
				local b = bar :: any
				local h = (contentLow - TOP) * k
				local cx = (b.left + b.right) / 2
				holder.Position = UDim2.new(0, cx - layer.AbsolutePosition.X, 0, b.top + math.max(0, (b.bottom - b.top - h) / 2) - originY - TOP * k)
			elseif low and layer then
				local bottomEdge = layer.AbsolutePosition.Y + layer.AbsoluteSize.Y
				holder.Position = UDim2.new(0.5, 0, 0, bottomEdge - 8 - contentLow * k - originY)
			elseif slim then
				-- (B, 2026-12-19, phone UI) the slim line: its outline's top 3 px under the stack (the quest strip or its folded tab;
				-- the zone title or the event line when they show), its bottom never lower than 30% of the screen (absolute y: the
				-- screen's top is -GuiInset.Y)
				local lowest = vp.Y * 0.3 - GuiService:GetGuiInset().Y - (contentLow - TOP) * k
				holder.Position = UDim2.new(0.5, 0, 0, math.min(stackBottom() + 3, lowest) - originY - TOP * k)
			else
				-- (the headline's letters start about 6 design px under TOP, so they land 8 px under the stack)
				holder.Position = UDim2.new(0.5, 0, 0, stackBottom() + 8 - originY - (TOP + 6) * k)
			end
		end
		local placedLow = bar ~= nil or (phoneLike() and windowOpen())
		place(placedLow)
		-- (B, 2026-12-19, phone UI) the pass card's limit (N1 above): the words, as placed, narrow to stay 8 px left of the card
		-- only when their rows meet its rect, both in AbsolutePosition space (the holder's top is originY + its Y offset, the
		-- words from TOP - 6 to contentLow design px under it; the band's centre is the layer's), then are laid out and placed
		-- again. The band over a window (bar) keeps its own width, as before.
		if pcRect and not bar and layer then
			local r = pcRect :: Rect
			local top = originY + holder.Position.Y.Offset
			if top + (TOP - 6) * k < r.Max.Y and top + contentLow * k > r.Min.Y then
				local centre = layer.AbsolutePosition.X + layer.AbsoluteSize.X / 2
				local limitW = math.max(160, 2 * (r.Min.X - 8 - centre)) / k
				if limitW < maxW then
					maxW = limitW
					if slim then
						slimLayout(maxW)
					else
						layout(maxW, 1, false, true)
					end
					place(placedLow)
				end
			end
		end
		-- a window that opens (or closes) while the words are up moves them too; so does a new screen size (the band is then
		-- measured for the old one: the bottom of the screen instead)
		task.spawn(function()
			local t0 = os.clock()
			while turn == myTurn and os.clock() - t0 < 6 and holder.GroupTransparency < 0.99 do
				task.wait(0.1)
				local want = phoneLike() and windowOpen()
				local now = Device.viewport()
				if turn == myTurn and (want ~= placedLow or now ~= placedVp) then
					if now ~= placedVp then
						bar = nil
						placedVp = now
					end
					placedLow = want
					place(want)
				end
			end
		end)

		-- in
		body.Position = UDim2.fromScale(0.5, 0.5)
		shine.Visible = false
		local calm = reduced()
		if calm then
			pop.Scale = 1
			body.Rotation = 0
			holder.GroupTransparency = 1
			run(holder, TweenInfo.new(0.12), { GroupTransparency = 0 })
		else
			pop.Scale = 0.55
			body.Rotation = if kind == "bad" then 5 else -5
			holder.GroupTransparency = 0.4
			run(pop, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			run(body, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = 0 })
			run(holder, TweenInfo.new(0.08), { GroupTransparency = 0 })
			if kind == "good" or kind == "gems" then
				task.delay(0.16, function()
					if turn ~= myTurn then
						return
					end
					shine.Visible = true
					glint.Offset = Vector2.new(-1, 0)
					local tw = run(glint, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { Offset = Vector2.new(1, 0) })
					tw.Completed:Once(function()
						if turn == myTurn then
							shine.Visible = false
						end
					end)
				end)
			end
		end

		-- out
		local hold = holdFor or ((if alert then 3.0 elseif kind == "bad" then 2.1 else 1.6) + (if detail then 0.4 else 0))
		-- (Agent A, 2026-11-25, record A-2026-11-25-events-upgrades-gauntlet; user: "sugli avvisi importanti come raid puoi
		-- mettere un'animazione sul testo con un suono di allarme in sottofondo? Rendilo fatto bene e polished") an alert's
		-- words flash white-hot and back to their colour on a beat, with a pump of the scale, the icon rocking and a small
		-- jolt on every beat (the caller plays the siren); reduced motion: the flash only, slower
		icon.Rotation, iconDrop.Rotation = -8, -8
		if alert then
			local beatGap = if calm then 0.5 else 0.24
			local hot = { Color3.fromHex("FFFFFF"), Color3.fromHex("FFD0C4") }
			task.delay(if calm then 0.1 else 0.3, function()
				local beat = 0
				local t0 = os.clock()
				while turn == myTurn and os.clock() - t0 < hold - 0.3 do
					beat += 1
					local on = beat % 2 == 1
					local p = if on then hot else pal
					fill.Color = ColorSequence.new(p[1], p[2])
					if not calm then
						pop.Scale = if on then 1.09 else 1.04
						run(pop, TweenInfo.new(beatGap * 0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 })
						local r = if on then 9 else -14
						icon.Rotation, iconDrop.Rotation = r, r
						body.Position = UDim2.new(0.5, math.random(-5, 5), 0.5, math.random(-3, 3))
					end
					task.wait(beatGap)
				end
				if turn == myTurn then
					fill.Color = ColorSequence.new(pal[1], pal[2])
					body.Position = UDim2.fromScale(0.5, 0.5)
					icon.Rotation, iconDrop.Rotation = -8, -8
				end
			end)
		end
		task.delay(hold, function()
			if turn ~= myTurn then
				return
			end
			local out = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			run(holder, out, { GroupTransparency = 1 })
			if not reduced() then
				run(body, out, { Position = UDim2.new(0.5, 0, 0.5, -14) })
			end
		end)
		return hold + 0.35
	end

	return banner :: Banner
end

return NoticeText
