--!nonstrict
--[[ FolkXmasUI (ModuleScript): the Christmas update's windows, built in Edit mode into StarterGui with FolkStudUI's own helpers
	(FolkStudUI.kit). Agent A, 2026-12-18, record A-2026-12-18-xu18-19-xmas-ui. Mockups: weekend-heist/workshop/review/ui (s2, s3, s6).

	M.crates(parent, cfg)   -> WH_LobbyCrates (Enabled = false). Stage.Wide (PC, tablet) and Stage.Compact (phone), each with the same names:
		Shop      Balance (Cane, Value), CratePanel (Gift, Title, Sub, PricePlate, Open, Odds, PityEpic, PityTool: Label, Track.Fill),
		          PacksArea (Head, Pack1..5: Bonus, Cane, Canes, Crates, Buy (Price), Odds; Wide also Info, Foot), PacksOff, Info, Foot
		Odds      Pity A / B (Title, Text), Heading, Cols (ColA, ColB, ColC) or Scroll (ColA, ColB), How (Text), Foot
		Fixed     the restricted fixed-price shop: Balance, TabTool / TabWeapon / TabClass, Notice, Featured, Grid
		Notice    LOADING / closed / error plate: Head, Text
		Reveal    Back, Rays, Glow, Card (Art (Icon), Name, Rarity, NewTag, NewLine, Dup (Refund)), Collect, Again, Odds, BalanceLine
		Stage.Overlay: Dim, Confirm (CostRow, LeftRow, Text, Open, Odds, Cancel, Close)
		Gui.Templates: OddsRow, OddsHead, OddsRowC, OddsHeadC, FixedCard, FixedCardC (cloned by the client; M.oddsRow / M.oddsPool / M.fixedCard)
		Action names: close, open, odds (Offer crate or the pack key), pack (Offer CanePack1..5), confirm (Offer yes / no), collect, again,
		tab (Offer tool / weapon / class), buyfixed (Offer item key), packnext
	M.tile(parent, cfg)     -> WH_XmasTile (the lobby tile beside PLAY)
	M.banner(parent, cfg)   -> WH_XmasBanner (end-of-event banner)
	M.xmasHud(parent, cfg)  -> WH_XmasHud (the Blitz timer chip and the cane counter)
	The candy cane is drawn from frames until an uploaded icon exists (UiIcons attribute "cane" replaces the drawing).
]]
local RS = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local Folk = require(RS:WaitForChild("FolkStudUI"))
local K = Folk.kit
assert(K, "FolkXmasUI: FolkStudUI.kit is missing")
local new, round, ink, grad, rect, text, art, shadow, sticker, rays, button, fitText, wrapText, screen =
	K.new, K.round, K.ink, K.grad, K.rect, K.text, K.art, K.shadow, K.sticker, K.rays, K.button, K.fitText, K.wrapText, K.screen
local hex, WHITE, BLACK = Color3.fromHex, Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local COLOR, WIN = Folk.COLOR, Folk.WIN
local GOLD_TEXT, SOFT, DARK, LIME = hex("FFD84A"), hex("D8C8FF"), hex("1B0732"), hex("A6F25A")
local PLATE, ROW_TOP, ROW_BOT = WIN.plate, WIN.row[1], WIN.row[2]
local V2, U = Vector2.new, UDim2.fromOffset
local ROBUX_ICON = "rbxasset://textures/ui/common/robux.png"

local M = {}
M.SIZE = { Wide = V2(1620, 960), Compact = V2(1180, 580) }
M.NEED = { Wide = V2(1644, 984), Compact = V2(1192, 594) }
M.RARITY = {
	common = { label = "COMMON", main = hex("8E8AA3"), top = hex("BCB9CC"), pal = COLOR.btnGrey },
	rare = { label = "RARE", main = hex("2193EA"), top = hex("6FD0FF"), pal = COLOR.btnBlue },
	epic = { label = "EPIC", main = hex("A020F0"), top = hex("C07CFF"), pal = COLOR.btnPurple },
	legendary = { label = "LEGENDARY", main = hex("FF9A00"), top = hex("FFE04A"), pal = COLOR.btnGold },
}
-- placeholder pictures per pool until the real item art exists (UiIcons names)
M.POOL_ICON = { toolCommon = "handTool", toolRare = "handTool", exclusiveEpic = "handTool", weaponSkin = "fire", class = "crown", tool = "gauntlet", gems = "gem" }
M.HEAD_RED = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FF8A6A")), ColorSequenceKeypoint.new(0.6, hex("F0412F")), ColorSequenceKeypoint.new(1, hex("C81F1F")) })
M.HEAD_GOLD = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE56B")), ColorSequenceKeypoint.new(0.55, hex("FFBF1F")), ColorSequenceKeypoint.new(1, hex("FF9D12")) })

local function icons(cfg)
	if cfg and cfg.icons then return cfg.icons end
	local f, r = RS:FindFirstChild("UiIcons"), {}
	if f then
		for k, v in pairs(f:GetAttributes()) do
			if type(v) == "string" then r[k] = v end
		end
	end
	return r
