--!strict
-- PassSpotClient (Agent A, 2026-12-03, record A-2026-12-03-four-adjustments): the game-pass podiums as this player sees
-- them (the podiums, their prompts and the buy path: ServerScriptService/PassSpotService).
--   * a floating card over each podium (no rack window, user 2026-11-17): the pass's colour chip, icon, name, what it
--     does (RobuxShopConfig Text) and its live Robux price (WH_LobbyRobux attribute Price_<Key>, from RobuxShopClient);
--     an owned pass reads OWNED and its prompt is off on this client. The full card shows only with the character
--     near the podium (NEAR_IN / NEAR_OUT); further away a slim pill (icon, name, price), so the cards never hide the
--     lobby's heist pads or wall the vault door off;
--   * the featured podium shows the first of STARTER PACK / HIGH ROLLER the player does not own (both owned: HIGH
--     ROLLER, OWNED), with that pass's icon and colour on the medallion;
--   * the medallion turns and bobs from its "Rest" attribute (a per-part rest pose: streaming never makes it drift);
--     still under Reduce Effects / reduced motion;
--   * cards and prompts are off in cutscenes, the tutorial (TutStep > 0) and, outside the lobby, while InMenu. In the
--     lobby InMenu stays true while the player walks (MainMenu), so there it does not hide them; open windows cover
--     the cards anyway. The camera type is not used: the heist's camera is Scriptable at times during play. A card
--     ends at CARD_DISTANCE (no fade: GroupTransparency is not drawn inside a BillboardGui, UI Style Guide note).
--     The ScreenGui is WH_ so MainMenu does not switch it off in the lobby;
--   * a podium purchase plays the Purchase cue, a closed prompt says PURCHASE CANCELLED (RobuxShopClient says so only
--     while its window is open).
-- Agent B, 2026-12-04 (record B-2026-12-04-pass-display-cases; user: the podium was ugly, the passes go where they
-- matter, none in the lobby): the podiums are now glass display cases (WeekendHeist/tools/passcase_builder.lua). Each
-- holds the pass's 3D object as a Model "Display_<Key>" on an anchored "Root" (attribute Rest; the other parts are
-- welded to it), turned here instead of the old Medallion; the live price (or OWNED) is written on the case's own
-- plaque (PricePlate.Price.Row); the floating card shows only near the case (the lit header already names the pass,
-- so there is no far pill any more).
-- Agent B, 2026-12-04 v2 (record B-2026-12-04-pass-cases-smaller-images; user: smaller cases with the pass images):
-- the cases are 3/4 size and show the pass's own Roblox icon on a medallion. A display Root with the attribute Sway
-- (radians) sways by that much either side of the front instead of spinning, so the image keeps facing the player.
-- Agent B, 2026-12-04 v3 (record B-2026-12-04-pass-stands-chip; user: the card vanished when walking up to buy): a
-- LabelAt with the Vector2 attribute CardSizeOffset sets the card's SizeOffset (the giant-chip stands put the card
-- beside the chip at eye level: a card above a raised chip was off the top of a first-person view up close). Without
-- the attribute the card stands on LabelAt as before. The stands have no price plaque any more (the card shows it).
-- Agent B, 2026-12-04 (record B-2026-12-04-shop-ui-focus; user: the tool and game-pass UIs overlapped, "in base
-- all'item o gamepass che sei piu vicino ti si apre la ui"): one card at a time. Of the stands in card range only the
-- nearest shows its card and prompt (a nearer one takes over FOCUS_MARGIN studs early), and it is offered to
-- Shared/ShopFocus against RackDisplay's focused rack pad: when the pad is nearer, no stand shows. The shown card and
-- bubble's screen area goes to ShopFocus too, so the racks' floating labels fade there.
-- Agent A, 2026-12-07 (record A-2026-12-07-fix-list; user: "ui e proximity prompt gamepass devono avere stessa distanza /
-- rendere i gamepass un po piu evidenziati", then "anche in certi i colori devono avere contrasto rispetto allo sfondo, e
-- magari anche un bordo andrebbe bene, Contorno luminoso"):
--   * the card shows at the prompt's own reach: the character within the prompt's MaxActivationDistance (9) of its
--     attachment, the distance Roblox uses for the bubble, so card and bubble come and go together (NEAR_SLACK studs
--     later on the way out). Was: the card from 12 studs flat from the chip, the bubble only at 9;
--   * every chip gets a thick black rim (a local part welded behind it: the orange and gold chips on the yellow floor and
--     the pink and purple ones on the purple walls stand out), and a pass not owned yet a glowing white outline
--     (a Highlight on its Display model, pulsing; steady under reduced motion).
-- Agent A, 2026-12-07 (record A-2026-12-07-pass-stand-ui; user: "togli dalla ui del gampass la scritta game pass, fai in
-- modo che sono interagibili da piu lontano di adesso e migliora la ui in modo che non ci sia il proximity prompt, tutta ui
-- self made deve essere"; the mockup approved, a 14-stud reach, buying on the card's own button):
--   * the stands' prompts are Style Custom with MaxActivationDistance 14 (set on the stands): Roblox draws nothing, the
--     engine still handles E, the gamepad's X, touch and one prompt per key against the racks;
--   * the card is ours (no CanvasGroup, no far pill): the pass's colour band with the name (no GAME PASS chip; an offer's
--     Pill, e.g. VIP's FOREVER, is a small gold tag on the top edge), the icon over the corner, the perk, and a BUY button
--     with a lip, the key Roblox would show (PromptShown's input type, else the last input: E, the gamepad's X image, no
--     key on touch) and the Robux price. A click or tap fires the prompt (InputHoldBegin/End), so PassSpotService's checks
--     stay the only buy path; the button pops on every press. Owned: a flat gold OWNED button. The card is designed
--     on the 750-high view the mockup was approved on and follows the HUD's scale from there (Device.hudScale / 0.7,
--     0.8 to 1.3): phones 0.83-1, a 1080 screen 1.3; the BUY button grows from its centre on hover.
-- Agent A, 2026-12-07 (record A-2026-12-07-card-on-top-burn-zone; user: "fai in modo che la ui sia sempre visibile anche
-- se collida con qualcosa che sia altra ui od oggetti della mappa"): the card is no longer a BillboardGui. It is a Frame
-- in WH_PassSpotCards (DisplayOrder 35: over the HUD, 5-12, and every world label; under the windows, 40+), placed each
-- frame over the stand's LabelAt the way the billboard was (CardSizeOffset works the same), so walls, chips and the
-- player's own arms never cover it. It leaves the screen with its stand (since the fix list 2, not kept inside) and hides while LabelAt is behind
-- the camera.
-- Agent B, 2026-12-19 (phone UI; the user's choices: "Smaller pass display cases", "Two taps on phones"):
--   * on a touch phone (touch + compact view) the card shows only after the character stands in reach (slower than
--     STAND_SPEED) for 0.5 s; on every device it hides 0.4 s after the character leaves (walking past flashed it).
--     (B, 2026-12-19, phone UI) PC and gamepad (and touch tablets) have no standing wait: the card, and E / X, at once
--     within the prompt's 14 studs, as before this pass (the 0.5 s wait on every device made E / X wait for it);
--   * on a touch phone the reach is 8 studs (was the prompt's 14; PC and gamepad keep 14, the user's 2026-12-07 ask); on
--     a compact view the card is 3/4 of its size with no 0.8 floor (~155 x 109 pt on a 360-375 px high phone, was 207 x 146);
--   * on touch the first tap on BUY arms it for 3 s (TAP AGAIN, pressed in, a click) and only a second tap fires the
--     prompt; a card that just showed takes no tap for 0.6 s; E, a click and the gamepad as before;
--   * WH_PassSpotCards stays under the HUD's notice line (WH_Notice).

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any -- (A, 2026-12-13) TOKEN LEVELS
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local ShopFocus = require(Shared:WaitForChild("ShopFocus")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local ROBUX = "rbxasset://textures/ui/common/robux.png"
local STAR = "rbxassetid://140461427372196" -- FolkStudUI.ART.star
local FEATURED = { "StarterPack", "HighRoller" } -- as PassSpotService
local CARD_DISTANCE = 60
local NEAR_IN = 14 -- studs: the card's reach when a stand has no prompt (A, 2026-12-07: the prompt's own reach otherwise, 14)
local NEAR_SLACK = 0.3 -- studs: the card stays this much past the reach on the way out (no flicker at the edge)
-- (B, 2026-12-19, phone UI) on a touch phone (touch + compact) the card shows after the character stands in reach (slower
-- than STAND_SPEED studs/s) for DWELL_IN s and the reach is PHONE_REACH studs (PC / gamepad: at once, the prompt's reach);
-- on every device it hides DWELL_OUT s after the character leaves; on touch the first
-- tap on BUY arms it for ARM_TIME s and a card that just showed takes no tap for SETTLE s
local DWELL_IN, DWELL_OUT, STAND_SPEED, PHONE_REACH = 0.5, 0.4, 8, 8
local ARM_TIME, SETTLE = 3, 0.6
local RIM_COLOR = Color3.fromRGB(17, 12, 24)
local GLOW_COLOR = Color3.new(1, 1, 1)
local CARD_SIZE = UDim2.fromOffset(250, 176) -- (A, 2026-12-07) the card with its own BUY button
local function cardScale(): number -- (A, 2026-12-07) the HUD's scale, 1 on the 750-high view of the approved mockup
	local ok, v = pcall(Device.hudScale)
	local k = (if ok and typeof(v) == "number" then v else 0.7) / 0.7
	-- (B, 2026-12-19, phone UI; user: "Smaller pass display cases") a compact view: 3/4 of it, no 0.8 floor (~155 x 109 pt
	-- on a 360-375 px high phone, was 207 x 146)
	local okC, compact = pcall(Device.compact)
	if okC and compact == true then
		return math.clamp(k * 0.75, 0.5, 1)
	end
	return math.clamp(k, 0.8, 1.3)
end
local TURN_DISTANCE = 160 -- medallions further than this from the camera stay still
local SPIN, BOB = 1.1, 0.18 -- rad/s, studs
local FOCUS_MARGIN = 0.75 -- studs: another stand must be this much nearer to take the card over

local function hex(h: string): Color3
	return Color3.fromHex(h)
end
-- FolkStudUI.COLOR (top, middle, dark) for the shop cards' colours (RobuxShopConfig Color)
local PAL: { [string]: { Color3 } } = {
	purple = { hex("CC00FF"), hex("8A00F0"), hex("5E00B0") },
	green = { hex("A8FF00"), hex("2BE000"), hex("129E00") },
	orange = { hex("FFA200"), hex("D96A00"), hex("8F4600") },
	hudBlue = { hex("2FD0FF"), hex("0A9CF0"), hex("0564AF") },
	hudShop = { hex("FFC800"), hex("FF8A00"), hex("A3530C") },
	hudPurple = { hex("C830FF"), hex("9312E4"), hex("5E00B0") },
	gold = { hex("FFD500"), hex("FF9A00"), hex("B86A00") },
}
-- RackDisplay's card colours (the game's floating labels)
local LIME = { Color3.fromRGB(166, 242, 90), Color3.fromRGB(88, 194, 31) }
local GOLD = { Color3.fromRGB(255, 240, 122), Color3.fromRGB(255, 180, 31) }
local BODY = { Color3.fromRGB(61, 22, 112), Color3.fromRGB(38, 10, 66) }
local PERK = Color3.fromRGB(255, 236, 170)
local BUY_LIME = PAL.green -- (A, 2026-12-07) the BUY button: the kit's burning lime, its dark step for the lip

local function icon(item: any): string
	if typeof(item.Art) == "string" then
		return item.Art -- (A, 2026-12-13) a TOKEN LEVELS pass: its own level icon
	end
	if item.Icon == "star" then
		return STAR
	end
	local v = uiIcons:GetAttribute(item.Icon)
	return if typeof(v) == "string" then v else ""
end
local function palette(item: any): { Color3 }
	return PAL[item.Color or "gold"] or PAL.gold
end
local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
end
local function hiddenNow(): boolean
	local tut = player:GetAttribute("TutStep")
	return player:GetAttribute("InCutscene") == true
		or (typeof(tut) == "number" and tut > 0)
		or (player:GetAttribute("InMenu") == true and player:GetAttribute("InLobby") ~= true)
		-- (B, 2026-12-19, phone UI; round-3 tester: the prompt cards stuck out beside the REVIVE window) knocked down, on every
		-- device: the server's Downed or ReviveClient's local ReviveCard (the card and the prompt come back with the next frame)
		or player:GetAttribute("Downed") == true or player:GetAttribute("ReviveCard") == true
end
local function owns(key: string): boolean
	return player:GetAttribute("Pass_" .. key) == true
end
local function bundleOwned(item: any): boolean
	if not item.Includes then
		return false
	end
	for _, k in item.Includes do
		if not owns(k) then
			return false
		end
	end
	return true
end
local function resolve(key: string): string
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) the TOKEN LEVELS case shows this player's next level (all 5:
	-- the last one, as owned), as PassSpotService sells it
	local family = Config.ByKey[key]
	if family and family.Levels then
		return ShopPrice.NextTokenKey(player) or family.Levels[#family.Levels]
	end
	if key ~= "Featured" then
		return key
	end
	for _, k in FEATURED do
		local item = Config.ByKey[k]
		if item and Config.OnSale(item) and not owns(k) and not bundleOwned(item) then
			return k
		end
	end
	return FEATURED[#FEATURED]
end
-- (A, 2026-12-13) the case's Display model for a shown pass: a level pass shows its card's (Display_TokenLevels)
local function displayName(key: string): string
	local item = Config.ByKey[key]
	return "Display_" .. (if item and item.Family then item.Family else key)
end

local robuxGui: Instance? = nil
local function priceOf(key: string): number?
	local g = robuxGui
	local v = g and g:GetAttribute("Price_" .. key)
	return if typeof(v) == "number" then v else nil
end

----------------------------------------------------------------------------------------------------
-- Small UI builders (the kit look: Fredoka, black outlines, plum body; no stud texture)
----------------------------------------------------------------------------------------------------

local function stroke(parent: Instance, thickness: number, color: Color3?)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color or Color3.new(0, 0, 0)
	s.Parent = parent
	return s
end
local function gradient(parent: Instance, c0: Color3, c1: Color3)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(c0, c1)
	g.Parent = parent
end
local function text(parent: Instance, value: string, size: UDim2, pos: UDim2, maxSize: number, color: Color3?, outline: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = size
	t.Position = pos
	t.FontFace = FONT
	t.Text = value
	t.TextScaled = true
	t.TextWrapped = true
	t.TextColor3 = color or Color3.new(1, 1, 1)
	t.Parent = parent
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.MinTextSize = 8
	c.Parent = t
	if outline then
		local s = stroke(t, outline)
		s.LineJoinMode = Enum.LineJoinMode.Round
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
	local s = stroke(f, 2.5)
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	gradient(f, c0, c1)
	return f
end
local function frame(parent: Instance, name: string, size: UDim2, pos: UDim2, color: Color3): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end
local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end
local function rim(parent: Instance, thickness: number)
	stroke(parent, thickness).ApplyStrokeMode = Enum.ApplyStrokeMode.Border
end

----------------------------------------------------------------------------------------------------
-- Podiums
----------------------------------------------------------------------------------------------------

type Spot = {
	Model: Model,
	Key: string, -- the podium's PassKey ("Featured" for the lobby's offer)
	Shown: string, -- the pass it sells now
	Look: string, -- what its card and case were last drawn for
	Medal: BasePart?, -- the Root of the shown pass's Display model (turned each frame)
	Rest: CFrame?,
	Sway: number?, -- the shown Display Root's Sway attribute: sway instead of spin (an image medallion)
	Prompt: ProximityPrompt?,
	LabelAt: Attachment?,
	Label: Frame?, -- (A, 2026-12-07) the card's holder on the screen (was a BillboardGui)
	Off: Vector2?, -- the card's offset from LabelAt in card sizes (LabelAt CardSizeOffset; default 0, 0.5)
	Card: Frame?,
	Badge: Frame?, -- (A, 2026-12-07) the key drawn on the BUY button
	BuyText: TextLabel?,
	Press: UIScale?, -- the BUY button's press and hover scale
	InputType: Enum.ProximityPromptInputType?, -- how Roblox shows this stand's prompt now (PromptShown), nil when hidden
	Near: boolean,
	Phase: number,
	InAt: number?, -- (B, 2026-12-19, phone UI) since when the character stands in reach (nil: out, or moving)
	OutAt: number?, -- since when it is out of reach while the card shows
	ArmedUntil: number, -- touch: BUY takes its second tap until then (0: not armed)
	SettleUntil: number, -- touch: taps wait until then (the card just showed)
}
local spots: { [Model]: Spot } = {}
local focusSpot: Spot? = nil -- the one stand whose card and prompt may show (nearest, and nearer than the racks' pick)
local function showing(spot: Spot): boolean
	return spot.Near and spot == focusSpot and not hiddenNow()
end
local cardsGui = Instance.new("ScreenGui")
cardsGui.Name = "WH_PassSpotCards"
cardsGui.ResetOnSpawn = false
cardsGui.DisplayOrder = 35 -- (A, 2026-12-07) over the HUD (5-12) and the world labels, under the windows (40+)
cardsGui.IgnoreGuiInset = true -- viewport pixels, as WorldToViewportPoint gives them
cardsGui.ScreenInsets = Enum.ScreenInsets.None
cardsGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
cardsGui.Parent = playerGui
-- (B, 2026-12-19, phone UI) always under the HUD's notice line (WH_Notice, DisplayOrder 70)
local function underNotice()
	local n = playerGui:FindFirstChild("WH_Notice")
	if n and n:IsA("ScreenGui") and cardsGui.DisplayOrder >= n.DisplayOrder then
		cardsGui.DisplayOrder = n.DisplayOrder - 1
	end
end
underNotice()
playerGui.ChildAdded:Connect(function(c: Instance)
	if c.Name == "WH_Notice" then
		task.defer(underNotice)
	end
end)
-- (B, 2026-12-19, phone UI; user: "Two taps on phones") the armed BUY button: TAP AGAIN, pressed in (untilT 0: BUY again)
local function armSpot(spot: Spot, untilT: number)
	spot.ArmedUntil = untilT
	local on = untilT > 0
	local word, press = spot.BuyText, spot.Press
	if word then
		word.Text = if on then "TAP AGAIN" else "BUY"
		word.Size = UDim2.fromOffset(if on then 108 else 60, 30)
	end
	if press then
		press.Scale = if on then 0.94 else 1
	end
end

-- (A, 2026-12-07, record A-2026-12-07-card-on-top-burn-zone) the card on the screen over its stand's LabelAt, as the
-- billboard sat (Off = its SizeOffset: 0, 0.5 = bottom edge on the point; 0.5, 0 = left edge), leaving the
-- screen with its stand (A, fix list 2); hidden while not showing or while LabelAt is behind the camera. Returns its rect (viewport px) when shown.
local function placeCard(spot: Spot, cam: Camera?): Rect?
	local holder, la = spot.Label, spot.LabelAt
	if not holder then
		return nil
	end
	local want = showing(spot)
	local rect: Rect? = nil
	if want and cam and la then
		local p = cam:WorldToViewportPoint(la.WorldPosition)
		if p.Z > 0 then
			local size = Vector2.new(holder.Size.X.Offset, holder.Size.Y.Offset)
			local off = spot.Off or Vector2.new(0, 0.5)
			-- (A, 2026-12-07 later, record A-2026-12-07-fix-list-2; user: "non deve apparire sul lato dello schermo quando e
			-- un po fuori inquadratura") no longer kept inside the screen: the card stays on its stand and leaves the screen
			-- with it, as the old billboard did
			local x = p.X - size.X * (0.5 - off.X)
			local y = p.Y - size.Y * (0.5 + off.Y)
			holder.Position = UDim2.fromOffset(x, y)
			rect = Rect.new(x, y, x + size.X, y + size.Y)
		else
			want = false
		end
	end
	if holder.Visible ~= want then
		holder.Visible = want
		-- (B, 2026-12-19, phone UI) shown or hidden: an armed BUY disarms; a card that just showed takes no tap for SETTLE s
		if spot.ArmedUntil > 0 then
			armSpot(spot, 0)
		end
		if want then
			spot.SettleUntil = os.clock() + SETTLE
		end
	end
	if not want and spot.Press and spot.Press.Scale ~= 1 then
		spot.Press.Scale = 1 -- (a hover the card hid under never got its MouseLeave)
	end
	return rect
end

-- the case for the shown pass: its 3D object visible (a featured case hides the other offer's), the colour band and
-- the light in the pass's colour, the price plaque (live price, or OWNED)
local function paintModel(spot: Spot, item: any, owned: boolean, price: number?)
	local pal = palette(item)
	spot.Medal = nil
	spot.Rest = nil
	spot.Sway = nil
	for _, d in spot.Model:GetChildren() do
		if d:IsA("Model") and d.Name:sub(1, 8) == "Display_" then
			local shown = d.Name == displayName(item.Key)
			for _, p in d:GetDescendants() do
				if p:IsA("BasePart") then
					p.LocalTransparencyModifier = if shown then 0 else 1
				end
			end
			local root = d:FindFirstChild("Root")
			local rest = root and root:GetAttribute("Rest")
			-- (A, 2026-12-07) the black rim behind the chip, and the glowing outline while the pass is not owned
			local chip = d:FindFirstChild("ChipBody")
			if shown and chip and chip:IsA("BasePart") and not d:FindFirstChild("ChipRim") then
				local rim = Instance.new("Part")
				rim.Name = "ChipRim"
				rim.Shape = Enum.PartType.Cylinder
				rim.Size = Vector3.new(chip.Size.X * 0.92, chip.Size.Y + 0.5, chip.Size.Z + 0.5)
				rim.CFrame = chip.CFrame
				rim.Color = RIM_COLOR
				rim.Material = Enum.Material.SmoothPlastic
				rim.Anchored, rim.CanCollide, rim.CanQuery, rim.CanTouch, rim.CastShadow = false, false, false, false, false
				rim.Massless = true
				local weld = Instance.new("WeldConstraint")
				weld.Part0, weld.Part1 = rim, chip
				weld.Parent = rim
				rim.Parent = d
			end
			local glow = d:FindFirstChild("PassGlow")
			if shown and not owned then
				if not glow then
					local h = Instance.new("Highlight")
					h.Name = "PassGlow"
					h.Adornee = d
					h.DepthMode = Enum.HighlightDepthMode.Occluded
					h.FillTransparency = 1
					h.OutlineColor = GLOW_COLOR
					h.OutlineTransparency = 0
					h.Parent = d
					if not reduced() then
						game:GetService("TweenService"):Create(h, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { OutlineTransparency = 0.6 }):Play()
					end
				end
			elseif glow then
				glow:Destroy()
			end
			-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; user approved) no glowing outline in the tutorial
			local lit = d:FindFirstChild("PassGlow")
			if lit and lit:IsA("Highlight") then
				local tut = player:GetAttribute("TutStep")
				lit.Enabled = not (typeof(tut) == "number" and tut > 0)
			end
			if shown and root and root:IsA("BasePart") and typeof(rest) == "CFrame" then
				spot.Medal = root
				spot.Rest = rest
				local sway = root:GetAttribute("Sway")
				spot.Sway = if typeof(sway) == "number" then sway else nil
			elseif root and root:IsA("BasePart") and typeof(rest) == "CFrame" then
				root.CFrame = rest
			end
		end
	end
	local plate = spot.Model:FindFirstChild("Plate")
	if plate and plate:IsA("BasePart") then
		plate.Color = pal[1]
	end
	local cushion = spot.Model:FindFirstChild("Cushion")
	local la = cushion and cushion:FindFirstChild("LightAt")
	local light = la and la:FindFirstChildOfClass("PointLight")
	if light then
		light.Color = pal[1]
	end
	local plaque = spot.Model:FindFirstChild("PricePlate")
	local row = plaque and plaque:FindFirstChild("Price") and plaque.Price:FindFirstChild("Row")
	local ic = row and row:FindFirstChild("Icon")
	local tx = row and row:FindFirstChild("Text")
	if ic and ic:IsA("ImageLabel") and tx and tx:IsA("TextLabel") then
		if owned then
			ic.Visible = false
			tx.Text = "OWNED"
			tx.TextColor3 = GOLD[1]
		elseif price then
			ic.Visible = true
			tx.Text = tostring(price)
			tx.TextColor3 = Color3.fromRGB(140, 255, 90)
		else
			ic.Visible = false
			tx.Text = "BUY" -- (A, 2026-12-07: no GAME PASS writing, user)
			tx.TextColor3 = Color3.fromRGB(140, 255, 90)
		end
	end
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels; approved mockup) TOKEN LEVELS: this player's own next level
	-- on the case (on this client only): its icon on the chip and "TOKENS 1.4X → 1.6X" on the header; all 5: the 2X icon
	-- and "TOKENS MAX 2X"
	if item.Family then
		local lv = ShopPrice.TokenLevel(player)
		local words = if lv >= 5 then "TOKENS MAX 2X" else "TOKENS " .. ShopPrice.TokenText(lv) .. " → " .. ShopPrice.TokenText(lv + 1)
		for _, d in spot.Model:GetDescendants() do
			local p = d.Parent
			if p and d:IsA("TextLabel") and (p.Name == "NameFront" or p.Name == "NameBack") then
				d.Text = words
			elseif p and d:IsA("ImageLabel") and (p.Name == "IconFront" or p.Name == "IconBack") and typeof(item.Art) == "string" then
				d.Image = item.Art
			end
		end
	end
end

-- the card only near the stand (the chip itself names the pass from afar)
local function applyMode(spot: Spot)
	local bb, card = spot.Label, spot.Card
	if bb and card then
		local k = cardScale()
		bb.Size = UDim2.fromOffset(CARD_SIZE.X.Offset * k, CARD_SIZE.Y.Offset * k)
		local fit = card:FindFirstChild("Fit")
		if fit and fit:IsA("UIScale") then
			fit.Scale = k
		end
		card.Visible = true
		placeCard(spot, workspace.CurrentCamera)
	end
end

-- (A, 2026-12-07) the key on the BUY button: the input Roblox shows the prompt for (PromptShown); while it is not shown,
-- the player's last input. Touch: no key, the button is tapped.
local function inputKind(spot: Spot): string
	local it = spot.InputType
	if it == Enum.ProximityPromptInputType.Touch then
		return "Touch"
	elseif it == Enum.ProximityPromptInputType.Gamepad then
		return "Gamepad"
	elseif it == Enum.ProximityPromptInputType.Keyboard then
		return "Keyboard"
	end
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Touch"
	elseif string.sub(last.Name, 1, 7) == "Gamepad" then
		return "Gamepad"
	end
	return "Keyboard"
end
local function paintBadge(spot: Spot)
	local badge, word = spot.Badge, spot.BuyText
	if not badge or not word then
		return
	end
	local key = badge:FindFirstChild("Key")
	local pad = badge:FindFirstChild("Pad")
	local outline = badge:FindFirstChildOfClass("UIStroke")
	if not (key and key:IsA("TextLabel") and pad and pad:IsA("ImageLabel") and outline) then
		return
	end
	local kind = inputKind(spot)
	local prompt = spot.Prompt
	badge.Visible = kind ~= "Touch"
	word.Position = if kind == "Touch" then UDim2.new(0, 16, 0.5, -15) else UDim2.new(0, 46, 0.5, -15)
	if kind == "Gamepad" then
		local art = UserInputService:GetImageForKeyCode(if prompt then prompt.GamepadKeyCode else Enum.KeyCode.ButtonX)
		pad.Image = art
		pad.Visible = art ~= ""
		key.Visible = art == ""
		key.Text = "X"
		badge.BackgroundTransparency = if art ~= "" then 1 else 0
		outline.Enabled = art == ""
	else
		local code = if prompt then prompt.KeyboardKeyCode else Enum.KeyCode.E
		local named = UserInputService:GetStringForKeyCode(code)
		key.Text = if named ~= "" then string.upper(named) else code.Name
		key.Visible = true
		pad.Visible = false
		badge.BackgroundTransparency = 0
		outline.Enabled = true
	end
end
local function pop(spot: Spot)
	local scale = spot.Press
	if scale then
		scale.Scale = 0.88
		TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end
-- a click or tap on BUY fires the stand's prompt, as E would (PassSpotService checks and opens Roblox's window)
local function pressBuy(spot: Spot)
	local prompt = spot.Prompt
	if not prompt or not prompt.Enabled or not showing(spot) then
		return
	end
	prompt:InputHoldBegin()
	task.defer(function()
		prompt:InputHoldEnd()
	end)
end

local function buildCard(spot: Spot, item: any, owned: boolean, price: number?)
	spot.ArmedUntil = 0 -- (B, 2026-12-19, phone UI) a new card starts on BUY
	if spot.Label then
		spot.Label:Destroy()
		spot.Label = nil
		spot.Card = nil
		spot.Badge = nil
		spot.BuyText = nil
		spot.Press = nil
	end
	if not spot.LabelAt then
		return
	end
	local pal = palette(item)
	local white = Color3.new(1, 1, 1)
	-- (A, 2026-12-07) a Frame on the screen, placed over LabelAt by placeCard (was a BillboardGui on LabelAt)
	local bb = Instance.new("Frame")
	bb.Name = spot.Model.Name
	bb.BackgroundTransparency = 1
	bb.Size = CARD_SIZE
	bb.Active = true -- a click on the card is the card's, not the tool's
	bb.Visible = false
	-- its bottom edge sits on the medallion's top, unless the stand sets its own offset (LabelAt CardSizeOffset)
	local so = (spot.LabelAt :: Attachment):GetAttribute("CardSizeOffset")
	spot.Off = if typeof(so) == "Vector2" then so else Vector2.new(0, 0.5)
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.BackgroundTransparency = 1
	card.Size = CARD_SIZE -- design pixels; the Fit UIScale (applyMode) sizes it with the billboard
	card.Parent = bb
	local fit = Instance.new("UIScale")
	fit.Name = "Fit"
	fit.Parent = card
	spot.Card = card
	-- the body (plum, black outline) with the pass's colour band carrying the name: no GAME PASS chip (user)
	local body = frame(card, "Body", UDim2.new(1, -10, 1, -22), UDim2.fromOffset(6, 14), white)
	corner(body, UDim.new(0, 14))
	rim(body, 3.5)
	gradient(body, BODY[1], BODY[2])
	local band = frame(body, "Band", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), white)
	corner(band, UDim.new(0, 14))
	gradient(band, pal[1], pal[2])
	frame(band, "Square", UDim2.new(1, 0, 0, 14), UDim2.new(0, 0, 1, -14), pal[2]) -- the band's lower corners square
	frame(body, "Rule", UDim2.new(1, 0, 0, 3), UDim2.fromOffset(0, 40), Color3.new(0, 0, 0))
	-- (A, 2026-12-13) TOKEN LEVELS: all 5 owned reads TOKENS MAX 2X
	local title = if item.Family and owned then "TOKENS MAX 2X" else string.upper(item.Name)
	local name = text(band, title, UDim2.new(1, -78, 1, -8), UDim2.fromOffset(70, 4), 24, nil, 3)
	name.TextXAlignment = Enum.TextXAlignment.Left
	-- the icon on a disc in the pass's colour, over the top-left corner
	local disc = frame(card, "Icon", UDim2.fromOffset(64, 64), UDim2.fromOffset(-4, -2), white)
	disc.ZIndex = 3
	corner(disc, UDim.new(1, 0))
	rim(disc, 3.5)
	gradient(disc, pal[1], pal[3])
	image(disc, icon(item), UDim2.fromOffset(50, 50), UDim2.fromOffset(7, 7))
	-- an offer's own tag ("FOREVER") on the top edge
	if typeof(item.Pill) == "string" then
		local tag = pill(card, UDim2.fromOffset(92, 22), UDim2.new(1, -102, 0, 3), GOLD[1], GOLD[2])
		tag.Name = "Tag"
		tag.ZIndex = 3
		text(tag, item.Pill, UDim2.new(1, -10, 1, -4), UDim2.fromOffset(5, 2), 14, nil, 2)
	end
	local perk = text(body, item.Text, UDim2.new(1, -24, 0, 40), UDim2.fromOffset(12, 50), 17, PERK, 2)
	perk.Name = "Perk"
	perk.TextXAlignment = Enum.TextXAlignment.Left
	perk.TextYAlignment = Enum.TextYAlignment.Top
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels; approved mockup) TOKEN LEVELS: "Your tokens 1.4X → 1.6X
	-- forever" (the next multiplier in yellow) and 5 small level bars (owned gold, the next one white)
	if item.Family then
		local lv = ShopPrice.TokenLevel(player)
		perk.RichText = true
		perk.Size = UDim2.new(1, -24, 0, 24)
		perk.Text = if lv >= 5 then "Your tokens: 2X forever"
			else "Your tokens " .. ShopPrice.TokenText(lv) .. ' → <font color="#FFE600">' .. ShopPrice.TokenText(lv + 1) .. "</font> forever"
		for i = 1, 5 do
			local bar = frame(body, "Level" .. i, UDim2.fromOffset(30, 12), UDim2.fromOffset(12 + (i - 1) * 34, 78),
				if i <= lv then Color3.fromRGB(255, 216, 74) elseif i == lv + 1 then white else Color3.fromRGB(80, 50, 120))
			corner(bar, UDim.new(0, 5))
			rim(bar, 2)
		end
	end
	-- the BUY button (lip, key, price); owned: a flat gold OWNED (a finished button: no lip, no key)
	local btn = Instance.new("Frame")
	btn.Name = "Buy"
	btn.BackgroundTransparency = 1
	btn.Size = UDim2.new(1, -24, 0, 46)
	btn.AnchorPoint = Vector2.new(0.5, 0.5) -- hover and press scale from the centre
	btn.Position = UDim2.new(0.5, 0, 1, -35)
	btn.Parent = body
	local press = Instance.new("UIScale")
	press.Parent = btn
	spot.Press = press
	if owned then
		local face = frame(btn, "Face", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), white)
		corner(face, UDim.new(0, 12))
		rim(face, 3)
		gradient(face, GOLD[1], GOLD[2])
		local check = uiIcons:GetAttribute("check")
		image(face, if typeof(check) == "string" then check else "", UDim2.fromOffset(26, 26), UDim2.new(0.5, -62, 0.5, -13))
		local done = text(face, "OWNED", UDim2.fromOffset(100, 30), UDim2.new(0.5, -30, 0.5, -15), 24, nil, 3)
		done.TextXAlignment = Enum.TextXAlignment.Left
	else
		local lip = frame(btn, "Lip", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 5), BUY_LIME[3])
		corner(lip, UDim.new(0, 12))
		rim(lip, 3)
		local face = frame(btn, "Face", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), white)
		corner(face, UDim.new(0, 12))
		rim(face, 3)
		gradient(face, BUY_LIME[1], BUY_LIME[2])
		local badge = frame(face, "Badge", UDim2.fromOffset(30, 30), UDim2.new(0, 8, 0.5, -15), white)
		corner(badge, UDim.new(0, 8))
		rim(badge, 2.5)
		local key = text(badge, "E", UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), 22, Color3.new(0, 0, 0))
		key.Name = "Key"
		local padArt = image(badge, "", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0))
		padArt.Name = "Pad"
		padArt.Visible = false
		spot.Badge = badge
		local word = text(face, "BUY", UDim2.fromOffset(60, 30), UDim2.new(0, 46, 0.5, -15), 24, nil, 3)
		word.Name = "Word"
		word.TextXAlignment = Enum.TextXAlignment.Left
		spot.BuyText = word
		if price then
			image(face, ROBUX, UDim2.fromOffset(24, 24), UDim2.new(1, -88, 0.5, -12))
			local pv = text(face, tostring(price), UDim2.fromOffset(56, 30), UDim2.new(1, -60, 0.5, -15), 24, nil, 3)
			pv.Name = "Price"
			pv.TextXAlignment = Enum.TextXAlignment.Left
		end
		local hit = Instance.new("TextButton")
		hit.Name = "Hit"
		hit.BackgroundTransparency = 1
		hit.Text = ""
		hit.AutoButtonColor = false
		hit.Size = UDim2.new(1, 0, 1, 5)
		hit.ZIndex = 5
		hit.Parent = btn
		hit.MouseEnter:Connect(function()
			press.Scale = 1.04
		end)
		hit.MouseLeave:Connect(function()
			press.Scale = 1
		end)
		hit.MouseButton1Down:Connect(function()
			press.Scale = 0.94
		end)
		hit.Activated:Connect(function(input: InputObject)
			press.Scale = 1
			-- (B, 2026-12-19, phone UI; user: "Two taps on phones") on touch the first tap arms BUY for ARM_TIME s (TAP AGAIN,
			-- pressed in, a click) and a second tap in that time fires the prompt; a click, E or the gamepad: at once
			local touch = if input then input.UserInputType == Enum.UserInputType.Touch else Device.input() == "touch"
			if touch then
				local t = os.clock()
				if t < spot.SettleUntil then
					return
				end
				if t >= spot.ArmedUntil then
					armSpot(spot, t + ARM_TIME)
					Feedback.play("Click")
					return
				end
				armSpot(spot, 0)
			end
			pressBuy(spot)
		end)
		paintBadge(spot)
	end
	bb.Parent = cardsGui
	spot.Label = bb
	applyMode(spot)
