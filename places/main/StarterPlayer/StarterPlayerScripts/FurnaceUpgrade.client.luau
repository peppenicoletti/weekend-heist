--!strict
-- FurnaceUpgrade (Agent A, 2026-11-25, record A-2026-11-25-furnace-rework; vault note "Weekend Heist - Core Loop", ## HOT
-- MACHINES at the burn machine (2026-11-25)). User: HOT MACHINES is bought at the burn machine, "un prompt ui che
-- cliccandolo apre una ui che mostra i dati della burn machine e il costo di upgradarla e i dati della burn machine dopo"
-- (approved v2 mockups, tools/mockups/2026-11-25/furnace-rework):
--   * the prompt Workspace.Casino.Map.MoneyBurn.HotMachinesPrompt (Custom, Action "OpenFurnace"; the server ignores it)
--     shows a card at the bottom of the screen in the racks' look (RackDisplay): HOT MACHINES, LV n/max, the burn speed and
--     UPGRADE (E, the gamepad's X, or a tap). It is off during the tutorial;
--   * pressing it opens StarterGui/WH_FurnaceUpgrade (FolkStudUI.furnaceUpgrade): the machine now and after the next level
--     (burn speed; seconds to burn this player's full bag, Shared.Economy.BurnSeconds), the price and BUY, or MAXED;
--   * BUY fires Remotes/BuyUpgrade("BurnSpeed"), the General upgrade path: UpgradeSystem checks the tokens and that the
--     player is at the furnace. The window shows the bought level at once (user 2026-11-13: purchases show at the click)
--     and goes back if the server has not confirmed it within PENDING_TIMEOUT; the HUD plays the ching and the token
--     count-down on the server's answer, and BurnMachineAnimator evolves the machine once the window closes;
--   * the window closes CLOSE_RANGE studs from the prompt, in a menu or cutscene, or when another window opens.
-- (A, 2026-12-13, record A-2026-12-13-furnace-best-buy; user: "aggiungila nel best buy consigli, rendi la ui un po piu
-- grande quando cammini sopra per upgradare, e se e nel best buy quando ci cammini sopra respira con animazione")
--   * the card is CARD_GROW (1.3) times its old size (on a small screen only as far as its row has room);
--   * while HOT MACHINES is the BEST BUY (Shared/Advisor: its next level is due, Advisor.FurnaceDue) the card breathes like
--     the quest strip (QuestConfig.CardBreath: it grows, turns gold with a white shine, a gold rim on a black edge) under
--     a BEST BUY! chip, and a BEST BUY card (RackDisplay's NEXT card look) hangs over the burn machine, seen from
--     anywhere, above the BURN HERE sign when that shows. Reduce effects: no growing, a still gold.
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys; user: "ci devono essere best buy separati per comprare tool e bag e
-- per gli upgrade", "aggiungi best buy all'apertura fornace ui"; mockups approved 2026-12-15) HOT MACHINES is in the
-- upgrades' own pick now, the BEST UPGRADE (Advisor.PickUpgrade): the chips read BEST UPGRADE! in green, and the window
-- shows the pick as it opens (see "The BEST UPGRADE in the window").

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local M = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any -- (B, 2026-12-01, mobile UI audit F1/F2) the card and BUY on small screens

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
-- (A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades) HOT MACHINES' price with the General upgrade DISCOUNT
local ShopPrice = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any
-- (A, 2026-12-13, record A-2026-12-13-furnace-best-buy) the BEST BUY and the quest strip's breath
local RunService = game:GetService("RunService")
local Advisor = require(Shared:WaitForChild("Advisor")) :: any
local QuestConfig = require(Shared:WaitForChild("QuestConfig")) :: any
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")
local buyUpgrade = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("BuyUpgrade") :: RemoteEvent
local casino = workspace:WaitForChild("Casino")

local UPGRADE_ID = "BurnSpeed"
local PROMPT_PART = "HotMachinesPrompt"
local CLOSE_RANGE = 14 -- studs from the prompt part (the prompt reaches 10; the server allows 18)
local PENDING_TIMEOUT = 4 -- s
local BUY_GAP = 0.35 -- s between two purchases (the server drops requests closer than 0.3 s)
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local BLUE = { Color3.fromRGB(111, 208, 255), Color3.fromRGB(33, 147, 234) }
local BODY = { Color3.fromRGB(61, 22, 112), Color3.fromRGB(38, 10, 66) }
local OTHER_WINDOWS = { "FolkUpgrade", "WH_LobbyRobux", "WH_GameSettings" }
local CARD_GROW = 1.3 -- (A, 2026-12-13) the walk-on card's size against the 2026-11-25 one
local GOLD = { Color3.fromRGB(255, 240, 122), Color3.fromRGB(255, 180, 31) } -- (RackDisplay's)
local LIME = { Color3.fromRGB(166, 242, 90), Color3.fromRGB(88, 194, 31) }
local GREY = { Color3.fromRGB(188, 185, 204), Color3.fromRGB(142, 138, 163) }
local CB = QuestConfig.CardBreath -- the quest strip's breath (QuestClient)
local BREATH_PERIOD = QuestConfig.ItemOutline.Period
local SIGN_ABOVE = 9 -- studs from the prompt part up to the BEST BUY card's bottom edge
local SIGN_CLEAR = 0.6 -- studs between the BURN HERE sign's top and the BEST BUY card, when both show
-- (B, 2026-12-19, phone UI) on touch the BEST BUY card over the burn machine is drawn at 0.7 (119 x 70; RackDisplay's NEXT
-- cards the same) and, on every device, seen from anywhere (the user's BEST BUY rule: the 70-stud touch cap of earlier today
-- is gone); the prompt card shows once the prompt has been up CARD_SHOW_AFTER s and goes CARD_HIDE_AFTER s after it hid
-- (walking past the machine flashed it for 0.3-0.5 s, on every device)
local TOUCH_CARD_SCALE = 0.7 -- (B, 2026-12-19, phone UI)
local CARD_SHOW_AFTER, CARD_HIDE_AFTER = 0.25, 0.4 -- (B, 2026-12-19, phone UI)

local def: any = nil
for _, d in LoopConfig.Upgrades.General do
	if d.Id == UPGRADE_ID then
		def = d
	end
end
if not def then
	warn("[FurnaceUpgrade] no " .. UPGRADE_ID .. " in LoopConfig.Upgrades.General")
	return
end
local window = playerGui:WaitForChild("WH_FurnaceUpgrade") :: ScreenGui
local function stageOf(): Instance
	return (window :: any).Root.Stage
end

local function icon(name: string): string
	local v = uiIcons:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end
local function num(name: string, default: number): number
	local v = player:GetAttribute(name)
	return if typeof(v) == "number" then v else default
end
local function comma(n: number): string
	local s = tostring(math.floor(n + 0.5))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
local function speedText(v: number): string
	return "x" .. (if v == math.floor(v) then tostring(math.floor(v)) else string.format("%.1f", v))
end
local function secsText(s: number): string
	return if s < 10 then string.format("%.1fs", s) else string.format("%ds", math.floor(s + 0.5))
end
local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true
end
-- (B, 2026-12-19, phone UI) knocked down: the server's Downed (Systems/ReviveShop), or ReviveClient's local ReviveCard while
-- its REVIVE card is up
local function knockedOut(): boolean
	return player:GetAttribute("Downed") == true or player:GetAttribute("ReviveCard") == true
end
local function inTutorial(): boolean
	local s = player:GetAttribute("TutStep")
	return typeof(s) == "number" and s > 0
end
-- (A, 2026-12-15) the BEST UPGRADE (the upgrades' kept pick, Advisor.PickUpgrade), in a heist; nil elsewhere
local function upgradePick(): any?
	if player:GetAttribute("InGame") ~= true or player:GetAttribute("InLobby") == true or inTutorial() then
		return nil
	end
	local ok, o = pcall(function()
		return Advisor.PickUpgrade(player)
	end)
	return if ok then o else nil
end
-- (A, 2026-12-13) HOT MACHINES is the pick (2026-12-15: the BEST UPGRADE; was the one BEST BUY)
local function isBest(): boolean
	local o = upgradePick()
	return o ~= nil and Advisor.Where(o) == "Furnace"
end

-- a purchase shown at the click, until the server's level reaches it or PENDING_TIMEOUT passes
local pendingLevel, pendingCost, pendingAt = 0, 0, 0
local function serverLevel(): number
	return math.clamp(math.floor(num("Up_" .. UPGRADE_ID, 1)), 1, #def.Levels)
end
local function shownLevel(): number
	local level = serverLevel()
	if pendingLevel > level and os.clock() - pendingAt <= PENDING_TIMEOUT then
		return pendingLevel
	end
	return level
end
local function shownTokens(): number
	local t = num("Tokens", 0)
	if pendingLevel > serverLevel() and os.clock() - pendingAt <= PENDING_TIMEOUT then
		t -= pendingCost
	end
	return t
end

type State = { Level: number, Max: number, Now: number, Next: number?, Cost: number?, Afford: boolean, Bag: number, Tokens: number }
local function state(): State
	local level = shownLevel()
	local nxt = def.Levels[level + 1]
	local tokens = shownTokens()
	local cost = if nxt then ShopPrice.Upgrade(player, nxt.Cost) else nil
	return {
		Level = level, Max = #def.Levels, Now = def.Levels[level].Value, Next = if nxt then nxt.Value else nil, Cost = cost,
		Afford = cost ~= nil and tokens >= cost, Bag = math.max(1, num("BagCapacity", 1)), Tokens = tokens,
	}
end

----------------------------------------------------------------------------------------------------
-- The window
----------------------------------------------------------------------------------------------------

local function paintWindow()
	local st = state()
	M.setFurnaceUpgrade(window, {
		level = st.Level, max = st.Max, now = speedText(st.Now), nowSecs = secsText(Economy.BurnSeconds(st.Bag, st.Now)),
		next = if st.Next then speedText(st.Next) else nil, nextSecs = if st.Next then secsText(Economy.BurnSeconds(st.Bag, st.Next)) else nil,
		bag = comma(st.Bag), cost = st.Cost or 0, tokens = st.Tokens, afford = st.Afford,
	})
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2 (QuestConfig's flag: no new local): no bags, so
	-- the note FolkStudUI writes ("... YOUR FULL BAG ...") names a full load instead
	if QuestConfig.RackV2 == true then
		local root = window:FindFirstChild("Root")
		local stage = root and root:FindFirstChild("Stage")
		local note = stage and stage:FindFirstChild("Note")
		if note and note:IsA("TextLabel") then
			note.Text = string.format("SECONDS TO BURN A FULL LOAD (%s ITEMS)", comma(st.Bag))
		end
	end
end

local prompt: ProximityPrompt? = nil
local promptPart: BasePart? = nil
local lastBuyAt = -math.huge
M.live(window, {
	buy = function(_offer: any)
		local now = os.clock()
		if now - lastBuyAt < BUY_GAP then
			return
		end
		lastBuyAt = now
		local st = state()
		if not st.Cost then
			return
		end
		if not st.Afford then
			local buy = stageOf():FindFirstChild("Buy")
			if buy and buy:IsA("GuiObject") then
				Feedback.shake(buy, 7)
			end
			-- (A, 2026-12-03, record A-2026-12-03-four-adjustments) the "nope" buzz: the HUD's notice stays quiet while this
			-- window covers it, so the refusal was silent (the window's open / close sounds come from FolkStudUI.show)
			Feedback.refuse()
			Feedback.notice(string.format("NEED %s MORE TOKENS", comma(st.Cost - st.Tokens)), "bad:tokens")
			return
		end
		pendingLevel, pendingCost, pendingAt = st.Level + 1, st.Cost, now
		paintWindow()
		-- the bought level lights up (the HUD plays the ching on the server's answer)
		local lvl = stageOf():FindFirstChild("Level")
		if lvl and lvl:IsA("TextLabel") then
			Feedback.flash(lvl, Feedback.Colors.Good, 0.35)
		end
		local buy = stageOf():FindFirstChild("Buy")
		local pop = buy and buy:FindFirstChild("Pop")
		Feedback.pop(if pop and pop:IsA("UIScale") then pop else nil, 0.16)
		buyUpgrade:FireServer(UPGRADE_ID)
		task.delay(PENDING_TIMEOUT + 0.05, paintWindow) -- refused: back to the server's values
	end,
})

-- (B, 2026-12-01, mobile UI audit F2) BUY is 64 design px tall, drawn 42 px on a phone (window scale 0.66): 72 on a small
-- screen draws it 47 px. It grows about its centre (there are 26 px free under it); its shadow, label, price and coin follow.
local buyTall = false
local function tuneBuy()
	local want = Device.compact()
	if want == buyTall then
		return
	end
	local stage = stageOf()
	local buy, shadow = stage:FindFirstChild("Buy"), stage:FindFirstChild("BuyShadow")
	if not (buy and buy:IsA("GuiObject") and shadow and shadow:IsA("GuiObject")) then
		return
	end
	buyTall = want
	local d = if want then 8 else -8
	buy.Size += UDim2.fromOffset(0, d)
	shadow.Size += UDim2.fromOffset(0, d)
	shadow.Position -= UDim2.fromOffset(0, d / 2)
	for _, c in buy:GetChildren() do
		if c:IsA("GuiObject") and c.Name ~= "Face" then
			c.Position += UDim2.fromOffset(0, d / 2)
		end
	end
end
tuneBuy()
Device.Changed:Connect(tuneBuy)

local function closeWindow()
	if window.Enabled then
		M.show(window, false)
	else
		-- (B, 2026-12-19, finish) already off (a cutscene turned it off with the HUD): the close still counts a turn in
		-- FolkStudUI.show's ShowTurn, so the cutscene's end does not bring the window back (EventCutscenes compares it)
		window:SetAttribute("ShowTurn", (tonumber(window:GetAttribute("ShowTurn")) or 0) + 1)
	end
end
local function openWindow()
	if window.Enabled or inMenu() then
		return
	end
	for _, name in OTHER_WINDOWS do
		local g = playerGui:FindFirstChild(name)
		if g and g:IsA("ScreenGui") and g.Enabled then
			M.show(g, false)
		end
	end
	paintWindow()
	M.show(window, true)
end

----------------------------------------------------------------------------------------------------
-- The prompt card (bottom of the screen, above the hotbar; RackDisplay's card)
----------------------------------------------------------------------------------------------------

local cardGui = Instance.new("ScreenGui")
cardGui.Name = "FurnacePromptCard"
cardGui.ResetOnSpawn = false
cardGui.IgnoreGuiInset = true
cardGui.DisplayOrder = 8
cardGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- (A, 2026-12-13) the breath's gold under the card's content
local breath: any = nil -- (A, 2026-12-13) the breathing card's parts, while it breathes
cardGui.Parent = playerGui
local cardRoot: Frame? = nil
local cardInput: Enum.ProximityPromptInputType? = nil -- the prompt shows (with this input) or nil

local function text(parent: Instance, value: string, size: UDim2, pos: UDim2, ts: number, color: Color3?, stroke: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = size
	t.Position = pos
	t.FontFace = FONT
	t.Text = value
	t.TextSize = ts
	t.TextColor3 = color or Color3.new(1, 1, 1)
	t.TextWrapped = true
	t.Parent = parent
	if stroke then
		local s = Instance.new("UIStroke")
		s.Thickness = stroke
		s.Color = Color3.new(0, 0, 0)
		s.Parent = t
	end
	return t
end
local function image(parent: Instance, id: string, size: UDim2, pos: UDim2): ImageLabel
	local i = Instance.new("ImageLabel")
	i.BackgroundTransparency = 1
	i.Image = id
	i.Size = size
	i.Position = pos
	i.ScaleType = Enum.ScaleType.Fit
	i.Parent = parent
	return i
end
local function gradient(parent: Instance, c0: Color3, c1: Color3)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(c0, c1)
	g.Parent = parent
end
local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end
local function stroke(parent: Instance, t: number, border: boolean?)
	local s = Instance.new("UIStroke")
	s.Thickness = t
	s.Color = Color3.new(0, 0, 0)
	if border then
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end
	s.Parent = parent
end
-- (A, 2026-12-13) a rounded plate (gold: the breath's gradient), a pill and the BEST BUY! chip (RackDisplay's)
local function plate(parent: Instance, name: string, radius: number, color: Color3, gold: boolean): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	corner(f, radius)
	if gold then
		gradient(f, CB.Light, CB.Deep)
	end
	f.Parent = parent
	return f
end
local function pill(parent: Instance, size: UDim2, pos: UDim2, c: { Color3 }): Frame
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BorderSizePixel = 0
	f.Parent = parent
	local r = Instance.new("UICorner")
	r.CornerRadius = UDim.new(1, 0)
	r.Parent = f
	stroke(f, 2.5, true)
	gradient(f, c[1], c[2])
	return f
end
local function bestChip(parent: Instance): Frame
	-- (A, 2026-12-15) green, BEST UPGRADE! with a check (the racks' BEST BUY! stays gold)
	local chip = pill(parent, UDim2.fromOffset(150, 24), UDim2.fromOffset(0, 0), LIME)
	chip.Name = "Best"
	chip.AnchorPoint = Vector2.new(0.5, 0.5)
	image(chip, icon("check"), UDim2.fromOffset(22, 22), UDim2.fromOffset(6, 1))
	text(chip, "BEST UPGRADE!", UDim2.new(1, -30, 1, 0), UDim2.fromOffset(28, 0), 16, Color3.new(1, 1, 1), 2)
	return chip
end
local function hudScale(): number
	local hud = playerGui:FindFirstChild("HeistHud")
	local top = hud and hud:FindFirstChild("Top")
	local fit = top and top:FindFirstChild("Fit")
	return if fit and fit:IsA("UIScale") then fit.Scale else 1
end

-- (B, 2026-12-01, mobile UI audit F1) on a small screen the card sits just above the tool slot, between the token / bag
-- plates (left) and the mountain meter (right): it was centred 76 px up and covered the tool slot and the token count
local function hudRect(name: string): Rect?
	local hud = playerGui:FindFirstChild("HeistHud")
	local f = hud and hud:FindFirstChild(name)
	if f and f:IsA("GuiObject") and f.Visible and f.AbsoluteSize.X > 0 then
		return Rect.new(f.AbsolutePosition, f.AbsolutePosition + f.AbsoluteSize)
	end
	return nil
end
local function cardSpot(w: number, h: number): (number, number, number)
	local size = cardGui.AbsoluteSize
	if size.X < 10 then
		size = workspace.CurrentCamera.ViewportSize
	end
	local bottom = size.Y - 8
	local tool = hudRect("ToolSlot")
	if tool then
		bottom = math.min(bottom, tool.Min.Y - 6)
	end
	local mid = size.X / 2
	local left, right = 8, size.X - 8
	local function sameRow(r: Rect): boolean
		return r.Min.Y < bottom and r.Max.Y > bottom - h
	end
	for _, name in { "Currency", "Stats" } do
		local r = hudRect(name)
		if r and sameRow(r) and r.Max.X < mid then
			left = math.max(left, r.Max.X + 6)
		end
	end
	local m = hudRect("Mountain")
	if m and sameRow(m) and m.Min.X > mid then
		right = math.min(right, m.Min.X - 6)
	end
	local function spot(): number
		return math.clamp(mid - w / 2, left, math.max(left, right - w))
	end
	-- (B, 2026-12-01, mobile UI round 2 R2-F3) the on-screen touch buttons (WH_TouchPad: FIRE / USE, RELOAD) take taps even
	-- where they draw nothing, so the card keeps off them: beside them when the row has room, else above them (on the
	-- 959 x 599 tablets UPGRADE lay over FIRE). Their rects are taken into the card's own space (the gui's origin).
	local pads: { Rect } = {}
	local tp = playerGui:FindFirstChild("WH_TouchPad")
	if tp and tp:IsA("ScreenGui") and tp.Enabled then
		local origin = cardGui.AbsolutePosition
		for _, b in tp:GetDescendants() do
			if b:IsA("GuiButton") and b.Active and b.AbsoluteSize.X > 4 and b.AbsoluteSize.Y > 4 then
				local shown = true
				local a: Instance? = b
				while a and a:IsA("GuiObject") do
					if not (a :: GuiObject).Visible then
						shown = false
						break
					end
					a = a.Parent
				end
				if shown then
					local p0 = b.AbsolutePosition - origin
					table.insert(pads, Rect.new(p0, p0 + b.AbsoluteSize))
				end
			end
		end
	end
	for _ = 1, 2 do
		for _, r in pads do
			local x = spot()
			if r.Min.Y < bottom and r.Max.Y > bottom - h and r.Min.X < x + w and r.Max.X > x then
				if r.Min.X >= mid and r.Min.X - 6 - w >= left then
					right = math.min(right, r.Min.X - 6)
				elseif r.Max.X <= mid and r.Max.X + 6 + w <= right then
					left = math.max(left, r.Max.X + 6)
				else
					bottom = math.min(bottom, r.Min.Y - 6)
				end
			end
		end
	end
	return spot(), bottom, right - left -- (A, 2026-12-13) and the row's room
end

-- (B, 2026-12-19, phone UI) the prompts shown to this player now (PromptShown in, PromptHidden out; weak keys): the card's
-- button presses the prompt only while it shows, not during the card's CARD_HIDE_AFTER linger. cardWatch: the card's prompt
-- watched while the card is up (turned off or gone, the card goes at once)
local promptUp: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local cardWatch: { RBXScriptConnection } = {}
local function hideCard()
	breath = nil
	if cardRoot then
		cardRoot:Destroy()
		cardRoot = nil
	end
	for _, c in cardWatch do -- (B, 2026-12-19, phone UI)
		c:Disconnect()
	end
	table.clear(cardWatch) -- (B, 2026-12-19, phone UI)
end
local function showCard()
	hideCard()
	local p = prompt
	local inputType = cardInput
	if not p or not inputType or window.Enabled or inMenu() or knockedOut() or not p.Enabled or not p:IsDescendantOf(workspace) then -- (B, 2026-12-19, phone UI) + never for a prompt off or gone; (B, 2026-12-19, phone UI) nor while knocked down
		return
	end
	local st = state()
	local best = isBest() -- (A, 2026-12-13) HOT MACHINES is the BEST BUY: the card breathes
	local touch = inputType == Enum.ProximityPromptInputType.Touch
	-- (B, 2026-12-01, mobile UI audit F1) touch or a small screen: UPGRADE at least 44 px tall as drawn (was 124x42 design at
	-- 0.78 = 97x33), text at least 11 px, and the card above the tool slot, clear of the token plates
	local small = touch or Device.compact()
	local base = if small then math.max(hudScale(), 0.68) else math.max(hudScale(), 0.85)
	local cs = base * CARD_GROW -- (A, 2026-12-13) 1.3x
	local bw = if small then 132 else 124 -- the button's design width
	local bh, ch = 42, 92
	local function measure()
		bh = if small then math.max(42, math.ceil(46 / cs)) else 42 -- its design height
		ch = if small then math.max(92, 42 + bh + 6) else 92 -- the card's design height
	end
	measure()
	-- (A, 2026-12-13) the card is a holder (its place and scale) around Body (the card itself); the breath's gold rim goes
	-- behind Body, the BEST BUY! chip over it
	local root = Instance.new("Frame")
	root.Name = "Card"
	-- (B, 2026-12-19, finish) the BEST BUY rim and its black edge (CB.RimWidth + CB.Edge design px round the card, at the
	-- card's scale and up to the breath's 1 + CB.Grow) hang under the card's bottom edge: the card goes up by as much, so
	-- they stay out of the gap over the tool slot
	local function hang(): number
		return if best then math.ceil((CB.RimWidth + CB.Edge) * cs * (1 + CB.Grow)) else 0
	end
	if small then
		local px, py, room = cardSpot(330 * cs, ch * cs)
		if 330 * cs > room then -- (A, 2026-12-13) never wider than its row (between the plates): back toward the old size
			cs = math.max(base, room / 330)
			measure()
			px, py = cardSpot(330 * cs, ch * cs)
		end
		root.AnchorPoint = Vector2.new(0, 1)
		root.Position = UDim2.fromOffset(px, py - hang())
	else
		root.AnchorPoint = Vector2.new(0.5, 1)
		-- (B, 2026-12-19, readiness 1) the bottom edge 8 px over HeistHud.ToolSlot (104 px at the HUD's scale, Device.hudScale(),
		-- 16 px up): the fixed 104 covered the slot's top on views taller than about 914 px
		-- (B, 2026-12-19, phone icons) the slot at HeistHud's HotbarScale where it is set (a phone's smaller slot)
		local heistHud = playerGui:FindFirstChild("HeistHud")
		local hotbarK = if heistHud then heistHud:GetAttribute("HotbarScale") else nil
		root.Position = UDim2.new(0.5, 0, 1, -math.ceil(16 + 104 * (if typeof(hotbarK) == "number" and hotbarK > 0 then hotbarK else Device.hudScale()) + 8) - hang())
	end
	local dy = (bh - 42) / 2 -- the left rows follow the button's centre
	root.Size = UDim2.fromOffset(330, ch)
	root.BackgroundTransparency = 1
	root.Parent = cardGui
	local scale = Instance.new("UIScale")
	scale.Scale = cs
	scale.Parent = root
	local card = Instance.new("Frame")
	card.Name = "Body"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.ZIndex = 2
	card.Parent = root
	corner(card, 14)
	stroke(card, 4)
	gradient(card, BODY[1], BODY[2])
	local tint: Frame?, shine: Frame?, rim: Frame? = nil, nil, nil
	if best then
		local out = CB.RimWidth + CB.Edge
		local edge = plate(root, "Edge", 14 + out, Color3.new(0, 0, 0), false)
		edge.ZIndex = 1
		edge.Position = UDim2.fromOffset(-out, -out)
		edge.Size = UDim2.new(1, 2 * out, 1, 2 * out)
		rim = plate(edge, "Rim", 14 + CB.RimWidth, Color3.new(1, 1, 1), true)
		rim.Position = UDim2.fromOffset(CB.Edge, CB.Edge)
		rim.Size = UDim2.new(1, -2 * CB.Edge, 1, -2 * CB.Edge)
		tint = plate(card, "Tint", 14, Color3.new(1, 1, 1), true)
		tint.Size = UDim2.fromScale(1, 1)
		tint.ZIndex = 0 -- (under the card's content)
		shine = plate(tint, "Shine", 14, Color3.new(1, 1, 1), false)
		shine.Size = UDim2.fromScale(1, 1)
		local chip = bestChip(root)
		chip.Position = UDim2.new(0.5, 0, 0, -4)
		chip.ZIndex = 3
	end
	-- the gold header: the fire, the name, the level
	local head = Instance.new("Frame")
	head.Size = UDim2.new(1, -12, 0, 30)
	head.Position = UDim2.fromOffset(6, 6)
	head.BackgroundColor3 = Color3.new(1, 1, 1)
	head.Parent = card
	corner(head, 9)
	local hg = Instance.new("UIGradient")
	hg.Rotation = 90
	hg.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 229, 107)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 191, 31)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 157, 18)),
	})
	hg.Parent = head
	stroke(head, 2.5)
	image(head, icon("fire"), UDim2.fromOffset(26, 26), UDim2.fromOffset(6, 2))
	local nm = text(head, "HOT MACHINES", UDim2.new(1, -120, 1, 0), UDim2.fromOffset(38, 0), 20, nil, 2.5)
	nm.TextXAlignment = Enum.TextXAlignment.Left
	local lv = text(head, string.format("LV %d/%d", st.Level, st.Max), UDim2.fromOffset(74, 30), UDim2.new(1, -80, 0, 0), 18, Color3.fromRGB(70, 24, 8))
	lv.TextXAlignment = Enum.TextXAlignment.Right
	-- the burn speed now
	image(card, icon("fire"), UDim2.fromOffset(24, 24), UDim2.fromOffset(14, 52 + dy))
	local a = text(card, speedText(st.Now), UDim2.fromOffset(50, 26), UDim2.fromOffset(42, 50 + dy), 20, nil, 2)
	a.TextXAlignment = Enum.TextXAlignment.Left
	-- (B, 2026-12-01, mobile UI audit F1) the caption 17 (11.6 px as drawn) in a box that ends before the button
	local b = text(card, if st.Next then "BURN SPEED" else "TOP SPEED", UDim2.fromOffset(if small then 96 else 100, 26), UDim2.fromOffset(88, 51 + dy), if small then 17 else 15, if best then Color3.new(1, 1, 1) else Color3.fromRGB(205, 191, 232), 2)
	b.TextXAlignment = Enum.TextXAlignment.Left
	if small then
		b.TextWrapped = false
	end
	-- the button: opens the window
	local btn = Instance.new("TextButton")
	btn.Name = "Action"
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(bw, bh)
	btn.Position = UDim2.new(1, -(bw + 10), 0, 42)
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.Parent = card
	corner(btn, 10)
	stroke(btn, 3, true)
	gradient(btn, BLUE[1], BLUE[2])
	text(btn, "UPGRADE", UDim2.new(1, -10, 1, 0), UDim2.fromOffset(5, 0), 19, nil, 2.5)
	if not touch then
		local key = Instance.new("Frame")
		key.Size = UDim2.fromOffset(24, 24)
		key.Position = UDim2.fromOffset(-10, -10)
		key.BackgroundColor3 = Color3.new(1, 1, 1)
		key.Parent = btn
		corner(key, 6)
		stroke(key, 2.5)
		local keyName = if inputType == Enum.ProximityPromptInputType.Gamepad then (p.GamepadKeyCode.Name:gsub("^Button", "")) else p.KeyboardKeyCode.Name
		-- (B, 2026-12-19, readiness 2) a PlayStation pad names ButtonX "ButtonSquare": the pad's own picture there, not the
		-- letter X (an Xbox pad keeps the letter)
		local art = ""
		if inputType == Enum.ProximityPromptInputType.Gamepad then
			local code = p.GamepadKeyCode
			pcall(function()
				local uis = game:GetService("UserInputService")
				local named = uis:GetStringForKeyCode(code)
				if named ~= "" and named ~= code.Name then
					art = uis:GetImageForKeyCode(code)
				end
			end)
		end
		if art ~= "" then
			key.BackgroundTransparency = 1
			local ks = key:FindFirstChildOfClass("UIStroke")
			if ks then
				ks.Enabled = false
			end
			image(key, art, UDim2.fromScale(1.4, 1.4), UDim2.fromScale(-0.2, -0.2))
		else
			text(key, keyName, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 16, Color3.fromRGB(30, 10, 40))
		end
	end
	-- a tap (or a click with a free mouse) presses the prompt
	btn.Activated:Connect(function()
		if prompt == p and p.Enabled and promptUp[p] then -- (B, 2026-12-19, phone UI) and still shown: a tap during the linger does nothing
			p:InputHoldBegin()
			task.delay(0.05, function()
				p:InputHoldEnd()
			end)
		end
	end)
	cardRoot = root
	-- (B, 2026-12-19, phone UI) the prompt turned off (the tutorial) or destroyed / streamed out: the card goes at once, not
	-- after the linger, and is not wanted back (cardInput) until the prompt shows again
	local function gone()
		if not p.Enabled or not p:IsDescendantOf(workspace) then
			cardInput = nil
			hideCard()
		end
	end
	table.insert(cardWatch, p:GetPropertyChangedSignal("Enabled"):Connect(gone))
	table.insert(cardWatch, p.AncestryChanged:Connect(gone))
	table.insert(cardWatch, p.Destroying:Connect(function()
		cardInput = nil
		hideCard()
	end))
	if best and tint and shine and rim then
		tint.BackgroundTransparency = CB.Tint[1]
		shine.BackgroundTransparency = CB.Shine[1]
		rim.BackgroundTransparency = CB.Rim[1]
		breath = { Scale = scale, Base = cs, Tint = tint, Shine = shine, Rim = rim }
	end
end

-- (A, 2026-12-13) the breath: QuestClient's strip breath on this card (Reduce effects: still, at CB.Still)
RunService.RenderStepped:Connect(function()
	local b = breath
	if not b then
		return
	end
	local reduced = Feedback.reduced()
	local k = if reduced then CB.Still else 0.5 + 0.5 * math.sin(os.clock() * 2 * math.pi / BREATH_PERIOD)
	b.Scale.Scale = if reduced then b.Base else b.Base * (1 + CB.Grow * k)
	b.Tint.BackgroundTransparency = CB.Tint[1] + (CB.Tint[2] - CB.Tint[1]) * k
	b.Shine.BackgroundTransparency = CB.Shine[1] + (CB.Shine[2] - CB.Shine[1]) * k
	b.Rim.BackgroundTransparency = CB.Rim[1] + (CB.Rim[2] - CB.Rim[1]) * k
end)

local promptTurn = 0 -- (B, 2026-12-19, phone UI) the prompt's shows and hides, counted: a delayed one acts only if none came after it
ProximityPromptService.PromptShown:Connect(function(p: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	promptUp[p] = true -- (B, 2026-12-19, phone UI)
	if p == prompt then
		promptTurn += 1 -- (B, 2026-12-19, phone UI)
		local turn = promptTurn
		if cardInput then -- (B, 2026-12-19, phone UI) back before the card went: it stays (drawn again for a new input)
			if cardInput ~= inputType or not cardRoot then
				cardInput = inputType
				showCard()
			end
			return
		end
		task.delay(CARD_SHOW_AFTER, function() -- (B, 2026-12-19, phone UI) up for 0.25 s first
			if p == prompt and promptTurn == turn then
				cardInput = inputType
				showCard()
			end
		end)
	end
end)
ProximityPromptService.PromptHidden:Connect(function(p: ProximityPrompt)
	promptUp[p] = nil -- (B, 2026-12-19, phone UI)
	if p == prompt then
		promptTurn += 1 -- (B, 2026-12-19, phone UI)
		local turn = promptTurn
		task.delay(CARD_HIDE_AFTER, function() -- (B, 2026-12-19, phone UI) gone for 0.4 s first
			if promptTurn == turn then
				cardInput = nil
				hideCard()
			end
		end)
	end
end)
ProximityPromptService.PromptTriggered:Connect(function(p: ProximityPrompt, who: Player)
	if p == prompt and who == player then
		openWindow()
	end
end)

----------------------------------------------------------------------------------------------------
-- The BEST UPGRADE in the window (A, 2026-12-15, record A-2026-12-15-two-best-buys; mockups approved 2026-12-15)
----------------------------------------------------------------------------------------------------

-- HOT MACHINES is the BEST UPGRADE: as the window opens, UPGRADE gets the Upgrade window's marks (HUD), a lime ring with
-- a white shine running along it, a two-line BEST UPGRADE! ribbon on its left and a lime arrow bobbing on its right.
-- Another upgrade is: a line under the window names it, with the Upgrade window's key (Q) on a keyboard. Neither when
-- there is no pick. Reduce effects: no shine, no bob.
local paintBest: () -> () = function() end
do
	local TweenService = game:GetService("TweenService")
	local LIME_DEEP, LIME_MID, LIME_HOT = Color3.fromHex("58C21F"), Color3.fromHex("A6F25A"), Color3.fromHex("8CFF00")
	local parts: any = nil
	local shine: Tween? = nil
	local bob: Tween? = nil
	local bobAt = ""
	local function build(): any
		if parts and parts.ring.Parent then
			return parts
		end
		local stage = stageOf()
		local ring = Instance.new("Frame")
		ring.Name = "BestRing"
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.BackgroundTransparency = 1
		ring.ZIndex = 7
		ring.Visible = false
		corner(ring, 20)
		local rs = Instance.new("UIStroke")
		rs.Thickness = 6
		rs.Color = Color3.new(1, 1, 1)
		rs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		rs.Parent = ring
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, LIME_DEEP), ColorSequenceKeypoint.new(0.45, LIME_MID),
			ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)), ColorSequenceKeypoint.new(0.55, LIME_MID),
			ColorSequenceKeypoint.new(1, LIME_DEEP),
		})
		g.Rotation = 20
		g.Offset = Vector2.new(-1, 0)
		g.Parent = rs
		ring.Parent = stage
		local ribbon = Instance.new("Frame")
		ribbon.Name = "BestRibbon"
		ribbon.AnchorPoint = Vector2.new(1, 0.5)
		ribbon.Size = UDim2.fromOffset(150, 58)
		ribbon.Rotation = -5
		ribbon.BackgroundColor3 = Color3.new(1, 1, 1)
		ribbon.ZIndex = 8
		ribbon.Visible = false
		corner(ribbon, 12)
		stroke(ribbon, 3, true)
		gradient(ribbon, Color3.fromHex("D8FF7A"), LIME_DEEP)
		local check = image(ribbon, icon("check"), UDim2.fromOffset(38, 38), UDim2.fromOffset(-12, -16))
		check.ZIndex = 9
		local rt = text(ribbon, "BEST\nUPGRADE!", UDim2.new(1, -16, 1, -6), UDim2.fromOffset(12, 3), 22, nil, 2.5)
		rt.ZIndex = 9
		rt.LineHeight = 0.9
		ribbon.Parent = stage
		local arrow = image(stage, icon("arrow"), UDim2.fromOffset(46, 46), UDim2.fromOffset(0, 0))
		arrow.Name = "BestArrow"
		arrow.AnchorPoint = Vector2.new(0, 0.5)
		arrow.Rotation = 180 -- (the icon points right)
		arrow.ZIndex = 8
		arrow.Visible = false
		arrow.ImageColor3 = LIME_HOT -- (the approved mockup's lime arrow; the icon itself is gold)
		local line = Instance.new("Frame")
		line.Name = "BestLine"
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = UDim2.fromOffset(380, 492)
		line.Size = UDim2.fromOffset(0, 44)
		line.AutomaticSize = Enum.AutomaticSize.X
		line.BackgroundColor3 = Color3.new(1, 1, 1)
		line.ZIndex = 6
		line.Visible = false
		corner(line, 14)
		stroke(line, 3, true)
		gradient(line, BODY[1], BODY[2])
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 12)
		pad.Parent = line
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.VerticalAlignment = Enum.VerticalAlignment.Center
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Padding = UDim.new(0, 8)
		list.Parent = line
		local li = image(line, icon("check"), UDim2.fromOffset(30, 30), UDim2.fromOffset(0, 0))
		li.LayoutOrder = 1
		li.ZIndex = 7
		local function lineText(value: string, color: Color3, order: number): TextLabel
			local t = text(line, value, UDim2.fromOffset(0, 30), UDim2.fromOffset(0, 0), 21, color, 2.5)
			t.AutomaticSize = Enum.AutomaticSize.X
			t.TextWrapped = false
			t.LayoutOrder = order
			t.ZIndex = 7
			return t
		end
		local head = lineText("BEST UPGRADE:", LIME_HOT, 2)
		local name = lineText("", Color3.new(1, 1, 1), 3)
		for _, t in { head, name } do -- (only while TextScaled: the two-row line of a small screen)
			local c = Instance.new("UITextSizeConstraint")
			c.MaxTextSize = 21
			c.Parent = t
		end
		local key = Instance.new("Frame")
		key.Name = "Key"
		key.Size = UDim2.fromOffset(30, 30)
		key.BackgroundColor3 = Color3.new(1, 1, 1)
		key.LayoutOrder = 4
		key.ZIndex = 7
		corner(key, 8)
		stroke(key, 3, true)
		local kt = text(key, "Q", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), 18, Color3.new(0, 0, 0))
		kt.ZIndex = 8
		key.Parent = line
		line.Parent = stage
		parts = { ring = ring, ribbon = ribbon, arrow = arrow, line = line, name = name, key = key, gradient = g, head = head, check = li, list = list, pad = pad }
		return parts
	end
	local function stop()
		if shine then
			shine:Cancel()
			shine = nil
		end
		if bob then
			bob:Cancel()
			bob = nil
		end
		bobAt = ""
	end
	local function nameOf(o: any): string
		local n = string.upper(tostring(o.Name or o.Id or ""))
		n = (string.gsub(n, " AT THE BURN MACHINE$", ""))
		if o.Kind == "BagLevel" and typeof(o.Level) == "number" then
			n ..= " LV " .. tostring(o.Level)
		end
		return n
	end
	-- (A, 2026-12-15) a small screen: FolkStudUI puts the window against the screen's bottom (clear of Roblox's buttons)
	-- and the line under it was cut off (phone test): there it goes inside the window, right of UPGRADE, on two rows, no key
	local lineSide: boolean? = nil
	local function placeLine(b: any)
		local side = Device.compact() == true
		if side == lineSide then
			return
		end
		local stage = stageOf()
		local buy, win = stage:FindFirstChild("Buy"), stage:FindFirstChild("Window")
		if side and not (buy and buy:IsA("GuiObject") and win and win:IsA("GuiObject")) then
			return
		end
		lineSide = side
		local l = b.line
		b.list.FillDirection = if side then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal
		b.list.HorizontalAlignment = if side then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left
		b.list.Padding = UDim.new(0, if side then 0 else 8)
		b.pad.PaddingTop = UDim.new(0, if side then 6 else 0)
		b.pad.PaddingBottom = UDim.new(0, if side then 6 else 0)
		b.check.Visible = not side
		l.AutomaticSize = if side then Enum.AutomaticSize.Y else Enum.AutomaticSize.X
		if side then
			local bp, bs = (buy :: GuiObject).Position, (buy :: GuiObject).Size
			local left = bp.X.Offset + bs.X.Offset / 2 + 14
			local right = (win :: GuiObject).Position.X.Offset + (win :: GuiObject).Size.X.Offset - 12
			l.AnchorPoint = Vector2.new(0, 0.5)
			l.Position = UDim2.fromOffset(left, bp.Y.Offset)
			l.Size = UDim2.fromOffset(right - left, 0)
		else
			l.AnchorPoint = Vector2.new(0.5, 0.5)
			l.Position = UDim2.fromOffset(380, 492)
			l.Size = UDim2.fromOffset(0, 44)
		end
		for _, t in { b.head, b.name } do
			t.AutomaticSize = if side then Enum.AutomaticSize.None else Enum.AutomaticSize.X
			t.Size = if side then UDim2.new(1, 0, 0, 28) else UDim2.fromOffset(0, 30)
			t.TextScaled = side
		end
	end
	paintBest = function()
		local b = build()
		local o = upgradePick()
		local hot = o ~= nil and Advisor.Where(o) == "Furnace"
		local buy = stageOf():FindFirstChild("Buy")
		local on = hot and window.Enabled and state().Cost ~= nil and buy ~= nil and buy:IsA("GuiObject")
		b.ring.Visible, b.ribbon.Visible, b.arrow.Visible = on, on, on
		b.line.Visible = o ~= nil and not hot
		if o ~= nil and not hot then
			placeLine(b)
			b.name.Text = nameOf(o)
			local input = Device.input()
			b.key.Visible = input ~= "touch" and input ~= "gamepad" and not lineSide
		end
		if not on or not buy then
			stop()
			return
		end
		local bp, bs = (buy :: GuiObject).Position, (buy :: GuiObject).Size
		local x, y, w, h = bp.X.Offset, bp.Y.Offset, bs.X.Offset, bs.Y.Offset
		b.ring.Position = UDim2.fromOffset(x, y + 3)
		b.ring.Size = UDim2.fromOffset(w + 18, h + 18)
		b.ribbon.Position = UDim2.fromOffset(x - w / 2 + 6, y + 2)
		local from, to = UDim2.fromOffset(x + w / 2 + 24, y + 3), UDim2.fromOffset(x + w / 2 + 13, y + 3)
		if Feedback.reduced and Feedback.reduced() == true then
			stop()
			b.gradient.Offset = Vector2.new(0, 0)
			b.arrow.Position = to
			return
		end
		if not shine then
			b.gradient.Offset = Vector2.new(-1, 0)
			shine = TweenService:Create(b.gradient, TweenInfo.new(1.6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Offset = Vector2.new(1, 0) })
			;(shine :: Tween):Play()
		end
		local at = string.format("%d|%d|%d", x, y, w)
		if not bob or bobAt ~= at then
			if bob then
				bob:Cancel()
			end
			bobAt = at
			b.arrow.Position = from
			bob = TweenService:Create(b.arrow, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = to })
			;(bob :: Tween):Play()
		end
	end
	window:GetPropertyChangedSignal("Enabled"):Connect(function()
		paintBest()
	end)
	Device.Changed:Connect(function()
		task.defer(paintBest) -- (after tuneBuy: UPGRADE's size)
	end)
end

----------------------------------------------------------------------------------------------------
-- The BEST BUY card over the burn machine (A, 2026-12-13, record A-2026-12-13-furnace-best-buy)
----------------------------------------------------------------------------------------------------

-- RackDisplay's NEXT card (170 x 100, BEST BUY! chip, the level's name, its burn speed, the price pill: lime when the
-- tokens pay it), on the prompt part, seen from anywhere (AlwaysOnTop, no distance limit) while HOT MACHINES is the BEST
-- BUY. Its bottom edge is SIGN_ABOVE studs over the prompt, or over the BURN HERE sign (BurnMachineAnimator; same
-- spot, sized in studs and growing with distance) when that shows.
local bestGui: BillboardGui? = nil
local bestLook = ""
local burnSigns: { BillboardGui } = {}
local function findBurnSigns()
	table.clear(burnSigns)
	local machines = casino:FindFirstChild("BurnMachines")
	if machines then
		for _, d in machines:GetDescendants() do
			if d.Name == "Sign" and d:IsA("BillboardGui") then
				table.insert(burnSigns, d)
			end
		end
	end
