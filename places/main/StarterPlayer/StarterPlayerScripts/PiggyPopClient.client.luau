--!strict
-- PiggyPopClient (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot; user: "aggiungi un altro slot a robux, slot 3,
-- il guanto va al 4 ... che lanci sulla pila di cash che ti fa prendere nell area in cui esplode tutte le banconote";
-- PIGGY POP, idea, price, hotbar and mockups approved 2026-12-13: "Sì, procedi"). The PIGGY POP's slot, aim, throw and pop.
--   * The slot (PlayerGui.WH_PiggyPop.Slot) shows while the server's player attribute PiggySlot is true
--     (ServerScriptService/Systems/PiggyPopShop: a running heist, the tutorial done), not in a menu or a cutscene. HeistHud's
--     attribute PiggySlot says so; WeaponController places it after the weapon slot and before the MAX TOOL slot, and the
--     keys follow the position (key 2 without a weapon, 3 with one; MaxToolClient's MAX slot moves one key on).
--   * Look (the mockup): the tool slot's box in pink with the piggy turning in it. To buy: a green ribbon with Roblox's
--     price (never typed) and "PIGGY". Saved: a gold ribbon "xN", "READY!" and a pink glow. In hand: the gold outline (slot
--     1's turns black). After a throw: a dark veil for PiggyPopShop.GAP seconds.
--   * Controls: the slot's key or a tap puts the piggy in hand (with none saved it opens the purchase, and the piggy comes
--     to the hand once it arrives); then the use button (click / E / R2 / the touch pad's GRAB / a tap on the world) throws
--     it; key 1, the tool slot or drawing the weapon puts it away without throwing. While it is in hand the client-only
--     player attribute PiggyArmed is set: ToolController puts the tool away and MountainGrab takes no grab.
--   * Aim: a gold ring of the burst's radius on the pile where it would land; red when the aim is not on the pile (a throw
--     there is refused here and nothing is spent).
--   * Everyone sees every throw (Remotes.PiggyPop "Throw" / "Pop"): the spin in the air, the squash on landing, the gold
--     vortex swallowing bills while it inflates, then the POP (magenta shock ring, orange-gold flash, confetti, coins). The
--     thrower's own flight starts at the click (the server's "Throw" for it is skipped); the haul flies through GrabFx.
--   * Model: ReplicatedStorage/Assets/PiggyPop (Blender source: weekend-heist assets/props/PiggyPop), else a Parts stand-in.
--   * Sounds: Pro Sound Effects (Creator Store) and the game's own coin cascade, each play at a random pitch (Feedback).
--   The server decides everything; nothing here grants anything.
--   * (B, 2026-12-19, phone UI; user: "One R$ slot, after 60 s", "Two taps on phones") On a phone (touch + compact screen)
--     this slot hides: WeaponController's R$ slot (WH_RobuxSlot) stands for it and for the MAX TOOL's, and its picker
--     shows this item from the gui's attributes PhoneShow / PhoneTitle / PhoneTag / PhoneRobux / PhoneOff / PhoneLit /
--     PhoneTimer / PhoneSaved; a tap on the item fires the gui's BindableEvent PhonePress: the same press() (buy, in hand,
--     away). There the offer waits for PromptGate.phoneSlotsOk() (the first earnings in this heist + 60 s); saved ones show.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local MarketplaceService = game:GetService("MarketplaceService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local HandRig = require(script.Parent:WaitForChild("ToolController"):WaitForChild("HandRig")) :: any
local HandGrips = require(script.Parent:WaitForChild("ToolController"):WaitForChild("HandGrips")) :: any

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local hud = playerGui:WaitForChild("HeistHud", 30) :: ScreenGui?
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge) :: Instance
local camera = workspace.CurrentCamera
local mountain = workspace:WaitForChild("Casino"):WaitForChild("Vault"):WaitForChild("Mountain")

local KEY = "PiggyPop" -- the RobuxShopConfig item
-- Systems/PiggyPopShop's numbers (keep in step)
local RADIUS = 10
local REACH = 40
local SPEED = 55
local GAP = 2

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local GREEN = Color3.fromHex("2BB24C")
local GOLD = Color3.fromHex("FFC21A")
local BLACK = Color3.new(0, 0, 0)
local PINK = Color3.fromHex("FF4FA3")
local HOT = Color3.fromHex("FF2E93") -- the pop's shock ring
local MAGENTA = Color3.fromHex("C21E8C")
local FLASH = Color3.fromHex("FF9F1A") -- orange-gold (never pale yellow: the cleared floor is pale yellow)
local BILL = Color3.fromHex("2EE06A")
local RING_EDGE = Color3.fromHex("1A0A2E")
local RED = Color3.fromHex("E8343A")
local ROBUX_ICON = "rbxasset://textures/ui/common/robux.png"
local SPARKS = "rbxasset://textures/particles/sparkles_main.dds"
local HAND_SLEEVE = Color3.fromRGB(34, 32, 42) -- ToolController's

