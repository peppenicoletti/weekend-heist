--!strict
-- RackDisplay (Agent A, 2026-11-23, record A-2026-11-23-equip-armory-redesign). The EQUIPMENT (bags, tools) and ARMORY
-- racks as this player sees them, built from the preview the user approved ("Sì, costruisci", felt variant):
--   * plate colour = state: NEXT gold and pulsing, EQUIPPED lime, OWNED soft gold, the rest dark plum;
--   * NEXT: a warm spotlight from above, the item a little bigger, a brighter niche behind a tool. Every locked item is
--     a black silhouette that keeps turning (RackShop darkens it), backlit by the lit niches and the felt, with its gold
--     tag at the base (pad.LockTag, in the map: padlock + number). (2026-11-24, user: "mi piaceva ... vedere i tool e
--     zaini non ancora sbloccati in nero": the velvet cloths of the first build were replaced by the silhouettes.)
--   * floating labels: a NEXT card (name, stat, price pill: lime if affordable, grey if short), OWNED / EQUIPPED pills
--     (a locked item has its gold tag instead). They fade where the HUD is, and hide in menus and cutscenes;
--   * focus: only the pad the player looks at keeps its prompt enabled (pads are 3-4 studs apart, the prompts reach 9),
--     so the wrong neighbour is never bought. The rack prompts are Custom: a card at the bottom of the screen shows the
--     item, "now -> new", and the BUY / NEED / EQUIP button (E on PC, X on a gamepad, a tap on phone);
--   * the wall plaques (Map.EquipArmory.*.Progress, attribute Rack): "BAGS 1/8", "TOOLS 3/9", "WEAPONS 0/4" with pips.
--     They replace the HUD's TOOLS / BAGS / WEAPONS pill (RackShop's zone title is off).
-- The state comes from RackShop, which writes RackState, RackIndex, RackName, RackStat, RackStatIcon, RackPrice,
-- RackNote and RackHave on each pad Model (on this client only). Prices, order and buying stay on the server.
-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 3; user chose "Only the pick says BEST BUY") the NEXT card's
-- gold chip shows only on the rack holding the purchase Shared/Advisor recommends, and reads BEST BUY! with a crown;
-- the other racks' NEXT cards have no chip (their plate, spotlight and grown item stay).
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys; mockups approved 2026-12-15) Advisor.Pick is the BEST BUY of the
-- racks only now (a tool, bag or weapon; the upgrades have their own BEST UPGRADE), so one rack always holds it; its NEXT
-- card shows from anywhere, the weapon rack's too. A price pill the tokens do not pay yet fills with lime as they grow.
-- (B, 2026-12-04, record B-2026-12-04-shop-ui-focus; user: the tool and game-pass UIs overlapped, "in base all'item o
-- gamepass che sei piu vicino ti si apre la ui") the focused pad is offered to Shared/ShopFocus against the nearest
-- game-pass stand (PassSpotClient): when the stand is nearer, no rack prompt (so no prompt card) shows, and the floating
-- labels fade where the stand's card and bubble are.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any
local Advisor = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Advisor")) :: any
local ShopFocus = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopFocus")) :: any
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) :: any -- (B, 2026-12-19, readiness 1) the HUD's scale, for the prompt card over the hotbar
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no Bag rack (no bags any more); E at a pad opens
-- the rack viewer (StarterPlayerScripts/RackViewer), so the prompt card's button reads VIEW; while the viewer is open
-- (player attribute InRackView) the card and the floating labels stand down (the viewer has its own) and the rack keeps
-- the shop focus. Off (live today): all as before.
local RACK_V2 = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local casino = workspace:WaitForChild("Casino")
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local RACKS = {
	{ Folder = "ToolRack", Kind = "Tool", Title = "TOOLS", Color = Color3.fromRGB(47, 208, 255) },
	{ Folder = "BagRack", Kind = "Bag", Title = "BAGS", Color = Color3.fromRGB(255, 79, 210) },
	{ Folder = "ArmoryRack", Kind = "Weapon", Title = "WEAPONS", Color = Color3.fromRGB(255, 64, 64) },
}
if RACK_V2 then
	for i = #RACKS, 1, -1 do
		if RACKS[i].Kind == "Bag" then
			table.remove(RACKS, i)
		end
	end
end
local PLATE: { [string]: { any } } = {
	next = { Color3.fromRGB(255, 190, 40), Enum.Material.Neon },
	equipped = { Color3.fromRGB(70, 205, 45), Enum.Material.Neon },
	owned = { Color3.fromRGB(205, 165, 80), Enum.Material.Metal },
	teaser = { Color3.fromRGB(58, 24, 92), Enum.Material.SmoothPlastic },
	locked = { Color3.fromRGB(40, 16, 62), Enum.Material.SmoothPlastic },
}
local NEXT_GLOW = Color3.fromRGB(255, 232, 120)
-- (Agent A, 2026-12-24, record A-2026-12-24-rack-viewer-look) the item in the rack viewer (its pad's attribute RackFocus,
-- written by RackViewer on this client: its best yaw in degrees) swings slowly on that side instead of turning all the way
-- round, before a dark niche, without its gold tag (the viewer's panel has the padlock)
local VIEW_TURN, VIEW_SWING, VIEW_SWING_SPEED = 2.6, math.rad(22), 1.1
local NICHE_VIEW = Color3.fromRGB(44, 30, 62)
local NICHE_DIM, NICHE_NEXT = Color3.fromRGB(88, 64, 34), Color3.fromRGB(214, 166, 98)
local NEXT_SCALE = 1.2
local FOCUS_RANGE = 9 -- studs from the character to the item (the prompts reach 9 too)
local FOCUS_CONE = math.rad(28) -- how far off the centre of the view an item still counts as looked at
local FOCUS_NEAR = 4.5 -- looking elsewhere: the nearest pad within this still counts
local CARD_DISTANCE, PILL_DISTANCE = 70, 24
-- (A, 2026-12-12, record A-2026-12-12-best-buy-card-anywhere; user: "dovrebbe essere visibile da ovunque il best buy per
-- tool e bags") the NEXT card that says BEST BUY! on the tool or bag rack has no distance limit (from the cash pile the
-- bag rack is about 90 studs away); its size on screen stays the same and it shows through walls like every card
local BEST_DISTANCE = math.huge
-- (B, 2026-12-19, phone UI) on touch the NEXT cards are drawn at 0.7 (a UIScale on the card: 119 x 70): a 170 x 100 card
-- covered a fifth of a 780 x 360 phone's view. (B, 2026-12-19, phone UI) the BEST BUY one keeps BEST_DISTANCE (seen from
-- anywhere) on every device, the user's rule above: the 70-stud touch cap of earlier today is gone, the 0.7 size stays
local TOUCH_CARD_SCALE = 0.7 -- (B, 2026-12-19, phone UI)
-- (B, 2026-12-19, phone UI) the prompt card shows once its prompt has been up CARD_SHOW_AFTER s and goes CARD_HIDE_AFTER s
-- after it hid (a prompt back in time keeps it): walking past the pads flashed it for 0.3-0.5 s, on every device
local CARD_SHOW_AFTER, CARD_HIDE_AFTER = 0.25, 0.4 -- (B, 2026-12-19, phone UI)

local function icon(name: string): string
	local v = uiIcons:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end
