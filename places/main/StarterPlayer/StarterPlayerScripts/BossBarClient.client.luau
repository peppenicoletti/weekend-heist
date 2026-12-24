--!strict
-- BossBarClient (Agent B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar; user: "Aggiungi una barra di vita al boss al
-- posto della ui delle quest SOLAMENTE QUANDO SPAWNA IL JUGGERNOUT (quando non ce o viene ucciso la ui delle quest
-- riappare)"). While a Juggernaut is alive, its health bar takes the quest strip's place at the top centre:
--   * the quest strip (PlayerGui.WH_Quests, QuestClient) is hidden through its Root.Visible, which QuestClient never
--     writes (it drives Enabled / Stage); HUD keeps the strip's room, so the zone title under it does not move. When the
--     boss is KO'd (Dead), removed, or the event ends, the strip comes back, unless a window is open (FolkStudUI's cover
--     brings it back when that window closes).
--   * the bar: ScreenGui WH_BossHealth (FolkStud "hud": the window cover hides it like the quest) with one frame named
--     EventLine (Shared/NoticeText stacks the notices under it). Skull, JUGGERNAUT LV n, ENRAGED / STUNNED x2, the health
--     with a trail of the damage just taken, "hp / max". Same place and scale as the quest strip (Fit = hudScale x 1.12),
--     72 design px tall in the open strip's room (106), 56 in the folded QUESTS tab's, so the zone title under it never moves.
--   * data: the boss Model in workspace.WH_Enemies (Systems/EnemySystem: WH_Enemy = "Juggernaut", Health, MaxHealth, Level,
--     Enraged, Act, Dead); without the model (streaming) ReplicatedStorage.EventState BossHealth / BossMax / BossLevel while
--     the Juggernaut event is Active.
--   * shown with the quest's own gates: in the game, not in a menu or cutscene (the entrance cutscene first), not out, no
--     game over, no revive card or results screen.
-- (B, 2026-12-19, phone icons 2; tester: the strip's phone scale, 0.464, dropped the bar's texts to 7.9-8.8 px) a phone
-- (touch + compact): the bar keeps its own scale floor, the strip's scale before that day (phoneScale: 0.58 on a 780 x 360
-- phone), inside the strip's room and clear of the chips beside the top centre, and every text at 11 px or more on
-- screen (setLayout's minTs). PC, gamepad and tablets: unchanged.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local icons = ReplicatedStorage:WaitForChild("UiIcons")

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local ACCENT = Color3.fromHex("B57BFF") -- the Juggernaut's colour (EventHUD)
local PURPLE = ColorSequence.new(Color3.fromHex("CC00FF"), Color3.fromHex("8A00F0"))
local RED = ColorSequence.new(Color3.fromHex("FF1F2A"), Color3.fromHex("D8000F"))
local W, H = 360, 56 -- design px (the quest strip is 360 wide; its folded tab 56 tall)
local BAR_X, BAR_Y, BAR_W, BAR_H = 58, 30, 290, 20

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	for key, v in props do
		(i :: any)[key] = v
	end
	i.Parent = parent
	return i
end
local function text(parent: Instance, name: string, size: number, color: Color3, props: { [string]: any }): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = size, TextColor3 = color, ZIndex = 7 }, parent)
	for key, v in props do
		(l :: any)[key] = v
	end
	new("UIStroke", { Thickness = 2.4, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end

-- ===== the bar =====
local gui = new("ScreenGui", { Name = "WH_BossHealth", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 6, Enabled = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
gui:SetAttribute("FolkStud", "hud")
local line = new("Frame", { Name = "EventLine", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 16),
	Size = UDim2.fromOffset(W, H) }, gui)
local fit = new("UIScale", { Name = "Fit" }, line)
local stage = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(1, 1) }, line)
local pop = new("UIScale", { Name = "Pop" }, stage)
local plate = new("Frame", { Name = "Plate", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("160628"), BackgroundTransparency = 0.12, ZIndex = 4 }, stage)
new("UICorner", { CornerRadius = UDim.new(0, 14) }, plate)
local plateStroke = new("UIStroke", { Thickness = 3, Color = ACCENT, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, plate)
local skull = icons:GetAttribute("skull")
local iconInk = new("ImageLabel", { Name = "IconInk", BackgroundTransparency = 1, Image = if typeof(skull) == "string" then skull else "", ImageColor3 = BLACK,
	ImageTransparency = 0.5, ScaleType = Enum.ScaleType.Fit, Position = UDim2.fromOffset(7, 9), Size = UDim2.fromOffset(44, 44), ZIndex = 5 }, stage)
local icon = new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = if typeof(skull) == "string" then skull else "", ScaleType = Enum.ScaleType.Fit,
	Position = UDim2.fromOffset(7, 5), Size = UDim2.fromOffset(44, 44), ZIndex = 6 }, stage)
