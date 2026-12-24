--!strict
-- ShopPages (Agent A, 2026-12-22, record A-2026-12-22-monetization; user-approved drawing, "Costruiscilo"): the short
-- Robux shop. RobuxShopClient calls ShopPages.apply on the player's own copy of WH_LobbyRobux before it is bound, only
-- with Shared/OfferFlags.Shop. StarterGui's window and FolkStudUI stay as they are: with the switch off nothing changes.
--   * Four pages instead of one long list: PASSES (where the window always opens), TOKENS, GEMS, BOOSTS.
--   * PASSES holds the featured offer and every pass, HIGH ROLLER included, with no scrolling on a PC.
--   * TOKENS says that the tokens are for this match only.
--   * The clients find the same names and attributes as before (ProductKey, FeaturedOrder, Buy.Price, Soon.Label, Save),
--     so prices, OWNED, HEIST ONLY, BEST VALUE and the server's rules work the same. A pass is here only if the built
--     window has its card (Update1Gate takes +1 CLASS SLOT out before Update 1).
--   * The window's attribute GoPage = "Gems" (or another page) opens that page.
-- New cards are built first and the old ones go only at the end: an error leaves the old window whole.

local ShopPages = {}

local W = 990 -- the list's width in the window's own pixels
local TOP = 12 -- the lists start this much under the scroll's top
local LEFT = 10 -- and the pages this much from its left edge, which cut the cards' outlines
local ORDER = { "VIP", "TokenLevels", "AutoGrab", "BigBag", "FastLegs", "AutoSell", "DoubleGems", "RakePass", "ClassSlot", "HighRoller" }
local LINES: { [string]: string } = {
	VIP = "20% OFF GEAR, FREE SKILL BRANCH, LUCKY DIE MAX CAPACITY",
	TokenLevels = "LEVEL 1: 1.2X FOREVER. 5 LEVELS, UP TO 2X",
	AutoGrab = "CASH FLIES TO YOU",
	BigBag = "EVERY TOOL HOLDS 2X",
	FastLegs = "WALK 30% FASTER",
	AutoSell = "SELLS + BURNS YOUR FULL LOAD",
	DoubleGems = "2X THE GEMS YOU EARN",
	RakePass = "START EVERY MATCH WITH THE BILL RAKE", -- FOREVER RAKE
	ClassSlot = "KEEP 2 CLASSES AND SWITCH",
	HighRoller = "EVERY GAME PASS IN ONE",
}
local PAGES = { "Passes", "Tokens", "Gems", "Boosts" }

local function rgb(s: string): Color3
	return Color3.fromHex(s)
end
local PURPLE = ColorSequence.new(rgb("8E4FE0"), rgb("5A22A8"))
local GREEN = ColorSequence.new(rgb("6FE35A"), rgb("239A2A"))
local GOLD = ColorSequence.new({ ColorSequenceKeypoint.new(0, rgb("FFE36B")), ColorSequenceKeypoint.new(0.7, rgb("FF9A1A")), ColorSequenceKeypoint.new(1, rgb("FF6A3A")) })
local VIP = ColorSequence.new({ ColorSequenceKeypoint.new(0, rgb("FFD84A")), ColorSequenceKeypoint.new(0.5, rgb("FF6AD5")), ColorSequenceKeypoint.new(1, rgb("7A4DFF")) })

type Pic = { image: string, thin: boolean }

-- where things sit on a pass card, by layout
type Spec = {
	cols: number, w: number, h: number, gapX: number, gapY: number, banner: number, gap: number,
	icon: { number }, name: { number }, text: { number }, buy: { number },
}
-- PC, up to 8 passes: rows of four
local PC4: Spec = { cols = 4, w = 235, h = 168, gapX = 16.6, gapY = 14, banner = 130, gap = 16,
	icon = { 48, 66, 74 }, name = { 90, 36, 21, 136 }, text = { 91, 52, 136, 50, 14 }, buy = { 32, 110, 171, 46, 24 } }