local function comma(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true
		or (RACK_V2 and player:GetAttribute("InRackView") == true) -- (B, 2026-12-18, RackV2) the rack viewer is open
end
local function tokens(): number
	local n = player:GetAttribute("Tokens")
	return if typeof(n) == "number" then n else 0
end

----------------------------------------------------------------------------------------------------
-- Small UI builders (the game's kit look: Fredoka, black outlines, plum bodies, gold header)
----------------------------------------------------------------------------------------------------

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
local function pill(parent: Instance, size: UDim2, pos: UDim2, c0: Color3, c1: Color3): Frame
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BorderSizePixel = 0
	f.Parent = parent
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = f
	local s = Instance.new("UIStroke")
	s.Thickness = 2.5
	s.Color = Color3.new(0, 0, 0)
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = f
	gradient(f, c0, c1)
	return f
end
local LIME = { Color3.fromRGB(166, 242, 90), Color3.fromRGB(88, 194, 31) }
local GREY = { Color3.fromRGB(188, 185, 204), Color3.fromRGB(142, 138, 163) }
local GOLD = { Color3.fromRGB(255, 240, 122), Color3.fromRGB(255, 180, 31) }
local BLUE = { Color3.fromRGB(111, 208, 255), Color3.fromRGB(33, 147, 234) }
local RED = { Color3.fromRGB(255, 122, 106), Color3.fromRGB(227, 41, 43) }
local PLUM = { Color3.fromRGB(78, 40, 120), Color3.fromRGB(44, 16, 74) }
local BODY = { Color3.fromRGB(61, 22, 112), Color3.fromRGB(38, 10, 66) }

----------------------------------------------------------------------------------------------------
-- Pads
----------------------------------------------------------------------------------------------------

type Rest = { CFrame: CFrame, Size: Vector3 } -- a display part as the server placed it
type Turn = {
	Item: Model,
	Parts: { [BasePart]: Rest },
	Grow: number, -- the item's size now: 1, or NEXT_SCALE for the NEXT item (eased)
	Sized: number, -- the size its parts were last given
	Pose: CFrame?, -- the turn its parts were last placed at (nil: still at rest)
	Mix: number, -- 0 turning, 1 swinging on its best side (in the viewer), eased
	Side: number, -- that side
	Diff: number?, -- the angle from the turn to it, kept the same way round while Mix moves
	Conns: { RBXScriptConnection },
}
type Pad = {
	Model: Model,
	Rack: any,
	Plate: BasePart?,
	Display: Attachment?,
	Prompt: ProximityPrompt?,
	Cloth: Model?,
	Niche: BasePart?,
	State: string,
	Item: Model?,
	Turn: Turn?,
	Centre: Vector3?, -- the item's turning centre (the display point; it never moves)
	Phase: number,
	Focus: number?, -- in the rack viewer: its best yaw, in radians
	Label: BillboardGui?,
	LabelState: string,
	Canvas: CanvasGroup?,
}
local pads: { [Model]: Pad } = {}
-- the rack kind ("Tool" | "Bag" | "Weapon") holding the Advisor's pick, nil when the pick is not a rack item
local RACK_OF = { ToolRack = "Tool", BagRack = "Bag", WeaponRack = "Weapon" }
local function pickKind(): string?
	local ok, where = pcall(function()
		return Advisor.Where(Advisor.Pick(player)) -- (B, 2026-12-05, five-item list: the kept BEST BUY, as the quest)
	end)
	return if ok and where then RACK_OF[where] else nil
end
local bestKind: string? = pickKind()
local labelsGui = Instance.new("ScreenGui")
labelsGui.Name = "RackCards"
labelsGui.ResetOnSpawn = false
labelsGui.Parent = playerGui
local fxFolder = Instance.new("Folder")
fxFolder.Name = "RackDisplayFX" -- created on this client: nothing here replicates
fxFolder.Parent = workspace

local function niches(): { [string]: BasePart }
	local found: { [string]: BasePart } = {}
	local map = casino:FindFirstChild("Map")
	local ea = map and map:FindFirstChild("EquipArmory")
	if ea then
		for _, d in ea:GetDescendants() do
			if d:IsA("BasePart") and d.Name == "NicheBack" then
				local key = d:GetAttribute("Pad")
				if typeof(key) == "string" then
					found[key] = d
				end
			end
		end
	end
	return found
end

local function setLocalHidden(model: Instance?, hidden: boolean)
	if not model then
		return
	end
	local v = if hidden then 1 else 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = v
		elseif d:IsA("SurfaceGui") then
			d.Enabled = not hidden
		end
	end
end

-- one spotlight per rack, moved onto that rack's NEXT item
local spots: { [string]: BasePart } = {}
local function spotFor(kind: string): BasePart
	local p = spots[kind]
	if not p then
		local part = Instance.new("Part")
		part.Name = "NextSpot_" .. kind
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 1
		part.Size = Vector3.new(0.2, 0.2, 0.2)
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Angle = 40
		light.Range = 12
		light.Brightness = 3
		light.Color = Color3.fromRGB(255, 226, 170)
		light.Shadows = false
		light.Parent = part
		part.Parent = fxFolder
		spots[kind] = part
		p = part
	end
	return p :: BasePart
end

----------------------------------------------------------------------------------------------------
-- Floating labels
----------------------------------------------------------------------------------------------------

local function buildLabel(pad: Pad)
	if pad.Label then
		pad.Label:Destroy()
		pad.Label = nil
		pad.Canvas = nil
	end
	local state = pad.State
	pad.LabelState = state
	if state == "locked" or state == "teaser" or state == "" or not pad.Display then
		return
	end
	local m = pad.Model
	local bb = Instance.new("BillboardGui")
	bb.Name = (if m.Parent then m.Parent.Name else "") .. m.Name
	bb.Adornee = pad.Display
	bb.LightInfluence = 0
	bb.AlwaysOnTop = true -- the bag wall's shelves would cut a label that sits in front of them
	bb.ResetOnSpawn = false
	local canvas = Instance.new("CanvasGroup")
	canvas.Name = "Canvas"
	canvas.BackgroundTransparency = 1
	canvas.Size = UDim2.fromScale(1, 1)
	canvas.Parent = bb
	pad.Canvas = canvas
	local name = m:GetAttribute("RackName")
	local stat = m:GetAttribute("RackStat")
	local statIcon = m:GetAttribute("RackStatIcon")
	if state == "next" then
		bb.Size = UDim2.fromOffset(170, 100)
		local touchCard = Device.input() == "touch" -- (B, 2026-12-19, phone UI)
		if touchCard then -- (B, 2026-12-19, phone UI) 119 x 70: the card's pixel layout drawn at 0.7
			bb.Size = UDim2.fromOffset(math.floor(170 * TOUCH_CARD_SCALE + 0.5), math.floor(100 * TOUCH_CARD_SCALE + 0.5))
			local fit = Instance.new("UIScale")
			fit.Scale = TOUCH_CARD_SCALE
			fit.Parent = bb
		end
		bb.SizeOffset = Vector2.new(0, 0.5) -- its bottom edge sits just above the item, so it never covers it
		bb.StudsOffsetWorldSpace = Vector3.new(0, 1.85, 0)
		bb.MaxDistance = if bestKind ~= nil and pad.Rack.Kind == bestKind then BEST_DISTANCE -- (B, 2026-12-19, phone UI) every device: no touch cap
			else CARD_DISTANCE
		local body = Instance.new("Frame")
		body.Size = UDim2.new(1, -8, 1, -14)
		body.Position = UDim2.fromOffset(4, 10)
		body.BackgroundColor3 = Color3.new(1, 1, 1)
		body.Parent = canvas
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 12)
		bc.Parent = body
		local bs = Instance.new("UIStroke")
		bs.Thickness = 3
		bs.Color = Color3.new(0, 0, 0)
		bs.Parent = body
		gradient(body, BODY[1], BODY[2])
		if pad.Rack.Kind == bestKind then
			local chip = pill(canvas, UDim2.fromOffset(112, 24), UDim2.fromOffset(29, -1), GOLD[1], GOLD[2])
			chip.Name = "Best"
			image(chip, icon("crown"), UDim2.fromOffset(22, 22), UDim2.fromOffset(6, 0))
			text(chip, "BEST BUY!", UDim2.new(1, -30, 1, 0), UDim2.fromOffset(28, 0), 16, Color3.fromRGB(58, 20, 10))
		end
		text(body, if typeof(name) == "string" then name else "", UDim2.new(1, -10, 0, 22), UDim2.fromOffset(5, 12), 17, nil, 2)
		image(body, if typeof(statIcon) == "string" then statIcon else "", UDim2.fromOffset(20, 20), UDim2.fromOffset(34, 36))
		local st = text(body, if typeof(stat) == "string" then stat else "", UDim2.fromOffset(100, 20), UDim2.fromOffset(56, 36), 16, nil, 2)
		st.TextXAlignment = Enum.TextXAlignment.Left
		local price = m:GetAttribute("RackPrice")
		local cost = if typeof(price) == "number" then price else 0
		local afford = tokens() >= cost
		local pp = pill(body, UDim2.fromOffset(118, 24), UDim2.new(0.5, -59, 1, -30), if afford then LIME[1] else GREY[1], if afford then LIME[2] else GREY[2])
		pp.Name = "Price"
		pp:SetAttribute("Cost", cost)
		-- (A, 2026-12-15) the share of the price the tokens pay now, in lime under the price (paintPrices keeps it)
		local fill = pill(pp, UDim2.fromScale(math.clamp(tokens() / math.max(1, cost), 0, 1), 1), UDim2.fromOffset(0, 0), LIME[1], LIME[2])
		fill.Name = "Fill"
		fill.Visible = not afford
		local fillLine = fill:FindFirstChildOfClass("UIStroke")
		if fillLine then
			fillLine:Destroy()
		end
		local ti = image(pp, icon("token"), UDim2.fromOffset(20, 20), UDim2.fromOffset(14, 2))
		ti.ZIndex = 2
		local pv = text(pp, comma(cost), UDim2.fromOffset(74, 24), UDim2.fromOffset(38, 0), 17, nil, 2)
		pv.TextXAlignment = Enum.TextXAlignment.Left
		pv.ZIndex = 2
	elseif state == "equipped" or state == "owned" then
		bb.Size = UDim2.fromOffset(124, 30)
		bb.StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0)
		bb.MaxDistance = PILL_DISTANCE
		local eq = state == "equipped"
		local p = pill(canvas, UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), if eq then LIME[1] else GOLD[1], if eq then LIME[2] else GOLD[2])
		image(p, icon("check"), UDim2.fromOffset(20, 20), UDim2.fromOffset(8, 2))
		text(p, if eq then "EQUIPPED" else "OWNED", UDim2.new(1, -34, 1, 0), UDim2.fromOffset(30, 0), 15, nil, 2)
	else -- the silhouette right after NEXT
		bb.Size = UDim2.fromOffset(58, 30)
		bb.StudsOffsetWorldSpace = Vector3.new(0, 1.9, 0)
		bb.MaxDistance = PILL_DISTANCE
		local p = pill(canvas, UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), PLUM[1], PLUM[2])
		image(p, icon("lock"), UDim2.fromOffset(18, 18), UDim2.fromOffset(6, 3))
		local number = m:GetAttribute("RackNumber")
		text(p, "#" .. tostring(if typeof(number) == "number" then number else ""), UDim2.fromOffset(26, 24), UDim2.fromOffset(24, 0), 15, nil, 2)
	end
	bb.Enabled = not inMenu()
	bb.Parent = labelsGui
	pad.Label = bb