local title = text(stage, "Title", 21, WHITE, { Position = UDim2.fromOffset(BAR_X, 3), Size = UDim2.fromOffset(190, 26), TextXAlignment = Enum.TextXAlignment.Left })
-- ENRAGED / STUNNED x2: a tag on the plate's top edge, right side (like the quest strip's QUEST tag on the left)
local tag = new("Frame", { Name = "Tag", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(W - 16, 0), Size = UDim2.fromOffset(0, 22),
	AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = Color3.fromHex("FF1F2A"), Visible = false, ZIndex = 10 }, stage)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, tag)
new("UIStroke", { Thickness = 2.5, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, tag)
new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, tag)
local chip = text(tag, "Chip", 15, WHITE, { Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 11 })
local barBack = new("Frame", { Name = "Bar", Position = UDim2.fromOffset(BAR_X, BAR_Y), Size = UDim2.fromOffset(BAR_W, BAR_H),
	BackgroundColor3 = Color3.fromHex("2A0F45"), ZIndex = 5 }, stage)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, barBack)
new("UIStroke", { Thickness = 2.5, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, barBack)
local ghost = new("Frame", { Name = "Trail", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("FFE600"), ZIndex = 6 }, barBack)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, ghost)
local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, ZIndex = 7 }, barBack)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
local fillGrad = new("UIGradient", { Rotation = 90, Color = PURPLE }, fill)
local hpText = text(barBack, "Value", 16, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 9 })
gui.Parent = playerGui