end

local function refresh(spot: Spot)
	local shown = resolve(spot.Key)
	local item = Config.ByKey[shown]
	if not item then
		return
	end
	spot.Shown = shown
	local owned = owns(shown) or bundleOwned(item)
	local price = priceOf(shown)
	local look = string.format("%s|%s|%s|%d", shown, tostring(owned), tostring(price), if item.Family then ShopPrice.TokenLevel(player) else 0)
	if look ~= spot.Look or not spot.Label then
		spot.Look = look
		paintModel(spot, item, owned, price)
		buildCard(spot, item, owned, price)
	end
	local hidden = hiddenNow()
	placeCard(spot, workspace.CurrentCamera)
	local prompt = spot.Prompt
	if prompt then
		prompt.ObjectText = item.Name
		prompt.Enabled = not hidden and not owned and spot == focusSpot
	end
end

local function refreshAll()
	for _, spot in spots do
		refresh(spot)
	end
end

local function addSpot(model: Instance)
	if not model:IsA("Model") or spots[model] or not model:IsDescendantOf(workspace) then
		return
	end
	local key = model:GetAttribute("PassKey")
	if typeof(key) ~= "string" then
		return
	end
	local anchor = model:WaitForChild("Anchor", 10)
	-- the case streams in whole (ModelStreamingMode Atomic); its Display models come with it
	local t0 = os.clock()
	while os.clock() - t0 < 10 and not model:FindFirstChild(displayName(resolve(key))) do
		task.wait(0.25)
	end
	if spots[model] or not model:IsDescendantOf(workspace) then
		return
	end
	local promptAt = anchor and anchor:FindFirstChild("PromptAt")
	local prompt = promptAt and promptAt:FindFirstChildOfClass("ProximityPrompt")
	local labelAt = anchor and anchor:FindFirstChild("LabelAt")
	local spot: Spot = {
		Model = model,
		Key = key,
		Shown = key,
		Look = "",
		Medal = nil, -- set by paintModel: the shown Display's Root
		Rest = nil,
		Sway = nil,
		Prompt = prompt,
		LabelAt = if labelAt and labelAt:IsA("Attachment") then labelAt else nil,
		Near = false,
		Phase = (model:GetPivot().Position.X * 0.37) % (2 * math.pi),
		ArmedUntil = 0,
		SettleUntil = 0,
	}
	spots[model] = spot
	refresh(spot)