end
local function measure(str, size)
	local ok, v = pcall(function() return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, V2(100000, 100000)).X end)
	return (if ok then v else #str * size * 0.6) + 4
end
local function fresh(parent, name)
	local o = parent:FindFirstChild(name)
	if o then o:Destroy() end
end

-- the candy cane, drawn from rounded bars (white with red bands, black outline) until an uploaded icon exists
local CANE_PARTS = { { 0.22, 0.06, 0.60, 0.22 }, { 0.22, 0.06, 0.24, 0.44 }, { 0.58, 0.06, 0.24, 0.90 } }
local function cane(parent, name, cx, cy, size, z, ic)
	if ic and ic.cane then return art(parent, name, ic.cane, cx, cy, size, z) end
	local h = new("Frame", { Name = name, BackgroundTransparency = 1, AnchorPoint = V2(0.5, 0.5), Position = U(cx, cy), Size = U(size, size), ZIndex = z }, parent)
	h:SetAttribute("CaneDrawn", true)
	local e = math.max(1.5, size * 0.06)
	for i, p in ipairs(CANE_PARTS) do
		local x, y, w, hh = p[1] * size, p[2] * size, p[3] * size, p[4] * size
		rect(h, "Ink" .. i, x - e, y - e, w + 2 * e, hh + 2 * e, (math.min(w, hh) + 2 * e) / 2, z, BLACK)
	end
	for i, p in ipairs(CANE_PARTS) do
		local x, y, w, hh = p[1] * size, p[2] * size, p[3] * size, p[4] * size
		local f = rect(h, "Part" .. i, x, y, w, hh, math.min(w, hh) / 2, z + 1, WHITE)
		f.ClipsDescendants = true
		local thick, long = math.min(w, hh) * 0.5, math.max(w, hh)
		local along = long * 0.18
		while along < long * 0.84 do
			local b = rect(f, "Band", 0, 0, thick, long * 1.6, nil, z + 2, hex("E02424"))
			b.AnchorPoint = V2(0.5, 0.5); b.Rotation = 40
			b.Position = if w > hh then U(along, hh / 2) else U(w / 2, along)
			along += thick * 2
		end
	end
	return h
end
M.cane = cane

local function plateBox(p, name, x, y, w, h, z, r)
	local f = rect(p, name, x, y, w, h, r or 14, z or 3, PLATE); ink(f, 3)
	return f
end
local function panelRow(p, name, x, y, w, h, r, z)
	local f = rect(p, name, x, y, w, h, r or 16, z or 2); ink(f, 4); grad(f, ROW_TOP, ROW_BOT)
	return f
end
-- a balance: dark pill, the cane and the number (Value)
local function balance(p, name, x, y, w, h, size, z, ic)
	local f = rect(p, name, x, y, w, h, h / 2, z, hex("28094A")); ink(f, 3)
	cane(f, "Cane", h * 0.62, h / 2, h * 0.78, z + 1, ic)
	fitText(f, "Value", "0", h * 1.08, h / 2, w - h * 1.08 - 14, size, z + 1, WHITE, "left")
	return f
end
local function holder(p, name, x, y, w, h)
	return new("Frame", { Name = name, BackgroundTransparency = 1, Position = U(x or 0, y or 0), Size = if w then U(w, h) else UDim2.fromScale(1, 1), Visible = false }, p)
end
local function robuxGlyph(price, size)
	local g = new("ImageLabel", { Name = "Robux", BackgroundTransparency = 1, Image = ROBUX_ICON, ScaleType = Enum.ScaleType.Fit, AnchorPoint = V2(1, 0.5),
		Position = UDim2.new(0, -6, 0.5, 0), Size = U(size, size), ZIndex = price.ZIndex + 1 }, price)
	g:SetAttribute("Glyph", true)
	return g
end
-- pity bar: a dark plate, a rich-text line (Label) and a fill track (Track.Fill)
local function pityBar(p, name, x, y, w, h, size, col, z, trackH)
	local f = plateBox(p, name, x, y, w, h, z)
	local lab = fitText(f, "Label", "", 14, h * 0.34, w - 28, size, z + 1, WHITE, "left"); lab.RichText = true
	local track = rect(f, "Track", 14, h - trackH - 14, w - 28, trackH, trackH / 2, z + 1, hex("0B0319")); ink(track, 2)
	local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = col, ZIndex = z + 2 }, track)
	round(fill, trackH / 2)
	return f
end

------------------------------------------------------------------ one pack card (Pack1..5)
local function packCard(p, i, x, y, w, h, compact, ic)
	local c = panelRow(p, "Pack" .. i, x, y, w, h, 16, 3)
	c:SetAttribute("Key", "CanePack" .. i)
	local bw, bh = if compact then 84 else 88, if compact then 38 else 36
	local b = rect(c, "Bonus", w - bw - 6, -6, bw, bh, 10, 8, hex("1F7A2B")); ink(b, 3)
	fitText(b, "Text", "+0%", bw / 2, bh / 2, bw - 8, if compact then 24 else 24, 9, WHITE)
	local by, bhh, oy, oh
	if compact then
		cane(c, "Cane", w / 2, 50, 64, 5, ic)
		text(c, "Canes", "0", w / 2, 112, 38, 5)
		fitText(c, "Crates", "= 1 CRATE", w / 2, 150, w - 16, 24, 5, LIME)
		by, bhh, oy, oh = 168, 80, 254, 80
	else
		cane(c, "Cane", w / 2, 82, 98, 5, ic)
		text(c, "Canes", "0", w / 2, 172, 46, 5)
		fitText(c, "CanesWord", "CANES", w / 2, 216, w - 20, 27, 5, SOFT)
		fitText(c, "Crates", "= 1 CRATE", w / 2, 252, w - 16, 25, 5, LIME)
		by, bhh, oy, oh = 292, 74, 384, 74 -- (round 4) 74 high: 45 px at the tablet's 0.61
	end
	local buy = button(c, "Buy", 12, by, w - 24, bhh, 12, COLOR.btnLime, 4, { action = "pack", offer = "CanePack" .. i, lip = 5, plain = true })
	local ic2 = math.floor(bhh * 0.5)
	local price = text(buy, "Price", "0", (w - 24) / 2 + ic2 / 2 + 3, (bhh - 5) / 2, if compact then 34 else 36, buy.ZIndex + 2)
	robuxGlyph(price, ic2)
	local od = button(c, "Odds", 12, oy, w - 24, oh, 12, COLOR.btnBlue, 4, { action = "odds", offer = "CanePack" .. i, lip = 4, plain = true })
	text(od, "Label", "ODDS", (w - 24) / 2, (oh - 4) / 2, if compact then 28 else 28, od.ZIndex + 2)
	return c
end

