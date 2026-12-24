--!strict
-- ReviveClient (Agent A, 2026-11-29, record A-2026-11-29-robux-revive; the user approved the mockup): the REVIVE card while
-- this player is knocked out (Systems/ReviveShop, Shared/CrewConfig.RobuxRevive).
--   * Shows while the player attributes Downed and ReviveCanBuy are set (by the server), until the player says no: with a
--     teammate up, NO THANKS hides it for this knock-out; alone (DownedSolo), GIVE UP ends the knock-out (Remotes.Revive).
--   * Above the card: KNOCKED OUT (alone) or DOWNED + "A TEAMMATE CAN REVIVE YOU"; the local attribute ReviveCard tells
--     CrewClient to hide its own words while the card is up (its red edge stays).
--   * Timer: a ring of 20 pips and the seconds left of DownedUntil (server time). RevivePaying = Roblox's purchase window
--     is open and the server holds the knock-out: the ring waits, the button says WAITING...
--   * REVIVE: Remotes.RobuxShop ("Buy", "Revive"); the price only from Roblox (WH_LobbyRobux attribute Price_Revive, set
--     by RobuxShopClient), never typed. Footer: revives left this heist (ReviveLeft / ReviveMax).
--   * EventFx ("SelfRevived", player, shield): a notice ("BACK UP!" for this player, "<NAME> IS BACK UP!" for the others).
--   * Kit look (FolkStudUI colours): dark plum window, 5 px black outline, lip, gold header, lime buy, red refuse, Fredoka
--     One; a Modal button frees the mouse in first person; sounds through Feedback (random pitch).
--   * Gamepad (B, 2026-12-19, finish): the paid card starts with nothing selected (Roblox's own selection: the pad's
--     Select / View button picks a button), never on REVIVE (Robux) nor on GIVE UP; the free card starts on its GET UP.
--     GIVE UP / NO THANKS answer only ARM_S (0.8 s) after the card shows, on every input: a player mashing A / tapping at
--     the knock-down does not end the run by accident.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any
local Crew = require(Shared:WaitForChild("CrewConfig")) :: any
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local RR = Crew.RobuxRevive

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local RED, CYAN, MUTED = hex("FF3040"), hex("7FE6FF"), hex("C9B6D6")
local PIP_ON, PIP_LOW, PIP_OFF = hex("8CFF00"), hex("FF3040"), hex("1B0732")
local HEAD_GOLD = ColorSequence.new({ ColorSequenceKeypoint.new(0, hex("FFE56B")), ColorSequenceKeypoint.new(0.55, hex("FFBF1F")), ColorSequenceKeypoint.new(1, hex("FF9D12")) })
local WIN = Folk.WIN
local LIME, REDBTN = Folk.COLOR.btnLime, Folk.COLOR.btnRed
local ROBUX = "rbxasset://textures/ui/common/robux.png"
local W, TOP, CARD_H = 380, 104, 404
local TOTAL_H = TOP + CARD_H + 9
local PIPS = 20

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
local function round(o: Instance, r: number)
	new("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end
local function ink(o: Instance, t: number)
	new("UIStroke", { Name = "Outline", Thickness = t, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
local function label(parent: Instance, name: string, str: string, size: number, color: Color3, props: { [string]: any }?): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = color, Size = UDim2.new(1, 0, 0, math.ceil(size * 1.3)) }, parent)
	new("UIStroke", { Thickness = if size >= 28 then 3.7 else 2.4, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	for k, v in props or {} do
		(l :: any)[k] = v
	end
	return l
end
local function button(parent: Instance, name: string, x: number, y: number, w: number, h: number, pal: { Color3 }): (TextButton, Frame)
	local b = new("TextButton", { Name = name, Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x + w / 2, y + h / 2), Size = UDim2.fromOffset(w, h), BackgroundColor3 = pal[3], Selectable = true }, parent)
	round(b, 12)
	ink(b, 4)
	local face = new("Frame", { Name = "Face", BackgroundColor3 = WHITE, Size = UDim2.new(1, 0, 1, -5) }, b)
	round(face, 11)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(pal[1], pal[2]) }, face)
	local sc = new("UIScale", { Name = "Pop" }, b)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(sc, TweenInfo.new(0.06), { Scale = 0.94 }):Play()
	end)
	local function back()
		TweenService:Create(sc, TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	b.MouseButton1Up:Connect(back)
	b.MouseLeave:Connect(back)
	return b, face
end

-- ===== the screen =====
local gui = new("ScreenGui", { Name = "WH_Revive", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 70, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, playerGui)
new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true }, gui) -- the mouse is free while the card is up
local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, TOTAL_H) }, gui)
local fit = new("UIScale", { Name = "Fit" }, root)
local stage = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, root)
local pop = new("UIScale", { Name = "Pop" }, stage)