end

local function paintPrices()
	for _, pad in pads do
		local label = pad.Label
		local price = label and label:FindFirstChild("Price", true)
		if price and price:IsA("Frame") then
			local cost = price:GetAttribute("Cost")
			local afford = tokens() >= (if typeof(cost) == "number" then cost else 0)
			local g = price:FindFirstChildOfClass("UIGradient")
			if g then
				g.Color = ColorSequence.new(if afford then LIME[1] else GREY[1], if afford then LIME[2] else GREY[2])
			end
			local fill = price:FindFirstChild("Fill")
			if fill and fill:IsA("GuiObject") then
				fill.Visible = not afford
				fill.Size = UDim2.fromScale(math.clamp(tokens() / math.max(1, if typeof(cost) == "number" then cost else 0), 0, 1), 1)
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Turning displays (2026-11-24, record A-2026-11-24-rack-display-spin; user: "i tool rotanti e forse anche armi nell
-- armory insieme ai bag sono smontati quando ruotano nel loro piedistallo")
-- This script is the one owner of the pedestal motion of the three racks (ToolController, BagRack and WeaponController
-- turned them before). Under StreamingEnabled a display's parts reach this client one by one, and stream out and back in
-- as new instances, always at the server's pose. Turning the whole model with PivotTo (and growing the NEXT item with
-- ScaleTo) left a part that came later at rest while the others had turned, so the item came apart. Here each part's
-- rest pose and size are noted the moment it arrives and every frame each part is placed from its own rest pose; a part
-- that arrives while its item is turned joins the item's current pose at once. The motion is the old one: tools and bags
-- 0.8 rad/s with a 0.12 stud bob, weapons 0.9 rad/s; only items in view and within 90 studs of the camera move.
----------------------------------------------------------------------------------------------------

local MOTION: { [string]: { Speed: number, Bob: number, Phased: boolean } } = {
	Tool = { Speed = 0.8, Bob = 0.12, Phased = true },
	Bag = { Speed = 0.8, Bob = 0.12, Phased = true },
	Weapon = { Speed = 0.9, Bob = 0, Phased = false },
}
local TURN_RANGE = 90 -- studs from the camera; farther away the displays stay still
local TURN_RADIUS = if RACK_V2 then 3.4 else 2.6 -- room an item takes around its centre (in-view test; the items fit a 3 stud box); (B, 2026-12-18, RackV2) 3.4
local GROW_FROM = Vector3.new(0, -0.75, 0) -- the NEXT item grows from a little below its centre, so it stays off the plate
local GROW_SPEED = 6

local turnT = 0
local bulkParts: { BasePart } = {}
local bulkCFrames: { CFrame } = {}

-- where a part goes: its rest pose around the item's centre, grown, then turned
local function placed(rest: Rest, centre: Vector3, pose: CFrame, grow: number): CFrame
	local rel = rest.CFrame - centre
	return pose * (rel.Rotation + ((rel.Position - GROW_FROM) * grow + GROW_FROM))
end

local function noteRest(t: Turn, pad: Pad, d: Instance)
	if not d:IsA("BasePart") or t.Parts[d] then
		return
	end
	local rest: Rest = { CFrame = d.CFrame, Size = d.Size }
	t.Parts[d] = rest
	-- the item is turned (or grown) already: this part joins it where it is now
	local centre = pad.Centre
	if centre and (t.Pose or t.Sized ~= 1) then
		if t.Sized ~= 1 then
			d.Size = rest.Size * t.Sized
		end
		d.CFrame = placed(rest, centre, t.Pose or CFrame.new(centre), t.Sized)
	end
end

local function dropTurn(pad: Pad)
	local t = pad.Turn
	if t then
		for _, c in t.Conns do
			c:Disconnect()
		end
		pad.Turn = nil
	end
end

-- a new display model on this pad (it reached this client, or the server made a new one)
local function turnItem(pad: Pad, item: Model)
	dropTurn(pad)
	local t: Turn = { Item = item, Parts = {}, Grow = 1, Sized = 1, Pose = nil, Mix = 0, Side = 0, Diff = nil, Conns = {} }
	pad.Turn = t
	for _, d in item:GetDescendants() do
		noteRest(t, pad, d)
	end
	table.insert(t.Conns, item.DescendantAdded:Connect(function(d: Instance)
		noteRest(t, pad, d)
	end))
	table.insert(t.Conns, item.DescendantRemoving:Connect(function(d: Instance)
		if d:IsA("BasePart") then
			t.Parts[d] = nil
		end
	end))
end

local function stepTurning(dt: number)
	turnT += dt
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	table.clear(bulkParts)
	table.clear(bulkCFrames)
	local camCF = camera.CFrame
	local look = camCF.LookVector
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local halfDiagonal = math.atan(math.tan(math.rad(camera.FieldOfView) / 2) * math.sqrt(1 + aspect * aspect))
	local n = 0
	for _, pad in pads do
		local t = pad.Turn
		local centre = pad.Centre
		if t and centre and t.Item.Parent then
			local target = if pad.State == "next" then (if RACK_V2 and pad.Rack.Kind == "Tool" then 1.1 else NEXT_SCALE) else 1 -- (B, 2026-12-18, RackV2) a NEXT tool 1.1; weapons keep NEXT_SCALE
			if t.Grow ~= target then
				t.Grow += (target - t.Grow) * math.min(1, dt * GROW_SPEED)
				if math.abs(target - t.Grow) < 0.002 then
					t.Grow = target
				end
			end
			local toCentre = centre - camCF.Position
			local d = toCentre.Magnitude
			local radius = TURN_RADIUS * t.Grow
			-- a display out of the camera's view is not moved; its angle keeps counting
			local limit = if d > radius then halfDiagonal + math.asin(radius / d) else math.pi
			if d < TURN_RANGE and (limit >= math.pi or look:Dot(toCentre) >= d * math.cos(limit)) then
				local motion = MOTION[pad.Rack.Kind] or MOTION.Tool
				local phase = if motion.Phased then pad.Phase else 0
				local yaw = turnT * motion.Speed + phase
				if pad.Focus or t.Mix > 0 then
					t.Side = pad.Focus or t.Side
					local goal = t.Side + (if Feedback.reduced() then 0 else math.sin(turnT * VIEW_SWING_SPEED) * VIEW_SWING)
					local diff = (goal - yaw + math.pi) % (2 * math.pi) - math.pi
					if t.Diff and t.Mix < 1 then
						diff += math.round((t.Diff - diff) / (2 * math.pi)) * 2 * math.pi
					end
					t.Mix = math.clamp(t.Mix + (if pad.Focus then dt else -dt) * VIEW_TURN, 0, 1)
					t.Diff = if t.Mix > 0 then diff else nil
					yaw += diff * t.Mix * t.Mix * (3 - 2 * t.Mix)
				end
				local pose = CFrame.new(centre + Vector3.new(0, math.sin(turnT * 2 + phase) * motion.Bob, 0))
					* CFrame.Angles(0, yaw, 0)
				local grow = t.Grow
				local resize = grow ~= t.Sized
				t.Pose = pose
				t.Sized = grow
				for part, rest in t.Parts do
					if resize then
						part.Size = rest.Size * grow
					end
					n += 1
					bulkParts[n] = part
					bulkCFrames[n] = placed(rest, centre, pose, grow)
				end
			end
		end
	end
	if n > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

