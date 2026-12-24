-- UpgradeHub (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework; user: "rework ui upgrades e adattamento grandezza
-- per da telefono"; mockup v2 approved 2026-12-20, layout A; vault "Upgrades Window v2"). Only with Shared/UpgradeHubFlag.On
-- (HUD requires it then). The UPGRADES window v2, built in this player's copy of StarterGui/FolkUpgrade before HUD's M.live
-- binds its buttons:
--   * left, Stage.List: GENERAL first, then the HAND and every tool in unlock order (ToolConfig), each with its icon and a
--     chip (EVERY TOOL / IN HAND / OWNED). A tool not owned is darkened (a black silhouette and a lock) with its INSTANT
--     Robux price in white (THIS MATCH ONLY, Systems/MatchToolShop); a tap selects it and opens Roblox's purchase window
--     (any tool, not only the next one; the JACKPOT GAUNTLET still needs its Black Market unlock: a BLACK MARKET chip).
--   * right: the selected entry's upgrades, 5 at most, all in view on a phone, each with a very short description. Rows
--     keep the names and parts FolkStudUI.setUpgradeRow fills (Row<id>: Track.Pips / Level, Value, ValueFrom / Arrow /
--     ValueTo, Buy.Price, Maxed): the general rows in Stage.SecGeneral, the HAND's and the tools' in Stage.SecTool (the
--     tutorial's TutorialGuide.upgradeSpot finds SecTool.Row<id>.Buy there). A tool not owned shows its rows dimmed, LOCKED.
-- v3 (A, 2026-12-22, record A-2026-12-22-upgrades-window-v3; user: "Sì, costruiscila" on the before / after drawings):
--   * bigger on phones: no pane title row (the list shows the entry), fewer words (no units, no "LV"), taller rows for 4;
--   * the list: a locked tool's own icon, dimmed; a green count of the upgrades the tokens pay for now; MAXED;
--   * a price too high: a gold bar in the button, how much of it the tokens are; MAXED! a dark plate, not a button;
--   * the BEST tag beside the upgrade's name (Hub.best; was the ribbon over it);
--   * a tool not owned: its page (Stage.LockedPage: the Robux button THIS MATCH ONLY, its token price at the tool rack, its
--     upgrades) and, on the tap, Roblox's purchase window over it. Where the server would refuse (the lobby, the tutorial)
--     the button is grey and says why, and no purchase is asked for.
--   * the window opens on the tool in hand every time (HUD openUpgrades); every owned tool's upgrades can be bought, in
--     hand or not (Systems/UpgradeSystem.Buy, HUD predictBuy).
-- Off (the flag): the window as built, untouched.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")

local M = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Shared = ReplicatedStorage:WaitForChild("Shared")
local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any

local player = Players.LocalPlayer
local Upgrades = LoopConfig.Upgrades
local HAND: string = Upgrades.DefaultTool
local kit = M.kit
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local ROBUX_ICON = "rbxasset://textures/ui/common/robux.png"
local PREFIX: string = ShopConfig.MatchToolPrefix or "MatchTool_"

-- the tools' icons (Nano Banana, from the tools' models; uploaded 2026-12-20)
local TOOL_ICONS: { [string]: string } = {
	CashBucket = "rbxassetid://111963052396269",
	LuckyDie = "rbxassetid://87617947584629",
	BillRake = "rbxassetid://114921848726210",
	BandMagnet = "rbxassetid://117253748851634",
	IndustrialVacuum = "rbxassetid://101463541961724",
	DominoChip = "rbxassetid://78502312956201",
	JackpotGauntlet = "rbxassetid://126000806099290",
}
-- a very short line under each upgrade's name (user: "aggiungi una brevissima descrizione di cosa fa l upgrade"); an id
-- missing here shows its LoopConfig Desc
local SHORT: { [string]: string } = {
	WalkSpeed = "WALK FASTER", TokenBonus = "MORE TOKENS", DamageMult = "HIT HARDER", Discount = "LOWER PRICES",
	HandGrabAmount = "MORE PER GRAB", HandGrabSpeed = "GRAB FASTER", HandGrabRange = "LONGER REACH",
	BucketCount = "MORE PER SCOOP", BucketSpeed = "SCOOP FASTER", BucketRadius = "BIGGER AREA",
	DieLuck = "MORE PER ROLL", DieSpeed = "ROLL FASTER", DieRadius = "BIGGER AREA", DieDouble = "ROLL 2 DICE",
	RakeCount = "MORE PER PULL", RakeSpeed = "RAKE FASTER", RakeReach = "LONGER STRIP",
	MagnetCount = "MORE PER PULSE", MagnetSpeed = "PULSE FASTER", MagnetRadius = "WIDER CIRCLE",
	IndustrialRate = "MORE PER SECOND", IndustrialAngle = "WIDER CONE", IndustrialReach = "LONGER HOSE",
	ChipChain = "LONGER CHAINS", ChipSpeed = "THROW FASTER", ChipJump = "LONGER JUMPS", ChipDouble = "THROW 2 CHIPS",
	GauntletCount = "MORE PER GRAB", GauntletSpeed = "GRAB FASTER", GauntletRadius = "WIDER GRAB", GoldenTouch = "2X EVERY GRAB",
}
local CAPACITY_SHORT = "CARRY MORE"
-- the list's names too long for an entry at the phones' 11 px (the tool's page shows the whole name)
local LIST_NAME: { [string]: string } = { IndustrialVacuum = "VACUUM", JackpotGauntlet = "GAUNTLET" }

-- design px in Root.Stage (approved drawings of 2026-12-22): a 1200 x 520 window; the list on the left (entries 252 x 68
-- every 74, it scrolls), the pane on the right: rows 896 wide that share 430 px (5 rows 77 tall, 4 rows 98), no scroll.
-- On a 685 x 338 phone the window draws at about 0.49: the whole right side in view.
local ROOT_W, ROOT_H = 1220, 560
local WX, WY, WW, WH = 10, 20, 1200, 520
local LIST_X, LIST_Y, LIST_W, LIST_H = 17, 86, 283, 448
local ENT_X, ENT_TOP, ENT_W, ENT_H, ENT_PITCH = 11, 12, 250, 66, 74 -- (the side room: a hovered entry grows 6%)
local SEC_X, SEC_Y, SEC_W, SEC_H = 292, 86, 916, 450
local ROW_X, ROW_TOP, ROW_W, ROWS_H = 10, 12, 896, 430
local MID_X, BUY_X, BUY_W = 533, 679, 208 -- in a row: the values' arrow, the BUY

local function hex(s: string): Color3
	return Color3.fromHex(s)
end
local PAL_PLUM = M.COLOR.plum
local PAL_ON = M.COLOR.tabOn
local PAL_GREY = M.COLOR.btnGrey
local PAL_LOCKED = { hex("241040"), hex("180A2C"), hex("0B0316") }
local CHIP_BLUE = { hex("6FD0FF"), hex("2193EA") }
local CHIP_LAV = { hex("6A3AA8"), hex("43207A") }
local CHIP_DARK = { hex("28094A"), hex("160628") }
local CHIP_LIME = { hex("D8FF7A"), hex("58C21F") }
local PLATE = hex("1D0A36")
local GOLD_FILL = hex("FFD21F")
local CHIP_PURPLE = { hex("C07CFF"), hex("7D34D6") }
local LAVENDER = hex("E3D3FF")
local LIME = hex("A6F25A")
local GOLD_TEXT = hex("FFE600")
local LOCKED_TINT = Color3.fromRGB(172, 164, 188)

local Hub = {}
Hub.keys = {} :: { [string]: boolean }

local order: { string } = {}
local names: { [string]: string } = {}
local blackMarket: { [string]: boolean } = {}
local entries: { [string]: TextButton } = {}
local rowsOf: { [string]: { Frame } } = {}
local keyOfId: { [string]: string } = {}
local prices: { [string]: number } = {}
local ctx: any = nil
local gui: ScreenGui? = nil
local list: ScrollingFrame? = nil
local secGeneral: ScrollingFrame? = nil
local secTool: ScrollingFrame? = nil
local lockedPage: Frame? = nil
local paneBuy: TextButton? = nil
local bestTag: Frame? = nil
local toolDef: { [string]: any } = {}
local defsOf: { [string]: { any } } = {}
local rowArt: { [string]: { any } } = {}
local rowOf: { [string]: Frame } = {}
local pill: Frame? = nil
local selected: string? = nil

-- the tools owned (player attribute ToolsOwned, "id:..,id:.."); GENERAL and the HAND always
local function ownedNow(): { [string]: boolean }
	local set: { [string]: boolean } = { General = true, [HAND] = true }
	local raw = player:GetAttribute("ToolsOwned")
	if typeof(raw) == "string" then
		for part in raw:gmatch("[^,]+") do
			set[(part:split(":")[1])] = true
		end
	end
	return set
end
function Hub.owns(toolId: string): boolean
	return ownedNow()[toolId] == true
end
local function gearOwned(id: string): boolean
	local text = player:GetAttribute("Gear")
	return typeof(text) == "string" and table.find(string.split(text, ","), id) ~= nil
end
-- still to unlock in the lobby's Black Market (the JACKPOT GAUNTLET): no Robux price, a BLACK MARKET chip
local function marketLocked(key: string, owned: { [string]: boolean }): boolean
	return blackMarket[key] == true and not owned[key] and not gearOwned(key)
end
-- the entry of the tool whose upgrades HUD sells now (the one in hand; during a MAX TOOL the player's own)
function Hub.currentKey(): string
	local t = if ctx then ctx.upgradeTool() else HAND
	return if Hub.keys[t] then t else HAND
end
-- an entry's key; the old tabs' keys ("Tool", "Bag") and anything else: the tool in hand
function Hub.keyFor(k: any): string
	if typeof(k) == "string" and Hub.keys[k] then
		return k
	end
	return Hub.currentKey()
end
function Hub.keyOf(id: string): string?
	return keyOfId[id]
end
function Hub.entry(key: string): TextButton?
	return entries[key]
end
local function priceText(key: string): string
	local p = prices[PREFIX .. key]
	return if p then tostring(p) else "--"
end
-- a kit label and its drop shadow
local function setLabel(l: Instance?, str: string)
	if not (l and l:IsA("TextLabel")) then
		return
	end
	if l.Text ~= str then
		l.Text = str
	end
	local drop = l.Parent and l.Parent:FindFirstChild(l.Name .. "Drop")
	if drop and drop:IsA("TextLabel") and drop.Text ~= str then
		drop.Text = str
	end
end

-- one line of text, in design px
local function textW(str: string, size: number): number
	local ok, v = pcall(function()
		return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(100000, 100000)).X
	end)
	return if ok then v else #str * size * 0.6
end
-- a kit label larger than 29 without the kit's drop-shadow copy (its place and its visibility change here)
local function bigText(parent: Instance, name: string, str: string, x: number, y: number, size: number, z: number, col: Color3, align: string?): TextLabel
	local l = kit.text(parent, name, str, x, y, 29, z, col, align)
	l.TextSize = size
	l.Size = UDim2.fromOffset(0, math.ceil(size * 1.3))
	return l
end
-- why the server would refuse an INSTANT now (Systems/MatchToolShop heistRefusal), nil: it can be asked for
local function blockedWhy(): string?
	if player:GetAttribute("InLobby") == true then
		return "ONLY IN A HEIST"
	end
	local tut = player:GetAttribute("TutStep")
	if typeof(tut) == "number" and tut > 0 then
		return "FINISH THE TUTORIAL"
	end
	return nil
end
-- the upgrades of an entry the shown tokens pay for now, and whether all of them are maxed (HUD rowCosts: the next
-- level's price, math.huge when maxed)
local function countOf(key: string): (number, boolean)
	local costs = ctx and ctx.rowCosts
	local defs = defsOf[key]
	if not costs or not defs or #defs == 0 then
		return 0, false
	end
	local tokens = ctx.shownTokens()
	local n, maxed = 0, true
	for _, def in defs do
		local c = costs[def.Id]
		if c ~= math.huge then
			maxed = false
			if typeof(c) == "number" and c <= tokens then
				n += 1
			end
		end
	end
	return n, maxed
end

-- a chip: a rounded plate as wide as its word (AutomaticSize), the word in Status (the kit's footnote floor on phones)
local function newChip(parent: Instance, name: string, x: number, y: number, h: number, size: number, z: number, anchorX: number): Frame
	local c = kit.new("Frame", { Name = name, AutomaticSize = Enum.AutomaticSize.X, AnchorPoint = Vector2.new(anchorX, 0.5),
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(0, h), ZIndex = z }, parent)
	kit.round(c, math.floor(h / 3))
	kit.ink(c, 3)
	kit.grad(c, CHIP_LAV[1], CHIP_LAV[2])
	kit.new("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, c)
	local l = kit.new("TextLabel", { Name = "Status", BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = size, TextColor3 = WHITE,
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, h), ZIndex = z + 1 }, c)
	kit.new("UIStroke", { Name = "UIStroke", Thickness = 2, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return c
end
local function setChip(chip: Instance?, str: string, pal: { Color3 })
	if not (chip and chip:IsA("GuiObject")) then
		return
	end
	setLabel(chip:FindFirstChild("Status"), str)
	local g = chip:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(pal[1], pal[2])
	end
	chip.Visible = str ~= ""
end

local function iconFor(key: string, icons: Instance): string
	local t = TOOL_ICONS[key]
	if t then
		return t
	end
	local a = icons:GetAttribute(if key == "General" then "gear" elseif key == HAND then "hand" else "handTool")
	return if typeof(a) == "string" then a else ""
end
local function buildEntry(i: number, key: string, icons: Instance)
	local b = kit.button(list, "Tab" .. key, ENT_X, ENT_TOP + (i - 1) * ENT_PITCH, ENT_W, ENT_H, 12, PAL_PLUM, 3, { action = "tab", offer = key, plain = true, lip = 4 })
	local slot = kit.rect(b, "Slot", 5, 5, 52, 52, 9, 4, hex("0A0018"))
	slot.BackgroundTransparency = 0.55
	kit.new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = iconFor(key, icons), ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(31, 31), Size = UDim2.fromOffset(48, 48), ZIndex = 5 }, b)
	local lockArt = icons:GetAttribute("lock")
	local lock = kit.art(b, "Lock", if typeof(lockArt) == "string" then lockArt else nil, 49, 47, 25, 6)
	if lock then
		lock.Visible = false
	end
	kit.text(b, "Name", LIST_NAME[key] or names[key], 65, 18, 21, 6, WHITE, "left")
	newChip(b, "Chip", 66, 45, 23, 16, 6, 0)
	local rbx = kit.art(b, "Robux", ROBUX_ICON, 77, 45, 23, 6)
	rbx.Visible = false
	local price = kit.text(b, "Price", "", 93, 45, 23, 6, WHITE, "left")
	price.Visible = false
	-- how many of its upgrades the tokens pay for now, on the entry's corner
	local count = kit.rect(b, "Count", ENT_W - 21, -9, 30, 30, 15, 8)
	kit.ink(count, 3)
	kit.grad(count, CHIP_LIME[1], CHIP_LIME[2])
	kit.text(count, "Status", "", 15, 15, 19, 9)
	count.Visible = false
	entries[key] = b
end
local function paintEntry(key: string, owned: { [string]: boolean }, inHand: string)
	local b = entries[key]
	if not b then
		return
	end
	local has = owned[key] == true
	local on = key == selected
	M.paintButton(b, if on then PAL_ON elseif has then PAL_PLUM else PAL_LOCKED)
	local nm = b:FindFirstChild("Name")
	if nm and nm:IsA("TextLabel") then
		nm.TextColor3 = if on then M.INK_DARK else WHITE
		local st = nm:FindFirstChildOfClass("UIStroke")
		if st then
			st.Enabled = not on
		end
	end
	local icon = b:FindFirstChild("Icon")
	if icon and icon:IsA("ImageLabel") then
		icon.ImageColor3 = if has or on then WHITE else LOCKED_TINT -- (v3: was a black silhouette)
	end
	local lock = b:FindFirstChild("Lock")
	if lock and lock:IsA("GuiObject") then
		lock.Visible = not has
	end
	local market = marketLocked(key, owned)
	local chip = b:FindFirstChild("Chip")
	if key == "General" then
		setChip(chip, "EVERY TOOL", CHIP_LAV)
	elseif has then
		if key == inHand then
			setChip(chip, "IN HAND", CHIP_BLUE)
		else
			local _, maxed = countOf(key)
			setChip(chip, if maxed then "MAXED" else "OWNED", if maxed then CHIP_DARK else CHIP_LAV)
		end
	elseif market then
		setChip(chip, "BLACK MARKET", CHIP_PURPLE)
	else
		setChip(chip, "", CHIP_LAV)
	end
	local showPrice = not has and not market
	local rbx, price = b:FindFirstChild("Robux"), b:FindFirstChild("Price")
	if rbx and rbx:IsA("GuiObject") then
		rbx.Visible = showPrice
	end
	if price and price:IsA("TextLabel") then
		price.Visible = showPrice
		if showPrice then
			setLabel(price, priceText(key))
		end
	end
end
-- the green counts, the gold bars of the prices too high (every change of the tokens or of a level)
local function paintCounts(owned: { [string]: boolean })
	for key, b in entries do
		local n = 0
		if owned[key] then
			n = countOf(key)
		end
		local count = b:FindFirstChild("Count")
		if count and count:IsA("GuiObject") then
			setLabel(count:FindFirstChild("Status"), tostring(n))
			count.Visible = n > 0
		end
	end
	local costs = ctx and ctx.rowCosts
	if not costs then
		return
	end
	local tokens = ctx.shownTokens()
	for id, f in rowOf do
		local buy = f:FindFirstChild("Buy")
		local need = buy and buy:FindFirstChild("Need")
		local fill = need and need:FindFirstChild("Fill")
		local cost = costs[id]
		if need and need:IsA("GuiObject") and fill and fill:IsA("GuiObject") and typeof(cost) == "number" then
			local short = cost > tokens and cost < math.huge
			need.Visible = short
			if short then
				fill.Size = UDim2.fromScale(math.clamp(tokens / cost, 0, 1), 1)
			end
			local up = if short then -6 else 0
			local rest = buy:GetAttribute("MidY")
			for _, name in { "Icon", "Price" } do
				local o = buy:FindFirstChild(name)
				if o and o:IsA("GuiObject") and typeof(rest) == "number" then
					o.Position = UDim2.fromOffset(o.Position.X.Offset, rest + up)
				end
			end
		end
	end
end
-- the page of a tool not owned (Stage.LockedPage)
local function paintLockedPage(owned: { [string]: boolean })
	local page, key = lockedPage, selected
	if not (page and key) then
		return
	end
	local show = key ~= "General" and not owned[key]
	page.Visible = show
	if not show then
		return
	end
	local card = page:FindFirstChild("Card") :: Frame
	local slot = card:FindFirstChild("Slot")
	local icon = slot and slot:FindFirstChild("Icon")
	if icon and icon:IsA("ImageLabel") then
		icon.Image = TOOL_ICONS[key] or ""
	end
	setLabel(card:FindFirstChild("Name"), names[key] or "")
	local okL, lift = pcall(Economy.ToolLift, key)
	setLabel(card:FindFirstChild("Desc"), if okL and typeof(lift) == "number" and lift > 1 then "PICKS UP PACKS OF " .. tostring(lift) else "PICKS UP BUNDLES")
	local market = marketLocked(key, owned)
	local plate, rack = card:FindFirstChild("Market"), card:FindFirstChild("Rack")
	if plate and plate:IsA("GuiObject") then
		plate.Visible = market
	end
	local why = blockedWhy()
	local buy = paneBuy
	if buy then
		buy.Visible = not market
		M.paintButton(buy, if why then PAL_GREY else M.COLOR.btnLime)
		local str = priceText(key)
		setLabel(buy:FindFirstChild("Price"), str)
		setLabel(buy:FindFirstChild("Label"), why or "THIS MATCH ONLY")
		-- the Robux sign and the price, centred together
		local w = 42 + 8 + textW(str, 44)
		local rbx, price = buy:FindFirstChild("Robux"), buy:FindFirstChild("Price")
		if rbx and rbx:IsA("GuiObject") and price and price:IsA("GuiObject") then
			rbx.Position = UDim2.fromOffset(146 - w / 2 + 21, 44)
			price.Position = UDim2.fromOffset(146 - w / 2 + 50, 44)
		end
	end
	if rack and rack:IsA("GuiObject") then
		rack.Visible = not market
		local def = toolDef[key]
		local okP, cost = pcall(ShopPrice.For, player, def and def.Cost)
		local p = if okP and typeof(cost) == "number" then cost else (def and tonumber(def.Cost) or 0)
		local str = kit.priceText(p)
		setLabel(rack:FindFirstChild("Price"), str)
		local w = 40 + 8 + textW(str, 34)
		local coin, price = rack:FindFirstChild("Icon"), rack:FindFirstChild("Price")
		if coin and coin:IsA("GuiObject") and price and price:IsA("GuiObject") then
			coin.Position = UDim2.fromOffset(146 - w / 2 + 20, 65)
			price.Position = UDim2.fromOffset(146 - w / 2 + 48, 65)
		end
		-- the rack sells the next tool only: the one before it first
		local at = table.find(order, key)
		local before = at and order[at - 1]
		local first = before ~= nil and not owned[before]
		local note, bar = rack:FindFirstChild("Note"), rack:FindFirstChild("Bar")
		if note and note:IsA("TextLabel") then
			note.Visible = first
			setLabel(note, if first then "AFTER THE " .. (LIST_NAME[before] or names[before] or "") else "")
		end
		if bar and bar:IsA("GuiObject") then
			bar.Visible = not first
			local fill = bar:FindFirstChild("Fill")
			if fill and fill:IsA("GuiObject") then
				fill.Size = UDim2.fromScale(if p > 0 and ctx then math.clamp(ctx.shownTokens() / p, 0, 1) else 0, 1)
			end
		end
	end
	-- its upgrades, small
	local defs = defsOf[key] or {}
	local n = math.max(1, #defs)
	local w = (ROW_W - 12 * (n - 1)) / n
	for i = 1, 6 do
		local tile = page:FindFirstChild("Up" .. i)
		if tile and tile:IsA("GuiObject") then
			local def = defs[i]
			tile.Visible = def ~= nil
			if def then
				tile.Position = UDim2.fromOffset((i - 1) * (w + 12), 294)
				tile.Size = UDim2.fromOffset(w, 130)
				local img = tile:FindFirstChild("Icon")
				local a = rowArt[def.Id]
				if img and img:IsA("ImageLabel") then
					img.Image = if a and typeof(a[1]) == "string" then a[1] else ""
				end
				setLabel(tile:FindFirstChild("Label"), if def.Capacity then "CAPACITY" else string.upper(def.Name or def.Id))
			end
		end
	end
end
local function layoutRows(owned: { [string]: boolean })
	local key = selected
	local locked = key ~= nil and key ~= "General" and not owned[key]
	if secGeneral then
		secGeneral.Visible = key == "General"
	end
	if secTool then
		secTool.Visible = key ~= "General" and not locked
	end
	for k, rows in rowsOf do
		local on = k == key and not locked
		for _, f in rows do
			f.Visible = on
		end
	end
end
-- the selected entry in the list's view (CanvasPosition counts screen px: the window's Fit scale)
local function reveal(key: string)
	local b = entries[key]
	local l = list
	if not (b and l and gui) then
		return
	end
	local root = gui:FindFirstChild("Root")
	local fit = root and root:FindFirstChild("Fit")
	local k = if fit and fit:IsA("UIScale") and fit.Scale > 0 then fit.Scale else 1
	local y = b.Position.Y.Offset
	local top, bottom = y - ENT_H / 2 - ENT_TOP, y + ENT_H / 2 + 10
	local viewTop = l.CanvasPosition.Y / k
	if top < viewTop then
		l.CanvasPosition = Vector2.new(0, math.max(0, top) * k)
	elseif bottom > viewTop + LIST_H then
		l.CanvasPosition = Vector2.new(0, (bottom - LIST_H) * k)
	end
end
local function paintAll()
	local owned = ownedNow()
	local inHand = Hub.currentKey()
	for _, key in order do
		paintEntry(key, owned, inHand)
	end
	layoutRows(owned)
	paintLockedPage(owned)
	paintCounts(owned)
end
local painting = false
local function queuePaint()
	if painting then
		return
	end
	painting = true
	task.defer(function()
		painting = false
		paintAll()
	end)
end
-- (HUD refreshTool: the tool in hand changed)
Hub.toolChanged = queuePaint
-- (HUD paintBuys: after every refresh of the rows, and on every token change) the token pill, the counts and the bars
function Hub.paint()
	if pill and ctx then
		setLabel(pill:FindFirstChild("Value"), ctx.formatNumber(ctx.shownTokens()))
	end
	local owned = ownedNow()
	paintCounts(owned)
	paintLockedPage(owned)
	-- OWNED / MAXED (a level may have been the last one)
	local inHand = Hub.currentKey()
	for _, key in order do
		if owned[key] then
			paintEntry(key, owned, inHand)
		end
	end
end
-- (HUD paintNextBest) the BEST tag beside the pick's name; nil: no pick in this window
function Hub.best(row: Instance?)
	local tag = bestTag
	if not tag then
		return
	end
	local title = row and row:FindFirstChild("Title")
	if title and title:IsA("TextLabel") then
		tag.Position = UDim2.fromOffset(title.Position.X.Offset + textW(title.Text, title.TextSize) + 14, title.Position.Y.Offset)
		tag.Parent = row
		tag.Visible = true
	else
		tag.Visible = false
	end
end
-- (HUD predictBuy) a level bought: its row lights up and the new value pops
function Hub.bought(row: Instance?)
	local glow = row and row:FindFirstChild("Glow")
	if glow and glow:IsA("Frame") then
		glow.BackgroundTransparency = 0.45
		TweenService:Create(glow, TweenInfo.new(0.4, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
	end
	local pips = row and row:FindFirstChild("Track")
	local sc = pips and pips:FindFirstChild("FbPop")
	if sc and sc:IsA("UIScale") then
		Feedback.pop(sc, 0.18)
	end
end

local lastPrompt = -math.huge
-- Roblox's purchase window for a tool not owned (its INSTANT, THIS MATCH ONLY, Remotes.RobuxShop "Buy"); the server says
-- why when it cannot (the tutorial, the lobby, the Black Market, a purchase still open: RobuxShopClient shows it)
function Hub.prompt(key: string?)
	local k = key or selected
	if not k or k == "General" or Hub.owns(k) or os.clock() - lastPrompt < 0.8 then
		return
	end
	if marketLocked(k, ownedNow()) then
		return -- its page says where it unlocks
	end
	if blockedWhy() then
		Feedback.shake(paneBuy, 7) -- the button says why
		return
	end
	lastPrompt = os.clock()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("RobuxShop")
	if remote and remote:IsA("RemoteEvent") then
		remote:FireServer("Buy", PREFIX .. k)
	end
end
-- show an entry's upgrades (tapped: by the player, so a tool not owned opens its purchase window too)
function Hub.select(key: any, tapped: boolean?)
	local k = Hub.keyFor(key)
	selected = k
	paintAll()
	if gui then
		gui:SetAttribute("Tab", k)
	end
	task.defer(reveal, k)
	if tapped and not Hub.owns(k) then
		Hub.prompt(k)
	end
end

local function artOf(o: Instance?): (string?, boolean)
	local a = o and o:FindFirstChild("Art")
	if not (a and a:IsA("ImageLabel")) then
		return nil, false
	end
	local inks = 0
	for _, c in (o :: Instance):GetChildren() do
		if c.Name == "Ink" then
			inks += 1
		end
	end
	return a.Image, inks == 1
end

-- c = { upgradeTool, shownTokens, formatNumber, firstRows (HUD FIRST_ROWS, "Row<id>"), refresh (HUD refreshUpgrade) }
function Hub.build(screen: ScreenGui, c: any)
	gui = screen
	ctx = c
	local root = screen:WaitForChild("Root") :: Frame
	local stage = root:WaitForChild("Stage") :: Frame
	local icons = ReplicatedStorage:WaitForChild("UiIcons")
	-- the entries: GENERAL, the HAND, the tools in unlock order
	order = { "General", HAND }
	names = { General = "GENERAL", [HAND] = "HAND" }
	for n = 2, 64 do
		local def = ToolConfig.ByNumber[n]
		if not def then
			break
		end
		if Upgrades.Tools[def.Id] then
			table.insert(order, def.Id)
			names[def.Id] = string.upper(def.Name)
			toolDef[def.Id] = def
			blackMarket[def.Id] = def.BlackMarket == true
		end
	end
	for _, key in order do
		Hub.keys[key] = true
	end
	-- each entry's upgrades: the general ones (not HOT MACHINES: at the burn machine), a tool's with the "double" ones first
	-- (HUD FIRST_ROWS, user 2026-11-23)
	defsOf = { General = {} }
	for _, def in Upgrades.General do
		if not def.BuyAt then
			table.insert(defsOf.General, def)
		end
	end
	for _, key in order do
		local info = Upgrades.Tools[key]
		if info then
			local first, rest = {}, {}
			for _, def in info.Upgrades do
				table.insert(if ctx.firstRows and ctx.firstRows["Row" .. def.Id] then first else rest, def)
			end
			for _, def in rest do
				table.insert(first, def)
			end
			defsOf[key] = first
		end
	end
	-- the built window's art (the header's icon, the token coin, the arrow, each row's icon), then its parts go (Pop and
	-- Modal stay)
	local oldGeneral, oldTool = stage:FindFirstChild("SecGeneral"), stage:FindFirstChild("SecTool")
	local function oldRow(id: string): Instance?
		return (oldGeneral and oldGeneral:FindFirstChild("Row" .. id)) or (oldTool and oldTool:FindFirstChild("Row" .. id))
	end
	local headArt, headThin = artOf(stage:FindFirstChild("Icon"))
	local sample = oldRow("WalkSpeed") or oldRow("HandGrabAmount")
	local sampleBuy = sample and sample:FindFirstChild("Buy")
	local coinArt, coinThin = artOf(sampleBuy and sampleBuy:FindFirstChild("Icon"))
	local arrowImg = ""
	local oldArrow = sample and sample:FindFirstChild("Arrow")
	if oldArrow and oldArrow:IsA("ImageLabel") then
		arrowImg = oldArrow.Image
	else
		local a = icons:GetAttribute("arrow")
		arrowImg = if typeof(a) == "string" then a else ""
	end
	for key, defs in defsOf do
		for _, def in defs do
			keyOfId[def.Id] = key
			local r = oldRow(def.Id)
			local img, thin = artOf(r and r:FindFirstChild("Icon"))
			if not img then
				local a = icons:GetAttribute(if def.Capacity then "bag" else (def.Icon or "upgrade"))
				img = if typeof(a) == "string" then a else nil
			end
			rowArt[def.Id] = { img, thin }
		end
	end
	for _, child in stage:GetChildren() do
		if child.Name ~= "Pop" and child.Name ~= "Modal" then
			child.Parent = nil
		end
	end
	root.Size = UDim2.fromOffset(ROOT_W, ROOT_H)
	screen:SetAttribute("ListTop", nil) -- (FolkStudUI.fitUpgrade: the built window's lists only)
	screen:SetAttribute("NeedW", ROOT_W + 10)
	screen:SetAttribute("NeedH", ROOT_H + 30)
	screen:SetAttribute("UpgradeV2", true) -- FolkStudUI: no phone pass of the built window (phoneUpgrade); setTab comes here
	-- the window: the kit's frame, gold header, title, X; the tokens in the header
	M.kitWindow(stage, WX, WY, WW, WH, "UPGRADES", headArt, headThin)
	pill = kit.headerPill(stage, "TokenPill", WX + WW - 64 - 14 - 176, WY + 11, 176, coinArt, coinThin, "0")
	-- the list
	list = kit.new("ScrollingFrame", { Name = "List", BackgroundTransparency = 1, Position = UDim2.fromOffset(LIST_X, LIST_Y), Size = UDim2.fromOffset(LIST_W, LIST_H),
		ScrollBarThickness = 8, ScrollBarImageColor3 = hex("9A9A9A"), BottomImage = "", TopImage = "", ZIndex = 2,
		CanvasSize = UDim2.fromOffset(0, ENT_TOP + #order * ENT_PITCH), ScrollingDirection = Enum.ScrollingDirection.Y }, stage)
	for i, key in order do
		buildEntry(i, key, icons)
	end
	-- the pane: the rows of an owned entry, or the page of a tool not owned
	local function sec(name: string): ScrollingFrame
		return kit.new("ScrollingFrame", { Name = name, BackgroundTransparency = 1, Position = UDim2.fromOffset(SEC_X, SEC_Y), Size = UDim2.fromOffset(SEC_W, SEC_H),
			ScrollBarThickness = 0, ScrollingEnabled = false, CanvasSize = UDim2.fromOffset(0, SEC_H), ZIndex = 2, Visible = false }, stage)
	end
	secGeneral = sec("SecGeneral")
	secTool = sec("SecTool")
	local lockArt = icons:GetAttribute("lock")
	-- the page of a tool not owned: what it is, the Robux button, the rack's token price, its upgrades
	local page = kit.new("Frame", { Name = "LockedPage", BackgroundTransparency = 1, Position = UDim2.fromOffset(SEC_X + ROW_X, SEC_Y + ROW_TOP), Size = UDim2.fromOffset(ROW_W, ROWS_H), ZIndex = 2, Visible = false }, stage)
	lockedPage = page
	local card = kit.rect(page, "Card", 0, 0, ROW_W, 276, 16, 2)
	kit.ink(card, 4)
	kit.grad(card, M.WIN.row[1], M.WIN.row[2])
	local slot = kit.rect(card, "Slot", 16, 16, 240, 244, 14, 3)
	kit.ink(slot, 4)
	kit.grad(slot, hex("9A5CF0"), hex("3D1670"))
	kit.new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(210, 210), ZIndex = 4 }, slot)
	bigText(card, "Name", "", 278, 42, 42, 5, WHITE, "left")
	kit.text(card, "Desc", "", 278, 88, 26, 5, LAVENDER, "left")
	local buy = kit.button(card, "PaneBuy", 278, 124, 292, 136, 14, M.COLOR.btnLime, 4, { action = "robux", plain = true, lip = 5 })
	kit.art(buy, "Robux", ROBUX_ICON, 110, 44, 42, 6)
	bigText(buy, "Price", "", 140, 44, 44, 6, WHITE, "left")
	kit.text(buy, "Label", "THIS MATCH ONLY", 146, 97, 24, 6)
	paneBuy = buy
	local rack = kit.rect(card, "Rack", 588, 124, 292, 131, 14, 3, PLATE)
	kit.ink(rack, 4)
	kit.text(rack, "Title", "OR AT THE TOOL RACK", 146, 25, 23, 5, LAVENDER)
	if coinArt then
		kit.sticker(rack, "Icon", coinArt, 100, 65, 40, 5, nil, coinThin)
	end
	bigText(rack, "Price", "", 130, 65, 34, 6, WHITE, "left")
	kit.text(rack, "Note", "", 146, 104, 22, 5, GOLD_TEXT)
	local bar = kit.rect(rack, "Bar", 26, 96, 240, 16, 7, 4, hex("3A1867"))
	kit.ink(bar, 3)
	kit.rect(bar, "Fill", 0, 0, 0, 16, 7, 5, GOLD_FILL)
	local market = kit.rect(card, "Market", 278, 124, 602, 131, 14, 3)
	kit.ink(market, 4)
	kit.grad(market, CHIP_PURPLE[1], CHIP_PURPLE[2])
	bigText(market, "Title", "BLACK MARKET", 301, 46, 38, 5, WHITE)
	kit.text(market, "Label", "UNLOCK IT IN THE LOBBY", 301, 92, 26, 5, WHITE)
	market.Visible = false
	for i = 1, 6 do
		local tile = kit.rect(page, "Up" .. i, 0, 294, 200, 130, 14, 2)
		kit.ink(tile, 4)
		kit.grad(tile, hex("3A1867"), hex("2A0F4D"))
		kit.new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, 38), Size = UDim2.fromOffset(52, 52), ZIndex = 4 }, tile)
		local l = kit.text(tile, "Label", "", 0, 95, 22, 5)
		l.AutomaticSize = Enum.AutomaticSize.None
		l.TextWrapped = true
		l.Position = UDim2.new(0.5, 0, 0, 95)
		l.Size = UDim2.new(1, -14, 0, 54)
		tile.Visible = false
	end
	-- the effect values: no unit (the line under the name says what it is), 5+ digit numbers in K / M; kept so on every
	-- repaint
	local function compactNumbers(label: Instance?)
		if not (label and label:IsA("TextLabel")) then
			return
		end
		local function apply()
			local t = label.Text
			local plain = (t:gsub("^(%S+) %a+$", "%1")) -- "7 ITEMS", "4.8 STUDS", "36 DEG", "2 DICE"
			local n = (plain:gsub("(%.?)(%d+)", function(dot: string, d: string): string?
				if dot ~= "" or #d < 5 then
					return nil
				end
				local v = tonumber(d) or 0
				if v >= 1e6 then
					return (string.format("%.1f", v / 1e6):gsub("%.0$", "")) .. "M"
				elseif v >= 1e5 then
					return tostring(math.floor(v / 1e3)) .. "K"
				end
				return (string.format("%.1f", v / 1e3):gsub("%.0$", "")) .. "K"
			end))
			if n ~= t then
				label.Text = n
			end
		end
		label:GetPropertyChangedSignal("Text"):Connect(apply)
		apply()
	end
	local function buildRow(parent: Instance?, def: any, toolId: string?, y: number, h: number): Frame
		local f = kit.rect(parent, "Row" .. def.Id, ROW_X, y, ROW_W, h, 14, 2, hex("14041F"))
		kit.ink(f, 4)
		f:SetAttribute("NoHover", true)
		if toolId then
			f:SetAttribute("Tool", toolId)
		end
		f.Visible = false
		local mid = math.floor((h - 6) / 2)
		local face = kit.rect(f, "Face", 0, 0, ROW_W, h - 6, 13, 2)
		kit.grad(face, M.WIN.row[1], M.WIN.row[2])
		local glow = kit.rect(f, "Glow", 0, 0, ROW_W, h - 6, 13, 3, LIME) -- (Hub.bought)
		glow.BackgroundTransparency = 1
		local art = rowArt[def.Id]
		if art and art[1] then
			kit.sticker(f, "Icon", art[1], 43, mid, if h > 90 then 66 else 58, 4, nil, art[2])
		end
		local title = if def.Capacity then "CAPACITY" else string.upper(def.Name or def.Id)
		kit.text(f, "Title", title, 86, mid - 15, 29, 5, WHITE, "left")
		kit.text(f, "Desc", SHORT[def.Id] or (if def.Capacity then CAPACITY_SHORT else string.upper(def.Desc or "")), 86, mid + 17, 23, 5, LAVENDER, "left")
		bigText(f, "Value", "", MID_X, mid - 14, 31, 5, GOLD_TEXT)
		bigText(f, "ValueFrom", "", MID_X - 20, mid - 14, 31, 5, WHITE, "right")
		kit.new("ImageLabel", { Name = "Arrow", BackgroundTransparency = 1, Image = arrowImg, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(MID_X, mid - 14), Size = UDim2.fromOffset(26, 26), ZIndex = 5 }, f)
		bigText(f, "ValueTo", "", MID_X + 20, mid - 14, 31, 5, LIME, "left")
		for _, n in { "Value", "ValueFrom", "ValueTo" } do
			compactNumbers(f:FindFirstChild(n))
		end
		local track = kit.new("Frame", { Name = "Track", BackgroundTransparency = 1, Position = UDim2.fromOffset(MID_X - 103, mid + 9), Size = UDim2.fromOffset(206, 15), ZIndex = 3 }, f)
		kit.new("Frame", { Name = "Pips", BackgroundTransparency = 1, Size = UDim2.fromOffset(206, 15), ZIndex = 4 }, track)
		kit.new("UIScale", { Name = "FbPop" }, track)
		kit.text(track, "Level", "", 210, 7, 19, 5, WHITE, "left").Visible = false -- (FolkStudUI.setUpgradeRow writes it; the pips say it)
		local bh = h - 6 - 12
		local b = kit.button(f, "Buy", BUY_X, 6, BUY_W, bh, 12, M.COLOR.btnLime, 4, { action = "buy", offer = def.Id, plain = true, lip = 4 })
		local by = math.floor((bh - 4) / 2)
		b:SetAttribute("MidY", by)
		if coinArt then
			kit.sticker(b, "Icon", coinArt, 44, by, 42, b.ZIndex + 1, nil, coinThin)
		end
		bigText(b, "Price", "0", 122, by, 32, b.ZIndex + 2, WHITE)
		local need = kit.rect(b, "Need", 10, bh - 4 - 13, BUY_W - 20, 8, 4, b.ZIndex + 1, hex("2B1A44"))
		kit.ink(need, 2)
		kit.rect(need, "Fill", 0, 0, 0, 8, 4, b.ZIndex + 2, GOLD_FILL)
		need.Visible = false
		local maxed = kit.rect(f, "Maxed", BUY_X, 6, BUY_W, bh, 12, 3, PLATE)
		kit.ink(maxed, 4)
		kit.text(maxed, "Label", "MAXED!", BUY_W / 2, bh / 2, 28, 4, GOLD_FILL)
		maxed.Visible = false
		rowOf[def.Id] = f
		return f
	end
	for _, key in order do
		local rows: { Frame } = {}
		local defs = defsOf[key] or {}
		local pitch = math.floor(ROWS_H / math.max(#defs, 4))
		for i, def in defs do
			table.insert(rows, buildRow(if key == "General" then secGeneral else secTool, def, if key == "General" then nil else key, ROW_TOP + (i - 1) * pitch, pitch - 9))
		end
		rowsOf[key] = rows
	end
	bestTag = newChip(secTool, "BestTag", 0, 0, 27, 19, 6, 0)
	setChip(bestTag, "BEST", CHIP_LIME)
	bestTag.Visible = false
	-- kept current: the tools owned, the Black Market, the tool in hand; the INSTANT prices
	for _, name in { "ToolsOwned", "Gear", "Tool", "LentTool", "OwnTool", "InLobby", "TutStep" } do
		player:GetAttributeChangedSignal(name):Connect(queuePaint)
	end
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
		local remote = remotes and remotes:WaitForChild("RobuxShop", 30)
		if remote and remote:IsA("RemoteEvent") then
			remote.OnClientEvent:Connect(function(kind: unknown, data: unknown)
				if kind == "Prices" and typeof(data) == "table" then
					for k, v in data :: { [any]: any } do
						if typeof(k) == "string" and typeof(v) == "number" then
							prices[k] = v
						end
					end
					queuePaint()
				end
			end)
		end
		-- the server's prices come about 2 s after joining: the ones still missing are read from Roblox
		task.wait(5)
		for _, key in order do
			local item = ShopConfig.ByKey[PREFIX .. key]
			if item and prices[item.Key] == nil and typeof(item.Id) == "number" and item.Id > 0 then
				local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, item.Id, Enum.InfoType.Product)
				if ok and type(info) == "table" and typeof(info.PriceInRobux) == "number" then
					prices[item.Key] = info.PriceInRobux
				end
			end
		end
		queuePaint()
	end)
	-- FolkStudUI.setTab (the tutorial's "Tool", any older caller) selects here
	M.upgradeTabHook = function(g: any, key: any)
		if g == gui then
			Hub.select(key, false)
		end
	end
	Hub.select(Hub.currentKey(), false)
	-- a new scale (another screen size) puts the list back at its top: the selected entry in view again
	task.defer(function()
		local fit = root:WaitForChild("Fit", 10)
		if fit and fit:IsA("UIScale") then
			fit:GetPropertyChangedSignal("Scale"):Connect(function()
				if selected then
					task.defer(reveal, selected)
				end
			end)
		end
	end)
end

return Hub