-- the words above the card
local title = label(stage, "Title", "KNOCKED OUT", 56, RED, { Position = UDim2.fromOffset(0, 0) })
local sub = label(stage, "Sub", "A TEAMMATE CAN REVIVE YOU", 22, WHITE, { Position = UDim2.fromOffset(0, 70) })

-- the card (the kit's window: lip, plum body, gold header strip inside)
local card = new("Frame", { Name = "Card", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, TOP), Size = UDim2.fromOffset(W, CARD_H + 9) }, stage)
local lip = new("Frame", { Name = "Lip", BackgroundColor3 = WIN.lip, Position = UDim2.fromOffset(0, 9), Size = UDim2.fromOffset(W, CARD_H) }, card)
round(lip, 18)
ink(lip, 5)
local win = new("Frame", { Name = "Window", BackgroundColor3 = WHITE, Size = UDim2.fromOffset(W, CARD_H) }, card)
round(win, 18)
ink(win, 5)
new("UIGradient", { Rotation = 90, Color = ColorSequence.new(WIN.top, WIN.bottom) }, win)
local head = new("Frame", { Name = "Header", BackgroundColor3 = WHITE, Size = UDim2.fromOffset(W, 66) }, card)
round(head, 18)
new("UIGradient", { Rotation = 90, Color = HEAD_GOLD }, head)
local sq = new("Frame", { Name = "Square", BackgroundColor3 = WHITE, Position = UDim2.fromOffset(0, 40), Size = UDim2.fromOffset(W, 26) }, head)
new("UIGradient", { Rotation = 90, Color = ColorSequence.new(hex("FFBF1F"), hex("FF9D12")) }, sq)
new("Frame", { Name = "Line", BackgroundColor3 = BLACK, Position = UDim2.fromOffset(0, 61), Size = UDim2.fromOffset(W, 5) }, head)
local gloss = new("Frame", { Name = "Gloss", BackgroundColor3 = WHITE, BackgroundTransparency = 0.62, Position = UDim2.fromOffset(14, 6), Size = UDim2.fromOffset(W - 120, 11) }, head)
round(gloss, 6)
local icons = ReplicatedStorage:FindFirstChild("UiIcons")
local heart = if icons then icons:GetAttribute("heart") else nil
if typeof(heart) == "string" then
	new("ImageLabel", { Name = "IconInk", BackgroundTransparency = 1, Image = heart, ImageColor3 = BLACK, ImageTransparency = 0.5, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(44, 38), Size = UDim2.fromOffset(52, 52) }, card)
	new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = heart, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(44, 32), Size = UDim2.fromOffset(52, 52) }, card)
end
local headDrop = label(card, "HeadTitleDrop", "REVIVE?", 36, BLACK, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(80, 37), Size = UDim2.fromOffset(W - 100, 46), TextXAlignment = Enum.TextXAlignment.Left })
local headTitle = label(card, "HeadTitle", "REVIVE?", 36, WHITE, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(80, 33), Size = UDim2.fromOffset(W - 100, 46), TextXAlignment = Enum.TextXAlignment.Left })

-- the timer: a ring of pips around the seconds
local RING_X, RING_Y, RING_R = W / 2, 132, 50
local pips: { Frame } = {}
for i = 1, PIPS do
	local a = (i - 1) / PIPS * math.pi * 2 - math.pi / 2
	local p = new("Frame", { Name = "Pip" .. i, BackgroundColor3 = PIP_ON, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(RING_X + math.cos(a) * RING_R, RING_Y + math.sin(a) * RING_R), Size = UDim2.fromOffset(14, 14) }, card)
	round(p, 7)
	ink(p, 2.5)
	pips[i] = p
