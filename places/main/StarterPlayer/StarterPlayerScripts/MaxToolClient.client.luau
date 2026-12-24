--!strict
-- MaxToolClient (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7; user: "add slot for max tool for tot
-- seconds", then 15 Robux and 60 s; mockup OKed 2026-12-04: "the slot should be on the right, when you have no gun its the
-- second slot, if you have the gun its the third"). The MAX TOOL slot of the hotbar (PlayerGui.WH_MaxTool.Slot):
--   * It shows while the server's player attribute MaxToolSlot is true (ServerScriptService/Systems/MaxToolShop: a running
--     heist, the tutorial done, the JACKPOT GAUNTLET not owned; or a MAX TOOL on), not in a menu or a cutscene. HeistHud's
--     attribute MaxSlot says so; WeaponController places the slot at the right end of the hotbar and centres the row.
--   * Look: the tool slot's box (the StarterGui copy) in gold with the Gauntlet's icon. Idle: a green ribbon with the price
--     (Roblox's, from RobuxShopService's "Prices" or the product's info; never typed) and "MAX 60s"; a saved one reads USE.
--     On: a red ribbon with the time left, a dark veil growing from the top as the time goes, "MAX TOOL"; the gold outline
--     sits on the slot whose tool is in hand (slot 1's turns black while the lent tool is in hand).
--   * Controls: key 2 without a weapon, 3 with one (Shared/Device Slot2 / Slot3), or a tap / click on the slot. A press buys
--     (Remotes.RobuxShop "Buy"; a refusal comes back as RobuxShopClient's "Refused" tag), starts a saved one or puts the
--     lent tool back in hand (Remotes.MaxTool "Use"). Key 1 / the tool slot while the lent tool is in hand: the own tool
--     (Remotes.MaxTool "Own"). The server decides everything; nothing here grants anything.
--   * (B, 2026-12-19, phone UI; user: "One R$ slot, after 60 s", "Two taps on phones") On a phone (touch + compact screen)
--     this slot hides: WeaponController's R$ slot (WH_RobuxSlot) stands for it and for the PIGGY POP's, and its picker
--     shows this item from the gui's attributes PhoneShow / PhoneTitle / PhoneTag / PhoneRobux / PhoneOff / PhoneLit /
--     PhoneTimer / PhoneSaved; a tap on the item fires the gui's BindableEvent PhonePress: the same press(). There the
--     offer waits for PromptGate.phoneSlotsOk() (the first earnings in this heist + 60 s); a saved or running one shows.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local MarketplaceService = game:GetService("MarketplaceService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Device = require(Shared:WaitForChild("Device")) :: any
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local icons = ReplicatedStorage:WaitForChild("UiIcons")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local hud = playerGui:WaitForChild("HeistHud", 30) :: ScreenGui?
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge) :: Instance
local camera = workspace.CurrentCamera

local KEY = "MaxTool" -- the RobuxShopConfig item
local SECONDS = 60 -- ServerScriptService/Systems/MaxToolShop.SECONDS
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local GREEN = Color3.fromHex("2BB24C")
local RED = Color3.fromHex("E8343A")
local BLACK = Color3.new(0, 0, 0)
local ROBUX_ICON = "rbxasset://textures/ui/common/robux.png"

local function stroke(parent: Instance, thickness: number, border: boolean?): UIStroke
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = BLACK
	if border then
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end
	s.Parent = parent
	return s
end

local function label(name: string, text: string, textSize: number, parent: Instance): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = FONT
	t.Text = text
	t.TextSize = textSize
	t.TextColor3 = Color3.new(1, 1, 1)
	t.ZIndex = 9
	stroke(t, 2)
	t.Parent = parent
	return t
end

----------------------------------------------------------------------------------------------------
-- The slot (the mockup OKed 2026-12-04)
----------------------------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "WH_MaxTool"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.DisplayOrder = if hud then hud.DisplayOrder else 5
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = false

local slot = Instance.new("Frame")
slot.Name = "Slot"
slot.AnchorPoint = Vector2.new(0.5, 1)
slot.Position = UDim2.new(0.5, 0, 1, -16) -- (WeaponController.layout places it)
slot.Size = UDim2.fromOffset(104, 104)
slot.BackgroundTransparency = 1
slot.Visible = false
slot.Parent = gui
local fit = Instance.new("UIScale")
fit.Name = "Fit"
fit.Parent = slot

local stage = Instance.new("Frame")
stage.Name = "Stage"
stage.AnchorPoint = Vector2.new(0.5, 0.5)
stage.Position = UDim2.fromScale(0.5, 0.5)
stage.Size = UDim2.fromScale(1, 1)
stage.BackgroundTransparency = 1
stage.Parent = slot
local pop = Instance.new("UIScale")
pop.Name = "Pop"
pop.Parent = stage

-- the tool slot's own box (StarterGui copy, untouched by scripts)
local template: Instance? = StarterGui:FindFirstChild("HeistHud")
template = template and template:FindFirstChild("ToolSlot")
template = template and template:FindFirstChild("Stage")
local templateBox = template and template:FindFirstChild("Slot")
local box: GuiObject
if templateBox and templateBox:IsA("GuiObject") then
	box = templateBox:Clone()
else
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromOffset(96, 96)
	f.BackgroundColor3 = Color3.fromHex("160628")
	f.BackgroundTransparency = 0.15
	f.ZIndex = 3
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 16)
	c.Parent = f
	local s = stroke(f, 4, true)
	s.Name = "Outline"
	s.Color = Color3.fromHex("FFD84A")
	box = f
end
box.Name = "Box"
box.Parent = stage
local outline = box:FindFirstChild("Outline") :: UIStroke?
if not outline then
	local s = stroke(box, 4, true)
	s.Name = "Outline"
	s.Color = Color3.fromHex("FFD84A")
	outline = s
end
-- the lit outline is the tool slot's own (gold, 4 px)
local LIT_COLOR = (outline :: UIStroke).Color
local LIT_THICKNESS = (outline :: UIStroke).Thickness

-- gold all over
local fill = box:FindFirstChild("Fill") :: Frame?
if not fill then
	local f = Instance.new("Frame")
	f.Name = "Fill"
	f.AnchorPoint = Vector2.new(0, 1)
	f.Position = UDim2.fromScale(0, 1)
	f.BorderSizePixel = 0
	f.ZIndex = 3
	f.Parent = box
	fill = f
end
local fillFrame = fill :: Frame
fillFrame.Size = UDim2.fromScale(1, 1)
fillFrame.BackgroundColor3 = Color3.fromHex("FFC21A")
fillFrame.BackgroundTransparency = 0
for _, g in fillFrame:GetChildren() do
	if g:IsA("UIGradient") then
		g:Destroy()
	end
end
local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new(Color3.fromHex("FFE36B"), Color3.fromHex("FF9F1A"))
gradient.Rotation = 90
gradient.Parent = fillFrame

-- the time gone darkens the slot from the top
local veil = Instance.new("Frame")
veil.Name = "Veil"
veil.BackgroundColor3 = BLACK
veil.BackgroundTransparency = 0.45
veil.BorderSizePixel = 0
veil.Size = UDim2.fromScale(1, 0)
veil.ZIndex = 7
veil.Visible = false
veil.Parent = box

local icon = Instance.new("ImageLabel")
icon.Name = "Icon"
icon.BackgroundTransparency = 1
icon.AnchorPoint = Vector2.new(0.5, 0.5)
icon.Position = UDim2.fromScale(0.5, 0.5)
icon.Size = UDim2.fromOffset(74, 74)
icon.ZIndex = 5
local gauntletIcon = icons:GetAttribute("gauntlet")
icon.Image = if typeof(gauntletIcon) == "string" then gauntletIcon else ""
icon.Parent = stage

-- the ribbon on top: the price (green) or the time left (red)
local ribbon = Instance.new("Frame")
ribbon.Name = "Rib"
ribbon.AnchorPoint = Vector2.new(0.5, 0.5)
ribbon.Position = UDim2.fromScale(0.5, 0)
ribbon.Size = UDim2.fromOffset(78, 28)
ribbon.BackgroundColor3 = GREEN
ribbon.Rotation = -5
ribbon.ZIndex = 8
ribbon.Parent = stage
local ribCorner = Instance.new("UICorner")
ribCorner.CornerRadius = UDim.new(0, 9)
ribCorner.Parent = ribbon
stroke(ribbon, 3, true)
local robux = Instance.new("ImageLabel")
robux.Name = "Robux"
robux.BackgroundTransparency = 1
robux.Image = ROBUX_ICON
robux.Position = UDim2.fromOffset(10, 4)
robux.Size = UDim2.fromOffset(20, 20)
robux.ZIndex = 9
robux.Parent = ribbon
local ribText = label("Text", "", 20, ribbon)

local sub = label("Sub", string.format("MAX %ds", SECONDS), 17, stage)
sub.AnchorPoint = Vector2.new(0.5, 1)
sub.Position = UDim2.new(0.5, 0, 1, -6)
sub.Size = UDim2.fromOffset(90, 20)

local keyBadge = label("Key", "", 16, stage)
keyBadge.Position = UDim2.fromOffset(6, 18)
keyBadge.Size = UDim2.fromOffset(18, 18)

local tap = Instance.new("TextButton")
tap.Name = "Tap"
tap.BackgroundTransparency = 1
tap.Text = ""
tap.Size = UDim2.fromScale(1, 1)
tap.ZIndex = 10
tap.Parent = slot

-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the new phone HUD (Shared/PhoneHud): the slot shows itself on a
-- phone too (no R$ slot), its first tap there asks BUY? for ASK_TIME s, and the slot has the new look everywhere
local PhoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
local ASK_TIME = 3
local askUntil = -math.huge
local look: any = nil
if PhoneHud.On then
	icon.Image = PhoneHud.GAUNTLET
	look = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxSlotLook")) :: any).dress({
		Stage = stage, Fill = fillFrame, Gradient = gradient, Icon = icon, IconSize = 122, IconAt = Vector2.new(-1, -20),
		Rib = ribbon, Robux = robux, Text = ribText, Sub = sub, Key = keyBadge,
	})