end

local function removeSpot(model: Instance)
	local spot = spots[model :: Model]
	if spot then
		if spot.Label then
			spot.Label:Destroy()
		end
		spots[model :: Model] = nil
	end
end

CollectionService:GetInstanceAddedSignal("PassSpot"):Connect(function(m: Instance)
	task.spawn(addSpot, m)
end)
CollectionService:GetInstanceRemovedSignal("PassSpot"):Connect(removeSpot)
for _, m in CollectionService:GetTagged("PassSpot") do
	task.spawn(addSpot, m)
end

player.AttributeChanged:Connect(function(name: string)
	if name == "InMenu" or name == "InLobby" or name == "InCutscene" or name == "TutStep" or name:sub(1, 5) == "Pass_"
		or name == "Downed" or name == "ReviveCard" then -- (B, 2026-12-19, phone UI) knocked down / back up
		refreshAll()
	end
end)

-- the live prices come from RobuxShopClient about 2 s after joining
task.spawn(function()
	local g = playerGui:WaitForChild("WH_LobbyRobux", 60)
	if not g then
		return
	end
	robuxGui = g
	g.AttributeChanged:Connect(function(name: string)
		if name:sub(1, 6) == "Price_" then
			refreshAll()
		end
	end)
	refreshAll()
end)