------------------------------------------------------------------ the shop view
local function shopView(S, compact, ic)
	local W, H = if compact then 1180 else 1620, if compact then 560 else 950
	Folk.kitWindow(S, 0, 0, W, H, "Christmas crates", nil, nil, nil)
	balance(S, "Balance", W - 64 - 12 - (if compact then 176 + 16 else 184 + 12), 11, if compact then 176 else 184, 44, 26, 3, ic) -- 16 px (phone) / 24 px left of the X
	local lp
	if compact then
		lp = panelRow(S, "CratePanel", 16, 84, 336, 458, 18, 2)
		sticker(lp, "Gift", ic.gift, 168, 66, 112, 4)
		text(lp, "Title", "CHRISTMAS CRATE", 168, 150, 30, 5)
		local pr = plateBox(lp, "PricePlate", 64, 176, 208, 52, 4); cane(pr, "Cane", 38, 26, 38, 5, ic)
		fitText(pr, "Value", "750", 66, 26, 130, 32, 5, WHITE, "left")
		local ob = button(lp, "Open", 14, 242, 212, 82, 14, COLOR.btnLime, 4, { action = "open", lip = 6, plain = true })
		text(ob, "Label", "OPEN", 106, 38, 46, 6)
		local od = button(lp, "Odds", 238, 242, 84, 82, 14, COLOR.btnBlue, 4, { action = "odds", offer = "crate", lip = 6, plain = true })
		text(od, "Label", "ODDS", 42, 36, 26, 6)
		pityBar(lp, "PityEpic", 14, 334, 308, 56, 22, hex("C07CFF"), 3, 10)
		pityBar(lp, "PityTool", 14, 396, 308, 56, 22, GOLD_TEXT, 3, 10)
	else
		lp = panelRow(S, "CratePanel", 30, 88, 520, 800, 18, 2)
		sticker(lp, "Gift", ic.gift, 260, 132, 200, 4)
		text(lp, "Title", "CHRISTMAS CRATE", 260, 262, 46, 5)
		text(lp, "Sub", "1 RANDOM ITEM", 260, 306, 26, 5, SOFT)
		local pr = plateBox(lp, "PricePlate", 130, 334, 260, 60, 4); cane(pr, "Cane", 44, 30, 44, 5, ic)
		fitText(pr, "Value", "750", 76, 30, 170, 38, 5, WHITE, "left")
		local ob = button(lp, "Open", 20, 416, 330, 98, 16, COLOR.btnLime, 4, { action = "open", lip = 7, plain = true })
		text(ob, "Label", "OPEN", 165, 45, 56, 6)
		local od = button(lp, "Odds", 370, 416, 130, 98, 16, COLOR.btnBlue, 4, { action = "odds", offer = "crate", lip = 7, plain = true })
		text(od, "Label", "ODDS", 65, 45, 34, 6)
		pityBar(lp, "PityEpic", 20, 536, 480, 100, 28, hex("C07CFF"), 3, 14)
		pityBar(lp, "PityTool", 20, 648, 480, 100, 28, GOLD_TEXT, 3, 14)
	end
	local pa = new("Frame", { Name = "PacksArea", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, S)
	local x0 = if compact then 366 else 574
	local head = text(pa, "Head", "GET CANES", x0, if compact then 104 else 114, if compact then 34 else 40, 3, WHITE, "left")
	local sub = text(pa, "Sub", "(FOR MORE CRATES)", x0 + measure("GET CANES", if compact then 34 else 40) + 16, if compact then 106 else 116, if compact then 26 else 24, 3, SOFT, "left")
	if compact then
		local sc = new("ScrollingFrame", { Name = "PackScroll", BackgroundTransparency = 1, Position = U(x0, 126), Size = U(690, 352), CanvasSize = U(5 * 224 - 12, 0),
			ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X, ClipsDescendants = true, ZIndex = 2, BorderSizePixel = 0 }, pa)
		for i = 1, 5 do packCard(sc, i, (i - 1) * 224, 10, 212, 340, true, ic) end
		local nx = button(pa, "PackNext", x0 + 704, 224, 90, 130, 16, COLOR.btnLime, 4, { action = "packnext", lip = 6, plain = true })
		text(nx, "Label", ">", 45, 60, 56, 6)
		local info = wrapText(S, "Info", "", x0, 478, 798, 72, 26, 3, hex("F0E8FF"))
		info.TextYAlignment = Enum.TextYAlignment.Top
		local off = panelRow(S, "PacksOff", x0, 126, 798, 340, 16, 3); off.Visible = false
		fitText(off, "Head", "CANE PACKS HAVE ENDED", 399, 70, 740, 40, 4, GOLD_TEXT)
		wrapText(off, "Text", "", 30, 110, 738, 200, 28, 4, WHITE).TextXAlignment = Enum.TextXAlignment.Center
	else
		for i = 1, 5 do packCard(pa, i, x0 + (i - 1) * 208, 148, 192, 470, false, ic) end
		local info = panelRow(S, "Info", x0, 634, 1026, 130, 16, 3)
		wrapText(info, "Text", "", 18, 12, 990, 108, 28, 4, hex("F0E8FF"))
		local foot = plateBox(S, "Foot", x0, 776, 1026, 100, 3)
		cane(foot, "Cane", 44, 50, 50, 5, ic)
		fitText(foot, "Text", "", 84, 50, 920, 32, 5, WHITE, "left")
		local off = panelRow(S, "PacksOff", x0, 100, 1026, 520, 16, 3); off.Visible = false
		fitText(off, "Head", "CANE PACKS HAVE ENDED", 513, 150, 960, 52, 4, GOLD_TEXT)
		wrapText(off, "Text", "", 40, 220, 946, 260, 34, 4, WHITE).TextXAlignment = Enum.TextXAlignment.Center
	end
end

------------------------------------------------------------------ the odds view: two pity cards, every pool's rows (cloned by the client), the rules
local function column(p, name, x, y, w, h, pad)
	local c = new("ScrollingFrame", { Name = name, BackgroundTransparency = 1, Position = U(x, y), Size = U(w, h), CanvasSize = U(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6, ScrollBarImageColor3 = GOLD_TEXT, ScrollingDirection = Enum.ScrollingDirection.Y, BorderSizePixel = 0, ZIndex = 2 }, p)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, pad or 6) }, c)
	return c
end
local function oddsView(O, compact, ic)
	local W, H = if compact then 1180 else 1620, if compact then 560 else 950
	Folk.kitWindow(O, 0, 0, W, H, "Odds - Christmas crate", nil, nil, nil)
	if compact then
		for i, d in ipairs({ { "PityA", 16, 566 }, { "PityB", 598, 566 } }) do
			local f = plateBox(O, d[1], d[2], 78, d[3], 62, 3)
			fitText(f, "Title", "", 14, 31, d[3] - 28, 26, 4, WHITE, "left").RichText = true
		end
		local sure = plateBox(O, "Sure", 16, 146, 1148, 74, 3)
		wrapText(sure, "Text", "", 14, 3, 1120, 68, 26, 4, SOFT)
		-- (round 4) the scroll bar is 18 design px wide and gold (the list shows 4 of 9 rows: the bar is the hint that more is below). Roblox's own
		-- bar image draws a dull tan (measured), so the native bar only reserves the 18 px (VerticalScrollBarInset, image hidden) and ScrollTrack /
		-- ScrollThumb draw the gold bar; CrateWindow sizes the thumb from the scroll frame. The columns are 556 wide
		local sc = new("ScrollingFrame", { Name = "Scroll", BackgroundTransparency = 1, Position = U(16, 226), Size = U(1148, 240), CanvasSize = U(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 18, ScrollBarImageColor3 = GOLD_TEXT, ScrollBarImageTransparency = 1, VerticalScrollBarInset = Enum.ScrollBarInset.Always,
			ScrollingDirection = Enum.ScrollingDirection.Y, BorderSizePixel = 0, ZIndex = 2 }, O)
		for i, n in ipairs({ "ColA", "ColB" }) do
			local c = new("Frame", { Name = n, BackgroundTransparency = 1, Position = U((i - 1) * 568, 0), Size = U(556, 0), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 2 }, sc)
			new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, c)
		end
		-- (review 2026-12-18) the list ends 6 px above the footer (no half row behind the text); the footer text is two lines
		local tr = rect(O, "ScrollTrack", 16 + 1148 - 18, 226, 18, 240, 9, 3, hex("0B0319")); ink(tr, 2)
		rect(tr, "ScrollThumb", 3, 0, 12, 60, 6, 4, GOLD_TEXT)
		-- (round 4) the footer has three lines now (it ends with "Scroll for every item.")
		wrapText(O, "Foot", "", 16, 470, 1148, 88, 26, 3, SOFT)
	else
		for i, d in ipairs({ { "PityA", 30, 760 }, { "PityB", 806, 784 } }) do
			local f = plateBox(O, d[1], d[2], 78, d[3], 120, 3)
			fitText(f, "Title", "", 20, 34, d[3] - 40, 36, 4, WHITE, "left").RichText = true
			wrapText(f, "Text", "", 20, 62, d[3] - 40, 54, 26, 4, SOFT)
		end
		fitText(O, "Heading", "ODDS FOR EVERY ITEM", 30, 222, 1540, 28, 3, WHITE, "left")
		column(O, "ColA", 30, 244, 503, 655, 4)
		column(O, "ColB", 552, 244, 505, 655, 4)
		column(O, "ColC", 1074, 244, 504, 212, 4)
		local how = plateBox(O, "How", 1074, 464, 504, 374, 3)
		fitText(how, "Head", "HOW IT WORKS", 16, 28, 400, 28, 4, GOLD_TEXT, "left")
		wrapText(how, "Text", "", 16, 54, 472, 312, 25, 4, WHITE)
		fitText(O, "Foot", "", 810, 924, 1500, 26, 3, SOFT)
	end