end

----------------------------------------------------------------------------------------------------
-- State
----------------------------------------------------------------------------------------------------
local function inMenu(): boolean
	-- (B, 2026-12-18, RackV2) + the rack viewer (InRackView: set only by StarterPlayerScripts/RackViewer, never with RackV2 off)
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true or player:GetAttribute("InRackView") == true
end

local function lentUntil(): number?
	local v = player:GetAttribute("LentUntil")
	return if typeof(v) == "number" then v else nil
end

-- the lent tool is the one in hand (the player's "Tool")
local function lentInHand(): boolean
	local lent = player:GetAttribute("LentTool")
	return typeof(lent) == "string" and lent ~= "" and player:GetAttribute("Tool") == lent
end

local function weaponOut(): boolean
	return player:GetAttribute("WeaponOut") == true
end

local function credits(): number
	local c = player:GetAttribute("MaxToolCredit")
	return if typeof(c) == "number" then c else 0
end

-- the weapon slot (WeaponController's WH_WeaponHud.WeaponSlot) shows: the MAX slot is the third, on key 3
local weaponSlot: GuiObject? = nil
local function weaponSlotShown(): boolean
	if not weaponSlot or not weaponSlot.Parent then
		local wg = playerGui:FindFirstChild("WH_WeaponHud")
		local ws = wg and wg:FindFirstChild("WeaponSlot")
		weaponSlot = if ws and ws:IsA("GuiObject") then ws else nil
	end
	return weaponSlot ~= nil and weaponSlot.Visible
end

local function slotAction(): string
	-- (A, 2026-12-13, record A-2026-12-13-throwable-slot) keys follow the position: the PIGGY POP slot sits before this one
	local n = 2 + (if weaponSlotShown() then 1 else 0) + (if hud and hud:GetAttribute("PiggySlot") == true then 1 else 0)
	return "Slot" .. n
end

local function remote(name: string): RemoteEvent?
	local r = remotes:FindFirstChild(name)
	return if r and r:IsA("RemoteEvent") then r else nil
end

-- the price: Roblox's (RobuxShopService's "Prices", or the product's info), never typed
local price: number? = nil
local lendTotal = SECONDS
local lit = false
local toolOutline: UIStroke? = nil

local function toolSlotOutline(): UIStroke?
	if toolOutline and toolOutline.Parent then
		return toolOutline
	end
	local ts = hud and hud:FindFirstChild("ToolSlot")
	local st = ts and ts:FindFirstChild("Stage")
	local b = st and st:FindFirstChild("Slot")
	local o = b and b:FindFirstChild("Outline")
	toolOutline = if o and o:IsA("UIStroke") then o else nil
	return toolOutline
end

local function setRibbonText(text: string, withRobux: boolean)
	robux.Visible = withRobux
	ribText.Text = text
	if withRobux then
		ribText.Position = UDim2.fromOffset(32, 0)
		ribText.Size = UDim2.fromOffset(38, 28)
	else
		ribText.Position = UDim2.fromOffset(0, 0)
		ribText.Size = UDim2.fromScale(1, 1)
	end
end

-- (B, 2026-12-19, phone UI) a phone: the R$ slot stands for this one and its own timing holds the offer
local shown = false -- the slot's item may be used (on a phone: the R$ slot's picker item; on PC: slot.Visible)
local function phoneMode(): boolean
	return not PhoneHud.On and Device.input() == "touch" and Device.compact() -- (A, 2026-12-22) no R$ slot with PhoneHud
end
local function slotsOpen(): boolean
	local gate = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any
	return if phoneMode() then gate.phoneSlotsOk() else gate.slotsOk()
end

local function paint()
	-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; user approved) an offer the player has none of yet waits for the
	-- shared gate: in a first session, after the first earnings after the tutorial and a calm moment (PromptGate.slotsOk)
	local show = player:GetAttribute("MaxToolSlot") == true and not inMenu() and (hud == nil or hud.Enabled)
		and (lentUntil() ~= nil or credits() > 0 or slotsOpen()) -- (B, 2026-12-19, phone UI) slotsOpen: PromptGate.slotsOk, a phone's phoneSlotsOk
	-- (the weapon slot's rule) the hotbar steps aside for the revive card and the results on a phone or touch screen
	local covered = (player:GetAttribute("ReviveCard") == true or player:GetAttribute("ResultsOpen") == true or PhoneHud.covered(hud)) -- (A, 2026-12-22) + under an open window
		and (Device.compact() or Device.input() == "touch")
	gui.Enabled = show and not covered
	local phone = phoneMode() -- (B, 2026-12-19, phone UI) the R$ slot (WeaponController) stands for this one on a phone
	shown = show
	slot.Visible = show and not phone
	if hud and hud:GetAttribute("MaxSlot") ~= (if show then true else nil) then
		hud:SetAttribute("MaxSlot", if show then true else nil) -- WeaponController re-lays the hotbar
	end
	Device.badge(keyBadge, slotAction()) -- "2" / "3", the gamepad's button, nothing on touch

	local untilAt = lentUntil()
	if untilAt then
		local left = math.max(0, untilAt - workspace:GetServerTimeNow())
		local secs = math.ceil(left)
		ribbon.BackgroundColor3 = RED
		setRibbonText(string.format("%d:%02d", secs // 60, secs % 60), false)
		veil.Visible = true
		veil.Size = UDim2.fromScale(1, math.clamp(1 - left / lendTotal, 0, 1))
		sub.Text = "MAX TOOL"
	else
		ribbon.BackgroundColor3 = GREEN
		if credits() > 0 then
			setRibbonText("USE", false)
		elseif price then
			setRibbonText(tostring(price), true)
		else
			setRibbonText("BUY", false)
		end
		veil.Visible = false
		sub.Text = string.format("MAX %ds", SECONDS)
	end

	if look then -- (A, 2026-12-22) the new look's words
		if untilAt then
			look.set(ribText.Text, false, "time", "MAX")
		elseif credits() > 0 then
			look.set("USE", false, "own", "READY!")
		elseif os.clock() < askUntil then
			look.set("BUY?", false, "ask", sub.Text)
		else
			look.set(if price then tostring(price) else "BUY", price ~= nil, "price", sub.Text)
		end
	end

	-- the gold outline on the slot whose tool is in hand
	local nowLit = untilAt ~= nil and show and lentInHand() and not weaponOut()
	local o = outline :: UIStroke
	o.Color = if nowLit then LIT_COLOR else BLACK
	o.Thickness = LIT_THICKNESS
	if nowLit ~= lit then
		lit = nowLit
		local to = toolSlotOutline()
		if to then
			to.Color = if nowLit then BLACK else LIT_COLOR
		end
		if nowLit then
			pop.Scale = 1.12
			TweenService:Create(pop, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end

	-- (B, 2026-12-19, phone UI) this item as the R$ slot's picker shows it (WeaponController reads these attributes)
	local tag, buy = "BUY", untilAt == nil and credits() <= 0 -- (B, 2026-12-19, phone UI review) a press that buys is green with the Robux icon even before Roblox's price arrives
	if untilAt then
		tag = if nowLit then "IN HAND" else "USE" -- in hand: a press does nothing (PhoneOff); else it comes back to the hand
	elseif credits() > 0 then
		tag = "USE"
	elseif price then
		tag, buy = tostring(price), true
	end
	gui:SetAttribute("PhoneShow", show and phone)
	gui:SetAttribute("PhoneTitle", if untilAt then "MAX " .. ribText.Text else sub.Text)
	gui:SetAttribute("PhoneTag", tag)
	gui:SetAttribute("PhoneRobux", buy)
	gui:SetAttribute("PhoneOff", nowLit)
	gui:SetAttribute("PhoneLit", nowLit)
	gui:SetAttribute("PhoneTimer", if untilAt then ribText.Text else "")
	gui:SetAttribute("PhoneSaved", credits())
end

local queued = false
local function queuePaint()
	if queued then
		return
	end
	queued = true
	task.defer(function()
		queued = false
		paint()
	end)
end

local function setPrice(v: unknown)
	if typeof(v) == "number" and v > 0 then
		price = v
		queuePaint()
	end
end

----------------------------------------------------------------------------------------------------
-- Presses
----------------------------------------------------------------------------------------------------
local lastPress = -math.huge
local function press()
	if not shown or not gui.Enabled or inMenu() then -- (B, 2026-12-19, phone UI) shown: slot.Visible on PC, the R$ item on a phone
		return
	end
	local t = os.clock()
	if t - lastPress < 0.3 then
		return
	end
	lastPress = t
	Folk.cue("Click")
	if lentUntil() ~= nil then
		if not lentInHand() or weaponOut() then
			local r = remote("MaxTool")
			if r then
				r:FireServer("Use") -- the lent tool in hand, the weapon away
			end
		end
	elseif credits() > 0 then
		local r = remote("MaxTool")
		if r then
			r:FireServer("Use") -- a saved one starts
		end
	else
		-- (A, 2026-12-22) on a phone the first tap only asks (BUY?), a second one within ASK_TIME opens Roblox's window
		if PhoneHud.On and Device.input() == "touch" and Device.compact() then
			if t >= askUntil then
				askUntil = t + ASK_TIME
				paint()
				task.delay(ASK_TIME + 0.05, queuePaint)
				return
			end
			askUntil = -math.huge
			queuePaint()
		end
		local r = remote("RobuxShop")
		if r then
			r:FireServer("Buy", KEY) -- the server checks the heist rules before Roblox's window opens
			;(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any).purchaseBegin() -- (A, 2026-12-15) no automatic pop-up over Roblox's prompt
		end
	end
end

-- key 1 / the tool slot while the lent tool is in hand: the player's own tool
local lastOwn = -math.huge
local function ownTool()
	if lentUntil() == nil or not lentInHand() then
		return
	end
	local t = os.clock()
	if t - lastOwn < 0.25 then
		return
	end
	lastOwn = t
	local r = remote("MaxTool")
	if r then
		r:FireServer("Own")
	end
end

tap.Activated:Connect(press)
-- (B, 2026-12-19, phone UI) the R$ slot's picker (WeaponController) presses this item on a phone: the same press
local phonePress = Instance.new("BindableEvent")
phonePress.Name = "PhonePress"
phonePress.Parent = gui
phonePress.Event:Connect(function()
	if phoneMode() then
		press()
	end
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not slot.Visible or not gui.Enabled or inMenu() then
		return
	end
	if Device.isKey(slotAction(), input.KeyCode) then
		press()
	elseif Device.isKey("Slot1", input.KeyCode) then
		ownTool()
	end
end)
Device.on("Slot1", function(down: boolean)
	if down then
		ownTool()
	end
end)

-- (the weapon slot's rule, B 2026-12-01 R2-W1) on a phone / touch screen the slot takes no taps while a window is open
local WINDOW_NAMES = { WH_FurnaceUpgrade = true, WH_GameSettings = true, WH_Wheel = true, WH_Revive = true, WH_Results = true }
local watched: { [Instance]: boolean } = {}
local function windowOpen(): boolean
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then
			local kind = g:GetAttribute("FolkStud")
			if kind == "lobby" or kind == "upgrade" or WINDOW_NAMES[g.Name] then
				return true
			end
		end
	end
	return false
end
local function tapGuard()
	local phone = Device.compact() or Device.input() == "touch"
	tap.Visible = not (phone and windowOpen())
end
local function watchGui(g: Instance)
	if g:IsA("ScreenGui") and not watched[g] then
		watched[g] = true
		g:GetPropertyChangedSignal("Enabled"):Connect(tapGuard)
		g:GetAttributeChangedSignal("FolkStud"):Connect(tapGuard)
	end
	if g.Name == "WH_WeaponHud" then
		task.spawn(function()
			local ws = g:WaitForChild("WeaponSlot", 10)
			if ws and ws:IsA("GuiObject") then
				ws:GetPropertyChangedSignal("Visible"):Connect(queuePaint) -- key 2 or 3
				queuePaint()
			end
		end)
	end
end
for _, g in playerGui:GetChildren() do
	watchGui(g)
end
playerGui.ChildAdded:Connect(function(g)
	watchGui(g)
	tapGuard()
end)
playerGui.ChildRemoved:Connect(function(g)
	watched[g] = nil
	tapGuard()
end)

----------------------------------------------------------------------------------------------------
-- Wiring
----------------------------------------------------------------------------------------------------
local function layout()
	local k = Device.hudScale()
	if look then -- (A, 2026-12-22) a phone's hotbar scale (HUD: HeistHud's HotbarScale), as the tool and weapon slots
		local hs = hud and hud:GetAttribute("HotbarScale")
		if typeof(hs) == "number" and hs > 0 and Device.input() == "touch" and Device.compact() then
			k = hs
		end
		look.scale(k)
	end
	fit.Scale = k
end

if lentUntil() == nil then
	lendTotal = SECONDS
end
player:GetAttributeChangedSignal("LentUntil"):Connect(function()
	local u = lentUntil()
	if u then
		lendTotal = math.max(1, u - workspace:GetServerTimeNow()) -- (the server's SECONDS, or a Studio test's)
	end
	queuePaint()
end)
for _, name in { "MaxToolSlot", "MaxToolCredit", "LentTool", "OwnTool", "Tool", "WeaponOut", "InMenu", "InCutscene", "ReviveCard", "ResultsOpen", "InRackView" } do -- (B, 2026-12-18, RackV2) + the rack viewer, as InMenu
	player:GetAttributeChangedSignal(name):Connect(queuePaint)
end
;(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any).Changed:Connect(queuePaint) -- (A, 2026-12-15) the slots may show now
if hud then
	hud:GetPropertyChangedSignal("Enabled"):Connect(queuePaint)
	PhoneHud.onCovered(hud, queuePaint) -- (A, 2026-12-22)
	hud:GetAttributeChangedSignal("PiggySlot"):Connect(queuePaint) -- (A, 2026-12-13) key 3 or 4
	hud:GetAttributeChangedSignal("HotbarScale"):Connect(layout) -- (A, 2026-12-22)
end
if camera then
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
end
Device.Changed:Connect(function()
	layout()
	tapGuard()
	queuePaint()
end)

task.spawn(function()
	local shopRemote = remotes:WaitForChild("RobuxShop", 30)
	if shopRemote and shopRemote:IsA("RemoteEvent") then
		shopRemote.OnClientEvent:Connect(function(kind: unknown, data: unknown)
			if kind == "Prices" and typeof(data) == "table" then
				setPrice((data :: any)[KEY])
			end
		end)
	end
end)
task.spawn(function()
	local item = ShopConfig.ByKey and ShopConfig.ByKey[KEY]
	local id = item and item.Id
	if typeof(id) == "number" and id > 0 then
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(id, Enum.InfoType.Product)
		end)
		if ok and typeof(info) == "table" and price == nil then
			setPrice((info :: any).PriceInRobux)
		end
	end
end)

gui.Parent = playerGui
layout()
tapGuard()
paint()

-- the time left, while a MAX TOOL is on
task.spawn(function()
	while true do
		task.wait(0.25)
		if lentUntil() ~= nil then
			paint()
		end
	end
end)
