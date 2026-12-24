--!strict
-- ClassBadge (Agent B, 2026-12-17, record B-2026-12-17-classes-stronger; user: "le classi fanno un po schifo, rendile piu
-- utili e forti"): in the heist, a small badge of the player's class, so the class is seen working. It sits just above the
-- heist rail's SHOP tile (UpgradeRail.TileSHOP, read every 0.1 s; user 2026-12-17: "mettilo sopra allo shop") when the
-- gap over the tile still holds the LOOTED plate at the full HUD scale: its gui's attribute AboveRail is then true, and
-- HUD.fit and RetentionClient keep LOOTED, RAID BONUS and the GIFT chip over it. Else (a phone, where the rail sits right
-- under LOOTED) it sits right of the SHOP tile. Without that tile, at the TalentBadge's height (beside it while it shows).
-- Purely visual: the server does everything (Systems/ClassSystem, TalentSystem).
--   * Title: the class name in its rarity colour (SECRET: the prismatic gradient); the tile: the class crown.
--   * Bar, from player attributes the server writes:
--       ClassUntil / ClassSpan (server time a class window ends, its length): the bar counts it down (lime).
--       PlanUntil (THE PLAN's window, every crewmate): the bar counts it down; PlanAt / PlanPeriod (the next window):
--       the Mastermind's bar (and a crewmate's with no class of their own) fills towards it.
--       ClassCharge (0..1) and ClassChargeText: a counter (e.g. 7/10 grabs).
--       Otherwise: "+N BONUS ITEMS" (ClassBonus) for a class with cash per grab, or the class's Short line.
--   * "+N" floats from the badge when ClassBonus grows; ClassPing ("<key>|<n>") pops a moment under the crosshair.
--   * ClassCrew (a crewmate's class id): a player with no class of their own sees that crew perk instead.
--   * Once per heist, a few seconds after the badge first shows: a notice "YOUR CLASS: ..." (local, Feedback.notice).
-- Shown only while the game HUD (PlayerGui.HeistHud) is on and the player is InGame, like the TalentBadge.
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; user: "e tanto spazio occupato per poche info, non si puo aggiungere
-- come icon tra i buff?") with Shared/PhoneHud.On this box is not shown: the class is the first icon of the buff tray
-- (HeistHud.PerkBadges.Class, PerkBadges.classState). The notice, the pings, "EXTRA ROOM!" and the "+N" stay, and the pops
-- and the "+N" play on that icon.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

-- (B, 2026-12-17, record B-2026-12-17-update1-gate) UPDATE 1 not released (Shared/ReleaseFlags): no badge
if not (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).Update1 then
	return
end
local TweenService = game:GetService("TweenService")
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no bags (the BAGMAN / SAFECRACKER line below)
local RACK_V2 = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ClassConfig = require(Shared:WaitForChild("Classes"):WaitForChild("ClassConfig")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any

local AS_ICON = (require(Shared:WaitForChild("PhoneHud")) :: any).On == true -- (A, 2026-12-22)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local hex = Color3.fromHex
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local LIME = { hex("A8FF00"), hex("2BE000") }
local GOLD = { hex("FFE600"), hex("FF8A00") }
local BESIDE = 250 -- px right of the TalentBadge's left edge while it shows (its width 240 + a gap), before the HUD scale
local GAP = 16 -- px between the badge and the SHOP tile (its key hint pokes above it), before the HUD scale

-- the moments the server pings (ClassPing "<key>|<n>"): text, colour, Feedback cue
local PINGS: { [string]: { Text: string, Color: Color3, Cue: string? } } = {
	sticky = { Text = "STICKY FINGERS x2!", Color = hex("6BD35A"), Cue = "Ching" },
	getaway = { Text = "GETAWAY!", Color = hex("3FA9FF"), Cue = nil },
	hotdrop = { Text = "HOT DROP +50% TOKENS", Color = hex("C88CFF"), Cue = "Cascade" },
	safeready = { Text = "SAFE READY: GRAB!", Color = hex("FFC53D"), Cue = "Good" },
	safe = { Text = "SAFE CRACKED!", Color = hex("FFC53D"), Cue = "Success" },
	raid = { Text = "RAID BREAKER +60 s", Color = hex("FF3B5C"), Cue = "Success" },
	guard = { Text = "BODYGUARD: LESS STOLEN!", Color = hex("FF3B5C"), Cue = "Good" },
	runner = { Text = "RUNNER: LESS STOLEN!", Color = hex("3FA9FF"), Cue = "Good" },
	plan = { Text = "THE PLAN! +50% CASH", Color = hex("00E5FF"), Cue = "Cascade" },
	plansoon = { Text = "THE PLAN IN 5 s: GET TO THE PILE!", Color = hex("00E5FF"), Cue = "Good" },
	extra = { Text = "EXTRA ROOM!", Color = hex("D6DAE0"), Cue = "Good" },
}
-- the bar's word while a class window runs (ClassUntil)
local WINDOW: { [string]: string } = { runner = "GETAWAY", safecracker = "CRACKED", mastermind = "THE PLAN" }

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	if o:IsA("GuiObject") then
		(o :: GuiObject).BorderSizePixel = 0
	end
	for k, v in props do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end
local function label(parent: Instance, name: string, x: number, y: number, w: number, h: number, size: number, align: Enum.TextXAlignment): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = "", TextColor3 = WHITE, TextScaled = true,
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), TextXAlignment = align, ZIndex = 4 }, parent)
	new("UITextSizeConstraint", { MaxTextSize = size }, l)
	new("UIStroke", { Thickness = 2.5, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end

local gui = new("ScreenGui", { Name = "WH_ClassBadge", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 6, Enabled = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 24, 0.69, 0),
	Size = UDim2.fromOffset(240, 76) }, gui)
local fit = new("UIScale", { Name = "Fit" }, root)
-- (review 2026-12-17) one UIScale per object: Fit on Root, the pop on an inner Stage
local stage = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
local plate = new("Frame", { Name = "Plate", BackgroundColor3 = BLACK, BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1), ZIndex = 1 }, stage)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, plate)
local plateStroke = new("UIStroke", { Thickness = 3, Color = BLACK }, plate)
local tile = new("Frame", { Name = "Tile", BackgroundColor3 = WHITE, Position = UDim2.fromOffset(8, 9), Size = UDim2.fromOffset(58, 58), ZIndex = 2 }, stage)
new("UICorner", { CornerRadius = UDim.new(0, 10) }, tile)
new("UIStroke", { Thickness = 2.5, Color = BLACK }, tile)
local tileGrad = new("UIGradient", { Rotation = 45, Enabled = false }, tile)
local icon = new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Position = UDim2.fromOffset(5, 5), Size = UDim2.fromOffset(48, 48),
	ScaleType = Enum.ScaleType.Fit, ZIndex = 3 }, tile)