----------------------------------------------------------------------------------------------------
-- One pad: plate, item, cloth, niche, spotlight, label
----------------------------------------------------------------------------------------------------

local plaquesDirty = true
local function refresh(pad: Pad)
	local m = pad.Model
	-- StreamingEnabled: a pad's parts stream out and back in as new instances, so look them up again every time
	local plate = m:FindFirstChild("Plate")
	local display = plate and plate:FindFirstChild("Display")
	pad.Plate = if plate and plate:IsA("BasePart") then plate else nil
	local newDisplay = if display and display:IsA("Attachment") then display else nil
	if newDisplay ~= pad.Display then
		pad.Display = newDisplay
		pad.LabelState = "?" -- the label hangs on the display point: build it again
	end
	pad.Prompt = m:FindFirstChildWhichIsA("ProximityPrompt", true)
	local cloth = m:FindFirstChild("LockTag")
	pad.Cloth = if cloth and cloth:IsA("Model") then cloth else nil
	if pad.Rack.Kind == "Tool" and not (pad.Niche and pad.Niche.Parent) then
		pad.Niche = niches()[m.Name]
	end
	local s = m:GetAttribute("RackState")
	local state = if typeof(s) == "string" then s else ""
	pad.State = state
	local look = PLATE[state]
	if plate and look then
		plate.Color = look[1]
		plate.Material = look[2]
	end
	if pad.Display then
		pad.Centre = pad.Display.WorldPosition
	end
	local item = m:FindFirstChild("DisplayModel")
	if item and item:IsA("Model") then
		if pad.Item ~= item then
			pad.Item = item
			turnItem(pad, item) -- it turns (and the NEXT one grows) in stepTurning
		end
		setLocalHidden(item, false) -- a locked item shows as a black silhouette (RackShop)
	end
	local focus = m:GetAttribute("RackFocus")
	pad.Focus = if typeof(focus) == "number" then math.rad(focus) else nil
	setLocalHidden(pad.Cloth, pad.Focus ~= nil or not (state == "locked" or state == "teaser")) -- the gold tag: padlock + number
	if pad.Niche then
		pad.Niche.Color = if pad.Focus then NICHE_VIEW elseif state == "next" then NICHE_NEXT else NICHE_DIM
	end
	if state == "next" and pad.Display then
		local spot = spotFor(pad.Rack.Kind)
		spot.CFrame = CFrame.new(pad.Display.WorldPosition + Vector3.new(0, 5.5, 0))
		local light = spot:FindFirstChildOfClass("SpotLight")
		if light then
			light.Enabled = pad.Focus == nil -- off in the viewer: its warm light washed the item's colours out
		end
	end
	-- a new state, or the NEXT card again (its name / price can change: VIP, crew prices)
	if pad.LabelState ~= state or state == "next" then
		buildLabel(pad)
	end
	plaquesDirty = true
end

local function track(rack: any, m: Model)
	if pads[m] then
		return
	end
	local plate = m:FindFirstChild("Plate")
	local display = plate and plate:FindFirstChild("Display")
	local prompt = m:FindFirstChildWhichIsA("ProximityPrompt", true)
	local cloth = m:FindFirstChild("LockTag")
	local pad: Pad = {
		Model = m,
		Rack = rack,
		Plate = if plate and plate:IsA("BasePart") then plate else nil,
		Display = if display and display:IsA("Attachment") then display else nil,
		Prompt = prompt,
		Cloth = if cloth and cloth:IsA("Model") then cloth else nil,
		Niche = if rack.Kind == "Tool" then niches()[m.Name] else nil,
		State = "",
		Item = nil,
		Turn = nil,
		Centre = nil,
		Phase = tonumber(m.Name:match("%d+")) or 0,
		Focus = nil,
		Label = nil,
		LabelState = "?",
		Canvas = nil,
	}
	pads[m] = pad
	for _, key in { "RackState", "RackName", "RackStat", "RackPrice", "RackHave", "RackNote", "RackFocus" } do
		m:GetAttributeChangedSignal(key):Connect(function()
			if pads[m] then
				refresh(pad)
			end
		end)
	end
	-- parts streaming in (new plate, display model, cloth): draw this pad again, once per burst
	local queued = false
	m.DescendantAdded:Connect(function()
		if queued then
			return
		end
		queued = true
		task.delay(0.15, function()
			queued = false
			if pads[m] then
				refresh(pad)
			end
		end)
	end)
	m.AncestryChanged:Connect(function()
		if not m:IsDescendantOf(workspace) then
			if pad.Label then
				pad.Label:Destroy()
			end
			dropTurn(pad)
			pads[m] = nil
			plaquesDirty = true
		end
	end)
	refresh(pad)
end

for _, rack in RACKS do
	task.spawn(function()
		local folder = casino:WaitForChild(rack.Folder, 60)
		if not folder then
			return
		end
		-- a pad Model is there from the start, but under StreamingEnabled its parts come later: track it by its id
		-- attribute and let its DescendantAdded draw it when the parts arrive
		local function scan()
			for _, m in folder:GetChildren() do
				if m:IsA("Model") and (m:GetAttribute("ToolId") or m:GetAttribute("BagId") or m:GetAttribute("WeaponId")) then
					track(rack, m)
				end
			end
		end
		folder.ChildAdded:Connect(function()
			task.delay(0.3, scan)
		end)
		scan()
	end)
end

----------------------------------------------------------------------------------------------------
-- Wall plaques: "TOOLS 3/9" + pips (per player)
----------------------------------------------------------------------------------------------------

local plaqueGuis: { [BasePart]: SurfaceGui } = {}
local function plaques()
	local map = casino:FindFirstChild("Map")
	local ea = map and map:FindFirstChild("EquipArmory")
	if not ea then
		return
	end
	for _, part in ea:GetDescendants() do
		if part:IsA("BasePart") and part.Name == "Progress" then
			local kind = part:GetAttribute("Rack")
			local rack = nil
			for _, r in RACKS do
				if r.Kind == kind then
					rack = r
				end
			end
			if rack then
				local have, total = 0, 0
				for _, pad in pads do
					if pad.Rack == rack then
						total += 1
						if pad.State == "owned" or pad.State == "equipped" then
							have += 1
						end
					end
				end
				local sg = plaqueGuis[part]
				if not sg then
					local face = part:GetAttribute("Face")
					local g = Instance.new("SurfaceGui")
					g.Name = "RackPlaque"
					g.Adornee = part
					g.Face = if face == "Left" then Enum.NormalId.Left else Enum.NormalId.Right
					g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
					g.PixelsPerStud = 50
					g.LightInfluence = 0
					g.ResetOnSpawn = false
					g.Parent = labelsGui
					plaqueGuis[part] = g
					sg = g
				end
				local g = sg :: SurfaceGui
				g:ClearAllChildren()
				if total > 0 then
					local t = text(g, string.format("%s  %d/%d", rack.Title, have, total), UDim2.fromScale(0.46, 0.84), UDim2.fromScale(0.03, 0.08), 14, nil, 3)
					t.TextScaled = true
					t.TextXAlignment = Enum.TextXAlignment.Left
					local row = Instance.new("Frame")
					row.BackgroundTransparency = 1
					row.Size = UDim2.fromScale(0.46, 0.4)
					row.Position = UDim2.fromScale(0.51, 0.3)
					row.Parent = g
					local l = Instance.new("UIListLayout")
					l.FillDirection = Enum.FillDirection.Horizontal
					l.Padding = UDim.new(0.02, 0)
					l.VerticalAlignment = Enum.VerticalAlignment.Center
					l.Parent = row
					for i = 1, total do
						local pip = Instance.new("Frame")
						pip.Size = UDim2.new((0.98 - 0.02 * (total - 1)) / total, 0, 1, 0)
						pip.BackgroundColor3 = if i <= have then rack.Color else Color3.fromRGB(70, 44, 96)
						pip.BorderSizePixel = 0
						pip.Parent = row
						local c = Instance.new("UICorner")
						c.CornerRadius = UDim.new(0.3, 0)
						c.Parent = pip
						local ps = Instance.new("UIStroke")
						ps.Thickness = 2
						ps.Color = Color3.new(0, 0, 0)
						ps.Parent = pip
					end
				end
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- The prompt card (bottom of the screen, above the hotbar; not a window: no X, nothing behind it is blocked)
----------------------------------------------------------------------------------------------------