-- turning medallions; the full card or the pill
RunService.RenderStepped:Connect(function()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local eye = cam.CFrame.Position
	local t = os.clock()
	local still = reduced()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local me = if root and root:IsA("BasePart") then root.Position else nil
	-- (B, 2026-12-19, phone UI) a touch phone's shorter reach and standing wait (touch + compact; PC, gamepad and touch
	-- tablets: at once within the prompt's reach, as before), and how fast the character moves (standing: under STAND_SPEED)
	local phone = Device.input() == "touch" and Device.compact()
	local speed = if root and root:IsA("BasePart") then Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude else 0
	for _, spot in spots do
		if spot.ArmedUntil > 0 and t >= spot.ArmedUntil then
			armSpot(spot, 0) -- (B, 2026-12-19, phone UI) the armed BUY ran out
		end
		local medal, rest = spot.Medal, spot.Rest
		if rest and me then
			-- (A, 2026-12-07) the prompt's own reach and distance (from its attachment to the character)
			local prompt = spot.Prompt
			local pa = prompt and prompt.Parent
			local from = if pa and pa:IsA("Attachment") then pa.WorldPosition elseif pa and pa:IsA("BasePart") then pa.Position else rest.Position
			local reach = if prompt then prompt.MaxActivationDistance else NEAR_IN
			if phone then
				reach = math.min(reach, PHONE_REACH) -- (B, 2026-12-19, phone UI) 8 studs on a phone (was the prompt's 14)
			end
			local dist = (me - from).Magnitude
			local inside = if spot.Near then dist <= reach + NEAR_SLACK else dist <= reach
			-- (B, 2026-12-19, phone UI) a touch phone: shown after standing in reach DWELL_IN s; every device: hidden DWELL_OUT s
			-- after leaving it (it flashed up on every walk past)
			local near = spot.Near
			if inside then
				spot.OutAt = nil
				if not near then
					if not phone then
						spot.InAt = nil
						near = true -- (B, 2026-12-19, phone UI) PC / gamepad: at once in reach (E / X answers with no wait)
					elseif speed <= STAND_SPEED then
						spot.InAt = spot.InAt or t
						near = t - (spot.InAt :: number) >= DWELL_IN
					else
						spot.InAt = nil
					end
				end
			else
				spot.InAt = nil
				if near then
					spot.OutAt = spot.OutAt or t
					near = t - (spot.OutAt :: number) < DWELL_OUT
				end
			end
			if near ~= spot.Near then
				spot.Near = near
				applyMode(spot)
			end
		else
			spot.InAt, spot.OutAt = nil, nil
			if spot.Near then
				spot.Near = false
				applyMode(spot)
			end
		end
		if medal and rest and medal.Parent then
			local d = (rest.Position - eye).Magnitude
			if still then
				if medal.CFrame ~= rest then
					medal.CFrame = rest
				end
			elseif d < TURN_DISTANCE then
				local turn = if spot.Sway then math.sin(t * SPIN * 0.55 + spot.Phase) * spot.Sway else t * SPIN + spot.Phase
				medal.CFrame = rest * CFrame.new(0, math.sin(t * 2 + spot.Phase) * BOB, 0) * CFrame.Angles(0, turn, 0)
			end
		end
	end
	-- (B, 2026-12-04, ShopFocus) one card at a time: the nearest stand in card range, against the racks' focused pad
	local pick: Spot?, pickD = nil, math.huge
	if me and not hiddenNow() then
		for _, spot in spots do
			local rest = spot.Rest
			if spot.Near and rest then
				local d = Vector3.new(me.X - rest.X, 0, me.Z - rest.Z).Magnitude
				if spot == focusSpot then
					d -= FOCUS_MARGIN
				end
				if d < pickD then
					pick, pickD = spot, d
				end
			end
		end
	end
	if pick then
		local rest = pick.Rest :: CFrame
		local at = me :: Vector3
		ShopFocus.offer("Pass", Vector3.new(at.X - rest.X, 0, at.Z - rest.Z).Magnitude)
	else
		ShopFocus.offer("Pass", nil)
	end
	local want = if pick and ShopFocus.mine("Pass") then pick else nil
	if want ~= focusSpot then
		local old = focusSpot
		focusSpot = want
		if old and spots[old.Model] == old then -- (a stand that streamed out is gone from spots: nothing to hide)
			refresh(old)
		end
		if want then
			refresh(want)
		end
	end
	-- (A, 2026-12-07, card on top) each card follows its stand on the screen; the shown card's area (viewport pixels)
	-- goes to ShopFocus, so the racks' floating labels fade there
	local area: Rect? = nil
	for _, spot in spots do
		local r = placeCard(spot, cam)
		if r and spot == focusSpot then
			area = r
		end
	end
	ShopFocus.block("Pass", area)
end)

-- a podium's purchase: a click on the press, then the result (Roblox's own window shows the price)
local lastPodium = -math.huge
local function spotOf(prompt: ProximityPrompt): Spot?
	if prompt:GetAttribute("PassSpot") ~= true then
		return nil
	end
	for _, spot in spots do
		if spot.Prompt == prompt then
			return spot
		end
	end
	return nil