local title = label(stage, "Title", 74, 6, 158, 26, 21, Enum.TextXAlignment.Left)
local titleGrad = new("UIGradient", { Enabled = false }, title)
local bar = new("Frame", { Name = "Bar", BackgroundColor3 = BLACK, BackgroundTransparency = 0.2, Position = UDim2.fromOffset(74, 40), Size = UDim2.fromOffset(156, 24), ZIndex = 2 }, stage)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, bar)
new("UIStroke", { Thickness = 2, Color = BLACK }, bar)
local fill = new("Frame", { Name = "Fill", BackgroundColor3 = WHITE, Size = UDim2.fromScale(0, 1), ZIndex = 3 }, bar)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, fill)
local fillGrad = new("UIGradient", { Rotation = 90 }, fill)
local state = label(bar, "State", 6, 2, 144, 20, 14, Enum.TextXAlignment.Center)
local pop = new("UIScale", { Name = "FbPop" }, stage)
-- the "+N" floats from here: Feedback.float puts the text's right edge 10 px left of this, so right of the badge
local floatAt = new("Frame", { Name = "FloatAt", BackgroundTransparency = 1, Position = UDim2.fromOffset(240 + 64, 24), Size = UDim2.fromOffset(1, 1) }, root)

-- (A, 2026-12-22) what pops and what the "+N" floats from: this box, or the class icon in the buff tray
local function classCell(): Instance?
	local hud = if AS_ICON then playerGui:FindFirstChild("HeistHud") else nil
	local tray = if hud then hud:FindFirstChild("PerkBadges") else nil
	return if tray then tray:FindFirstChild("Class") else nil