end
local disc = new("Frame", { Name = "Disc", BackgroundColor3 = WIN.plate, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(RING_X, RING_Y), Size = UDim2.fromOffset(72, 72) }, card)
round(disc, 36)
ink(disc, 4)
-- (A, 2026-12-17, record A-2026-12-16-fix-free-revive) the free first revive shows a heart here instead of the seconds
local freeHeart = new("ImageLabel", { Name = "FreeHeart", BackgroundTransparency = 1, Image = if typeof(heart) == "string" then heart else "", ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(RING_X, RING_Y), Size = UDim2.fromOffset(46, 46), Visible = false, ZIndex = 3 }, card)
local secs = label(card, "Secs", "10", 44, WHITE, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(RING_X, RING_Y), Size = UDim2.fromOffset(72, 58) })

-- what it gives
local line1 = label(card, "Line1", if (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 then "BACK HERE, KEEP YOUR LOOT" else "BACK HERE, KEEP YOUR BAG", 20, WHITE, { Position = UDim2.fromOffset(0, 190) }) -- (B, 2026-12-18, RackV2)
local line2 = label(card, "Line2", string.format("FULL HEALTH + %d S SHIELD", RR.Shield), 18, CYAN, { Position = UDim2.fromOffset(0, 216) })

-- REVIVE (lime) with the live price, then GIVE UP / NO THANKS (red), then the revives left
local buy, buyFace = button(card, "Revive", 34, 250, 312, 66, LIME)
local row = new("Frame", { Name = "Row", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, buyFace)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, row)
local buyText = label(row, "Label", "REVIVE", 32, WHITE, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 42), LayoutOrder = 1 })
local robuxIcon = new("ImageLabel", { Name = "Robux", BackgroundTransparency = 1, Image = ROBUX, ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromOffset(30, 30), LayoutOrder = 2 }, row)
local priceText = label(row, "Price", "", 32, WHITE, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 42), LayoutOrder = 3 })
local no = button(card, "No", 105, 330, 170, 42, REDBTN)
local noText = label(no, "Label", "GIVE UP", 20, WHITE, { Position = UDim2.fromOffset(0, 5), Size = UDim2.new(1, 0, 0, 28) })
local foot = label(card, "Left", "", 15, MUTED, { Position = UDim2.fromOffset(0, 380) })

-- ===== state =====
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge) -- (created by the server a moment after the join)
local shopRemote: RemoteEvent? = nil
local reviveRemote: RemoteEvent? = nil
local robuxGui: Instance? = nil
local shown, dismissed, wasDowned = false, false, false
local lastWhole = -1
-- (B, 2026-12-19, finish) GIVE UP / NO THANKS are armed ARM_S after the card shows (or after it turns from the free card)
local ARM_S = 0.8
local noArmAt = 0
-- (B, 2026-12-19, finish) every show / hide of the card counts a turn in the gui's ShowTurn (as FolkStudUI.show does): a
-- cutscene that turned the card off with the rest of the HUD (EventCutscenes) brings it back only if no turn ran meanwhile
local function countTurn()
	gui:SetAttribute("ShowTurn", (tonumber(gui:GetAttribute("ShowTurn")) or 0) + 1)
end

local function solo(): boolean
	return player:GetAttribute("DownedSolo") == true
end
local function paying(): boolean
	return player:GetAttribute("RevivePaying") == true
end
-- (A, 2026-12-17) the free first revive of a first heist (server attribute ReviveFree): same card, no Robux, no countdown
local function free(): boolean
	return player:GetAttribute("ReviveFree") == true
end
local function priceNow(): number?
	local g = robuxGui
	local v = if g then g:GetAttribute("Price_" .. RR.Key) else nil
	return if typeof(v) == "number" then v else nil
end
local function num(v: any, fallback: number): number
	return if typeof(v) == "number" then v else fallback
end