-- PC, 9 passes (FOREVER RAKE, or +1 CLASS SLOT from Update 1 on): rows of three, lower
local PC3: Spec = { cols = 3, w = 319, h = 114, gapX = 16.5, gapY = 12, banner = 124, gap = 14,
	icon = { 54, 58, 82 }, name = { 104, 24, 23, 204 }, text = { 105, 37, 204, 34, 14 }, buy = { 104, 71, 204, 34, 20 } }
-- PC, 10 passes (both): two rows of five, the name over the picture
local PC5: Spec = { cols = 5, w = 188, h = 180, gapX = 12.5, gapY = 12, banner = 118, gap = 12,
	icon = { 42, 82, 64 }, name = { 14, 27, 20, 162 }, text = { 80, 47, 100, 74, 13 }, buy = { 12, 128, 164, 42, 22 } }
-- a phone: rows of two, words of 19+ and price buttons 72 tall
local PHONE: Spec = { cols = 2, w = 487, h = 150, gapX = 16, gapY = 16, banner = 150, gap = 16,
	icon = { 62, 76, 104 }, name = { 124, 36, 34, 350 }, text = { 126, 60, 204, 78, 20 }, buy = { 338, 64, 138, 72, 30 } }

-- a one-line word that shrinks to its room (translations are longer); its "Drop" copy too
local function fitLine(label: TextLabel, room: number)
	local size = label.TextSize
	local function one(l: TextLabel)
		l.AutomaticSize = Enum.AutomaticSize.None
		l.TextXAlignment = if l.AnchorPoint.X == 0 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		l.Size = UDim2.fromOffset(room, math.ceil(size * 1.3))
		l.TextWrapped = true
		l.TextScaled = true
		local c = Instance.new("UITextSizeConstraint")
		c.MaxTextSize = size
		c.MinTextSize = 8
		c.Parent = l
	end
	one(label)
	local drop = label.Parent and label.Parent:FindFirstChild(label.Name .. "Drop")
	if drop and drop:IsA("TextLabel") then
		one(drop)
	end
end

-- the picture of a built sticker (a frame with "Art" and its "Ink" copies; one copy: the art has its own outline)
local function picOf(holder: Instance?, name: string): Pic?
	local st = holder and holder:FindFirstChild(name)
	local art = st and st:FindFirstChild("Art")
	if not (st and art and art:IsA("ImageLabel")) then
		return nil
	end
	local inks = 0
	for _, c in st:GetChildren() do
		if c.Name == "Ink" then
			inks += 1
		end
	end
	return { image = art.Image, thin = inks <= 1 }
end