local cardGui = Instance.new("ScreenGui")
cardGui.Name = "RackPromptCard"
cardGui.ResetOnSpawn = false
cardGui.IgnoreGuiInset = true
cardGui.DisplayOrder = 8
cardGui.Parent = playerGui
local cardRoot: Frame? = nil
local cardPrompt: ProximityPrompt? = nil
local cardInput: Enum.ProximityPromptInputType = Enum.ProximityPromptInputType.Keyboard
local cardButton: GuiObject? = nil
-- (B, 2026-12-19, phone UI) the prompts shown to this player now (PromptShown in, PromptHidden out; weak keys): the card's
-- button presses its prompt only while it shows, not during the card's CARD_HIDE_AFTER linger. cardWatch: the card's prompt
-- watched while the card is up (turned off or gone, the card goes at once)
local promptUp: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local cardWatch: { RBXScriptConnection } = {}
-- (B, 2026-12-19, phone UI) when a prompt card last left the screen: a pad's prompt shown within CARD_HIDE_AFTER s of it
-- (or while a card is still up) gets its card at once, so the focus moving from pad A to pad B swaps the cards with no gap;
-- the CARD_SHOW_AFTER wait is only for a card appearing from nothing
local cardGoneAt = -math.huge -- (B, 2026-12-19, phone UI)

local function hudScale(): number
	local hud = playerGui:FindFirstChild("HeistHud")
	local top = hud and hud:FindFirstChild("Top")
	local fit = top and top:FindFirstChild("Fit")
	return if fit and fit:IsA("UIScale") then fit.Scale else 1
end

-- (B, 2026-12-19, phone icons 2; tester: on a 780 x 360 phone the card covered the token counter by 21 x 24 px) the HUD
-- readouts a phone's card keeps clear of: HeistHud's Currency (the tokens) and Stats (the bag)
local function phoneReadouts(): { GuiObject }
	local out: { GuiObject } = {}
	local hud = playerGui:FindFirstChild("HeistHud")
	if hud then
		for _, n in { "Currency", "Stats" } do
			local r = hud:FindFirstChild(n)
			if r and r:IsA("GuiObject") then
				table.insert(out, r)
			end
		end
	end
	return out