-- two sizes: tall (72) where the open quest strip was, short (56) in the folded tab's room
local layoutTall: boolean? = nil
local layoutTs = 0 -- (B, 2026-12-19, phone icons 2) the texts' smallest design size (a phone's 11 px at the bar's scale; 0 elsewhere)
local function setLayout(tall: boolean, minTs: number?)
	local m = minTs or 0 -- (B, 2026-12-19, phone icons 2)
	if layoutTall == tall and layoutTs == m then
		return
	end
	layoutTall = tall
	layoutTs = m -- (B, 2026-12-19, phone icons 2)
	local h, ic = if tall then 72 else H, if tall then 56 else 44
	local bx = ic + 14
	line.Size = UDim2.fromOffset(W, h)
	icon.Size, iconInk.Size = UDim2.fromOffset(ic, ic), UDim2.fromOffset(ic, ic)
	icon.Position = UDim2.fromOffset(7, (h - ic) // 2 - 2)
	iconInk.Position = UDim2.fromOffset(7, (h - ic) // 2 + 2)
	title.TextSize = math.max(if tall then 25 else 21, m) -- (B, 2026-12-19, phone icons 2: m)
	title.Position = UDim2.fromOffset(bx, if tall then 4 else 3)
	title.Size = UDim2.fromOffset(W - bx - 12, if tall then 30 else 26)
	chip.TextSize = math.max(if tall then 17 else 15, m) -- (B, 2026-12-19, phone icons 2: m)
	tag.Size = UDim2.fromOffset(0, math.max(if tall then 24 else 21, chip.TextSize + 5)) -- (B, 2026-12-19, phone icons 2: holds its text)
	barBack.Position = UDim2.fromOffset(bx, if tall then 38 else BAR_Y)
	hpText.TextSize = math.max(if tall then 19 else 16, m) -- (B, 2026-12-19, phone icons 2: m)
	barBack.Size = UDim2.fromOffset(W - bx - 12, math.max(if tall then 24 else BAR_H, hpText.TextSize + 2)) -- (B, 2026-12-19, phone icons 2: holds its text)
	-- (B, 2026-12-19, phone icons 2) a phone: the title's text starts 1 design px under the ENRAGED / STUNNED tag and its
	-- 2.5-px outline (the tag is centred on the plate's top edge; at 0.58 its bottom ran over the top of a long title's LV n),
	-- the bar 3 under the title's text
	if m > 0 then
		local boxH = title.Size.Y.Offset
		local ty = math.max(title.Position.Y.Offset, math.ceil(tag.Size.Y.Offset / 2 + 2.5 + 1 - (boxH - title.TextSize) / 2))
		title.Position = UDim2.fromOffset(bx, ty)
		barBack.Position = UDim2.fromOffset(bx, math.max(barBack.Position.Y.Offset, math.ceil(ty + (boxH + title.TextSize) / 2 + 3)))
	end
end
setLayout(false)

-- (B, 2026-12-19, phone icons 2) a phone's bar: its scale (never under the strip's, qk) is the strip's scale before 2026-12-19
-- (Device.hudScale(), at most 210 px wide, as QuestClient drew it), at most what keeps the bar (72 / 56 design px tall)
-- inside the strip's room (roomPx) and 6 px clear of the pass chip and the talent / class badges where they reach its
-- rows; and the texts' smallest design size for 11 px on screen at that scale
local NEIGHBOURS = { "WH_PassCard", "WH_TalentBadge", "WH_ClassBadge" }
local function phoneScale(qk: number, tall: boolean, roomPx: number): (number, number)
	local h = if tall then 72 else H
	local k = math.min(math.max(qk, math.min(Device.hudScale(), 210 / W)), roomPx / h)
	local gp, gs = gui.AbsolutePosition, gui.AbsoluteSize
	if gs.X > 0 then
		local cx = gp.X + gs.X / 2
		local y0 = line.AbsolutePosition.Y
		local y1 = y0 + h * k
		for _, n in NEIGHBOURS do
			local g = playerGui:FindFirstChild(n)
			local r = g and g:FindFirstChild("Root")
			if g and g:IsA("ScreenGui") and g.Enabled and r and r:IsA("GuiObject") and r.Visible and r.AbsoluteSize.X > 0 then
				local p, s = r.AbsolutePosition, r.AbsoluteSize
				if p.Y < y1 and p.Y + s.Y > y0 then
					local side = if p.X >= cx then p.X - cx elseif p.X + s.X <= cx then cx - (p.X + s.X) else 0
					k = math.min(k, (side - 6) / (W / 2))
				end
			end
		end
	end
	k = math.max(qk, k)
	return k, math.ceil(11 / math.max(k, 0.05))
end

-- ===== data =====
local function eventState(): Instance?
	return ReplicatedStorage:FindFirstChild("EventState")
end
local enemies: Instance? = nil
local boss: Model? = nil
local anyBossModel = false -- a Juggernaut model is there, alive or KO'd (then the EventState fallback stays off)

local function scan()
	boss, anyBossModel = nil, false
	if not enemies then
		return
	end
	for _, m in enemies:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("WH_Enemy") == "Juggernaut" then
			anyBossModel = true
			if m:GetAttribute("Dead") ~= true and not boss then
				boss = m
			end
		end
	end
end
task.spawn(function()
	local e = workspace:FindFirstChild("WH_Enemies")
	while not e do
		workspace.ChildAdded:Wait()
		e = workspace:FindFirstChild("WH_Enemies")
	end
	enemies = e
	e.ChildAdded:Connect(function()
		task.defer(scan)
	end)
	e.ChildRemoved:Connect(scan)
	scan()
end)

local function num(inst: Instance?, name: string): number
	local v = inst and inst:GetAttribute(name)
	return if typeof(v) == "number" then v else 0
end

-- health, max, level, enraged, stunned of the live boss; nil when there is none
local function read(): (number?, number, number, boolean, boolean)
	local b = boss
	if b and (b.Parent ~= enemies or b:GetAttribute("Dead") == true) then
		scan()
		b = boss
	end
	if b then
		local max = math.max(1, num(b, "MaxHealth"))
		return math.clamp(num(b, "Health"), 0, max), max, num(b, "Level"), b:GetAttribute("Enraged") == true, b:GetAttribute("Act") == "Stun"
	end
	-- (streaming) no model on this client: the event's own numbers, only while it really runs
	local es = eventState()
	if not anyBossModel and es and es:GetAttribute("Phase") == "Active" and es:GetAttribute("Event") == "Juggernaut" then
		local hp = num(es, "BossHealth")
		if hp > 0 then
			local max = math.max(hp, num(es, "BossMax"))
			return hp, max, num(es, "BossLevel"), hp <= max * 0.5, false
		end
	end
	return nil, 1, 0, false, false
end

local function gates(): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InMenu") ~= true and player:GetAttribute("InCutscene") ~= true
		and player:GetAttribute("EventCutscene") ~= true and player:GetAttribute("Eliminated") ~= true
		and player:GetAttribute("ReviveCard") ~= true and player:GetAttribute("ResultsOpen") ~= true
		and not (eventState() and (eventState() :: Instance):GetAttribute("GameOver") == true)
end

-- a window over the game (DeviceControls' rule): the quest strip waits for it to close
local function windowOpen(): boolean
	if player:GetAttribute("ReviveCard") == true or player:GetAttribute("ResultsOpen") == true then
		return true
	end
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then
			local kind = g:GetAttribute("FolkStud")
			if (typeof(kind) == "string" and kind ~= "hud" and kind ~= "heist") or g.Name == "WH_GameSettings" or g.Name == "WH_Results"
				or g.Name == "WH_Wheel" or g.Name == "WH_WheelPrize" or g.Name == "WH_FurnaceUpgrade" then
				return true
			end
		end
	end
	return false
end

local function comma(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- ===== each frame =====
local showing = false
local hidQuest = false -- this script hid WH_Quests.Root and owes it back
local shownFrac, trailFrac, trailHold, lastHp = 1, 1, 0, -1
local lastTitle, lastChip, lastHpText = "", "", ""
local enragedShown: boolean? = nil

RunService.RenderStepped:Connect(function(dt: number)
	local hp, max, level, enraged, stunned = read()
	local want = hp ~= nil and gates()
	local quests = playerGui:FindFirstChild("WH_Quests")
	local questRoot = quests and quests:FindFirstChild("Root")
	if want ~= showing then
		showing = want
		gui.Enabled = want
		if want then
			local f = (hp :: number) / max
			shownFrac, trailFrac, trailHold, lastHp = f, f, 0, hp :: number
			pop.Scale = 1
			Feedback.pop(pop, 0.3)
		end
	end
	-- the quest strip: hidden while the bar shows (asserted every frame: the window covers can bring it back)
	if questRoot and questRoot:IsA("GuiObject") then
		if want then
			if questRoot.Visible then
				questRoot.Visible = false
			end
			hidQuest = true
		elseif hidQuest and not windowOpen() then
			hidQuest = false
			questRoot.Visible = true
		end
	else
		hidQuest = false
	end
	if not want then
		return
	end
	-- the quest strip's place and scale
	if questRoot and questRoot:IsA("GuiObject") then
		if line.Position ~= questRoot.Position then
			line.Position = questRoot.Position
		end
		local qFit = questRoot:FindFirstChild("Fit")
		local k = if qFit and qFit:IsA("UIScale") then qFit.Scale else Device.hudScale() * 1.12
		-- the room the strip keeps (its own design height: 106 open, 56 or a little more folded)
		local tall = k > 0 and questRoot.AbsoluteSize.Y / k >= 80
		local minTs = 0 -- (B, 2026-12-19, phone icons 2)
		if Device.input() == "touch" and Device.compact() then -- (B, 2026-12-19, phone icons 2) a phone: the bar's own scale
			k, minTs = phoneScale(k, tall, questRoot.AbsoluteSize.Y)
		end
		if fit.Scale ~= k then
			fit.Scale = k
		end
		setLayout(tall, minTs)
	else
		line.Position = UDim2.new(0.5, 0, 0, if Device.compact() then 8 else 16)
		fit.Scale = Device.hudScale() * 1.12
		setLayout(false, if Device.input() == "touch" and Device.compact() then math.ceil(11 / fit.Scale) else 0) -- (B, 2026-12-19, phone icons 2: a phone's 11 px)
	end
	local h = hp :: number
	local target = math.clamp(h / max, 0, 1)
	if h < lastHp then
		trailHold = os.clock() + 0.45 -- the damage just taken stays a moment, then drains
	end
	lastHp = h
	shownFrac += (target - shownFrac) * math.min(1, dt * 14)
	if target >= trailFrac then
		trailFrac = target
	elseif os.clock() >= trailHold then
		trailFrac = math.max(target, trailFrac - dt * 0.55)
	end
	fill.Size = UDim2.fromScale(shownFrac, 1)
	ghost.Size = UDim2.fromScale(trailFrac, 1)
	fill.Visible = shownFrac > 0.004
	ghost.Visible = trailFrac > 0.004
	if enraged ~= enragedShown then
		enragedShown = enraged
		fillGrad.Color = if enraged then RED else PURPLE
		plateStroke.Color = if enraged then Color3.fromHex("FF3B3B") else ACCENT
	end
	local t = if level > 0 then "JUGGERNAUT  LV " .. level else "JUGGERNAUT"
	if t ~= lastTitle then
		lastTitle = t
		title.Text = t
	end
	local c = if stunned then "STUNNED x2" elseif enraged then "ENRAGED" else ""
	if c ~= lastChip then
		lastChip = c
		chip.Text = c
		tag.Visible = c ~= ""
		tag.BackgroundColor3 = if stunned then Color3.fromHex("0A9CF0") else Color3.fromHex("FF1F2A")
	end
	local v = comma(h) .. " / " .. comma(max)
	if v ~= lastHpText then
		lastHpText = v
		hpText.Text = v
	end
end)