end
local function refreshBest()
	local part = promptPart
	local st = state()
	local show = part ~= nil and st.Cost ~= nil and isBest()
	local touchCard = Device.input() == "touch" -- (B, 2026-12-19, phone UI)
	local look = if show then string.format("%d|%d|%s|%s", st.Level, st.Cost or 0, tostring(st.Afford), tostring(touchCard)) else "" -- (B, 2026-12-19, phone UI) and touch
	if look == bestLook and (bestGui ~= nil) == show and (not bestGui or (bestGui :: BillboardGui).Adornee == part) then
		return
	end
	bestLook = look
	if bestGui then
		bestGui:Destroy()
		bestGui = nil
	end
	if not show or not part then
		return
	end
	findBurnSigns()
	local g = Instance.new("BillboardGui")
	g.Name = "FurnaceBestBuy"
	g.Adornee = part
	g.LightInfluence = 0
	g.AlwaysOnTop = true
	g.ResetOnSpawn = false
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.Size = UDim2.fromOffset(170, 100)
	g.SizeOffset = Vector2.new(0, 0.5) -- its bottom edge at the offset point
	g.StudsOffsetWorldSpace = Vector3.new(0, SIGN_ABOVE, 0)
	g.MaxDistance = math.huge
	if touchCard then -- (B, 2026-12-19, phone UI) 119 x 70 (its pixel layout drawn at 0.7), seen from anywhere like a PC's
		g.Size = UDim2.fromOffset(math.floor(170 * TOUCH_CARD_SCALE + 0.5), math.floor(100 * TOUCH_CARD_SCALE + 0.5))
		local fit = Instance.new("UIScale")
		fit.Scale = TOUCH_CARD_SCALE
		fit.Parent = g
	end
	local body = Instance.new("Frame")
	body.Size = UDim2.new(1, -8, 1, -14)
	body.Position = UDim2.fromOffset(4, 10)
	body.BackgroundColor3 = Color3.new(1, 1, 1)
	body.Parent = g
	corner(body, 12)
	stroke(body, 3)
	gradient(body, BODY[1], BODY[2])
	local chip = bestChip(g)
	chip.Position = UDim2.fromOffset(85, 11)
	chip.ZIndex = 2
	text(body, string.format("HOT MACHINES LV %d", st.Level + 1), UDim2.new(1, -10, 0, 22), UDim2.fromOffset(5, 12), 17, nil, 2)
	image(body, icon("fire"), UDim2.fromOffset(20, 20), UDim2.fromOffset(34, 36))
	local sp = text(body, "BURN " .. speedText(st.Next or st.Now), UDim2.fromOffset(100, 20), UDim2.fromOffset(56, 36), 16, nil, 2)
	sp.TextXAlignment = Enum.TextXAlignment.Left
	local pp = pill(body, UDim2.fromOffset(118, 24), UDim2.new(0.5, -59, 1, -30), if st.Afford then LIME else GREY)
	pp.Name = "Price"
	image(pp, icon("token"), UDim2.fromOffset(20, 20), UDim2.fromOffset(14, 2))
	local pv = text(pp, comma(st.Cost or 0), UDim2.fromOffset(74, 24), UDim2.fromOffset(38, 0), 17, nil, 2)
	pv.TextXAlignment = Enum.TextXAlignment.Left
	g.Parent = playerGui
	bestGui = g