end
-- (B, 2026-12-19, phone icons 2) what a readout draws on screen: the union of its shown pictures, texts (their drawn bounds)
-- and filled frames (its region's own frame is wider than its token / bag line, and the icons reach past its left edge)
local function drawnRect(region: GuiObject): { Vector2 }?
	local lo: Vector2?, hi: Vector2? = nil, nil
	local function add(a: Vector2, b: Vector2)
		lo = if lo then (lo :: Vector2):Min(a) else a
		hi = if hi then (hi :: Vector2):Max(b) else b
	end
	local function walk(o: Instance)
		for _, c in o:GetChildren() do
			if c:IsA("GuiObject") and c.Visible and not (c:IsA("CanvasGroup") and c.GroupTransparency > 0.98) then
				local p, sz = c.AbsolutePosition, c.AbsoluteSize
				if c:IsA("TextLabel") or c:IsA("TextButton") then
					if c.Text ~= "" and c.TextTransparency < 0.98 then
						local tb = c.TextBounds
						local ax = if c.TextXAlignment == Enum.TextXAlignment.Left then 0 elseif c.TextXAlignment == Enum.TextXAlignment.Right then 1 else 0.5
						local ay = if c.TextYAlignment == Enum.TextYAlignment.Top then 0 elseif c.TextYAlignment == Enum.TextYAlignment.Bottom then 1 else 0.5
						local tp = p + Vector2.new((sz.X - tb.X) * ax, (sz.Y - tb.Y) * ay)
						add(tp, tp + tb)
					end
				elseif c:IsA("ImageLabel") or c:IsA("ImageButton") then
					if c.Image ~= "" and c.ImageTransparency < 0.98 then
						add(p, p + sz)
					end
				end
				if c.BackgroundTransparency < 0.98 and sz.X > 0 and sz.Y > 0 then
					add(p, p + sz)
				end
				walk(c)
			end
		end
	end
	walk(region)
	return if lo and hi then { lo :: Vector2, hi :: Vector2 } else nil
end
-- (B, 2026-12-19, phone icons 2) a phone's card (360 x 92 design px at scale s): its own place (baseOff px over the bottom,
-- centred) unless that covers what a readout draws now (the card's outline and 4 px around it); then the smallest step
-- sideways that clears them all, 8 px inside the screen's sides and off the jump button and the touch pad's buttons; else
-- up over them
local function placeCard(root: Frame, s: number, baseOff: number)
	local gp, gs = cardGui.AbsolutePosition, cardGui.AbsoluteSize
	local blocks: { { Vector2 } } = {}
	local hud = playerGui:FindFirstChild("HeistHud")
	if gs.X > 0 and hud and hud:IsA("ScreenGui") and hud.Enabled then
		for _, r in phoneReadouts() do
			local rect = if r.Visible then drawnRect(r) else nil
			if rect then
				table.insert(blocks, rect)
			end
		end
	end
	local pad = 4 * s + 4
	local hw, h = 180 * s + pad, 92 * s + 2 * pad
	local function rectAt(dx: number, off: number): (Vector2, Vector2)
		local cx = gp.X + gs.X / 2 + dx
		local bottom = gp.Y + gs.Y - off + pad
		return Vector2.new(cx - hw, bottom - h), Vector2.new(cx + hw, bottom)
	end
	local function hit(a: Vector2, b: Vector2, list: { { Vector2 } }): { Vector2 }?
		for _, r in list do
			if a.X < r[2].X and b.X > r[1].X and a.Y < r[2].Y and b.Y > r[1].Y then
				return r
			end
		end
		return nil
	end
	local dx, off = 0, baseOff
	local a, b = rectAt(0, off)
	if hit(a, b, blocks) then
		local avoid = table.clone(blocks)
		local function avoidButton(o: Instance?)
			-- (shown: the button and every frame above it visible; the touch pad hides a whole holder, its button stays Visible)
			if not (o and o:IsA("GuiObject") and o.AbsoluteSize.X > 0) then
				return
			end
			local up: Instance? = o
			while up and not up:IsA("LayerCollector") do
				if up:IsA("GuiObject") and not up.Visible then
					return
				end
				up = up.Parent
			end
			table.insert(avoid, { o.AbsolutePosition, o.AbsolutePosition + o.AbsoluteSize })
		end
		local touchGui = playerGui:FindFirstChild("TouchGui")
		avoidButton(touchGui and touchGui:FindFirstChild("JumpButton", true))
		local pad2 = playerGui:FindFirstChild("WH_TouchPad")
		if pad2 and pad2:IsA("ScreenGui") and pad2.Enabled then
			for _, o in pad2:GetDescendants() do
				if o:IsA("GuiButton") then
					avoidButton(o)
				end
			end
		end
		local best: number? = nil
		for _, r in blocks do
			for _, step in { math.ceil(r[2].X - a.X), math.floor(r[1].X - b.X) } do
				local a2, b2 = rectAt(step, off)
				if a2.X >= gp.X + 8 and b2.X <= gp.X + gs.X - 8 and not hit(a2, b2, avoid)
					and (best == nil or math.abs(step) < math.abs(best :: number)) then
					best = step
				end
			end
		end
		if best then
			dx = best
		else
			for _ = 1, #blocks do
				local r = hit(a, b, blocks)
				if not r then
					break
				end
				off += math.ceil(b.Y - r[1].Y)
				a, b = rectAt(0, off)
			end
		end
	end
	root.Position = UDim2.new(0.5, dx, 1, -off)
end

local function padOfPrompt(prompt: ProximityPrompt): Pad?
	for _, pad in pads do
		if pad.Prompt == prompt then
			return pad
		end
	end
	return nil
end

local function hideCard()
	if cardRoot then
		cardRoot:Destroy()
		cardRoot = nil
		cardGoneAt = os.clock() -- (B, 2026-12-19, phone UI) a card was on screen until now
	end
	for _, c in cardWatch do -- (B, 2026-12-19, phone UI)
		c:Disconnect()
	end
	table.clear(cardWatch) -- (B, 2026-12-19, phone UI)
	cardButton = nil
	cardPrompt = nil
end

-- (B, 2026-12-19, phone UI) knocked down: the server's Downed (Systems/ReviveShop), or ReviveClient's local ReviveCard while
-- its REVIVE card is up: no prompt card (showCard draws none; syncDowned below)
local function knockedOut(): boolean
	return player:GetAttribute("Downed") == true or player:GetAttribute("ReviveCard") == true
end
-- (B, 2026-12-19, phone UI) the input each shown prompt shows with (PromptShown; weak keys): the card drawn again after a
-- knock-down uses it
local promptInputs: { [ProximityPrompt]: Enum.ProximityPromptInputType } = setmetatable({}, { __mode = "k" }) :: any
local function showCard(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	local pad = padOfPrompt(prompt)
	if not pad then
		return
	end
	hideCard()
	if not prompt.Enabled or not prompt:IsDescendantOf(workspace) or knockedOut() then -- (B, 2026-12-19, phone UI) never for a prompt off or gone; (B, 2026-12-19, phone UI) nor while knocked down
		return
	end
	cardPrompt = prompt
	cardInput = inputType
	local m = pad.Model
	local state = pad.State
	local touch = inputType == Enum.ProximityPromptInputType.Touch
	local root = Instance.new("Frame")
	root.Name = "Card"
	root.AnchorPoint = Vector2.new(0.5, 1)
	-- (B, 2026-12-19, readiness 1) on PC / a pad the card's bottom edge sits 8 px over HeistHud.ToolSlot (104 px at the HUD's
	-- scale, Device.hudScale(), 16 px up): the fixed 104 covered the slot's top on views taller than about 914 px.
	-- (B, 2026-12-19, finish) touch the same way, from the slot's real top + 8 px, and never lower than the 76 px it had:
	-- the fixed 76 covered the slot's top on a 1024 x 768 tablet (scale 0.711: 14 px) and on taller phones (926 x 428: 10 px)
	-- (B, 2026-12-19, phone icons) the slot at HeistHud's HotbarScale where it is set (a phone's smaller slot)
	local heistHud = playerGui:FindFirstChild("HeistHud")
	local hotbarK = if heistHud then heistHud:GetAttribute("HotbarScale") else nil
	local overSlot = math.ceil(16 + 104 * (if typeof(hotbarK) == "number" and hotbarK > 0 then hotbarK else Device.hudScale()) + 8)
	local baseOff = if touch then math.max(76, overSlot) else overSlot -- (B, 2026-12-19, phone icons 2: kept for placeCard)
	root.Position = UDim2.new(0.5, 0, 1, -baseOff)
	root.Size = UDim2.fromOffset(360, 92)
	root.BackgroundColor3 = Color3.new(1, 1, 1)
	root.Parent = cardGui
	local scale = Instance.new("UIScale")
	scale.Scale = math.max(hudScale(), if touch then 0.78 else 0.85)
	scale.Parent = root
	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(0, 14)
	rc.Parent = root
	local rs = Instance.new("UIStroke")
	rs.Thickness = 4
	rs.Color = Color3.new(0, 0, 0)
	rs.Parent = root
	gradient(root, BODY[1], BODY[2])
	-- gold header strip with the number and the name
	local head = Instance.new("Frame")
	head.Size = UDim2.new(1, -12, 0, 30)
	head.Position = UDim2.fromOffset(6, 6)
	head.BackgroundColor3 = Color3.new(1, 1, 1)
	head.Parent = root
	local hc = Instance.new("UICorner")
	hc.CornerRadius = UDim.new(0, 9)
	hc.Parent = head
	local hg = Instance.new("UIGradient")
	hg.Rotation = 90
	hg.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 229, 107)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 191, 31)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 157, 18)),
	})
	hg.Parent = head
	local hs = Instance.new("UIStroke")
	hs.Thickness = 2.5
	hs.Color = Color3.new(0, 0, 0)
	hs.Parent = head
	local number = m:GetAttribute("RackNumber")
	local nt = text(head, "#" .. tostring(if typeof(number) == "number" then number else ""), UDim2.fromOffset(40, 30), UDim2.fromOffset(6, 0), 19, Color3.fromRGB(70, 24, 8))
	nt.TextXAlignment = Enum.TextXAlignment.Left
	local name = m:GetAttribute("RackName")
	local nm = text(head, if typeof(name) == "string" then name else "", UDim2.new(1, -54, 1, 0), UDim2.fromOffset(46, 0), 20, nil, 2.5)
	nm.TextXAlignment = Enum.TextXAlignment.Left
	-- what you have now -> what this one gives
	local statIcon = m:GetAttribute("RackStatIcon")
	image(root, if typeof(statIcon) == "string" then statIcon else "", UDim2.fromOffset(26, 26), UDim2.fromOffset(14, 50))
	local stat = m:GetAttribute("RackStat")
	local have = m:GetAttribute("RackHave")
	local newText = if typeof(stat) == "string" then stat else ""
	if state == "next" or state == "teaser" or state == "locked" then
		local o = text(root, if typeof(have) == "string" then have else "", UDim2.fromOffset(62, 26), UDim2.fromOffset(44, 50), 19, Color3.fromRGB(190, 180, 210), 2)
		o.TextXAlignment = Enum.TextXAlignment.Left
		image(root, icon("arrow"), UDim2.fromOffset(22, 22), UDim2.fromOffset(100, 52))
		local n2 = text(root, newText, UDim2.fromOffset(84, 26), UDim2.fromOffset(126, 50), 20, LIME[1], 2)
		n2.TextXAlignment = Enum.TextXAlignment.Left
	else
		local n2 = text(root, newText, UDim2.fromOffset(150, 26), UDim2.fromOffset(44, 50), 20, nil, 2)
		n2.TextXAlignment = Enum.TextXAlignment.Left
	end
	-- the action button
	local price = m:GetAttribute("RackPrice")
	local cost = if typeof(price) == "number" then price else 0
	local colors, label, withPrice = LIME, "BUY", true
	if state == "next" and tokens() < cost then
		colors, label = GREY, "NEED"
	elseif state == "owned" then
		colors, label, withPrice = BLUE, "EQUIP", false
	elseif state == "equipped" then
		colors, label, withPrice = GREY, "EQUIPPED", false
	elseif state ~= "next" then
		local note = m:GetAttribute("RackNote")
		colors, label, withPrice = RED, if typeof(note) == "string" and note ~= "" then note else "LOCKED", false
	end
	if RACK_V2 then
		-- (B, 2026-12-18, RackV2) the card is the hint: E / X / a tap opens the rack viewer, which buys and equips
		colors, label, withPrice = BLUE, "VIEW", false
	end
	local btn = Instance.new("TextButton")
	btn.Name = "Action"
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(154, 42)
	btn.Position = UDim2.new(1, -164, 0, 42)
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.Parent = root
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0, 10)
	bc.Parent = btn
	local bs = Instance.new("UIStroke")
	bs.Thickness = 3
	bs.Color = Color3.new(0, 0, 0)
	bs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bs.Parent = btn
	gradient(btn, colors[1], colors[2])
	-- (B, 2026-12-19, phone icons 2; tester: VIEW drew 120 x 33 px on a phone, under a 44-px tap) touch: a clear tap area over
	-- the button, 46 px tall on screen or more (the drawn button keeps its size; inside the card)
	local tap: TextButton? = nil
	if touch and Device.compact() then -- (B, 2026-12-19, phone icons 2; review: a phone only, tablets keep the card as before)
		local t = Instance.new("TextButton")
		t.Name = "TapArea"
		t.Text = ""
		t.BackgroundTransparency = 1
		t.AutoButtonColor = false
		t.Selectable = false
		t.AnchorPoint = Vector2.new(0.5, 0.5)
		t.Position = UDim2.fromScale(0.5, 0.5)
		t.Size = UDim2.new(1, 0, 0, math.max(42, math.ceil(46 / scale.Scale)))
		t.ZIndex = 10
		t.Parent = btn
		tap = t
	end
	if withPrice then
		text(btn, label, UDim2.fromOffset(58, 42), UDim2.fromOffset(6, 0), 19, nil, 2.5)
		image(btn, icon("token"), UDim2.fromOffset(22, 22), UDim2.fromOffset(64, 10))
		local pv = text(btn, comma(cost), UDim2.fromOffset(64, 42), UDim2.fromOffset(88, 0), 19, nil, 2.5)
		pv.TextXAlignment = Enum.TextXAlignment.Left
	else
		local t = text(btn, label, UDim2.new(1, -10, 1, 0), UDim2.fromOffset(5, 0), if #label > 10 then 13 else 18, nil, 2.5)
		t.TextScaled = #label > 14
	end
	if not touch then
		local key = Instance.new("Frame")
		key.Size = UDim2.fromOffset(24, 24)
		key.Position = UDim2.fromOffset(-10, -10)
		key.BackgroundColor3 = Color3.new(1, 1, 1)
		key.Parent = btn
		local kc = Instance.new("UICorner")
		kc.CornerRadius = UDim.new(0, 6)
		kc.Parent = key
		local ks = Instance.new("UIStroke")
		ks.Thickness = 2.5
		ks.Color = Color3.new(0, 0, 0)
		ks.Parent = key
		local keyName = if inputType == Enum.ProximityPromptInputType.Gamepad then (prompt.GamepadKeyCode.Name:gsub("^Button", "")) else prompt.KeyboardKeyCode.Name
		-- (B, 2026-12-19, readiness 2) a PlayStation pad names ButtonX "ButtonSquare": the pad's own picture there, not the
		-- letter X (an Xbox pad keeps the letter)
		local art = ""
		if inputType == Enum.ProximityPromptInputType.Gamepad then
			pcall(function()
				local uis = game:GetService("UserInputService")
				local named = uis:GetStringForKeyCode(prompt.GamepadKeyCode)
				if named ~= "" and named ~= prompt.GamepadKeyCode.Name then
					art = uis:GetImageForKeyCode(prompt.GamepadKeyCode)
				end
			end)
		end
		if art ~= "" then
			key.BackgroundTransparency = 1
			ks.Enabled = false
			image(key, art, UDim2.fromScale(1.4, 1.4), UDim2.fromScale(-0.2, -0.2))
		else
			text(key, keyName, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 16, Color3.fromRGB(30, 10, 40))
		end
	end
	-- a tap (or a click with a free mouse) presses the prompt
	local function press()
		-- (B, 2026-12-19, phone UI) and only while the prompt still shows to this player: a tap during the linger does nothing
		if cardPrompt == prompt and prompt.Enabled and promptUp[prompt] then
			prompt:InputHoldBegin()
			task.delay(0.05, function()
				prompt:InputHoldEnd()
			end)
		end
	end
	btn.Activated:Connect(press)
	if tap then -- (B, 2026-12-19, phone icons 2) and its tap area
		tap.Activated:Connect(press)
	end
	cardRoot = root
	cardButton = btn
	-- (B, 2026-12-19, phone icons 2) a phone: placed clear of the HUD's readouts now, and again while it is up whenever they
	-- move, resize, show or hide
	if touch and Device.compact() then
		local function place()
			if cardRoot == root then
				placeCard(root, scale.Scale, baseOff)
			end
		end
		place()
		for _, r in phoneReadouts() do
			for _, p in { "AbsolutePosition", "AbsoluteSize", "Visible" } do
				table.insert(cardWatch, r:GetPropertyChangedSignal(p):Connect(place))
			end
			for _, d in r:GetDescendants() do -- (a part shown or hidden, a number grown or shrunk)
				if d:IsA("GuiObject") then
					table.insert(cardWatch, d:GetPropertyChangedSignal("Visible"):Connect(place))
				end
				if d:IsA("TextLabel") then
					table.insert(cardWatch, d:GetPropertyChangedSignal("TextBounds"):Connect(place))
				end
			end
		end
	end
	-- (B, 2026-12-19, phone UI) the prompt turned off (the focus moved to another pad, the tutorial) or destroyed / streamed
	-- out: the card goes at once, not after the linger
	local function gone()
		if cardPrompt == prompt and (not prompt.Enabled or not prompt:IsDescendantOf(workspace)) then
			hideCard()
		end
	end
	table.insert(cardWatch, prompt:GetPropertyChangedSignal("Enabled"):Connect(gone))
	table.insert(cardWatch, prompt.AncestryChanged:Connect(gone))
	table.insert(cardWatch, prompt.Destroying:Connect(function()
		if cardPrompt == prompt then
			hideCard()
		end
	end))
end

-- (B, 2026-12-19, phone UI) each prompt's shows and hides are counted: a delayed show / hide acts only if nothing came after
-- it (weak keys: a pad streamed out takes its prompt along)
local promptTurns: { [ProximityPrompt]: number } = setmetatable({}, { __mode = "k" }) :: any
local function promptTurn(prompt: ProximityPrompt): number -- (B, 2026-12-19, phone UI)
	local n = (promptTurns[prompt] or 0) + 1
	promptTurns[prompt] = n
	return n
end
ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	promptUp[prompt] = true -- (B, 2026-12-19, phone UI)
	promptInputs[prompt] = inputType -- (B, 2026-12-19, phone UI) for the card drawn again after a knock-down
	if padOfPrompt(prompt) and not inMenu() then
		local turn = promptTurn(prompt) -- (B, 2026-12-19, phone UI)
		if prompt == cardPrompt then -- (B, 2026-12-19, phone UI) back before its card went: the card stays
			if inputType ~= cardInput then
				showCard(prompt, inputType)
			end
			return
		end
		-- (B, 2026-12-19, phone UI) a card is up, or was within CARD_HIDE_AFTER s (the focus moved from pad to pad): this
		-- pad's card at once, no gap
		if cardRoot or os.clock() - cardGoneAt <= CARD_HIDE_AFTER then
			showCard(prompt, inputType)
			return
		end
		task.delay(CARD_SHOW_AFTER, function() -- (B, 2026-12-19, phone UI) up for 0.25 s first
			if promptTurns[prompt] == turn and prompt.Enabled and not inMenu() then
				showCard(prompt, inputType)
			end
		end)
	end
end)
ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	promptUp[prompt] = nil -- (B, 2026-12-19, phone UI)
	local turn = promptTurn(prompt) -- (B, 2026-12-19, phone UI)
	if prompt == cardPrompt then
		task.delay(CARD_HIDE_AFTER, function() -- (B, 2026-12-19, phone UI) gone for 0.4 s first
			if prompt == cardPrompt and promptTurns[prompt] == turn then
				hideCard()
			end
		end)
	end