function ShopPages.apply(gui: ScreenGui, Folk: any, Config: any)
	local kit, COLOR = Folk.kit, Folk.COLOR
	local WHITE = Color3.new(1, 1, 1)
	local stage = (gui :: any).Root.Stage
	local scroll = stage.Scroll :: ScrollingFrame
	local oldPC, oldPhone = scroll:FindFirstChild("Content") :: Frame?, scroll:FindFirstChild("ContentCompact") :: Frame?
	assert(oldPC and oldPhone, "ShopPages: the built lists are missing")
	local lists = { PC = oldPC, Compact = oldPhone }

	-- what the built window sells: key -> its card, offers in their order
	local oldCard: { [string]: Instance } = {}
	local offers: { Instance } = {}
	for _, c in oldPC:GetChildren() do
		local key = c:GetAttribute("ProductKey")
		if typeof(key) == "string" then
			if typeof(c:GetAttribute("FeaturedOrder")) == "number" then
				table.insert(offers, c)
			elseif Config.ByKey[key] and Config.ByKey[key].Kind == "Pass" then
				oldCard[key] = c
			end
		end
	end
	table.sort(offers, function(a, b)
		return (a:GetAttribute("FeaturedOrder") :: number) < (b:GetAttribute("FeaturedOrder") :: number)
	end)
	local offerOf: { [string]: Instance } = {}
	for _, o in offers do
		offerOf[o:GetAttribute("ProductKey") :: string] = o
	end
	local keys: { string } = {}
	for _, k in ORDER do
		-- (HIGH ROLLER has an offer and no card; FOREVER RAKE is newer than the built window: neither)
		if oldCard[k] or offerOf[k] and k == "HighRoller" or k == "RakePass" and Config.ByKey[k] then
			table.insert(keys, k)
		end
	end
	for k in oldCard do
		if not table.find(keys, k) then
			table.insert(keys, #keys, k)
		end
	end
	local robux = ""
	do
		local g = oldPC:FindFirstChild("Robux", true)
		if g and g:IsA("ImageLabel") then
			robux = g.Image
		end
	end

	local function card(parent: Instance, name: string, x: number, y: number, w: number, h: number, pal: any, seq: ColorSequence): Frame
		kit.shadow(parent, name, x, y, w, h, 16, 1)
		local f = kit.rect(parent, name, x, y, w, h, 16, 2, pal[3])
		kit.ink(f, 4)
		kit.grad(kit.rect(f, "Face", 0, 0, w, h - 6, 15, 2), seq)
		kit.rect(f, "Gloss", 10, 7, w - 20, 11, 6, 3, WHITE).BackgroundTransparency = 0.8
		return f
	end
	-- the price's place, as FolkStudUI builds it: the grey Soon plate and over it the hidden Buy button
	local function buy(f: Instance, spot: { number }, key: string)
		local x, y, w, h, size = spot[1], spot[2], spot[3], spot[4], spot[5]
		local soon = kit.rect(f, "Soon", x, y, w, h, 11, 6, COLOR.btnGrey[3])
		kit.ink(soon, 4)
		kit.grad(kit.rect(soon, "Face", 0, 0, w, h - 5, 10, 6), COLOR.btnGrey[1], COLOR.btnGrey[2])
		fitLine(kit.text(soon, "Label", "COMING SOON", w / 2, (h - 5) / 2, math.min(size, 22), 8), w - 14)
		local b = kit.button(f, "Buy", x, y, w, h, 11, COLOR.btnLime, 8, { action = "buy", offer = key, lip = 5, plain = true })
		local ic = math.floor(h * 0.52)
		local p = kit.text(b, "Price", "0", w / 2 + ic / 2 + 3, (h - 5) / 2, size, b.ZIndex + 2)
		local g = kit.new("ImageLabel", { Name = "Robux", BackgroundTransparency = 1, Image = robux, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(0, -6, 0.5, 0), Size = UDim2.fromOffset(ic, ic), ZIndex = b.ZIndex + 2 }, p)
		g:SetAttribute("Glyph", true)
		b.Visible = false
	end
	local function tag(f: Instance, name: string, str: string, right: number, y: number)
		local w = 22 + math.ceil(#str * 10.5)
		local t = kit.rect(f, name, right - w, y, w, 30, 8, 9, COLOR.btnRed[2])
		kit.ink(t, 3)
		t.Rotation = 3
		fitLine(kit.text(t, "Text", str, w / 2, 14, 17, 10), w - 8)
		return t
	end
	local function pass(parent: Instance, key: string, x: number, y: number, s: Spec)
		local item = Config.ByKey[key]
		local old = oldCard[key]
		local pic = if old then picOf(old, "Icon") elseif item.Art then { image = item.Art, thin = false } else picOf(offerOf[key], "Hero")
		local seq = if key == "VIP" then VIP elseif key == "TokenLevels" then GREEN elseif key == "HighRoller" then GOLD else PURPLE
		local pal = if key == "TokenLevels" then COLOR.btnLime elseif key == "HighRoller" then COLOR.btnGold else COLOR.btnPurple
		local f = card(parent, if old then old.Name else "Card" .. key, x, y, s.w, s.h, pal, seq)
		f:SetAttribute("ProductKey", key)
		f:SetAttribute("Small", true) -- RobuxShopClient: the TOKEN LEVELS card writes its level in the line, no pips
		if pic then
			kit.sticker(f, "Icon", pic.image, s.icon[1], s.icon[2], s.icon[3], 4, true, pic.thin)
		end
		fitLine(kit.text(f, "Name", string.upper(item.Name), s.name[1], s.name[2], s.name[3], 5, WHITE, "left"), s.name[4])
		local t = kit.fitText(f, "Text", LINES[key] or string.upper(item.Text or ""), s.text[1], s.text[2], s.text[3], s.text[5], 5, WHITE, "left")
		t.AnchorPoint = Vector2.zero
		t.Size = UDim2.fromOffset(s.text[3], s.text[4])
		t.TextWrapped = true
		t.TextYAlignment = Enum.TextYAlignment.Top
		buy(f, s.buy, key)
	end
	-- the featured offer: its lines (RobuxShopConfig, as the release switches leave them) on two rows
	local function banner(parent: Instance, old: Instance, h: number, phone: boolean, shown: boolean)
		local key = old:GetAttribute("ProductKey") :: string
		local f = card(parent, old.Name, 0, 0, W, h, COLOR.btnGold, GOLD)
		f:SetAttribute("ProductKey", key)
		f:SetAttribute("FeaturedOrder", old:GetAttribute("FeaturedOrder"))
		local pic = picOf(old, "Hero")
		if pic then
			kit.sticker(f, "Hero", pic.image, 80, h / 2, 118, 4, true, pic.thin)
		end
		fitLine(kit.text(f, "Name", string.upper(Config.ByKey[key].Name), 160, 34, 42, 5, WHITE, "left"), 440)
		local parts: { string } = {}
		for _, line in Config.ByKey[key].Lines or {} do
			table.insert(parts, string.upper(line))
		end
		local last = if #parts >= 2 then table.remove(parts) else nil
		local size = if phone then 20 else 17
		local y1 = if phone then 78 else 70
		fitLine(kit.text(f, "Perks", table.concat(parts, "  \u{2022}  "), 163, y1, size, 5, WHITE, "left"), 566)
		if last then
			fitLine(kit.text(f, "Perks2", last, 163, y1 + (if phone then 32 else 27), size, 5, WHITE, "left"), 566)
		end
		local pill = old:FindFirstChild("Pill")
		local pillText = pill and pill:FindFirstChild("Text")
		if pillText and pillText:IsA("TextLabel") then
			tag(f, "Pill", pillText.Text, W - 24, 10)
		end
		if old:FindFirstChild("Save") then
			tag(f, "Save", "SAVE 00%", W - 24, 10).Visible = false
		end
		buy(f, if phone then { 746, 52, 220, 84, 38 } else { 746, math.min(52, h - 72), 220, 62, 32 }, key)
		f.Visible = shown
		;(parent :: any)[old.Name .. "Shadow"].Visible = shown
	end

	-- the pages: built hidden, beside the old cards
	local heights: { [string]: { [string]: number } } = { PC = {}, Compact = {} }
	local frames: { [string]: { [string]: Frame } } = { PC = {}, Compact = {} }
	local moves: { { o: GuiObject, to: Frame, y: number } } = {}
	local retired: { Instance } = {}
	for mode, list in lists do
		local phone = mode == "Compact"
		for _, page in PAGES do
			local p = kit.new("Frame", { Name = "Page" .. page, BackgroundTransparency = 1, Position = UDim2.fromOffset(LEFT, 0), Size = UDim2.fromOffset(W, 10), ZIndex = 2, Visible = false }, nil)
			frames[mode][page] = p
		end
		-- PASSES
		local s: Spec = if phone then PHONE elseif #keys > 9 then PC5 elseif #keys > 8 then PC3 else PC4
		local pp = frames[mode].Passes
		local top = 0
		for i, o in offers do
			banner(pp, o, s.banner, phone, i == 1)
			top = s.banner + s.gap
		end
		for i, key in keys do
			local col, row = (i - 1) % s.cols, math.floor((i - 1) / s.cols)
			pass(pp, key, math.floor(col * (s.w + s.gapX)), top + row * (s.h + s.gapY), s)
		end
		heights[mode].Passes = top + math.ceil(#keys / s.cols) * (s.h + s.gapY) - s.gapY + 8
		-- the packs and boosts keep their built cards
		local groups: { [string]: { GuiObject } } = { Tokens = {}, Gems = {}, Boosts = {} }
		for _, c in list:GetChildren() do
			local key = c:GetAttribute("ProductKey")
			local item = if typeof(key) == "string" then Config.ByKey[key] else nil
			local g = item and groups[item.Section]
			if g and c:IsA("GuiObject") then
				table.insert(g, c)
			else
				table.insert(retired, c)
			end
		end
		for page, cards in groups do
			local minY = math.huge
			for _, c in cards do
				minY = math.min(minY, c.Position.Y.Offset)
			end
			local head = 6
			if page == "Tokens" then
				fitLine(kit.text(frames[mode][page], "HeadTokens", "THESE TOKENS ARE FOR THIS MATCH ONLY", 4, if phone then 22 else 20, if phone then 28 else 24, 3, rgb("FFD84A"), "left"), W - 20)
				head = 50
			end
			local h = head
			for _, c in cards do
				local y = c.Position.Y.Offset - minY + head
				h = math.max(h, y + c.Size.Y.Offset + 14)
				table.insert(moves, { o = c, to = frames[mode][page], y = y })
				local sh = list:FindFirstChild(c.Name .. "Shadow")
				if sh and sh:IsA("GuiObject") then
					table.insert(moves, { o = sh, to = frames[mode][page], y = y + 6 })
					local at = table.find(retired, sh)
					if at then
						table.remove(retired, at)
					end
				end
			end
			heights[mode][page] = h
		end
	end

	-- the tabs
	local icons: { [string]: Pic? } = {
		Passes = picOf(stage:FindFirstChild("TabPasses"), "Icon"),
		Tokens = picOf(stage:FindFirstChild("TabTokens"), "Icon"),
		Gems = picOf(oldCard.DoubleGems, "Icon"),
		Boosts = picOf(stage:FindFirstChild("TabBoosts"), "Icon"),
	}
	for _, c in stage:GetChildren() do
		if string.sub(c.Name, 1, 3) == "Tab" then
			table.insert(retired, c)
		end
	end

	-- from here on the window changes: the old cards and tabs go, the pages come in
	for _, m in moves do
		m.o.Position = UDim2.fromOffset(m.o.Position.X.Offset, m.y)
		m.o.Parent = m.to
	end
	for _, o in retired do
		o:Destroy()
	end
	for mode, list in lists do
		for _, page in PAGES do
			frames[mode][page].Parent = list
		end
	end
	local tabs: { [string]: any } = {}
	for i, page in PAGES do
		local pic = icons[page]
		local t = Folk.kitTab(stage, "Tab" .. page, 40 + LEFT + (i - 1) * 212, 98, 200, string.upper(page), pic and pic.image, pic and pic.thin, i == 1, {})
		local l = t:FindFirstChild("Label")
		if l and l:IsA("TextLabel") then
			fitLine(l, if l.AnchorPoint.X == 0 then 138 else 184)
		end
		tabs[page] = t
	end

	local function go(page: string)
		if not tabs[page] then
			return
		end
		for mode, list in lists do
			for _, p in PAGES do
				frames[mode][p].Visible = p == page
			end
			local h = heights[mode][page]
			list.Size = UDim2.fromOffset(LEFT + W, h)
			scroll:SetAttribute("Canvas" .. mode, TOP + h)
		end
		-- FolkStudUI.live reads the same two attributes when the window turns to the phone's list or back
		scroll.CanvasSize = UDim2.fromOffset(0, TOP + heights[if lists.Compact.Visible then "Compact" else "PC"][page])
		scroll.CanvasPosition = Vector2.zero
		for p, t in tabs do
			Folk.tabPaint(t, p == page)
		end
		gui:SetAttribute("Page", page)
	end
	for page, t in tabs do
		t.Activated:Connect(function()
			Folk.cue("Click")
			go(page)
		end)
	end
	gui:GetPropertyChangedSignal("Enabled"):Connect(function()
		if gui.Enabled then
			go("Passes")
		end
	end)
	gui:GetAttributeChangedSignal("GoPage"):Connect(function()
		local want = gui:GetAttribute("GoPage")
		if typeof(want) == "string" then
			gui:SetAttribute("GoPage", nil)
			go(want)
		end
	end)
	go("Passes")
end

return ShopPages
