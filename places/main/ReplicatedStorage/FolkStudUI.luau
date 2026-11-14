--[[ FolkStudUI (ModuleScript): white stud menus for Roblox, Folk Stud UI style.
	Weekend Heist copy: the kit's helpers, left rail and runtime, trimmed to what this game uses, plus two game screens built
	with the same helpers and rules: M.heist (in-game HUD) and M.upgrade (upgrade window, laid out like the kit's Rebirth window).
	Build in Edit mode into StarterGui; the HUD LocalScript binds them at runtime.

	M.live(gui, { close = fn, upgrade = fn })     M.hudLive(hud, { FolkUpgrade = gui })
	M.show(gui, on), M.pop(gui), M.setBar(gui, frac, secs), M.setUpgrade(gui, data)
]]
local M = {}
local TS = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local RunService, GuiService = game:GetService("RunService"), game:GetService("GuiService")
local hex, WHITE, BLACK = Color3.fromHex, Color3.new(1, 1, 1), Color3.new(0, 0, 0)

local STUD = "rbxassetid://3014551673"   -- public decal 3014551680, 2 x 2 studs per image
local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
local TEXT_STROKE, TEXT_JOIN = 3.7, Enum.LineJoinMode.Bevel   -- Round closes the holes in letters like O, Miter throws spikes off corners
M.FONT = FONT

M.ART = { star = "rbxassetid://140461427372196", arrow = "rbxassetid://133041450497410", rays = "rbxassetid://101267161684975" }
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
local function studs(parent, tile, tr, r, z)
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
local function closeButton(parent, x, y)
	-- no studs on the X
	local c = button(parent, "Close", x, y, 66, 70, 12, M.COLOR.red, 9, { plain = true, action = "close" })
	text(c, "X", "X", 33, 32, 56, 10)
	return c
end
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
	-- left centre: tokens and gems
	local cur = new("Frame", { Name = "Currency", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 24, 0.5, 0), Size = UDim2.fromOffset(260, 150) }, gui)
	new("UIScale", { Name = "Fit" }, cur)
	local cs = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, cur)
	new("UIScale", { Name = "Pop" }, cs)
	sticker(cs, "TokenIcon", cfg.tokenIcon, 36, 38, 64, 4, nil, thin[cfg.tokenIcon])
	text(cs, "Tokens", "0", 80, 38, 40, 5, hex("FFE600"), "left")
	sticker(cs, "GemIcon", cfg.gemIcon, 36, 110, 62, 4, nil, thin[cfg.gemIcon])
	text(cs, "Gems", "0", 80, 110, 40, 5, hex("2FD0FF"), "left")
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
-- show one tab's list; the selected tab gets a thick gold outline (white disappears on the white sheet)
function M.setTab(gui, key)
	local s = gui.Root.Stage
	for _, c in s:GetChildren() do
		if c:IsA("ScrollingFrame") and c.Name:sub(1, 3) == "Sec" then
			c.Visible = c.Name == "Sec" .. key
		elseif c:IsA("TextButton") and c.Name:sub(1, 3) == "Tab" then
			local o = c:FindFirstChild("Outline")
			local on = c.Name == "Tab" .. key
			if o then
				o.Color = on and hex("FFE600") or BLACK
				o.Thickness = on and 6 or 4
			end
		end
	end
	gui:SetAttribute("Tab", key)
end
-- data = { level, max, valueText, cost, maxed }
function M.setUpgradeRow(gui, id, data)
	for _, sec in gui.Root.Stage:GetChildren() do
		local f = sec:IsA("ScrollingFrame") and sec:FindFirstChild("Row" .. id)
		if f then
			local track = f.Track
			local frac = data.level / math.max(data.max, 1)
			TS:Create(track.Fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(math.max(26, frac * track.Size.X.Offset), 26) }):Play()
			track.Level.Text = string.format("Lv %d/%d", data.level, data.max)
			f.Value.Text = data.valueText or ""
			f.Buy.Visible = not data.maxed
			f.Maxed.Visible = data.maxed == true
			f.Buy.Price.Text = tostring(data.cost or 0)
		end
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

------------------------------------------------------------------ runtime
local BACK = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local QUICK = TweenInfo.new(0.07, Enum.EasingStyle.Quad)
function M.pop(gui)
	local p = gui.Root.Stage.Pop
	p.Scale = 0.8
	TS:Create(p, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end
local function blurEffect()
	local b = Lighting:FindFirstChild("FolkStudBlur")
	if not b then b = Instance.new("BlurEffect"); b.Name = "FolkStudBlur"; b.Size = 0; b.Parent = Lighting end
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
function M.show(gui, on)
	local turn = (gui:GetAttribute("ShowTurn") or 0) + 1
	gui:SetAttribute("ShowTurn", turn)
	TS:Create(blurEffect(), TweenInfo.new(0.25), { Size = on and 18 or 0 }):Play()
	if on then
		gui.Enabled = true
		M.pop(gui)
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
	local root, s = gui.Root, gui.Root.Stage
	for _, b in ipairs(gui:GetDescendants()) do
		if b:IsA("TextButton") and b:GetAttribute("Pressable") then
			local pop = b:FindFirstChild("Pop")
			local function to(v, info) TS:Create(pop, info or BACK, { Scale = v }):Play() end
			local icon = b:FindFirstChild("Icon")
			local base = icon and icon.Rotation or 0
			local function tilt(v) if icon then TS:Create(icon, BACK, { Rotation = base + v }):Play() end end
			b.MouseEnter:Connect(function() to(1.06); tilt(8) end)
			b.MouseLeave:Connect(function() to(1); tilt(0) end)
			b.MouseButton1Down:Connect(function() to(0.94, QUICK) end)
			b.MouseButton1Up:Connect(function() to(1.06) end)
			local action = b:GetAttribute("Action")
			if action then
				b.Activated:Connect(function()
					if action == "close" and not on.close then M.show(gui, false)
					elseif on[action] then on[action](b:GetAttribute("Offer")) end
				end)
			end
		end
	end
	-- the camera's size is near zero for a moment at Play start, so this reruns on every change and only ever touches Fit
	local function fit()
		local v = workspace.CurrentCamera.ViewportSize
		local ref = gui:GetAttribute("FitHeight")
		root.Fit.Scale = ref and math.clamp(v.Y / ref, 0.6, 1) or math.min(1, v.Y / gui:GetAttribute("NeedH"), (v.X - 16) / gui:GetAttribute("NeedW"))
	end
	fit()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	-- idle life: everything is found by attribute, and it only runs while this screen is open
	local spin, float, wiggle = {}, {}, {}
	for _, o in ipairs(gui:GetDescendants()) do
		if o:GetAttribute("Spin") then table.insert(spin, o) end
		if o:GetAttribute("Float") then table.insert(float, o) end
		if o:GetAttribute("Wiggle") then table.insert(wiggle, o) end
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
		end)
	end
	if gui.Enabled and gui:GetAttribute("FolkStud") ~= "hud" then M.show(gui, true) end
end

return M