end
-- over the BURN HERE sign while it shows (its top moves as it grows with distance)
RunService.RenderStepped:Connect(function()
	local g = bestGui
	local part = promptPart
	if not (g and part) then
		return
	end
	local y = part.Position.Y + SIGN_ABOVE
	for _, s in burnSigns do
		local at = s.Adornee
		if s.Enabled and s.Parent and at and at:IsA("Attachment") then
			y = math.max(y, at.WorldPosition.Y + s.Size.Y.Scale + SIGN_CLEAR) -- (studs; its bottom edge at the attachment)
		end
	end
	local want = y - part.Position.Y
	if math.abs(g.StudsOffsetWorldSpace.Y - want) > 0.02 then
		g.StudsOffsetWorldSpace = Vector3.new(0, want, 0)
	end
end)

----------------------------------------------------------------------------------------------------
-- Finding the prompt (the map streams in and out)
----------------------------------------------------------------------------------------------------

local function syncPromptEnabled()
	local p = prompt
	if p then
		local want = not inTutorial()
		if p.Enabled ~= want then
			p.Enabled = want -- (this client only: the tutorial teaches the first steps first)
		end
	end
end
local function attach(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	local p = part:WaitForChild("ProximityPrompt", 10)
	if p and p:IsA("ProximityPrompt") and part.Parent then
		promptPart = part
		prompt = p
		syncPromptEnabled()
		refreshBest() -- (A, 2026-12-13)
	end
end
task.spawn(function()
	local burn = casino:WaitForChild("Map"):WaitForChild("MoneyBurn")
	burn.ChildAdded:Connect(function(child)
		if child.Name == PROMPT_PART then
			task.spawn(attach, child)
		end
	end)
	burn.ChildRemoved:Connect(function(child)
		if child == promptPart then
			prompt, promptPart, cardInput = nil, nil, nil
			hideCard()
			refreshBest() -- (A, 2026-12-13)
		end
	end)
	local found = burn:FindFirstChild(PROMPT_PART)
	if found then
		attach(found)
	end
end)

----------------------------------------------------------------------------------------------------
-- Signals
----------------------------------------------------------------------------------------------------

local function refresh()
	if window.Enabled then
		paintWindow()
		paintBest() -- (A, 2026-12-15)
	end
	if cardRoot then
		showCard()
	end
	refreshBest() -- (A, 2026-12-13)
end
for _, name in { "Up_" .. UPGRADE_ID, "Tokens", "BagCapacity", "Discount" } do
	player:GetAttributeChangedSignal(name):Connect(refresh)
end
-- (A, 2026-12-13) the BEST BUY moves, a heist starts or ends, the tutorial ends
for _, name in { "BestUpgrade", "InGame", "InLobby", "TutStep" } do -- (A, 2026-12-15: BestUpgrade, was BestBuy / BestBuyAt)
	player:GetAttributeChangedSignal(name):Connect(refresh)
end
Economy.OnPrices(function()
	task.defer(refresh) -- the crew's prices (set at the first PLAY)
end)
-- (B, 2026-12-19, readiness 1) a new view size: the card is placed (and scaled) again
Device.Changed:Connect(function()
	if cardRoot then
		showCard()
	end
end)
Device.Changed:Connect(refreshBest) -- (B, 2026-12-19, phone UI) touch on or off: the BEST BUY card's size (an unchanged look is skipped)
local function syncMenu()
	if inMenu() then
		closeWindow()
		hideCard()
	elseif cardInput and not window.Enabled and not cardRoot then
		showCard() -- back after a cutscene (the evolution shot) while the prompt still shows
	end
end
player:GetAttributeChangedSignal("InMenu"):Connect(syncMenu)
player:GetAttributeChangedSignal("InCutscene"):Connect(syncMenu)
-- (B, 2026-12-19, phone UI; round-3 tester: the card stuck out right of the REVIVE window while knocked out) knocked down, on
-- every device: the card goes at once and showCard draws none; back up, it is drawn again while the prompt still shows, one
-- deferred step later (ReviveClient's phone cover has put the HUD back by then, so cardSpot reads the tool slot)
local function syncDowned()
	if knockedOut() then
		hideCard()
		return
	end
	task.defer(function()
		if not knockedOut() and cardInput and not window.Enabled and not inMenu() and not cardRoot then
			showCard()
		end
	end)
end
player:GetAttributeChangedSignal("Downed"):Connect(syncDowned)
player:GetAttributeChangedSignal("ReviveCard"):Connect(syncDowned)
player:GetAttributeChangedSignal("TutStep"):Connect(syncPromptEnabled)
-- the card hides while the window is open and comes back after it while the prompt still shows
window:GetPropertyChangedSignal("Enabled"):Connect(function()
	if window.Enabled then
		hideCard()
	else
		pendingLevel = 0
		task.delay(0.2, function()
			if not window.Enabled and cardInput then
				showCard()
			end
		end)
	end
end)
-- another window opening closes this one
for _, name in OTHER_WINDOWS do
	task.spawn(function()
		local g = playerGui:WaitForChild(name, 30)
		if g and g:IsA("ScreenGui") then
			g:GetPropertyChangedSignal("Enabled"):Connect(function()
				if g.Enabled then
					closeWindow()
				end
			end)
		end
	end)
end
-- walking away closes it
task.spawn(function()
	while true do
		task.wait(0.25)
		if window.Enabled then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local part = promptPart
			if not (root and root:IsA("BasePart") and part and part.Parent)
				or (root.Position - part.Position).Magnitude > CLOSE_RANGE then
				closeWindow()
			end
		end
	end
end)