local function refreshTexts()
	local s = solo()
	title.Text = if s then "KNOCKED OUT" else "DOWNED"
	sub.Visible = not s
	noText.Text = if s then "GIVE UP" else "NO THANKS"
	local f = free()
	headTitle.Text = if f then "FREE REVIVE!" else "REVIVE?"
	headDrop.Text = headTitle.Text
	local noWas = no.Visible
	no.Visible = not f
	if shown and not noWas and no.Visible then
		-- (B, 2026-12-19, finish) the free card turned into the paid one while up: GIVE UP is armed again, and the pad's
		-- selection leaves the main button (it was GET UP, it is now the Robux REVIVE)
		noArmAt = os.clock() + ARM_S
		if GuiService.SelectedObject == buy then
			GuiService.SelectedObject = nil
		end
	end
	secs.Visible = not f
	freeHeart.Visible = f
	if f then
		line1.Text = "YOUR FIRST KNOCK-OUT IS ON US"
		foot.Text = "FIRST HEIST ONLY, NO ROBUX"
		buyText.Text = "GET UP"
		robuxIcon.Visible = false
		priceText.Visible = false
		for _, p in pips do
			p.BackgroundColor3 = PIP_ON
		end
		return
	end
	line1.Text = if (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 then "BACK HERE, KEEP YOUR LOOT" else "BACK HERE, KEEP YOUR BAG" -- (B, 2026-12-18, RackV2)
	foot.Text = string.format("REVIVES LEFT THIS HEIST %d / %d", num(player:GetAttribute("ReviveLeft"), RR.MaxPerHeist), num(player:GetAttribute("ReviveMax"), RR.MaxPerHeist))
	local p = priceNow()
	if paying() then
		buyText.Text = "WAITING..."
		robuxIcon.Visible = false
		priceText.Visible = false
	else
		buyText.Text = "REVIVE"
		robuxIcon.Visible = p ~= nil
		priceText.Visible = p ~= nil
		priceText.Text = if p then tostring(p) else ""
	end
end

-- (B, 2026-12-01, mobile UI audit R1) on a phone the card is rebuilt tighter so it fits whole at a scale where GIVE UP / REVIVE stay
-- 44+ px tall and the footer reads 12+ px: Line1 / Line2 go, the title block shrinks, REVIVE 312x62 and GIVE UP 210x62 (design px)
local laidCompact = false
local totalH = TOTAL_H
local function placeButton(b: TextButton, x: number, y: number, w: number, h: number)
	b.Position = UDim2.fromOffset(x + w / 2, y + h / 2)
	b.Size = UDim2.fromOffset(w, h)
end
local function applyLayout(c: boolean)
	if c == laidCompact then
		return
	end
	laidCompact = c
	local cardTop = if c then 80 else TOP
	local cardH = if c then 362 else CARD_H
	totalH = cardTop + cardH + 9
	root.Size = UDim2.fromOffset(W, totalH)
	title.TextSize = if c then 40 else 56
	title.Size = UDim2.new(1, 0, 0, math.ceil(title.TextSize * 1.3))
	sub.TextSize = if c then 20 else 22
	sub.Size = UDim2.new(1, 0, 0, math.ceil(sub.TextSize * 1.3))
	sub.Position = UDim2.fromOffset(0, if c then 50 else 70)
	card.Position = UDim2.fromOffset(0, cardTop)
	card.Size = UDim2.fromOffset(W, cardH + 9)
	lip.Size = UDim2.fromOffset(W, cardH)
	win.Size = UDim2.fromOffset(W, cardH)
	line1.Visible = not c
	line2.Visible = not c
	if c then
		placeButton(buy, 34, 198, 312, 62)
		placeButton(no, 85, 270, 210, 62)
		noText.Position = UDim2.fromOffset(0, 14)
		foot.Position = UDim2.fromOffset(0, 338)
	else
		placeButton(buy, 34, 250, 312, 66)
		placeButton(no, 105, 330, 170, 42)
		noText.Position = UDim2.fromOffset(0, 5)
		foot.Position = UDim2.fromOffset(0, 380)
	end
	foot.TextSize = if c then 17 else 15
	foot.Size = UDim2.new(1, 0, 0, math.ceil(foot.TextSize * 1.3))
end

local function fitNow()
	local c = Device.compact()
	applyLayout(c)
	if c then
		fit.Scale = Device.windowScale(W, totalH + 8)
	else
		fit.Scale = Device.windowScale(W + 40, TOTAL_H + 40)
	end
end

-- (B, 2026-12-01, mobile UI round 2 R2-H3) the HUD behind the card, hidden by this script itself on a phone or tablet (FolkStudUI's cover did
-- not hold in the audit: the quest strip, the rail, the pass card and the cash plates stayed). The same set the kit's cover takes: the
-- regions of HeistHud and the Root of every ScreenGui with FolkStud "hud" / "heist" (and the quest strip, the tutorial panel, the crew pill
-- and the pad chip). What this hid is put back when the card goes, and whatever an owner shows again meanwhile is hidden again within a frame.
local coverHidden: { [GuiObject]: boolean } = {}
local coverTargets: { GuiObject } = {}
local coverOn = false
local coverClock = 0
local COVER_NAMES = { WH_PadChip = true, WH_Crew = true, WH_Quests = true, WH_Tutorial = true }
local COVER_SKIP = { WH_Notice = true, WH_HitMarker = true, WH_Revive = true }
local function phoneLike(): boolean
	return Device.compact() or Device.input() == "touch"
end
local function coverCollect()
	table.clear(coverTargets)
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g ~= gui and not COVER_SKIP[g.Name] then
			local kind = g:GetAttribute("FolkStud")
			if kind == "hud" or kind == "heist" or COVER_NAMES[g.Name] then
				local r = g:FindFirstChild("Root")
				for _, o in (if r and r:IsA("GuiObject") then { r } else g:GetChildren()) do
					if o:IsA("GuiObject") then
						table.insert(coverTargets, o)
					end
				end
			end
		end
	end
end
local function coverSweep()
	for _, o in coverTargets do
		if o.Visible and o.Parent then
			coverHidden[o] = true
			o.Visible = false
		end
	end
end
local function coverRelease()
	coverOn = false
	for o in coverHidden do
		if o.Parent and not o.Visible then
			o.Visible = true
		end
	end
	table.clear(coverHidden)
	table.clear(coverTargets)
end
local function coverStart()
	if coverOn then
		return
	end
	coverOn = true
	coverClock = 0
	-- one frame later: the kit's own cover (deferred) has taken what it takes, and this takes the rest
	task.defer(function()
		if coverOn then
			coverCollect()
			coverSweep()
		end
	end)
end
RunService.Heartbeat:Connect(function(dt: number)
	if not coverOn then
		return
	end
	coverClock += dt
	if coverClock >= 0.25 then
		coverClock = 0
		if not phoneLike() then
			coverRelease() -- no longer a phone: the HUD comes back (the card stays)
			return
		end
		coverCollect() -- a screen that was built after the card came up
	end
	coverSweep()
end)
Device.Changed:Connect(function()
	if shown and not coverOn and phoneLike() then
		coverStart()
	end
end)

local function setShown(on: boolean)
	if on == shown then
		return
	end
	shown = on
	countTurn() -- (B, 2026-12-19, finish)
	player:SetAttribute("ReviveCard", if on then true else nil) -- local only: CrewClient hides its own words
	if on then
		fitNow()
		refreshTexts()
		lastWhole = -1
		noArmAt = os.clock() + ARM_S -- (B, 2026-12-19, finish)
		-- (B, 2026-12-01, mobile UI audit R2) on a phone the quest strip, the crew pill, the HUD rails and the weapon hud (WeaponController
		-- reads ReviveCard) hide behind the card: FolkStudUI's window cover (the same one the daily reward uses) is armed once here
		-- (B, 2026-12-01, mobile UI round 2 R2-H3) also on a tablet, and backed by the cover above
		if phoneLike() then
			if gui:GetAttribute("CoverWatched") ~= true then
				gui:SetAttribute("FolkStud", "lobby")
				pcall(Folk.coverWatch, gui)
			end
			coverStart()
		end
		gui.Enabled = true
		Feedback.play("Open")
		if not Feedback.reduced() then
			pop.Scale = 0.6
			TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
		if string.find(UserInputService:GetLastInputType().Name, "Gamepad") then
			-- (B, 2026-12-19, finish) the free card starts on its GET UP (no Robux: Remotes.Revive "FreeUp"); the paid card on
			-- nothing: never the Robux REVIVE, and never GIVE UP (a player mashing A at the knock-down gave up at once). The
			-- pad's Select / View button lets Roblox pick a button (GuiService.AutoSelectGuiEnabled).
			local sel = GuiService.SelectedObject
			if free() then
				GuiService.SelectedObject = buy
			elseif sel and sel:IsDescendantOf(gui) then
				GuiService.SelectedObject = nil
			end
		end
	else
		-- (B, 2026-12-01, mobile UI round 2 R2-H3) the HUD comes back with the card
		coverRelease()
		gui.Enabled = false
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(gui) then
			GuiService.SelectedObject = nil
		end
	end
end

local function update()
	local downed = player:GetAttribute("Downed") == true
	if downed and not wasDowned then
		dismissed = false
	end
	wasDowned = downed
	setShown(downed and (player:GetAttribute("ReviveCanBuy") == true or free()) and not dismissed)
end
for _, a in { "Downed", "ReviveCanBuy", "ReviveFree" } do
	player:GetAttributeChangedSignal(a):Connect(update)
end
for _, a in { "DownedSolo", "RevivePaying", "ReviveLeft", "ReviveMax", "ReviveFree" } do
	player:GetAttributeChangedSignal(a):Connect(function()
		if shown then
			refreshTexts()
		end
	end)
end
update()

buy.Activated:Connect(function()
	if not shown or paying() then
		return
	end
	if free() then
		Feedback.play("Click")
		local r = reviveRemote
		if r then
			r:FireServer("FreeUp") -- (A, 2026-12-17) GET UP on the free first revive
		end
		return
	end
	Feedback.play("Click")
	local r = shopRemote
	if r then
		r:FireServer("Buy", RR.Key)
	end
end)
no.Activated:Connect(function()
	if not shown or paying() then
		return
	end
	if os.clock() < noArmAt then
		return -- (B, 2026-12-19, finish) not armed yet: a press carried over from the knock-down
	end
	Feedback.play("Close")
	if solo() then
		local r = reviveRemote
		if r then
			r:FireServer("GiveUp")
		end
	end
	dismissed = true
	setShown(false)
end)

local cam = workspace.CurrentCamera
if cam then
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		if shown then
			fitNow()
		end
	end)