end

------------------------------------------------------------------ the restricted fixed-price shop (items bought with earned canes only)
local function iconPlate(p, name, x, y, s, z)
	local f = rect(p, name, x, y, s, s, s * 0.22, z, WHITE); ink(f, 3); grad(f, hex("BCB9CC"), hex("8E8AA3"))
	new("ImageLabel", { Name = "Glyph", BackgroundTransparency = 1, Image = "", ScaleType = Enum.ScaleType.Fit, AnchorPoint = V2(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.64, 0.64), ZIndex = z + 1 }, f)
	return f
end
local function chipBox(p, name, cx, y, w, h, size, z)
	local c = rect(p, name, cx - w / 2, y, w, h, 9, z, hex("8E8AA3")); ink(c, 2); grad(c, hex("BCB9CC"), hex("8E8AA3"))
	fitText(c, "Label", "COMMON", w / 2, h / 2, w - 8, size, z + 1, WHITE)
	return c
end
local function priceBox(p, cx, y, w, h, size, z, ic)
	local pr = plateBox(p, "PricePlate", cx - w / 2, y, w, h, z); cane(pr, "Cane", h * 0.62, h / 2, h * 0.74, z + 1, ic)
	fitText(pr, "Value", "0", h * 1.05, h / 2, w - h * 1.05 - 10, size, z + 1, WHITE, "left")
	return pr
end
local function buyButton(p, x, y, w, h, size, z)
	local b = button(p, "Buy", x, y, w, h, 12, COLOR.btnGrey, z, { action = "buyfixed", lip = 5, plain = true })
	fitText(b, "Label", "", w / 2, (h - 5) / 2, w - 20, size, b.ZIndex + 2)
	return b
end
local function wrapCaption(l, w, h)
	l.TextWrapped = true
	l.Size = U(w, h)
	return l
end
local function fixedCard(p, compact, ic)
	local w, h = if compact then 272 else 364, if compact then 366 else 339
	local c = panelRow(p, "Card", 0, 0, w, h, 16, 2)
	if compact then
		iconPlate(c, "Icon", 88, 12, 96, 3)
		-- (round 4) a long item name wraps to two lines at the 14 px floor instead of running past the card ("Northern Lights Gauntlet" did)
		wrapCaption(fitText(c, "Caption", "", w / 2, 140, w - 16, 20, 3, WHITE), w - 16, 56)
		chipBox(c, "Chip", w / 2, 172, 128, 32, 22, 3)
		priceBox(c, w / 2, 214, 208, 52, 30, 3, ic)
		buyButton(c, 14, 276, w - 28, 80, 24, 4)
	else
		-- (review 2026-12-18) the BUY button is 78 design px high: still 44 px on a tablet at the 0.58 fit
		iconPlate(c, "Icon", 132, 10, 100, 3)
		fitText(c, "Caption", "", w / 2, 128, w - 20, 30, 3, WHITE)
		chipBox(c, "Chip", w / 2, 150, 132, 30, 20, 3)
		priceBox(c, w / 2, 188, 196, 44, 30, 3, ic)
		buyButton(c, 16, 244, w - 32, 78, 28, 4)
	end
	return c
end
local function featuredCard(p, compact, ic)
	local w, h = if compact then 290 else 424, if compact then 380 else 700
	local c = panelRow(p, "Featured", if compact then 16 else 30, if compact then 164 else 218, w, h, 16, 2)
	local o = c:FindFirstChildOfClass("UIStroke"); if o then o.Color = GOLD_TEXT end
	local tag = rect(c, "Tag", (w - (if compact then 240 else 300)) / 2, if compact then 10 else 14, if compact then 240 else 300, if compact then 40 else 44, 10, 4, hex("FFB41F")); ink(tag, 3)
	fitText(tag, "Label", "CHRISTMAS TOOL", (if compact then 120 else 150), (if compact then 20 else 22), (if compact then 224 else 280), if compact then 24 else 28, 5, Folk.INK_DARK).UIStroke.Enabled = false
	if compact then
		iconPlate(c, "Icon", 97, 58, 96, 3)
		wrapCaption(fitText(c, "Caption", "", w / 2, 178, w - 16, 20, 3, WHITE), w - 16, 50)
		priceBox(c, w / 2, 204, 210, 56, 32, 3, ic)
		buyButton(c, 14, 274, w - 28, 86, 26, 4)
	else
		iconPlate(c, "Icon", 102, 70, 220, 3)
		fitText(c, "Caption", "", w / 2, 334, w - 20, 44, 3, WHITE)
		wrapText(c, "Desc", "", 20, 370, w - 40, 110, 26, 3, SOFT).TextXAlignment = Enum.TextXAlignment.Center
		priceBox(c, w / 2, 520, 224, 62, 36, 3, ic)
		buyButton(c, 30, 598, w - 60, 80, 30, 4)
	end
	return c