end
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
	if prompt:GetAttribute("PassSpot") == true then
		lastPodium = os.clock()
		Feedback.play("Click")
		local spot = spotOf(prompt)
		if spot then
			pop(spot)
		end
	end
end)
-- (A, 2026-12-07) the key on the BUY button follows the input Roblox shows the (custom) prompt for
ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	local spot = spotOf(prompt)
	if spot then
		spot.InputType = inputType
		paintBadge(spot)
	end
end)
ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	local spot = spotOf(prompt)
	if spot then
		spot.InputType = nil
		paintBadge(spot)
	end
end)
UserInputService.LastInputTypeChanged:Connect(function()
	for _, spot in spots do
		paintBadge(spot)
	end
end)
-- (A, 2026-12-07) the card follows the HUD's scale when the view changes size (a phone turned, a window resized)
local function watchViewport()
	local cam = workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			for _, spot in spots do
				applyMode(spot)
			end
		end)
	end
end
watchViewport()
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchViewport)
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(who: Player, _passId: number, bought: boolean)
	if who ~= player or os.clock() - lastPodium > 120 then
		return
	end
	for _, spot in spots do
		if spot.Press then
			spot.Press.Scale = 1 -- (A, 2026-12-07) Roblox's window took the mouse: no MouseLeave came
		end
	end
	lastPodium = -math.huge
	local g = robuxGui
	if g and g:IsA("ScreenGui") and g.Enabled then
		return -- the shop window is open: RobuxShopClient says it
	end
	if bought then
		Feedback.play("Purchase")
	else
		Feedback.tag("PURCHASE CANCELLED", Feedback.Colors.Grey, "Close")
	end
end)
