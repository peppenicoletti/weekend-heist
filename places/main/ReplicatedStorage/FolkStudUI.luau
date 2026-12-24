--[[ FolkStudUI (ModuleScript): white stud menus for Roblox, Folk Stud UI style.
	Weekend Heist copy: the kit's helpers, left rail and runtime, trimmed to what this game uses, plus two game screens built
	with the same helpers and rules: M.heist (in-game HUD) and M.upgrade (upgrade window, laid out like the kit's Rebirth window).
	Build in Edit mode into StarterGui; the HUD LocalScript binds them at runtime.

	M.live(gui, { close = fn, upgrade = fn })     M.hudLive(hud, { FolkUpgrade = gui })
	M.show(gui, on), M.pop(gui), M.setBar(gui, frac, secs), M.setUpgrade(gui, data)
	M.rackShop(parent, d), M.setRackRow(gui, id, data), M.setRackCard(gui, data): the TOOLS / BAGS rack windows (2026-11-17;
		unused since the user had the windows taken off the pads the same day)
	M.rackLabel(parent, d), M.setRackLabel(gui, data): the floating label over a rack item (2026-11-17)
	M.zoneTitle(top), M.setZoneTitle(top, str, col): the small zone title in the HUD's Top region (2026-11-17)
	M.lobby(parent, cfg): the hideout lobby's screens (Agent B, 2026-11-18): rail, gems, title, Black Market, Settings, crew size
	M.blackMarket(parent, cfg), M.talents(parent, cfg): the Black Market's two tabs, EQUIPMENT and SKILL TREE (Agent B, 2026-11-18/19)
	M.tutorial(parent, cfg), M.setTutorial(gui, d), M.tutorialSpot(parent, cfg): the first heist's tutorial (Agent A, 2026-11-18/19)
	M.touchPad(parent, cfg): the action buttons for touch (Agent A, 2026-11-19); M.Device: the game's device rules (Shared/Device)
	M.robuxShop(parent, cfg): the lobby's Robux shop, one scrolling page with side tabs (Agent A, 2026-11-19)
	M.gameRail(parent, cfg): the game's right block, SHOP / UPGRADES + SETTINGS / UNLOCK MOUSE (Agent A, 2026-11-20)
	M.heistPlan(parent, cfg): the lobby pad's window, map + difficulty + players + START (Agent B, 2026-11-20); three kit windows, "Create Game" layout (Agent A, 2026-12-11)
M.classes(parent, cfg), M.classTexts(config), M.classesTile(rail, cfg): the lobby's CLASSES window and its rail tile (Agent B, 2026-12-15)
]]
local M = {}

-- price on a Buy button (Economy v5, Agent A 2026-11-16: prices reach millions): 23,000 / 860K / 3.44M
local function priceText(n: number): string
	n = math.floor(n + 0.5)
	if n >= 1_000_000 then
		return string.format("%.2fM", n / 1e6)
	elseif n >= 100_000 then
		return string.format("%dK", math.floor(n / 1000 + 0.5))
	end
	local s = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (s:gsub("^,", ""))
end
local TS = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local RunService, GuiService = game:GetService("RunService"), game:GetService("GuiService")
local hex, WHITE, BLACK = Color3.fromHex, Color3.new(1, 1, 1), Color3.new(0, 0, 0)
-- The game's device rules, when it has them (ReplicatedStorage.Shared.Device; Agent A, 2026-11-19): the scale of HUD
-- regions and windows per screen family, the input in use. Without that module the kit keeps its own two rules.
local Device = nil
do
	local sharedFolder = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
	local mod = sharedFolder and sharedFolder:FindFirstChild("Device")
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok then Device = res end
	end
end
M.Device = Device

local STUD = "rbxassetid://3014551673"   -- public decal 3014551680, 2 x 2 studs per image
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local TEXT_STROKE, TEXT_JOIN = 3.7, Enum.LineJoinMode.Bevel   -- Round closes the holes in letters like O, Miter throws spikes off corners
M.FONT = FONT

M.ART = { star = "rbxassetid://140461427372196", arrow = "rbxassetid://133041450497410", rays = "rbxassetid://93979830959052" } -- (A, 2026-11-28) rays: our own image, owned by the experience owner (the old 101267161684975 by tupoy_fila did not load on live servers)
-- burning colours only: never pale, pastel or greyed. Dark shades are for lips and outlines.
M.COLOR = {
	lime = { hex("8CFF00"), hex("12E600"), hex("00A81A") }, purple = { hex("CC00FF"), hex("8A00F0"), hex("5E00B0") }, red = { hex("FF1F2A"), hex("D8000F"), hex("9E0008") },
	blue = { hex("00BFFF"), hex("0062FF"), hex("003BB3") }, gold = { hex("FFE600"), hex("FF8A00"), hex("B85A00") },
	hudShop = { hex("FFC800"), hex("FF8A00"), hex("A3530C") }, hudPurple = { hex("C830FF"), hex("9312E4"), hex("5E00B0") }, hudBlue = { hex("2FD0FF"), hex("0A9CF0"), hex("0564AF") },
	amber = { hex("FFD500"), hex("FF9A00"), hex("B86A00") }, green = { hex("A8FF00"), hex("2BE000"), hex("129E00") }, orange = { hex("FFA200"), hex("D96A00"), hex("8F4600") },
}

local function new(c, p, parent)
	local o = Instance.new(c)
	if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
	for k, v in pairs(p) do o[k] = v end
	o.Parent = parent
	return o
end
local function round(o, r) new("UICorner", { CornerRadius = UDim.new(0, r) }, o); return o end
local function ink(o, t, col) return new("UIStroke", { Name = "Outline", Thickness = t or 4, Color = col or BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o) end
local function grad(o, a, b, rot) o.BackgroundColor3 = WHITE; return new("UIGradient", { Rotation = rot or 90, Color = typeof(a) == "ColorSequence" and a or ColorSequence.new(a, b) }, o) end
local function rect(parent, name, x, y, w, h, r, z, col)
	local f = new("Frame", { Name = name, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), ZIndex = z or 2, BackgroundColor3 = col or WHITE }, parent)
	return r and round(f, r) or f
end
-- no stud texture anywhere in the game UI (user 2026-11-21: "togli stud style da tutta la ui del gioco", Agent A,
-- record A-2026-11-21-ui-no-studs). Outlines, gradients and button lips stay. Set M.STUDS = true to bring the studs back.
M.STUDS = false
local function studs(parent, tile, tr, r, z)
	if not M.STUDS then
		return nil
	end
	local s = new("ImageLabel", { Name = "Studs", BackgroundTransparency = 1, Image = STUD, ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(tile.X, tile.Y),
		ImageTransparency = tr, Size = UDim2.fromScale(1, 1), ZIndex = z or parent.ZIndex }, parent)
	return r and round(s, r) or s
end
-- every text label gets the same UIStroke. Labels hug their text, so they stay centred and easy to select in Studio
local function text(parent, name, str, cx, cy, size, z, col, align, rot)
	local a = align == "left" and 0 or (align == "right" and 1 or 0.5)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = col or WHITE, ZIndex = z or 5, Rotation = rot or 0,
		AnchorPoint = Vector2.new(a, 0.5), Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(0, size * 1.3), AutomaticSize = Enum.AutomaticSize.X }, parent)
	new("UIStroke", { Name = "UIStroke", Thickness = TEXT_STROKE, Color = BLACK, LineJoinMode = TEXT_JOIN }, l)
	-- large text gets a hard drop shadow underneath; M.live (and the HUD client) keep it in step if the text changes
	if size >= 30 then
		local d = l:Clone(); d.Name = name .. "Drop"; d.Position = UDim2.fromOffset(cx, cy + 4); d.TextColor3 = BLACK; d.Parent = parent
		l.Parent = nil; l.Parent = parent
	end
	return l
end
local function art(parent, name, a, cx, cy, size, z, tr)
	if a == nil then return nil end
	local id, rot, k = a, 0, 1
	if type(a) == "table" then id, rot, k = a.id, a.rot or 0, a.scale or 1 end
	return new("ImageLabel", { Name = name, BackgroundTransparency = 1, Image = id, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(size * k, size * k), ZIndex = z or 5, ImageTransparency = tr or 0, Rotation = rot }, parent)
end
local function shadow(parent, name, x, y, w, h, r, z)
	local f = rect(parent, name .. "Shadow", x, y + 6, w, h, r, z, BLACK); f.BackgroundTransparency = 0.55
	return f
end
-- art with a black outline and a drop shadow: black copies underneath, in a holder that can float
local function sticker(parent, name, a, cx, cy, size, z, float, thin)
	if a == nil then return nil end
	local h = new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(0, 0), ZIndex = z }, parent)
	-- thin: the art already carries its own thin black outline, so only the soft drop shadow is added
	for _, d in ipairs(thin and { { 0, 5, 0.5 } } or { { 0, 7, 0.5 }, { -3, 0 }, { 3, 0 }, { 0, -3 }, { 0, 3 } }) do
		art(h, "Ink", a, d[1], d[2], size, z, d[3]).ImageColor3 = BLACK
	end
	art(h, "Art", a, 0, 0, size, z)
	if float then h:SetAttribute("Float", cy) end
	return h
end
local function rays(parent, cx, cy, size, z, col)
	local r = art(parent, "Rays", M.ART.rays, cx, cy, size, z, 0.1)
	r.ImageColor3 = col or WHITE; r:SetAttribute("Spin", true)
	return r
end
-- pressable: outline, lip, gradient face, studs. Centre anchored, so hover and press scale from its middle. x, y, w, h are the button without its outline
local function button(parent, name, x, y, w, h, r, pal, z, o)
	o = o or {}
	local b = new("TextButton", { Name = name, Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x + w / 2, y + h / 2), Size = UDim2.fromOffset(w, h), BackgroundColor3 = pal[3], ZIndex = z or 4 }, parent)
	round(b, r); ink(b, 4)
	local face = new("Frame", { Name = "Face", Size = UDim2.new(1, 0, 1, -(o.lip or 4)), ZIndex = b.ZIndex }, b)
	round(face, r - 1); grad(face, pal[1], pal[2])
	if not o.plain then studs(face, Vector2.new(48, 48), o.studs or 0.55, r - 1) end
	new("UIScale", { Name = "Pop" }, b)
	b:SetAttribute("Pressable", true)
	if o.action then b:SetAttribute("Action", o.action) end
	if o.offer then b:SetAttribute("Offer", o.offer) end
	return b
end
-- (Agent A, 2026-11-22, record A-2026-11-22-ui-quality-pass; the user approved the round-1 mockups, "Approve all"):
-- one window family for the whole game and colour roles: green = buy / confirm, red = close / refuse / danger, blue =
-- neutral, gold = featured / selected, grey = not available. Windows: dark plum body, 5 px black outline, a lip, a gold
-- header strip INSIDE the window with the icon and the title, the X inside the top-right corner.
M.COLOR.btnLime = { hex("A6F25A"), hex("58C21F"), hex("2B7410") }
M.COLOR.btnBlue = { hex("6FD0FF"), hex("2193EA"), hex("0D4C8A") }
M.COLOR.btnRed = { hex("FF7A6A"), hex("E3292B"), hex("6E0B0B") }
M.COLOR.btnGrey = { hex("BCB9CC"), hex("8E8AA3"), hex("4B475F") }
M.COLOR.btnGold = { hex("FFF07A"), hex("FFB41F"), hex("8A5C00") }
M.COLOR.btnOrange = { hex("FFB34A"), hex("FF7A12"), hex("8A3A00") }
M.COLOR.btnPurple = { hex("C07CFF"), hex("7D34D6"), hex("3D1173") }
-- (B, 2026-12-15, record B-2026-12-15-classes) the lobby rail's CLASSES tile: no neighbouring tile shares its colour (gold SHOP above, orange MARKET below)
M.COLOR.btnPink = { hex("FF9BD6"), hex("F0409C"), hex("7A0C47") }
M.COLOR.plum = { hex("5B2A95"), hex("45207A"), hex("1A0630") }
M.COLOR.tabOn = { hex("FFF07A"), hex("FFC61F"), hex("8A5C00") }
M.INK_DARK = hex("3A1360")
local WIN_TOP, WIN_BOT, WIN_LIP, ROW_TOP, ROW_BOT, PLATE = hex("3D1670"), hex("260A42"), hex("110320"), hex("4C2180"), hex("3A1867"), hex("160628")
M.WIN = { top = WIN_TOP, bottom = WIN_BOT, lip = WIN_LIP, row = { ROW_TOP, ROW_BOT }, plate = PLATE }
local HEAD_GOLD = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE56B")), ColorSequenceKeypoint.new(0.55, hex("FFBF1F")), ColorSequenceKeypoint.new(1, hex("FF9D12")) })
local HEAD_RED = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FF8A6A")), ColorSequenceKeypoint.new(0.6, hex("F0412F")), ColorSequenceKeypoint.new(1, hex("C81F1F")) })
local function closeButton(parent, x, y)
	-- no studs on the X; 50 x 46 inside the window's corner (was 66 x 70 over the border)
	local c = button(parent, "Close", x, y, 50, 46, 10, M.COLOR.btnRed, 9, { plain = true, action = "close", lip = 4 })
	text(c, "X", "X", 25, 20, 30, 10)
	return c
end
-- the window: WindowShadow (the lip), Window, Header (Square, Line, Gloss), Icon, Title (+TitleDrop), Close.
-- o = { red = true (a danger header), noClose = true, titleSize }
local function kitWindow(s, x, y, w, h, title, icon, thin, o)
	o = o or {}
	local lip = rect(s, "WindowShadow", x, y + 9, w, h, 18, 1, WIN_LIP); ink(lip, 5)
	local win = rect(s, "Window", x, y, w, h, 18, 1); ink(win, 5); grad(win, WIN_TOP, WIN_BOT)
	local head = rect(s, "Header", x, y, w, 66, 18, 1); grad(head, if o.red then HEAD_RED else HEAD_GOLD)
	local sq = rect(head, "Square", 0, 40, w, 26, nil, 1)
	grad(sq, if o.red then ColorSequence.new(hex("F0412F"), hex("C81F1F")) else ColorSequence.new(hex("FFBF1F"), hex("FF9D12")))
	rect(head, "Line", 0, 61, w, 5, nil, 2, BLACK)
	local gloss = rect(head, "Gloss", 14, 6, math.max(60, w - 120), 11, 6, 2, WHITE); gloss.BackgroundTransparency = 0.62
	if icon then sticker(s, "Icon", icon, x + 46, y + 27, 66, 6, nil, thin) end
	text(s, "Title", string.upper(title), x + (if icon then 88 else 22), y + 33, o.titleSize or 38, 6, WHITE, "left")
	if not o.noClose then closeButton(s, x + w - 64, y + 9) end
	return win
end
M.kitWindow = kitWindow
-- a pill in the header strip (a balance, a timer): dark plate, icon, value
local function headerPill(s, name, x, y, w, icon, thin, value, iconName, valueName)
	local p = rect(s, name, x, y, w, 44, 22, 3, hex("28094A")); ink(p, 3)
	if icon then sticker(p, iconName or "Icon", icon, 24, 22, 40, 4, nil, thin) end
	text(p, valueName or "Value", value or "0", if icon then 50 else 16, 22, 24, 5, WHITE, "left")
	return p
end
-- a tab: gold when selected (dark text), plum otherwise; M.tabPaint switches it
local function tabPaint(b, on)
	local face = b:FindFirstChild("Face")
	local g = face and face:FindFirstChildOfClass("UIGradient")
	local pal = if on then M.COLOR.tabOn else M.COLOR.plum
	b.BackgroundColor3 = pal[3]
	if g then g.Color = ColorSequence.new(pal[1], pal[2]) end
	local l = b:FindFirstChild("Label")
	if l and l:IsA("TextLabel") then
		l.TextColor3 = if on then M.INK_DARK else WHITE
		local st = l:FindFirstChildOfClass("UIStroke")
		if st then st.Enabled = not on end
	end
	b:SetAttribute("Active", if on then true else nil)
end
M.tabPaint = tabPaint
local function kitTab(s, name, x, y, w, label, icon, thin, on, o)
	o = o or {}
	shadow(s, name, x, y, w, 50, 11, 2)
	local b = button(s, name, x, y, w, 50, 11, if on then M.COLOR.tabOn else M.COLOR.plum, 3, { action = o.action, offer = o.offer, lip = 4, plain = true })
	if icon then sticker(b, "Icon", icon, 26, 23, 38, b.ZIndex + 1, nil, thin) end
	text(b, "Label", label, if icon then 50 else w / 2, 23, 21, b.ZIndex + 2, WHITE, if icon then "left" else nil)
	tabPaint(b, on)
	return b
end
M.kitTab = kitTab
-- level / volume pips
local function pips(parent, name, x, y, w, n, z)
	local f = new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, 14), ZIndex = z }, parent)
	local gap = 5
	local pw = (w - gap * (n - 1)) / n
	for i = 1, n do
		local p = rect(f, "Pip" .. i, (i - 1) * (pw + gap), 0, pw, 14, 4, z, hex("1B0732")); ink(p, 2)
	end
	return f
end
function M.setPips(f, k, col)
	if not f then return end
	for _, p in f:GetChildren() do
		local i = tonumber(p.Name:match("^Pip(%d+)$"))
		if i and p:IsA("Frame") then p.BackgroundColor3 = if i <= k then (col or hex("A6F25A")) else hex("1B0732") end
	end
end
-- a small plate with an icon and a word (the plan's difficulty values, the shop's starter pack contents)
local function chip(parent, name, x, y, icon, str, z, size)
	size = size or 17
	local w = 20 + math.ceil(#str * size * 0.64) + (if icon then size + 12 else 0)
	local c = rect(parent, name, x, y, w, size + 17, (size + 17) / 2, z, PLATE); ink(c, 3)
	if icon then art(c, "Icon", icon, size / 2 + 10, (size + 17) / 2, size + 10, z + 1) end
	text(c, "Text", str, if icon then size + 18 else 10, (size + 17) / 2, size, z + 1, WHITE, "left")
	return c, w
end
M.chip = chip
local function screen(parent, name, w, h, pivot, kind)
	local gui = new("ScreenGui", { Name = name, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 40, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, parent)
	gui:SetAttribute("FolkStud", kind); gui:SetAttribute("NeedW", pivot and 860 or w + 64); gui:SetAttribute("NeedH", h + (pivot and 21 or 90))
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = pivot or Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(w, h) }, gui)
	new("UIScale", { Name = "Fit" }, root)   -- separate scales: a screen size change during the pop cannot leave a wrong size
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = pivot or Vector2.new(0.5, 0.5), Position = UDim2.fromScale(pivot and pivot.X or 0.5, pivot and pivot.Y or 0.5), Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	return gui, s
end

------------------------------------------------------------------ left rail. A square holds its icon, with its word underneath and inside the square
function M.hud(parent, cfg)
	local list, TILE, STEP = cfg.buttons, 112, 124
	local gui = new("ScreenGui", { Name = cfg.name or "FolkHud", ResetOnSpawn = false, DisplayOrder = 10, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, parent)
	gui:SetAttribute("FolkStud", "hud"); gui:SetAttribute("FitHeight", 1080)
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 22, 0.5, 0), Size = UDim2.fromOffset(TILE, #list * STEP) }, gui)
	new("UIScale", { Name = "Fit" }, root)
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	for i, d in ipairs(list) do
		shadow(s, "Tile" .. d.label, 0, (i - 1) * STEP, TILE, 110, 16, 2)
		local b = button(s, "Tile" .. d.label, 0, (i - 1) * STEP, TILE, 110, 16, d.color or M.COLOR.hudBlue, 3, { action = "open", offer = d.opens, lip = 6, studs = 0.72 })
		art(b, "Icon", d.icon, TILE / 2, 40, 86, b.ZIndex + 1)
		text(b, "Label", d.label, TILE / 2, 85, 21, b.ZIndex + 2)   -- one size and height on every square, so the rail reads as a set
		if d.tag then
			local t = rect(b, "Tag", TILE - 46, -12, 58, 26, 8, b.ZIndex + 3, hex("FF1F2A")); ink(t, 3); t:SetAttribute("Wiggle", 0)
			text(t, "Text", d.tag, 29, 12, 15, b.ZIndex + 4)
		end
	end
	return gui
end

------------------------------------------------------------------ Weekend Heist HUD: objective + burn bar on top, stats bottom left, crosshair, combo, notice, end banner
-- Read-only things stay flat (no studs, no lip). Regions scale with the screen height through their "Fit" UIScale (set by the HUD client).
function M.heist(parent, cfg)
	local gui = new("ScreenGui", { Name = cfg.name or "HeistHud", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 5, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, parent)
	gui:SetAttribute("FolkStud", "heist"); gui:SetAttribute("FitHeight", 1080)

	-- top: one colour per word on the objective, then the burn bar with the vault icon at its end, then the breakdown
	local top = new("Frame", { Name = "Top", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(660, 150) }, gui)
	new("UIScale", { Name = "Fit" }, top)
	local obj = text(top, "Objective", cfg.objective, 330, 34, 44, 6)
	obj.RichText = true
	top.ObjectiveDrop.Text = cfg.objectivePlain
	sticker(top, "FireIcon", cfg.fireIcon, 60, 34, 62, 7)
	shadow(top, "Bar", 40, 70, 560, 38, 14, 1)
	local bar = rect(top, "Bar", 40, 70, 560, 38, 14, 2, WHITE); ink(bar, 4); bar:SetAttribute("BarWidth", 560)
	local fill = rect(bar, "Fill", 0, 0, 38, 38, 14, 3); grad(fill, M.COLOR.gold[1], M.COLOR.gold[2])
	text(bar, "Value", "$0 / $0", 280, 19, 24, 5)
	sticker(top, "VaultIcon", cfg.vaultIcon, 606, 88, 78, 6)
	text(top, "Detail", "", 330, 130, 19, 5)

	-- big icons and big numbers in the icon's colour, no plates. cfg.outlined = { [assetId] = true } for art with its own thin outline
	local thin = cfg.outlined or {}
	-- bottom left: the bag space (Stage.Pop punches on each grab arrival)
	local stats = new("Frame", { Name = "Stats", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 24, 1, -20), Size = UDim2.fromOffset(330, 80) }, gui)
	new("UIScale", { Name = "Fit" }, stats)
	local st = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromScale(1, 1) }, stats)
	new("UIScale", { Name = "Pop" }, st)
	sticker(st, "BagIcon", cfg.bagIcon, 46, 40, 92, 4, nil, thin[cfg.bagIcon])   -- wide cash art: a bigger square keeps it readable
	text(st, "Bag", "0/0", 98, 40, 40, 5, M.COLOR.lime[1], "left")
	-- right centre: tokens and gems, the icon at the edge and the number left of it (B, 2026-11-21, record
	-- B-2026-11-21-ingame-hud-swap: they swapped sides with the game's block, UpgradeRail, now at the left edge).
	-- The stage punches from its right middle, so a pop grows away from the edge.
	local cur = new("Frame", { Name = "Currency", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -24, 0.5, 0), Size = UDim2.fromOffset(260, 150) }, gui)
	new("UIScale", { Name = "Fit" }, cur)
	local cs = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromScale(1, 1) }, cur)
	new("UIScale", { Name = "Pop" }, cs)
	sticker(cs, "TokenIcon", cfg.tokenIcon, 224, 38, 64, 4, nil, thin[cfg.tokenIcon])
	text(cs, "Tokens", "0", 180, 38, 40, 5, hex("FFE600"), "right")
	sticker(cs, "GemIcon", cfg.gemIcon, 224, 110, 62, 4, nil, thin[cfg.gemIcon])
	text(cs, "Gems", "0", 180, 110, 40, 5, hex("2FD0FF"), "right")
	-- bottom centre: the equipped tool in a nearly transparent slot. Its faint white fill drains on every pickup and
	-- refills bottom to top over the grab cooldown (MountainGrab drives Slot.Fill); full = ready to grab again
	local tool = new("Frame", { Name = "ToolSlot", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.fromOffset(104, 104) }, gui)
	new("UIScale", { Name = "Fit" }, tool)
	local ts = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, tool)
	new("UIScale", { Name = "Pop" }, ts)
	local slot = new("CanvasGroup", { Name = "Slot", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(96, 96), BackgroundColor3 = BLACK, BackgroundTransparency = 0.72, ZIndex = 3 }, ts)
	round(slot, 16)
	new("UIStroke", { Name = "Outline", Thickness = 2, Color = WHITE, Transparency = 0.55, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, slot)
	new("Frame", { Name = "Fill", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BackgroundTransparency = 0.8, ZIndex = 3 }, slot)
	new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = cfg.toolIcon or "", ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(74, 74), ZIndex = 5 }, ts)

	-- crosshair: the first-person aim point
	local dot = new("Frame", { Name = "Crosshair", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = WHITE, ZIndex = 8 }, gui)
	round(dot, 4); ink(dot, 2)

	-- pickup counter "+N" (items/bag spots added) just above the bag numbers, bottom left (user 2026-11-12: no longer
	-- under the crosshair, no $). MountainGrab drives it; it sits inside Stats.Stage so it scales and punches with the bag.
	local combo = new("CanvasGroup", { Name = "Combo", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(96, -14), Size = UDim2.fromOffset(220, 60), GroupTransparency = 1, ZIndex = 8 }, st)
	new("UIScale", { Name = "Pop" }, combo)
	text(combo, "Text", "+0", 4, 30, 38, 9, M.COLOR.lime[1], "left")

	-- notice: white text on a dark band that fades out at both ends
	local notice = new("CanvasGroup", { Name = "Notice", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.7), Size = UDim2.fromOffset(780, 60), GroupTransparency = 1, ZIndex = 8 }, gui)
	new("UIScale", { Name = "Fit" }, notice)
	local band = rect(notice, "Band", 0, 0, 780, 60, nil, 8, BLACK); band.BackgroundTransparency = 0.35
	new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0), NumberSequenceKeypoint.new(0.8, 0), NumberSequenceKeypoint.new(1, 1) }) }, band)
	text(notice, "Text", "", 390, 30, 30, 9)

	-- end banner: rays behind the vault icon, big lime title
	local done = new("Frame", { Name = "Completed", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.36), Size = UDim2.fromOffset(760, 260), Visible = false, ZIndex = 10 }, gui)
	new("UIScale", { Name = "Fit" }, done)
	rays(done, 380, 92, 300, 10, M.COLOR.gold[1])
	sticker(done, "Icon", cfg.vaultIcon, 380, 92, 150, 11)
	text(done, "Title", cfg.doneTitle or "VAULT BURNED!", 380, 190, 66, 12, M.COLOR.lime[1])
	text(done, "Sub", cfg.doneSub or "", 380, 240, 24, 12)
	return gui
end

------------------------------------------------------------------ upgrade window: the Rebirth window's construction (907 x 619 canvas, pivot on the window's centre)
function M.upgrade(parent, d)
	local P = Vector2.new(412 / 907, 304.5 / 619)
	local gui, s = screen(parent, d.name or "FolkUpgrade", 907, 619, P, "upgrade")
	shadow(s, "Window", 18, 42, 788, 537, 16, 1)
	local win = rect(s, "Window", 20, 38, 784, 533, 14, 1); ink(win, 4)
	studs(win, Vector2.new(50, 46), 0.8, 12, 1)
	sticker(s, "Icon", d.icon or M.ART.star, 37, 36, 72, 6)
	text(s, "Title", d.title or "Upgrades", 78, 36, 50, 6, WHITE, "left")
	closeButton(s, 760, 17)
	-- Modal frees the first-person locked mouse while the window is open
	new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1), ZIndex = 1 }, s)
	text(s, "Item", d.item or "BIG BAG", 412, 92, 34, 5, M.COLOR.amber[1])
	text(s, "From", d.from or "Lv 1", 212, 140, 32); text(s, "To", d.to or "Lv 2", 611.5, 140, 32)
	for _, p in ipairs({ { "PlateFrom", 78, d.valueFrom or "$500" }, { "PlateTo", 477, d.valueTo or "$800" } }) do
		local f = rect(s, p[1], p[2], 176, 268, 87, 12, 2); ink(f, 5); grad(f, M.COLOR.lime[1], M.COLOR.lime[2]); f.ClipsDescendants = true
		if d.plateIcon then art(f, "Watermark", d.plateIcon, 134, 43, 160, 2, 0.4).ImageColor3 = hex("4FAE3C") end
		text(f, "Value", p[3], 134, 43, 51.5, 3)
	end
	art(s, "Arrow", M.ART.arrow, 412, 220, 88, 3)
	text(s, "Note", d.note or "Carry more cash per trip!", 412, 310, 32, 5, M.COLOR.gold[1])
	shadow(s, "Bar", 100, 355, 625, 63, 8, 1)
	local bar = rect(s, "Bar", 100, 355, 625, 63, 8, 2, WHITE); ink(bar, 4)   -- a bar track is white with a black outline
	bar:SetAttribute("BarWidth", 625)
	local edge = rect(bar, "FillEdge", 0, 0, 9, 63, 5, 2, BLACK)
	local fill = rect(bar, "Fill", 0, 0, 5, 63, 4, 3); grad(fill, M.COLOR.gold[1], M.COLOR.gold[2])
	text(s, "BarText", d.barText or "0/15 Tokens", 412, 386, 36, 5)
	sticker(s, "BarIcon", d.barIcon or M.ART.star, 706, 385, 92, 6)
	local b = button(s, "Upgrade", 262, 449, 300, 81, 16, M.COLOR.lime, 3, { action = "upgrade", offer = d.offer or "Bag" })
	text(b, "Label", "Upgrade", 150, 38.5, 53, 5)
	-- finished: the flat lime gradient with white text, no studs and no lip
	local maxed = rect(s, "Maxed", 262, 449, 300, 77, 16, 3); grad(maxed, M.COLOR.lime[1], M.COLOR.lime[2]); ink(maxed, 4)
	text(maxed, "Label", "MAXED!", 150, 38.5, 53, 5)
	maxed.Visible = false
	M.setBar(gui, d.barFrac or 0)
	return gui
end
-- data: { from, to, valueFrom, valueTo, have, cost, maxed, note }
function M.setUpgrade(gui, data)
	local s = gui.Root.Stage
	local function set(l, str)
		if not l then return end
		l.Text = str
		local drop = l.Parent:FindFirstChild(l.Name .. "Drop")
		if drop then drop.Text = str end
	end
	set(s.From, data.from); set(s.To, data.to)
	set(s.PlateFrom:FindFirstChild("Value"), data.valueFrom); set(s.PlateTo:FindFirstChild("Value"), data.valueTo)
	if data.note then set(s.Note, data.note) end
	if data.maxed then
		set(s.BarText, "MAX LEVEL")
		M.setBar(gui, 1, 0.25)
	else
		set(s.BarText, string.format("%d/%d Tokens", data.have, data.cost))
		M.setBar(gui, data.have / math.max(data.cost, 1), 0.25)
	end
	s.Upgrade.Visible = not data.maxed
	s.Maxed.Visible = data.maxed == true
end

------------------------------------------------------------------ upgrade shop: tabs on top (General / Tool / Bag), each a list of upgrade rows
-- d = { name, title, icon, outlined = { [assetId] = true }, tabs = { { key, label, icon, color, header, rows = { { id, title, desc, icon, coinIcon, tool } } } } }
-- flat: no stud texture anywhere in this window (user 2026-11-12). Icons listed in d.outlined carry their own thin outline.
local function upgradeRow(c, y, w, r, pal, thin)
	local h = 108
	shadow(c, "Row" .. r.id, 4, y, w, h, 16, 1)
	local f = rect(c, "Row" .. r.id, 4, y, w, h, 16, 2, pal[3]); ink(f, 4)
	f:SetAttribute("NoHover", true)
	if r.tool then f:SetAttribute("Tool", r.tool) end
	local face = rect(f, "Face", 0, 0, w, h - 6, 15, 2); grad(face, pal[1], pal[2])
	sticker(f, "Icon", r.icon, 56, 50, 78, 4, nil, thin[r.icon])
	text(f, "Title", r.title, 110, 24, 28, 5, WHITE, "left")
	text(f, "Desc", r.desc, 110, 50, 17, 5, WHITE, "left")
	local track = rect(f, "Track", 110, 66, 250, 26, 13, 3, WHITE); ink(track, 3)
	grad(rect(track, "Fill", 0, 0, 26, 26, 13, 3), M.COLOR.lime[1], M.COLOR.lime[2])
	text(track, "Level", "Lv 1/1", 125, 13, 16, 5)
	text(f, "Value", "", 400, 79, 22, 5, M.COLOR.gold[1], "left")
	local b = button(f, "Buy", w - 156, 20, 140, 62, 14, M.COLOR.lime, 4, { action = "buy", offer = r.id, plain = true })
	sticker(b, "Icon", r.coinIcon, 34, 29, 44, b.ZIndex + 1, nil, thin[r.coinIcon])
	text(b, "Price", "0", 90, 29, 28, b.ZIndex + 2)
	-- finished: the flat lime gradient with white text, no studs and no lip
	local maxed = rect(f, "Maxed", w - 156, 20, 140, 58, 14, 3); grad(maxed, M.COLOR.lime[1], M.COLOR.lime[2]); ink(maxed, 4)
	text(maxed, "Label", "MAXED!", 70, 29, 28, 4)
	maxed.Visible = false
	return y + h + 12
end
function M.upgradeShop(parent, d)
	local CW, CH = 860, 640
	local gui, s = screen(parent, d.name or "FolkUpgrade", CW, CH, nil, "upgrade")
	local WX, WY, WW, WH = 20, 38, CW - 40, CH - 60
	shadow(s, "Window", WX - 2, WY + 4, WW + 4, WH + 4, 16, 1)
	local thin = d.outlined or {}
	local win = rect(s, "Window", WX, WY, WW, WH, 14, 1); ink(win, 4)
	sticker(s, "Icon", d.icon or M.ART.star, WX + 17, WY - 2, 72, 6, nil, thin[d.icon])
	text(s, "Title", d.title or "Upgrades", WX + 58, WY - 2, 50, 6, WHITE, "left")   -- letters centred on the top border
	closeButton(s, WX + WW - 44, WY - 21)
	-- Modal frees the first-person locked mouse while the window is open
	new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1), ZIndex = 1 }, s)
	-- tabs on top
	local TW, TH, GAP = 236, 64, 16
	local tx0 = WX + (WW - (#d.tabs * TW + (#d.tabs - 1) * GAP)) / 2
	for i, t in ipairs(d.tabs) do
		local x = tx0 + (i - 1) * (TW + GAP)
		shadow(s, "Tab" .. t.key, x, WY + 44, TW, TH, 14, 2)
		local b = button(s, "Tab" .. t.key, x, WY + 44, TW, TH, 14, t.color, 3, { action = "tab", offer = t.key, plain = true })
		sticker(b, "Icon", t.icon, 38, TH / 2 - 2, 58, b.ZIndex + 1, nil, thin[t.icon])
		text(b, "Label", t.label, 146, TH / 2 - 2, 30, b.ZIndex + 2)
	end
	-- one scrolling list per tab, only the selected one shows
	local LX, LY = WX + 20, WY + 44 + TH + 24
	local LW, LH = WW - 40, WH - (44 + TH + 24) - 16
	for _, t in ipairs(d.tabs) do
		local list = new("ScrollingFrame", { Name = "Sec" .. t.key, BackgroundTransparency = 1, Position = UDim2.fromOffset(LX, LY), Size = UDim2.fromOffset(LW, LH), ScrollBarThickness = 6,
			ScrollBarImageColor3 = hex("9A9A9A"), BottomImage = "", TopImage = "", ZIndex = 2, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false }, s)
		local y = 4
		for _, r in ipairs(t.rows) do
			y = upgradeRow(list, y, LW - 18, r, t.color, thin)
		end
		list.CanvasSize = UDim2.fromOffset(0, y + 8)
	end
	if d.tabs[1] then M.setTab(gui, d.tabs[1].key) end
	return gui
end
-- show one tab's list; the selected tab is gold, the others plum (2026-11-22, UI quality pass; was a gold outline)
function M.setTab(gui, key)
	-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) the v2 window selects in its own list (HUD/UpgradeHub sets the hook)
	if gui:GetAttribute("UpgradeV2") and M.upgradeTabHook then M.upgradeTabHook(gui, key) return end
	local s = gui.Root.Stage
	for _, c in s:GetChildren() do
		if c:IsA("ScrollingFrame") and c.Name:sub(1, 3) == "Sec" then
			c.Visible = c.Name == "Sec" .. key
		elseif c:IsA("TextButton") and c.Name:sub(1, 3) == "Tab" then
			tabPaint(c, c.Name == "Tab" .. key)
		end
	end
	gui:SetAttribute("Tab", key)
	M.fitUpgrade(gui)
end
-- (2026-11-22) the upgrade window's height (attribute ListTop: where the lists start; the window, its lip and the lists
-- follow): since 2026-11-25 fixed, 4 rows on PC and 2 on a phone, more scroll
function M.fitUpgrade(gui)
	local s = gui:FindFirstChild("Root") and gui.Root:FindFirstChild("Stage")
	local top = gui:GetAttribute("ListTop")
	if not s or typeof(top) ~= "number" then return end
	local list
	for _, c in s:GetChildren() do
		if c:IsA("ScrollingFrame") and c.Name:sub(1, 3) == "Sec" and c.Visible then list = c end
	end
	if not list then return end
	-- (round 3) a phone shows 2 rows and scrolls, so the window stays short and is drawn big; the screen's attribute
	-- NoCompactCut keeps the compact cut of M.live away from these lists (this function sizes them)
	-- (Agent A, 2026-11-25, user: "la sua altezza non si deve adattare a quanti upgrade ci sono ma deve avere un'altezza
	-- fissa sua ... abbastanza alto per tenere 4 upgrade senza scrollare, almeno da pc"; approved mockup) the same height
	-- whatever the open tab holds: 4 rows on PC, 2 on a phone; more rows scroll
	-- (B, 2026-12-19, phone icons) a phone (touch and a compact screen) shows 3 rows: the window is drawn smaller there (PHONE_WIN)
	-- (B, 2026-12-19, phone icons 3) back to 2 rows on a phone: with 3 the window was drawn ~16% smaller and each row's
	-- description ran into its level track; 2 rows plus scroll keep the room the rows were built for
	local cap = if Device and Device.compact() then 2 else 4
	local h = cap * 120 + 14
	for _, c in s:GetChildren() do
		if c:IsA("ScrollingFrame") and c.Name:sub(1, 3) == "Sec" then c.Size = UDim2.fromOffset(c.Size.X.Offset, h) end
	end
	local winH = top - 20 + h + 22
	for _, name in ipairs({ "Window", "WindowShadow" }) do
		local w = s:FindFirstChild(name)
		if w then w.Size = UDim2.fromOffset(w.Size.X.Offset, winH) end
	end
	-- the canvas follows, so a short window is drawn bigger (phones)
	gui.Root.Size = UDim2.fromOffset(gui.Root.Size.X.Offset, winH + 40)
	gui:SetAttribute("NeedH", winH + 70)
end
-- data = { level, max, valueText, cost, maxed }
-- (2026-11-22, round 3) a row with Track.Pips shows the level as pips (built for its max), and with ValueFrom / Arrow /
-- ValueTo shows "now -> next" around the arrow icon; older rows keep the bar and the single value line
function M.setUpgradeRow(gui, id, data)
	for _, sec in gui.Root.Stage:GetChildren() do
		local f = sec:IsA("ScrollingFrame") and sec:FindFirstChild("Row" .. id)
		if f then
			local track = f.Track
			local pipsF = track:FindFirstChild("Pips")
			if pipsF then
				local n = math.clamp(data.max or 1, 1, 12)
				if #pipsF:GetChildren() ~= n then
					pipsF:ClearAllChildren()
					local gap = 4
					local pw = (pipsF.Size.X.Offset - gap * (n - 1)) / n
					for i = 1, n do
						local p = rect(pipsF, "Pip" .. i, (i - 1) * (pw + gap), 0, pw, pipsF.Size.Y.Offset, 4, pipsF.ZIndex, hex("1B0732")); ink(p, 2)
					end
				end
				local lv = data.level or 0
				M.setPips(pipsF, if (data.max or 1) > n then math.floor(lv * n / data.max + 0.5) else lv)
			else
				local frac = data.level / math.max(data.max, 1)
				TS:Create(track.Fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(math.max(26, frac * track.Size.X.Offset), 26) }):Play()
			end
			track.Level.Text = string.format("LV %d/%d", data.level, data.max)
			local vt = ((data.valueText or ""):gsub("%a%a+", string.upper))
			local a, b = vt:match("^(.-) > (.+)$")
			local vf, vto, arrow = f:FindFirstChild("ValueFrom"), f:FindFirstChild("ValueTo"), f:FindFirstChild("Arrow")
			if vf and vto and arrow then
				local split = a ~= nil and not data.maxed
				f.Value.Visible = not split
				vf.Visible, vto.Visible, arrow.Visible = split, split, split
				if split then
					vf.Text, vto.Text = a, b
				else
					f.Value.Text = vt
				end
			else
				f.Value.Text = vt
			end
			f.Buy.Visible = not data.maxed
			f.Maxed.Visible = data.maxed == true
			f.Buy.Price.Text = priceText(data.cost or 0)
			if M.phoneUpgradeRow then pcall(M.phoneUpgradeRow, gui, f) end -- (B, 2026-12-19, phone icons 2) its title beside the value column
		end
	end
end

------------------------------------------------------------------ rack window (user 2026-11-17): the rack's ladder on the left, the selected item on the right
-- d = { name, title, icon, color = the card's palette, coinIcon, outlined = { [assetId] = true }, items = { { id, title } } }
-- Flat like the upgrade window (no studs anywhere). The client fills it with M.setRackRow and M.setRackCard, and puts
-- the 3D models into the ViewportFrames named View (each row's Thumb and the card's Preview).
local RACK_STATE = { equipped = M.COLOR.lime, owned = M.COLOR.blue, next = M.COLOR.gold, locked = M.COLOR.hudPurple }
local RACK_LINES = 6
M.RACK_LINES = RACK_LINES
-- a padlock drawn from frames (no image to upload): a black shackle behind a gold body
local function lock(parent, name, cx, cy, s, z)
	local h = new("Frame", { Name = name, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(s, s), ZIndex = z }, parent)
	local ring = new("Frame", { Name = "Shackle", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, s * 0.12), Size = UDim2.fromOffset(s * 0.42, s * 0.6), ZIndex = z }, h)
	round(ring, s); new("UIStroke", { Name = "Outline", Thickness = math.max(3, s * 0.13), Color = BLACK }, ring)
	local body = new("Frame", { Name = "Body", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -s * 0.06), Size = UDim2.fromOffset(s * 0.74, s * 0.5), ZIndex = z + 1 }, h)
	round(body, math.max(3, s * 0.12)); ink(body, math.max(2, s * 0.08)); grad(body, M.COLOR.gold[1], M.COLOR.gold[2])
	round(new("Frame", { Name = "Hole", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(s * 0.14, s * 0.22), BackgroundColor3 = BLACK, ZIndex = z + 2 }, body), s)
	return h
end
-- a white tile with a 3D preview in it (the exception to the sticker rule: a model needs no ink)
local function preview(parent, name, x, y, w, h, r, z)
	local back = rect(parent, name, x, y, w, h, r, z, WHITE); ink(back, 3)
	round(new("ViewportFrame", { Name = "View", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = z + 1, Ambient = Color3.fromRGB(170, 170, 170), LightColor = WHITE, LightDirection = Vector3.new(-1, -1.4, -1) }, back), r)
	return back
end
function M.rackShop(parent, d)
	local CW, CH = 860, 640
	local gui, s = screen(parent, d.name or "FolkRack", CW, CH, nil, "rack")
	local WX, WY, WW, WH = 20, 38, CW - 40, CH - 60
	local thin = d.outlined or {}
	local pal = d.color or M.COLOR.blue
	shadow(s, "Window", WX - 2, WY + 4, WW + 4, WH + 4, 16, 1)
	local win = rect(s, "Window", WX, WY, WW, WH, 14, 1); ink(win, 4)
	sticker(s, "Icon", d.icon or M.ART.star, WX + 17, WY - 2, 72, 6, nil, thin[d.icon])
	text(s, "Title", d.title or "Rack", WX + 58, WY - 2, 50, 6, WHITE, "left")   -- letters centred on the top border
	closeButton(s, WX + WW - 44, WY - 21)
	-- Modal frees the first-person locked mouse while the window is open
	new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1), ZIndex = 1 }, s)
	-- the ladder: one pressable row per item, in order
	local LX, LY, LW, RH, GAP = WX + 20, WY + 46, 292, 54, 8
	local list = new("Frame", { Name = "List", BackgroundTransparency = 1, Position = UDim2.fromOffset(LX, LY), Size = UDim2.fromOffset(LW, WH - 62), ZIndex = 2 }, s)
	for i, it in ipairs(d.items) do
		local y = (i - 1) * (RH + GAP)
		shadow(list, "Row" .. it.id, 0, y, LW, RH, 14, 2)
		local b = button(list, "Row" .. it.id, 0, y, LW, RH, 14, RACK_STATE.locked, 3, { action = "select", offer = it.id, plain = true })
		preview(b, "Thumb", 6, 4, 42, 42, 10, b.ZIndex + 1)
		text(b, "Name", it.title, 58, 16, 17, b.ZIndex + 2, WHITE, "left")
		text(b, "State", "", 58, 36, 14, b.ZIndex + 2, M.COLOR.gold[1], "left")
		lock(b, "Lock", LW - 24, RH / 2 - 2, 30, b.ZIndex + 2)
	end
	-- the card of the selected item
	local CX, CY = LX + LW + 20, LY
	local CWD, CHT = WX + WW - 20 - CX, WH - 62
	shadow(s, "Card", CX, CY, CWD, CHT, 16, 1)
	local c = rect(s, "Card", CX, CY, CWD, CHT, 16, 2, pal[3]); ink(c, 4)
	c:SetAttribute("NoHover", true)
	grad(rect(c, "Face", 0, 0, CWD, CHT - 6, 15, 2), pal[1], pal[2])
	text(c, "Title", "", 20, 32, 30, 5, WHITE, "left")
	local pv = preview(c, "Preview", 18, 60, 176, 176, 16, 3)
	lock(pv, "Lock", 176 - 26, 176 - 26, 40, 6)
	-- a wrapped description (the text helper makes one-line labels)
	local desc = new("TextLabel", { Name = "Desc", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = 19, TextColor3 = WHITE, TextWrapped = true, ZIndex = 5,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.fromOffset(210, 62), Size = UDim2.fromOffset(CWD - 226, 92) }, c)
	new("UIStroke", { Name = "UIStroke", Thickness = TEXT_STROKE, Color = BLACK, LineJoinMode = TEXT_JOIN }, desc)
	-- the price, or OWNED / EQUIPPED / LOCKED
	sticker(c, "StatusCoin", d.coinIcon, 232, 200, 46, 5, nil, thin[d.coinIcon])
	text(c, "Status", "", 262, 200, 32, 5, M.COLOR.gold[1], "left")
	-- the data lines: a label on the left, its value on the right (read only, so flat)
	for i = 1, RACK_LINES do
		local y = 254 + (i - 1) * 27
		text(c, "Label" .. i, "", 22, y, 17, 5, WHITE, "left")
		text(c, "Value" .. i, "", CWD - 22, y, 18, 5, M.COLOR.gold[1], "right")
	end
	-- the action: a pressable button (Buy / Equip) or, when nothing can be pressed, the flat finished look
	local BW, BH, BY = 300, 60, CHT - 100
	local BX = (CWD - BW) / 2
	local b = button(c, "Action", BX, BY, BW, BH, 16, M.COLOR.lime, 4, { action = "act", plain = true })
	sticker(b, "Icon", d.coinIcon, 42, 27, 46, b.ZIndex + 1, nil, thin[d.coinIcon])
	text(b, "Label", "BUY", BW / 2, 27, 30, b.ZIndex + 2)
	local flat = rect(c, "Flat", BX, BY, BW, BH - 4, 16, 3); grad(flat, M.COLOR.lime[1], M.COLOR.lime[2]); ink(flat, 4)
	text(flat, "Label", "EQUIPPED!", BW / 2, 28, 30, 4)
	flat.Visible = false
	text(c, "Tokens", "", CWD / 2, CHT - 21, 16, 5, WHITE)
	gui:SetAttribute("Selected", "")
	return gui
end
-- one row of the ladder. data = { state = "equipped" | "owned" | "next" | "locked", text = the small line, selected }
function M.setRackRow(gui, id, data)
	local b = gui.Root.Stage.List:FindFirstChild("Row" .. id)
	if not b or not b:IsA("TextButton") then return end
	local pal = RACK_STATE[data.state] or RACK_STATE.locked
	b.BackgroundColor3 = pal[3]
	b.Face.UIGradient.Color = ColorSequence.new(pal[1], pal[2])
	b.State.Text = data.text or ""
	b.State.TextColor3 = data.state == "next" and WHITE or M.COLOR.gold[1]
	b.Lock.Visible = data.state == "locked"
	-- the selected row gets a thick gold outline (white disappears on the white sheet)
	b.Outline.Color = data.selected and hex("FFE600") or BLACK
	b.Outline.Thickness = data.selected and 7 or 4
end
-- the card. data = { title, desc, state, status = text next to the coin, coin = show the coin, lines = { { label, value } },
--   action = { kind = "buy" | "equip" | "done" | "locked", label }, tokens = the bottom line }
function M.setRackCard(gui, data)
	local c = gui.Root.Stage.Card
	-- a label of 30 px and up has a drop shadow copy, which moves with it
	local function place(label, x, y)
		label.Position = UDim2.fromOffset(x, y)
		local drop = label.Parent:FindFirstChild(label.Name .. "Drop")
		if drop then drop.Position = UDim2.fromOffset(x, y + 4) end
	end
	c.Title.Text = data.title or ""
	c.Desc.Text = data.desc or ""
	c.Status.Text = data.status or ""
	c.StatusCoin.Visible = data.coin == true
	place(c.Status, data.coin and 262 or 210, 200)
	c.Preview.Lock.Visible = data.state == "locked"
	for i = 1, RACK_LINES do
		local line = data.lines and data.lines[i]
		c["Label" .. i].Text = line and line[1] or ""
		c["Value" .. i].Text = line and line[2] or ""
	end
	local a = data.action or { kind = "locked", label = "LOCKED" }
	local pressable = a.kind == "buy" or a.kind == "equip"
	c.Action.Visible = pressable
	c.Flat.Visible = not pressable
	if pressable then
		local pal = a.kind == "buy" and M.COLOR.lime or M.COLOR.gold
		c.Action.BackgroundColor3 = pal[3]
		c.Action.Face.UIGradient.Color = ColorSequence.new(pal[1], pal[2])
		c.Action.Icon.Visible = a.kind == "buy"
		c.Action.Label.Text = a.label or ""
		place(c.Action.Label, a.kind == "buy" and 168 or 150, 27)
	else
		local pal = a.kind == "done" and M.COLOR.lime or M.COLOR.hudPurple
		c.Flat.UIGradient.Color = ColorSequence.new(pal[1], pal[2])
		c.Flat.Label.Text = a.label or ""
	end
	c.Tokens.Text = data.tokens or ""
end

------------------------------------------------------------------ floating label over a rack item (user 2026-11-17, after a reference image)
-- A label in the world over a tool or a bag on its pedestal: the name, an icon with a number, and a bottom line that is
-- the price (coin and number) or a note (OWNED, EQUIPPED, "BUY THE X FIRST").
-- Its size is in studs, so neighbours 3.6 studs apart never overlap at any distance, and all its text is scaled.
-- d = { name, statIcon, coinIcon, outlined = { [assetId] = true } }. Built in Edit as the template StarterGui.RackLabel
-- (disabled); the RackShop client clones it for every pad and fills it with M.setRackLabel.
local TextService = game:GetService("TextService")
local LABEL_STROKE = 3 -- pixels, thinner than the screen text's: this text gets small at a distance
local function worldText(parent, name, str, x, y, w, h, col, wrapped)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextScaled = true, TextWrapped = wrapped == true, TextColor3 = col or WHITE,
		Position = UDim2.fromScale(x, y), Size = UDim2.fromScale(w, h), ZIndex = 3 }, parent)
	new("UIStroke", { Name = "UIStroke", Thickness = LABEL_STROKE, Color = BLACK, LineJoinMode = TEXT_JOIN }, l)
	return l
end
-- a square icon as tall as its row; one without its own outline gets four black copies behind it
local function worldIcon(parent, name, id, thin)
	local h = new("Frame", { Name = name, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), SizeConstraint = Enum.SizeConstraint.RelativeYY, LayoutOrder = 1, ZIndex = 3 }, parent)
	if not thin then
		for _, o in ipairs({ { -0.06, 0 }, { 0.06, 0 }, { 0, -0.06 }, { 0, 0.06 } }) do
			new("ImageLabel", { Name = "Ink", BackgroundTransparency = 1, Image = id, ImageColor3 = BLACK, ScaleType = Enum.ScaleType.Fit, Position = UDim2.fromScale(o[1], o[2]), Size = UDim2.fromScale(1, 1), ZIndex = 3 }, h)
		end
	end
	new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, Image = id, ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromScale(1, 1), ZIndex = 4 }, h)
	return h
end
-- an icon and a value, centred together
local function worldRow(parent, name, y, h, icon, thin, col)
	local row = new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromScale(0, y), Size = UDim2.fromScale(1, h), ZIndex = 3 }, parent)
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0.02, 0) }, row)
	worldIcon(row, "Icon", icon, thin)
	local v = worldText(row, "Value", "", 0, 0, 0.5, 1, col)
	v.LayoutOrder = 2
	v.TextXAlignment = Enum.TextXAlignment.Left
	return row
end
function M.rackLabel(parent, d)
	local thin = d.outlined or {}
	-- 3.5 studs wide: the bag pads are 3.6 apart. The client sets StudsOffset from the size of the model under it.
	local g = new("BillboardGui", { Name = d.name or "RackLabel", Size = UDim2.fromScale(3.5, 2.6), StudsOffset = Vector3.new(0, 3, 0), MaxDistance = 55, LightInfluence = 0,
		ResetOnSpawn = false, Enabled = false }, parent)
	worldText(g, "Title", "NAME", 0, 0, 1, 0.4, WHITE, true)
	worldRow(g, "Stat", 0.415, 0.17, d.statIcon, thin[d.statIcon], WHITE)
	worldRow(g, "Price", 0.61, 0.22, d.coinIcon, thin[d.coinIcon], M.COLOR.lime[1])
	-- a note takes the price's place: one word (OWNED) at the price's height, or a sentence on up to three lines
	-- ("BUY THE INDUSTRIAL VACUUM FIRST"); M.setRackLabel sets its height
	local note = worldText(g, "Note", "", 0, 0.61, 1, 0.39, WHITE, true)
	note.TextYAlignment = Enum.TextYAlignment.Top
	note.Visible = false
	M.rackPills(g)
	return g
end
-- (2026-11-22, UI quality pass, approved mockup) the price and the note sit on pills: lime price, one word for the
-- rest (LOCKED grey, EQUIPPED lime, OWNED blue, BLACK MARKET purple) instead of "BUY THE X FIRST" sentences
function M.rackPills(g)
	for _, name in ipairs({ "PricePill", "NotePill" }) do
		if not g:FindFirstChild(name) then
			local p = new("Frame", { Name = name, Position = UDim2.fromScale(0.12, 0.6), Size = UDim2.fromScale(0.76, 0.23), BackgroundColor3 = WHITE, ZIndex = 2, Visible = false }, g)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, p)
			new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, p)
			new("UIGradient", { Rotation = 90, Color = ColorSequence.new(M.COLOR.btnLime[1], M.COLOR.btnLime[2]) }, p)
		end
	end
	local v = g:FindFirstChild("Price") and g.Price:FindFirstChild("Value")
	if v then v.TextColor3 = WHITE end
end
local function rackNote(note)
	local up = string.upper(note or "")
	if up:find("FIRST$") then return "LOCKED", M.COLOR.btnGrey end
	if up:find("BLACK MARKET") then return "BLACK MARKET", M.COLOR.btnPurple end
	if up == "EQUIPPED" then return "EQUIPPED", M.COLOR.btnLime end
	if up == "OWNED" then return "OWNED", M.COLOR.btnBlue end
	return up, M.COLOR.plum
end
-- The value of a row gets the width of its text: the text is scaled to the row's height, so its box must have the
-- text's own proportions for the icon and the number to sit centred together.
local function fitValue(gui, row, str)
	local v = row.Value
	v.Text = str
	task.spawn(function()
		local params = Instance.new("GetTextBoundsParams")
		params.Text = str
		params.Font = FONT
		params.Size = 100
		params.Width = 100000
		local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
		if ok and v.Parent and v.Text == str and bounds.Y > 0 then
			local rowHeight = gui.Size.Y.Scale * row.Size.Y.Scale
			v.Size = UDim2.fromScale(math.min(0.8, bounds.X / bounds.Y * rowHeight / gui.Size.X.Scale * 1.04), 1)
		end
	end)
end
-- (2026-11-22, round 3, approved mockup) far away a label shows its name and its pill only; the stat line comes in
-- near the rack (RackShop calls M.setRackNear), and the name drops into the stat's place meanwhile
local RACK_FAR_DROP = 0.19
local function rackIcon(name)
	local icons = game:GetService("ReplicatedStorage"):FindFirstChild("UiIcons")
	local id = icons and icons:GetAttribute(name)
	return if typeof(id) == "string" and id ~= "" then id else nil
end
function M.setRackNear(gui, near)
	gui:SetAttribute("Far", not near)
	local stat = gui:FindFirstChild("Stat")
	if stat then stat.Visible = near end
	local base = gui.Title:GetAttribute("BaseY")
	if typeof(base) == "number" then
		gui.Title.Position = UDim2.fromScale(0, base + (if near then 0 else RACK_FAR_DROP))
	end
end
-- data = { title, stat, statIcon = asset id or nil (keeps the template's), price = text or nil, note = text when there is
--   no price, noteColor }
function M.setRackLabel(gui, data)
	-- a two-line name (the caller breaks a long one) fills the title's place; a one-line name sits on its lower half,
	-- so every name has the same letter height
	local title = data.title or ""
	local two = title:find("\n", 1, true) ~= nil
	gui.Title.Text = title
	gui.Title:SetAttribute("BaseY", two and 0 or 0.2)
	gui.Title.Position = UDim2.fromScale(0, (two and 0 or 0.2) + (if gui:GetAttribute("Far") then RACK_FAR_DROP else 0))
	gui.Title.Size = UDim2.fromScale(1, two and 0.4 or 0.2)
	if data.statIcon then
		for _, i in ipairs(gui.Stat.Icon:GetChildren()) do
			if i:IsA("ImageLabel") then i.Image = data.statIcon end
		end
	end
	fitValue(gui, gui.Stat, data.stat or "")
	gui.Price.Visible = data.price ~= nil
	gui.Note.Visible = data.price == nil
	local pp, np = gui:FindFirstChild("PricePill"), gui:FindFirstChild("NotePill")
	if pp then pp.Visible = data.price ~= nil end
	if data.price then
		fitValue(gui, gui.Price, data.price)
		if np then np.Visible = false end
	else
		local note, pal = rackNote(data.note)
		-- (2026-11-22, round 3) LOCKED carries the padlock icon at the pill's left end
		local lockId = note == "LOCKED" and rackIcon("lock") or nil
		gui.Note.Text = note
		gui.Note.TextColor3 = WHITE
		gui.Note.Position = UDim2.fromScale(lockId and 0.085 or 0, 0.625)
		gui.Note.Size = UDim2.fromScale(1, 0.19)
		if np then
			np.Visible = note ~= ""
			local w = math.clamp(0.16 + #note * 0.062, 0.42, 0.98) + (lockId and 0.17 or 0)
			np.Position = UDim2.fromScale((1 - w) / 2, 0.6)
			np.Size = UDim2.fromScale(w, 0.23)
			np.UIGradient.Color = ColorSequence.new(pal[1], pal[2])
			local lock = np:FindFirstChild("Lock")
			if lockId and not lock then
				lock = new("ImageLabel", { Name = "Lock", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5),
					SizeConstraint = Enum.SizeConstraint.RelativeYY, Size = UDim2.fromScale(1.3, 1.3), ZIndex = 4 }, np)
			end
			if lock then
				lock.Visible = lockId ~= nil
				if lockId then
					lock.Image = lockId
					-- its centre 0.09 of the label's width in from the pill's left end (the position is in the pill's width)
					lock.Position = UDim2.fromScale(0.09 / w, 0.5)
				end
			end
		end
	end
end

------------------------------------------------------------------ zone title (user 2026-11-17): a small title under the objective while the player stands in a zone
-- It lives in the HUD's Top region (HeistHud.Top), so it scales with the HUD and steps aside with it when a window opens.
function M.zoneTitle(top)
	local l = top:FindFirstChild("ZoneTitle")
	if not l then
		l = text(top, "ZoneTitle", "", 330, 142, 36, 6, WHITE)
		for _, o in ipairs({ l, top:FindFirstChild("ZoneTitleDrop") }) do
			o.TextTransparency = 1
			o.UIStroke.Transparency = 1
			new("UIScale", { Name = "Pop" }, o)
		end
	end
	-- (2026-11-23, UI quality pass round 4) the title sits on a dark HUD plate, so it reads as HUD and not as a word
	-- lying over the rack labels behind it (seen on a phone)
	if not top:FindFirstChild("ZonePlate") then
		local p = rect(top, "ZonePlate", 0, 0, 120, 50, 25, 4, PLATE); ink(p, 3)
		p.AnchorPoint = Vector2.new(0.5, 0.5)
		p.Position = UDim2.fromOffset(330, 142)
		p.BackgroundTransparency = 1
		for _, st in ipairs(p:GetChildren()) do if st:IsA("UIStroke") then st.Transparency = 1 end end
		new("UIScale", { Name = "Pop" }, p)
	end
	return l
end
-- str = nil hides it; otherwise it pops in with that text and colour
function M.setZoneTitle(top, str, col)
	local l = M.zoneTitle(top)
	local on = str ~= nil
	local plate = top:FindFirstChild("ZonePlate")
	if plate then
		local info = TweenInfo.new(on and 0.15 or 0.22, Enum.EasingStyle.Quad)
		if on then
			plate.Size = UDim2.fromOffset(44 + math.ceil(#str * 36 * 0.68), 50)
			local pop = plate:FindFirstChild("Pop")
			if pop then
				pop.Scale = 0.6
				TS:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end
		end
		TS:Create(plate, info, { BackgroundTransparency = on and 0.16 or 1 }):Play()
		for _, st in ipairs(plate:GetChildren()) do
			if st:IsA("UIStroke") then TS:Create(st, info, { Transparency = on and 0 or 1 }):Play() end
		end
	end
	for _, o in ipairs({ l, top:FindFirstChild("ZoneTitleDrop") }) do
		if on then
			o.Text = str
			if o == l then o.TextColor3 = col or WHITE end
			local pop = o:FindFirstChild("Pop")
			if pop then
				pop.Scale = 0.6
				TS:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end
		end
		local info = TweenInfo.new(on and 0.15 or 0.22, Enum.EasingStyle.Quad)
		TS:Create(o, info, { TextTransparency = on and 0 or 1 }):Play()
		local stroke = o:FindFirstChild("UIStroke")
		if stroke then TS:Create(stroke, info, { Transparency = on and 0 or 1 }):Play() end
	end
end

function M.setBar(gui, frac, secs)
	local bar = gui.Root.Stage:FindFirstChild("Bar")
	if not bar then return end
	local w = math.max(5, math.floor(math.clamp(frac, 0, 1) * bar:GetAttribute("BarWidth") + 0.5))
	local a, b = UDim2.new(0, w, 1, 0), UDim2.new(0, w + 4, 1, 0)
	if secs then
		TS:Create(bar.Fill, TweenInfo.new(secs, Enum.EasingStyle.Quad), { Size = a }):Play()
		TS:Create(bar.FillEdge, TweenInfo.new(secs, Enum.EasingStyle.Quad), { Size = b }):Play()
	else bar.Fill.Size = a; bar.FillEdge.Size = b end
end

------------------------------------------------------------------ hideout lobby (Agent B, 2026-11-18; user: the lobby GUI "utilizza lo stesso stile che sta in game")
-- M.lobby(parent, cfg) builds the lobby's screens with this kit's helpers and rules, all disabled; StarterPlayerScripts/MainMenu/LobbyHud
-- binds them (M.live / M.hudLive). cfg = { gemIcon, gearIcon, vaultIcon, robuxIcon, robuxItems, icons, thin = { [assetId] = true } }.
--   2026-11-19: a ROBUX tile and WH_LobbyRobux ("Robux Shop": one card per RobuxShopConfig item; each card has a COMING SOON
--   plate and a hidden Buy button with the Robux price, shown by LobbyHud once the item is on sale). Rebuilt the same day by
--   Agent A as M.robuxShop (one scrolling page with side tabs, a featured offer, packs with computed value labels).
--   WH_LobbyRail (SHOP / SETTINGS tiles, where the game's rail is), WH_LobbyStats (gems, where the game's currency is), WH_LobbyTop (title),
--   WH_LobbyShop and WH_LobbySettings (windows built like the upgrade window), WH_LobbyHeist (the pad's plan: map, difficulty,
--   players; M.heistPlan, 2026-11-20; it was WH_LobbyCrew, "How many players?").
local function lobbyCorner(parent, name, anchor, pos, w, h)
	local gui = new("ScreenGui", { Name = name, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 10, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, parent)
	gui:SetAttribute("FolkStud", "hud"); gui:SetAttribute("FitHeight", 1080)
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = anchor, Position = pos, Size = UDim2.fromOffset(w, h) }, gui)
	new("UIScale", { Name = "Fit" }, root)
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = anchor, Position = UDim2.fromScale(anchor.X, anchor.Y), Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	return gui, s
end
-- (2026-11-22) a plain kit window on a canvas w x h: the window fills it minus a 20 px margin
local function lobbyWindow(parent, name, title, icon, thin, w, h)
	w, h = w or 740, h or 620
	local gui, s = screen(parent, name, w, h, nil, "lobby")
	gui.Enabled = false
	kitWindow(s, 20, 20, w - 40, h - 40, title, icon, thin)
	return gui, s
end
-- BLACK MARKET (Agent B, 2026-11-19; restyled 2026-11-22 by Agent A as the one window family). Two screens share one
-- frame and stand in the same place: WH_LobbyShop (EQUIPMENT, built by M.blackMarket) and WH_LobbyTalents (SKILL TREE,
-- built by M.talents). A tab is a button with Action "tab" and Offer = its screen's name; MainMenu/LobbyHud swaps the two
-- screens in place. Frame: 1180 x 640, kit window, gem sticker, BLACK MARKET, X, Stage.TabEquipment / Stage.TabSkills
-- in a row under the header (the open one gold, attribute Active), Stage.Balance (GemIcon, Gems) in the header strip.
local MARKET_TABS = { { "Equipment", "EQUIPMENT", "WH_LobbyShop" }, { "Skills", "SKILL TREE", "WH_LobbyTalents" } }
local function marketWindow(parent, name, tab, cfg)
	local thin = cfg.thin or {}
	local W, H = 1180, 640
	local gui, s = screen(parent, name, W, H, nil, "lobby")
	gui.Enabled = false
	gui:SetAttribute("NeedW", W + 30); gui:SetAttribute("NeedH", H + 20)
	kitWindow(s, 20, 20, 1140, 600, "Black Market", cfg.gemIcon, thin[cfg.gemIcon])
	local icons = cfg.icons or {}
	local x = 44
	for _, t in ipairs(MARKET_TABS) do
		local icon = if t[1] == "Equipment" then icons.handTool else M.ART.star
		local w = 74 + math.ceil(#t[2] * 14)
		kitTab(s, "Tab" .. t[1], x, 98, w, t[2], icon, if t[1] == "Equipment" then thin[icon] else nil, t[1] == tab, { action = "tab", offer = t[3] })
		x += w + 12
	end
	headerPill(s, "Balance", 1160 - 64 - 16 - 176, 31, 176, cfg.gemIcon, thin[cfg.gemIcon], "0", "GemIcon", "Gems")
	return gui, s
end
function M.lobby(parent, cfg)
	local thin = cfg.thin or {}
	local out = {}
	local icons = cfg.icons or {}
	-- right rail: MARKET (the Black Market), SKILLS, SHOP (Robux; gold, a "!" badge while the starter pack is not owned:
	-- LobbyHud), SETTINGS, INVITE (Action "invite"; LobbyHud hides it where invites are not allowed). Tile names stay
	-- TileSHOP / TileSKILLS / TileROBUX / TileSETTINGS / TileINVITE.
	local shopIcon = cfg.shopIcon or icons.shop or cfg.robuxIcon
	local tiles = { { label = "SHOP", word = "MARKET", icon = cfg.gemIcon, color = M.COLOR.btnOrange, opens = "WH_LobbyShop" },
		{ label = "SKILLS", icon = M.ART.star, color = M.COLOR.btnBlue, opens = "WH_LobbyTalents" },
		{ label = "ROBUX", word = "SHOP", icon = shopIcon, color = M.COLOR.btnGold, opens = "WH_LobbyRobux", badge = true },
		{ label = "SETTINGS", icon = cfg.gearIcon, color = M.COLOR.btnPurple, opens = "WH_LobbySettings" },
		{ label = "INVITE", icon = icons.friends, color = M.COLOR.btnBlue, action = "invite" } }
	local rail, rs = lobbyCorner(parent, "WH_LobbyRail", Vector2.new(1, 0.5), UDim2.new(1, -10, 0.5, 0), 112, #tiles * 124)
	rail.Root:SetAttribute("KeepCentre", true); rail.Root:SetAttribute("GridStep", 124)
	for i, d in ipairs(tiles) do
		local y = (i - 1) * 124
		shadow(rs, "Tile" .. d.label, 0, y, 112, 110, 16, 2)
		local b = button(rs, "Tile" .. d.label, 0, y, 112, 110, 16, d.color, 3, { action = d.action or "open", offer = d.opens, lip = 6, plain = true })
		if d.icon then
			sticker(b, "Icon", d.icon, 56, 40, 70, b.ZIndex + 1, nil, thin[d.icon])
		else
			text(b, "Plus", "+", 56, 38, 64, b.ZIndex + 2)
		end
		local word = d.word or d.label
		text(b, "Label", word, 56, 86, if #word > 6 then 18 else 20, b.ZIndex + 2)
		if d.badge then
			local t = rect(b, "Badge", 86, -12, 34, 34, nil, b.ZIndex + 4, M.COLOR.btnRed[2]); ink(t, 3)
			new("UICorner", { CornerRadius = UDim.new(1, 0) }, t)
			text(t, "Text", "!", 17, 16, 22, b.ZIndex + 5)
			t:SetAttribute("Wiggle", 0)
			t.Visible = false
		end
	end
	out.rail = rail
	-- top right: the gems on a dark plate, the way the game shows its counters; LobbyHud adds the NEXT plate under it
	local stats, ss = lobbyCorner(parent, "WH_LobbyStats", Vector2.new(1, 0), UDim2.new(1, -16, 0, 16), 300, 210)
	local plate = rect(ss, "Plate", 300 - 196, 0, 196, 62, 31, 2, PLATE); plate.BackgroundTransparency = 0.16; ink(plate, 3)
	sticker(ss, "GemIcon", cfg.gemIcon, 300 - 196 + 34, 31, 54, 4, nil, thin[cfg.gemIcon])
	text(ss, "Gems", "0", 300 - 196 + 66, 31, 34, 5, WHITE, "left")
	out.stats = stats
	-- top: one colour per word, like the game's objective, on a dark plate
	local top, tp = lobbyCorner(parent, "WH_LobbyTop", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 12), 660, 120)
	local tplate = rect(tp, "Plate", 60, 0, 540, 108, 24, 1, PLATE); tplate.BackgroundTransparency = 0.16; ink(tplate, 3)
	local title = text(tp, "Title", "<font color='#FFA32A'>START</font> THE <font color='#8CE63A'>HEIST!</font>", 350, 38, 42, 6)
	title.RichText = true
	tp.TitleDrop.Text = "START THE HEIST!"
	sticker(tp, "VaultIcon", cfg.vaultIcon, 104, 38, 56, 7, nil, thin[cfg.vaultIcon])
	text(tp, "Sub", "STEP ON A GREEN PAD", 330, 84, 20, 5)
	out.top = top

	-- BLACK MARKET: its EQUIPMENT tab (2026-11-19; the SKILL TREE tab is M.talents)
	out.shop = M.blackMarket(parent, cfg)

	-- SETTINGS (2026-11-22: the kit window; volumes as 10 pips with blue - / +, GRAPHICS LOW / MEDIUM / HIGH (GraphicsQuality
	-- writes Value), switches grey OFF / lime ON). Row<Key>: Label, Minus, Plus, Value (+ Pips), or On / Off.
	local rows = { { "EffectsVolume", "EFFECTS VOLUME", "volume" }, { "MusicVolume", "MUSIC VOLUME", "volume" }, { "Graphics", "GRAPHICS", "graphics" },
		{ "ReduceEffects", "REDUCE EFFECTS", "switch" }, { "SkipIntro", "SKIP INTRO", "switch" } }
	local RH, RG, WW = 78, 12, 700
	local WH = 66 + 22 + #rows * RH + (#rows - 1) * RG + 26
	local settings, se = lobbyWindow(parent, "WH_LobbySettings", "Settings", cfg.gearIcon, thin[cfg.gearIcon], WW + 40, WH + 40)
	M.settingsRows(se, 20 + 24, 20 + 66 + 22, WW - 48, rows)
	out.settings = settings

	-- ROBUX SHOP: one scrolling page with tabs (M.robuxShop)
	out.robux = M.robuxShop(parent, cfg)
	-- the pad's window: the map, the difficulty and the players (M.heistPlan, WH_LobbyHeist)
	out.crew = M.heistPlan(parent, cfg)
	return out
end
-- settings rows (shared by the lobby's window and the game's copy, StarterPlayerScripts/GameSettings)
function M.settingsRows(se, x, y0, rw, rows, z)
	z = z or 3
	local RH, RG = 78, 12
	for i, r in ipairs(rows) do
		local y = y0 + (i - 1) * (RH + RG)
		shadow(se, "Row" .. r[1], x, y, rw, RH, 13, z - 1)
		local f = rect(se, "Row" .. r[1], x, y, rw, RH, 13, z); ink(f, 3); grad(f, ROW_TOP, ROW_BOT)
		text(f, "Label", r[2], 22, RH / 2, 24, z + 1, WHITE, "left")
		if r[3] == "volume" or r[3] == "graphics" then
			local minus = button(f, "Minus", rw - 330, 14, 56, 48, 10, M.COLOR.btnBlue, z + 1, { action = "minus", offer = r[1], lip = 4, plain = true })
			text(minus, "Label", "-", 28, 20, 34, z + 3)
			local plus = button(f, "Plus", rw - 72, 14, 56, 48, 10, M.COLOR.btnBlue, z + 1, { action = "plus", offer = r[1], lip = 4, plain = true })
			text(plus, "Label", "+", 28, 20, 34, z + 3)
			if r[3] == "volume" then
				pips(f, "Pips", rw - 258, RH / 2 - 7, 172, 10, z + 1)
				text(f, "Value", "10", rw - 172, RH / 2, 22, z + 2).Visible = false
			else
				text(f, "Value", "HIGH", rw - 172, RH / 2, 26, z + 2, hex("FFD84A"))
			end
		elseif r[3] == "switch" then
			local on = button(f, "On", rw - 138, 15, 118, 48, 24, M.COLOR.btnLime, z + 1, { action = "toggle", offer = r[1], lip = 4, plain = true })
			text(on, "Label", "ON", 40, 21, 22, z + 3)
			local k1 = rect(on, "Knob", 118 - 44, 5, 34, 34, 17, z + 3, WHITE); ink(k1, 3)
			local off = button(f, "Off", rw - 138, 15, 118, 48, 24, M.COLOR.btnGrey, z + 1, { action = "toggle", offer = r[1], lip = 4, plain = true })
			text(off, "Label", "OFF", 80, 21, 22, z + 3)
			local k2 = rect(off, "Knob", 9, 5, 34, 34, 17, z + 3, WHITE); ink(k2, 3)
			on.Visible = false
		end
	end
	return y0 + #rows * (RH + RG) - RG
end

------------------------------------------------------------------ SKILL TREE tab of the Black Market (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree;
-- 2026-11-19, record B-2026-11-19-black-market-skill-tree: English, clearer perks, a tab of the Black Market)
-- M.talents(parent, cfg) builds WH_LobbyTalents, disabled, in the Black Market's frame (marketWindow). cfg = { config =
-- Shared.TalentConfig, gemIcon, icons = { [UiIcons name] = assetId }, thin = { [assetId] = true } }. The free centre node on
-- the left, one row per branch (initial -> advanced -> final), a detail panel on the right; laid out wide and low so phones
-- (landscape) keep it big. Every node is a button (Action "node", Offer = id); the panel's button has Action "act".
-- MainMenu/LobbyHud/TalentsWindow paints it at runtime. Names it uses: Stage.Node<Id> (Face gradient, Caption, Icon, Chip with
-- IconLock / IconPlus / IconLevel / IconCheck / IconStar + Label, Pip1..3, Tag), Stage.Glow<Id> (selected / available /
-- equipped; no spinning rays here: the kit's rays image has no permission in this universe and does not load),
-- Stage.Link_<Id> (the line into that node), Stage.Balance.Gems, Stage.Status, Stage.Detail (Icon, Caption, Branch, Chip, Desc,
-- Row1..2 (Label, Box1..3 with Value and Tag, Arrow1..2), Note, Need, Action (Label, Gem, Price), Message).
-- ("Caption", not "Name": a child called Name hides behind the property.)
local function fitText(parent, name, str, x, y, w, size, z, col, alignX)
	local left = alignX == "left"
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextColor3 = col or WHITE, ZIndex = z or 5,
		AnchorPoint = Vector2.new(left and 0 or 0.5, 0.5), Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, math.ceil(size * 1.3)),
		TextScaled = true, TextXAlignment = left and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center }, parent)
	new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = 8 }, l)
	new("UIStroke", { Name = "UIStroke", Thickness = size >= 20 and 3 or 2.2, Color = BLACK, LineJoinMode = TEXT_JOIN }, l)
	return l
end
local function wrapText(parent, name, str, x, y, w, h, size, z, col)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextColor3 = col or WHITE, ZIndex = z or 5,
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), TextSize = size, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top }, parent)
	new("UIStroke", { Name = "UIStroke", Thickness = 2, Color = BLACK, LineJoinMode = TEXT_JOIN }, l)
	return l
end
-- a state chip: an icon (drawn, so it reads without colour) and a word
local function talentChip(parent, x, y, w, z)
	local c = rect(parent, "Chip", x, y, w, 26, 8, z, BLACK); c.BackgroundTransparency = 0.25
	local function holder(name) return new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(5, 3), Size = UDim2.fromOffset(18, 20), ZIndex = z + 1 }, c) end
	local lock = holder("IconLock")
	local sh = new("Frame", { Name = "Shackle", BackgroundTransparency = 1, Position = UDim2.fromOffset(4, 0), Size = UDim2.fromOffset(10, 12), ZIndex = z + 1 }, lock)
	round(sh, 5); new("UIStroke", { Thickness = 2.5, Color = WHITE }, sh)
	rect(lock, "Body", 1, 8, 16, 11, 3, z + 2, WHITE)
	local plus = holder("IconPlus")
	rect(plus, "H", 1, 8, 16, 4, 1, z + 1, M.COLOR.lime[1]); rect(plus, "V", 7, 2, 4, 16, 1, z + 1, M.COLOR.lime[1])
	local lv = holder("IconLevel")
	for i, hgt in ipairs({ 6, 11, 16 }) do rect(lv, "Bar" .. i, (i - 1) * 6, 19 - hgt, 4, hgt, 1, z + 1, M.COLOR.gold[1]) end
	local check = holder("IconCheck")
	local a = rect(check, "A", 1, 12, 8, 4, 1, z + 1, M.COLOR.lime[1]); a.Rotation = 45
	local b = rect(check, "B", 4, 8, 15, 4, 1, z + 1, M.COLOR.lime[1]); b.Rotation = -55
	art(c, "IconStar", M.ART.star, 14, 13, 24, z + 1)
	fitText(c, "Label", "", 28, 13, w - 32, 13, z + 2, WHITE, "left")
	return c
end
-- (2026-11-22, UI quality pass round 3) icons that read better than TalentConfig's (B's data stays as it is): a pile of
-- chips for the bonus chain, a heart for the hit that leaves you standing
M.TALENT_ICON = { Domino = "chipStack", ManiDoro = "chipCase", UltimaChance = "heart" }
-- the "+" badge on a node's bottom-right corner while it can be bought (TalentsWindow shows it instead of a READY chip;
-- the top corners hold the branch names and the FINAL tags)
function M.talentBadge(b)
	local old = b:FindFirstChild("Badge")
	if old then old:Destroy() end
	local z = b.ZIndex + 5
	local w, h = b.Size.X.Offset, b.Size.Y.Offset
	local g = rect(b, "Badge", w - 28, h - 34, 40, 40, 20, z, WHITE); ink(g, 3)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(M.COLOR.btnLime[1], M.COLOR.btnLime[2]) }, g)
	rect(g, "HInk", 7, 15, 26, 10, 3, z + 1, BLACK)
	rect(g, "VInk", 15, 7, 10, 26, 3, z + 1, BLACK)
	rect(g, "H", 9, 17, 22, 6, 2, z + 2, WHITE)
	rect(g, "V", 17, 9, 6, 22, 2, z + 2, WHITE)
	g.Visible = false
	return g
end
function M.talents(parent, cfg)
	local T, thin, icons = cfg.config, cfg.thin or {}, cfg.icons or {}
	local function iconOf(name) return name == "star" and M.ART.star or icons[name] end
	-- the Black Market's frame, on its SKILL TREE tab (2026-11-19; it was its own window, "Talenti della banda")
	local gui, s = marketWindow(parent, "WH_LobbyTalents", "Skills", cfg)

	local ROWS, COLS, CW, CH = { 112, 252, 392 }, { 236, 426, 616 }, 170, 104
	local function link(name, x, y, w, h)
		local l = rect(s, name, x, y, w, h, 2, 1, hex("5A5A66")); ink(l, 2)
		return l
	end
	link("LinkCentre", 194, 300, 20, 8)
	link("LinkTrunk", 208, 160, 8, 288)
	local function nodeCard(id, x, y, w, h, pal)
		local def = T.Nodes[id]
		local glow = rect(s, "Glow" .. id, x - 6, y - 6, w + 12, h + 12, 18, 1, M.COLOR.gold[1]); glow.BackgroundTransparency = 1
		shadow(s, "Node" .. id, x, y, w, h, 14, 2)
		local b = button(s, "Node" .. id, x, y, w, h, 14, pal, 3, { action = "node", offer = id, lip = 6, studs = 0.75 })
		fitText(b, "Caption", string.upper(def.Name), w / 2, 18, w - 14, 17, b.ZIndex + 2)
		local icon = iconOf(M.TALENT_ICON[id] or def.Icon)
		sticker(b, "Icon", icon, 30, h - 42, 44, b.ZIndex + 1, nil, thin[icon])
		talentChip(b, 58, h - 60, w - 66, b.ZIndex + 2)
		M.talentBadge(b)
		if def.Max > 1 then
			for i = 1, def.Max do
				local p = rect(b, "Pip" .. i, 60 + (i - 1) * 22, h - 26, 14, 14, 7, b.ZIndex + 2, BLACK); ink(p, 2)
			end
		end
		if def.Final then
			local tag = rect(b, "Tag", w - 58, -19, 66, 20, 7, b.ZIndex + 4, M.COLOR.gold[2]); ink(tag, 3)
			text(tag, "Text", "FINAL", 33, 9, 13, b.ZIndex + 5)
		end
		return b
	end
	-- the centre node
	local centre = nodeCard("Banda", 44, 237, 150, 134, M.COLOR.purple)
	centre.Icon.Position = UDim2.fromOffset(75, 60); for _, im in ipairs(centre.Icon:GetChildren()) do im.Size = UDim2.fromOffset(58, 58) end
	centre.Chip.Position = UDim2.fromOffset(12, 96); centre.Chip.Size = UDim2.fromOffset(126, 26)
	for i, br in ipairs(T.Branches) do
		local y = ROWS[i]
		local col = hex(br.Color)
		text(s, "Branch" .. br.Id, string.upper(br.Name), COLS[1], y - 15, 17, 5, col, "left")
		local pal = br.Id == "ColpoGrosso" and M.COLOR.gold or (br.Id == "Contrabbando" and M.COLOR.lime or M.COLOR.red)
		for j, id in ipairs(br.Nodes) do
			local x = COLS[j]
			link("Link_" .. id, j == 1 and 212 or x - 20, y + CH / 2 - 4, j == 1 and 24 or 20, 8)
			nodeCard(id, x, y, CW, CH, pal)
		end
	end
	fitText(s, "Status", "", 44, 520, 740, 15, 6, M.COLOR.gold[1], "left")

	-- the detail panel (2026-11-19, user: "rendi i perk piu comprensibili"): a plain sentence, then the values per level in
	-- boxes (up to two rows) or a final's three key numbers, a note, what it needs, the button
	local d = rect(s, "Detail", 820, 114, 316, 412, 14, 2, BLACK); d.BackgroundTransparency = 0.4; ink(d, 4)
	sticker(d, "Icon", M.ART.star, 44, 46, 64, 4)
	fitText(d, "Caption", "", 86, 30, 218, 26, 5, WHITE, "left")
	fitText(d, "Branch", "", 86, 58, 218, 15, 5, M.COLOR.gold[1], "left")
	talentChip(d, 86, 72, 170, 4)
	local desc = wrapText(d, "Desc", "", 14, 106, 288, 72, 15, 5)
	desc.TextScaled = true
	new("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 10 }, desc)
	for r = 1, 2 do
		local row = new("Frame", { Name = "Row" .. r, BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 180 + (r - 1) * 60), Size = UDim2.fromOffset(288, 58), ZIndex = 4 }, d)
		fitText(row, "Label", "", 0, 8, 288, 14, 5, hex("D8CCFF"), "left")
		for i = 1, 3 do
			local x = (i - 1) * 102
			local box = rect(row, "Box" .. i, x, 18, 84, 40, 8, 4, BLACK); box.BackgroundTransparency = 0.45; ink(box, 2)
			fitText(box, "Value", "", 42, 13, 78, 19, 6)
			fitText(box, "Tag", "", 42, 32, 78, 11, 6, hex("B9B2D6"))
			if i < 3 then text(row, "Arrow" .. i, ">", x + 93, 38, 16, 5, hex("D8CCFF")) end
		end
	end
	wrapText(d, "Note", "", 14, 246, 288, 54, 13, 5, hex("D8CCFF"))
	fitText(d, "Need", "", 14, 314, 288, 15, 5, WHITE, "left")
	local act = button(d, "Action", 14, 330, 288, 56, 12, M.COLOR.lime, 5, { action = "act", lip = 5 })
	fitText(act, "Label", "UNLOCK", 100, 25, 176, 24, act.ZIndex + 2)
	art(act, "Gem", cfg.gemIcon, 206, 25, 30, act.ZIndex + 2)
	fitText(act, "Price", "0", 224, 25, 60, 24, act.ZIndex + 2, WHITE, "left")
	fitText(d, "Message", "", 14, 398, 288, 15, 5, WHITE, "left")
	-- (2026-11-22) under the tab row of the kit window
	local KEEP = { WindowShadow = true, Window = true, Header = true, Icon = true, Title = true, TitleDrop = true, Close = true, Balance = true, Modal = true }
	for _, c in s:GetChildren() do
		if c:IsA("GuiObject") and not KEEP[c.Name] and c.Name:sub(1, 3) ~= "Tab" then c.Position += UDim2.fromOffset(0, 60) end
	end
	return gui
end

-- The EQUIPMENT tab (Agent B, 2026-11-19; cards 2026-11-20, record B-2026-11-20-black-market-gear): one card per
-- Shared/GearConfig item (cfg.gear, or the module itself), then COMING SOON slots up to six. A card (Slot<i>, attribute
-- GearId): Band (the item's colour), Preview (ViewportFrame, filled by MainMenu/LobbyHud), Caption, Kind, Lines, Need
-- (filled at run time: what the heist needs and its token price), Buy (Action "buygear", Offer = id; Gem, Price) and Owned
-- (Label). A slot: Watermark, Mark, Soon. Foot: the hint, and the server's answers.
local function gearConfig(cfg)
	if cfg.gear then return cfg.gear end
	local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
	local mod = shared and shared:FindFirstChild("GearConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok then return res end
	end
	return { Items = {} }
end
-- (2026-11-22, user-approved mockup: no COMING SOON plates) one card per item in a single row: the item's colour, a
-- type tag, the turning 3D preview, the name, one short line, what the heist needs (LobbyHud), the gem price.
-- Short lines (presentation only; GearConfig keeps its full lines): by item id, else the first line in capitals.
local GEAR_SHORT = { JackpotGauntlet = "JACKPOT X5 EVERY 10 GRABS", RoyalVault = "THE BIGGEST BAG", RoyalFlush = "CARDS PIERCE 2 MORE GUARDS" }
function M.blackMarket(parent, cfg)
	local gui, s = marketWindow(parent, "WH_LobbyShop", "Equipment", cfg)
	local items = gearConfig(cfg).Items or {}
	local n = math.clamp(#items, 1, 3)
	local CW, CH, GAP = 340, 392, 28
	local x0 = 20 + (1140 - (n * CW + (n - 1) * GAP)) / 2
	for i = 1, n do
		local it = items[i]
		if not it then break end
		local x, y = x0 + (i - 1) * (CW + GAP), 164
		local col = it.Color or M.COLOR.purple[2]
		shadow(s, "Slot" .. i, x, y, CW, CH, 14, 2)
		local f = rect(s, "Slot" .. i, x, y, CW, CH, 14, 3, col); ink(f, 4); f.ClipsDescendants = true
		grad(f, col:Lerp(WHITE, 0.18), col:Lerp(BLACK, 0.42))
		f:SetAttribute("GearId", it.Id)
		local gloss = rect(f, "Gloss", 10, 7, CW - 20, 14, 8, 4, WHITE); gloss.BackgroundTransparency = 0.78
		local kt = rect(f, "KindTag", 12, 16, 26 + #(it.Kind or "") * 14, 34, 8, 6, col:Lerp(BLACK, 0.5)); ink(kt, 3)
		text(kt, "Kind", string.upper(it.Kind or ""), (26 + #(it.Kind or "") * 14) / 2, 16, 20, 7)
		local pv = new("ViewportFrame", { Name = "Preview", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(CW / 2, 48), Size = UDim2.fromOffset(260, 170), BackgroundTransparency = 1,
			ZIndex = 4, Ambient = Color3.fromRGB(190, 180, 210), LightColor = WHITE, LightDirection = Vector3.new(-0.6, -1, -0.8) }, f)
		-- (round 4, 2026-11-23) a slightly smaller preview gives the two lines under the name taller boxes (they read
		-- small on a phone)
		fitText(f, "Caption", string.upper(it.Name), CW / 2, 240, CW - 20, 31, 5, WHITE)
		fitText(f, "Lines", GEAR_SHORT[it.Id] or string.upper((it.Lines or {})[1] or ""), CW / 2, 274, CW - 16, 23, 5, WHITE)
		fitText(f, "Need", "", CW / 2, 304, CW - 16, 24, 5, col:Lerp(WHITE, 0.75))
		local buy = button(f, "Buy", 18, 328, CW - 36, 50, 11, M.COLOR.btnLime, 5, { action = "buygear", offer = it.Id, lip = 5, plain = true })
		art(buy, "Gem", cfg.gemIcon, (CW - 36) / 2 - 46, 22, 34, buy.ZIndex + 2)
		fitText(buy, "Price", priceText(it.Gems or 0), (CW - 36) / 2 - 24, 22, 120, 30, buy.ZIndex + 2, WHITE, "left")
		local owned = rect(f, "Owned", 18, 328, CW - 36, 46, 11, 5, M.COLOR.btnGold[2]); ink(owned, 4)
		fitText(owned, "Label", "OWNED", (CW - 36) / 2, 23, CW - 60, 24, 6)
		owned.Visible = false
	end
	fitText(s, "Foot", "UNLOCK ONCE WITH GEMS, BUY IN EVERY HEIST", 590, 584, 1000, 22, 5, hex("FFD84A"))
	return gui
end

------------------------------------------------------------------ the pad's heist plan (Agent B, 2026-11-20, record B-2026-11-20-difficulty-maps)
-- User 2026-11-20: at the lobby pad the first player picks the map and its difficulty besides the players; the Casino is
-- the only map, the others COMING SOON; difficulties unlock in order. M.heistPlan(parent, cfg) builds WH_LobbyHeist,
-- disabled; it replaces WH_LobbyCrew ("How many players?"). cfg = { vaultIcon, thin, icons, gemIcon, config = Shared/DifficultyConfig }.
-- (Agent A, 2026-12-11, record A-2026-12-11-pad-create-game; user: "per lo start copi quest ui quando entri nel pad", a
-- "Create Game" screenshot from another game, layout only; mockups approved "Approvo, procedi") three kit windows side by
-- side instead of one: HEIST RULES on the left (what the shown difficulty changes; a short version over SAVES when the
-- save slots are on), PLAN THE HEIST in the middle (MAX PLAYERS - n +, DIFFICULTY < name >, PLAY, the X = leave the pad),
-- MAPS on the right (the Casino, then the COMING SOON maps locked; the user asked for them back), AUTO START under it.
-- Names MainMenu/LobbyHud binds (all under Stage):
--   Plan: Close (Action "close"), SizeMinus / SizePlus (Action "size", Offer -1 / 1), SizeValue.Label, DiffPrev /
--     DiffNext (Action "diffStep", Offer -1 / 1), DiffValue (Label, Lock), DiffNote, Start (Action "start"; Label, LabelDrop)
--   Timer (Icon, Label); Rules and RulesSmall: Rule1..3 (Icon, Text), RuleExtra (Text), Foot (Rules only);
--   Saves: Slot1..3 (Action "slot", Offer n; SlotName, Line, Meta1, Meta2) with GlowSlot1..3, DeleteSave (Action "delete");
--   Maps: Map<Id> (Action "map", Offer id; Caption, Desc, MapNo, Tag) with GlowMap<Id>; Confirm (the delete-save box,
--   built by LobbyHud's owner in Edit, Agent A 2026-11-30: copied over when the window is rebuilt).
local function heistConfig(cfg)
	if cfg.config then return cfg.config end
	local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
	local mod = shared and shared:FindFirstChild("DifficultyConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok then return res end
	end
	return { Maps = {}, Difficulties = {} }
end
local DIFF_PAL = { Normal = M.COLOR.btnLime, Hard = M.COLOR.btnOrange, Impossible = M.COLOR.btnRed }
M.DIFF_PAL = DIFF_PAL
M.PLAN_SIZE = Vector2.new(1176, 520)
function M.heistPlan(parent, cfg)
	local C, thin, icons = heistConfig(cfg), cfg.thin or {}, cfg.icons or {}
	local W, H = M.PLAN_SIZE.X, M.PLAN_SIZE.Y
	local gui, s = screen(parent, "WH_LobbyHeist", W, H, nil, "lobby")
	gui.Enabled = false
	gui.DisplayOrder = 30
	gui:SetAttribute("Layout", "CreateGame")
	local GOLD_TEXT, SOFT, DARK = hex("FFD84A"), hex("D8C8FF"), hex("1B0732")
	local function holder(name, x, y, w, h)
		return new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h + 9) }, s)
	end
	local function glow(p, name, x, y, w, h, r, m)
		m = m or 7 -- (a picked slot rests 4% bigger: its ring is wider)
		local g = rect(p, name, x - m, y - m, w + 2 * m, h + 2 * m, r + m - 2, 1, hex("FFD84A")); ink(g, 3)
		g.Visible = false
		return g
	end
	local function box(p, name, x, y, w, h)
		local b = rect(p, name, x, y, w, h, 12, 3, DARK); ink(b, 4)
		return b
	end
	local function row(p, name, x, y, w, h)
		local r = rect(p, name, x, y, w, h, 13, 3); ink(r, 3); grad(r, ROW_TOP, ROW_BOT)
		return r
	end
	-- ===== PLAN THE HEIST (middle)
	local CX, CW, CH = 304, 568, 440
	local plan = holder("Plan", CX, 0, CW, CH)
	kitWindow(plan, 0, 0, CW, CH, "Plan the heist", cfg.vaultIcon, thin[cfg.vaultIcon], { titleSize = 36 })
	text(plan, "SizeHead", "MAX PLAYERS", CW / 2, 98, 24, 5, GOLD_TEXT)
	local vx = CW / 2 - 70
	local minus = button(plan, "SizeMinus", vx - 92, 116, 78, 66, 12, M.COLOR.btnBlue, 4, { action = "size", offer = -1, lip = 6, plain = true })
	text(minus, "Label", "-", 39, 28, 48, minus.ZIndex + 2)
	local sv = box(plan, "SizeValue", vx, 116, 140, 66)
	text(sv, "Label", "1", 70, 33, 44, 5)
	local plus = button(plan, "SizePlus", vx + 154, 116, 78, 66, 12, M.COLOR.btnBlue, 4, { action = "size", offer = 1, lip = 6, plain = true })
	text(plus, "Label", "+", 39, 28, 44, plus.ZIndex + 2)
	text(plan, "DiffHead", "DIFFICULTY", CW / 2, 214, 24, 5, GOLD_TEXT)
	local dx = CW / 2 - 106
	local prev = button(plan, "DiffPrev", dx - 82, 232, 68, 66, 12, M.COLOR.btnBlue, 4, { action = "diffStep", offer = -1, lip = 6, plain = true })
	text(prev, "Label", "<", 34, 28, 40, prev.ZIndex + 2)
	local dv = box(plan, "DiffValue", dx, 232, 212, 66)
	fitText(dv, "Label", "NORMAL", 106, 33, 190, 36, 5, hex("8CFF00"))
	local lk = art(dv, "Lock", icons.lock, 28, 33, 36, 6)
	if lk then lk.Visible = false end
	local nxt = button(plan, "DiffNext", dx + 226, 232, 68, 66, 12, M.COLOR.btnBlue, 4, { action = "diffStep", offer = 1, lip = 6, plain = true })
	text(nxt, "Label", ">", 34, 28, 40, nxt.ZIndex + 2)
	fitText(plan, "DiffNote", "", CW / 2, 318, 440, 18, 5, hex("FFB3A8"))
	shadow(plan, "Start", (CW - 296) / 2, 338, 296, 80, 16, 2)
	local start = button(plan, "Start", (CW - 296) / 2, 338, 296, 80, 16, M.COLOR.btnLime, 3, { action = "start", lip = 7, plain = true })
	text(start, "Label", "PLAY", 148, 36, 48, start.ZIndex + 2)
	-- the time left to answer, under the middle window
	local timer = rect(s, "Timer", CX + CW / 2 - 120, CH + 18, 240, 42, 21, 3); ink(timer, 3); grad(timer, M.COLOR.btnBlue[1], M.COLOR.btnBlue[2])
	if icons.clock then sticker(timer, "Icon", icons.clock, 24, 21, 34, 4, nil, thin[icons.clock]) end
	fitText(timer, "Label", "AUTO START 25", 132, 21, 180, 22, 5)
	-- ===== HEIST RULES (left): what the shown difficulty changes; RulesSmall over SAVES when the slots are on
	local RULE_ICONS = { icons.token, icons.siren, cfg.gemIcon or icons.gem }
	local rules = holder("Rules", 0, 0, 290, CH)
	kitWindow(rules, 0, 0, 290, CH, "Heist rules", icons.siren, thin[icons.siren], { noClose = true, titleSize = 30 })
	for i = 1, 3 do
		local r = row(rules, "Rule" .. i, 14, 84 + (i - 1) * 72, 262, 56)
		art(r, "Icon", RULE_ICONS[i], 32, 28, 36, 5)
		fitText(r, "Text", "", 60, 28, 190, 24, 5, WHITE, "left")
	end
	local ex = row(rules, "RuleExtra", 14, 84 + 3 * 72, 262, 56)
	fitText(ex, "Text", "", 131, 28, 236, 24, 5, hex("FFF1A8"))
	fitText(rules, "Foot", "", 145, 84 + 4 * 72 + 14, 262, 16, 5, SOFT)
	local small = holder("RulesSmall", 0, 0, 290, 180)
	small.Visible = false
	kitWindow(small, 0, 0, 290, 180, "Heist rules", icons.siren, thin[icons.siren], { noClose = true, titleSize = 30 })
	for i = 1, 4 do
		local x, y = 12 + ((i - 1) % 2) * 134, 78 + math.floor((i - 1) / 2) * 50
		local r = row(small, if i == 4 then "RuleExtra" else "Rule" .. i, x, y, 128, 42)
		if i < 4 then
			art(r, "Icon", RULE_ICONS[i], 18, 21, 24, 5)
			fitText(r, "Text", "", 33, 21, 90, 15, 5, WHITE, "left")
		else
			fitText(r, "Text", "", 64, 21, 116, 15, 5, hex("FFF1A8"))
		end
	end
	-- ===== SAVES (left, under the short rules; only when the save slots are on: LobbyHud)
	local saves = holder("Saves", 0, 194, 290, 306)
	saves.Visible = false
	kitWindow(saves, 0, 0, 290, 306, "Saves", icons.chipCase or cfg.vaultIcon, thin[icons.chipCase or cfg.vaultIcon], { noClose = true, titleSize = 30 })
	for n = 1, 3 do
		local y = 76 + (n - 1) * 62
		glow(saves, "GlowSlot" .. n, 14, y, 262, 54, 13, 11)
		local b = button(saves, "Slot" .. n, 14, y, 262, 54, 13, { hex("7A4BB8"), hex("55309A"), hex("24103F") }, 3, { action = "slot", offer = n, lip = 5, plain = true })
		fitText(b, "SlotName", "SAVE " .. n, 12, 14, 170, 15, b.ZIndex + 2, GOLD_TEXT, "left")
		fitText(b, "Line", "EMPTY", 12, 34, 180, 21, b.ZIndex + 2, WHITE, "left")
		fitText(b, "Meta1", "", 220, 15, 76, 13, b.ZIndex + 2)
		fitText(b, "Meta2", "", 220, 33, 76, 13, b.ZIndex + 2)
	end
	local del = button(saves, "DeleteSave", 55, 264, 180, 30, 10, M.COLOR.btnRed, 3, { action = "delete", lip = 4, plain = true })
	fitText(del, "Label", "DELETE SAVE", 90, 13, 160, 17, del.ZIndex + 2)
	del.Visible = false
	-- ===== MAPS (right): the open maps, then the ones to come, locked
	local maps = holder("Maps", 886, 0, 290, 500)
	kitWindow(maps, 0, 0, 290, 500, "Maps", icons.cash2 or cfg.vaultIcon, thin[icons.cash2 or cfg.vaultIcon], { noClose = true, titleSize = 30 })
	local order = {}
	for _, m in ipairs(C.Maps) do if m.Open then table.insert(order, m) end end
	for _, m in ipairs(C.Maps) do if not m.Open then table.insert(order, m) end end
	for i, m in ipairs(order) do
		if i > 3 then break end
		local y, h = 80 + (i - 1) * 134, if i == 1 then 120 else 112
		local x, w = 16, 258
		if m.Open then
			glow(maps, "GlowMap" .. m.Id, x, y, w, h, 14)
		end
		shadow(maps, "Map" .. m.Id, x, y, w, h, 14, 2)
		local pal = if m.Open then { hex("8E4FE0"), hex("5A22A8"), hex("2A0F48") } else { hex("3A2257"), hex("1D0D33"), hex("0E0618") }
		local b = button(maps, "Map" .. m.Id, x, y, w, h, 14, pal, 3, { action = "map", offer = m.Id, lip = 6, plain = true })
		if m.Open and m.Image then
			local photo = new("ImageLabel", { Name = "Photo", BackgroundTransparency = 1, Image = m.Image, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1, 1), ZIndex = b.ZIndex }, b.Face)
			round(photo, 13)
			local fade = new("Frame", { Name = "Fade", BackgroundColor3 = hex("140428"), AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 58), ZIndex = b.ZIndex }, b.Face)
			round(fade, 13)
			new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0.1) }, fade)
		end
		local no = rect(b, "MapNo", 10, 9, 66, 24, 8, b.ZIndex + 3, PLATE); ink(no, 3)
		fitText(no, "Text", "MAP " .. i, 33, 12, 58, 14, b.ZIndex + 4, GOLD_TEXT)
		if m.Open then
			fitText(b, "Caption", m.Name, 12, h - 44, w - 24, 30, b.ZIndex + 3, WHITE, "left")
			fitText(b, "Desc", string.upper(m.Desc or ""), 13, h - 20, w - 26, 14, b.ZIndex + 3, hex("F0E2FF"), "left")
			local t = rect(b, "Tag", w - 112, 9, 100, 24, 8, b.ZIndex + 4, M.COLOR.btnGold[2]); ink(t, 3)
			fitText(t, "Text", "RUNNING", 50, 12, 90, 14, b.ZIndex + 5)
			t.Visible = false
		else
			art(b, "Lock", icons.lock, w / 2, 44, 44, b.ZIndex + 3)
			fitText(b, "Caption", "COMING SOON", w / 2, 84, w - 30, 20, b.ZIndex + 3, hex("BDA9DF"))
		end
	end
	return gui
end

------------------------------------------------------------------ the game's right block (Agent A, 2026-11-20, record A-2026-11-20-game-rail-shop-button)
-- User 2026-11-20: the game's icons at the right edge; SETTINGS beside UPGRADES in its style; UNLOCK MOUSE under the two
-- and as wide; SHOP over them, as wide, in the tiles' style with a soft pulsing glowing border. Replaces B's UpgradeRail
-- (UPGRADES over MOUSE, built with M.hud on 2026-11-16). TileUPGRADES and TileMOUSE keep their names (StarterPlayerScripts/
-- HUD binds them; the tutorial's spotlight finds TileUPGRADES and its panel sets FitTop on Root). Root attribute
-- KeepCentre: centred on the right edge, 10 px from it, smaller only if it does not fit (M.live). Each tile: Action
-- "open", Offer "WH_LobbyRobux" (SHOP), "FolkUpgrade", "Settings", "Mouse"; HUD's handler does the rest.
-- cfg = { icons = the UiIcons attributes, robuxIcon, shopIcon, thin = { [assetId] = true } }
-- shopIcon (Agent B, 2026-11-20, record B-2026-11-20-shop-icon; user: a basket of money instead of the Robux logo on SHOP):
-- the SHOP tile's picture (UiIcons attribute shop); without it the Robux logo as before
local function keyBadge(parent, name, x, y, str)
	local k = rect(parent, name, x, y, 32, 30, 8, 6, hex("1A1D26")); ink(k, 3)
	text(k, "Text", str, 16, 14, 18, 7)
	return k
end
function M.gameRail(parent, cfg)
	local thin, icons = cfg.thin or {}, cfg.icons or {}
	local W, TILE, GAP = 236, 112, 12
	local gui = new("ScreenGui", { Name = "UpgradeRail", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 10, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, parent)
	gui:SetAttribute("FolkStud", "hud"); gui:SetAttribute("FitHeight", 1080)
	gui:SetAttribute("Source", "Agent A, 2026-11-20 (record A-2026-11-20-game-rail-shop-button): FolkStudUI.gameRail (was B's UPGRADES / MOUSE rail of 2026-11-16); bound by StarterPlayerScripts/HUD")
	-- (B, 2026-11-21, record B-2026-11-21-ingame-hud-swap; user: "metti upgrade shop etc a sinistra e token e gemme a
	-- destra"): the block is at the LEFT edge now, centred, 10 px from it; M.live fits a rail at either edge
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 10, 0.5, 0), Size = UDim2.fromOffset(W, 288) }, gui)
	new("UIScale", { Name = "Fit" }, root)
	root:SetAttribute("KeepCentre", true)
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	-- SHOP (the Robux shop): a glowing gold border breathes softly around it (attribute Pulse, M.live): two gold plates
	-- behind the button, only their rims show (a UIStroke on a see-through frame draws nothing in Border mode)
	-- (A, 2026-11-24, record A-2026-11-24-pass-recommendation-card; user: the SHOP stops pulsing, the pass card is the one
	-- thing that calls) no gold plates behind SHOP any more
	shadow(s, "TileSHOP", 0, 0, W, 76, 16, 2)
	local shop = button(s, "TileSHOP", 0, 0, W, 76, 16, M.COLOR.green, 3, { action = "open", offer = "WH_LobbyRobux", lip = 6, studs = 0.72 })
	local shopIcon = cfg.shopIcon or icons.shop or cfg.robuxIcon -- (B, 2026-11-20) the shop basket
	sticker(shop, "Icon", shopIcon, 64, 35, 52, shop.ZIndex + 1, nil, thin[shopIcon])
	text(shop, "Label", "SHOP", 140, 35, 34, shop.ZIndex + 2)
	keyBadge(shop, "Key", -8, -14, "G")   -- (A, 2026-11-21) G opens the shop; HUD keeps the badge in step with the input
	-- UPGRADES (with its "!" while an upgrade is affordable) and SETTINGS, side by side
	local y2 = 96
	shadow(s, "TileUPGRADES", 0, y2, TILE, 110, 16, 2)
	local up = button(s, "TileUPGRADES", 0, y2, TILE, 110, 16, M.COLOR.hudShop, 3, { action = "open", offer = "FolkUpgrade", lip = 6, studs = 0.72 })
	sticker(up, "Icon", icons.upgrade, TILE / 2, 40, 78, up.ZIndex + 1, nil, icons.upgrade and thin[icons.upgrade])
	text(up, "Label", "UPGRADES", TILE / 2, 85, 21, up.ZIndex + 2)
	local tag = rect(up, "Tag", 86, -14, 34, 30, nil, 6, hex("FF1F2A")); ink(tag, 3); tag:SetAttribute("Wiggle", 0)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, tag)
	text(tag, "Text", "!", 17, 14, 20, 7)
	tag.Visible = false
	keyBadge(up, "Key", -8, -14, "Q")   -- (B, 2026-11-21) Q opens the upgrades (was B); HUD keeps the badge in step with Device.Binds
	shadow(s, "TileSETTINGS", TILE + GAP, y2, TILE, 110, 16, 2)
	local set = button(s, "TileSETTINGS", TILE + GAP, y2, TILE, 110, 16, M.COLOR.hudPurple, 3, { action = "open", offer = "Settings", lip = 6, studs = 0.72 })
	sticker(set, "Icon", icons.gear, TILE / 2, 40, 72, set.ZIndex + 1, nil, icons.gear and thin[icons.gear])
	text(set, "Label", "SETTINGS", TILE / 2, 85, 18, set.ZIndex + 2)   -- the lobby's SETTINGS tile's size
	keyBadge(set, "Key", -8, -14, "P")   -- (A, 2026-11-21) P opens the settings
	-- UNLOCK MOUSE, as wide as the two (keyboard and mouse only: HUD hides it on touch and gamepad)
	local y3 = y2 + 110 + 14
	shadow(s, "TileMOUSE", 0, y3, W, 62, 16, 2)
	local mouse = button(s, "TileMOUSE", 0, y3, W, 62, 16, M.COLOR.hudBlue, 3, { action = "open", offer = "Mouse", lip = 6, studs = 0.72 })
	sticker(mouse, "Icon", icons.hand, 34, 28, 44, mouse.ZIndex + 1, nil, icons.hand and thin[icons.hand])
	text(mouse, "Label", "UNLOCK MOUSE", 62, 28, 20, mouse.ZIndex + 2, WHITE, "left")
	keyBadge(mouse, "Key", -8, -14, "V")
	root.Size = UDim2.fromOffset(W, y3 + 62 + 6)
	return gui
end

-- (2026-11-22, Agent A, UI quality pass; user-approved mockup) the kit window (dark body, gold header strip, X inside),
-- tabs in a row under the header (OFFERS / PASSES / PACKS / BOOSTS: Jump to Sec<Section>, the one in view gold), the
-- starter pack banner with its contents as icon chips, PASSES as two big cards then a grid of three, one colour per
-- section, packs whose picture grows with the pack (new icons when they exist: chipStack, chipCase, gemPouch, gemSack,
-- gemChest, gemVault), short ALL CAPS lines, no footer. Names and attributes the clients read are unchanged (ProductKey,
-- FeaturedOrder, Ladder, Amount, Buy.Price, Soon.Label, More.Text, Best, Active). Item data stays Agent B's
-- (RobuxShopConfig): the short lines below are presentation only.
local SHOP_W, SHOP_H, SHOP_CW = 1100, 720, 990
-- (B, 2026-12-07, record B-2026-12-07-vip-description) VIP: every perk but the tag (user: "la targhetta non la mettiamo")
-- (B, 2026-12-07, record B-2026-12-07-vip-duffel-texts) + the Gym Duffel
local PASS_SHORT = { VIP = "20% OFF GEAR + FREE SKILL BRANCH + LUCKY DIE + GYM DUFFEL", DoubleMoney = "DOUBLE TOKENS ON DEPOSITS", DoubleTokens = "DOUBLE TOKENS FOREVER",
	AutoSell = "SELLS + BURNS YOUR FULL BAG", InstantBurn = "BURNS YOUR CASH AT ONCE", AutoGrab = "PULLS CASH TO YOU", BigBag = "2X BAG SIZE",
	FastLegs = "+30% WALK SPEED", DoubleGems = "2X THE GEMS YOU EARN", -- (A, 2026-11-24) AUTO BURN, FAST LEGS, 2x GEMS
	ClassSlot = "KEEP 2 CLASSES AND SWITCH" } -- (B, 2026-12-16, record B-2026-12-15-classes) the +1 CLASS SLOT card
local PASS_ICON = { VIP = "crown", AutoGrab = "magnet", AutoSell = "fire", FastLegs = "shoe", DoubleGems = "gem" }
M.PASS_SHORT, M.PASS_ICON = PASS_SHORT, PASS_ICON -- (A, 2026-11-24) the pass card reads them too
local RUNG_ICON = { Tokens = { "token", "chipStack", "chipCase" }, Gems = { "gemPouch", "gemSack", "gemChest", "gemVault" } }
local TAB_OF = { Featured = { "OFFERS", "gift", "star" }, Passes = { "PASSES", "ticket", "upgrade" }, Tokens = { "PACKS", "token" }, Boosts = { "BOOSTS", "clock" } }
local function shopIcon(cfg, name)
	if name == "star" then return M.ART.star end
	return cfg.icons and cfg.icons[name]
end
local function shopAmount(n)
	n = math.floor(n + 0.5)
	if n >= 1_000_000 then return string.format("%.2fM", n / 1e6) elseif n >= 10_000 then return string.format("%dK", math.floor(n / 1000 + 0.5)) end
	return priceText(n)
end
-- the price's place: the grey Soon plate (OWNED / HEIST ONLY / COMING SOON) and over it the hidden lime Buy button: the
-- price centred with the Robux glyph at its left (a child of the price, so it follows the number's width)
local function shopBuy(f, x, y, w, h, key, cfg, z, size)
	local soon = rect(f, "Soon", x, y, w, h, 11, z, M.COLOR.btnGrey[3]); ink(soon, 4)
	local sf = rect(soon, "Face", 0, 0, w, h - 5, 10, z); grad(sf, M.COLOR.btnGrey[1], M.COLOR.btnGrey[2])
	text(soon, "Label", "COMING SOON", w / 2, (h - 5) / 2, math.min(size, 22), z + 2)
	local b = button(f, "Buy", x, y, w, h, 11, M.COLOR.btnLime, z + 2, { action = "buy", offer = key, lip = 5, plain = true })
	local ic = math.floor(h * 0.52)
	local p = text(b, "Price", "0", w / 2 + ic / 2 + 3, (h - 5) / 2, size, b.ZIndex + 2)
	local g = new("ImageLabel", { Name = "Robux", BackgroundTransparency = 1, Image = cfg.robuxIcon or "", ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0, -6, 0.5, 0), Size = UDim2.fromOffset(ic, ic), ZIndex = b.ZIndex + 2 }, p)
	g:SetAttribute("Glyph", true)
	b.Visible = false
	return b
end
local function shopCard(c, name, x, y, w, h, pal, seq)
	shadow(c, name, x, y, w, h, 16, 1)
	local f = rect(c, name, x, y, w, h, 16, 2, pal[3]); ink(f, 4)
	local face = rect(f, "Face", 0, 0, w, h - 6, 15, 2); grad(face, seq or ColorSequence.new(pal[1], pal[2]))
	local gloss = rect(f, "Gloss", 10, 7, w - 20, 13, 7, 3, WHITE); gloss.BackgroundTransparency = 0.8
	return f
end
local function shopTag(f, name, str, x, y, col, z, dark)
	local w = 22 + math.ceil(#str * 10.5)
	local t = rect(f, name, x, y, w, 30, 8, z or 8, col); ink(t, 3); t:SetAttribute("Wiggle", 0)
	local l = text(t, "Text", str, w / 2, 14, 17, (z or 8) + 1, if dark then M.INK_DARK else WHITE)
	if dark then l.UIStroke.Enabled = false end
	return t
end
local function shopHeading(c, key, str, y)
	text(c, "Head" .. key, str, 4, y + 18, 28, 3, hex("FFD84A"), "left")
	return y + 46
end
local function shortLine(line, cfg)
	local s = string.upper(line):gsub(" FOR 1 HOUR", " 1H"):gsub("STARTER NAME TAG", "NAME TAG")
	local icons = cfg.icons or {}
	-- (B, 2026-12-08, record B-2026-12-08-starter-pack-auto-grab) AUTO GRAB: the pass's magnet
	local ic = if s:find("GEM") then icons.gem elseif s:find("TOKEN") then icons.clock elseif s:find("TAG") then icons.nameTag elseif s:find("GRAB") then icons.magnet else nil
	return s, ic
end
local function shopOffer(c, it, order, y, cfg, thin)
	local w = SHOP_CW
	local f = shopCard(c, "Offer" .. it.Key, 0, y, w, 214, M.COLOR.btnGold, ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE36B")), ColorSequenceKeypoint.new(0.7, hex("FF9A1A")), ColorSequenceKeypoint.new(1, hex("FF6A3A")) }))
	f:SetAttribute("ProductKey", it.Key); f:SetAttribute("FeaturedOrder", order)
	local icon = shopIcon(cfg, if it.Key == "VIP" and cfg.icons and cfg.icons.crown then "crown" else it.Icon)
	sticker(f, "Hero", icon, 124, 106, 176, 4, true, icon and thin[icon])
	text(f, "Name", string.upper(it.Name), 244, 56, 50, 5, WHITE, "left")
	local cx, cy, limit = 246, 104, w - 270
	local chips = {}
	for i, line in ipairs(it.Lines or {}) do
		local str, ic = shortLine(line, cfg)
		local probe, cw = chip(f, "Line" .. i, cx, cy, ic, str, 5, 17)
		if cx + cw > limit and cx > 246 then
			probe:Destroy()
			cx, cy = 246, cy + 44
			probe = chip(f, "Line" .. i, cx, cy, ic, str, 5, 17)
		end
		table.insert(chips, probe)
		cx += cw + 10
	end
	if cy > 148 then -- (B, 2026-12-07) a third row of chips hung below the 214 card (VIP): rows start higher and closer
		for _, c in chips do c.Position = UDim2.fromOffset(c.Position.X.Offset, 92 + (c.Position.Y.Offset - 104) / 44 * 40) end
	end
	if it.Pill then
		local t = shopTag(f, "Pill", (it.Pill:gsub(" OFFER", "")), 14, 16, M.COLOR.btnRed[2], 7)
		t.Rotation = -6
	end
	if it.Includes then -- (A, 2026-11-24) HIGH ROLLER: "SAVE N%" from the live prices (RobuxShopClient), never typed
		local t = shopTag(f, "Save", "SAVE 00%", 14, 16, M.COLOR.btnRed[2], 7)
		t.Rotation = -6; t.Visible = false
	end
	shopBuy(f, w - 232, 74, 208, 72, it.Key, cfg, 6, 32)
	f.Visible = order == 1
	c[f.Name .. "Shadow"].Visible = order == 1
end
local VIP_SEQ = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFD84A")), ColorSequenceKeypoint.new(0.5, hex("FF6AD5")), ColorSequenceKeypoint.new(1, hex("7A4DFF")) })
local function shopPass(c, it, x, y, w, cfg, thin, hero)
	local pal = if hero then (if it.Key == "VIP" then M.COLOR.btnPurple else M.COLOR.btnLime) else M.COLOR.btnPurple
	local h = if hero then 180 else 150
	local f = shopCard(c, "Card" .. it.Key, x, y, w, h, pal, if hero and it.Key == "VIP" then VIP_SEQ elseif hero then ColorSequence.new(hex("6FE35A"), hex("239A2A")) else ColorSequence.new(hex("8E4FE0"), hex("5A22A8")))
	f:SetAttribute("ProductKey", it.Key)
	local icon = shopIcon(cfg, PASS_ICON[it.Key] and cfg.icons and cfg.icons[PASS_ICON[it.Key]] and PASS_ICON[it.Key] or it.Icon)
	local short = PASS_SHORT[it.Key] or string.upper(it.Text or "")
	if hero then
		sticker(f, "Icon", icon, 84, 88, 128, 4, true, icon and thin[icon])
		text(f, "Name", string.upper(it.Name), 166, 46, 44, 5, WHITE, "left")
		fitText(f, "Text", short, 168, 88, w - 186, 18, 5, WHITE, "left")
		if #short > 28 and f:FindFirstChild("Text") then -- (B, 2026-12-07) a long perk line (VIP) on two lines, broken at the " + " nearest its middle
			local cut, at = nil, 1
			while true do
				local s = string.find(short, " + ", at, true)
				if not s then break end
				if not cut or math.abs(s - #short / 2) < math.abs(cut - #short / 2) then cut = s end
				at = s + 1
			end
			if cut then f.Text.Text = string.sub(short, 1, cut - 1) .. "\n" .. string.sub(short, cut + 3) end
			f.Text.Size = UDim2.fromOffset(w - 186, 36)
			f.Text.Position = UDim2.fromOffset(168, 87)
		end
		shopBuy(f, 166, 110, 178, 54, it.Key, cfg, 6, 28)
	else
		sticker(f, "Icon", icon, 62, 70, 96, 4, true, icon and thin[icon])
		text(f, "Name", string.upper(it.Name), 120, 36, 26, 5, WHITE, "left")
		fitText(f, "Text", short, 122, 62, w - 136, 15, 5, WHITE, "left")
		shopBuy(f, 120, 84, 152, 50, it.Key, cfg, 6, 24)
	end
	if it.Tag then shopTag(f, "Tag", it.Tag, w - 86, -12, M.COLOR.btnGold[2], 8, true) end
end
local RUNG_SPOTS = { { { 0, 0 } }, { { 16, -6 }, { -16, 6 } }, { { 0, -12 }, { -24, 8 }, { 24, 8 } }, { { -15, -13 }, { 15, -13 }, { -28, 9 }, { 28, 9 } } }
local RUNG_SIZE = { 72, 76, 80, 84 }
local function shopRung(c, it, i, x, y, w, sec, cfg, thin)
	local pal = if sec.Key == "Gems" then M.COLOR.btnBlue else M.COLOR.btnOrange
	local f = shopCard(c, "Card" .. it.Key, x, y, w, 272, pal, if sec.Key == "Gems" then ColorSequence.new(hex("5CCAFF"), hex("1D72D8")) else ColorSequence.new(hex("FFC44A"), hex("E87D10")))
	local minutes = it.Grant and it.Grant.Minutes or nil
	local amount = it.Grant and (it.Grant.Tokens or it.Grant.Gems or minutes) or 0
	f:SetAttribute("ProductKey", it.Key); f:SetAttribute("Ladder", sec.Key); f:SetAttribute("Amount", amount)
	if minutes then f:SetAttribute("Minutes", minutes) end
	local tiers = RUNG_ICON[sec.Key]
	local tierIcon = tiers and tiers[i] and cfg.icons and cfg.icons[tiers[i]]
	if tierIcon then
		sticker(f, "Icon1", tierIcon, w / 2, 78, 92 + 10 * i, 4, nil, thin[tierIcon])
	else
		local icon = shopIcon(cfg, it.Icon)
		local k = math.clamp(i, 1, 4)
		for n, p in ipairs(RUNG_SPOTS[k]) do
			sticker(f, "Icon" .. n, icon, w / 2 + p[1], 78 + p[2], RUNG_SIZE[k], 3 + n, nil, icon and thin[icon])
		end
	end
	text(f, "Name", string.upper(it.Name), w / 2, 152, 20, 6)
	text(f, "Amount", if minutes then tostring(minutes) .. " MIN" else shopAmount(amount), w / 2, 184, 38, 6)
	local more = shopTag(f, "More", "+0%", w - 74, 12, M.COLOR.btnRed[2], 9)
	more.Visible = false
	shopBuy(f, 16, 212, w - 32, 48, it.Key, cfg, 6, 24)
	local best = shopTag(f, "Best", "BEST VALUE", 12, 12, M.COLOR.btnGold[2], 10, true)
	best.Visible = false
end
local function shopBoost(c, it, i, x, y, w, sec, cfg, thin)
	local f = shopCard(c, "Card" .. it.Key, x, y, w, 232, M.COLOR.btnPurple, ColorSequence.new(hex("8E4FE0"), hex("5A22A8")))
	f:SetAttribute("ProductKey", it.Key)
	local icon = shopIcon(cfg, it.Icon)
	sticker(f, "Icon", icon, w / 2, 84, 70 + 14 * i, 4, true, icon and thin[icon])
	text(f, "Name", string.upper(it.Name), w / 2, 22, 18, 6, hex("FFD84A"))
	text(f, "Minutes", tostring(it.Grant and it.Grant.Minutes or "") .. " MIN", w / 2, 150, 38, 6)
	text(f, "Active", "ACTIVE 0:00", w / 2, 122, 17, 7, hex("A6F25A")).Visible = false
	shopBuy(f, 16, 172, w - 32, 48, it.Key, cfg, 6, 24)
end
-- (2026-11-22, round 3; approved phone mockup) the phone version of the list: one column, words of 22+ design px (about
-- 14 px on a phone), price buttons 84 tall (about 55 px). Same names and attributes as the PC cards, so the clients fill
-- both; M.live shows one or the other (Scroll.Content / Scroll.ContentCompact, attributes CanvasPC / CanvasCompact).
local OFFER_SEQ = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE36B")), ColorSequenceKeypoint.new(0.7, hex("FF9A1A")), ColorSequenceKeypoint.new(1, hex("FF6A3A")) })
local function shopCompact(scroll, sections, items, byKey, shop, cfg, thin)
	local cc = new("Frame", { Name = "ContentCompact", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 12), Size = UDim2.fromOffset(SHOP_CW, 10), ZIndex = 2, Visible = false }, scroll)
	local W, y = SHOP_CW, 0
	for _, sec in ipairs(sections) do
		local list = {}
		if sec.Layout == "Offer" then
			for _, key in ipairs(shop.Featured or {}) do if byKey[key] then table.insert(list, byKey[key]) end end
		else
			for _, it in ipairs(items) do if it.Section == sec.Key and not it.OffSale then table.insert(list, it) end end -- (A, 2026-11-24) not retired passes
		end
		if #list > 0 then
			rect(cc, "Sec" .. sec.Key, 0, y, W, 2, nil, 1).BackgroundTransparency = 1
			if sec.Layout == "Offer" then
				for i, it in ipairs(list) do
					local f = shopCard(cc, "Offer" .. it.Key, 0, y, W, 224, M.COLOR.btnGold, OFFER_SEQ)
					f:SetAttribute("ProductKey", it.Key); f:SetAttribute("FeaturedOrder", i)
					local icon = shopIcon(cfg, if it.Key == "VIP" and cfg.icons and cfg.icons.crown then "crown" else it.Icon)
					sticker(f, "Hero", icon, 104, 112, 170, 4, true, icon and thin[icon])
					text(f, "Name", string.upper(it.Name), 206, 52, 50, 5, WHITE, "left")
					local cx, cy, limit = 208, 104, W - 270
					local chips = {}
					for k, line in ipairs(it.Lines or {}) do
						local str, ic = shortLine(line, cfg)
						local probe, cw = chip(f, "Line" .. k, cx, cy, ic, str, 5, 22)
						if cx + cw > limit and cx > 208 then
							probe:Destroy()
							cx, cy = 208, cy + 52
							probe = chip(f, "Line" .. k, cx, cy, ic, str, 5, 22)
						end
						table.insert(chips, probe)
						cx += cw + 10
					end
					if cy > 156 then -- (B, 2026-12-07) a third row of chips hung below the 224 card (VIP): rows start higher and closer
						for _, c in chips do c.Position = UDim2.fromOffset(c.Position.X.Offset, 90 + (c.Position.Y.Offset - 104) / 52 * 44) end
					end
					if it.Pill then shopTag(f, "Pill", (it.Pill:gsub(" OFFER", "")), 14, 14, M.COLOR.btnRed[2], 7).Rotation = -6 end
					if it.Includes then local t = shopTag(f, "Save", "SAVE 00%", 14, 14, M.COLOR.btnRed[2], 7); t.Rotation = -6; t.Visible = false end -- (A, 2026-11-24)
					shopBuy(f, W - 252, 66, 228, 86, it.Key, cfg, 6, 38)
					f.Visible = i == 1
					cc[f.Name .. "Shadow"].Visible = i == 1
				end
				y += 224 + 22
			else
				local head = if sec.Layout == "Grid" then "PASSES" elseif sec.Layout == "Ladder" then string.upper(sec.Key) else "BOOSTS"
				text(cc, "Head" .. sec.Key, head, 4, y + 22, 36, 3, hex("FFD84A"), "left")
				y += 54
				for i, it in ipairs(list) do
					local pal, seq
					if sec.Layout == "Grid" then
						pal = if it.Key == "DoubleMoney" then M.COLOR.btnLime else M.COLOR.btnPurple
						seq = if it.Key == "VIP" then VIP_SEQ elseif it.Key == "DoubleMoney" then ColorSequence.new(hex("6FE35A"), hex("239A2A")) else ColorSequence.new(hex("8E4FE0"), hex("5A22A8"))
					elseif sec.Layout == "Ladder" then
						pal = if sec.Key == "Gems" then M.COLOR.btnBlue else M.COLOR.btnOrange
						seq = if sec.Key == "Gems" then ColorSequence.new(hex("5CCAFF"), hex("1D72D8")) else ColorSequence.new(hex("FFC44A"), hex("E87D10"))
					else
						pal, seq = M.COLOR.btnPurple, ColorSequence.new(hex("8E4FE0"), hex("5A22A8"))
					end
					local f = shopCard(cc, "Card" .. it.Key, 0, y, W, 150, pal, seq)
					f:SetAttribute("ProductKey", it.Key)
					local icon
					if sec.Layout == "Grid" then
						icon = shopIcon(cfg, PASS_ICON[it.Key] and cfg.icons and cfg.icons[PASS_ICON[it.Key]] and PASS_ICON[it.Key] or it.Icon)
						text(f, "Name", string.upper(it.Name), 160, 50, 42, 5, WHITE, "left")
						fitText(f, "Text", PASS_SHORT[it.Key] or string.upper(it.Text or ""), 162, 102, W - 440, 25, 5, WHITE, "left")
						if it.Tag then shopTag(f, "Tag", it.Tag, W - 350, 14, M.COLOR.btnGold[2], 8, true) end
					elseif sec.Layout == "Ladder" then
						local minutes = it.Grant and it.Grant.Minutes or nil
						local amount = it.Grant and (it.Grant.Tokens or it.Grant.Gems or minutes) or 0
						f:SetAttribute("Ladder", sec.Key); f:SetAttribute("Amount", amount)
						if minutes then f:SetAttribute("Minutes", minutes) end
						local tiers = RUNG_ICON[sec.Key]
						icon = (tiers and tiers[i] and cfg.icons and cfg.icons[tiers[i]]) or shopIcon(cfg, it.Icon)
						text(f, "Name", string.upper(it.Name), 160, 46, 32, 5, WHITE, "left")
						text(f, "Amount", if minutes then tostring(minutes) .. " MIN" else shopAmount(amount), 160, 104, 44, 6, WHITE, "left")
						shopTag(f, "More", "+0%", 440, 90, M.COLOR.btnRed[2], 9).Visible = false
						shopTag(f, "Best", "BEST VALUE", 440, 28, M.COLOR.btnGold[2], 10, true).Visible = false
					else
						icon = shopIcon(cfg, it.Icon)
						text(f, "Name", string.upper(it.Name), 160, 46, 32, 6, hex("FFD84A"), "left")
						text(f, "Minutes", tostring(it.Grant and it.Grant.Minutes or "") .. " MIN", 160, 102, 44, 6, WHITE, "left")
						text(f, "Active", "ACTIVE 0:00", 440, 102, 24, 7, hex("A6F25A"), "left").Visible = false
					end
					sticker(f, "Icon", icon, 80, 72, 118, 4, true, icon and thin[icon])
					shopBuy(f, W - 252, 33, 228, 84, it.Key, cfg, 6, 36)
					y += 150 + 16
				end
				y += 14
			end
		end
	end
	cc.Size = UDim2.fromOffset(W, y)
	return y
end
-- (B, 2026-12-17, record B-2026-12-15-classes; user: "Sì, sistemali") Roblox's automatic translation makes words longer
-- (COMBUSTIONE AUTOMATICA, IN ARRIVO A PRESTO, RISPARMIO DEL 47%, POTENZIAMENTI): a label that hugs its text then ran out
-- of its card, button, tag, chip or tab. M.fitShopText puts each word label in a fixed box, its room, one line high
-- (FIT_LINE x its size), with TextScaled and a UITextSizeConstraint "FitText" (MaxTextSize = its size, MinTextSize 8):
-- English keeps its size and place, a longer translation shrinks to the box. Its "Drop" copy gets the same box. The
-- room: a word on the left of a card runs to the card's edge or to the button / tag on its line; a centred word to the
-- card's nearer side; a button's, tag's or chip's word to its edges; a tab's word to the tab's edge. Measured in Play
-- (it-it): TextScaled without wrapping does not shrink a line at all, and with wrapping it takes the bigger of one or
-- two lines, so the box is one line high (two lines only fit at about half the size: one line wins unless the word is
-- far too long). The corner tags with room beside them (an offer's SAVE n% and pill, a pack's BEST VALUE) instead grow
-- with their word, at its size (the tag and its word AutomaticSize X, the word padded 11 a side; never under the English
-- tag): RISPARMIO DEL 47% shrank to 11 design px in its English-wide tag, about 6 px on a phone (review 2026-12-17).
-- Measured in Play: every translation of those three fits the room at full size. Not touched: prices and numbers-only
-- words, the headings and the title (a whole row each), the TOKEN LEVELS card's own name and line (RobuxShopClient
-- paints them; without the shop argument the config is read, so it is never touched), labels already scaled (fitText).
-- Called at the end of M.robuxShop; run once on the prebuilt window too. Safe to run again (FitMax, FitW, FitTop keep
-- what it started from).
local SHOP_TAB_W = 200 -- every shop tab one width (was the English word's): POTENZIAMENTI and PACCHETTI fit
local FIT_STOP = { Buy = true, Soon = true, Tag = true, Pill = true, Save = true, Best = true, More = true, Active = true } -- (Active: the boost's timer beside its minutes on a phone)
local FIT_GROW = { Save = true, Pill = true, Best = true } -- corner tags that grow with their word
local FIT_LINE = 1.15 -- the box's height per px of text size: one line (FredokaOne's line is about 1.0)
local function fitStopLabel(o) return FIT_STOP[o.Name] == true end
-- the room right of x on the band y0..y1 of a card: to its edge (less 14) or to the first thing in the way (less 10)
local function fitRoom(card, self, x, y0, y1, stop)
	local right = card.Size.X.Offset - 14
	for _, o in ipairs(card:GetChildren()) do
		if o ~= self and o:IsA("GuiObject") and stop(o) then
			local ox = o.Position.X.Offset - o.AnchorPoint.X * o.Size.X.Offset
			local oy = o.Position.Y.Offset - o.AnchorPoint.Y * o.Size.Y.Offset
			if ox > x and oy < y1 and oy + o.Size.Y.Offset > y0 then right = math.min(right, ox - 10) end
		end
	end
	return right - x
end
local function fitBox(l, w)
	w = math.floor(w)
	if w < 20 then return false end
	local max = l:GetAttribute("FitMax") or l.TextSize
	local drop = l.Parent and l.Parent:FindFirstChild(l.Name .. "Drop")
	for _, o in { l, drop } do
		if o and o:IsA("TextLabel") then
			o:SetAttribute("FitMax", max)
			o.AutomaticSize = Enum.AutomaticSize.None
			o.Size = UDim2.fromOffset(w, math.ceil(max * FIT_LINE))
			-- text() places a word by its anchor and leaves the alignment centred: in a box, the anchor's side
			o.TextXAlignment = if o.AnchorPoint.X == 0 then Enum.TextXAlignment.Left elseif o.AnchorPoint.X == 1 then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center
			o.TextScaled = true
			o.TextWrapped = true
			local c = o:FindFirstChild("FitText") or new("UITextSizeConstraint", { Name = "FitText" }, o)
			c.MaxTextSize = max; c.MinTextSize = 8
		end
	end
	return true
end
-- a corner tag f that grows with its word l: the word hugs its text at its size, padded 11 a side, never under the
-- English tag's width; the tag hugs the word. Only where the room beside it holds the English tag and 40 px more.
local function fitTag(f, l)
	local w = f:GetAttribute("FitW") or f.Size.X.Offset
	f:SetAttribute("FitW", w)
	local max = l:GetAttribute("FitMax") or l.TextSize
	l:SetAttribute("FitMax", max)
	local c = l:FindFirstChild("FitText")
	if c then c:Destroy() end
	l.TextScaled = false
	l.TextWrapped = false
	l.TextSize = max
	l.AnchorPoint = Vector2.new(0, l.AnchorPoint.Y)
	l.Position = UDim2.fromOffset(0, l.Position.Y.Offset)
	l.Size = UDim2.fromOffset(w, math.ceil(max * 1.3))
	l.AutomaticSize = Enum.AutomaticSize.X
	l.TextXAlignment = Enum.TextXAlignment.Center
	local p = l:FindFirstChild("FitPad") or new("UIPadding", { Name = "FitPad" }, l)
	p.PaddingLeft = UDim.new(0, 11); p.PaddingRight = UDim.new(0, 11)
	f.AutomaticSize = Enum.AutomaticSize.X
	f.Size = UDim2.fromOffset(w, f.Size.Y.Offset)
	return true
end
local function fitStopTag(o) return FIT_STOP[o.Name] == true or o.Name == "Name" end
local function fitWord(l)
	return l:IsA("TextLabel") and (not l.TextScaled or l:GetAttribute("FitMax") ~= nil) and not l.Name:match("Drop$") and l.Name ~= "Price" and l.Text:match("%a") ~= nil
end
function M.fitShopText(gui, shop)
	local root = gui:FindFirstChild("Root")
	local stage = root and root:FindFirstChild("Stage")
	local scroll = stage and stage:FindFirstChild("Scroll")
	if not scroll then return 0 end
	if not shop then -- (review 2026-12-17) the config, as M.robuxShop reads it: the TOKEN LEVELS card must be known
		local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
		local mod = shared and shared:FindFirstChild("RobuxShopConfig")
		shop = if mod then require(mod) else nil
	end
	local byKey = {}
	for _, it in ipairs(shop and shop.Items or {}) do byKey[it.Key] = it end
	local n = 0
	for _, list in { scroll:FindFirstChild("Content"), scroll:FindFirstChild("ContentCompact") } do
		for _, card in ipairs(list and list:GetChildren() or {}) do
			local key = card:GetAttribute("ProductKey")
			if card:IsA("GuiObject") and typeof(key) == "string" then
				local painted = byKey[key] ~= nil and byKey[key].Levels ~= nil -- TOKEN LEVELS: its name and line are RobuxShopClient's
				for _, l in ipairs(card:GetChildren()) do
					if not painted and fitWord(l) then
						local x, cw = l.Position.X.Offset, card.Size.X.Offset
						local h = math.ceil((l:GetAttribute("FitMax") or l.TextSize) * 1.3) -- the built line's band, the same on a second run
						local y0 = l.Position.Y.Offset - l.AnchorPoint.Y * h
						local ok = false
						if l.AnchorPoint.X == 0 then
							ok = fitBox(l, fitRoom(card, l, x, y0, y0 + h, fitStopLabel))
						elseif l.AnchorPoint.X == 0.5 then
							ok = fitBox(l, 2 * math.min(x - 12, cw - 12 - x))
						end
						if ok then n += 1 end
					end
				end
				-- its description line (fitText: scaled, wrapping) may take a second line: its box runs from its top down to what
				-- is under it (the BUY button) or the card's foot, the words at the top. Measured in Play: VENDE E BRUCIA L'INTERO
				-- CONTENUTO DELLA TUA BORSA lost its last words in 20 px. English: a one-line description sits 2-5 px higher; the
				-- two that were squeezed on one line (AUTO BURN on PC, VIP on a phone) now take two lines, bigger (review 2026-12-17).
				local d = card:FindFirstChild("Text")
				if not painted and d and d:IsA("TextLabel") and d.TextScaled and d:GetAttribute("FitMax") == nil then
					local top = d:GetAttribute("FitTop") or math.floor(d.Position.Y.Offset - d.AnchorPoint.Y * d.Size.Y.Offset)
					local x0 = d.Position.X.Offset - d.AnchorPoint.X * d.Size.X.Offset
					local x1 = x0 + d.Size.X.Offset
					local bottom = card.Size.Y.Offset - 10
					for _, o in ipairs(card:GetChildren()) do
						if o ~= d and o:IsA("GuiObject") and o.Name ~= "Face" and o.Name ~= "Gloss" then
							local oy = o.Position.Y.Offset - o.AnchorPoint.Y * o.Size.Y.Offset
							local ox = o.Position.X.Offset - o.AnchorPoint.X * o.Size.X.Offset
							if oy > top + 4 and ox < x1 and ox + o.Size.X.Offset > x0 then bottom = math.min(bottom, math.floor(oy) - 4) end
						end
					end
					if bottom - top >= d.Size.Y.Offset + 6 then
						d:SetAttribute("FitTop", top)
						d.AnchorPoint = Vector2.new(d.AnchorPoint.X, 0)
						d.Position = UDim2.fromOffset(d.Position.X.Offset, top)
						d.Size = UDim2.fromOffset(d.Size.X.Offset, bottom - top)
						d.TextYAlignment = Enum.TextYAlignment.Top
						n += 1
					end
				end
				-- the words on its buttons, tags and chips (never the price)
				for _, f in ipairs(card:GetChildren()) do
					if f:IsA("GuiObject") and not f:IsA("TextLabel") then
						local fy = f.Position.Y.Offset - f.AnchorPoint.Y * f.Size.Y.Offset
						-- grows only with 40 px to spare (a PC gem pack's BEST VALUE has 12 before its +N% tag: its word shrinks instead)
						local grow = FIT_GROW[f.Name] and fitRoom(card, f, f.Position.X.Offset - f.AnchorPoint.X * f.Size.X.Offset, fy, fy + f.Size.Y.Offset, fitStopTag) >= (f:GetAttribute("FitW") or f.Size.X.Offset) + 40
						for _, l in ipairs(f:GetChildren()) do
							if fitWord(l) then
								local ok
								if grow and l.Name == "Text" then
									ok = fitTag(f, l)
								elseif l.AnchorPoint.X == 0 then
									ok = fitBox(l, f.Size.X.Offset - l.Position.X.Offset - 8)
								else
									ok = fitBox(l, f.Size.X.Offset - (if f.Name == "Soon" then 14 else 8))
								end
								if ok then n += 1 end
							end
						end
					end
				end
			end
		end
	end
	-- the tabs
	for _, t in ipairs(stage:GetChildren()) do
		local l = t:IsA("GuiButton") and typeof(t:GetAttribute("Jump")) == "string" and t:FindFirstChild("Label")
		if l and fitWord(l) and fitBox(l, if l.AnchorPoint.X == 0 then t.Size.X.Offset - l.Position.X.Offset - 12 else t.Size.X.Offset - 16) then
			n += 1
		end
	end
	return n
end
function M.robuxShop(parent, cfg)
	local thin = cfg.thin or {}
	local shop = cfg.robuxShop
	if not shop then
		local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
		local mod = shared and shared:FindFirstChild("RobuxShopConfig")
		shop = if mod then require(mod) else nil
	end
	shop = shop or {}
	local items, sections = shop.Items or cfg.robuxItems or {}, shop.Sections or {}
	local byKey = {}
	for _, it in ipairs(items) do byKey[it.Key] = it end
	local gui, s = screen(parent, "WH_LobbyRobux", SHOP_W, SHOP_H, nil, "lobby")
	gui.Enabled = false
	gui:SetAttribute("NeedW", SHOP_W + 20); gui:SetAttribute("NeedH", SHOP_H + 20)
	local titleIcon = cfg.shopIcon or (cfg.icons and cfg.icons.shop) or cfg.robuxIcon
	kitWindow(s, 20, 20, SHOP_W - 40, SHOP_H - 40, "Shop", titleIcon, thin[titleIcon])
	new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1), ZIndex = 1 }, s)
	local scroll = new("ScrollingFrame", { Name = "Scroll", BackgroundTransparency = 1, Position = UDim2.fromOffset(40, 160), Size = UDim2.fromOffset(SHOP_W - 80, SHOP_H - 196), ZIndex = 2,
		ScrollBarThickness = 12, ScrollBarImageColor3 = hex("FFD84A"), TopImage = "", BottomImage = "", MidImage = "rbxasset://textures/ui/Scroll/scroll-middle.png", ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(), Selectable = false }, s)
	scroll:SetAttribute("CompactKeep", 360)
	local c = new("Frame", { Name = "Content", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 12), Size = UDim2.fromOffset(SHOP_CW, 10), ZIndex = 2 }, scroll)
	local y, tabs = 0, {}
	for _, sec in ipairs(sections) do
		local list = {}
		if sec.Layout == "Offer" then
			for _, key in ipairs(shop.Featured or {}) do if byKey[key] then table.insert(list, byKey[key]) end end
		else
			for _, it in ipairs(items) do if it.Section == sec.Key and not it.OffSale then table.insert(list, it) end end -- (A, 2026-11-24) not retired passes
		end
		if #list > 0 then
			if TAB_OF[sec.Key] then table.insert(tabs, sec) end
			rect(c, "Sec" .. sec.Key, 0, y, SHOP_CW, 2, nil, 1).BackgroundTransparency = 1
			if sec.Layout == "Offer" then
				for i, it in ipairs(list) do shopOffer(c, it, i, y, cfg, thin) end
				y += 214 + 22
			elseif sec.Layout == "Grid" then
				y = shopHeading(c, sec.Key, "PASSES", y)
				local heroW = (SHOP_CW - 16) / 2
				local gridW = (SHOP_CW - 32) / 3
				for i, it in ipairs(list) do
					if i <= 2 then
						shopPass(c, it, (i - 1) * (heroW + 16), y, heroW, cfg, thin, true)
					else
						local k = i - 3
						shopPass(c, it, (k % 3) * (gridW + 16), y + 196 + math.floor(k / 3) * 166, gridW, cfg, thin, false)
					end
				end
				y += 196 + math.ceil(math.max(0, #list - 2) / 3) * 166 + 14
			elseif sec.Layout == "Ladder" then
				y = shopHeading(c, sec.Key, string.upper(sec.Key), y)
				local n = math.min(#list, 4)
				local w = (SHOP_CW - 16 * (n - 1)) / n
				for i, it in ipairs(list) do
					if i <= n then shopRung(c, it, i, (i - 1) * (w + 16), y, w, sec, cfg, thin) end
				end
				y += 272 + 30
			else
				y = shopHeading(c, sec.Key, "BOOSTS", y)
				local n = math.min(#list, 3)
				local w = (SHOP_CW - 16 * (n - 1)) / n
				for i, it in ipairs(list) do
					if i <= n then shopBoost(c, it, i, (i - 1) * (w + 16), y, w, sec, cfg, thin) end
				end
				y += 232 + 24
			end
		end
	end
	c.Size = UDim2.fromOffset(SHOP_CW, y)
	scroll.CanvasSize = UDim2.fromOffset(0, y + 24)
	scroll:SetAttribute("CanvasPC", y + 24)
	scroll:SetAttribute("CanvasCompact", shopCompact(scroll, sections, items, byKey, shop, cfg, thin) + 24)
	-- the tabs, in a row under the header, in the page's order
	local x = 44
	for _, sec in ipairs(tabs) do
		local t = TAB_OF[sec.Key]
		local icon = (cfg.icons and cfg.icons[t[2]]) or (t[3] and shopIcon(cfg, t[3])) or nil
		local w = math.max(74 + math.ceil(#t[1] * 14), SHOP_TAB_W) -- (B, 2026-12-17) one width: room for the translations
		local b = kitTab(s, "Tab" .. sec.Key, x, 98, w, t[1], icon, icon and thin[icon], false, {})
		b:SetAttribute("Jump", "Sec" .. sec.Key)
		x += w + 12
	end
	M.fitShopText(gui, { Items = items }) -- (B, 2026-12-17) translated words stay in their box (the items it built from)
	return gui
end

------------------------------------------------------------------ tutorial (Agent A, 2026-11-18, records A-2026-11-18-tutorial-missions, A-2026-11-18-tutorial-highlights-trail)
-- M.tutorial(parent, cfg) builds WH_Tutorial, disabled: the mission panel top right (above the UPGRADES rail, the corner
-- nothing else uses) and the TUTORIAL COMPLETE banner. StarterPlayerScripts/TutorialClient binds it (M.live,
-- M.setTutorial); its TutorialGuide module draws the world highlights, the floor trail and the button glow.
-- cfg = { icon, doneIcon, doneTitle, doneSub, thin = { [assetId] = true } }.
-- Root.Stage: Sheet, Icon (sticker), Step (tag with Text), Body, Bar (Fill, Value), Hint, Skip (Label). No title and no
-- mission heading (user 2026-11-18: the sentence says it, and the panel is smaller).
-- Done (own Fit and Pop): Rays, Icon, Title (+Drop), Sub.
local TUT_W, TUT_H, TUT_BAR = 400, 178, 360
function M.tutorial(parent, cfg)
	local thin = cfg.thin or {}
	local gui, s = lobbyCorner(parent, cfg.name or "WH_Tutorial", Vector2.new(1, 0), UDim2.new(1, -22, 0, 74), TUT_W, TUT_H + 18)
	gui.DisplayOrder = 6 -- over the HUD (5), under the windows (40)
	shadow(s, "Sheet", 0, 8, TUT_W, TUT_H, 16, 1)
	local sheet = rect(s, "Sheet", 0, 8, TUT_W, TUT_H, 16, 1); ink(sheet, 4)
	studs(sheet, Vector2.new(50, 46), 0.8, 14, 1)
	sticker(s, "Icon", cfg.icon, 30, 14, 64, 7, nil, thin[cfg.icon])
	local tag = rect(s, "Step", TUT_W - 84, -8, 72, 32, 10, 7); ink(tag, 3); grad(tag, M.COLOR.gold[1], M.COLOR.gold[2]); tag:SetAttribute("Wiggle", 0)
	text(tag, "Text", "1/6", 36, 16, 22, 8)
	-- the mission's sentence: 25 px, shrinking (to 16) only if it needs a third line
	local body = wrapText(s, "Body", "", 76, 30, TUT_W - 96, 60, 25, 5)
	body.TextYAlignment = Enum.TextYAlignment.Center
	body.TextScaled = true
	new("UITextSizeConstraint", { MaxTextSize = 25, MinTextSize = 16 }, body)
	body.UIStroke.Thickness = 2.5
	shadow(s, "Bar", 20, 100, TUT_BAR, 30, 15, 4)
	local bar = rect(s, "Bar", 20, 100, TUT_BAR, 30, 15, 4, WHITE); ink(bar, 4)
	local fill = rect(bar, "Fill", 0, 0, 30, 30, 15, 5); grad(fill, M.COLOR.lime[1], M.COLOR.lime[2])
	text(bar, "Value", "0/0", TUT_BAR / 2, 15, 22, 7)
	fitText(s, "Hint", "", 20, 160, TUT_W - 148, 21, 5, WHITE, "left")
	shadow(s, "Skip", TUT_W - 118, 141, 98, 38, 10, 6)
	local skip = button(s, "Skip", TUT_W - 118, 141, 98, 38, 10, M.COLOR.red, 7, { action = "skip", studs = 0.65 })
	text(skip, "Label", "SKIP", 49, 17, 22, 9)
	-- the end banner: rays behind the icon, a big lime title (like the HUD's VAULT BURNED! banner)
	local done = new("Frame", { Name = "Done", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.36), Size = UDim2.fromOffset(760, 260), Visible = false, ZIndex = 10 }, gui)
	new("UIScale", { Name = "Fit" }, done)
	new("UIScale", { Name = "Pop" }, new("Frame", { Name = "Holder", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, done))
	local h = done.Holder
	rays(h, 380, 92, 300, 10, M.COLOR.gold[1])
	sticker(h, "Icon", cfg.doneIcon, 380, 92, 150, 11, nil, thin[cfg.doneIcon])
	text(h, "Title", cfg.doneTitle or "TUTORIAL COMPLETE!", 380, 190, 62, 12, M.COLOR.lime[1])
	text(h, "Sub", cfg.doneSub or "", 380, 238, 24, 12)
	return gui
end
-- The panel's two arrangements, in design units { x, y, w, h }. Compact (a phone; user 2026-11-19: "on the phones you can
-- make the tutorial quest thinner"): the sentence over a shorter bar with SKIP beside it, the hint under them only while
-- there is one. The same instances move, so a rebuild is not needed and the full arrangement comes back exactly.
local TUT_LAYOUT = {
	-- (2026-11-22, UI quality pass) the instruction, its hint on its own line, then the bar with a small grey SKIP
	-- (B, 2026-12-19, readiness 1) the sentence starts under the step tag (Step: y -8..24, x 316..388, drawn over it: a long
	-- first line ran under it); everything below goes 10 lower, so every gap and the text size stay as they were.
	full = { body = { 76, 24, 304, 48 }, bar = { 20, 114, 270, 30 }, skip = { 300, 111, 84, 36 }, hint = { 76, 86, 304 }, sheet = 162, bare = 162 },
	-- (the sentence keeps 60 units: at a phone's 0.58 scale that is 35 px, two lines at 14-16 px; 52 cut the second line)
	-- (B, 2026-12-19, readiness 1) it starts under the step tag too, with 56 units (two lines at 16 px at 0.58, was 17);
	-- the bar, SKIP, the hint and the sheet go 12 lower (SKIP keeps its clearance under the second line). Measured in Edit:
	-- every step's sentence fits at 0.58-0.7, none under the tag.
	compact = { body = { 76, 24, 304, 56 }, bar = { 20, 86, 262, 28 }, skip = { 292, 82, 92, 36 }, hint = { 20, 128, 360 }, sheet = 162, bare = 126 },
}
local function arrangeTutorial(gui, compact, hasHint)
	local key = (compact and "compact" or "full") .. (hasHint and "+hint" or "") .. "/2" -- (B, 2026-12-19, readiness 1) "/2": StarterGui's copy is saved arranged "full" with the old table
	if gui:GetAttribute("Layout") == key then return end
	gui:SetAttribute("Layout", key)
	local L = compact and TUT_LAYOUT.compact or TUT_LAYOUT.full
	local root, s = gui.Root, gui.Root.Stage
	local sheetH = (hasHint or not compact) and L.sheet or L.bare
	s.Sheet.Size = UDim2.fromOffset(TUT_W, sheetH)
	s.SheetShadow.Size = UDim2.fromOffset(TUT_W, sheetH)
	root.Size = UDim2.fromOffset(TUT_W, sheetH + 18)
	s.Body.Position, s.Body.Size = UDim2.fromOffset(L.body[1], L.body[2]), UDim2.fromOffset(L.body[3], L.body[4])
	local limit = s.Body:FindFirstChildOfClass("UITextSizeConstraint")
	if limit then limit.MinTextSize = 14 end -- screen pixels: 14 stays over the 12 px floor; (B, 2026-12-19, readiness 1) full too: at 16 a 520-719 px high window cut the second line
	s.Bar.Position, s.Bar.Size = UDim2.fromOffset(L.bar[1], L.bar[2]), UDim2.fromOffset(L.bar[3], L.bar[4])
	s.BarShadow.Position, s.BarShadow.Size = UDim2.fromOffset(L.bar[1], L.bar[2] + 6), UDim2.fromOffset(L.bar[3], L.bar[4])
	s.Bar.Value.Position = UDim2.fromOffset(L.bar[3] / 2, L.bar[4] / 2)
	s.Bar.Fill.Size = UDim2.fromOffset(math.clamp(s.Bar.Fill.Size.X.Offset, L.bar[4], L.bar[3]), L.bar[4]) -- (setTutorial sets its width)
	s.Hint.Position = UDim2.fromOffset(L.hint[1], L.hint[2])
	s.Hint.Size = UDim2.fromOffset(L.hint[3], s.Hint.Size.Y.Offset)
	s.Hint.Visible = hasHint or not compact
	s.Skip.Position = UDim2.fromOffset(L.skip[1] + L.skip[3] / 2, L.skip[2] + L.skip[4] / 2)
	s.SkipShadow.Position = UDim2.fromOffset(L.skip[1], L.skip[2] + 6)
end
-- d = { step, steps, text, hint, count, need, countText, icon, thin, compact }; need 0 hides the bar
function M.setTutorial(gui, d)
	local s = gui.Root.Stage
	arrangeTutorial(gui, d.compact == true, (d.hint or "") ~= "")
	s.Step.Text.Text = string.format("%d/%d", d.step or 1, d.steps or 1)
	s.Body.Text = string.upper(d.text or "")
	s.Hint.Text = string.upper(d.hint or "")
	local need = d.need or 0
	s.Bar.Visible = need > 0
	s.BarShadow.Visible = need > 0
	if need > 0 then
		local frac = math.clamp((d.count or 0) / need, 0, 1)
		local fill = s.Bar.Fill
		fill.Visible = frac > 0
		local bw, bh = s.Bar.Size.X.Offset, s.Bar.Size.Y.Offset -- (the compact arrangement has a shorter bar)
		TS:Create(fill, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(math.max(bh, math.floor(frac * bw + 0.5)), bh) }):Play()
		s.Bar.Value.Text = d.countText or (priceText(math.min(d.count or 0, need)) .. "/" .. priceText(need))
	end
	if d.icon then
		for _, img in s.Icon:GetChildren() do
			if img:IsA("ImageLabel") then
				img.Image = d.icon
				if img.Name == "Ink" then
					-- thin art carries its own outline: only the soft shadow copy shows
					img.Visible = not d.thin or img.Position.Y.Offset >= 5
				end
			end
		end
	end
end
-- The tutorial's spotlight (Agent A, 2026-11-19, user: "obscure all the other things outside where the player has to
-- click"): a screen over everything, dark except a rounded hole on the button to press. TutorialGuide makes it at run
-- time, then places and animates it. cfg = { pointer (art), corner (9-slice image, 32 px corners of 30 px radius), color }.
-- Top / Bottom / Left / Right: the dark frames around the hole. Corner: the hole's rounded corners. Hole: RingInk, Ring,
-- Ripple (strokes) and Shine (a light sweep). Pointer (Fit; Hand sticker, its fingertip at the holder's origin). Caption
-- (Fit; a blue pill with Label): the words by the hole. Cue (Fit; Label + LabelDrop): a line under the crosshair.
function M.tutorialSpot(parent, cfg)
	local gui = new("ScreenGui", { Name = "WH_TutorialSpot", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, parent)
	for _, n in ipairs({ "Top", "Bottom", "Left", "Right" }) do
		new("Frame", { Name = n, BackgroundColor3 = BLACK, BackgroundTransparency = 1, Visible = false, ZIndex = 1 }, gui)
	end
	new("ImageLabel", { Name = "Corner", BackgroundTransparency = 1, Image = cfg.corner, ImageColor3 = BLACK, ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(32, 32, 64, 64), Visible = false, ZIndex = 1 }, gui)
	local hole = new("Frame", { Name = "Hole", BackgroundTransparency = 1, Visible = false, ZIndex = 2 }, gui)
	local function ring(name, col, z)
		local f = new("Frame", { Name = name, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = z }, hole)
		round(f, 16)
		new("UIStroke", { Name = "UIStroke", Color = col, Thickness = 5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Round }, f)
		return f
	end
	ring("RingInk", BLACK, 2); ring("Ring", cfg.color or M.COLOR.gold[1], 3); ring("Ripple", cfg.color or M.COLOR.gold[1], 3)
	local shine = new("Frame", { Name = "Shine", BackgroundColor3 = WHITE, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 2 }, hole)
	round(shine, 16)
	new("UIGradient", { Name = "UIGradient", Rotation = 20, Offset = Vector2.new(-1, 0), Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.38, 1), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(0.62, 1), NumberSequenceKeypoint.new(1, 1) }) }, shine)
	local pointer = new("Frame", { Name = "Pointer", BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 0), Visible = false, ZIndex = 6 }, gui)
	new("UIScale", { Name = "Fit" }, pointer)
	sticker(pointer, "Hand", cfg.pointer, 20, 38, 92, 6)
	-- the caption: a blue pill with white words (it reads over anything behind it)
	local cap = new("Frame", { Name = "Caption", AnchorPoint = Vector2.new(0.5, 0.5), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), Visible = false, ZIndex = 7 }, gui)
	round(cap, 16); ink(cap, 4); grad(cap, M.COLOR.blue[1], M.COLOR.blue[2])
	new("UIPadding", { PaddingLeft = UDim.new(0, 20), PaddingRight = UDim.new(0, 20), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 9) }, cap)
	new("UIScale", { Name = "Fit" }, cap)
	local lbl = new("TextLabel", { Name = "Label", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = 34, TextColor3 = WHITE, AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), ZIndex = 8 }, cap)
	new("UIStroke", { Name = "UIStroke", Thickness = TEXT_STROKE, Color = BLACK, LineJoinMode = TEXT_JOIN }, lbl)
	-- the cue: big white words under the crosshair
	local cue = new("Frame", { Name = "Cue", BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 0), Visible = false, ZIndex = 7 }, gui)
	new("UIScale", { Name = "Fit" }, cue)
	text(cue, "Label", "", 0, 0, 36, 7, WHITE)
	return gui
end

-- The touch pad (Agent A, 2026-11-19, user: "add action buttons" for phones and tablets): two round buttons at the right
-- thumb. Use (Button with Icon and Label): grab cash / use the tool / attack, held. Reload (Button with Label): shown with
-- a weapon that reloads. StarterPlayerScripts/TouchControls makes it at run time, places it by Roblox's jump button, sets
-- each holder's Fit and fires Shared/Device's actions. cfg = { icon }.
function M.touchPad(parent, cfg)
	local gui = new("ScreenGui", { Name = "WH_TouchPad", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 7, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, parent)
	local function pad(name, size, pal, word, icon)
		local holder = new("Frame", { Name = name, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(size, size), Visible = false }, gui)
		new("UIScale", { Name = "Fit" }, holder)
		shadow(holder, "Button", 0, 0, size, size, size / 2, 1)
		local btn = button(holder, "Button", 0, 0, size, size, size / 2, pal, 2, { lip = 8, studs = 0.7 })
		if icon then sticker(btn, "Icon", icon, size / 2, size * 0.4, size * 0.5, 4) end
		text(btn, "Label", word, size / 2, icon and size * 0.76 or size / 2 - 4, icon and 24 or 22, 5)
		return holder
	end
	pad("Use", 150, M.COLOR.hudShop, "GRAB", cfg.icon)
	pad("Reload", 104, M.COLOR.hudBlue, "RELOAD", nil)
	return gui
end

------------------------------------------------------------------ CLASSES (Agent B, 2026-12-15, record B-2026-12-15-classes)
-- (vault note "Classes - Design", section 5; user: the classes UI only in the lobby, in the game's own style like the Robux
-- shop and the skill tree) M.classes(parent, cfg) builds StarterGui/WH_LobbyClasses, disabled, FolkStud "lobby": the lobby's
-- HUD hides around it, with no blur (ClassClient opens it with Enabled + M.pop, never M.show). cfg = { config =
-- Shared/Classes/ClassConfig, gemIcon, robuxIcon, icons = { [UiIcons name] = assetId }, thin = { [assetId] = true } }.
-- The 3D class stands in the free middle of the screen; StarterPlayerScripts/ClassClient binds and paints everything.
-- Two layouts on one Stage, one shown (ClassClient sets Root.Size, NeedW / NeedH and the gui attribute Layout from
-- M.CLASS_SIZE / M.CLASS_NEED): Stage.Wide (PC, tablet, TV) and Stage.Compact (phone: the odds list always shows, the right
-- panel is three tabs, BACK is the corner X). Names, L = Wide or Compact:
--   L.TitlePlate: Title (+TitleDrop; its UIGradient Prism, off, is the SECRET class's colours), Tier
--   L.GemPill: Icon, Value; L.GemPlus (Action "gems": the Robux shop at the gem packs, on a tap only)
--   L.Odds: Sub, Foot (Wide), Row<id> (Action "row", Offer id: Bar, Caption, Odds.Text, Check; Wide also Icon, Tier.Text,
--     Buy (Action "buy", Offer id: Gem, Price; restricted accounts only) and Watch (Action "watch", Offer id)), Glow<id>
--   slots: SlotTab1 / SlotTab2 (Action "slot", Offer n: Bar, Label, Sub, Lock), SlotSoon (COMING SOON) / SlotBuy (Action
--     "buyslot": Price with its Robux glyph); perks: Perks (Head, Text, Cap, Note); guarantees: Guar1 / Guar2 (Label, Count,
--     Track.Fill), Rule. Wide: all in L.Slots. Compact: L.Side with TabSlots / TabPerks / TabGuar (Action "ptab", Offer
--     Slots / Perks / Guar) over PageSlots (+ Note), PagePerks (+ Watch, Buy: Action "watch" / "buy", Offer set by
--     ClassClient) and PageGuar (+ Foot)
--   L.Spin (Action "spin": Label, Gem, Price, Sub), L.Auto (Action "auto": Label, State), L.Back (Wide) / L.Close (Compact;
--     both Action "close"), L.Message, L.Line, L.Restricted, L.AutoRules: StopAt / Max / Keep (Action "stopat" / "max" /
--     "keep": Head, Value)
--   Stage.Overlay (over both): Sticker (Text), Preview (Mark, Hint), SkipHint, Skip (a bare TextButton over the screen: tap
--     to skip), Dim, Confirm (Text, AskOff (Action "askoff": Box.Tick, Label), No / Yes (Action "confirm", Offer "no" / "yes"))
--   full-screen layers outside the fitted Root: Flash (under the windows, over the 3D view), Confetti (over everything)
M.CLASS_ICON = { bagman = "bag", pickpocket = "cash", runner = "shoe", smuggler = "fire", safecracker = "vault", enforcer = "heart", mastermind = "crown" }
M.CLASS_SIZE = { Wide = Vector2.new(1600, 930), Compact = Vector2.new(1180, 580) }
M.CLASS_NEED = { Wide = Vector2.new(1624, 950), Compact = Vector2.new(1192, 594) }
-- a kit button's colours (the face's gradient and the lip); on a phone the mobile pass mirrors BackgroundColor3 into KitChrome
function M.paintButton(b, pal)
	if not (b and pal) then return end
	b.BackgroundColor3 = pal[3]
	local face = b:FindFirstChild("Face")
	local g = face and face:FindFirstChildOfClass("UIGradient")
	if g then g.Color = ColorSequence.new(pal[1], pal[2]) end
end
do
	local GOLD_TEXT, SOFT, DARK = hex("FFD84A"), hex("D8C8FF"), hex("1B0732")
	local ROW_PAL = { hex("7A4BB8"), hex("55309A"), hex("24103F") }
	local function ordinal(n)
		local t, u, s = n % 100, n % 10, "TH"
		if t < 11 or t > 13 then
			if u == 1 then s = "ST" elseif u == 2 then s = "ND" elseif u == 3 then s = "RD" end
		end
		return tostring(n) .. s
	end
	local function classConfig(cfg)
		if cfg.config then return cfg.config end
		local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
		local folder = shared and shared:FindFirstChild("Classes")
		local mod = folder and folder:FindFirstChild("ClassConfig")
		if mod and mod:IsA("ModuleScript") then
			local ok, res = pcall(require, mod)
			if ok then return res end
		end
		return nil
	end
	-- the window's fixed sentences, all from the config (section 6: the guarantee rule written in numbers)
	function M.classTexts(C)
		local list, pity = C.Classes, C.Pity
		local top, myth = list[#list], list[#list - 1]
		local function pct(v) return if C.Percent then C.Percent(v) else string.format("%.2f%%", v) end
		local due = C.OddsFor({ Mythic = pity.MythicAt - 1, Secret = 0 })
		local avg = if C.ExpectedSpins then math.floor(C.ExpectedSpins(top.Id) + 0.5) else nil
		return {
			foot = if avg then string.format("%s: ABOUT %d SPINS ON AVERAGE, GUARANTEED BY SPIN %d.", top.Name, avg, pity.SecretAt)
				else string.format("%s: GUARANTEED BY SPIN %d.", top.Name, pity.SecretAt),
			rule = string.format("IF %d SPINS IN A ROW BRING NO %s OR %s, THE %s IS ONE OF THEM (%s / %s). IF %d SPINS IN A ROW BRING NO %s, THE %s IS THE %s. FREE SPINS COUNT.",
				pity.MythicAt - 1, myth.Name, top.Name, ordinal(pity.MythicAt), pct(due[myth.Id] or 0), pct(due[top.Id] or 0),
				pity.SecretAt - 1, top.Name, ordinal(pity.SecretAt), top.Name),
			guar1 = string.format("%s OR BETTER BY SPIN %d", myth.TierName, pity.MythicAt),
			guar2 = string.format("%s BY SPIN %d", top.Name, pity.SecretAt),
			restricted = "SPINS WITH GEMS ARE NOT AVAILABLE ON YOUR ACCOUNT. YOU CAN PICK A CLASS DIRECTLY.",
		}
	end
	-- the SECRET class's colours (config Gradient) as a UIGradient named Prism
	local function prism(o, c, on)
		local list = c and c.Gradient
		if not o or type(list) ~= "table" or #list < 2 then return nil end
		local kp = {}
		for i, col in ipairs(list) do kp[i] = ColorSequenceKeypoint.new((i - 1) / (#list - 1), col) end
		return new("UIGradient", { Name = "Prism", Color = ColorSequence.new(kp), Enabled = on ~= false }, o)
	end
	local function holder(p, name, x, y, w, h)
		return new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h + 9) }, p)
	end
	-- a window body without its header (the phone's panels)
	local function panel(p, name, x, y, w, h)
		local lip = rect(p, name .. "Shadow", x, y + 9, w, h, 18, 1, WIN_LIP); ink(lip, 5)
		local f = rect(p, name, x, y, w, h, 18, 1); ink(f, 5); grad(f, WIN_TOP, WIN_BOT)
		return f
	end
	-- one class in the odds list
	local function row(p, c, x, y, w, h, wide, cfg)
		local icons, thin = cfg.icons or {}, cfg.thin or {}
		local glow = rect(p, "Glow" .. c.Id, x - 6, y - 6, w + 12, h + 12, 18, 2, c.Color); ink(glow, 3)
		prism(glow, c)
		glow.Visible = false
		local b = button(p, "Row" .. c.Id, x, y, w, h, 13, ROW_PAL, 3, { action = "row", offer = c.Id, lip = 4, plain = true })
		local z = b.ZIndex
		local bar = rect(b, "Bar", 7, 7, if wide then 10 else 8, h - 18, 4, z + 1, c.Color); ink(bar, 2)
		if prism(bar, c) then bar.BackgroundColor3 = WHITE end
		local cap
		if wide then
			local iconName = M.CLASS_ICON[c.Id]
			local icon = iconName and icons[iconName]
			if icon then sticker(b, "Icon", icon, 48, 37, 50, z + 1, nil, thin[icon]) end
			cap = fitText(b, "Caption", c.Name, 80, 25, 166, 24, z + 2, c.Color, "left")
			local tier = rect(b, "Tier", 80, 44, 124, 26, 8, z + 1, PLATE); ink(tier, 2)
			prism(fitText(tier, "Text", c.TierName, 62, 13, 112, 16, z + 2, c.Color), c)
			local odds = rect(b, "Odds", 254, 8, 92, 34, 10, z + 1, PLATE); ink(odds, 2)
			fitText(odds, "Text", "0.00%", 46, 17, 82, 22, z + 2, WHITE)
			local buy = button(b, "Buy", 214, 45, 132, 28, 8, M.COLOR.btnLime, z + 3, { action = "buy", offer = c.Id, lip = 3, plain = true })
			if cfg.gemIcon then art(buy, "Gem", cfg.gemIcon, 20, 12, 22, buy.ZIndex + 2) end
			fitText(buy, "Price", "BUY", 74, 12, 100, 17, buy.ZIndex + 2)
			buy.Visible = false
			local watch = button(b, "Watch", 354, 11, 70, 54, 10, M.COLOR.btnBlue, z + 3, { action = "watch", offer = c.Id, lip = 4, plain = true })
			fitText(watch, "Label", "WATCH", 35, 24, 62, 18, watch.ZIndex + 2)
			if icons.check then art(b, "Check", icons.check, 68, 58, 30, z + 4).Visible = false end
		else
			cap = fitText(b, "Caption", c.Name, 22, (h - 4) / 2, 178, 21, z + 2, c.Color, "left")
			if icons.check then art(b, "Check", icons.check, 218, (h - 4) / 2, 28, z + 3).Visible = false end
			local odds = rect(b, "Odds", w - 104, 7, 96, h - 18, 9, z + 1, PLATE); ink(odds, 2)
			fitText(odds, "Text", "0.00%", 48, (h - 18) / 2, 86, 21, z + 2, WHITE)
		end
		prism(cap, c)
		return b
	end
	-- the two slots (the selected one gold: ClassClient), slot 2's pass COMING SOON / BUY at its right
	local function slots(p, x, y, w, h, gap, cfg, size)
		local icons = cfg.icons or {}
		local bw = 146
		for n = 1, 2 do
			local yy = y + (n - 1) * (h + gap)
			shadow(p, "SlotTab" .. n, x, yy, w, h, 13, 2)
			local b = button(p, "SlotTab" .. n, x, yy, w, h, 13, M.COLOR.plum, 3, { action = "slot", offer = n, lip = 5, plain = true })
			local z = b.ZIndex
			local bar = rect(b, "Bar", 8, 8, 10, h - 21, 4, z + 1, hex("6B5A8A")); ink(bar, 2)
			local tw = w - 40 - (if n == 2 then bw + 8 else 0)
			fitText(b, "Label", "SLOT " .. n, 28, math.floor((h - 5) * 0.33), tw, size, z + 2, WHITE, "left")
			fitText(b, "Sub", "EMPTY", 28, math.floor((h - 5) * 0.72), tw, math.floor(size * 0.8), z + 2, GOLD_TEXT, "left")
			if icons.lock then art(b, "Lock", icons.lock, 13, (h - 5) / 2, 30, z + 3).Visible = false end
		end
		local bh = h - 20
		-- (B, 2026-12-16) the price big enough to read (19 was tiny next to the slot's name): 32, its Robux glyph 32
		local buy = shopBuy(p, x + w - bw - 10, y + h + gap + 8, bw, bh, "ClassSlot", cfg, 6, 32)
		local glyph = buy:FindFirstChild("Price") and buy.Price:FindFirstChild("Robux")
		if glyph then glyph.Size = UDim2.fromOffset(32, 32) end
		buy.Name = "SlotBuy"
		buy:SetAttribute("Action", "buyslot"); buy:SetAttribute("Offer", nil)
		local soon = p:FindFirstChild("Soon")
		if soon then soon.Name = "SlotSoon" end
	end
	local function perks(p, x, y, w, h, size)
		local f = rect(p, "Perks", x, y, w, h, 12, 3, DARK); ink(f, 4)
		fitText(f, "Head", "PERKS", 16, 22, w - 32, 22, 4, GOLD_TEXT, "left")
		wrapText(f, "Text", "", 16, 42, w - 32, h - 100, size, 4, WHITE)
		wrapText(f, "Cap", "", 16, h - 58, w - 32, 30, size - 4, 4, SOFT)
		fitText(f, "Note", "ACTIVE IN YOUR NEXT HEIST.", 16, h - 18, w - 32, 17, 4, hex("A6F25A"), "left")
		return f
	end
	local function guar(p, name, x, y, w, h, label, c)
		local f = rect(p, name, x, y, w, h, 12, 3); ink(f, 3); grad(f, ROW_TOP, ROW_BOT)
		fitText(f, "Label", label, 12, 17, w - 112, 17, 4, WHITE, "left")
		fitText(f, "Count", "0/0", w - 52, 17, 88, 18, 4, GOLD_TEXT)
		local track = rect(f, "Track", 12, h - 24, w - 24, 14, 7, 4, DARK); ink(track, 2)
		local fill = round(new("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = c.Color, ZIndex = 5 }, track), 7)
		if prism(fill, c) then fill.BackgroundColor3 = WHITE end
		return f
	end
	-- the bottom: SPIN (lime; gold when free: ClassClient), AUTO (blue off, lime on) and its three rules, BACK / X
	local function bottom(L, cx, y, compact, cfg, T)
		local sw, sh = if compact then 266 else 300, if compact then 82 else 90
		local aw, ah = if compact then 120 else 150, if compact then 74 else 72
		local sx = cx - sw / 2 + (if compact then 66 else 0)
		fitText(L, "Message", "", cx, y - (if compact then 126 else 102), if compact then 396 else 640, if compact then 20 else 24, 6, hex("FFB3A8"))
		local rules = new("Frame", { Name = "AutoRules", BackgroundTransparency = 1, Visible = false,
			Position = UDim2.fromOffset(cx - (if compact then 198 else 320), y - (if compact then 106 else 86)), Size = UDim2.fromOffset(if compact then 396 else 640, if compact then 56 else 64) }, L)
		local cw = if compact then 124 else 200
		for i, d in ipairs({ { "StopAt", "STOP AT", "stopat" }, { "Max", "MAX SPINS", "max" }, { "Keep", "KEEP GEMS", "keep" } }) do
			local bx = (i - 1) * (cw + (if compact then 12 else 20))
			local ch = if compact then 56 else 64
			local b = button(rules, d[1], bx, 0, cw, ch, 12, M.COLOR.plum, 4, { action = d[3], lip = 4, plain = true })
			fitText(b, "Head", d[2], cw / 2, if compact then 16 else 18, cw - 16, if compact then 16 else 17, b.ZIndex + 2, GOLD_TEXT)
			fitText(b, "Value", "", cw / 2, if compact then 38 else 43, cw - 16, if compact then 19 else 22, b.ZIndex + 2)
		end
		local r = wrapText(L, "Restricted", T.restricted, cx - (if compact then 198 else 320), y - (if compact then 102 else 84), if compact then 396 else 640, if compact then 64 else 66,
			if compact then 18 else 21, 6, SOFT)
		r.TextXAlignment = Enum.TextXAlignment.Center
		r.Visible = false
		shadow(L, "Auto", sx - aw - 14, y + (sh - ah) / 2 + 2, aw, ah, 14, 2)
		local auto = button(L, "Auto", sx - aw - 14, y + (sh - ah) / 2 + 2, aw, ah, 14, M.COLOR.btnBlue, 4, { action = "auto", lip = 6, plain = true })
		fitText(auto, "Label", "AUTO", aw / 2, 27, aw - 20, if compact then 28 else 30, auto.ZIndex + 2)
		fitText(auto, "State", "OFF", aw / 2, ah - 21, aw - 20, 17, auto.ZIndex + 2, hex("E8F6FF"))
		shadow(L, "Spin", sx, y, sw, sh, 16, 2)
		local spin = button(L, "Spin", sx, y, sw, sh, 16, M.COLOR.btnLime, 4, { action = "spin", lip = 7, plain = true })
		local z = spin.ZIndex
		fitText(spin, "Label", "SPIN SLOT 1", sw / 2, 30, sw - 26, if compact then 32 else 36, z + 2)
		if cfg.gemIcon then art(spin, "Gem", cfg.gemIcon, sw / 2 - 22, sh - 26, 30, z + 2) end
		fitText(spin, "Price", "30", sw / 2 - 2, sh - 26, 80, 26, z + 2, WHITE, "left")
		fitText(spin, "Sub", "", sw / 2, sh - 26, sw - 30, 20, z + 2, hex("FFF6C8")).Visible = false
		if compact then
			fitText(L, "Line", "A SPIN REPLACES THE SELECTED SLOT.", cx, y - 16, 400, 18, 6, SOFT)
		else
			shadow(L, "Back", sx + sw + 14, y + (sh - ah) / 2 + 2, aw, ah, 14, 2)
			local back = button(L, "Back", sx + sw + 14, y + (sh - ah) / 2 + 2, aw, ah, 14, M.COLOR.btnRed, 4, { action = "close", lip = 6, plain = true })
			fitText(back, "Label", "BACK", aw / 2, (ah - 6) / 2, aw - 24, 30, back.ZIndex + 2)
			fitText(L, "Line", "A SPIN REPLACES THE CLASS IN THE SELECTED SLOT.", cx, y + sh + 26, 680, 20, 6, SOFT)
		end
	end
	local function titlePlate(L, x, w, h, size, top)
		local plate = rect(L, "TitlePlate", x, 0, w, h, 24, 2, PLATE); plate.BackgroundTransparency = 0.16; ink(plate, 3)
		local t = text(plate, "Title", "NO CLASS YET", w / 2, math.floor(h * 0.4), size, 6, WHITE)
		prism(t, top, false)
		text(plate, "Tier", "SPIN TO GET YOUR FIRST CLASS", w / 2, h - (if size >= 46 then 22 else 17), if size >= 46 then 22 else 19, 6, GOLD_TEXT)
		return plate
	end
	local function gems(L, x, y, w, cfg)
		local thin = cfg.thin or {}
		headerPill(L, "GemPill", x, y, w, cfg.gemIcon, thin[cfg.gemIcon], "0", "Icon", "Value")
		local plus = button(L, "GemPlus", x + w + 10, y - 1, 50, 46, 10, M.COLOR.btnLime, 4, { action = "gems", lip = 4, plain = true })
		text(plus, "Label", "+", 25, 19, 34, plus.ZIndex + 2)
	end
	function M.classes(parent, cfg)
		cfg = cfg or {}
		local C = classConfig(cfg)
		assert(C and C.Classes, "FolkStudUI.classes: ReplicatedStorage/Shared/Classes/ClassConfig is missing")
		local icons, thin = cfg.icons or {}, cfg.thin or {}
		local T = M.classTexts(C)
		local list = C.Classes
		local top, myth = list[#list], list[#list - 1]
		local old = parent:FindFirstChild("WH_LobbyClasses")
		if old then old:Destroy() end
		local size, need = M.CLASS_SIZE.Wide, M.CLASS_NEED.Wide
		local gui, s = screen(parent, "WH_LobbyClasses", size.X, size.Y, nil, "lobby")
		gui.Enabled = false
		gui.DisplayOrder = 30
		gui:SetAttribute("NeedW", need.X); gui:SetAttribute("NeedH", need.Y)
		gui:SetAttribute("Layout", "Wide")
		gui:SetAttribute("NoCompactCut", true)
		gui:SetAttribute("ConfigVersion", C.Version)
		-- full-screen layers, outside the fitted Root: the rarity flash over the 3D view, the confetti over everything
		new("Frame", { Name = "Flash", BackgroundColor3 = WHITE, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 0, Visible = false }, gui)
		new("Frame", { Name = "Confetti", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 3, ClipsDescendants = true }, gui)
		-- Modal frees the first-person locked mouse while the window is open
		new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1), ZIndex = 1 }, s)

		-- ===== WIDE (1600 x 930): odds on the left, slots / perks / guarantees on the right, the class in the middle
		local W = new("Frame", { Name = "Wide", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, s)
		titlePlate(W, 530, 540, 112, 50, top)
		gems(W, 1336, 14, 200, cfg)
		local odds = holder(W, "Odds", 0, 40, 460, 830)
		kitWindow(odds, 0, 0, 460, 830, "Classes", icons.crown, thin[icons.crown], { noClose = true, titleSize = 34 })
		fitText(odds, "Sub", "ODDS OF YOUR NEXT SPIN", 230, 92, 420, 22, 5, GOLD_TEXT)
		for i, c in ipairs(list) do
			row(odds, c, 14, 112 + (i - 1) * 92, 432, 84, true, cfg)
		end
		local foot = wrapText(odds, "Foot", T.foot, 20, 112 + #list * 92 + 4, 420, 54, 17, 5, SOFT)
		foot.TextXAlignment = Enum.TextXAlignment.Center
		local sl = holder(W, "Slots", 1140, 80, 460, 790)
		-- (B, 2026-12-15, review fix) the crown, never chipCase (HIGH ROLLER's case of casino chips): no casino imagery in
		-- the class flow (design sections 3 and 6)
		kitWindow(sl, 0, 0, 460, 790, "Slots", icons.crown or icons.bag, thin[icons.crown or icons.bag], { noClose = true, titleSize = 34 })
		slots(sl, 16, 84, 428, 70, 12, cfg, 24)
		perks(sl, 16, 252, 428, 250, 20)
		guar(sl, "Guar1", 16, 516, 428, 58, T.guar1, myth)
		guar(sl, "Guar2", 16, 584, 428, 58, T.guar2, top)
		wrapText(sl, "Rule", T.rule, 18, 654, 424, 124, 17, 5, SOFT)
		bottom(W, 800, 790, false, cfg, T)

		-- ===== COMPACT (1180 x 580, a phone): the odds list always shows; the right panel is three tabs; BACK is the X
		local K = new("Frame", { Name = "Compact", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, s)
		titlePlate(K, 390, 400, 86, 40, top)
		gems(K, 858, 6, 188, cfg)
		closeButton(K, 1124, 4)
		local ko = holder(K, "Odds", 0, 96, 380, 470)
		panel(ko, "Panel", 0, 0, 380, 470)
		fitText(ko, "Sub", "ODDS OF YOUR NEXT SPIN", 190, 23, 350, 21, 5, GOLD_TEXT)
		for i, c in ipairs(list) do
			row(ko, c, 14, 44 + (i - 1) * 59, 352, 54, false, cfg)
		end
		local side = new("Frame", { Name = "Side", BackgroundTransparency = 1, Position = UDim2.fromOffset(800, 60), Size = UDim2.fromOffset(380, 515) }, K)
		kitTab(side, "TabSlots", 0, 0, 116, "SLOTS", nil, nil, true, { action = "ptab", offer = "Slots" })
		kitTab(side, "TabPerks", 124, 0, 116, "PERKS", nil, nil, false, { action = "ptab", offer = "Perks" })
		kitTab(side, "TabGuar", 248, 0, 132, "GUARANTEE", nil, nil, false, { action = "ptab", offer = "Guar" })
		panel(side, "Panel", 0, 60, 380, 446)
		local function page(name, on)
			return new("Frame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 60), Size = UDim2.fromOffset(380, 446), ZIndex = 2, Visible = on }, side)
		end
		local pS = page("PageSlots", true)
		slots(pS, 14, 16, 352, 70, 12, cfg, 22)
		wrapText(pS, "Note", "ONLY THE SELECTED SLOT IS ACTIVE IN A HEIST. SWITCHING IS FREE IN THE LOBBY.", 16, 192, 348, 80, 18, 4, SOFT)
		local pP = page("PagePerks", false)
		perks(pP, 14, 14, 352, 330, 19)
		local watch = button(pP, "Watch", 14, 358, 164, 62, 12, M.COLOR.btnBlue, 4, { action = "watch", lip = 5, plain = true })
		fitText(watch, "Label", "WATCH", 82, 28, 140, 26, watch.ZIndex + 2)
		local buy = button(pP, "Buy", 190, 358, 176, 62, 12, M.COLOR.btnLime, 4, { action = "buy", lip = 5, plain = true })
		if cfg.gemIcon then art(buy, "Gem", cfg.gemIcon, 30, 28, 30, buy.ZIndex + 2) end
		fitText(buy, "Price", "BUY", 100, 28, 120, 22, buy.ZIndex + 2)
		buy.Visible = false
		local pG = page("PageGuar", false)
		guar(pG, "Guar1", 14, 14, 352, 58, T.guar1, myth)
		guar(pG, "Guar2", 14, 82, 352, 58, T.guar2, top)
		wrapText(pG, "Foot", T.foot, 16, 150, 348, 44, 17, 4, GOLD_TEXT)
		wrapText(pG, "Rule", T.rule, 16, 198, 348, 236, 17, 4, SOFT)
		bottom(K, 590, 488, true, cfg, T)

		-- ===== OVERLAY (over both layouts)
		local ov = new("Frame", { Name = "Overlay", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 20 }, s)
		local function at(o, sx, sy)
			o.AnchorPoint = Vector2.new(0.5, 0.5); o.Position = UDim2.fromScale(sx, sy)
			return o
		end
		local st = at(new("Frame", { Name = "Sticker", BackgroundTransparency = 1, Size = UDim2.fromOffset(320, 70), ZIndex = 4, Visible = false }, ov), 0.5, 0.2)
		local sp = rect(st, "Plate", 0, 0, 320, 70, 18, 4, M.COLOR.btnGold[2]); ink(sp, 4)
		sp.Rotation = -4; sp:SetAttribute("Wiggle", -4)
		fitText(sp, "Text", "NEW!", 160, 35, 290, 40, 5)
		local pv = new("Frame", { Name = "Preview", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 3, Visible = false }, ov)
		local mark = at(text(pv, "Mark", "PREVIEW", 0, 0, 96, 4, WHITE, nil, -8), 0.5, 0.46)
		mark.TextTransparency = 0.35
		local markDrop = pv:FindFirstChild("MarkDrop")
		if markDrop then at(markDrop, 0.5, 0.465).TextTransparency = 0.6 end
		-- B 2026-12-16: the big stamp hid the reveal pose; the subtitle and the main button already say PREVIEW
		mark.Visible = false
		if markDrop then markDrop.Visible = false end
		at(fitText(pv, "Hint", "TAP TO END THE PREVIEW", 0, 0, 520, 24, 5, SOFT), 0.5, 0.64)
		at(fitText(ov, "SkipHint", "TAP TO SKIP", 0, 0, 400, 22, 6, SOFT), 0.5, 0.66).Visible = false
		local skip = at(new("TextButton", { Name = "Skip", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(4, 4), ZIndex = 7, Visible = false, Selectable = false }, ov), 0.5, 0.5)
		skip:SetAttribute("NoKit", true)
		local dim = at(new("TextButton", { Name = "Dim", Text = "", AutoButtonColor = false, BackgroundColor3 = BLACK, BackgroundTransparency = 0.45, Size = UDim2.fromScale(4, 4), ZIndex = 8, Visible = false, Selectable = false }, ov), 0.5, 0.5)
		dim:SetAttribute("NoKit", true)
		local cf = at(new("Frame", { Name = "Confirm", BackgroundTransparency = 1, Size = UDim2.fromOffset(640, 329), ZIndex = 9, Visible = false }, ov), 0.5, 0.5)
		kitWindow(cf, 0, 0, 640, 320, "Replace class?", icons.crown, thin[icons.crown], { red = true, noClose = true, titleSize = 32 })
		local ct = wrapText(cf, "Text", "", 28, 82, 584, 84, 24, 6, WHITE)
		ct.TextXAlignment = Enum.TextXAlignment.Center
		local ask = button(cf, "AskOff", 140, 174, 360, 42, 10, M.COLOR.plum, 5, { action = "askoff", lip = 4, plain = true })
		local box = rect(ask, "Box", 12, 8, 24, 24, 6, ask.ZIndex + 2, DARK); ink(box, 2)
		if icons.check then art(box, "Tick", icons.check, 12, 12, 26, ask.ZIndex + 3).Visible = false end
		fitText(ask, "Label", "DON'T ASK AGAIN THIS SESSION", 46, 19, 300, 17, ask.ZIndex + 2, WHITE, "left")
		shadow(cf, "No", 40, 232, 260, 70, 14, 4)
		local no = button(cf, "No", 40, 232, 260, 70, 14, M.COLOR.btnBlue, 5, { action = "confirm", offer = "no", lip = 6, plain = true })
		fitText(no, "Label", "KEEP IT", 130, 32, 220, 30, no.ZIndex + 2)
		shadow(cf, "Yes", 340, 232, 260, 70, 14, 4)
		local yes = button(cf, "Yes", 340, 232, 260, 70, 14, M.COLOR.btnRed, 5, { action = "confirm", offer = "yes", lip = 6, plain = true })
		fitText(yes, "Label", "SPIN ANYWAY", 130, 32, 228, 30, yes.ZIndex + 2)
		return gui
	end
	-- the lobby rail's CLASSES tile: pink, the crown (never the gauntlet), a "!" only while a free spin waits (ClassClient).
	-- Action "open" with Offer WH_LobbyClasses: LobbyHud's hudLive has no such screen, so it only closes another open
	-- window (and makes no click: the window's own sound); ClassClient opens this one. top = the slot's top in the column.
	function M.classesTile(stage, top, slot, cfg)
		local icons, thin = cfg.icons or {}, cfg.thin or {}
		local icon = icons.crown or M.ART.star
		for _, n in ipairs({ "TileCLASSES", "TileCLASSESShadow" }) do
			local o = stage:FindFirstChild(n)
			if o then o:Destroy() end
		end
		local sh = shadow(stage, "TileCLASSES", 0, top, 112, 110, 16, 2)
		local b = button(stage, "TileCLASSES", 0, top, 112, 110, 16, M.COLOR.btnPink, 3, { action = "open", offer = "WH_LobbyClasses", lip = 6, plain = true })
		sticker(b, "Icon", icon, 56, 40, 70, b.ZIndex + 1, nil, thin[icon])
		text(b, "Label", "CLASSES", 56, 86, 18, b.ZIndex + 2)
		local t = rect(b, "Badge", 86, -12, 34, 34, nil, b.ZIndex + 4, M.COLOR.btnRed[2]); ink(t, 3)
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, t)
		text(t, "Text", "!", 17, 16, 22, b.ZIndex + 5)
		t:SetAttribute("Wiggle", 0)
		t.Visible = false
		for _, o in ipairs({ sh, b }) do
			o:SetAttribute("Slot", slot)
			o:SetAttribute("SlotTop", top)
		end
		return b
	end
end

------------------------------------------------------------------ runtime
local BACK = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local QUICK = TweenInfo.new(0.07, Enum.EasingStyle.Quad)
function M.pop(gui)
	local p = gui.Root.Stage.Pop
	-- (Agent A, 2026-11-22) no pop with Reduce effects or the OS reduced motion: the window just appears
	if RunService:IsClient() then
		local lp = game:GetService("Players").LocalPlayer
		if (lp and lp:GetAttribute("ReduceEffects") == true) or GuiService.ReducedMotionEnabled then
			p.Scale = 1
			return
		end
	end
	p.Scale = 0.8
	TS:Create(p, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end
local blurGated = false
local function blurEffect()
	local b = Lighting:FindFirstChild("FolkStudBlur")
	if not b then b = Instance.new("BlurEffect"); b.Name = "FolkStudBlur"; b.Size = 0; b.Enabled = false; b.Parent = Lighting end
	if not blurGated then
		-- (perf audit 2026-11-21, user) off at Size 0: no full-screen pass while no window is open
		blurGated = true
		b.Enabled = b.Size > 0
		b:GetPropertyChangedSignal("Size"):Connect(function()
			local on = b.Size > 0
			if b.Enabled ~= on then b.Enabled = on end
		end)
	end
	return b
end
-- Closing a window hides its Modal button, so first person locks the mouse again, and the engine turns that into one
-- jump of the view (measured 2026-11-14: a 42 px mouse delta on the frame after every close, the pitch up 16.2 degrees).
-- The view is held where it was for a few frames, after the camera scripts (Camera + 1), only while the normal camera is
-- in use. The position is rebuilt too (same focus, same distance): the camera scripts place the camera from the jumped
-- angle, and keeping their position made the view dip 0.14 studs for one frame (a small hop).
local HOLD_STEP, HOLD_SECS = "FolkStudViewHold", 0.15
local function holdView(rot)
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Custom then return end
	local stop = os.clock() + HOLD_SECS
	RunService:UnbindFromRenderStep(HOLD_STEP)
	RunService:BindToRenderStep(HOLD_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		local c = workspace.CurrentCamera
		if os.clock() > stop or not c or c.CameraType ~= Enum.CameraType.Custom then
			RunService:UnbindFromRenderStep(HOLD_STEP)
			return
		end
		local focus = c.Focus.Position
		c.CFrame = CFrame.new(focus) * rot * CFrame.new(0, 0, (c.CFrame.Position - focus).Magnitude)
	end)
end
-- Gamepad (Agent A, 2026-11-19): an open window has a selected button to move from with the D-pad or the stick. The
-- first one in reading order is taken, the X left for last.
local function selectFirst(gui)
	if not Device or Device.input() ~= "gamepad" or not gui.Enabled then return end
	local best, bestKey
	for _, b in ipairs(gui:GetDescendants()) do
		if b:IsA("GuiButton") and b.Visible and b.Selectable and b:GetAttribute("Pressable") and b.AbsoluteSize.X > 4 then
			local shown, p = true, b.Parent
			while p and p ~= gui do
				if p:IsA("GuiObject") and not p.Visible then shown = false; break end
				p = p.Parent
			end
			if shown then
				local key = b.AbsolutePosition.Y * 10000 + b.AbsolutePosition.X + (b:GetAttribute("Action") == "close" and 1e9 or 0)
				if not bestKey or key < bestKey then best, bestKey = b, key end
			end
		end
	end
	GuiService.SelectedObject = best
end
M.selectFirst = selectFirst
-- Window and button sounds (Agent A, 2026-11-21, user: every action readable with and without sound): the shared
-- client cues in Shared/Feedback (random pitch 0.92-1.08). Required on first use, on the client only.
local feedbackModule = nil
local function cue(name)
	if not RunService:IsClient() then return end
	if feedbackModule == nil then
		local ok, m = pcall(function() return require(script.Parent:WaitForChild("Shared"):WaitForChild("Feedback")) end)
		feedbackModule = ok and m or false
	end
	if feedbackModule then feedbackModule.play(name) end
end
M.cue = cue
function M.show(gui, on)
	if on and not gui.Enabled then cue("Open") elseif not on and gui.Enabled then cue("Close") end
	local turn = (gui:GetAttribute("ShowTurn") or 0) + 1
	gui:SetAttribute("ShowTurn", turn)
	TS:Create(blurEffect(), TweenInfo.new(0.25), { Size = on and 18 or 0 }):Play()
	local sel = GuiService.SelectedObject
	if not on and sel and sel:IsDescendantOf(gui) then GuiService.SelectedObject = nil end
	if on then
		gui.Enabled = true
		M.pop(gui)
		task.delay(0.08, selectFirst, gui)
	else
		-- the view while the window is open (the Modal keeps it still), kept through the mouse lock below
		local rot = workspace.CurrentCamera.CFrame.Rotation
		local tw = TS:Create(gui.Root.Stage.Pop, TweenInfo.new(0.13, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0.8 })
		-- reopening during the close wins
		tw.Completed:Once(function()
			if gui:GetAttribute("ShowTurn") == turn then
				gui.Enabled = false
				holdView(rot)
			end
		end)
		tw:Play()
	end
end
-- (Agent A, 2026-11-22, UI quality pass, approved rule) while a window is open, the HUD around it hides so nothing
-- overlaps it: every other ScreenGui with FolkStud "hud" / "heist" (rails, counters, the lobby's title, the tutorial
-- panel and the quest strip) and the pad's crew pill. A screen with a Root frame hides its Root (the scripts that own
-- the screen keep switching Enabled as before); HeistHud hides its regions. All of it comes back when the last window
-- closes, and only what this hid. Screens listed in COVER_KEEP stay (the notices, the hit marker).
local openWindows, coveredRoots = {}, {}
local COVER_NAMES = { WH_PadChip = true, WH_Crew = true, WH_Quests = true }
local COVER_KEEP = { WH_Notice = true, WH_HitMarker = true }
local function coverUpdate(pg)
	if next(openWindows) ~= nil then
		for _, g in ipairs(pg:GetChildren()) do
			if g:IsA("ScreenGui") and not openWindows[g] and not COVER_KEEP[g.Name] then
				local kind = g:GetAttribute("FolkStud")
				if kind == "hud" or kind == "heist" or COVER_NAMES[g.Name] then
					local root = g:FindFirstChild("Root")
					local list = if root and root:IsA("GuiObject") then { root } else g:GetChildren()
					for _, o in ipairs(list) do
						if o:IsA("GuiObject") and o.Visible and not coveredRoots[o] then
							coveredRoots[o] = true
							o.Visible = false
						end
					end
				end
			end
		end
	else
		for o in pairs(coveredRoots) do
			if o.Parent then o.Visible = true end
		end
		table.clear(coveredRoots)
	end
end
local function coverWatch(gui)
	local kind = gui:GetAttribute("FolkStud")
	-- (B, 2026-12-01, mobile UI audit K7) WH_Wheel / WH_WheelPrize can ask for the same cover (WheelClient: M.coverWatch(gui)) without the FolkStud attribute
	local named = gui.Name == "WH_Wheel" or gui.Name == "WH_WheelPrize"
	if (kind ~= "lobby" and kind ~= "upgrade" and not named) or gui:GetAttribute("CoverWatched") then return end
	gui:SetAttribute("CoverWatched", true)
	local function changed()
		local pg = gui:FindFirstAncestorOfClass("PlayerGui")
		if not pg then return end
		openWindows[gui] = if gui.Enabled then true else nil
		coverUpdate(pg)
	end
	gui:GetPropertyChangedSignal("Enabled"):Connect(changed)
	gui.AncestryChanged:Connect(function()
		if not gui:IsDescendantOf(game) then
			openWindows[gui] = nil
			local pg = game:GetService("Players").LocalPlayer and game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
			if pg then coverUpdate(pg) end
		end
	end)
	if gui.Enabled then changed() end
end
M.coverWatch = coverWatch

------------------------------------------------------------------ mobile pass (B, 2026-12-01, mobile UI audit K1 K2 K3 K4 K6 K8)
-- (B, 2026-12-01, mobile UI audit K1 K2 K4 K6) On touch / small screens every kit button gets a hit area of at least 44 screen
-- px on its short side. The art keeps its look: the button's own plate (colour, corner, outline) moves into a child frame
-- KitChrome at the old size, and a UIPadding KitPad keeps every child (face, label, icon) where it was, so only the
-- transparent hit area grows. The growth stops at half the gap to the neighbouring buttons.
-- (B, 2026-12-01, mobile UI audit K3 K6 K8) Kit labels never draw under 11 px (footnotes 10 px): the design TextSize rises to
-- ceil(floor / scale) and shrinks back only as far as the room beside it needs (parent edge, the next label or button).
-- Everything is undone when the screen is no longer a touch / small one. Run from fit(); M.mobileFit(gui, force) for tests.
local Mob = {}
do
	local TextService = game:GetService("TextService")
	local TAP_MIN, TAP_CAP = 44, 80
	local TEXT_MIN, FOOT_MIN = 11, 10
	local FOOT = { Foot = true, Note = true, Tag = true, Sub = true, Hint = true, Status = true }
	local links = setmetatable({}, { __mode = "k" })
	local guard = setmetatable({}, { __mode = "k" })

	function Mob.on()
		return Device ~= nil and (Device.compact() or Device.input() == "touch")
	end
	local function textW(str, size)
		local ok, v = pcall(function()
			return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(100000, 100000)).X
		end)
		return if ok then v + 4 else #str * size * 0.62 -- (+4: the outline)
	end
	local function textH(str, size, w)
		local ok, v = pcall(function()
			return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(w, 100000)).Y
		end)
		return if ok then v else math.huge
	end
	-- the width inside a parent in design px, when its sizes are offsets (or scales of such a parent)
	local function innerWidth(o)
		if not (o and o:IsA("GuiObject")) then return nil end
		local sz, w = o.Size, nil
		if sz.X.Scale == 0 then
			w = sz.X.Offset
		else
			local pw = innerWidth(o.Parent)
			if pw then w = sz.X.Scale * pw + sz.X.Offset end
		end
		if w == nil then return nil end
		local pad = o:FindFirstChildOfClass("UIPadding")
		if pad then w -= pad.PaddingLeft.Offset + pad.PaddingRight.Offset end
		return if w > 8 then w else nil
	end
	-- the room a one-line label has on its line: the parent's edges and the nearest label / button beside it
	local function room(l, h)
		local p = l.Parent
		local lo, hi = -math.huge, math.huge
		local pw = innerWidth(p)
		if pw then lo, hi = 0, pw end
		local px = l.Position.X.Offset
		if l.Position.X.Scale ~= 0 then
			if not pw then return nil end
			px += l.Position.X.Scale * pw
		end
		if p and l.Position.Y.Scale == 0 and not p:FindFirstChildOfClass("UIListLayout") then
			local ly0 = l.Position.Y.Offset - l.AnchorPoint.Y * h
			for _, o in ipairs(p:GetChildren()) do
				-- (B, 2026-12-01, mobile UI round 2 R2-K7) a button grown by the hit pass counts at its drawn size (KitBase): its
				-- transparent hit area hides nothing (the skill tree's tabs, grown to 100 design px tall, kept LOOT at 7-9 px)
				local ob = o:GetAttribute("KitBase")
				local gui = o ~= l and (o:IsA("GuiButton") or o:IsA("TextLabel"))
				local osx = if not gui then 0 elseif typeof(ob) == "Vector2" then ob.X else o.Size.X.Offset
				local osy = if not gui then 0 elseif typeof(ob) == "Vector2" then ob.Y else o.Size.Y.Offset
				if gui and o.Visible and o.Size.X.Scale == 0 and o.Size.Y.Scale == 0
					and o.Position.X.Scale == 0 and o.Position.Y.Scale == 0 and osx > 4 then
					local ox0 = o.Position.X.Offset - o.AnchorPoint.X * osx
					local ox1 = ox0 + osx
					local oy0 = o.Position.Y.Offset - o.AnchorPoint.Y * osy
					local oy1 = oy0 + osy
					-- (B, 2026-12-01, mobile UI round 2 R2-K7) only a neighbour across the middle of the line counts: a grown label's box
					-- reached a few px into the node card of the row above (the skill tree's LOOT / BAG / SURVIVAL branch names stayed 9 px)
					local edge = math.max(3, h * 0.25)
					if oy1 > ly0 + edge and oy0 < ly0 + h - edge then
						if ox0 >= px - 1 then hi = math.min(hi, ox0) elseif ox1 <= px + 1 then lo = math.max(lo, ox1) end
					end
				end
			end
		end
		local ax = l.AnchorPoint.X
		local avail = if ax == 0 then hi - px elseif ax == 1 then px - lo else 2 * math.min(px - lo, hi - px)
		avail -= 6
		return if avail > 8 then avail else nil
	end

	local function labelRestore(l, con, scaled)
		local isBtn = l:IsA("GuiButton") -- (B, 2026-12-01, mobile UI fix 2) a button's own size belongs to the hit pass
		local base = l:GetAttribute("KitLTS")
		if typeof(base) == "number" then
			if scaled then
				con.MaxTextSize = base
				local mn = l:GetAttribute("KitLMin")
				if typeof(mn) == "number" then con.MinTextSize = mn end
			else
				l.TextSize = base
			end
		end
		local sy = l:GetAttribute("KitLSY")
		if not isBtn and typeof(sy) == "number" and not l.TextWrapped and l.Size.Y.Scale == 0 and l.AnchorPoint.Y == 0.5 then
			l.Size = UDim2.new(l.Size.X, UDim.new(0, sy))
		end
		for _, a in ipairs({ "KitLTS", "KitLSY", "KitLMin", "KitLSet" }) do l:SetAttribute(a, nil) end
	end
	function Mob.label(l, on, s)
		local con = l:FindFirstChildOfClass("UITextSizeConstraint")
		local scaled = l.TextScaled
		if scaled and not con then return end
		local cur = if scaled then con.MaxTextSize else l.TextSize
		local set = l:GetAttribute("KitLSet")
		local mine = typeof(set) == "number" and set == cur and typeof(l:GetAttribute("KitLTS")) == "number"
		if not on and not mine then return end
		local base = if mine then l:GetAttribute("KitLTS") else cur
		local want = base
		if on and s > 0.05 then
			local fl = if FOOT[l.Name] or (l.Parent and l.Parent.Name == "Chip") then FOOT_MIN else TEXT_MIN
			local lo = math.ceil(fl / s - 0.001)
			local raise = base * s < fl - 0.05
			if raise then want = lo end
			-- (K8) a value beside a Buy button shrinks (to the floor at most) instead of running into it
			if (raise or l.Name == "Value") and not l.RichText then
				local floorSz = math.min(base, lo)
				if scaled then
					if not l.TextWrapped and l.Size.X.Scale == 0 and l.Size.X.Offset > 8 then
						local w = textW(l.Text, want)
						if w > l.Size.X.Offset then want = math.max(floorSz, math.floor(want * l.Size.X.Offset / w)) end
					end
				elseif l.TextWrapped then
					local W, H = l.Size.X.Offset, l.Size.Y.Offset
					if l.Size.X.Scale == 0 and l.Size.Y.Scale == 0 and W > 8 then
						while want > floorSz and textH(l.Text, want, W) > H do want -= 1 end
					end
				else
					local avail = room(l, math.ceil(want * 1.3))
					if avail then
						local w = textW(l.Text, want)
						if w > avail then want = math.max(floorSz, math.floor(want * avail / w)) end
					end
				end
			end
		end
		if want == base then
			if mine then labelRestore(l, con, scaled) end
			return
		end
		if not mine then
			l:SetAttribute("KitLTS", base)
			l:SetAttribute("KitLSY", l.Size.Y.Offset)
			if con then l:SetAttribute("KitLMin", con.MinTextSize) end
		end
		if scaled then
			local mn = l:GetAttribute("KitLMin")
			con.MinTextSize = math.min(if typeof(mn) == "number" then mn else con.MinTextSize, want)
			con.MaxTextSize = want
		else
			l.TextSize = want
		end
		local sy = l:GetAttribute("KitLSY")
		if not l:IsA("GuiButton") and typeof(sy) == "number" and not l.TextWrapped and l.Size.Y.Scale == 0 and l.AnchorPoint.Y == 0.5 then
			l.Size = UDim2.new(l.Size.X, UDim.new(0, math.max(sy, math.ceil(want * 1.3))))
		end
		l:SetAttribute("KitLSet", want)
	end

	-- the hit area (the button's own plate goes into KitChrome, see above)
	local pend = setmetatable({}, { __mode = "k" }) -- (fix 2) own writes the deferred change signals have still to report
	local function ownSet(b, obj, prop, value)
		if obj[prop] == value then return end
		local p = pend[b]
		if not p then p = {}; pend[b] = p end
		p[prop] = (p[prop] or 0) + 1
		obj[prop] = value
	end
	local function ownHeard(b, prop)
		local p = pend[b]
		if p and (p[prop] or 0) > 0 then
			p[prop] -= 1
			return true
		end
		return false
	end
	local sizeLink = setmetatable({}, { __mode = "k" })
	-- keepSize: the button was resized by its owner (a paint or layout pass), so that size stays and becomes the new base
	local function hitClear(b, keepSize)
		local conns = links[b]
		if conns then
			for _, c in ipairs(conns) do c:Disconnect() end
			links[b] = nil
		end
		if sizeLink[b] then
			sizeLink[b]:Disconnect()
			sizeLink[b] = nil
		end
		local base = b:GetAttribute("KitBase")
		if typeof(base) ~= "Vector2" then return end
		-- (B, 2026-12-01, mobile UI fix 2) otherwise back to the design size we saved: without KitPad the Face (a scale-sized
		-- child) would stretch over a grown hit area, and a grown size must never become the next base (it ratcheted: the
		-- Close X grew to 98 x 52 and its red plate ran out of the window)
		if not keepSize then b.Size = UDim2.fromOffset(base.X, base.Y) end
		local pad = b:FindFirstChild("KitPad")
		if pad then pad:Destroy() end
		local chrome = b:FindFirstChild("KitChrome")
		if chrome then
			pend[b] = nil -- (the mirror links are already gone, so these writes are heard by nobody)
			b.BackgroundTransparency = chrome.BackgroundTransparency
			local st, cst = b:FindFirstChildOfClass("UIStroke"), chrome:FindFirstChildOfClass("UIStroke")
			if st and cst then
				st.Color, st.Thickness, st.Transparency, st.Enabled = cst.Color, cst.Thickness, cst.Transparency, cst.Enabled
			end
			chrome:Destroy()
		end
		b:SetAttribute("KitBase", nil)
		b:SetAttribute("KitSet", nil)
		b:SetAttribute("KitScale", nil)
	end
	local function hitChrome(b)
		local st = b:FindFirstChildOfClass("UIStroke")
		if not (b.BackgroundTransparency < 1 or (st and st.Enabled)) then return end
		local chrome = new("Frame", { Name = "KitChrome", BackgroundColor3 = b.BackgroundColor3, BackgroundTransparency = b.BackgroundTransparency,
			Size = UDim2.fromScale(1, 1), ZIndex = b.ZIndex - 1 }, b)
		local corner = b:FindFirstChildOfClass("UICorner")
		if corner then corner:Clone().Parent = chrome end
		local cst = nil
		if st then
			cst = st:Clone()
			for k in pairs(cst:GetAttributes()) do cst:SetAttribute(k, nil) end
			cst.Parent = chrome
		end
		-- (B, 2026-12-01, mobile UI fix 2) the game's signals are deferred, so a guard flag is already cleared when the change
		-- signal runs: our own writes are counted instead (ownSet) and skipped when heard (ownHeard). Before, the mirror copied
		-- our own "transparent / no outline" back into KitChrome: the X lost its outline on phones and, after a desktop round
		-- trip, everywhere.
		local conns = {}
		table.insert(conns, b:GetPropertyChangedSignal("BackgroundColor3"):Connect(function() chrome.BackgroundColor3 = b.BackgroundColor3 end))
		table.insert(conns, b:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
			if ownHeard(b, "BackgroundTransparency") then return end
			chrome.BackgroundTransparency = b.BackgroundTransparency
			ownSet(b, b, "BackgroundTransparency", 1)
		end))
		if st and cst then
			for _, prop in ipairs({ "Color", "Thickness", "Transparency" }) do
				table.insert(conns, st:GetPropertyChangedSignal(prop):Connect(function() cst[prop] = st[prop] end))
			end
			table.insert(conns, st:GetPropertyChangedSignal("Enabled"):Connect(function()
				if ownHeard(b, "Enabled") then return end
				cst.Enabled = st.Enabled
				ownSet(b, st, "Enabled", false)
			end))
			ownSet(b, st, "Enabled", false)
		end
		ownSet(b, b, "BackgroundTransparency", 1)
		links[b] = conns
	end
	local function hitApply(b, base, ex, ey, s)
		local want = Vector2.new(base.X + ex, base.Y + ey)
		local set = b:GetAttribute("KitSet")
		if typeof(set) == "Vector2" and set == want and b:FindFirstChild("KitPad") then return end
		b.Size = UDim2.fromOffset(want.X, want.Y)
		b:SetAttribute("KitBase", base)
		b:SetAttribute("KitSet", want)
		b:SetAttribute("KitScale", s)
		-- (B, 2026-12-01, mobile UI fix 3) when the owner resizes the button later (TalentsWindow's UNLOCK, a tab paint) the
		-- old KitPad would squash the art (the A16 UNLOCK drew as a 6 px bar): start again at once from the new size
		if not sizeLink[b] then
			sizeLink[b] = b:GetPropertyChangedSignal("Size"):Connect(function()
				local ks = b:GetAttribute("KitSet")
				if typeof(ks) ~= "Vector2" then return end
				local z = b.Size
				if z.X.Scale == 0 and z.Y.Scale == 0 and z.X.Offset == ks.X and z.Y.Offset == ks.Y then return end
				local sc = b:GetAttribute("KitScale")
				hitClear(b, true)
				if typeof(sc) == "number" then Mob.button(b, Mob.on(), sc) end
			end)
		end
		local pad = b:FindFirstChild("KitPad") or new("UIPadding", { Name = "KitPad" }, b)
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0, ex / 2), UDim.new(0, ex / 2)
		pad.PaddingTop, pad.PaddingBottom = UDim.new(0, ey / 2), UDim.new(0, ey / 2)
		if not b:FindFirstChild("KitChrome") then hitChrome(b) end
	end
	-- a position in design px; a scale counts when the parent's size on that axis is an offset (B, 2026-12-01, mobile UI
	-- fix 3: the heist's settings rows place their buttons from the row's centre, y = 0.5 + offset, so before this the
	-- hit pass skipped them and MINUS / PLUS stayed 35 x 30 px on phones)
	local function axisPos(o, axis)
		local u = if axis == "X" then o.Position.X else o.Position.Y
		if u.Scale == 0 then return u.Offset end
		local par = o.Parent
		if not (par and par:IsA("GuiObject")) then return nil end
		local ps = if axis == "X" then par.Size.X else par.Size.Y
		if ps.Scale ~= 0 then return nil end
		return u.Scale * ps.Offset + u.Offset
	end
	-- how far the button may grow (total, per axis) before it reaches a neighbouring button; nil: its parent is a layout
	local function gapLimit(b, bw, bh, s)
		local p = b.Parent
		if not p or p:FindFirstChildOfClass("UIListLayout") or p:FindFirstChildOfClass("UIGridLayout") then return nil end
		local bx, by = axisPos(b, "X"), axisPos(b, "Y")
		if bx == nil or by == nil then return nil end
		local mx, my = math.huge, math.huge
		for _, o in ipairs(p:GetChildren()) do
			local ox, oy = nil, nil
			-- (B, 2026-12-01, mobile UI round 2 R2-K6) a hidden button of the same numbered family (Slot1..3, Size1..4: the owner shows and
			-- hides them later) still counts as a neighbour
			local family = o ~= b and o:IsA("GuiButton") and not o.Visible and (o.Name:gsub("%d+$", "")) == (b.Name:gsub("%d+$", "")) and o.Name:match("%d+$") ~= nil
			if o ~= b and o:IsA("GuiButton") and (o.Visible or family) and o.Size.X.Scale == 0 and o.Size.Y.Scale == 0 then
				ox, oy = axisPos(o, "X"), axisPos(o, "Y")
			end
			if ox and oy then
				local ob = o:GetAttribute("KitBase")
				local ow = if typeof(ob) == "Vector2" then ob.X else o.Size.X.Offset
				local oh = if typeof(ob) == "Vector2" then ob.Y else o.Size.Y.Offset
				if ow > 8 and oh > 8 then
					local ocx = ox + (0.5 - o.AnchorPoint.X) * ow
					local ocy = oy + (0.5 - o.AnchorPoint.Y) * oh
					local gx = math.abs(ocx - bx) - (bw + ow) / 2
					local gy = math.abs(ocy - by) - (bh + oh) / 2
					if gx < 0 and gy < 0 then
						-- (a twin in the very same place, like the ON / OFF switches, does not count: only one shows)
						if math.abs(ocx - bx) > 1 or math.abs(ocy - by) > 1 then mx, my = 0, 0 end
					elseif gy < 0 then
						-- (B, 2026-12-01, mobile UI round 2 R2-K1 R2-K6) a neighbour that is already big enough on this axis never grows
						-- into the gap, so this button may take all of it (it grows on both sides, so twice the gap) instead of half
						local still = ow >= math.ceil((TAP_MIN + 1) / s)
						mx = math.min(mx, if still then 2 * gx + 2 else gx + 2)
					elseif gx < 0 then
						local still = oh >= math.ceil((TAP_MIN + 1) / s)
						my = math.min(my, if still then 2 * gy + 2 else gy + 2)
					end
				end
			end
		end
		return mx, my
	end
	function Mob.button(b, on, s)
		local base0, set = b:GetAttribute("KitBase"), b:GetAttribute("KitSet")
		local mine = typeof(base0) == "Vector2" and typeof(set) == "Vector2" and b.Size.X.Offset == set.X and b.Size.Y.Offset == set.Y
		if typeof(base0) == "Vector2" and not mine then hitClear(b, true) end -- someone else resized it: that size is the new base
		if not on and not mine then return end
		local sz = b.Size
		local base = if mine then base0 else Vector2.new(sz.X.Offset, sz.Y.Offset)
		local ex, ey = 0, 0
		if on and s > 0.05 and sz.X.Scale == 0 and sz.Y.Scale == 0 and b.AnchorPoint == Vector2.new(0.5, 0.5) and base.X > 8 and base.Y > 8 and b.Name ~= "Modal" then
			local mx, my = gapLimit(b, base.X, base.Y, s)
			if mx ~= nil then
				-- (B, 2026-12-01, mobile UI round 2 R2-K6) aims at 45 px, not 44: START and the crew buttons measured 43.x px after
				-- the scale's rounding
				ex = math.min(math.max(0, math.ceil((TAP_MIN + 1) / s) - base.X), mx, TAP_CAP)
				ey = math.min(math.max(0, math.ceil((TAP_MIN + 1) / s) - base.Y), my, TAP_CAP)
				if ex < 2 then ex = 0 end
				if ey < 2 then ey = 0 end
			end
		end
		if ex == 0 and ey == 0 then
			if mine then hitClear(b) end
		else
			hitApply(b, base, ex, ey, s)
		end
	end

	-- (A, 2026-12-11) the "Create Game" layout (M.heistPlan) has no Size1..4 or Slot1..3 on the stage itself: this finds
	-- nothing there (its buttons are far enough apart, and the slots sit in the SAVES window).
	-- (B, 2026-12-01, mobile UI round 2 R2-K6) the heist pad's crew buttons (Size1..4, 14 design px apart) and save slots (Slot1..3) are
	-- spread a little on a phone, so that each can have a 45 px hit area without touching its neighbour's. The shadow and the
	-- glow move with their button. The desktop x is kept in the attribute KitHomeX and comes back when the screen is no longer one.
	function Mob.heist(gui, on)
		local root = gui:FindFirstChild("Root")
		local stage = root and root:FindFirstChild("Stage")
		if not stage then return end
		local function move(name, dx)
			local o = stage:FindFirstChild(name)
			if not (o and o:IsA("GuiObject")) then return end
			local home = o:GetAttribute("KitHomeX")
			if typeof(home) ~= "number" then
				if not on then return end
				home = o.Position.X.Offset
				o:SetAttribute("KitHomeX", home)
			end
			local want = if on then home + dx else home
			if o.Position.X.Offset ~= want then
				o.Position = UDim2.new(o.Position.X.Scale, want, o.Position.Y.Scale, o.Position.Y.Offset)
			end
			if not on then o:SetAttribute("KitHomeX", nil) end
		end
		for n = 1, 4 do
			local dx = (n - 1) * 12
			move("Size" .. n, dx); move("Size" .. n .. "Shadow", dx); move("GlowSize" .. n, dx)
		end
		for n = 1, 3 do
			local dx = 18 + (n - 1) * 4
			move("Slot" .. n, dx); move("Slot" .. n .. "Shadow", dx); move("GlowSlot" .. n, dx)
		end
	end

	function Mob.run(gui, force)
		local on = Mob.on()
		if not on and not gui:GetAttribute("KitMobile") then return end
		local root = gui:FindFirstChild("Root")
		if not root then return end
		if gui.Name == "WH_LobbyHeist" then Mob.heist(gui, on) end
		local list = gui:GetDescendants()
		if not force then
			local f = root:FindFirstChild("Fit")
			local key = string.format("%s|%.3f|%d", tostring(on), f and f:IsA("UIScale") and f.Scale or 1, #list)
			if gui:GetAttribute("KitKey") == key then return end
			gui:SetAttribute("KitKey", key)
		end
		gui:SetAttribute("KitMobile", if on then true else nil)
		-- the scale a thing is drawn at: the Fit scales of it and everything above it (Pop is 1 at rest)
		local memo = {}
		local function sc(o)
			if o == nil or o:IsA("LayerCollector") then return 1 end
			local m = memo[o]
			if m then return m end
			local f = o:FindFirstChild("Fit")
			local k = (if f and f:IsA("UIScale") then f.Scale else 1) * sc(o.Parent)
			memo[o] = k
			return k
		end
		for _, o in ipairs(list) do
			if o:IsA("TextButton") then Mob.button(o, on, sc(o)) end
			-- (B, 2026-12-01, mobile UI fix 2) a TextButton is a label only when it draws its own text
			if (o:IsA("TextLabel") or (o:IsA("TextButton") and o.Text ~= "")) and o.Name:sub(-4) ~= "Drop" then Mob.label(o, on, sc(o)) end
		end
	end
end
function M.mobileFit(gui, force) return Mob.run(gui, force) end

------------------------------------------------------------------ phone sizes (B, 2026-12-19, phone icons)
-- (B, 2026-12-19, phone icons) the user: the icons and windows of the lobby, the shop and the rest "risultano comunque troppo
-- grandi per mobile". On a phone (touch in use and a compact screen, Shared/Device) the screens named here draw smaller
-- than Device.hudScale() / Device.windowScale() give; every other screen, and PC, tablet and gamepad, keep their sizes.
--   PHONE_HUD (FitHeight regions): cap = the most the region is drawn at, k = its share of the scale. The lobby rail's
--     112 x 110 tiles draw 46 x 46 px; the heist rail's 49 x 48 (0.435, not lower: its wide SHOP tile is 76 tall and the
--     hit pass may grow it only 26 into the gap above UPGRADES, 102 x 0.435 = 44 px); stats, banner and PLAY about 3/4.
--   PHONE_WIN (windows): a share of the scale the window had before; then 8 px from every edge of the screen, under the
--     top bar when it reaches the bar's buttons, centred in the room it has.
--   PHONE_RAIL: a rail tile whose word (as drawn: its translation) runs past its column or into its neighbour's shows its
--     icon only, centred (measured at 11 px: IMPOSTAZIONI 70 px, MIGLIORAMENTI 80). PHONE_TABS: a window tab whose word
--     does not fit at 11 px shows a shorter word the game already has (PHONE_SHORT) or its icon only. Words there never
--     draw under 11 px. All of it comes back off a phone.
local PHONE_HUD = {
	WH_LobbyRail = { cap = 0.414 },
	UpgradeRail = { cap = 0.435 },
	WH_LobbyStats = { k = 0.8 },
	WH_LobbyTop = { k = 0.75 },
	WH_LobbyPlay = { k = 0.78 },
}
-- (B, 2026-12-19, phone icons 2; tester: no window may draw worse than before today's icon work) the Robux shop (its starter
-- pack line read "Presa automatica per", the NEW! tags "NOVI"), the Black Market and the skill tree (18 cut labels, its
-- tabs 32 px tall) are out of PHONE_WIN: drawn as before pass 1 again (the Robux shop keeps 8 px under it: PHONE_BOTTOM).
local PHONE_WIN = { WH_LobbySettings = 0.8, WH_GameSettings = 0.8, WH_Daily = 0.88, FolkUpgrade = 1 }
local PHONE_BOTTOM = { WH_LobbyRobux = 8 } -- (B, 2026-12-19, phone icons 2) px left under the window's frame and outline
local PHONE_TOGGLE = { WH_LobbySettings = true, WH_GameSettings = true } -- (B, 2026-12-19, phone icons 2) phoneToggles
local PHONE_RAIL = { WH_LobbyRail = true, UpgradeRail = true }
local PHONE_TABS = { WH_LobbyRobux = true, WH_LobbyShop = true, WH_LobbyTalents = true, FolkUpgrade = true }
local PHONE_SHORT = { ["SKILL TREE"] = "SKILLS" } -- (the lobby rail's word for it: ABILITA in Italian)
local PHONE_TEXT = 11
local function phoneNow()
	return Device ~= nil and Device.input() == "touch" and Device.compact()
end
-- the scale a label is drawn at (every Fit and Pop above it): its box's drawn height over its design height
local function drawnK(l, fallback)
	local h = l.Size.Y.Offset
	if l.Size.Y.Scale == 0 and h > 0 and l.AbsoluteSize.Y > 0 then return l.AbsoluteSize.Y / h end
	return fallback
end
-- a word Mob left under 11 px (Mob measures the English word's room) goes back to 11, in Mob's own records: Mob undoes it.
-- (Text draws at whole pixels, rounded down: 11.8 px draws as 11, 10.99 as 10.)
local function phoneFloor(l, s)
	if not (l:IsA("TextLabel") and not l.TextScaled) or s <= 0.05 then return end
	if l.TextSize * s >= PHONE_TEXT - 1e-6 then return end
	local fl = math.ceil(PHONE_TEXT / s - 1e-6)
	if typeof(l:GetAttribute("KitLTS")) ~= "number" then
		l:SetAttribute("KitLTS", l.TextSize)
		l:SetAttribute("KitLSY", l.Size.Y.Offset)
	end
	l.TextSize = fl
	l:SetAttribute("KitLSet", fl)
	local sy = l:GetAttribute("KitLSY")
	if typeof(sy) == "number" and not l.TextWrapped and l.Size.Y.Scale == 0 and l.AnchorPoint.Y == 0.5 then
		l.Size = UDim2.new(l.Size.X, UDim.new(0, math.max(sy, math.ceil(fl * 1.3))))
	end
end
-- a rail tile with its icon only (its word hidden, the icon in the middle of its face), or back as built
local function railIconOnly(t, l, on, w, h)
	if on == (t:GetAttribute("KitIconOnly") == true) then return end
	local icon = t:FindFirstChild("Icon")
	local drop = t:FindFirstChild(l.Name .. "Drop")
	l.Visible = not on
	if drop and drop:IsA("GuiObject") then drop.Visible = not on end
	if on then
		t:SetAttribute("KitIconOnly", true)
		if icon and icon:IsA("GuiObject") then
			t:SetAttribute("KitIconHome", icon.Position)
			local face = t:FindFirstChild("Face")
			local fh = if face and face:IsA("GuiObject") then face.Size.Y.Scale * h + face.Size.Y.Offset else h
			icon.Position = UDim2.fromOffset(math.floor(w / 2 + 0.5), math.floor(fh / 2 + 0.5))
		end
	else
		local home = t:GetAttribute("KitIconHome")
		if icon and icon:IsA("GuiObject") and typeof(home) == "UDim2" then icon.Position = home end
		t:SetAttribute("KitIconOnly", nil)
		t:SetAttribute("KitIconHome", nil)
	end
end
-- PHONE_RAIL, run after every fit of a rail (tiles in the Stage's px; the words as drawn)
local function phoneRail(gui, root)
	local stage = root:FindFirstChild("Stage")
	local fitS = root:FindFirstChild("Fit")
	if not (stage and fitS and fitS:IsA("UIScale")) then return end
	local on = phoneNow() and PHONE_RAIL[gui.Name] == true
	local s = fitS.Scale
	local step = root:GetAttribute("GridStep") -- (the lobby rail's pitch: a tile alone in its row still gets that column)
	step = if typeof(step) == "number" then step else 0
	local tiles = {}
	for _, t in ipairs(stage:GetChildren()) do
		local l = t:IsA("TextButton") and t:FindFirstChild("Label")
		if l and l:IsA("TextLabel") then
			local base = t:GetAttribute("KitBase")
			local w = if typeof(base) == "Vector2" then base.X else t.Size.X.Offset
			local h = if typeof(base) == "Vector2" then base.Y else t.Size.Y.Offset
			if on and t.Visible and s > 0.05 and t.Size.X.Scale == 0 and t.Size.Y.Scale == 0 and l.Position.X.Scale == 0 then
				local x0 = t.Position.X.Offset - t.AnchorPoint.X * w
				local y0 = t.Position.Y.Offset - t.AnchorPoint.Y * h
				table.insert(tiles, { t = t, l = l, x0 = x0, x1 = x0 + w, y0 = y0, y1 = y0 + h, w = w, h = h })
			else
				railIconOnly(t, l, false, w, h)
			end
		end
	end
	for _, a in ipairs(tiles) do
		phoneFloor(a.l, s)
		-- its column: halfway to the tile beside it in its row; with none on one side, as far as the other side's gap; with
		-- none at all, the rail's pitch (GridStep) or the tile itself
		local left, right = nil, nil
		for _, b in ipairs(tiles) do
			if b ~= a and math.min(a.y1, b.y1) - math.max(a.y0, b.y0) > math.min(a.h, b.h) / 2 then
				if b.x1 <= a.x0 + 1 then
					left = math.max(left or -math.huge, b.x1)
				elseif b.x0 >= a.x1 - 1 then
					right = math.min(right or math.huge, b.x0)
				end
			end
		end
		local gl = if left then a.x0 - left else nil
		local gr = if right then right - a.x1 else nil
		local g0 = math.max(0, step - a.w)
		local colL, colR = a.x0 - (gl or gr or g0) / 2, a.x1 + (gr or gl or g0) / 2
		local lw = a.l.TextBounds.X / drawnK(a.l, s)
		if lw > 0 then
			local lx0 = a.x0 + a.l.Position.X.Offset - a.l.AnchorPoint.X * lw
			railIconOnly(a.t, a.l, not (lx0 >= colL - 0.5 and lx0 + lw <= colR + 0.5), a.w, a.h)
		end
	end
end
-- a word's width at 11 screen px, as drawn (its translation): a hidden label right under the ScreenGui (no scale above it)
local function phoneProbe(gui, l, str)
	local p = gui:FindFirstChild("KitProbe")
	if not (p and p:IsA("TextLabel")) then
		p = new("TextLabel", { Name = "KitProbe", Visible = false, BackgroundTransparency = 1, TextSize = PHONE_TEXT, Size = UDim2.fromOffset(0, 0), Text = "" }, gui)
	end
	p.FontFace = l.FontFace
	p.TextSize = PHONE_TEXT
	p.Text = str
	return p.TextBounds.X
end
-- PHONE_TABS, run after every fit of a window: s = the window's Fit scale
local function phoneTabs(gui, root, s)
	local stage = root:FindFirstChild("Stage")
	if not stage then return end
	local on = phoneNow() and PHONE_TABS[gui.Name] == true and s > 0.05
	for _, t in ipairs(stage:GetChildren()) do
		local l = t:IsA("TextButton") and t.Name:sub(1, 3) == "Tab" and t:FindFirstChild("Label")
		if l and l:IsA("TextLabel") then
			local icon = t:FindFirstChild("Icon")
			local base = t:GetAttribute("KitBase")
			local w = if typeof(base) == "Vector2" then base.X else t.Size.X.Offset
			local orig = t:GetAttribute("KitTabText")
			if typeof(orig) ~= "string" then orig = l.Text end
			local had = t:GetAttribute("KitTabMode")
			local mode = nil -- nil: as built; "short": PHONE_SHORT's word; "icon": the icon only
			if on and orig ~= "" then
				-- the room: the tab right of where its word starts (or its middle part), and a fitted word's own box
				local room = if l.AnchorPoint.X == 0 then w - l.Position.X.Offset - 8 else w - 16
				if l.AutomaticSize == Enum.AutomaticSize.None and l.Size.X.Scale == 0 and l.Size.X.Offset > 8 then room = math.min(room, l.Size.X.Offset) end
				room *= s
				local px = if l.TextScaled then PHONE_TEXT else math.floor(math.max(l.TextSize, math.ceil(PHONE_TEXT / s - 1e-6)) * s + 1e-6) -- (the whole px it draws at)
				local w11 = phoneProbe(gui, l, orig)
				if w11 <= 0 then
					mode = had -- (not measured yet: as it is)
				elseif w11 * px / PHONE_TEXT <= room then
					mode = nil
				else
					local short = PHONE_SHORT[orig]
					local ws = if short then phoneProbe(gui, l, short) else 0
					mode = if ws > 0 and ws * px / PHONE_TEXT <= room then "short" else "icon"
				end
			end
			if mode ~= had then
				if had then -- back as built first
					l.Visible = true
					if had == "short" then l.Text = orig end
					local home = t:GetAttribute("KitTabIconHome")
					if icon and icon:IsA("GuiObject") and typeof(home) == "UDim2" then icon.Position = home end
					t:SetAttribute("KitTabText", nil)
					t:SetAttribute("KitTabIconHome", nil)
				end
				if mode == "short" then
					t:SetAttribute("KitTabText", orig)
					l.Text = PHONE_SHORT[orig]
				elseif mode == "icon" then
					l.Visible = false
					if icon and icon:IsA("GuiObject") then
						t:SetAttribute("KitTabIconHome", icon.Position)
						icon.Position = UDim2.new(0, math.floor(w / 2 + 0.5), icon.Position.Y.Scale, icon.Position.Y.Offset)
					end
				end
				t:SetAttribute("KitTabMode", mode)
			end
			-- the word that shows draws at 11 px at least (a fitted, scaled word: its box gets the height for it)
			local sy = t:GetAttribute("KitTabLSY")
			if on and mode ~= "icon" then
				if l.TextScaled then
					if typeof(sy) ~= "number" then
						sy = l.Size.Y.Offset
						t:SetAttribute("KitTabLSY", sy)
					end
					local want = math.max(sy, math.ceil((PHONE_TEXT + 1) / s))
					if l.Size.Y.Offset ~= want then l.Size = UDim2.new(l.Size.X, UDim.new(0, want)) end
				else
					phoneFloor(l, s)
				end
			elseif typeof(sy) == "number" then
				l.Size = UDim2.new(l.Size.X, UDim.new(0, sy))
				t:SetAttribute("KitTabLSY", nil)
			end
		end
	end
end
-- the Black Market's cards: the TOOL / WEAPON / BAG tag (KindTag, built for the English word) hugs its word on a phone
local function phoneTags(gui, root, s)
	local stage = root:FindFirstChild("Stage")
	if not stage then return end
	local on = phoneNow() and gui.Name == "WH_LobbyShop" and s > 0.05
	for _, card in ipairs(stage:GetChildren()) do
		local kt = card:FindFirstChild("KindTag")
		local k = kt and kt:FindFirstChild("Kind")
		if kt and kt:IsA("GuiObject") and k and k:IsA("TextLabel") and kt.Size.X.Scale == 0 then
			local w0 = kt:GetAttribute("KitTagW")
			if on then
				phoneFloor(k, s)
				local lw = k.TextBounds.X / drawnK(k, s)
				if lw > 0 then
					if typeof(w0) ~= "number" then
						w0 = kt.Size.X.Offset
						kt:SetAttribute("KitTagW", w0)
						kt:SetAttribute("KitTagX", k.Position.X.Offset)
					end
					local want = math.max(w0, math.ceil(lw + 24))
					if kt.Size.X.Offset ~= want then
						kt.Size = UDim2.new(0, want, kt.Size.Y.Scale, kt.Size.Y.Offset)
						k.Position = UDim2.new(k.Position.X.Scale, want / 2, k.Position.Y.Scale, k.Position.Y.Offset)
					end
				end
			elseif typeof(w0) == "number" then
				kt.Size = UDim2.new(0, w0, kt.Size.Y.Scale, kt.Size.Y.Offset)
				local x0 = kt:GetAttribute("KitTagX")
				if typeof(x0) == "number" then k.Position = UDim2.new(k.Position.X.Scale, x0, k.Position.Y.Scale, k.Position.Y.Offset) end
				kt:SetAttribute("KitTagW", nil)
				kt:SetAttribute("KitTagX", nil)
			end
		end
	end
end

------------------------------------------------------------------ phone sizes, pass 2 (B, 2026-12-19, phone icons 2)
-- (B, 2026-12-19, phone icons 2) the tester after pass 1: a window must never draw worse than before today's icon work (it
-- may only be smaller where every word still fits whole). The Robux shop, the Black Market and the skill tree are drawn
-- as before pass 1 again (PHONE_WIN, PHONE_BOTTOM in fit); the rest is here. All of it on a phone only (touch and a
-- compact screen), back as built off one:
--   phoneToggles: a settings switch's word as drawn (its translation: SPENTO, ACCESO) beside its knob, never under it.
--   phoneUpgrade: the upgrade window's BEST UPGRADE! ribbon (HUD's) as wide as its word, on its row's bottom edge; a row's
--     title never runs under the value column (smaller, down to 11 px, else in two lines).
--   phoneChips: the skill tree's state chips (LOCKED, MAX, EQUIPPED, FREE) give their word the chip's whole height.
--   phoneNext: the lobby's NEXT lines (MainMenu/LobbyHud) at 11 px, in two lines where the room is short; the plate and
--     the block grow down with them (RetentionClient and PassAdvisor read them as drawn).
-- a word's lines at 11 px in w px, as drawn (its translation), and one line's height
local function phoneLines(gui, l, str, w)
	phoneProbe(gui, l, str)
	local p = gui:FindFirstChild("KitProbe")
	p.TextWrapped = true
	p.Size = UDim2.fromOffset(math.max(1, math.floor(w)), 1000)
	local h = p.TextBounds.Y
	p.Text = "A"
	local one = p.TextBounds.Y
	p.TextWrapped = false
	p.Size = UDim2.fromOffset(0, 0)
	p.Text = ""
	if one <= 0 then return 1, PHONE_TEXT end
	return math.max(1, math.floor(h / one + 0.5)), one
end
-- the On / Off switches of a settings row (M.settingsRows): the pill grows to the left (its right end stays) until the
-- word fits between the knob and the far end, never into the row's own label
local function phoneToggles(gui, root, s)
	local on = phoneNow() and s > 0.05
	for _, off in ipairs(gui:GetDescendants()) do
		local row = off.Parent
		local onB = if off.Name == "Off" and off:IsA("TextButton") and row then row:FindFirstChild("On") else nil
		local k1, k2 = onB and onB:FindFirstChild("Knob"), off:FindFirstChild("Knob")
		local l1, l2 = onB and onB:FindFirstChild("Label"), off:FindFirstChild("Label")
		if onB and onB:IsA("TextButton") and k1 and k1:IsA("GuiObject") and k2 and k2:IsA("GuiObject")
			and l1 and l1:IsA("TextLabel") and l2 and l2:IsA("TextLabel") then
			local had = typeof(off:GetAttribute("KitTglW")) == "number"
			if had or on then
				if not had then
					for _, b in ipairs({ onB, off }) do
						local base = b:GetAttribute("KitBase")
						b:SetAttribute("KitTglW", if typeof(base) == "Vector2" then base.X else b.Size.X.Offset)
						b:SetAttribute("KitTglX", b.Position.X.Offset)
						b:SetAttribute("KitTglLX", (b:FindFirstChild("Label") :: TextLabel).Position.X.Offset)
					end
					onB:SetAttribute("KitTglKX", k1.Position.X.Offset)
				end
				local w0 = off:GetAttribute("KitTglW")
				local kr = w0 - onB:GetAttribute("KitTglKX") -- the On knob's left, from the right end (44)
				local kl = k2.Position.X.Offset + k2.Size.X.Offset -- the Off knob's right (43)
				local want = w0
				if on then
					local w1 = l1.TextBounds.X / drawnK(l1, s) + 6 -- (+6: the outline and a little air)
					local w2 = l2.TextBounds.X / drawnK(l2, s) + 6
					want = math.max(w0, math.ceil(kl + 2 + w2 + 6), math.ceil(6 + w1 + 2 + kr))
					local lab = row:FindFirstChild("Label")
					if lab and lab:IsA("TextLabel") and lab.Visible and lab.Position.X.Scale == 0 then
						local labR = lab.Position.X.Offset + (1 - lab.AnchorPoint.X) * lab.TextBounds.X / drawnK(lab, s)
						local right = off:GetAttribute("KitTglX") + (1 - off.AnchorPoint.X) * w0
						want = math.min(want, math.max(w0, math.floor(right - labR - 12)))
					end
				end
				for _, b in ipairs({ onB, off }) do
					local bw0, bx0 = b:GetAttribute("KitTglW"), b:GetAttribute("KitTglX")
					local base = b:GetAttribute("KitBase")
					local cw = if typeof(base) == "Vector2" then base.X else b.Size.X.Offset
					local ch = if typeof(base) == "Vector2" then base.Y else b.Size.Y.Offset
					local x = bx0 + (1 - b.AnchorPoint.X) * (bw0 - want)
					-- (the kit's hit pass starts again from the new size: Mob, sizeLink)
					if cw ~= want then b.Size = UDim2.new(0, want, b.Size.Y.Scale, ch) end
					if b.Position.X.Offset ~= x then b.Position = UDim2.new(b.Position.X.Scale, x, b.Position.Y.Scale, b.Position.Y.Offset) end
					local l = b:FindFirstChild("Label") :: TextLabel
					local lx = if want == bw0 then b:GetAttribute("KitTglLX")
						elseif b == off then (kl + 2 + want - 6) / 2
						else (6 + want - kr - 2) / 2
					if l.Position.X.Offset ~= lx then l.Position = UDim2.new(l.Position.X.Scale, lx, l.Position.Y.Scale, l.Position.Y.Offset) end
				end
				local kx = if want == w0 then onB:GetAttribute("KitTglKX") else want - kr
				if k1.Position.X.Offset ~= kx then k1.Position = UDim2.new(k1.Position.X.Scale, kx, k1.Position.Y.Scale, k1.Position.Y.Offset) end
				if not on then
					for _, b in ipairs({ onB, off }) do
						for _, a in ipairs({ "KitTglW", "KitTglX", "KitTglLX", "KitTglKX" }) do b:SetAttribute(a, nil) end
					end
				end
			end
		end
	end
end
-- an upgrade row's title (left anchored, its box hugging its word) and the value column right of it: the room is up to
-- the first thing that shows on the title's line (ValueFrom, Value, the arrow, BUY), less 10
local function phoneTitle(gui, row, s, on)
	local t = row:FindFirstChild("Title")
	if not (t and t:IsA("TextLabel") and t.Position.X.Scale == 0 and t.AnchorPoint.X == 0) then return end
	-- first undo this function's own last change (two lines, a smaller size), so the title is measured as the kit and Mob
	-- (its 11 px floor) left it; Mob's own records (KitLTS, KitLSet) are never touched here
	if t:GetAttribute("KitTtlWrap") == true then
		t.TextWrapped = false
		local au = t:GetAttribute("KitTtlAuto")
		if typeof(au) == "string" then t.AutomaticSize = Enum.AutomaticSize[au] end
		local sz, ps = t:GetAttribute("KitTtlSize"), t:GetAttribute("KitTtlPos")
		if typeof(sz) == "UDim2" then t.Size = sz end
		if typeof(ps) == "UDim2" then t.Position = ps end
		local al = t:GetAttribute("KitTtlAlign")
		if typeof(al) == "string" then t.TextXAlignment = Enum.TextXAlignment[al] end
		for _, a in ipairs({ "KitTtlWrap", "KitTtlAuto", "KitTtlSize", "KitTtlPos", "KitTtlAlign" }) do t:SetAttribute(a, nil) end
	end
	local dsc = row:FindFirstChild("Desc")
	local dy = dsc and dsc:GetAttribute("KitTtlDescY")
	if typeof(dy) == "number" then
		dsc.Position = UDim2.new(dsc.Position.X.Scale, dsc.Position.X.Offset, dsc.Position.Y.Scale, dy)
		dsc:SetAttribute("KitTtlDescY", nil)
	end
	local set = t:GetAttribute("KitTtlSet")
	if typeof(set) == "number" then
		local base = t:GetAttribute("KitTtlBase")
		if t.TextSize == set and typeof(base) == "number" then t.TextSize = base end
		t:SetAttribute("KitTtlSet", nil)
		t:SetAttribute("KitTtlBase", nil)
	end
	if not on then return end
	local ts0 = t.TextSize
	local k = row.AbsoluteSize.Y / math.max(row.Size.Y.Offset, 1)
	local x0 = t.Position.X.Offset
	local colL = math.huge
	if k > 0 then
		for _, o in ipairs(row:GetChildren()) do
			if o ~= t and o:IsA("GuiObject") and o.Visible and o.Name ~= "Desc" and o.Name ~= "Face" and o.Name ~= "Icon"
				and o.Name:sub(1, 4) ~= "Best" and not (o:IsA("TextLabel") and o.Text == "") and o.AbsoluteSize.X > 0 then
				local ox = (o.AbsolutePosition.X - row.AbsolutePosition.X) / k
				local oy0 = (o.AbsolutePosition.Y - row.AbsolutePosition.Y) / k
				local oy1 = oy0 + o.AbsoluteSize.Y / k
				if ox > x0 + 20 and oy1 > 12 and oy0 < 44 then colL = math.min(colL, ox) end
			end
		end
	end
	local room = colL - x0 - 10
	local w11 = phoneProbe(gui, t, t.Text)
	if not (room < math.huge and w11 > 0 and w11 * ts0 / PHONE_TEXT > room) then return end
	local fl = math.ceil(PHONE_TEXT / s - 1e-6)
	local ts = math.min(ts0, math.max(fl, math.floor(room * PHONE_TEXT / w11)))
	local wrap = w11 * ts / PHONE_TEXT > room
	if wrap then ts = math.min(ts0, fl) end
	if ts ~= ts0 then
		t:SetAttribute("KitTtlBase", ts0)
		t:SetAttribute("KitTtlSet", ts)
		t.TextSize = ts
	end
	if wrap then
		-- two lines (or more) at the floor, above the description's words
		local n, one = phoneLines(gui, t, t.Text, room * PHONE_TEXT / ts)
		local h = math.ceil(n * one * ts / PHONE_TEXT) + 2
		local pos0 = t.Position
		local cy = pos0.Y.Offset
		local desc = row:FindFirstChild("Desc")
		if desc and desc:IsA("TextLabel") and desc.Visible and k > 0 and t.AnchorPoint.Y == 0.5 then
			local dTop = (desc.AbsolutePosition.Y - row.AbsolutePosition.Y + (desc.AbsoluteSize.Y - desc.TextBounds.Y) / 2) / k
			cy = math.max(h / 2 + 1, math.min(cy, dTop - 1 - h / 2))
			-- (the lines' bottom under the description's top: the description steps down that far and 2 more, 6 at most)
			local over = cy + n * one * ts / PHONE_TEXT / 2 + 2 - dTop
			if over > 0 and desc.Position.Y.Scale == 0 then
				desc:SetAttribute("KitTtlDescY", desc.Position.Y.Offset)
				desc.Position = UDim2.new(desc.Position.X.Scale, desc.Position.X.Offset, 0, desc.Position.Y.Offset + math.min(6, math.ceil(over)))
			end
		end
		t:SetAttribute("KitTtlWrap", true)
		t:SetAttribute("KitTtlAuto", t.AutomaticSize.Name)
		t:SetAttribute("KitTtlSize", t.Size)
		t:SetAttribute("KitTtlPos", pos0)
		t:SetAttribute("KitTtlAlign", t.TextXAlignment.Name)
		t.TextXAlignment = Enum.TextXAlignment.Left -- (its box is the whole room now: the lines start where the title did)
		t.TextWrapped = true
		t.AutomaticSize = Enum.AutomaticSize.None
		t.Size = UDim2.fromOffset(math.floor(room), h)
		t.Position = UDim2.new(pos0.X.Scale, pos0.X.Offset, pos0.Y.Scale, cy)
	end
end
-- (B, 2026-12-19, phone icons 3) an upgrade row's description and its "now -> next" values on a phone: the description
-- stays left of the level track (a longer one wraps to 2 lines) and the values stay clear of BUY (they shrink, 11 px at
-- least). TextScaled fits the drawn (translated) words. Each pass first puts back what the last one changed, before
-- phoneTitle runs, so phoneTitle always sees the row as built.
local ROWFIT_ATTRS = { "KitRfSize", "KitRfPos", "KitRfAuto", "KitRfScaled", "KitRfWrap", "KitRfAlignX", "KitRfAlignY", "KitRfText", "KitRfTextSet" }
-- the words as drawn (TextBounds and AutomaticSize measure the English source): the player's translator, once ready
local rfTranslator, rfAsked = nil, false
local function rfTr(inst, text)
	if not rfTranslator and not rfAsked and game:GetService("RunService"):IsClient() then
		rfAsked = true
		task.spawn(function()
			local ok, t = pcall(function()
				return game:GetService("LocalizationService"):GetTranslatorForPlayerAsync(game:GetService("Players").LocalPlayer)
			end)
			if ok then rfTranslator = t end
		end)
	end
	if rfTranslator and inst.AutoLocalize then
		local ok, s = pcall(function() return rfTranslator:Translate(inst, text) end)
		if ok and typeof(s) == "string" and s ~= "" then return s end
	end
	return text
end
local function rowFitUndo(row)
	local ar = row:FindFirstChild("Arrow")
	if ar and ar:IsA("GuiObject") and typeof(ar:GetAttribute("KitRfPos")) == "UDim2" then
		ar.Position = ar:GetAttribute("KitRfPos")
		ar:SetAttribute("KitRfPos", nil)
	end
	for _, n in ipairs({ "Desc", "ValueFrom", "ValueTo" }) do
		local l = row:FindFirstChild(n)
		if l and l:IsA("TextLabel") and typeof(l:GetAttribute("KitRfSize")) == "UDim2" then
			-- (its words: back only if nobody wrote new ones since: setUpgradeRow writes them, then calls this)
			if typeof(l:GetAttribute("KitRfText")) == "string" and l.Text == l:GetAttribute("KitRfTextSet") then
				l.Text = l:GetAttribute("KitRfText")
			end
			l.Size = l:GetAttribute("KitRfSize")
			l.Position = l:GetAttribute("KitRfPos")
			l.AutomaticSize = Enum.AutomaticSize[l:GetAttribute("KitRfAuto")]
			l.TextScaled = l:GetAttribute("KitRfScaled") == true
			l.TextWrapped = l:GetAttribute("KitRfWrap") == true
			l.TextXAlignment = Enum.TextXAlignment[l:GetAttribute("KitRfAlignX")]
			l.TextYAlignment = Enum.TextYAlignment[l:GetAttribute("KitRfAlignY")]
			local c = l:FindFirstChild("KitRfCons")
			if c then c:Destroy() end
			for _, a in ipairs(ROWFIT_ATTRS) do l:SetAttribute(a, nil) end
		end
	end
end
local function rowFitSet(l, size, pos, alignX, alignY, wrap, maxPx)
	l:SetAttribute("KitRfSize", l.Size)
	l:SetAttribute("KitRfPos", l.Position)
	l:SetAttribute("KitRfAuto", l.AutomaticSize.Name)
	l:SetAttribute("KitRfScaled", l.TextScaled)
	l:SetAttribute("KitRfWrap", l.TextWrapped)
	l:SetAttribute("KitRfAlignX", l.TextXAlignment.Name)
	l:SetAttribute("KitRfAlignY", l.TextYAlignment.Name)
	local c = Instance.new("UITextSizeConstraint")
	c.Name = "KitRfCons"
	c.MinTextSize = PHONE_TEXT -- (screen px: the constraint does not follow the window's UIScale)
	c.MaxTextSize = math.max(PHONE_TEXT, maxPx)
	c.Parent = l
	l.AutomaticSize = Enum.AutomaticSize.None
	l.Size = size
	l.Position = pos
	l.TextXAlignment = alignX
	l.TextYAlignment = alignY
	l.TextScaled = true
	l.TextWrapped = wrap -- (after TextScaled, which turns wrapping on)
end
local function rowFit(gui, row, s, on)
	if not (on and s > 0.05) then return end
	local face = row:FindFirstChild("Face")
	local fh = if face and face:IsA("GuiObject") and face.Size.Y.Scale == 0 then face.Size.Y.Offset else 102
	local track, buy = row:FindFirstChild("Track"), row:FindFirstChild("Buy")
	local desc = row:FindFirstChild("Desc")
	if desc and desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" and track and track:IsA("GuiObject") and track.Visible
		and desc.AnchorPoint.X == 0 and desc.Size.Y.Scale == 0 and desc.Position.X.Scale == 0 and desc.Position.Y.Scale == 0
		and track.Position.X.Scale == 0 and not desc:FindFirstChildOfClass("UITextSizeConstraint") then
		local x0 = desc.Position.X.Offset
		local room = track.Position.X.Offset - 10 - x0
		local h0 = desc.Size.Y.Offset
		local top = desc.Position.Y.Offset - desc.AnchorPoint.Y * h0
		local h2 = math.min(math.ceil(desc.TextSize * 2.5), fh - 4 - top) -- (room for 2 lines, inside the row's face)
		if room > 40 and h2 >= h0 then
			rowFitSet(desc, UDim2.fromOffset(room, h2), UDim2.new(0, x0, 0, top + desc.AnchorPoint.Y * h2),
				Enum.TextXAlignment.Left, Enum.TextYAlignment.Top, true, math.floor(desc.TextSize * s + 1e-6))
		end
	end
	local vf, vt, ar = row:FindFirstChild("ValueFrom"), row:FindFirstChild("ValueTo"), row:FindFirstChild("Arrow")
	local title = row:FindFirstChild("Title")
	if vf and vt and vf:IsA("TextLabel") and vt:IsA("TextLabel") and vt.Visible and vf.Visible and buy and buy:IsA("GuiObject") and buy.Visible
		and ar and ar:IsA("GuiObject") and ar.Position.X.Scale == 0
		and vf.AnchorPoint.X == 1 and vt.AnchorPoint.X == 0 and vf.Size.Y.Scale == 0 and vt.Size.Y.Scale == 0
		and vf.Position.X.Scale == 0 and vt.Position.X.Scale == 0 and buy.Position.X.Scale == 0 and buy.Size.X.Scale == 0
		and not vf:FindFirstChildOfClass("UITextSizeConstraint") and not vt:FindFirstChildOfClass("UITextSizeConstraint") then
		-- "8 STUDS > 10 STUDS": the unit once, after the new value ("8 > 10 montanti")
		local a, b = vf.Text, vt.Text
		local na, ua = a:match("^(%S*%d%S*)%s+(.+)$")
		local _, ub = b:match("^(%S*%d%S*)%s+(.+)$")
		local aShow = if na and ua and ua == ub then na else a
		-- widths at the 11 px floor, in the row's units (s), of the words as drawn
		local wTo = phoneProbe(gui, vt, rfTr(vt, b)) / s
		local wFrom = phoneProbe(gui, vf, rfTr(vf, aShow)) / s
		local wall = buy.Position.X.Offset - buy.AnchorPoint.X * buy.Size.X.Offset - 6
		local room = wall - vt.Position.X.Offset
		-- the group steps left when the new value needs it, not into the title (10 clear of its drawn words)
		local tRight = 0
		if title and title:IsA("TextLabel") and title.Visible and title.Position.X.Scale == 0 and title.AnchorPoint.X == 0 then
			local tpx = if title.TextScaled then PHONE_TEXT else title.TextSize * s
			local tw = phoneProbe(gui, title, rfTr(title, title.Text)) * tpx / PHONE_TEXT / s
			if title.TextWrapped and title.Size.X.Scale == 0 then tw = math.min(tw, title.Size.X.Offset) end
			tRight = title.Position.X.Offset + tw
		end
		local dMax = math.max(0, math.floor(vf.Position.X.Offset - wFrom - 10 - tRight))
		local maxPx = math.floor(vt.TextSize * s + 1e-6)
		local d = math.clamp(math.ceil(wTo * maxPx / PHONE_TEXT + 2 - room), 0, math.min(40, dMax))
		-- (both values at one size: the one the new value fits at, 11 px at least)
		local px = if wTo > 0 then math.max(PHONE_TEXT, math.min(maxPx, math.floor((room + d - 2) / wTo * PHONE_TEXT))) else maxPx
		if room + d > 30 then
			if aShow ~= a then
				vf:SetAttribute("KitRfText", a)
				vf:SetAttribute("KitRfTextSet", aShow)
				vf.Text = aShow
			end
			if d > 0 then
				ar:SetAttribute("KitRfPos", ar.Position)
				ar.Position = ar.Position - UDim2.fromOffset(d, 0)
			end
			local vtPos, vfPos = vt.Position - UDim2.fromOffset(d, 0), vf.Position - UDim2.fromOffset(d, 0)
			local fromRoom = math.max(wFrom + 2, vfPos.X.Offset - 10 - tRight)
			rowFitSet(vt, UDim2.fromOffset(math.floor(room + d), vt.Size.Y.Offset), vtPos, Enum.TextXAlignment.Left, Enum.TextYAlignment.Center, false, px)
			rowFitSet(vf, UDim2.fromOffset(math.floor(fromRoom), vf.Size.Y.Offset), vfPos, Enum.TextXAlignment.Right, Enum.TextYAlignment.Center, false, math.min(px, math.floor(vf.TextSize * s + 1e-6)))
		end
	end
end
-- HUD's BEST UPGRADE! ribbon (one, moved to the pick's row): its word at 11 px at least and the ribbon as wide as the
-- word (inside its row), on the row's bottom edge as HUD puts it on the list's top row (on the top edge the wider ribbon
-- covered the title)
local function phoneRibbon(gui, s)
	local rib = gui:FindFirstChild("BestRibbon", true)
	local l = rib and rib:FindFirstChild("Label")
	if not (rib and rib:IsA("GuiObject") and l and l:IsA("TextLabel")) then return end
	local row = rib.Parent
	local on = phoneNow() and s > 0.05 and row ~= nil and row:IsA("GuiObject") and row.Size.X.Scale == 0
	local had = typeof(rib:GetAttribute("KitRibW")) == "number"
	if not had and not on then return end
	if not had then
		rib:SetAttribute("KitRibW", rib.Size.X.Offset)
		rib:SetAttribute("KitRibLW", l.Size.X.Offset)
	end
	local w0, lw0 = rib:GetAttribute("KitRibW"), rib:GetAttribute("KitRibLW")
	local w, lw = w0, lw0
	if on then
		phoneFloor(l, s)
		local lx = l.Position.X.Offset
		local tw = math.ceil(l.TextBounds.X / drawnK(l, s)) + 10
		w = math.min(math.max(w0, lx + tw + 6), (row :: GuiObject).Size.X.Offset - rib.Position.X.Offset - 8)
		lw = math.max(lw0, w - lx - 6)
		local face = (row :: Instance):FindFirstChild("Face")
		local fy = if face and face:IsA("GuiObject") and face.Size.Y.Scale == 0 then face.Size.Y.Offset else 102
		if rib.Position.Y.Offset ~= fy then
			rib:SetAttribute("KitRibY", rib.Position.Y.Offset)
			rib.Position = UDim2.new(rib.Position.X.Scale, rib.Position.X.Offset, rib.Position.Y.Scale, fy)
		end
	else
		local y0 = rib:GetAttribute("KitRibY")
		if typeof(y0) == "number" then rib.Position = UDim2.new(rib.Position.X.Scale, rib.Position.X.Offset, rib.Position.Y.Scale, y0) end
		for _, a in ipairs({ "KitRibW", "KitRibLW", "KitRibY" }) do rib:SetAttribute(a, nil) end
	end
	if rib.Size.X.Offset ~= w then rib.Size = UDim2.new(0, w, rib.Size.Y.Scale, rib.Size.Y.Offset) end
	if l.Size.X.Offset ~= lw then l.Size = UDim2.new(0, lw, l.Size.Y.Scale, l.Size.Y.Offset) end
end
local upgradeHooked = setmetatable({}, { __mode = "k" })
local function phoneUpgrade(gui, root, s)
	if gui:GetAttribute("UpgradeV2") then return end -- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) the v2 window (HUD/UpgradeHub) is drawn for phones as built
	if not upgradeHooked[gui] then
		upgradeHooked[gui] = true
		-- HUD moves the ribbon to another row (a new pick, a tab): placed again once HUD has put it there
		gui.DescendantAdded:Connect(function(d)
			if d.Name == "BestRibbon" then
				task.defer(function()
					local f = root:FindFirstChild("Fit")
					pcall(phoneRibbon, gui, if f and f:IsA("UIScale") then f.Scale else 1)
				end)
			end
		end)
	end
	local on = phoneNow() and s > 0.05
	pcall(phoneRibbon, gui, s)
	local stage = root:FindFirstChild("Stage")
	for _, sec in ipairs(if stage then stage:GetChildren() else {}) do
		if sec:IsA("ScrollingFrame") and sec.Name:sub(1, 3) == "Sec" then
			for _, row in ipairs(sec:GetChildren()) do
				if row:IsA("GuiObject") and row.Name:sub(1, 3) == "Row" then
					pcall(rowFitUndo, row) -- (B, 2026-12-19, phone icons 3)
					pcall(phoneTitle, gui, row, s, on)
					pcall(rowFit, gui, row, s, on)
				end
			end
		end
	end
end
-- (M.setUpgradeRow: a row's words changed)
function M.phoneUpgradeRow(gui, row)
	if gui:GetAttribute("UpgradeV2") then return end -- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) (as phoneUpgrade)
	local root = gui:FindFirstChild("Root")
	local f = root and root:FindFirstChild("Fit")
	if not (f and f:IsA("UIScale")) then return end
	pcall(rowFitUndo, row) -- (B, 2026-12-19, phone icons 3)
	phoneTitle(gui, row, f.Scale, phoneNow() and f.Scale > 0.05)
	pcall(rowFit, gui, row, f.Scale, phoneNow() and f.Scale > 0.05)
end
-- the skill tree's chips (talentChip: a 26 tall chip, its word in a 17 tall box, TextScaled from 8 px): the word gets
-- the chip's whole height (at the tree's 0.453 on a 780 x 360 phone the box was 7.7 px for 8 px words)
local function phoneChips(gui, root, s)
	local on = phoneNow() and s > 0.05
	for _, c in ipairs(gui:GetDescendants()) do
		local l = if c.Name == "Chip" and c:IsA("GuiObject") and c.Size.Y.Scale == 0 then c:FindFirstChild("Label") else nil
		if l and l:IsA("TextLabel") and l.TextScaled and l.Size.Y.Scale == 0 and l.AnchorPoint.Y == 0.5 then
			local h0, y0 = l:GetAttribute("KitChipH"), l:GetAttribute("KitChipY")
			local h, y = h0, y0
			if on then
				if typeof(h0) ~= "number" then
					l:SetAttribute("KitChipH", l.Size.Y.Offset)
					l:SetAttribute("KitChipY", l.Position.Y.Offset)
				end
				h, y = c.Size.Y.Offset, c.Size.Y.Offset / 2
			elseif typeof(h0) == "number" then
				l:SetAttribute("KitChipH", nil)
				l:SetAttribute("KitChipY", nil)
			else
				h = nil
			end
			if h then
				if l.Size.Y.Offset ~= h then l.Size = UDim2.new(l.Size.X.Scale, l.Size.X.Offset, 0, h) end
				if l.Position.Y.Offset ~= y then l.Position = UDim2.new(l.Position.X.Scale, l.Position.X.Offset, l.Position.Y.Scale, y) end
			end
		end
	end
end
-- the Robux shop's cards: a NEW! tag (Tag, its Text) and a card's line (Line<i>, its Text), both TextScaled down to 8 px,
-- get as wide as their word at that smallest size and 15% more (a longer translation), up to what is right of them on the
-- card (another line, BUY, the soon plate) less 8; the tag stays centred on its word (at 0.436 on a 780 x 360 phone the
-- tag read "NOVI", the starter pack's first line had 2% to spare)
local function probeAt(gui, l, size)
	phoneProbe(gui, l, l.Text)
	local p = gui:FindFirstChild("KitProbe")
	p.TextSize = size
	local w = p.TextBounds.X
	p.TextSize = PHONE_TEXT
	p.Text = ""
	return w
end
local ROBUX_WALL = { Buy = true, Soon = true }
local function robuxGrow(gui, o, t, s, on)
	local card = o.Parent
	if not (card and card:IsA("GuiObject") and o.Size.X.Scale == 0 and t.Size.X.Scale == 0) then return end
	local set = o:GetAttribute("KitRbSet")
	if typeof(set) == "number" and o.Size.X.Offset ~= set then
		-- (its owner sized it again: that is the size as built now)
		for _, a in ipairs({ "KitRbW", "KitRbTW", "KitRbTX", "KitRbSet" }) do o:SetAttribute(a, nil) end
	end
	local had = typeof(o:GetAttribute("KitRbW")) == "number"
	if not had and not on then return end
	if not had then
		o:SetAttribute("KitRbW", o.Size.X.Offset)
		o:SetAttribute("KitRbTW", t.Size.X.Offset)
		o:SetAttribute("KitRbTX", t.Position.X.Offset)
	end
	local w0, tw0, tx0 = o:GetAttribute("KitRbW"), o:GetAttribute("KitRbTW"), o:GetAttribute("KitRbTX")
	local add = 0
	local shown = t.Visible
	local p = o
	while shown and p and p ~= gui do
		if p:IsA("GuiObject") and not p.Visible then shown = false end
		p = p.Parent
	end
	if on and shown and t.Text ~= "" then
		-- (the fit's scale, not the drawn one: the window pops in, its words measured as they end)
		local c = t:FindFirstChildOfClass("UITextSizeConstraint")
		local need = probeAt(gui, t, if c then c.MinTextSize else 8) * 1.15 / s
		add = math.max(0, math.ceil(need - tw0))
		if add > 0 then
			local left = o.Position.X.Offset - o.AnchorPoint.X * w0
			local top = o.Position.Y.Offset - o.AnchorPoint.Y * o.Size.Y.Offset
			local bot = top + o.Size.Y.Offset
			local wall = card.Size.X.Offset - 8
			for _, w in ipairs(card:GetChildren()) do
				if w ~= o and w:IsA("GuiObject") and w.Visible and w.Size.X.Scale == 0 and (ROBUX_WALL[w.Name] or w.Name:match("^Line%d") or w.Name == "Tag") then
					local wl = w.Position.X.Offset - w.AnchorPoint.X * w.Size.X.Offset
					local wt = w.Position.Y.Offset - w.AnchorPoint.Y * w.Size.Y.Offset
					if wl >= left + w0 - 1 and wt < bot and wt + w.Size.Y.Offset > top then wall = math.min(wall, wl - 8) end
				end
			end
			add = math.max(0, math.min(add, math.floor(wall - left - w0)))
		end
	end
	local w, tw = w0 + add, tw0 + add
	local tx = tx0 + (if t.AnchorPoint.X == 0.5 then add / 2 elseif t.AnchorPoint.X == 1 then add else 0)
	if o.Size.X.Offset ~= w then o.Size = UDim2.new(0, w, o.Size.Y.Scale, o.Size.Y.Offset) end
	if t.Size.X.Offset ~= tw then t.Size = UDim2.new(0, tw, t.Size.Y.Scale, t.Size.Y.Offset) end
	if t.Position.X.Offset ~= tx then t.Position = UDim2.new(t.Position.X.Scale, tx, t.Position.Y.Scale, t.Position.Y.Offset) end
	if add > 0 then
		o:SetAttribute("KitRbSet", w)
	else
		for _, a in ipairs({ "KitRbW", "KitRbTW", "KitRbTX", "KitRbSet" }) do o:SetAttribute(a, nil) end
	end
end
local robuxHooked = setmetatable({}, { __mode = "k" })
local function robuxCard(gui, card, s, on)
	for _, o in ipairs(card:GetChildren()) do
		if o:IsA("Frame") and (o.Name == "Tag" or o.Name:match("^Line%d+$")) then
			local t = o:FindFirstChild("Text")
			if t and t:IsA("TextLabel") and t.TextScaled then pcall(robuxGrow, gui, o, t, s, on) end
		end
	end
end
local function phoneRobux(gui, root, s)
	local on = phoneNow() and s > 0.05
	local cards = {}
	for _, o in ipairs(gui:GetDescendants()) do
		if o:IsA("Frame") and (o.Name == "Tag" or o.Name:match("^Line%d+$")) and o.Parent and o.Parent:IsA("GuiObject") then
			cards[o.Parent] = true
		end
	end
	for card in pairs(cards) do
		robuxCard(gui, card, s, on)
		if on and not robuxHooked[card] then
			robuxHooked[card] = true
			-- (an offer that shows later, after the fit: its words then)
			card:GetPropertyChangedSignal("Visible"):Connect(function()
				task.defer(function()
					local f = root:FindFirstChild("Fit")
					if f and f:IsA("UIScale") then robuxCard(gui, card, f.Scale, phoneNow() and f.Scale > 0.05) end
				end)
			end)
		end
	end
end
-- the lobby's NEXT panel (MainMenu/LobbyHud: NextPlate, then NextUnlock, NextUnlockValue, NextUnlockBar, NextDifficulty,
-- children of WH_LobbyStats' Root): each line at 11 px (phoneFloor); a line wider than its 280 design px wraps, what is
-- under it moves down, the plate grows, and the Root too when the plate passes its bottom (210)
local NEXT_ITEMS = { "NextUnlock", "NextUnlockValue", "NextUnlockBar", "NextDifficulty" }
local nextHooked = setmetatable({}, { __mode = "k" })
local function phoneNext(gui, root, s)
	local plate = root:FindFirstChild("NextPlate")
	if not (plate and plate:IsA("GuiObject")) then return end
	local items = {}
	for _, n in ipairs(NEXT_ITEMS) do
		local o = root:FindFirstChild(n)
		if not (o and o:IsA("GuiObject")) then return end
		items[n] = o
	end
	if not nextHooked[root] then
		nextHooked[root] = true
		local function again()
			task.defer(function()
				local f = root:FindFirstChild("Fit")
				if f and f:IsA("UIScale") then pcall(phoneNext, gui, root, f.Scale) end
			end)
		end
		for _, n in ipairs({ "NextUnlock", "NextUnlockValue", "NextDifficulty" }) do
			items[n]:GetPropertyChangedSignal("Text"):Connect(again)
			items[n]:GetPropertyChangedSignal("Visible"):Connect(again)
		end
	end
	local on = phoneNow() and s > 0.05
	local had = typeof(root:GetAttribute("KitNextH")) == "number"
	if not had and not on then return end
	if not had then
		root:SetAttribute("KitNextH", root.Size.Y.Offset)
		for _, o in ipairs({ plate, items.NextUnlock, items.NextUnlockValue, items.NextUnlockBar, items.NextDifficulty }) do
			o:SetAttribute("KitNextY", o.Position.Y.Offset)
			o:SetAttribute("KitNextH", o.Size.Y.Offset)
		end
	end
	local shift = 0
	for _, n in ipairs(NEXT_ITEMS) do
		local o = items[n]
		local y0, h0 = o:GetAttribute("KitNextY"), o:GetAttribute("KitNextH")
		local h, wrap = h0, false
		if on and o.Visible and o:IsA("TextLabel") and o.Text ~= "" then
			phoneFloor(o, s)
			-- (the line as drawn, its translation: one line wider than its box wraps; its lines counted at 11 px in the same
			-- width, as a wrapped label's TextBounds stop at its box)
			if o.TextWrapped then o.TextWrapped = false end
			local one = o.TextBounds.Y
			local k = drawnK(o, s)
			if one > 0 and k > 0 and o.TextBounds.X > o.AbsoluteSize.X + 0.01 then
				local nl = phoneLines(gui, o, o.Text, 0.98 * o.AbsoluteSize.X * PHONE_TEXT / (o.TextSize * k))
				if nl > 1 then
					wrap = true
					h = math.max(h0, math.ceil(nl * one / k) + 4)
				end
			end
		end
		if o:IsA("TextLabel") and o.TextWrapped ~= wrap then o.TextWrapped = wrap end
		local y = if on then y0 + shift else y0
		if o.Position.Y.Offset ~= y then o.Position = UDim2.new(o.Position.X.Scale, o.Position.X.Offset, o.Position.Y.Scale, y) end
		if o.Size.Y.Offset ~= h then o.Size = UDim2.new(o.Size.X.Scale, o.Size.X.Offset, o.Size.Y.Scale, h) end
		shift += h - h0
	end
	local ph = plate:GetAttribute("KitNextH") + (if on then shift else 0)
	if plate.Size.Y.Offset ~= ph then plate.Size = UDim2.new(plate.Size.X.Scale, plate.Size.X.Offset, plate.Size.Y.Scale, ph) end
	local rh0 = root:GetAttribute("KitNextH")
	local rh = if on then math.max(rh0, plate:GetAttribute("KitNextY") + ph + 2) else rh0
	if root.Size.Y.Offset ~= rh then root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, root.Size.Y.Scale, rh) end
	if not on then
		root:SetAttribute("KitNextH", nil)
		for _, o in ipairs({ plate, items.NextUnlock, items.NextUnlockValue, items.NextUnlockBar, items.NextDifficulty }) do
			o:SetAttribute("KitNextY", nil)
			o:SetAttribute("KitNextH", nil)
		end
	end
end

function M.hudLive(hud, screens)
	M.live(hud, { open = function(name)
		local target = screens[name]
		local opening = target and not target.Enabled
		for k, g in pairs(screens) do if k ~= name and g.Enabled then M.show(g, false) end end
		if target then M.show(target, opening) end
	end })
end
function M.live(gui, on)
	on = on or {}
	coverWatch(gui)
	local root, s = gui.Root, gui.Root.Stage
	local jumpTabs = {}
	for _, b in ipairs(gui:GetDescendants()) do
		if b:IsA("TextButton") and b:GetAttribute("Pressable") then
			local pop = b:FindFirstChild("Pop")
			local function to(v, info) TS:Create(pop, info or BACK, { Scale = v }):Play() end
			local icon = b:FindFirstChild("Icon")
			local base = icon and icon.Rotation or 0
			local function tilt(v) if icon then TS:Create(icon, BACK, { Rotation = base + v }):Play() end end
			local function rest() return b:GetAttribute("PopRest") or 1 end   -- a selected tab rests bigger (attribute PopRest)
			b.MouseEnter:Connect(function()
				to(rest() + 0.06); tilt(8)
				-- -- (A, 2026-11-29 sound pass) hover tick on real mouse hovers of action buttons only (never touch / gamepad / decorative tiles)
				if b:GetAttribute("Action") then
					local last = game:GetService("UserInputService"):GetLastInputType()
					if last == Enum.UserInputType.MouseMovement or last == Enum.UserInputType.MouseButton1 then cue("Hover") end
				end
			end)
			b.MouseLeave:Connect(function() to(rest()); tilt(0) end)
			b.MouseButton1Down:Connect(function() to(rest() - 0.06, QUICK) end)
			b.MouseButton1Up:Connect(function() to(rest() + 0.06) end)
			local action = b:GetAttribute("Action")
			if action then
				b.Activated:Connect(function()
					-- a click for every press, except where the press makes its own sound (closing a window; a purchase:
					-- the ching or the refusal)
					if action ~= "close" and action ~= "buy" and action ~= "open" then cue("Click") end -- ("open": the window's own sound)
					if action == "close" and not on.close then M.show(gui, false)
					elseif on[action] then on[action](b:GetAttribute("Offer")) end
				end)
			elseif typeof(b:GetAttribute("Jump")) == "string" then
				table.insert(jumpTabs, b)
			end
		end
	end
	-- Side tabs (Agent A, 2026-11-19, from the Folk Stud UI skill kit's shell; first used by M.robuxShop): a button with the
	-- attribute Jump = the name of a frame in Stage.Scroll.Content scrolls the list to it, and the tab of the section in
	-- view is lit (it rests bigger, with a white outline beside the window, black in the phone row where white would
	-- vanish on the sheet): the last heading past the top, or the last tab at the very end of the list.
	local scroll = s:FindFirstChild("Scroll")
	local tabSelect, tabCurrent = nil, nil
	if #jumpTabs > 0 and scroll and scroll:IsA("ScrollingFrame") then
		-- (2026-11-22) the list in view: the phone version (ContentCompact) when it shows
		local function contentNow()
			local cc = scroll:FindFirstChild("ContentCompact")
			if cc and cc:IsA("GuiObject") and cc.Visible then return cc end
			return scroll:FindFirstChild("Content")
		end
		local jumping = false
		local function select(sec)
			tabCurrent = sec
			local side = gui:GetAttribute("TabsInRow") ~= true
			for _, t in ipairs(jumpTabs) do
				local yes = t:GetAttribute("Jump") == sec
				tabPaint(t, yes)   -- (2026-11-22) the selected tab is gold, the others plum (was a white outline and a bigger rest)
				local rest = 1
				if t:GetAttribute("PopRest") ~= rest then
					t:SetAttribute("PopRest", rest)
					local pop = t:FindFirstChild("Pop")
					if pop then TS:Create(pop, BACK, { Scale = rest }):Play() end
				end
			end
		end
		tabSelect = select
		local function anchorY(sec)
			local cn = contentNow()
			local a = cn and cn:FindFirstChild(sec)
			return if a and a:IsA("GuiObject") then a.AbsolutePosition.Y - scroll.AbsolutePosition.Y else nil
		end
		-- CanvasPosition is in screen pixels, like the absolute sizes (measured 2026-11-19 at a 0.6 window scale: moving it
		-- by 100 moved the list 100 pixels); unit() turns the window's own pixels into screen pixels
		local function unit() return scroll.AbsoluteSize.Y / math.max(scroll.Size.Y.Offset, 1) end
		local function lastPos() return math.max(0, scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y) end
		for _, t in ipairs(jumpTabs) do
			t.Activated:Connect(function()
				local sec = t:GetAttribute("Jump")
				local yy = anchorY(sec)
				if not yy then return end
				local goal = math.clamp(scroll.CanvasPosition.Y + yy - 8 * unit(), 0, lastPos())
				jumping = true
				select(sec)
				local tw = TS:Create(scroll, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CanvasPosition = Vector2.new(0, goal) })
				tw.Completed:Once(function() jumping = false end)
				tw:Play()
			end)
		end
		table.sort(jumpTabs, function(a, b) return a.Position.Y.Offset < b.Position.Y.Offset end)
		scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			if jumping then return end
			local k, best, bestY = unit(), nil, nil
			for _, t in ipairs(jumpTabs) do
				local sec = t:GetAttribute("Jump")
				local yy = anchorY(sec)
				if yy and yy <= 60 * k and (not bestY or yy > bestY) then best, bestY = sec, yy end
			end
			if scroll.CanvasPosition.Y >= lastPos() - 4 then best = jumpTabs[#jumpTabs]:GetAttribute("Jump") end
			if best then select(best) end
		end)
		select(jumpTabs[1]:GetAttribute("Jump"))
	end
	-- On a small screen (a phone) the side tabs become a row at the top of the window, so that the window needs no room
	-- at its side and is drawn bigger (Agent A, 2026-11-19). Gui attributes: TabRow (the row's height: the list moves down
	-- by it), TabColumn (the side column's width: the canvas loses it), TabRowX / TabRowY (the row's first tab); TabsInRow
	-- says which layout is on. Taken back on a big screen.
	-- (2026-11-22, round 3) a list with a phone version (Scroll.ContentCompact): one or the other, with its canvas
	local function arrangeContent()
		local sc = s:FindFirstChild("Scroll")
		local cc = sc and sc:FindFirstChild("ContentCompact")
		local pc = sc and sc:FindFirstChild("Content")
		if not (cc and pc) then return end
		local want = Device ~= nil and Device.compact()
		if cc.Visible == want then return end
		cc.Visible = want
		pc.Visible = not want
		local h = sc:GetAttribute(if want then "CanvasCompact" else "CanvasPC")
		if typeof(h) == "number" then sc.CanvasSize = UDim2.fromOffset(0, h) end
		sc.CanvasPosition = Vector2.zero
	end
	local function arrangeTabs()
		local rowH, colW = gui:GetAttribute("TabRow"), gui:GetAttribute("TabColumn")
		if not tabSelect or typeof(rowH) ~= "number" or typeof(colW) ~= "number" then return end
		local want = Device ~= nil and Device.compact()
		if (gui:GetAttribute("TabsInRow") == true) == want then return end
		gui:SetAttribute("TabsInRow", want)
		local d = if want then 1 else -1
		scroll.Position += UDim2.fromOffset(0, rowH * d)
		scroll.Size -= UDim2.fromOffset(0, rowH * d)
		root.Size -= UDim2.fromOffset(colW * d, 0)
		local x0, y0 = gui:GetAttribute("TabRowX") or 40, gui:GetAttribute("TabRowY") or 86
		for i, t in ipairs(jumpTabs) do
			local sh = t.Parent:FindFirstChild(t.Name .. "Shadow")
			if want then
				local w, h = t.Size.X.Offset, t.Size.Y.Offset
				local x = x0 + (i - 1) * (w + 14)
				t:SetAttribute("SideHome", t.Position)
				t.Position = UDim2.fromOffset(x + w / 2, y0 + h / 2)
				if sh then sh:SetAttribute("SideHome", sh.Position); sh.Position = UDim2.fromOffset(x, y0 + 6) end
			else
				local home = t:GetAttribute("SideHome")
				if typeof(home) == "UDim2" then t.Position = home end
				local shHome = sh and sh:GetAttribute("SideHome")
				if sh and typeof(shHome) == "UDim2" then sh.Position = shHome end
			end
		end
		if tabCurrent then tabSelect(tabCurrent) end
	end
	-- Small screens (a phone; Agent A, 2026-11-19): a window with scrolling lists gets shorter, so that it can be drawn
	-- bigger: its lists show about two rows and scroll (a list's attribute CompactKeep: the height it keeps, else 250). The cut is kept in the attribute CompactCut and taken back on
	-- a big screen.
	local function arrange()
		local want = 0
		if Device and Device.compact() and not gui:GetAttribute("FitHeight") and not gui:GetAttribute("NoCompactCut") then
			for _, c in ipairs(s:GetChildren()) do
				if c:IsA("ScrollingFrame") then
					local full = c.Size.Y.Offset + (c:GetAttribute("CompactCut") or 0)
					-- (B, 2026-12-01, mobile UI round 2 R2-K4) the Robux shop's list keeps 460 design px on a phone (was 360: the starter card and a sliver)
					local keepH = if gui.Name == "WH_LobbyRobux" then 460 else (c:GetAttribute("CompactKeep") or 250)
					if full >= 340 then want = math.max(want, full - keepH) end
				end
			end
		end
		local have = gui:GetAttribute("CompactCut") or 0
		local d = want - have
		if d == 0 then return end
		gui:SetAttribute("CompactCut", want)
		local cut = UDim2.fromOffset(0, d)
		local below = math.huge -- the lists' bottom before any cut: what sits under them moves up with it
		for _, c in ipairs(s:GetChildren()) do
			if c:IsA("ScrollingFrame") and c.Size.Y.Offset + (c:GetAttribute("CompactCut") or 0) >= 340 then
				below = math.min(below, c.Position.Y.Offset + c.Size.Y.Offset + (c:GetAttribute("CompactCut") or 0))
			end
		end
		for _, c in ipairs(s:GetChildren()) do
			if c:IsA("ScrollingFrame") and c.Size.Y.Offset + (c:GetAttribute("CompactCut") or 0) >= 340 then
				c.Size -= cut
				c:SetAttribute("CompactCut", want)
			elseif c:IsA("GuiObject") and (c.Name == "Window" or c.Name == "WindowShadow") then
				c.Size -= cut
			elseif c:IsA("GuiObject") and c.Position.Y.Offset + have >= below - 4 then
				c.Position -= cut
			end
		end
		root.Size -= cut
	end
	-- A right-edge rail with the root attribute KeepCentre (the lobby's rail; Agent A, 2026-11-19, user: "the icons should
	-- be centered at the right edge") stays centred on the edge; when one column would reach a limit (the jump button on a
	-- phone), its tiles go two to a row (GridStep: the tiles' step, root attribute) and it stays centred. The column's
	-- places are kept in ColumnHome (each child), ColumnWidth / ColumnHeight (the root); InGrid says which is on.
	local function setRailGrid(on, step)
		local stage = root:FindFirstChild("Stage")
		if not stage then return end
		if root:GetAttribute("ColumnHeight") == nil then
			root:SetAttribute("ColumnWidth", root.Size.X.Offset)
			root:SetAttribute("ColumnHeight", root.Size.Y.Offset)
		end
		root:SetAttribute("InGrid", on)
		for _, c in ipairs(stage:GetChildren()) do
			if c:IsA("GuiObject") then
				local homeP = c:GetAttribute("ColumnHome")
				if typeof(homeP) ~= "UDim2" then
					homeP = c.Position
					c:SetAttribute("ColumnHome", homeP)
				end
				if on then
					-- a tile and its shadow share a slot (the shadow sits 6 lower). (2026-11-24, HUD layout) a tile with an
					-- explicit Slot and SlotTop (its slot's top in the column) keeps its grid place even when the column has a
					-- gap between groups
					local slot, slotTop = c:GetAttribute("Slot"), c:GetAttribute("SlotTop")
					if typeof(slot) == "number" and typeof(slotTop) == "number" then
						c.Position = homeP + UDim2.fromOffset((slot % 2) * step, math.floor(slot / 2) * step - slotTop)
					else
						local i = math.max(0, math.floor((homeP.Y.Offset - c.Size.Y.Offset * c.AnchorPoint.Y + 8) / step))
						c.Position = homeP + UDim2.fromOffset((i % 2) * step, (math.floor(i / 2) - i) * step)
					end
				else
					c.Position = homeP
				end
			end
		end
		local cw, ch = root:GetAttribute("ColumnWidth"), root:GetAttribute("ColumnHeight")
		root.Size = if on then UDim2.fromOffset(cw + step, math.ceil(math.ceil(ch / step) / 2) * step) else UDim2.fromOffset(cw, ch)
	end
	-- the camera's size is near zero for a moment at Play start, so this reruns on every change and only ever touches Fit
	local function fit()
		local v = workspace.CurrentCamera.ViewportSize
		local ref = gui:GetAttribute("FitHeight")
		if Device then
			if ref then
				local sc = Device.hudScale()
				-- (B, 2026-12-19, phone icons) PHONE_HUD: smaller on a phone, before the rules below (which may make it smaller still)
				local hudP = if phoneNow() then PHONE_HUD[gui.Name] else nil
				if hudP then
					if hudP.cap then sc = math.min(sc, hudP.cap) end
					if hudP.k then sc *= hudP.k end
				end
				local home = root:GetAttribute("HomePosition")
				if typeof(home) ~= "UDim2" then home = root.Position end
				local pos = home
				local w, h = root.Size.X.Offset, root.Size.Y.Offset
				-- a region at the top centre keeps clear of the top bar's buttons on a narrow screen: it moves right of
				-- them, and shrinks if that is not enough
				if root.AnchorPoint.X == 0.5 and root.AnchorPoint.Y == 0 and home.X.Scale == 0.5 and home.Y.Scale == 0 then
					local bar = Device.topbar()
					if home.Y.Offset < bar.Height and w > 0 then
						local left = bar.Min.X + 8
						sc = math.max(0.3, math.min(sc, (v.X - left - 8) / w))
						local cx = math.max(v.X / 2, left + w * sc / 2)
						if gui.Name == "WH_LobbyTop" and Device.compact() then
							-- (B, 2026-12-01, mobile UI audit K5) the banner's plate (540 of its 660 design px, centred) stays between the top
							-- bar's buttons and the stats block at the right (WH_LobbyStats, DAILY tile and NEXT panel): it shrinks and
							-- moves left of the block; under 720 px the small STEP ON A GREEN PAD line goes
							local pgT = gui:FindFirstAncestorOfClass("PlayerGui")
							local stG = pgT and pgT:FindFirstChild("WH_LobbyStats")
							local sr = stG and stG:FindFirstChild("Root")
							local stW = if sr and sr:IsA("GuiObject") then sr.Size.X.Offset else 300
							local stR = if sr and sr:IsA("GuiObject") then sr.Position.X.Offset else -16
							local limit = v.X + stR - stW * Device.hudScale() - 8
							-- (B, 2026-12-19, phone icons) on a phone the block is drawn smaller than hudScale (PHONE_HUD): its left edge as drawn
							if phoneNow() and stG and stG:IsA("ScreenGui") and stG.Enabled and sr and sr:IsA("GuiObject") and sr.AbsoluteSize.X > 0 then
								limit = sr.AbsolutePosition.X - gui.AbsolutePosition.X - 8
							end
							sc = math.max(0.3, math.min(sc, (limit - left) / 540))
							cx = math.clamp(v.X / 2, left + 270 * sc, math.max(left + 270 * sc, limit - 270 * sc))
							pos = if math.abs(cx - v.X / 2) > 0.5 then UDim2.new(0, cx, home.Y.Scale, home.Y.Offset) else home
							local stageT = root:FindFirstChild("Stage")
							local subT = stageT and stageT:FindFirstChild("Sub")
							if subT and subT:IsA("GuiObject") then subT.Visible = v.X >= 720 end
						elseif cx > v.X / 2 + 0.5 then
							pos = UDim2.new(0, cx, home.Y.Scale, home.Y.Offset)
						end
					end
				end
				-- A rail at a side edge (anchored left- or right-middle) fits between two limits: on touch it ends above the
				-- touch controls in its corner (right: Roblox's jump button, found in TouchGui; left: the thumbstick, a
				-- classic ThumbstickFrame when one shows; without them, their usual place), and it starts below what another
				-- screen has put above it (attribute FitTop on the root: an absolute Y; the tutorial's panel sets it) and, at
				-- the left edge, below Roblox's top bar. It moves, and shrinks only if it does not fit between the two. Only
				-- what shows counts: a hidden tile's room, no; the badges over a tile's corner, yes. (Agent A, 2026-11-19; in
				-- the gui's own coordinates, so insets agree. The left edge: Agent B, 2026-11-21, the game's block moved there.)
				local leftEdge = root.AnchorPoint.X == 0
				if (root.AnchorPoint.X == 1 or leftEdge) and root.AnchorPoint.Y == 0.5 and home.Y.Scale == 0.5 and h > 0 then
					local gy, gh = gui.AbsolutePosition.Y, gui.AbsoluteSize.Y
					if gh <= 0 then gh = v.Y end
					local gw = if gui.AbsoluteSize.X > 0 then gui.AbsoluteSize.X else v.X
					local bottom = gh - 8
					if Device.input() == "touch" then
						bottom = gh - (if math.min(v.X, v.Y) <= 500 then 100 else 222)
						local pg = gui:FindFirstAncestorOfClass("PlayerGui")
						local touchGui = pg and pg:FindFirstChild("TouchGui")
						if leftEdge then
							-- (the dynamic thumbstick shows only where the thumb lands: its usual place stands for it)
							local stick = touchGui and touchGui:FindFirstChild("ThumbstickFrame", true)
							if stick and stick:IsA("GuiObject") and stick.Visible and stick.AbsoluteSize.X > 0 then
								bottom = stick.AbsolutePosition.Y - gy - 10
							end
						else
							local jump = touchGui and touchGui:FindFirstChild("JumpButton", true)
							if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
								bottom = jump.AbsolutePosition.Y - gy - 10
							end
						end
						-- the game's own touch buttons (WH_TouchPad: GRAB / USE / FIRE, RELOAD) under the rail count too (Agent A, 2026-11-20)
						local pad = pg and pg:FindFirstChild("WH_TouchPad")
						if pad and pad:IsA("ScreenGui") and pad.Enabled then
							-- the rail's columns on screen, 8 px wider on the inner side
							local railLeft = if leftEdge then 0 else gw + home.X.Offset - w * sc - 8
							local railRight = if leftEdge then home.X.Offset + w * sc + 8 else gw
							for _, b in ipairs(pad:GetDescendants()) do
								if b:IsA("GuiButton") and b.AbsoluteSize.X > 0 and b.AbsolutePosition.X + b.AbsoluteSize.X > railLeft and b.AbsolutePosition.X < railRight then
									local shown, p = b.Visible, b.Parent
									while shown and p and p ~= pad do
										if p:IsA("GuiObject") and not p.Visible then shown = false end
										p = p.Parent
									end
									local by = b.AbsolutePosition.Y - gy
									if shown and by > gh / 2 then bottom = math.min(bottom, by - 10) end
								end
							end
						end
					end
					local fitTop = root:GetAttribute("FitTop")
					local minTop = if typeof(fitTop) == "number" then fitTop - gy else 8
					if leftEdge then
						-- Roblox's top bar buttons (and the game's beside them) are in the top left corner
						-- (2026-11-24, HUD layout) TopbarInset is in screen pixels and gy is not (it is the gui's AbsolutePosition,
						-- which starts under the inset): the bar's bottom was counted twice, so on a phone the rail started about
						-- 60 px too low
						minTop = math.max(minTop, Device.topbar().Max.Y + 6 - (gy + GuiService:GetGuiInset().Y))
					end
					local keep = root:GetAttribute("KeepCentre") == true
					-- (2026-11-24, HUD layout) on touch a left rail whose home is the plain middle centres in the band it may
					-- use (under Roblox's buttons, above the thumbstick) instead of the screen's middle, so it is not squeezed
					local bandCentre = if leftEdge and home.Y.Offset == 0 and Device.input() == "touch" then (minTop + bottom) / 2 else nil
					if keep then
						local step = root:GetAttribute("GridStep") or 0   -- 0: never two columns (a block like the game's right rail)
						local centre0 = bandCentre or (home.Y.Scale * gh + home.Y.Offset)
						local room = math.min(centre0 - minTop, bottom - centre0)
						local wantGrid = step > 0 and (root:GetAttribute("ColumnHeight") or h) * sc / 2 > room
						if wantGrid ~= (root:GetAttribute("InGrid") == true) then
							setRailGrid(wantGrid, step)
							w, h = root.Size.X.Offset, root.Size.Y.Offset
						end
					end
					local stage = root:FindFirstChild("Stage")
					local base = if stage and stage:IsA("GuiObject") then stage.Position.Y.Offset else 0
					local first, last = math.huge, 0
					for _, c in ipairs((stage or root):GetChildren()) do
						if c:IsA("GuiObject") and c.Visible and c.Size.Y.Offset > 4 then
							local t = c.Position.Y.Offset - c.Size.Y.Offset * c.AnchorPoint.Y
							first = math.min(first, t)
							last = math.max(last, t + c.Size.Y.Offset)
							for _, g in ipairs(c:GetChildren()) do
								if g:IsA("GuiObject") and g.Visible then
									first = math.min(first, t + g.Position.Y.Offset - g.Size.Y.Offset * g.AnchorPoint.Y)
								end
							end
						end
					end
					if last <= 0 then
						first, last = 0, h
					else
						first, last = first + base, last + base
					end
					local homeCentre = bandCentre or (home.Y.Scale * gh + home.Y.Offset)
					local top = homeCentre - h * sc / 2
					if keep then
						-- centred on the edge: smaller only if even this does not fit around the centre
						local half = math.min(homeCentre - minTop, bottom - homeCentre)
						local mid = (first + last) / 2   -- the middle of what shows
						local reach = math.max((last - first) / 2, 1)
						if reach * sc > half then sc = math.max(0.3, half / reach) end
						top = homeCentre - mid * sc
					else
						local over = top + last * sc - bottom
						if over > 0 then top -= over end
						local under = minTop - (top + first * sc)
						if under > 0 then top += under end
						if top + last * sc > bottom + 0.5 then
							sc = math.max(0.3, math.min(sc, (bottom - minTop) / math.max(1, last - first)))
							top = minTop - first * sc
						end
					end
					-- (B, 2026-12-01, mobile UI round 2 R2-K5) on a phone / tablet every tile stays on screen whatever the rules above gave
					-- (a tile of the lobby rail was off the bottom on a 735 x 355 screen): the rail moves up to the screen's bottom, and
					-- shrinks if it does not fit between the top limit and the bottom. KitRailNudge is what the measuring pass below
					-- found still missing, for this screen size.
					local railMob = Device.compact() or Device.input() == "touch"
					local railKey = string.format("%d,%d,%d", v.X, v.Y, gh)
					if railMob then
						local hardBottom = gh - 4
						local lowest = top + last * sc
						if lowest > hardBottom then
							top -= lowest - hardBottom
							if top + first * sc < minTop then
								sc = math.max(0.3, math.min(sc, (hardBottom - minTop) / math.max(1, last - first)))
								top = minTop - first * sc
							end
						end
						local nudge = root:GetAttribute("KitRailNudge")
						if typeof(nudge) == "number" and root:GetAttribute("KitRailKey") == railKey then top += nudge end
					end
					local centre = top + h * sc / 2
					if math.abs(centre - (home.Y.Scale * gh + home.Y.Offset)) > 0.5 then
						pos = UDim2.new(home.X.Scale, home.X.Offset, 0, centre)
					end
					if railMob then
						local rs = sc
						task.delay(0.25, function()
							if not (gui.Parent and gui.Enabled) or math.abs(root.Fit.Scale - rs) > 0.001 then return end
							local low, high = 0, math.huge
							for _, c in ipairs((root:FindFirstChild("Stage") or root):GetChildren()) do
								if c:IsA("GuiButton") and c.Visible and c.AbsoluteSize.Y > 4 then
									low = math.max(low, c.AbsolutePosition.Y + c.AbsoluteSize.Y)
									high = math.min(high, c.AbsolutePosition.Y)
								end
							end
							local over = low - (gui.AbsolutePosition.Y + gui.AbsoluteSize.Y - 4)
							if over > 1 and high - over >= gui.AbsolutePosition.Y then
								local had = root:GetAttribute("KitRailNudge")
								root:SetAttribute("KitRailNudge", (if typeof(had) == "number" and root:GetAttribute("KitRailKey") == railKey then had else 0) - math.ceil(over))
								root:SetAttribute("KitRailKey", railKey)
								root.Position -= UDim2.fromOffset(0, math.ceil(over))
							end
						end)
					end
				end
				root.Fit.Scale = sc
				if Device then pcall(Mob.run, gui) end -- (B, 2026-12-01, mobile UI audit K1-K4 K6 K8) tap floor and text floor, after the scale is set
				if PHONE_RAIL[gui.Name] then pcall(phoneRail, gui, root) end -- (B, 2026-12-19, phone icons) a word that does not fit: the icon only
				if gui.Name == "WH_LobbyStats" then pcall(phoneNext, gui, root, sc) end -- (B, 2026-12-19, phone icons 2) the NEXT lines at 11 px
				if pos ~= home or root:GetAttribute("HomePosition") ~= nil then
					if root:GetAttribute("HomePosition") == nil then root:SetAttribute("HomePosition", home) end
					root.Position = pos
				end
			else
				if gui.Name == "FolkUpgrade" and gui:GetAttribute("ListTop") ~= nil then M.fitUpgrade(gui) end -- (B, 2026-12-19, phone icons) its rows follow the device (3 on a phone)
				arrangeTabs()
				arrangeContent()
				arrange()
				local needW, needH = gui:GetAttribute("NeedW"), gui:GetAttribute("NeedH") - (gui:GetAttribute("CompactCut") or 0)
				if Device.compact() then
					-- the design margins around a window go: it may use the whole screen
					local rw, rh = root.Size.X.Offset, root.Size.Y.Offset
					needW, needH = rw + math.min(needW - rw, 12), rh + math.min(needH - rh, 14)
				end
				local scale = Device.windowScale(needW, needH)
				-- (2026-11-22, UI quality pass) a window stays below Roblox's top bar: smaller if it must be, centred in the
				-- space under the bar (was: it could reach under the bar's buttons)
				-- (on a phone the window keeps the whole height: its title moves right of the bar's buttons instead, below)
				local barH = if Device.compact() then 0 else GuiService.TopbarInset.Height
				if barH <= 0 and not Device.compact() then barH = 58 end
				if barH > 0 then scale = math.min(scale, (v.Y - barH - 10) / needH) end
				-- a window that keeps clear of a HUD rail at a side edge (gui attribute ClearRight: the rail's design
				-- width, drawn at the HUD's scale 10 px from the right edge, plus 8): smaller if it must be, and moved away
				-- from the rail only as far as it must (Agent A, 2026-11-19; the lobby's rail beside the Robux shop's side
				-- tabs). A rail measured as drawn (ClearRightOf) counts on whichever side it is (Agent B, 2026-11-21: the
				-- game's block is at the left edge, the lobby's rail at the right one).
				local clear, shift = gui:GetAttribute("ClearRight"), 0
				if typeof(clear) == "number" and clear > 0 then
					local room = clear * Device.hudScale() + 18
					local onLeft = false
					-- the rail as it is drawn now (gui attribute ClearRightOf: its screen's name), when it shows
					local pg = gui:FindFirstAncestorOfClass("PlayerGui")
					local other = nil
					for _, name in string.split(gui:GetAttribute("ClearRightOf") or "", ",") do
						local o = pg and pg:FindFirstChild(name)
						if o and o:IsA("ScreenGui") and o.Enabled then other = o; break end
					end
					local otherRoot = other and other:IsA("ScreenGui") and other.Enabled and other:FindFirstChild("Root")
					if otherRoot and otherRoot:IsA("GuiObject") and otherRoot.AbsoluteSize.X > 0 then
						local ox, ow = otherRoot.AbsolutePosition.X, otherRoot.AbsoluteSize.X
						onLeft = ox + ow / 2 < v.X / 2
						room = if onLeft then ox + ow + 8 else v.X - ox + 8
					end
					scale = math.max(0.2, math.min(scale, (v.X - room - (if Device.compact() then 8 else 16)) / needW))
					local half = root.Size.X.Offset * scale / 2
					if onLeft then
						shift = math.max(0, math.ceil(room - (v.X / 2 - half)))
					else
						shift = math.min(0, math.floor((v.X - room) - (v.X / 2 + half)))
					end
				end
				local yOff = math.floor(barH / 2)
				-- (2026-11-23, UI quality pass round 4) on a phone the window keeps clear of Roblox's top-left buttons when
				-- it can: it moves down (to the screen's bottom at most), and shrinks too if up to 15% smaller is enough;
				-- past that it keeps its size and moves down as far as it can (its title still steps right of the buttons)
				local phoneK = if phoneNow() then PHONE_WIN[gui.Name] else nil -- (B, 2026-12-19, phone icons)
				local winF = s:FindFirstChild("Window")
				if Device.compact() and winF and winF:IsA("GuiObject") then
					local bar = Device.topbar()
					local rh = root.Size.Y.Offset
					local winY, winH = winF.Position.Y.Offset, winF.Size.Y.Offset + 9 -- (9: the lip under it)
					local winX = winF.Position.X.Offset
					local function topAt(sc, off) return v.Y / 2 + off - root.AnchorPoint.Y * rh * sc + winY * sc end
					local leftAt = v.X / 2 + shift - root.AnchorPoint.X * root.Size.X.Offset * scale + winX * scale
					if leftAt < bar.Min.X and topAt(scale, 0) < bar.Height + 2 then
						local clearScale = (v.Y - bar.Height - 4) / winH
						if clearScale < scale and clearScale >= scale * 0.85 then scale = clearScale end
						local want = math.min(bar.Height + 2, v.Y - 2 - winH * scale)
						yOff = math.max(0, math.floor(want - topAt(scale, 0)))
					end
					-- (B, 2026-12-19, phone icons) PHONE_WIN: a phone draws the window at its share of the scale above, 8 px from every
					-- edge of the screen (the frame, the header's icon above it, the lip and its outline under it); under the top bar
					-- when it reaches the bar's buttons (15% smaller at most for that, as above; past that it sits at the bottom and
					-- its title steps right of the buttons, below); centred in the room it has
					if phoneK then
						local UP, DOWN, EDGE = 8, 14, 8
						local ext = winF.Size.Y.Offset + UP + DOWN
						local function leftNow(sc) return v.X / 2 + shift - root.AnchorPoint.X * root.Size.X.Offset * sc + winX * sc end
						scale = math.max(0.2, math.min(scale * phoneK, (v.Y - 2 * EDGE) / ext))
						local top0, low = EDGE, false
						if leftNow(scale) < bar.Min.X then
							local under = (v.Y - bar.Height - 2 * EDGE) / ext
							if under >= scale * 0.85 then
								scale = math.max(0.2, math.min(scale, under))
								top0 = bar.Height + EDGE
							else
								low = true
							end
						end
						local hh = ext * scale
						local extTop = if low then v.Y - EDGE - hh else top0 + math.max(0, (v.Y - EDGE - top0 - hh) / 2)
						yOff = math.floor(extTop + UP * scale - topAt(scale, 0) + 0.5)
						phoneK = nil
					end
					-- (B, 2026-12-19, phone icons 2) PHONE_BOTTOM: the place and the size the window had before pass 1 (above: under
					-- the top bar's buttons), only as much smaller as it must be for its frame and outline to end that many px above
					-- the screen's bottom (the Robux shop on a 780 x 360 phone: 0.442 with 6 px left before, 0.436 with 8 now)
					local bm = if phoneNow() then PHONE_BOTTOM[gui.Name] else nil
					if bm then
						local fh = winF.Size.Y.Offset + 4
						local top = topAt(scale, yOff)
						if top + fh * scale > v.Y - bm then
							local s2 = math.max(0.2, (v.Y - bm - top) / fh)
							yOff = math.floor(top - topAt(s2, 0) + 0.5)
							scale = s2
						end
					end
				end
				if phoneK then scale = math.max(0.2, scale * phoneK) end -- (B, 2026-12-19, phone icons) a window without a Window frame: its share alone
				if root.Position.X.Offset ~= shift or root.Position.Y.Offset ~= yOff then
					root.Position = UDim2.new(root.Position.X.Scale, shift, root.Position.Y.Scale, yOff)
				end
				root.Fit.Scale = scale
				pcall(Mob.run, gui, true) -- (B, 2026-12-01, mobile UI audit K1-K4 K6 K8) tap floor and text floor, after the scale is set
				if PHONE_TABS[gui.Name] then pcall(phoneTabs, gui, root, scale) end -- (B, 2026-12-19, phone icons) a tab's word at 11 px, a shorter word or its icon
				if gui.Name == "WH_LobbyShop" then pcall(phoneTags, gui, root, scale) end -- (B, 2026-12-19, phone icons) the cards' tag hugs its word
				if PHONE_TOGGLE[gui.Name] then pcall(phoneToggles, gui, root, scale) end -- (B, 2026-12-19, phone icons 2) a switch's word beside its knob
				if gui.Name == "FolkUpgrade" then pcall(phoneUpgrade, gui, root, scale) end -- (B, 2026-12-19, phone icons 2) the ribbon and the titles
				if gui.Name == "WH_LobbyTalents" then pcall(phoneChips, gui, root, scale) end -- (B, 2026-12-19, phone icons 2) the chips' words
				if gui.Name == "WH_LobbyRobux" then pcall(phoneRobux, gui, root, scale) end -- (B, 2026-12-19, phone icons 2) NEW! tags and card lines
				-- on a small screen a window that reaches into Roblox's top bar has its title under the bar's buttons:
				-- the title and its icon move right of them (kept in CompactShift, taken back on a big screen)
				local want = 0
				if Device.compact() then
					local bar = Device.topbar()
					local winTop = s:FindFirstChild("Window")
					local top = v.Y / 2 + yOff - root.AnchorPoint.Y * root.Size.Y.Offset * scale
						+ (if winTop and winTop:IsA("GuiObject") then winTop.Position.Y.Offset * scale else 0)
					local left = v.X / 2 + root.Position.X.Offset - root.AnchorPoint.X * root.Size.X.Offset * scale
					if top < bar.Height - 10 then
						want = math.max(0, math.floor((bar.Min.X + 10 - left) / scale))
					end
				end
				local have = gui:GetAttribute("CompactShift") or 0
				if want ~= have then
					gui:SetAttribute("CompactShift", want)
					for _, name in ipairs({ "Icon", "Title", "TitleDrop" }) do
						local o = s:FindFirstChild(name)
						if o and o:IsA("GuiObject") then o.Position += UDim2.fromOffset(want - have, 0) end
					end
				end
			end
		else
			root.Fit.Scale = ref and math.clamp(v.Y / ref, 0.6, 1) or math.min(1, v.Y / gui:GetAttribute("NeedH"), (v.X - 16) / gui:GetAttribute("NeedW"))
		end
	end
	fit()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	-- a window is fitted again as it opens: what it keeps clear of (ClearRightOf) may have changed since (Agent A, 2026-11-19)
	if not gui:GetAttribute("FitHeight") then
		gui:GetPropertyChangedSignal("Enabled"):Connect(function()
			if gui.Enabled then fit() end
		end)
		-- (round 3) a window that changes its own size (the Upgrade window per tab: M.fitUpgrade sets NeedH) is fitted again
		local refitQueued = false
		gui:GetAttributeChangedSignal("NeedH"):Connect(function()
			if refitQueued then return end
			refitQueued = true
			task.defer(function()
				refitQueued = false
				if gui.Enabled then fit() end
			end)
		end)
	end
	if Device and gui:GetAttribute("FitHeight") then
		-- Roblox's touch controls come up after the screens and move with the device (seen in Studio's emulator: a rail
		-- stayed where an old jump button had sent it), so an open HUD screen is fitted again every second
		task.spawn(function()
			while gui.Parent do
				task.wait(1)
				if gui.Enabled then fit() end
			end
		end)
	end
	if Device then
		Device.Changed:Connect(function()
			fit()
			if gui.Enabled and not gui:GetAttribute("FitHeight") and GuiService.SelectedObject == nil then selectFirst(gui) end
		end)
		-- gamepad B closes the window
		if not gui:GetAttribute("FitHeight") then
			game:GetService("UserInputService").InputBegan:Connect(function(input)
				if gui.Enabled and Device.input() == "gamepad" and input.KeyCode ~= Enum.KeyCode.Escape and Device.isKey("Back", input.KeyCode) then
					if on.close then on.close() else M.show(gui, false) end
				end
			end)
		end
	end
	-- idle life: everything is found by attribute, and it only runs while this screen is open
	local spin, float, wiggle, pulse = {}, {}, {}, {}
	for _, o in ipairs(gui:GetDescendants()) do
		if o:GetAttribute("Spin") then table.insert(spin, o) end
		if o:GetAttribute("Float") then table.insert(float, o) end
		if o:GetAttribute("Wiggle") then table.insert(wiggle, o) end
		if typeof(o:GetAttribute("Pulse")) == "NumberRange" then table.insert(pulse, o) end   -- a glowing border that breathes (Agent A, 2026-11-20)
		if o:IsA("TextLabel") and o.Name:sub(-4) == "Drop" then
			local src = o.Parent:FindFirstChild(o.Name:sub(1, -5))
			if src then src:GetPropertyChangedSignal("Text"):Connect(function() o.Text = src.Text end) end
		end
	end
	if not GuiService.ReducedMotionEnabled then
		RunService.RenderStepped:Connect(function()
			if not gui.Enabled then return end
			local t = os.clock()
			for _, o in ipairs(spin) do o.Rotation = (t * 22) % 360 end
			for i, o in ipairs(float) do o.Position = UDim2.fromOffset(o.Position.X.Offset, o:GetAttribute("Float") + math.sin(t * 2 + i) * 4) end
			for i, o in ipairs(wiggle) do o.Rotation = o:GetAttribute("Wiggle") + math.sin(t * 3 + i) * 4 end
			for _, o in ipairs(pulse) do
				local r = o:GetAttribute("Pulse")
				local a = r.Min + (r.Max - r.Min) * (0.5 + 0.5 * math.sin(t * 2.4))
				if o:IsA("UIStroke") then o.Transparency = a elseif o:IsA("GuiObject") then o.BackgroundTransparency = a end
			end
		end)
	end
	if gui.Enabled and gui:GetAttribute("FolkStud") ~= "hud" then M.show(gui, true) end
end

------------------------------------------------------------------ the pass card (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card)
-- User 2026-11-24 (approved mockups): a STANDING card in the heist's right column, between the quest strip and the token /
-- gem counters, on every device; a FULLY TRANSPARENT background; a big gold glow around it that breathes, rays turning
-- behind the icon; when the recommended pass changes it pulses harder for a moment. Tap / click / H opens Roblox's prompt
-- for that pass (StarterPlayerScripts/PassAdvisor runs it: the rules, the animation, the purchase). The SHOP tile stopped
-- breathing for it. Built in Edit into StarterGui as WH_PassCard (FolkStud "hud": it hides while a window is open).
-- Names the client reads: Root (Fit UIScale) > Card (the button) > Stage (Pop UIScale) > Aura / Halo / Glow (frames with
-- a "Ring" UIStroke), Strip.Line, Rays, Icon (a sticker: Ink copies + Art), Name, Price (Robux glyph, Text), Key (badge).
M.PASS_CARD = { W = 200, H = 262 }
function M.passCard(parent, cfg)
	cfg = cfg or {}
	local W, H = M.PASS_CARD.W, M.PASS_CARD.H
	local gui = new("ScreenGui", { Name = "WH_PassCard", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 6, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, parent)
	gui:SetAttribute("FolkStud", "hud")
	gui:SetAttribute("Source", "Agent A, 2026-11-24 (record A-2026-11-24-pass-recommendation-card; restyled in A-2026-11-24-hud-layout-audit follow-up 3): FolkStudUI.passCard; run by StarterPlayerScripts/PassAdvisor")
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 170), Size = UDim2.fromOffset(W, H) }, gui)
	new("UIScale", { Name = "Fit", Scale = 0.7 }, root)
	local card = new("TextButton", { Name = "Card", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Selectable = false, Visible = false, ZIndex = 2 }, root)
	local st = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 2 }, card)
	new("UIScale", { Name = "Pop" }, st)
	-- (2026-11-24, follow-up 3, user's reference image: "fai assomigliare la struttura del pop up il piu possibile com'e
	-- questo ... le luci intorno devono essere animate giranti attorno al gamepass, copia anche il bind di R") no card and no
	-- frame: two layers of rays turning behind the pass's picture (PassAdvisor turns them), the key top left, the price top
	-- right, the name in gold under the picture and its line in white under the name. The old glow rings stay (PassAdvisor
	-- still breathes them) but hidden.
	for _, n in ipairs({ "Aura", "Halo", "Glow" }) do
		local f = new("Frame", { Name = n, BackgroundTransparency = 1, Visible = false, Size = UDim2.fromOffset(W, H), ZIndex = 1 }, st)
		f:SetAttribute("Inset", 0); f:SetAttribute("Base", 1)
		new("UIStroke", { Name = "Ring", Transparency = 1 }, f)
	end
	local cx, cy = W / 2, 98
	-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: in the heist "gamepass non ha luce dietro") a soft dark halo
	-- under the rays: on the heist's bright gold floor and green mountain the gold light did not read (in the dark lobby it did)
	local back = new("Frame", { Name = "Backdrop", BackgroundTransparency = 1, Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(0, 0), ZIndex = 1 }, st)
	-- (A, 2026-11-28, user: "sembra essere sovrapposto da piu animazioni dietro l icona") 36 thin circles with a smoothstep
	-- fall-off (darkest 0.62 at the centre) instead of 7 steps: the steps read as ripples under the turning rays
	local prevDark = 0
	for k = 1, 36 do
		local t = k / 36
		local dark = 0.62 * t * t * (3 - 2 * t)
		local d = 280 - 196 * (k - 1) / 35
		local c = new("Frame", { Name = "Ring" .. k, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(d, d), BackgroundColor3 = hex("140828"), BackgroundTransparency = (1 - dark) / (1 - prevDark), BorderSizePixel = 0, ZIndex = 1 }, back)
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, c)
		prevDark = dark
	end
	local r2 = art(st, "Rays2", M.ART.rays, cx, cy, 250, 2, 0.4); r2.ImageColor3 = hex("FFF08A") -- (A, 2026-11-26, user: the lights a little more yellow: was white)
	r2.Visible = false -- (A, 2026-11-28, same report) one ray layer only: two layers turning opposite ways read as several animations
	local r = art(st, "Rays", M.ART.rays, cx, cy, 310, 3, 0.05); r.ImageColor3 = hex("FFDD2E") -- (A, 2026-11-26: was FFC93D)
	local icon = sticker(st, "Icon", cfg.icon, cx, cy, 112, 4, false, cfg.thinIcon)
	if not icon then
		icon = new("Frame", { Name = "Icon", BackgroundTransparency = 1, Position = UDim2.fromOffset(cx, cy), Size = UDim2.fromOffset(0, 0), ZIndex = 4 }, st)
		for _, d in ipairs({ { 0, 7, 0.5 }, { -3, 0 }, { 3, 0 }, { 0, -3 }, { 0, 3 } }) do art(icon, "Ink", "", d[1], d[2], 112, 4, d[3]).ImageColor3 = BLACK end
		art(icon, "Art", "", 0, 0, 112, 4)
	end
	-- the pass's name in gold (up to two lines) and what it does in white under it
	local name = new("TextLabel", { Name = "Name", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextColor3 = hex("FFD84A"), TextScaled = true, TextWrapped = true,
		Position = UDim2.fromOffset(4, 154), Size = UDim2.fromOffset(W - 8, 66), ZIndex = 6 }, st)
	new("UITextSizeConstraint", { MaxTextSize = 34, MinTextSize = 12 }, name)
	new("UIStroke", { Name = "UIStroke", Thickness = 3.2, Color = BLACK, LineJoinMode = TEXT_JOIN }, name)
	local strip = new("Frame", { Name = "Strip", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 220), Size = UDim2.fromOffset(W, 40), ZIndex = 5 }, st)
	local line = new("TextLabel", { Name = "Line", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextColor3 = WHITE, TextScaled = true, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(W, 40), ZIndex = 6 }, strip)
	new("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 8 }, line) -- (two lines on a phone rather than cut)
	new("UIStroke", { Name = "UIStroke", Thickness = 2.5, Color = BLACK, LineJoinMode = TEXT_JOIN }, line)
	-- the price, top right: the Robux glyph and the live number, no button
	local price = new("Frame", { Name = "Price", BackgroundTransparency = 1, Position = UDim2.fromOffset(W - 124, 6), Size = UDim2.fromOffset(118, 36), ZIndex = 6 }, st)
	local pt = new("TextLabel", { Name = "Text", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextColor3 = WHITE, TextSize = 30, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(0, 36), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 7 }, price)
	new("UIStroke", { Name = "UIStroke", Thickness = 3, Color = BLACK, LineJoinMode = TEXT_JOIN }, pt)
	new("ImageLabel", { Name = "Robux", BackgroundTransparency = 1, Image = cfg.robuxIcon or "rbxasset://textures/ui/common/robux.png", ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0, -6, 0.5, 0), Size = UDim2.fromOffset(28, 28), ZIndex = 7 }, pt)
	-- the key, top left: a white rounded square with a black letter (R; hidden on touch and gamepad: Device.badge)
	local k = rect(st, "Key", 8, 6, 36, 36, 8, 8, WHITE); ink(k, 3)
	local kt = new("TextLabel", { Name = "Text", BackgroundTransparency = 1, FontFace = FONT, Text = "R", TextColor3 = BLACK, TextSize = 24, Size = UDim2.fromScale(1, 1), ZIndex = 9 }, k)
	return gui
end

------------------------------------------------------------------ HOT MACHINES window (Agent A, 2026-11-25, record A-2026-11-25-furnace-rework)
-- User: "ci deve essere un prompt ui che cliccandolo apre una ui che mostra i dati della burn machine e il costo di
-- upgradarla e i dati della burn machine dopo" (approved v2 mockups). The prompt at the burn machine opens it;
-- StarterPlayerScripts/FurnaceUpgrade binds it (M.live, M.show, M.setFurnaceUpgrade). A kit window on a 760 x 500 canvas:
-- the tokens in the header strip, BURN MACHINE + LV n/max + pips, the NOW and NEXT LEVEL plates (burn speed, seconds to
-- burn the player's full bag; Top replaces NEXT LEVEL at the max), the note, and Buy (Action "buy", Offer = the upgrade
-- id) or Maxed. d = { name, title, fireIcon, tokenIcon, clockIcon, upgradeId, levels, thin = { [assetId] = true } }
function M.furnaceUpgrade(parent, d)
	local W, H = 760, 500
	local thin = d.thin or {}
	local SOFT, LIME = hex("CDBFE8"), hex("A6F25A")
	local gui, s = screen(parent, d.name or "WH_FurnaceUpgrade", W, H, nil, "upgrade")
	gui.Enabled = false
	gui:SetAttribute("NeedW", W + 30); gui:SetAttribute("NeedH", H + 20)
	kitWindow(s, 20, 20, W - 40, H - 40, d.title or "Hot Machines", d.fireIcon, thin[d.fireIcon])
	-- Modal frees the first-person locked mouse while the window is open
	new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1), ZIndex = 1 }, s)
	local bal = rect(s, "Balance", 452, 31, 176, 44, 22, 3, hex("28094A")); ink(bal, 3)
	sticker(bal, "TokenIcon", d.tokenIcon, 24, 22, 40, 4, nil, thin[d.tokenIcon])
	text(bal, "Tokens", "0", 50, 22, 24, 5, hex("FFE600"), "left")
	text(s, "Machine", "BURN MACHINE", 50, 112, 26, 5, M.COLOR.amber[1], "left")
	text(s, "Level", "LV 1/1", 710, 112, 26, 5, WHITE, "right")
	pips(s, "Pips", 50, 134, 660, d.levels or 7, 4)
	local function plate(name, x, caption, lime)
		local f = rect(s, name, x, 168, 280, 180, 16, 3, PLATE); ink(f, 4, if lime then hex("8CFF00") else BLACK)
		text(f, "Caption", caption, 140, 24, 20, 5, if lime then LIME else SOFT)
		sticker(f, "Fire", d.fireIcon, 62, 78, 52, 5, nil, thin[d.fireIcon])
		text(f, "Speed", "x1", 104, 76, 52, 6, if lime then LIME else WHITE, "left")
		text(f, "SpeedLabel", "BURN SPEED", 140, 116, 18, 5, SOFT)
		sticker(f, "Clock", d.clockIcon, 70, 150, 32, 5, nil, thin[d.clockIcon])
		text(f, "Secs", "0s", 94, 150, 26, 5, if lime then LIME else WHITE, "left")
		return f
	end
	plate("Now", 50, "NOW", false)
	plate("Next", 430, "NEXT LEVEL", true)
	local top = rect(s, "Top", 430, 168, 280, 180, 16, 3, PLATE); ink(top, 4, hex("FFE600"))
	sticker(top, "Fire", d.fireIcon, 140, 70, 64, 5, nil, thin[d.fireIcon])
	text(top, "Text", "TOP SPEED!", 140, 128, 34, 6, hex("FFE600"))
	top.Visible = false
	sticker(s, "Arrow", M.ART.arrow, 380, 258, 64, 5)
	text(s, "Note", "SECONDS TO BURN YOUR FULL BAG", 380, 368, 18, 5, SOFT)
	shadow(s, "Buy", 230, 390, 300, 64, 16, 3)
	local b = button(s, "Buy", 230, 390, 300, 64, 16, M.COLOR.btnLime, 4, { plain = true, action = "buy", offer = d.upgradeId or "BurnSpeed" })
	text(b, "Label", "UPGRADE", 22, 29, 30, b.ZIndex + 2, WHITE, "left")
	sticker(b, "Coin", d.tokenIcon, 172, 29, 38, b.ZIndex + 1, nil, thin[d.tokenIcon])
	text(b, "Price", "0", 194, 29, 30, b.ZIndex + 2, WHITE, "left")
	local mx = rect(s, "Maxed", 230, 390, 300, 64, 16, 3); grad(mx, M.COLOR.btnGold[1], M.COLOR.btnGold[2]); ink(mx, 4)
	text(mx, "Label", "MAXED!", 150, 30, 34, 4)
	mx.Visible = false
	return gui
end
-- data = { level, max, now, next (nil at the max), nowSecs, nextSecs, bag, cost, tokens, afford } (texts already formatted,
-- except level / max / cost / tokens)
function M.setFurnaceUpgrade(gui, data)
	local s = gui.Root.Stage
	local function set(parent, name, str)
		local l = parent:FindFirstChild(name)
		if l and l:IsA("TextLabel") and l.Text ~= str then l.Text = str end
		local dr = parent:FindFirstChild(name .. "Drop")
		if dr and dr:IsA("TextLabel") and dr.Text ~= str then dr.Text = str end
	end
	set(s.Balance, "Tokens", priceText(data.tokens or 0))
	set(s, "Level", string.format("LV %d/%d", data.level, data.max))
	M.setPips(s:FindFirstChild("Pips"), data.level)
	set(s.Now, "Speed", data.now)
	set(s.Now, "Secs", data.nowSecs)
	local maxed = data.next == nil
	s.Next.Visible = not maxed
	s.Top.Visible = maxed
	if not maxed then
		set(s.Next, "Speed", data.next)
		set(s.Next, "Secs", data.nextSecs or "")
	end
	set(s, "Note", string.format("SECONDS TO BURN YOUR FULL BAG (%s ITEMS)", data.bag))
	s.Buy.Visible = not maxed
	s.BuyShadow.Visible = not maxed
	s.Maxed.Visible = maxed
	if not maxed then
		local pal = if data.afford then M.COLOR.btnLime else M.COLOR.btnGrey
		s.Buy.BackgroundColor3 = pal[3]
		local g = s.Buy.Face:FindFirstChildOfClass("UIGradient")
		if g then g.Color = ColorSequence.new(pal[1], pal[2]) end
		set(s.Buy, "Label", if data.afford then "UPGRADE" else "NEED")
		set(s.Buy, "Price", priceText(data.cost or 0))
	end
end

M.kit = { new = new, round = round, ink = ink, grad = grad, rect = rect, text = text, art = art, shadow = shadow, sticker = sticker, rays = rays, button = button, closeButton = closeButton, headerPill = headerPill, fitText = fitText, wrapText = wrapText, priceText = priceText, screen = screen, lobbyWindow = lobbyWindow }
return M