end
local function fixedView(F, compact, ic)
	local W, H = if compact then 1180 else 1620, if compact then 560 else 950
	Folk.kitWindow(F, 0, 0, W, H, "Christmas shop", nil, nil, nil)
	balance(F, "Balance", W - 64 - 12 - (if compact then 176 + 16 else 184 + 12), 11, if compact then 176 else 184, 44, 26, 3, ic)
	local tabs = if compact then { { "TabTool", "TOOL SKINS", 16, 232, "tool" }, { "TabWeapon", "WEAPON SKINS", 260, 268, "weapon" }, { "TabClass", "CLASSES", 540, 176, "class" } }
		else { { "TabTool", "TOOL SKINS", 30, 262, "tool" }, { "TabWeapon", "WEAPON SKINS", 308, 288, "weapon" }, { "TabClass", "CLASSES", 612, 214, "class" } }
	for i, t in ipairs(tabs) do
		local th = if compact then 80 else 74 -- (round 4) 74 design px = 45 px on a tablet at 0.61
		shadow(F, t[1], t[3], 80, t[4], th, 11, 2)
		local b = button(F, t[1], t[3], 80, t[4], th, 11, if i == 1 then COLOR.tabOn else COLOR.plum, 3, { action = "tab", offer = t[5], lip = 4, plain = true })
		text(b, "Label", t[2], t[4] / 2, (th - 4) / 2, if compact then 26 else 30, b.ZIndex + 2)
		Folk.tabPaint(b, i == 1)
	end
	if compact then
		wrapText(F, "Notice", "", 740, 84, 424, 76, 26, 3, hex("F0E8FF"))
	else
		local nb = plateBox(F, "Notice", 30, 156, 1568, 54, 3)
		local dot = rect(nb, "Dot", 12, 11, 32, 32, 16, 4, hex("2193EA")); ink(dot, 2)
		text(dot, "I", "i", 16, 15, 24, 5)
		fitText(nb, "Text", "", 56, 27, 1496, 28, 4, WHITE, "left")
	end
	featuredCard(F, compact, ic)
	local gx, gy, gw, gh = if compact then 320 else 474, if compact then 164 else 218, if compact then 852 else 1132, if compact then 380 else 700
	local grid = new("ScrollingFrame", { Name = "Grid", BackgroundTransparency = 1, Position = U(gx, gy), Size = U(gw, gh), CanvasSize = U(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 8, ScrollBarImageColor3 = GOLD_TEXT, ScrollingDirection = Enum.ScrollingDirection.Y, BorderSizePixel = 0, ZIndex = 2, ClipsDescendants = true }, F)
	new("UIGridLayout", { SortOrder = Enum.SortOrder.LayoutOrder, CellSize = if compact then U(272, 366) else U(364, 339), CellPadding = U(if compact then 14 else 16, if compact then 14 else 16) }, grid)
	new("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 4), PaddingTop = UDim.new(0, 6) }, grid)
end

------------------------------------------------------------------ LOADING / closed / error plate
local function noticeView(N, compact)
	Folk.kitWindow(N, 0, 0, 760, 340, "Christmas crates", nil, nil, nil)
	fitText(N, "Head", "LOADING...", 380, 140, 700, 52, 3, GOLD_TEXT)
	wrapText(N, "Text", "", 40, 190, 680, 130, 30, 3, WHITE).TextXAlignment = Enum.TextXAlignment.Center
end

------------------------------------------------------------------ the reveal: rays, a rarity-coloured card, COLLECT / OPEN AGAIN / ODDS
local function revealView(R, compact, ic)
	local L = if compact then { cx = 285, cy = 290, cw = 470, ch = 520, cxx = 50, cyy = 30, ax = 45, ay = 24, aw = 380, ah = 236, icon = 170, nameY = 300, nameS = 44, rarY = 336, rarW = 170, rarH = 44, rarS = 26,
			lineY = 420, lineS = 26, dupY = 398, dupH = 70, tag = { -34, -28, 150, 60, 36 } }
		else { cx = 810, cy = 378, cw = 540, ch = 640, cxx = 540, cyy = 58, ax = 72, ay = 36, aw = 396, ah = 326, icon = 210, nameY = 410, nameS = 56, rarY = 452, rarW = 200, rarH = 46, rarS = 30,
			lineY = 548, lineS = 32, dupY = 520, dupH = 76, tag = { -40, -34, 184, 70, 44 } }
	local back = new("TextButton", { Name = "Back", Text = "", AutoButtonColor = false, BackgroundColor3 = hex("12061F"), BackgroundTransparency = 0.06, AnchorPoint = V2(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(4, 4), ZIndex = 1, Selectable = false }, R)
	back:SetAttribute("NoKit", true)
	rays(R, L.cx, L.cy, if compact then 1100 else 1600, 2, WHITE).ImageTransparency = 0.55
	local cw, ch = L.cw, L.ch
	local glow = rect(R, "Glow", L.cxx - 12, L.cyy - 12, cw + 24, ch + 24, 34, 3, hex("A020F0")); glow.BackgroundTransparency = 0.2
	local card = rect(R, "Card", L.cxx, L.cyy, cw, ch, 26, 4); ink(card, 5); grad(card, hex("42207A"), hex("1E0A3A"))
	local artp = rect(card, "Art", L.ax, L.ay, L.aw, L.ah, 18, 5, WHITE); ink(artp, 4); grad(artp, hex("C07CFF"), hex("7D34D6"))
	new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = "", ScaleType = Enum.ScaleType.Fit, AnchorPoint = V2(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = U(L.icon, L.icon), ZIndex = 6 }, artp)
	local tg = L.tag
	local nt = rect(card, "NewTag", tg[1], tg[2], tg[3], tg[4], 12, 9, COLOR.btnRed[2]); ink(nt, 4); nt.Rotation = -8; nt:SetAttribute("Wiggle", -8); nt.Visible = false
	text(nt, "Text", "NEW!", tg[3] / 2, tg[4] / 2, tg[5], 10)
	fitText(card, "Caption", "", cw / 2, L.nameY, cw - 40, L.nameS, 5, WHITE)
	local rar = rect(card, "Rarity", (cw - L.rarW) / 2, L.rarY, L.rarW, L.rarH, 10, 5, WHITE); ink(rar, 3); grad(rar, hex("C07CFF"), hex("7D34D6"))
	fitText(rar, "Label", "EPIC", L.rarW / 2, L.rarH / 2, L.rarW - 12, L.rarS, 6, WHITE)
	fitText(card, "NewLine", "", cw / 2, L.lineY, cw - 40, L.lineS, 5, SOFT)
	-- (round 4) 440 wide, and a 40 px gap after DUPLICATE (the label box is exactly the text): the word never touches the cane
	local dup = plateBox(card, "Dup", (cw - 440) / 2, L.dupY, 440, L.dupH, 5); dup.Visible = false
	local dw = measure("DUPLICATE", if compact then 26 else 28)
	fitText(dup, "Label", "DUPLICATE", 18, L.dupH / 2, dw, if compact then 26 else 28, 6, WHITE, "left")
	local dx = 18 + dw + 40
	cane(dup, "Cane", dx + 20, L.dupH / 2, 40, 6, ic)
	fitText(dup, "Refund", "+0 CANES", dx + 48, L.dupH / 2, 440 - dx - 60, if compact then 28 else 30, 6, LIME, "left")
	-- the buttons
	local bx, by, bw, bh
	local function againContents(b, w, h, size)
		local tw, pw = measure("OPEN AGAIN", size), measure("750", size) + 8
		local x0 = math.max(12, (w - (tw + 60 + pw)) / 2) -- label, cane and price centred on the button
		fitText(b, "Label", "OPEN AGAIN", x0 + tw / 2, (h - 6) / 2, tw + 4, size, b.ZIndex + 2)
		local cx0 = x0 + tw + 28
		cane(b, "Cane", cx0, (h - 6) / 2, 44, b.ZIndex + 2, ic)
		fitText(b, "Price", "750", cx0 + 32, (h - 6) / 2, pw + 8, size, b.ZIndex + 2, WHITE, "left")
	end
	if compact then
		local c = button(R, "Collect", 570, 50, 540, 104, 16, COLOR.btnLime, 5, { action = "collect", lip = 7, plain = true })
		text(c, "Label", "COLLECT", 270, 49, 48, c.ZIndex + 2)
		local a = button(R, "Again", 570, 178, 540, 104, 16, COLOR.btnBlue, 5, { action = "again", lip = 7, plain = true })
		againContents(a, 540, 104, 34)
		local o = button(R, "Odds", 570, 306, 170, 84, 14, COLOR.btnBlue, 5, { action = "odds", offer = "crate", lip = 6, plain = true })
		text(o, "Label", "ODDS", 85, 38, 30, o.ZIndex + 2)
		bx, by = 764, 332
	else
		local c = button(R, "Collect", 410, 770, 360, 92, 16, COLOR.btnLime, 5, { action = "collect", lip = 7, plain = true })
		text(c, "Label", "COLLECT", 180, 43, 52, c.ZIndex + 2)
		local a = button(R, "Again", 810, 770, 440, 92, 16, COLOR.btnBlue, 5, { action = "again", lip = 7, plain = true })
		againContents(a, 440, 92, 36)
		local o = button(R, "Odds", 1290, 779, 150, 74, 12, COLOR.btnBlue, 5, { action = "odds", offer = "crate", lip = 5, plain = true })
		text(o, "Label", "ODDS", 75, 34, 28, o.ZIndex + 2)
		bx, by = 680, 908
	end
	local bl = new("Frame", { Name = "BalanceLine", BackgroundTransparency = 1, Position = U(bx, by), Size = U(300, 40), ZIndex = 5 }, R)
	local ls = if compact then 26 else 28
	fitText(bl, "Label", "Balance", 0, 20, measure("Balance", ls), ls, 6, SOFT, "left")
	cane(bl, "Cane", measure("Balance", ls) + 26, 20, 36, 6, ic)
	fitText(bl, "Value", "0", measure("Balance", ls) + 52, 20, 150, ls, 6, WHITE, "left")
end

------------------------------------------------------------------ the open confirmation (over both layouts, over the reveal)
local function confirmBuild(ov, ic)
	local dim = new("TextButton", { Name = "Dim", Text = "", AutoButtonColor = false, BackgroundColor3 = BLACK, BackgroundTransparency = 0.45, AnchorPoint = V2(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(4, 4), ZIndex = 8, Visible = false, Selectable = false }, ov)
	dim:SetAttribute("NoKit", true)
	local cf = new("Frame", { Name = "Confirm", BackgroundTransparency = 1, AnchorPoint = V2(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = U(790, 489), ZIndex = 9, Visible = false }, ov)
	Folk.kitWindow(cf, 0, 0, 790, 480, "OPEN A CRATE?", nil, nil, { noClose = true })
	local x = K.closeButton(cf, 790 - 64, 9)
	x:SetAttribute("Action", "confirm"); x:SetAttribute("Offer", "no")
	-- the confirm is shown over the phone layout too: its X gets the same 80 x 80 box as the phone windows' X
	x.Size = U(80, 80)
	x.Position = U(738, 39)
	local xx, xxd = x:FindFirstChild("X"), x:FindFirstChild("XDrop")
	if xx then xx.Position = U(40, 38) end
	if xxd then xxd.Position = U(40, 42) end
	sticker(cf, "Gift", ic.gift, 130, 226, 176, 6)
	-- (polish) a fixed-shop buy (restricted account) shows the shop bag instead (CrateWindow.askConfirm swaps them)
	local giftR = sticker(cf, "GiftR", ic.shop, 130, 226, 176, 6)
	if giftR then giftR.Visible = false end
	text(cf, "Ask", "Open 1 Christmas Crate?", 256, 112, 36, 6, WHITE, "left")
	for _, d in ipairs({ { "CostRow", "Cost", 148 }, { "LeftRow", "You will have", 200 } }) do
		local row = new("Frame", { Name = d[1], BackgroundTransparency = 1, Position = U(256, d[3]), Size = U(500, 44), ZIndex = 6 }, cf)
		local lw = measure(d[2], 32)
		fitText(row, "Label", d[2], 0, 22, lw, 32, 6, WHITE, "left")
		cane(row, "Cane", lw + 24, 22, 40, 6, ic)
		fitText(row, "Value", "0", lw + 52, 22, 360 - lw, 32, 6, WHITE, "left")
		-- (review 2026-12-18) the confirm shows over the phone layout too: these fitted labels never shrink under 14 screen px
		for _, lb in ipairs({ row.Label, row.Value }) do
			local lim = lb:FindFirstChildOfClass("UITextSizeConstraint")
			if lim then lim.MinTextSize = math.min(lim.MaxTextSize, 14) end
		end
	end
	wrapText(cf, "Text", "You get 1 random item. Check the odds first.", 256, 254, 500, 70, 26, 6, SOFT)
	local ob = button(cf, "Open", 40, 336, 300, 92, 16, COLOR.btnLime, 5, { action = "confirm", offer = "yes", lip = 7, plain = true })
	text(ob, "Label", "OPEN", 150, 43, 54, ob.ZIndex + 2)
	local od = button(cf, "Odds", 358, 336, 176, 92, 16, COLOR.btnBlue, 5, { action = "odds", offer = "crate", lip = 7, plain = true })
	text(od, "Label", "ODDS", 88, 43, 36, od.ZIndex + 2)
	local cn = button(cf, "Cancel", 552, 336, 198, 92, 16, COLOR.btnRed, 5, { action = "confirm", offer = "no", lip = 7, plain = true })
	text(cn, "Label", "CANCEL", 99, 43, 38, cn.ZIndex + 2)
end

------------------------------------------------------------------ odds row and pool header templates (cloned by the client, M.oddsRow / M.oddsPool)
-- phone layouts: no fitted text may shrink below 14 SCREEN px (UITextSizeConstraint works in screen px under a UIScale, measured 2026-12-18:
-- a 23 px minimum at the 0.553 phone fit made 22 design px labels draw at 23 screen px and overflow their boxes); plain wrapped text
-- is built at 26 design px so it reads 14.4 px even at the smallest fit (667 x 375 = 0.553); close buttons get a bigger hit area
local function phoneSizes(root, closeOnly)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("UITextSizeConstraint") then
			if not closeOnly then d.MinTextSize = math.min(d.MaxTextSize, 14) end
		elseif d:IsA("TextButton") and d.Name == "Close" then
			-- 80 x 80 design px: the smallest phone fit is 0.553 (667 x 375: NeedW 1192 -> (667 - 8) / 1192), so that is still 44 px on the screen
			d.Size = U(80, 80)
			d.Position = U(d.Position.X.Offset - 4, 39)
			local x, xd = d:FindFirstChild("X"), d:FindFirstChild("XDrop")
			if x then x.Position = U(40, 38) end
			if xd then xd.Position = U(40, 42) end
		end
	end
end

-- (round 4) the Wide layout shows on tablets too (fit about 0.61 at 1024 px): FolkStudUI's hit-area growth only reached 64 design px there
-- (measured 39 px), so the X is 74 x 74 design px = 45 px at 0.61 (72 drew 43.9; every Wide button is 74+ high)
local function wideClose(root)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("TextButton") and d.Name == "Close" then
			d.Size = U(74, 74)
			d.Position = U(d.Position.X.Offset - 3, 38)
			local x, xd = d:FindFirstChild("X"), d:FindFirstChild("XDrop")
			if x then x.Position = U(37, 35) end
			if xd then xd.Position = U(37, 39) end
		end
	end
end

local function oddsRowT(p, compact)
	local w, h = if compact then 556 else 503, if compact then 44 else 32
	local f = rect(p, if compact then "OddsRowC" else "OddsRow", 0, 0, w, h, 10, 2); grad(f, ROW_TOP, ROW_BOT); ink(f, 2)
	local sw = h - 14
	local sq = rect(f, "Swatch", 8, 7, sw, sw, 6, 3, WHITE); ink(sq, 2)
	fitText(f, "Caption", "", sw + 20, h / 2, w - 150 - sw - 24, if compact then 26 else 23, 3, WHITE, "left")
	local pw = if compact then 138 else 112
	local pl = rect(f, "Pct", w - pw - 6, 4, pw, h - 8, 8, 3, PLATE)
	fitText(pl, "Text", "0%", pw / 2, (h - 8) / 2, pw - 8, if compact then 26 else 22, 4)
	return f
end
local function oddsHeadT(p, compact, ic)
	local w, h = if compact then 556 else 503, if compact then 50 else 38
	local f = rect(p, if compact then "OddsHeadC" else "OddsHead", 0, 0, w, h, 12, 2, WHITE); ink(f, 3); grad(f, hex("BCB9CC"), hex("8E8AA3"))
	local pw = if compact then 138 else 120
	local pl = rect(f, "Pct", w - pw - 6, 5, pw, h - 10, 9, 3, hex("4B475F"))
	fitText(pl, "Text", "0%", pw / 2, (h - 10) / 2, pw - 8, if compact then 28 else 26, 4)
	fitText(f, "Caption", "", 12, h / 2, if compact then 250 else 176, if compact then 28 else 24, 3, WHITE, "left")
	local own = new("Frame", { Name = "Own", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 3 }, f)
	if compact then
		cane(own, "Cane", 298, h / 2, 30, 4, ic)
		fitText(own, "Refund", "+0", 366, h / 2, 100, 26, 4, WHITE)
	else
		fitText(own, "Label", "IF OWNED", 232, h / 2, 96, 20, 4, WHITE) -- (round 5) 20 design px (was 17)
		cane(own, "Cane", 292, h / 2, 22, 4, ic)
		fitText(own, "Refund", "+0", 336, h / 2, 62, 22, 4, WHITE)
	end
	return f
end

------------------------------------------------------------------ helpers the client uses on the clones (presentation only: they show what the data layer returned)
function M.commas(n)
	local s = tostring(math.floor((n or 0) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (s:gsub("^,", ""))
end
local DIM = hex("A79BC4")
function M.oddsRow(tpl, row, compact)
	local f = tpl[if compact then "OddsRowC" else "OddsRow"]:Clone()
	f.Name = "Row_" .. tostring(row.key)
	f.Visible = true
	local r = M.RARITY[row.rarity] or M.RARITY.common
	f.Swatch.BackgroundColor3 = r.main
	f.Caption.Text = row.name
	f.Pct.Text.Text = row.text
	local zero = (row.percent or 0) <= 0
	f.Caption.TextColor3 = if zero then DIM else WHITE
	f.Pct.Text.TextColor3 = if zero then DIM else WHITE
	return f
end
function M.oddsPool(tpl, pool, compact)
	local f = tpl[if compact then "OddsHeadC" else "OddsHead"]:Clone()
	f.Name = "Pool_" .. tostring(pool.id)
	f.Visible = true
	local r = M.RARITY[pool.rarity] or M.RARITY.common
	f.UIGradient.Color = ColorSequence.new(r.top, r.main)
	f.Caption.Text = pool.name
	f.Pct.BackgroundColor3 = r.main:Lerp(BLACK, 0.5)
	f.Pct.Text.Text = pool.text
	local has = (pool.refund or 0) > 0
	f.Own.Visible = has
	if has then f.Own.Refund.Text = "+" .. M.commas(pool.refund) end
	local zero = (pool.percent or 0) <= 0
	f.Pct.Text.TextColor3 = if zero then DIM else WHITE
	f.Caption.TextColor3 = if zero then hex("E6E0F2") else WHITE
	return f
end
-- an item's picture plate, name, rarity chip and price (fixed-price shop cards, the featured card)
function M.paintItem(c, item, ic)
	local r = M.RARITY[item.rarity] or M.RARITY.common
	local plate = c:FindFirstChild("Icon")
	if plate then
		local g = plate:FindFirstChildOfClass("UIGradient")
		if g then g.Color = ColorSequence.new(r.top, r.main) end
		local glyph = plate:FindFirstChild("Glyph")
		if glyph then glyph.Image = (ic and ic[M.POOL_ICON[item.pool] or "handTool"]) or "" end
	end
	c.Caption.Text = item.name
	local chip = c:FindFirstChild("Chip")
	if chip then
		local g = chip:FindFirstChildOfClass("UIGradient")
		if g then g.Color = ColorSequence.new(r.top, r.main) end
		chip.Label.Text = r.label
	end
	c.PricePlate.Value.Text = M.commas(item.price)
end
function M.paintBuy(buy, kind, label)
	Folk.paintButton(buy, if kind == "buy" then COLOR.btnLime else COLOR.btnGrey)
	buy.Label.Text = label
	buy:SetAttribute("Kind", kind)
end
function M.fixedCard(tpl, item, compact, ic)
	local c = tpl[if compact then "FixedCardC" else "FixedCard"]:Clone()
	c.Name = "Item_" .. tostring(item.key)
	c.Visible = true
	M.paintItem(c, item, ic)
	c.Buy:SetAttribute("Offer", item.key)
	return c
end

------------------------------------------------------------------ WH_LobbyCrates
function M.crates(parent, cfg)
	cfg = cfg or {}
	local ic = icons(cfg)
	fresh(parent, "WH_LobbyCrates")
	local gui, s = screen(parent, "WH_LobbyCrates", M.SIZE.Wide.X, M.SIZE.Wide.Y, nil, "lobby")
	gui.Enabled = false
	gui.DisplayOrder = 30
	gui:SetAttribute("NeedW", M.NEED.Wide.X); gui:SetAttribute("NeedH", M.NEED.Wide.Y)
	gui:SetAttribute("Layout", "Wide")
	gui:SetAttribute("NoCompactCut", true)
	local tpl = new("Folder", { Name = "Templates" }, gui)
	oddsRowT(tpl, false); oddsRowT(tpl, true); oddsHeadT(tpl, false, ic); oddsHeadT(tpl, true, ic)
	fixedCard(tpl, false, ic).Name = "FixedCard"
	fixedCard(tpl, true, ic).Name = "FixedCardC"
	for _, t in ipairs(tpl:GetChildren()) do
		if t.Name:sub(-1) == "C" then phoneSizes(t) end
		t.Visible = false -- templates are only cloned: a Folder under a ScreenGui would otherwise draw them
	end
	-- Modal frees the first-person locked mouse while the window is open
	new("TextButton", { Name = "Modal", Modal = true, Text = "", BackgroundTransparency = 1, Size = U(1, 1), ZIndex = 1 }, s)
	for _, compact in ipairs({ false, true }) do
		local L = new("Frame", { Name = if compact then "Compact" else "Wide", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = not compact, ZIndex = 1 }, s)
		local shop = holder(L, "Shop")
		shop.Visible = true
		shopView(shop, compact, ic)
		oddsView(holder(L, "Odds"), compact, ic)
		fixedView(holder(L, "Fixed"), compact, ic)
		noticeView(holder(L, "Notice", if compact then 210 else 430, if compact then 110 else 260, 760, 349), compact)
		revealView(holder(L, "Reveal"), compact, ic)
		if compact then phoneSizes(L) else wideClose(L) end
	end
	local ov = new("Frame", { Name = "Overlay", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 20 }, s)
	confirmBuild(ov, ic)
	return gui
end

------------------------------------------------------------------ WH_XmasTile: the lobby tile beside PLAY (placed at runtime from WH_LobbyPlay)
function M.tile(parent, cfg)
	cfg = cfg or {}
	local ic = icons(cfg)
	fresh(parent, "WH_XmasTile")
	local gui = new("ScreenGui", { Name = "WH_XmasTile", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 11, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, parent)
	gui:SetAttribute("FolkStud", "hud"); gui:SetAttribute("FitHeight", 1080)
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = V2(1, 1), Position = UDim2.new(0.5, -160, 1, -22), Size = U(336, 126) }, gui)
	new("UIScale", { Name = "Fit" }, root)
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	shadow(s, "Tile", 22, 22, 300, 92, 16, 2)
	local b = button(s, "Tile", 22, 22, 300, 92, 16, COLOR.btnRed, 3, { action = "open", offer = "WH_LobbyCrates", lip = 6, plain = true })
	local z = b.ZIndex
	sticker(b, "Icon", ic.gift, 52, 44, 78, z + 1)
	-- (polish) the restricted variant shows the shop bag instead of the crate gift box (XmasTile swaps them)
	local iconR = sticker(b, "IconR", ic.shop, 52, 44, 78, z + 1)
	if iconR then iconR.Visible = false end
	text(b, "Title", "XMAS CRATES", 100, 30, 28, z + 2, WHITE, "left")
	cane(b, "Cane", 114, 64, 34, z + 2, ic)
	fitText(b, "Balance", "0", 138, 64, 150, 30, z + 2, WHITE, "left")
	text(b, "TitleR", "XMAS SHOP", 100, 32, 30, z + 2, WHITE, "left").Visible = false
	b.TitleRDrop.Visible = false
	fitText(b, "SubR", "FOR CANES", 100, 64, 190, 28, z + 2, hex("FFF6C8"), "left").Visible = false
	local nw = rect(b, "New", -14, -26, 98, 40, 10, z + 4, hex("1B2A7A")); ink(nw, 3); nw:SetAttribute("Wiggle", -8); nw.Rotation = -8
	nw.Outline.Color = GOLD_TEXT
	text(nw, "Text", "NEW!", 49, 19, 26, z + 5)
	for _, d in ipairs(gui:GetDescendants()) do
		if d:IsA("UITextSizeConstraint") then d.MinTextSize = math.min(d.MaxTextSize, 14) end -- (round 4) never under 14 screen px
	end
	return gui
end

------------------------------------------------------------------ WH_XmasBanner: the end-of-event banner (title, text, GO TO SHOP)
function M.banner(parent, cfg)
	cfg = cfg or {}
	fresh(parent, "WH_XmasBanner")
	local gui = new("ScreenGui", { Name = "WH_XmasBanner", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 12, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, parent)
	gui:SetAttribute("FolkStud", "hud"); gui:SetAttribute("FitHeight", 1080)
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = V2(0.5, 0), Position = UDim2.new(0.5, 0, 0, 150), Size = U(1000, 214) }, gui)
	new("UIScale", { Name = "Fit" }, root)
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	-- (round 5) two layouts, as the windows have: Wide (1000 design px) and Compact (640: it fits between the lobby rail and the pass card on a
	-- phone at the HUD fit 0.586 = 375 px). XmasBanner shows one, sets Root.Size and places it in the free band between the lobby HUD's elements.
	for _, L in ipairs({ { "Wide", 1000, 700, 30, 236, 738, 36, 34 }, { "Compact", 640, 380, 26, 190, 424, 30, 30 } }) do
		local name, w, tw, ts, gw, gx, tsz, gsz = table.unpack(L)
		local f = new("Frame", { Name = name, BackgroundTransparency = 1, Size = U(w, 214), Visible = name == "Wide" }, s)
		Folk.kitWindow(f, 0, 0, w, 196, "Days left", nil, nil, { titleSize = tsz })
		wrapText(f, "Text", "", 26, 84, tw, 104, ts, 5, WHITE)
		local go = button(f, "Go", gx, 96, gw, 80, 16, COLOR.btnLime, 5, { action = "shop", lip = 6, plain = true })
		text(go, "Label", "GO TO SHOP", gw / 2, 37, gsz, go.ZIndex + 2)
		-- (round 4) the banner's X is 80 x 80 design px (the phone windows' X): 47 px at the phone HUD scale 0.586, 80 px on a desktop
		phoneSizes(f, true)
	end
	return gui
end
function M.setBannerUrgent(gui, on)
	for _, name in ipairs({ "Wide", "Compact" }) do
		local f = gui.Root.Stage:FindFirstChild(name)
		local h = f and f:FindFirstChild("Header")
		local g = h and h:FindFirstChildOfClass("UIGradient")
		if g then g.Color = if on then M.HEAD_RED else M.HEAD_GOLD end
		local sq = h and h:FindFirstChild("Square")
		local g2 = sq and sq:FindFirstChildOfClass("UIGradient")
		if g2 then g2.Color = if on then ColorSequence.new(hex("F0412F"), hex("C81F1F")) else ColorSequence.new(hex("FFBF1F"), hex("FF9D12")) end
	end
end

------------------------------------------------------------------ WH_XmasHud: the Blitz timer chip and the cane counter (top centre)
function M.xmasHud(parent, cfg)
	cfg = cfg or {}
	local ic = icons(cfg)
	fresh(parent, "WH_XmasHud")
	local gui = new("ScreenGui", { Name = "WH_XmasHud", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 6, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, parent)
	gui:SetAttribute("FolkStud", "hud"); gui:SetAttribute("FitHeight", 1080)
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = V2(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = U(540, 84) }, gui)
	new("UIScale", { Name = "Fit" }, root)
	local s = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = V2(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, root)
	new("UIScale", { Name = "Pop" }, s)
	local tp = rect(s, "TimePill", 8, 6, 270, 72, 36, 3, hex("28094A")); ink(tp, 4)
	art(tp, "Clock", ic.clock, 40, 36, 46, 4)
	text(tp, "Value", "00:00", 84, 36, 46, 4, hex("FFE600"), "left")
	local cp = rect(s, "CanesPill", 292, 11, 240, 62, 31, 3, hex("28094A")); ink(cp, 3)
	cane(cp, "Cane", 36, 31, 44, 4, ic)
	fitText(cp, "Value", "\u{2014}", 68, 31, 160, 38, 4, hex("7CFF4F"), "left")
	for _, d in ipairs(gui:GetDescendants()) do
		if d:IsA("UITextSizeConstraint") then d.MinTextSize = math.min(d.MaxTextSize, 14) end -- (round 4) never under 14 screen px
	end
	return gui
end

return M