end
local function popBadge(amount: number)
	local cell = classCell()
	local st = if cell then cell:FindFirstChild("Stage") else nil
	Feedback.pop(if AS_ICON then (if st then st:FindFirstChild("Pop") else nil) else pop, amount)
end
local function floatFrom(): any
	local cell = classCell()
	return if AS_ICON then (if cell then cell:FindFirstChild("FloatAt") else nil) else floatAt
end

local ui = ReplicatedStorage:FindFirstChild("UiIcons")
local crown = if ui and typeof(ui:GetAttribute("crown")) == "string" then ui:GetAttribute("crown") :: string else ""
icon.Image = crown

-- above the heist rail's SHOP tile when the gap still holds LOOTED at the full HUD scale (HUD.fit's rule: the plate is
-- 76 design px, from the top bar + 4 to the badge - 8), else right of the tile; without the rail, at the TalentBadge's
-- height (beside it while it shows)
local function refit()
	if AS_ICON then
		return -- (A, 2026-12-22) no box: nothing to place, and AboveRail stays unset
	end
	local k = Device.hudScale()
	if fit.Scale ~= k then
		fit.Scale = k
	end
	local rail = playerGui:FindFirstChild("UpgradeRail")
	local shop = if rail then rail:FindFirstChild("TileSHOP", true) else nil
	if rail and rail:IsA("ScreenGui") and rail.Enabled and shop and shop:IsA("GuiObject") and shop.Visible and shop.AbsoluteSize.Y > 0 then
		-- AbsolutePosition is measured below the top bar inset whatever the tile's IgnoreGuiInset, so this gui keeps the
		-- inset: an offset Position here lands where AbsolutePosition says (with the inset ignored it sat 58 px too high,
		-- over the steal meter)
		if gui.IgnoreGuiInset then
			gui.IgnoreGuiInset = false
		end
		local hud = playerGui:FindFirstChild("HeistHud")
		local inset = GuiService.TopbarInset
		local top = (if hud and hud:IsA("ScreenGui") then hud.AbsolutePosition.Y else 0) + (if inset.Height > 0 then inset.Height else 58) + 4
		local sx, sy = shop.AbsolutePosition.X, shop.AbsolutePosition.Y
		local above = (sy - (GAP + 76) * k - 8) - top - 4 >= 76 * k
		local pos
		if above then
			root.AnchorPoint = Vector2.new(0, 1)
			pos = UDim2.fromOffset(math.floor(sx + 0.5), math.floor(sy - GAP * k + 0.5))
		else
			root.AnchorPoint = Vector2.new(0, 0)
			pos = UDim2.fromOffset(math.floor(sx + shop.AbsoluteSize.X + 10 * k + 0.5), math.floor(sy + 0.5))
		end
		if root.Position ~= pos then
			root.Position = pos
		end
		if gui:GetAttribute("AboveRail") ~= above then
			gui:SetAttribute("AboveRail", above)
		end
		return
	end
	if gui:GetAttribute("AboveRail") ~= false then
		gui:SetAttribute("AboveRail", false)
	end
	gui.IgnoreGuiInset = true
	root.AnchorPoint = Vector2.new(0, 0.5)
	local tb = playerGui:FindFirstChild("WH_TalentBadge")
	local beside = tb ~= nil and tb:IsA("ScreenGui") and tb.Enabled
	root.Position = UDim2.new(0, 24 + (if beside then math.floor(BESIDE * k + 0.5) else 0), 0.69, 0)