end

-- the ring and the seconds
local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	if not shown then
		return
	end
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	if paying() or free() then
		return -- the server holds the knock-out while Roblox's window is open (or the free revive: no countdown)
	end
	local untilAt = player:GetAttribute("DownedUntil")
	local left = if typeof(untilAt) == "number" then math.max(0, untilAt - workspace:GetServerTimeNow()) else 0
	local total = if solo() then RR.OfferSeconds else Crew.Revive.DownedSeconds
	local whole = math.ceil(left)
	if whole ~= lastWhole then
		if lastWhole > 0 and whole > 0 and whole <= 3 then
			Feedback.play("Click", { speed = 0.8 })
		end
		lastWhole = whole
		secs.Text = tostring(whole)
	end
	local lit = math.clamp(math.ceil(left / total * PIPS), 0, PIPS)
	for i, p in pips do
		p.BackgroundColor3 = if i <= lit then (if whole <= 3 then PIP_LOW else PIP_ON) else PIP_OFF
	end
end)

-- remotes, the live price, the "back up" notices
task.spawn(function()
	shopRemote = remotes:WaitForChild("RobuxShop", 60) :: RemoteEvent?
end)
task.spawn(function()
	reviveRemote = remotes:WaitForChild("Revive", 60) :: RemoteEvent?
end)
task.spawn(function()
	local g = playerGui:WaitForChild("WH_LobbyRobux", 60)
	robuxGui = g
	if g then
		g:GetAttributeChangedSignal("Price_" .. RR.Key):Connect(function()
			if shown then
				refreshTexts()
			end
		end)
		if shown then
			refreshTexts()
		end
	end
end)
task.spawn(function()
	local fx = remotes:WaitForChild("EventFx", 60)
	if fx and fx:IsA("RemoteEvent") then
		fx.OnClientEvent:Connect(function(kind: any, who: any, shield: any)
			if kind ~= "SelfRevived" or typeof(who) ~= "Instance" or not who:IsA("Player") then
				return
			end
			if who == player then
				setShown(false)
				Feedback.notice(string.format("BACK UP! %d S SHIELD", math.floor(num(shield, RR.Shield))), "good:revive")
				Feedback.play("Purchase") -- (A, 2026-11-29 sound pass) Robux revive bought (Revived plays in CrewClient when you stand up)
			else
				Feedback.notice(string.upper((who :: Player).DisplayName) .. " IS BACK UP!", "good:revive")
			end
		end)
	end
end)