end)
-- the card follows a purchase / equip at once
local function refreshCard()
	local prompt = cardPrompt
	if prompt then
		showCard(prompt, cardInput)
	end
end
Device.Changed:Connect(refreshCard) -- (B, 2026-12-19, readiness 1) a new view size: the card is placed (and scaled) again
do -- (B, 2026-12-19, phone UI) touch on or off: the NEXT cards again (their size)
	local labelsTouch = Device.input() == "touch"
	Device.Changed:Connect(function()
		local touchNow = Device.input() == "touch"
		if touchNow ~= labelsTouch then
			labelsTouch = touchNow
			for _, pad in pads do
				if pad.State == "next" then
					buildLabel(pad)
				end
			end
		end
	end)
end
-- a refused purchase shakes the button (the server's notice, kind "bad:tokens" / "bad:locked")
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	local kind = player:GetAttribute("NoticeKind")
	local btn = cardButton
	if (kind == "bad:tokens" or kind == "bad:locked") and btn then
		pcall(function()
			Feedback.shake(btn, 10)
		end)
	end
end)

----------------------------------------------------------------------------------------------------
-- Focus: only the looked-at pad keeps its prompt
----------------------------------------------------------------------------------------------------

local focused: Pad? = nil
local function updateFocus()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	local best: Pad? = nil
	if root and root:IsA("BasePart") and camera and not inMenu() then
		local camPos = camera.CFrame.Position
		local look = camera.CFrame.LookVector
		local bestAngle = FOCUS_CONE
		local nearest: Pad? = nil
		local nearestD = FOCUS_NEAR
		for _, pad in pads do
			local disp = pad.Display
			if disp and pad.Prompt then
				local at = disp.WorldPosition
				local d = (at - root.Position).Magnitude
				-- (Agent A, 2026-11-27, user: the upper bags were hard to reach) the focus reaches as far as the pad's own
				-- prompt (the bag prompts reach 11 / 13 on the upper shelf; tools and weapons stay at 9)
				if d <= math.max(FOCUS_RANGE, pad.Prompt.MaxActivationDistance) then
					local dir = at - camPos
					local angle = math.acos(math.clamp(look:Dot(dir.Unit), -1, 1))
					if angle < bestAngle then
						bestAngle = angle
						best = pad
					end
					local flat = Vector2.new(at.X - root.Position.X, at.Z - root.Position.Z).Magnitude
					if flat < nearestD then
						nearestD = flat
						nearest = pad
					end
				end
			end
		end
		if not best then
			best = nearest
		end
	end
	-- (B, 2026-12-04, ShopFocus) one shop UI at a time: this pick against the nearest game-pass stand; the nearer wins
	local pickAt = best and best.Display
	if RACK_V2 and player:GetAttribute("InRackView") == true then
		-- (B, 2026-12-18, RackV2) the rack viewer is open: the rack keeps the shop focus, so no game-pass card shows over it
		ShopFocus.offer("Rack", 0)
	elseif pickAt and root and root:IsA("BasePart") then
		local at = pickAt.WorldPosition
		ShopFocus.offer("Rack", Vector2.new(at.X - root.Position.X, at.Z - root.Position.Z).Magnitude)
		if not ShopFocus.mine("Rack") then
			best = nil
		end
	else
		ShopFocus.offer("Rack", nil)
	end
	focused = best
	for _, pad in pads do
		local prompt = pad.Prompt
		if prompt then
			local want = pad == best
			if prompt.Enabled ~= want then
				prompt.Enabled = want
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- HUD-safe labels: a label under a HUD panel fades out
----------------------------------------------------------------------------------------------------