-- licensed sounds (vault note "Weekend Heist - Sound Design"; licensed-audio rule)
local SND_THROW = "rbxassetid://9120972444" -- PSE whoosh (the game's swing whoosh)
local SND_LAND = "rbxassetid://9113480917" -- PSE thud (EventController's)
local SND_SWALLOW = "rbxassetid://9125805579" -- PSE rising whoosh (EndingConfig's)
local SND_POP = "rbxassetid://9113263649" -- PSE Balloon Pop 3 (SFX), Creator Store
local SND_COINS = "rbxassetid://95449607399192" -- the game's CoinCascade (the user's upload)

local WORLD_SCALE = 1.4 -- the thrown piggy (the model is about 1.9 studs long)
local VIEW_SCALE = 0.36 -- in the hand

----------------------------------------------------------------------------------------------------
-- The piggy model: ReplicatedStorage/Assets/PiggyPop (the Blender model), or a simple stand-in of Parts
----------------------------------------------------------------------------------------------------
local function quiet(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
end

local function part(name: string, size: Vector3, color: Color3, parent: Instance, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	quiet(p)
	p.Parent = parent
	return p
end

local function standIn(): Model
	local m = Instance.new("Model")
	m.Name = "PiggyPop"
	local body = part("Body", Vector3.new(1.15, 1.05, 1.5), PINK, m)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = body
	local at = body.CFrame
	local snout = part("Snout", Vector3.new(0.16, 0.46, 0.46), Color3.fromHex("FF7FBE"), m, Enum.PartType.Cylinder)
	snout.CFrame = at * CFrame.new(0, -0.05, -0.75) * CFrame.Angles(0, math.rad(90), 0)
	local mask = part("Mask", Vector3.new(1.02, 0.2, 0.5), Color3.fromHex("1C1030"), m)
	mask.CFrame = at * CFrame.new(0, 0.2, -0.5)
	for _, x in { -0.3, 0.3 } do
		local ear = part("Ear", Vector3.new(0.12, 0.3, 0.26), Color3.fromHex("FF7FBE"), m, Enum.PartType.Wedge)
		ear.CFrame = at * CFrame.new(x, 0.55, -0.3) * CFrame.Angles(0, math.rad(180), 0)
		for _, z in { -0.4, 0.4 } do
			local leg = part("Leg", Vector3.new(0.3, 0.24, 0.24), Color3.fromHex("D63F88"), m, Enum.PartType.Cylinder)
			leg.CFrame = at * CFrame.new(x, -0.52, z) * CFrame.Angles(0, 0, math.rad(90))
		end
	end
	local coin = part("Coin", Vector3.new(0.08, 0.42, 0.42), GOLD, m, Enum.PartType.Cylinder)
	coin.CFrame = at * CFrame.new(0, 0.62, 0.1) * CFrame.Angles(0, math.rad(90), 0)
	m.PrimaryPart = body
	return m
end

local function newPiggy(scale: number): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local source = assets and assets:FindFirstChild("PiggyPop")
	local m: Model
	if source and source:IsA("Model") then
		m = source:Clone()
	else
		m = standIn()
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			quiet(d)
		end
	end
	if scale ~= 1 then
		m:ScaleTo(m:GetScale() * scale)
	end
	return m
end

----------------------------------------------------------------------------------------------------
-- Sounds
----------------------------------------------------------------------------------------------------
-- the own sounds: Feedback's pooled voices (random pitch); someone else's: a 3D sound where it happens
local function playAt(id: string, volume: number, where: Vector3?, own: boolean)
	if own or not where then
		Feedback.playId(id, volume)
		return
	end
	local holder = Instance.new("Part")
	holder.Name = "WH_PiggySound"
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	quiet(holder)
	holder.CFrame = CFrame.new(where)
	holder.Parent = workspace
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = 0.92 + math.random() * 0.16 -- (the random-pitch rule)
	s.RollOffMaxDistance = 140
	s.RollOffMinDistance = 12
	s.Parent = holder
	s:Play()
	Debris:AddItem(holder, 4)
end

----------------------------------------------------------------------------------------------------
-- The slot (the mockup OKed 2026-12-13; built like MaxToolClient's)
----------------------------------------------------------------------------------------------------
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

local gui = Instance.new("ScreenGui")
gui.Name = "WH_PiggyPop"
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
	f.ZIndex = 3
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 16)
	c.Parent = f
	local s = stroke(f, 4, true)
	s.Name = "Outline"
	s.Color = GOLD
	box = f
end
box.Name = "Box"
box.Parent = stage
for _, d in box:GetChildren() do
	if d:IsA("ViewportFrame") or d:IsA("ImageLabel") or d:IsA("TextLabel") then
		d:Destroy() -- (the tool slot's own preview and labels, if the copy carried them)
	end
end
-- lihfolk-ignore: findfirstchild-chain (checked for nil on the next line)
local outline = box:FindFirstChild("Outline") :: UIStroke?
if not outline then
	local s = stroke(box, 4, true)
	s.Name = "Outline"
	s.Color = GOLD
	outline = s
end
local LIT_COLOR = (outline :: UIStroke).Color
local LIT_THICKNESS = (outline :: UIStroke).Thickness

-- lihfolk-ignore: findfirstchild-chain (checked for nil on the next line)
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
fillFrame.BackgroundColor3 = PINK
fillFrame.BackgroundTransparency = 0
for _, g in fillFrame:GetChildren() do
	if g:IsA("UIGradient") then
		g:Destroy()
	end
end
local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new(Color3.fromHex("FF8CC6"), Color3.fromHex("E0307F"))
gradient.Rotation = 90
gradient.Parent = fillFrame

local veil = Instance.new("Frame")
veil.Name = "Veil"
veil.BackgroundColor3 = BLACK
veil.BackgroundTransparency = 0.45
veil.BorderSizePixel = 0
veil.Size = UDim2.fromScale(1, 0)
veil.ZIndex = 7
veil.Visible = false
veil.Parent = box

-- the piggy, turning slowly in the slot
local view = Instance.new("ViewportFrame")
view.Name = "Icon"
view.BackgroundTransparency = 1
view.AnchorPoint = Vector2.new(0.5, 0.5)
view.Position = UDim2.fromScale(0.5, 0.47)
view.Size = UDim2.fromOffset(86, 86)
view.ZIndex = 5
view.Ambient = Color3.fromRGB(200, 190, 210)
view.LightColor = Color3.new(1, 1, 1)
view.LightDirection = Vector3.new(-0.4, -1, -0.6)
view.Parent = stage
local viewCam = Instance.new("Camera")
viewCam.FieldOfView = 30
viewCam.Parent = view
view.CurrentCamera = viewCam
local iconPiggy: Model? = nil
local function buildIcon()
	if iconPiggy then
		iconPiggy:Destroy()
	end
	local m = newPiggy(1)
	m:PivotTo(CFrame.new())
	m.Parent = view
	iconPiggy = m
	local _, size = m:GetBoundingBox()
	local d = size.Magnitude / (2 * math.tan(math.rad(viewCam.FieldOfView / 2))) * 1.02
	viewCam.CFrame = CFrame.lookAt(Vector3.new(0, size.Y * 0.35, -d), Vector3.new(0, -size.Y * 0.04, 0))
end
buildIcon()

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

local sub = label("Sub", "PIGGY", 17, stage)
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
-- phone too (no R$ slot), its first tap there asks BUY? for ASK_TIME s, and the slot has the new look everywhere (no pink
-- plate behind the pink piggy; the piggy a little bigger, breaking out of the top)
local PhoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
local ASK_TIME = 3
local askUntil = -math.huge
local look: any = nil
if PhoneHud.On then
	look = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxSlotLook")) :: any).dress({
		Stage = stage, Fill = fillFrame, Gradient = gradient, Icon = view, IconSize = 165, IconAt = Vector2.new(1, -14), -- (the model fills about half of the view)
		Rib = ribbon, Robux = robux, Text = ribText, Sub = sub, Key = keyBadge,
	})
	view.Ambient = Color3.fromRGB(255, 235, 250) -- a lighter pink on the dark plate, lit from the camera's side
	view.LightDirection = Vector3.new(0.3, -0.7, 1)
end

----------------------------------------------------------------------------------------------------
-- State
----------------------------------------------------------------------------------------------------
local armed = false
local lastThrowAt = -math.huge
local buyAskedAt = -math.huge
local price: number? = nil
local lit = false
local toolOutline: UIStroke? = nil

local function inMenu(): boolean
	-- (B, 2026-12-18, RackV2) + the rack viewer (InRackView: set only by StarterPlayerScripts/RackViewer, never with RackV2 off)
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true or player:GetAttribute("InRackView") == true
end

local function credits(): number
	local c = player:GetAttribute("PiggyCredit")
	return if typeof(c) == "number" then c else 0
end

local weaponSlot: GuiObject? = nil
local function weaponSlotShown(): boolean
	if not weaponSlot or not weaponSlot.Parent then
		local wg = playerGui:FindFirstChild("WH_WeaponHud")
		local ws = wg and wg:FindFirstChild("WeaponSlot")
		weaponSlot = if ws and ws:IsA("GuiObject") then ws else nil
	end
	return weaponSlot ~= nil and weaponSlot.Visible
end

-- keys follow the position: the slot after the tool and the weapon
local function slotAction(): string
	return if weaponSlotShown() then "Slot3" else "Slot2"
end

local function remote(name: string): RemoteEvent?
	local r = remotes:FindFirstChild(name)
	return if r and r:IsA("RemoteEvent") then r else nil
end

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

local shown = false
-- (B, 2026-12-19, phone UI) a phone: the R$ slot stands for this one and its own timing holds the offer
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
	local show = player:GetAttribute("PiggySlot") == true and not inMenu() and (hud == nil or hud.Enabled)
		and (credits() > 0 or slotsOpen()) -- (B, 2026-12-19, phone UI) slotsOpen: PromptGate.slotsOk, a phone's phoneSlotsOk
	local covered = (player:GetAttribute("ReviveCard") == true or player:GetAttribute("ResultsOpen") == true or PhoneHud.covered(hud)) -- (A, 2026-12-22) + under an open window
		and (Device.compact() or Device.input() == "touch")
	gui.Enabled = show and not covered
	local phone = phoneMode() -- (B, 2026-12-19, phone UI) the R$ slot (WeaponController) stands for this one on a phone
	slot.Visible = show and not phone
	shown = show
	if hud and hud:GetAttribute("PiggySlot") ~= (if show then true else nil) then
		hud:SetAttribute("PiggySlot", if show then true else nil) -- WeaponController re-lays the hotbar
	end
	Device.badge(keyBadge, slotAction())

	local n = credits()
	if n > 0 then
		ribbon.BackgroundColor3 = GOLD
		setRibbonText("x" .. tostring(n), false)
		sub.Text = if armed then "THROW!" else "READY!"
	else
		ribbon.BackgroundColor3 = GREEN
		if price then
			setRibbonText(tostring(price), true)
		else
			setRibbonText("BUY", false)
		end
		sub.Text = "PIGGY"
	end
	if look then -- (A, 2026-12-22) the new look's words
		if n > 0 then
			look.set("x" .. tostring(n), false, "own", if armed then "THROW!" else "READY!")
		elseif os.clock() < askUntil then
			look.set("BUY?", false, "ask", "")
		else
			look.set(if price then tostring(price) else "BUY", price ~= nil, "price", "")
		end
	end

	local o = outline :: UIStroke
	local nowLit = armed and show
	if nowLit then
		o.Color = LIT_COLOR
		o.Thickness = LIT_THICKNESS
	elseif n > 0 then
		o.Color = PINK -- the pink glow of a saved one (pulsed in the loop below)
		o.Thickness = LIT_THICKNESS
	else
		o.Color = BLACK
		o.Thickness = LIT_THICKNESS
	end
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
	local tag, buy = "BUY", not armed and n <= 0 -- (B, 2026-12-19, phone UI review) a press that buys is green with the Robux icon even before Roblox's price arrives
	if armed then
		tag = "PUT AWAY"
	elseif n > 0 then
		tag = "READY"
	elseif price then
		tag, buy = tostring(price), true
	end
	gui:SetAttribute("PhoneShow", show and phone)
	gui:SetAttribute("PhoneTitle", if n > 0 then "PIGGY x" .. tostring(n) else "PIGGY POP")
	gui:SetAttribute("PhoneTag", tag)
	gui:SetAttribute("PhoneRobux", buy)
	gui:SetAttribute("PhoneOff", n > 0 and not armed and os.clock() - lastThrowAt < GAP) -- the cooldown after a throw (kept fresh below); (B, 2026-12-19, phone UI review) grey only while a press would just nudge: a buy or PUT AWAY still acts
	gui:SetAttribute("PhoneLit", nowLit)
	gui:SetAttribute("PhoneTimer", "")
	gui:SetAttribute("PhoneSaved", n)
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

----------------------------------------------------------------------------------------------------
-- In hand: the right hand holding the piggy, palm up
----------------------------------------------------------------------------------------------------
local handRig: any = nil
local handPiggy: Model? = nil
local tossAt = -math.huge -- the throw's hand flick (local time)
local HAND_PALM = CFrame.new(0.62, -0.78, -1.45) * CFrame.Angles(math.rad(-12), math.rad(18), 0) * CFrame.Angles(0, 0, math.pi)
local PIGGY_ON_PALM = CFrame.new(0.62, -0.6, -1.5) * CFrame.Angles(math.rad(8), math.rad(200), math.rad(-6))
local ELBOW = (HandGrips.Elbow :: Vector3?) or Vector3.new(1.5, -1.65, -0.3)

local function clearHand()
	if handRig then
		HandRig.destroy(handRig)
		handRig = nil
	end
	if handPiggy then
		handPiggy:Destroy()
		handPiggy = nil
	end
end

local function buildHand()
	clearHand()
	local ok, rig = pcall(HandRig.new, 1, camera, HandGrips.ToolBoost)
	if ok and rig then
		handRig = rig
		pcall(HandRig.setColors, rig, HandRig.skinOf(player.Character), HAND_SLEEVE)
	end
	local m = newPiggy(VIEW_SCALE)
	m.Name = "WH_ToolViewPiggy" -- ViewOutline outlines it as the tools in hand
	m.Parent = camera
	handPiggy = m
end

----------------------------------------------------------------------------------------------------
-- Arm / put away
----------------------------------------------------------------------------------------------------
local ring: Part? = nil
local ringIn: CylinderHandleAdornment? = nil
local ringEdge: CylinderHandleAdornment? = nil
local function hideRing()
	if ring then
		ring.Parent = nil
	end
end

local function setArmed(on: boolean)
	if armed == on then
		return
	end
	armed = on
	player:SetAttribute("PiggyArmed", if on then true else nil) -- (client-only) ToolController / MountainGrab stand aside
	if on then
		buildHand()
	else
		clearHand()
		hideRing()
	end
	queuePaint()
end

local function alive(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and player:GetAttribute("Downed") ~= true
end

local function arm()
	if not shown or not gui.Enabled or inMenu() or not alive() or credits() <= 0 then
		return
	end
	if os.clock() - lastThrowAt < GAP then
		Feedback.cooldownNudge()
		return
	end
	if player:GetAttribute("WeaponOut") == true then
		local r = remote("WeaponUse")
		if r then
			r:FireServer("Holster") -- the weapon goes away (WeaponController's own message)
		end
	end
	Feedback.play("ToolSwitch")
	setArmed(true)
end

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
	if armed then
		setArmed(false)
	elseif credits() > 0 then
		arm()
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
			buyAskedAt = t
			r:FireServer("Buy", KEY) -- the server checks the heist rules before Roblox's window opens
			;(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any).purchaseBegin() -- (A, 2026-12-15) no automatic pop-up over Roblox's prompt
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Flights and pops (everyone's)
----------------------------------------------------------------------------------------------------
type Flight = {
	Model: Model,
	From: Vector3,
	To: Vector3,
	Time: number,
	Start: number,
	Landed: number?,
	Own: boolean,
	Popped: boolean,
	Spin: Vector3,
	Swirl: { { Part: BasePart, A: number, R: number, H: number } },
	Vortex: CylinderHandleAdornment?,
	Anchor: Part?,
}
local flights: { [Player]: Flight } = {}

local function fxAnchor(at: Vector3): Part
	local a = Instance.new("Part")
	a.Name = "WH_PiggyFx"
	a.Transparency = 1
	a.Size = Vector3.new(0.2, 0.2, 0.2)
	quiet(a)
	a.CFrame = CFrame.new(at)
	a.Parent = workspace
	return a
end

local function cleanFlight(f: Flight)
	f.Model:Destroy()
	for _, s in f.Swirl do
		s.Part:Destroy()
	end
	f.Swirl = {}
	if f.Anchor then
		f.Anchor:Destroy()
		f.Anchor = nil
	end
end

local function startFlight(thrower: Player, from: Vector3, to: Vector3, time: number, own: boolean)
	local old = flights[thrower]
	if old then
		cleanFlight(old)
	end
	local m = newPiggy(WORLD_SCALE)
	m.Name = "WH_PiggyFlight"
	m:PivotTo(CFrame.new(from))
	m.Parent = workspace
	-- lihfolk-ignore: paid-random-no-policy (the random numbers are only the spin axis and confetti; the PIGGY POP takes every item in the radius, nothing is drawn by chance)
	local axis = Vector3.new(math.random() - 0.5, 0.25, math.random() - 0.5)
	flights[thrower] = {
		Model = m, From = from, To = to, Time = math.max(0.2, time), Start = os.clock(), Landed = nil, Own = own,
		Popped = false, Spin = if axis.Magnitude > 0.01 then axis.Unit else Vector3.xAxis, Swirl = {},
	}
	playAt(SND_THROW, 0.45, from, own)
end

-- confetti, coins and bills flung out of the pop (client parts, gone in about a second)
local function scatter(at: Vector3, count: number)
	local colors = { HOT, MAGENTA, PINK, FLASH, BILL, BILL, Color3.fromHex("8A3FFC") }
	local bits: { { P: BasePart, V: Vector3, R: Vector3 } } = {}
	for i = 1, count do
		local coin = i % 5 == 0
		local p = Instance.new("Part")
		p.Name = "WH_PiggyBit"
		if coin then
			p.Shape = Enum.PartType.Cylinder
			p.Size = Vector3.new(0.1, 0.45, 0.45)
			p.Color = GOLD
			p.Material = Enum.Material.Metal
		else
			p.Size = if i % 3 == 0 then Vector3.new(0.7, 0.04, 0.32) else Vector3.new(0.32, 0.04, 0.32)
			p.Color = if i % 3 == 0 then BILL else colors[math.random(1, #colors)]
			p.Material = Enum.Material.SmoothPlastic
		end
		quiet(p)
		p.CFrame = CFrame.new(at)
		p.Parent = workspace
		local dir = Vector3.new(math.random() - 0.5, 0.6 + math.random() * 0.8, math.random() - 0.5)
		table.insert(bits, { P = p, V = dir.Unit * (14 + math.random() * 16), R = Vector3.new(math.random() * 12, math.random() * 12, math.random() * 12) })
	end
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function(dt)
		local age = os.clock() - t0
		for _, b in bits do
			b.V += Vector3.new(0, -46 * dt, 0)
			b.V *= (1 - 1.4 * dt)
			b.P.CFrame = (b.P.CFrame + b.V * dt) * CFrame.Angles(b.R.X * dt, b.R.Y * dt, b.R.Z * dt)
			b.P.Transparency = math.clamp((age - 0.9) / 0.4, 0, 1)
		end
		if age > 1.35 then
			conn:Disconnect()
			for _, b in bits do
				b.P:Destroy()
			end
		end
	end)
end

local function popFx(at: Vector3, own: boolean, count: number)
	local reduced = Feedback.reduced()
	playAt(SND_POP, if count > 0 then 0.9 else 0.5, at, own)
	if own and count > 0 then
		Feedback.playId(SND_COINS, 0.4)
	end
	local anchor = fxAnchor(at)
	Debris:AddItem(anchor, 1.6)
	-- the shock ring (hot pink, the burst's radius) and the flash (orange-gold)
	local shock = Instance.new("CylinderHandleAdornment")
	shock.Adornee = anchor
	shock.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	shock.Height = 0.35
	shock.Radius = 1
	shock.InnerRadius = 0.6
	shock.Color3 = HOT
	shock.Transparency = 0.1
	shock.AlwaysOnTop = false
	shock.ZIndex = 1
	shock.Parent = anchor
	local endR = if count > 0 then RADIUS else RADIUS * 0.4
	TweenService:Create(shock, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Radius = endR, InnerRadius = endR - 0.9 }):Play()
	TweenService:Create(shock, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
	local flash = Instance.new("SphereHandleAdornment")
	flash.Adornee = anchor
	flash.Radius = 0.8
	flash.Color3 = FLASH
	flash.Transparency = 0.05
	flash.Parent = anchor
	TweenService:Create(flash, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Radius = if count > 0 then 3.6 else 1.6, Transparency = 1 }):Play()
	local att = Instance.new("Attachment")
	att.Parent = anchor
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = SPARKS
	sparks.Color = ColorSequence.new(FLASH, HOT)
	sparks.LightEmission = 0.6
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(0.4, 0.8)
	sparks.Speed = NumberRange.new(10, 22)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 3
	sparks.Enabled = false
	sparks.Parent = att
	sparks:Emit(if reduced then 10 else 34)
	if count > 0 then
		scatter(at, if reduced then 12 else 34)
	end
end

local function pop(thrower: Player, at: Vector3?, count: number)
	local f = flights[thrower]
	local where = at
	if f then
		where = f.Model:GetPivot().Position
		f.Popped = true
		flights[thrower] = nil
		local m = f.Model
		-- the last swell, then gone
		local s0 = m:GetScale()
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.Heartbeat:Connect(function()
			local u = (os.clock() - t0) / 0.06
			if u >= 1 or not m.Parent then
				conn:Disconnect()
				cleanFlight(f)
				return
			end
			m:ScaleTo(s0 * (1 + 0.08 * u))
		end)
	end
	if where then
		popFx(where, thrower == player, count)
	end
end

local function landFx(f: Flight)
	playAt(SND_LAND, 0.4, f.To, f.Own)
	task.delay(0.12, function()
		if not f.Popped then
			playAt(SND_SWALLOW, 0.32, f.To, f.Own)
		end
	end)
	-- the gold vortex and the bills it swallows
	local anchor = fxAnchor(f.To)
	f.Anchor = anchor
	local v = Instance.new("CylinderHandleAdornment")
	v.Adornee = anchor
	v.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	v.Height = 0.25
	v.Radius = 6
	v.InnerRadius = 5.4
	v.Color3 = FLASH
	v.Transparency = 0.25
	v.Parent = anchor
	f.Vortex = v
	local n = if Feedback.reduced() then 6 else 16
	for i = 1, n do
		local p = Instance.new("Part")
		p.Name = "WH_PiggySwirl"
		p.Size = Vector3.new(0.75, 0.05, 0.34)
		p.Color = BILL
		p.Material = Enum.Material.SmoothPlastic
		quiet(p)
		p.Parent = workspace
		table.insert(f.Swirl, { Part = p, A = i / n * math.pi * 2, R = 5 + math.random() * 3, H = math.random() * 1.5 })
	end
end

-- squash on landing, then the swallow: it swells to 1.35x (and wobbles there until the server's pop)
local POP_WAIT = 3 -- s: no "Pop" from the server by then (a lost message): it pops anyway
local function stepFlights(dt: number)
	local now = os.clock()
	for thrower, f in flights do
		local m = f.Model
		if not m.Parent then
			flights[thrower] = nil
			continue
		end
		local base = WORLD_SCALE
		if not f.Landed then
			local u = math.clamp((now - f.Start) / f.Time, 0, 1)
			local h = math.clamp((f.To - f.From).Magnitude * 0.22, 2, 9)
			local pos = f.From:Lerp(f.To, u) + Vector3.new(0, 4 * h * u * (1 - u), 0)
			local spin = CFrame.fromAxisAngle(f.Spin, (now - f.Start) / 0.6 * math.pi * 2)
			m:PivotTo(CFrame.new(pos) * spin)
			if u >= 1 then
				f.Landed = now
				landFx(f)
			end
		else
			local t = now - f.Landed
			local sx, sy = 1, 1
			if t < 0.15 then
				local k = math.sin(t / 0.15 * math.pi)
				sy, sx = 1 - 0.25 * k, 1 + 0.15 * k
			else
				local g = math.clamp((t - 0.15) / 0.5, 0, 1)
				local swell = 1 + 0.35 * g + (if g >= 1 then 0.04 * math.sin(t * 38) else 0)
				sx, sy = swell, swell
			end
			-- the squash is drawn as a scale on the whole model (uniform), the height share by sinking it a little
			m:ScaleTo(base * (sx + sy) / 2)
			local flat = Vector3.new(f.To.X - f.From.X, 0, f.To.Z - f.From.Z)
			-- the snout (the model's LookVector) back toward the thrower: the masked face shows while it swallows
			local face = if flat.Magnitude > 0.01 then CFrame.lookAt(f.To, f.To - flat.Unit) else CFrame.new(f.To)
			m:PivotTo(face * CFrame.new(0, 0.7 * base * sy, 0) * CFrame.Angles(0, math.sin(t * 9) * 0.25, 0))
			if f.Vortex then
				f.Vortex.CFrame = CFrame.Angles(math.rad(90), 0, t * 6)
				local r = math.max(1.2, 6 - t * 6)
				f.Vortex.Radius = r
				f.Vortex.InnerRadius = math.max(0, r - 0.6)
			end
			for _, s in f.Swirl do
				local life = math.clamp(t / 0.75, 0, 1)
				local r = s.R * (1 - life)
				local a = s.A + t * 7
				local p = f.To + Vector3.new(math.cos(a) * r, 0.4 + s.H * (1 - life), math.sin(a) * r)
				s.Part.CFrame = CFrame.lookAt(p, f.To) * CFrame.Angles(0, 0, a)
				s.Part.Transparency = if life >= 1 then 1 else 0
			end
			if t > POP_WAIT then
				pop(thrower, nil, 0)
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Aim and throw (own)
----------------------------------------------------------------------------------------------------
local pileRay = RaycastParams.new()
pileRay.FilterType = Enum.RaycastFilterType.Include
pileRay.FilterDescendantsInstances = { mountain }

local function eyeAim(): (Vector3?, Vector3)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local eye = if head and head:IsA("BasePart") then head.Position else nil
	return eye, camera.CFrame.LookVector
end

local function worldHit(eye: Vector3, aim: Vector3): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { camera }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(skip, p.Character)
		end
	end
	params.FilterDescendantsInstances = skip
	return workspace:Raycast(eye, aim * REACH, params)
end

local function ensureRing(): Part
	if ring then
		return ring
	end
	local r = Instance.new("Part")
	r.Name = "WH_PiggyAim"
	r.Transparency = 1
	r.Size = Vector3.new(0.2, 0.2, 0.2)
	quiet(r)
	local edge = Instance.new("CylinderHandleAdornment")
	edge.Adornee = r
	edge.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	edge.Height = 0.12
	edge.Radius = RADIUS + 0.25
	edge.InnerRadius = RADIUS - 0.95
	edge.Color3 = RING_EDGE
	edge.Transparency = 0.35
	edge.AlwaysOnTop = true
	edge.ZIndex = 0
	edge.Parent = r
	local inner = Instance.new("CylinderHandleAdornment")
	inner.Adornee = r
	inner.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	inner.Height = 0.16
	inner.Radius = RADIUS
	inner.InnerRadius = RADIUS - 0.7
	inner.Color3 = GOLD
	inner.Transparency = 0.1
	inner.AlwaysOnTop = true
	inner.ZIndex = 1
	inner.Parent = r
	ring, ringIn, ringEdge = r, inner, edge
	return r
end

local function aimPoint(): (Vector3?, boolean)
	local eye, aim = eyeAim()
	if not eye then
		return nil, false
	end
	local hit = workspace:Raycast(eye, aim * REACH, pileRay)
	if hit then
		return hit.Position, true
	end
	local any = worldHit(eye, aim)
	return if any then any.Position else nil, false
end

local function stepAim(now: number)
	local at, onPile = aimPoint()
	if not at then
		hideRing()
		return
	end
	local r = ensureRing()
	r.CFrame = CFrame.new(at + Vector3.new(0, 0.1, 0))
	r.Parent = camera
	local breathe = 1 + 0.03 * math.sin(now * 5)
	if ringIn and ringEdge then
		ringIn.Color3 = if onPile then GOLD else RED
		ringIn.Radius = RADIUS * breathe
		ringIn.InnerRadius = RADIUS * breathe - 0.7
		ringEdge.Radius = RADIUS * breathe + 0.25
		ringEdge.InnerRadius = RADIUS * breathe - 0.95
	end
end

local function stepHand(now: number, dt: number)
	if not handPiggy then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local moving = humanoid and humanoid.MoveDirection.Magnitude > 0.1
	local bob = if moving then CFrame.new(math.sin(now * 9) * 0.03, math.abs(math.cos(now * 9)) * 0.035, 0) else CFrame.new(0, math.sin(now * 1.6) * 0.012, 0)
	-- the throw's flick: forward and up, open hand
	local u = (now - tossAt) / 0.22
	local flick = CFrame.new()
	local pose = HandRig.Poses.Cup
	if u >= 0 and u < 1 then
		local k = math.sin(u * math.pi)
		flick = CFrame.new(0, 0.25 * k, -0.45 * k) * CFrame.Angles(math.rad(-35) * k, 0, 0)
		pose = HandRig.Poses.Toss
	end
	local palm = camera.CFrame * bob * flick * HAND_PALM
	if handRig then
		HandRig.update(handRig, palm, pose, (camera.CFrame * CFrame.new(ELBOW)).Position, dt, 26, 1.5)
	end
	local wobble = CFrame.Angles(0, math.sin(now * 2.2) * 0.12, math.sin(now * 3.1) * 0.05)
	handPiggy:PivotTo(camera.CFrame * bob * flick * PIGGY_ON_PALM * wobble)
end

local function throwNow()
	if not armed then
		return
	end
	local now = os.clock()
	if now - lastThrowAt < GAP then
		Feedback.cooldownNudge()
		return
	end
	local eye, aim = eyeAim()
	if not eye then
		return
	end
	local hit = workspace:Raycast(eye, aim * REACH, pileRay)
	if not hit then
		Feedback.tag("AIM AT THE CASH PILE", Feedback.Colors.Bad, "Refuse")
		return
	end
	local r = remote("PiggyPop")
	if not r then
		return
	end
	r:FireServer("Throw", eye, aim)
	lastThrowAt = now
	tossAt = now
	local from = eye + aim * 1.5 + Vector3.new(0, -0.6, 0)
	local flight = math.clamp((hit.Position - from).Magnitude / SPEED, 0.25, 1.2)
	local handAt = if handPiggy then handPiggy:GetPivot().Position else from
	startFlight(player, handAt, hit.Position, flight, true)
	if handPiggy then
		handPiggy:Destroy()
		handPiggy = nil
	end
	hideRing()
	task.delay(0.24, function()
		if armed and lastThrowAt == now then
			setArmed(false) -- the tool comes back (ToolController)
		end
	end)
	queuePaint()
end

----------------------------------------------------------------------------------------------------
-- Inputs
----------------------------------------------------------------------------------------------------
tap.Activated:Connect(press)
-- (B, 2026-12-19, phone UI) the R$ slot's picker (WeaponController) presses this item on a phone: the same press
do
	local phonePress = Instance.new("BindableEvent")
	phonePress.Name = "PhonePress"
	phonePress.Parent = gui
	phonePress.Event:Connect(function()
		if phoneMode() then
			press()
		end
	end)
end
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if slot.Visible and gui.Enabled and not inMenu() and Device.isKey(slotAction(), input.KeyCode) then
		press()
	elseif armed and Device.is("Use", input) then
		throwNow()
	elseif armed and Device.isKey("Slot1", input.KeyCode) then
		setArmed(false)
	end
end)
Device.on("Use", function(down: boolean)
	if down and armed then
		throwNow()
	end
end)
Device.on("Slot1", function(down: boolean)
	if down and armed then
		setArmed(false)
	end
end)
UserInputService.TouchTapInWorld:Connect(function(_position, processedByUI)
	if not processedByUI and armed then
		throwNow()
	end
end)

-- (the weapon slot's rule) on a phone / touch screen the slot takes no taps while a window is open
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

local lastCredit = credits()
player:GetAttributeChangedSignal("PiggyCredit"):Connect(function()
	local n = credits()
	if n > lastCredit and os.clock() - buyAskedAt < 180 then
		buyAskedAt = -math.huge
		task.defer(arm) -- (the mockup) bought from the slot: the piggy comes to the hand
	end
	lastCredit = n
	if n <= 0 and armed and os.clock() - lastThrowAt > GAP then
		setArmed(false)
	end
	queuePaint()
end)
-- what puts it away: the weapon drawn, another tool in hand, a menu, a cutscene, a knock-out, the slot gone
for _, name in { "WeaponOut", "Tool", "InMenu", "InCutscene", "Downed", "PiggySlot", "InLobby", "InRackView" } do -- (B, 2026-12-18, RackV2) + the rack viewer, as InMenu
	player:GetAttributeChangedSignal(name):Connect(function()
		if armed then
			local v = player:GetAttribute(name)
			if (name == "WeaponOut" and v == true) or name == "Tool" or ((name == "InMenu" or name == "InCutscene" or name == "Downed" or name == "InRackView") and v == true)
				or (name == "PiggySlot" and v ~= true) or (name == "InLobby" and v == true) then
				setArmed(false)
			end
		end
		queuePaint()
	end)
end
for _, name in { "ReviveCard", "ResultsOpen" } do
	player:GetAttributeChangedSignal(name):Connect(queuePaint)
end
;(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate")) :: any).Changed:Connect(queuePaint) -- (A, 2026-12-15) the slots may show now
player.CharacterRemoving:Connect(function()
	setArmed(false)
end)
if hud then
	hud:GetPropertyChangedSignal("Enabled"):Connect(queuePaint)
	PhoneHud.onCovered(hud, queuePaint) -- (A, 2026-12-22)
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

-- the piggy model may arrive after this script (ReplicatedStorage/Assets/PiggyPop)
task.spawn(function()
	local assets = ReplicatedStorage:WaitForChild("Assets", 30)
	if assets and not assets:FindFirstChild("PiggyPop") then
		if assets:WaitForChild("PiggyPop", 60) then
			buildIcon()
		end
	end
end)

task.spawn(function()
	local shopRemote = remotes:WaitForChild("RobuxShop", 30)
	if shopRemote and shopRemote:IsA("RemoteEvent") then
		shopRemote.OnClientEvent:Connect(function(kind: unknown, data: unknown)
			if kind == "Prices" and typeof(data) == "table" then
				local v = (data :: any)[KEY]
				if typeof(v) == "number" and v > 0 then
					price = v
					queuePaint()
				end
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
			local v = (info :: any).PriceInRobux
			if typeof(v) == "number" and v > 0 then
				price = v
				queuePaint()
			end
		end
	end
end)

task.spawn(function()
	local r = remotes:WaitForChild("PiggyPop", math.huge) :: RemoteEvent
	r.OnClientEvent:Connect(function(kind: unknown, a: unknown, b: unknown)
		if kind == "Throw" and typeof(a) == "Instance" and a:IsA("Player") and typeof(b) == "table" then
			if a == player and flights[player] and flights[player].Own then
				return -- the own flight started at the click
			end
			local d = b :: any
			if typeof(d.From) == "Vector3" and typeof(d.To) == "Vector3" and typeof(d.Time) == "number" then
				startFlight(a, d.From, d.To, d.Time, a == player)
			end
		elseif kind == "Pop" and typeof(a) == "Instance" and a:IsA("Player") and typeof(b) == "table" then
			local d = b :: any
			pop(a, if typeof(d.At) == "Vector3" then d.At else nil, if typeof(d.Count) == "number" then d.Count else 0)
		elseif kind == "Refused" and typeof(a) == "string" then
			Feedback.tag(string.upper(a), Feedback.Colors.Bad, "Refuse")
			local f = flights[player]
			if f and f.Own and not f.Landed then
				flights[player] = nil
				cleanFlight(f) -- nothing was spent: the piggy is still saved
				lastThrowAt = -math.huge
				queuePaint()
			end
		end
	end)
end)

gui.Parent = playerGui
layout()
tapGuard()
paint()

local iconSpin = 0
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	if armed then
		if not shown or inMenu() or not alive() then
			setArmed(false)
		else
			stepHand(now, dt)
			if handPiggy then
				stepAim(now)
			end
		end
	end
	if next(flights) ~= nil then
		stepFlights(dt)
	end
	if shown and not slot.Visible then -- (B, 2026-12-19, phone UI) the R$ picker's item greys during the cooldown after a throw
		local off = credits() > 0 and not armed and now - lastThrowAt < GAP -- (B, 2026-12-19, phone UI review) as paint()
		if gui:GetAttribute("PhoneOff") ~= off then
			gui:SetAttribute("PhoneOff", off)
		end
	end
	if slot.Visible then
		-- the piggy turning in the slot, the pink glow of a saved one, the veil after a throw
		iconSpin += dt * (if credits() > 0 then 1.4 else 0.6)
		if iconPiggy then
			iconPiggy:PivotTo(CFrame.Angles(0, -0.5 + math.sin(iconSpin) * 0.45, 0)) -- the masked face to the viewer, three-quarters
		end
		local since = now - lastThrowAt
		if since < GAP then
			veil.Visible = true
			veil.Size = UDim2.fromScale(1, 1 - since / GAP)
		elseif veil.Visible then
			veil.Visible = false
		end
		local o = outline :: UIStroke
		if not armed and credits() > 0 then
			o.Transparency = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(now * 4))
		else
			o.Transparency = 0
		end
	end
end)