end
refit()
local cam = workspace.CurrentCamera
if cam then
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
end

local fillTween: Tween? = nil
local function setFill(x: number)
	if math.abs(fill.Size.X.Scale - x) < 0.002 then
		return
	end
	if fillTween then
		fillTween:Cancel()
	end
	local tw = TweenService:Create(fill, TweenInfo.new(0.15, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(x, 1) })
	fillTween = tw
	tw:Play()
end

local function num(name: string): number?
	local v = player:GetAttribute(name)
	return if typeof(v) == "number" and v == v then v else nil
end
local function str(name: string): string
	local v = player:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end

-- the class shown: the player's own, else a crewmate's crew perk (ClassCrew)
local function shownClass(): (any, boolean)
	local own = ClassConfig.ById[str("Class")]
	if own then
		return own, false
	end
	return ClassConfig.ById[str("ClassCrew")], true
end

local function colourSeq(c: any): ColorSequence
	if c.Gradient then
		local keys = {}
		for i, col in c.Gradient do
			table.insert(keys, ColorSequenceKeypoint.new((i - 1) / math.max(1, #c.Gradient - 1), col))
		end
		return ColorSequence.new(keys)
	end
	return ColorSequence.new(c.Color, c.Color:Lerp(BLACK, 0.25))
end

-- the line under the title when nothing is counting: cash per grab -> "+N BONUS ITEMS", else the class's first perk
local function restText(c: any, crew: boolean): string
	local perks = ClassConfig.PerksFor(c.Id)
	if crew then
		return "CREW BONUS"
	end
	if (perks.ItemsPerTake or 0) > 0 or (num("ClassBonus") or 0) > 0 then
		return string.format("+%d BONUS ITEMS", num("ClassBonus") or 0)
	end
	if (perks.BagCapacity or 0) > 0 then
		return string.format(if RACK_V2 then "CAPACITY +%d%%" else "BAG +%d%%", math.floor(perks.BagCapacity * 100 + 0.5))
	end
	return c.TierName
end

local function shortOf(c: any): string
	local parts = {}
	for _, p in c.Perks do
		table.insert(parts, p.Text)
	end
	return parts[1] or ""
end

local shownId = ""
local lastBonus = num("ClassBonus") or 0
local announced = false
local visibleSince = -1
local acc = 0
local windowOn = false

local function paintIdentity(c: any, crew: boolean)
	local seq = colourSeq(c)
	tile.BackgroundColor3 = if c.Gradient then WHITE else c.Color
	tileGrad.Enabled = c.Gradient ~= nil
	if c.Gradient then
		tileGrad.Color = seq
	end
	title.Text = if crew then "CREW: " .. c.Name else c.Name
	titleGrad.Enabled = c.Gradient ~= nil
	if c.Gradient then
		titleGrad.Color = seq
		title.TextColor3 = WHITE
	else
		title.TextColor3 = c.Color
	end
	plateStroke.Color = c.Color:Lerp(BLACK, 0.55)
end

RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local c, crew = shownClass()
	local hud = playerGui:FindFirstChild("HeistHud")
	local show = c ~= nil and hud ~= nil and hud:IsA("ScreenGui") and hud.Enabled and player:GetAttribute("InGame") == true
	gui.Enabled = show and not AS_ICON -- (A, 2026-12-22)
	if not show or not c then
		visibleSince = -1
		return
	end
	refit()
	local id = (if crew then "crew:" else "") .. c.Id
	if id ~= shownId then
		shownId = id
		paintIdentity(c, crew)
	end
	if visibleSince < 0 then
		visibleSince = os.clock()
	end
	-- once per heist: say which class is working
	if not announced and not crew and os.clock() - visibleSince > 6 then
		announced = true
		local pitch = ClassConfig.Pitch and ClassConfig.Pitch[c.Id]
		Feedback.notice("YOUR CLASS: " .. c.Name .. " - " .. (if type(pitch) == "string" then pitch else string.upper(shortOf(c))), "good")
		popBadge(0.3)
	end
	local now = workspace:GetServerTimeNow()
	-- a running window: THE PLAN (any crewmate) or the class's own (SAFE CRACKED, GETAWAY), the longer one shown
	local planLeft = (num("PlanUntil") or 0) - now
	local ownLeft = (num("ClassUntil") or 0) - now
	local word, left, span = "", 0, 1
	if planLeft > 0 and planLeft >= ownLeft then
		word, left, span = "THE PLAN", planLeft, ClassConfig.Signature.PlanWindow
	elseif ownLeft > 0 then
		word, left, span = WINDOW[c.Id] or "ACTIVE", ownLeft, num("ClassSpan") or 10
	end
	local at, period = num("PlanAt"), num("PlanPeriod")
	local charge = num("ClassCharge")
	if (left > 0) ~= windowOn then
		windowOn = left > 0
		if windowOn then
			Feedback.flash(state, LIME[1], 0.3)
			popBadge(0.35)
		end
	end
	if left > 0 then
		setFill(math.clamp(left / math.max(0.1, span), 0, 1))
		fillGrad.Color = ColorSequence.new(LIME[1], LIME[2])
		state.Text = string.format("%s %d s", word, math.ceil(left))
	elseif at and period and at > now and (crew or c.Id == "mastermind") then
		local wait = at - now
		setFill(math.clamp(1 - wait / math.max(1, period), 0, 1))
		fillGrad.Color = colourSeq(c)
		state.Text = string.format("THE PLAN IN %d:%02d", math.floor(wait / 60), math.floor(wait % 60))
	elseif charge then
		setFill(math.clamp(charge, 0, 1))
		fillGrad.Color = if charge >= 1 then ColorSequence.new(GOLD[1], GOLD[2]) else colourSeq(c)
		local t = str("ClassChargeText")
		state.Text = if t ~= "" then t else string.format("%d%%", math.floor(charge * 100 + 0.5))
	else
		setFill(1)
		fillGrad.Color = colourSeq(c)
		state.Text = restText(c, crew)
	end
	-- "+N" for the bonus items the class gave
	local b = num("ClassBonus") or 0
	if b > lastBonus then
		Feedback.float(floatFrom(), "+" .. tostring(b - lastBonus), if c.Gradient then hex("00E5FF") else c.Color)
	end
	lastBonus = b
end)

-- the server's moments: ClassPing "<key>|<n>" (n makes every ping a change)
local function hudOn(): boolean
	local hud = playerGui:FindFirstChild("HeistHud")
	return hud ~= nil and hud:IsA("ScreenGui") and hud.Enabled and player:GetAttribute("InGame") == true
end
player:GetAttributeChangedSignal("ClassPing"):Connect(function()
	if not hudOn() then
		return
	end
	local key = string.match(str("ClassPing"), "^([%w_]+)")
	local p = if key then PINGS[key] else nil
	if not p then
		return
	end
	Feedback.tag(p.Text, p.Color, p.Cue)
	if key == "getaway" then
		Feedback.playId("rbxassetid://9120972444", 0.3, 1.2, 0.02) -- Pro Sound Effects whoosh (TalentBadge's)
	end
	popBadge(0.3)
end)

-- BAGMAN: "EXTRA ROOM!" once a trip, when the bag passes what it would hold without the class
local extraArmed = true
local function checkExtra()
	local c = ClassConfig.ById[str("Class")]
	local add = if c then (ClassConfig.PerksFor(c.Id).BagCapacity or 0) else 0
	local space, cap = num("BagSpace"), num("BagCapacity")
	if add <= 0 or not space or not cap or cap <= 0 or not hudOn() then
		return
	end
	local base = cap / (1 + add)
	if space <= base * 0.5 then
		extraArmed = true
	elseif extraArmed and space > base then
		extraArmed = false
		local p = PINGS.extra
		Feedback.tag(p.Text, p.Color, p.Cue)
		popBadge(0.3)
	end
end
player:GetAttributeChangedSignal("BagSpace"):Connect(checkExtra)