-- (Agent A, 2026-11-25, record A-2026-11-25-hud-overlap-fixes) the quest panel and the pass card are HUD panels too; the
-- crosshair is not (a card the player looks straight at sits on it, and it must stay)
local HUD_GUIS = { "HeistHud", "UpgradeRail", "WH_Tutorial", "WH_Quests", "WH_PassCard" }
local hudRects: { Rect } = {}
local function collectRects(obj: Instance, depth: number, inset: Vector2, out: { Rect })
	if not obj:IsA("GuiObject") or obj.Name == "Crosshair" then
		return
	end
	if not obj.Visible then
		return
	end
	local camera = workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
	local size = obj.AbsoluteSize
	local big = size.X > view.X * 0.45 or size.Y > view.Y * 0.45
	local drawn = (obj.BackgroundTransparency < 0.9) or obj:IsA("ImageLabel") or obj:IsA("ImageButton") or obj:IsA("TextLabel") or obj:IsA("TextButton")
	if drawn and not big and size.X > 4 and size.Y > 4 then
		local p = obj.AbsolutePosition + inset
		table.insert(out, Rect.new(p, p + size))
		return
	end
	if depth < 4 then
		for _, c in obj:GetChildren() do
			collectRects(c, depth + 1, inset, out)
		end
	end
end
local function rebuildHudRects()
	local out: { Rect } = {}
	local topInset = GuiService:GetGuiInset()
	for _, name in HUD_GUIS do
		local g = playerGui:FindFirstChild(name)
		if g and g:IsA("ScreenGui") and g.Enabled then
			local inset = if g.IgnoreGuiInset then Vector2.zero else topInset
			for _, c in g:GetChildren() do
				collectRects(c, 0, inset, out)
			end
		end
	end
	hudRects = out
end
local function overlapsHud(min: Vector2, max: Vector2): boolean
	for _, r in hudRects do
		if min.X < r.Max.X and max.X > r.Min.X and min.Y < r.Max.Y and max.Y > r.Min.Y then
			return true
		end
	end
	return false
end
-- (Agent A, 2026-11-25, record A-2026-11-25-hud-overlap-fixes; user: "sistema le due cose che hai detto") the ARMORY's
-- NEXT card showed behind the SHOP / UPGRADES tiles: a CanvasGroup's GroupTransparency is not drawn inside a
-- BillboardGui (measured: 0.84 and the card fully drawn, AlwaysOnTop or not). So the fade goes on every part of the card
-- (background, text, image and stroke transparency, each from its own value noted once per label), all the way out
-- under a HUD panel. A card whose anchor is just off screen can still show in part, so it is tested whenever it is in
-- front of the camera.
type FadePart = { Inst: Instance, Prop: string, Base: number }
local fadeParts: { [BillboardGui]: { FadePart } } = {}
local fadeNow: { [BillboardGui]: number } = {}
local function setFade(bb: BillboardGui, f: number)
	local list = fadeParts[bb]
	if not list then
		local parts: { FadePart } = {}
		for _, d in bb:GetDescendants() do
			if d:IsA("GuiObject") then
				table.insert(parts, { Inst = d, Prop = "BackgroundTransparency", Base = d.BackgroundTransparency })
				if d:IsA("TextLabel") or d:IsA("TextButton") then
					table.insert(parts, { Inst = d, Prop = "TextTransparency", Base = d.TextTransparency })
				elseif d:IsA("ImageLabel") or d:IsA("ImageButton") then
					table.insert(parts, { Inst = d, Prop = "ImageTransparency", Base = d.ImageTransparency })
				end
			elseif d:IsA("UIStroke") then
				table.insert(parts, { Inst = d, Prop = "Transparency", Base = d.Transparency })
			end
		end
		fadeParts[bb] = parts
		list = parts
	end
	fadeNow[bb] = f
	for _, part in list :: { FadePart } do
		(part.Inst :: any)[part.Prop] = part.Base + (1 - part.Base) * f
	end
end
local function updateLabels()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	for bb in fadeParts do -- a rebuilt label is a new BillboardGui: forget the old one
		if bb.Parent == nil then
			fadeParts[bb] = nil
			fadeNow[bb] = nil
		end
	end
	local hide = inMenu()
	for _, pad in pads do
		local bb = pad.Label
		local canvas = pad.Canvas
		if bb and canvas then
			local show = not hide and pad ~= focused -- the focused item's details are on the card
			bb.Enabled = show
			local adornee = bb.Adornee
			if show and adornee and adornee:IsA("Attachment") then
				local world = adornee.WorldPosition + bb.StudsOffsetWorldSpace
				local p = camera:WorldToViewportPoint(world)
				local fade = 0
				if p.Z > 0 then
					local w, h = bb.Size.X.Offset, bb.Size.Y.Offset
					local centre = Vector2.new(p.X, p.Y - bb.SizeOffset.Y * h)
					local lo, hi = centre - Vector2.new(w, h) / 2, centre + Vector2.new(w, h) / 2
					-- (B, 2026-12-04, ShopFocus) and where the shown game-pass card and its bubble are
					if overlapsHud(lo, hi) or ShopFocus.blocked("Rack", lo, hi) then
						fade = 1
					end
				end
				local now = fadeNow[bb] or 0
				if math.abs(now - fade) > 0.01 then
					setFade(bb, now + (fade - now) * 0.35)
				elseif now ~= fade then
					setFade(bb, fade)
				end
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Loops and signals
----------------------------------------------------------------------------------------------------

local hudAt, focusAt, plaqueAt = 0, 0, 0
local pulseT = 0
RunService.RenderStepped:Connect(function(dt: number)
	local now = os.clock()
	if now >= focusAt then
		focusAt = now + 0.06
		updateFocus()
	end
	if now >= hudAt then
		hudAt = now + 0.5
		rebuildHudRects()
	end
	updateLabels()
	stepTurning(dt)
	if plaquesDirty and now >= plaqueAt then
		plaqueAt = now + 0.3
		plaquesDirty = false
		plaques()
	end
	-- the NEXT plates breathe (not under reduced motion)
	pulseT += dt
	local reduced = false
	pcall(function()
		reduced = Feedback.reduced()
	end)
	local k = if reduced then 0.5 else (math.sin(pulseT * 3.2) + 1) / 2
	for _, pad in pads do
		local plate = pad.Plate
		if pad.State == "next" and plate then
			plate.Color = (PLATE.next[1] :: Color3):Lerp(NEXT_GLOW, k)
		end
	end
end)

player:GetAttributeChangedSignal("Tokens"):Connect(function()
	paintPrices()
	refreshCard()
end)
for _, key in { "ToolsOwned", "Tool", "BagsOwned", "BagId", "WeaponsOwned", "Weapon", "Gear" } do
	player:GetAttributeChangedSignal(key):Connect(function()
		task.delay(0.1, refreshCard)
	end)
end
local function syncMenu()
	if inMenu() then
		hideCard()
	end
	for _, pad in pads do
		if pad.Label then
			pad.Label.Enabled = not inMenu()
		end
	end
	for _, g in plaqueGuis do
		g.Enabled = not inMenu()
	end
end
player:GetAttributeChangedSignal("InMenu"):Connect(syncMenu)
player:GetAttributeChangedSignal("InCutscene"):Connect(syncMenu)
-- (B, 2026-12-19, phone UI; round-3 tester: the furnace card stuck out beside the REVIVE window, this card can the same way)
-- knocked down, on every device: the card goes at once and showCard draws none; back up, the focused pad's card is drawn
-- again while its prompt still shows, one deferred step later (as the HUD comes back)
local function syncDowned()
	if knockedOut() then
		hideCard()
		return
	end
	task.defer(function()
		local pad = focused
		local p = pad and pad.Prompt
		if p and not knockedOut() and not inMenu() and not cardRoot and p.Enabled and promptUp[p] then
			showCard(p, promptInputs[p] or cardInput)
		end
	end)
end
player:GetAttributeChangedSignal("Downed"):Connect(syncDowned)
player:GetAttributeChangedSignal("ReviveCard"):Connect(syncDowned)
if RACK_V2 then
	player:GetAttributeChangedSignal("InRackView"):Connect(syncMenu) -- (B, 2026-12-18, RackV2)
end

-- (A, 2026-12-04, item 3) the pick moved to another rack (or off the racks): the NEXT cards of the two racks are built
-- again. Checked once per frame at most, after any change of this player's attributes (tokens, owned items, levels).
local bestPending = false
player.AttributeChanged:Connect(function()
	if bestPending then
		return
	end
	bestPending = true
	task.defer(function()
		bestPending = false
		local kind = pickKind()
		if kind == bestKind then
			return
		end
		local old = bestKind
		bestKind = kind
		for _, pad in pads do
			if pad.State == "next" and (pad.Rack.Kind == old or pad.Rack.Kind == kind) then
				buildLabel(pad)
			end
		end
	end)
end)
