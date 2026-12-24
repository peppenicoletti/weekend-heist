--!strict
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; vault "Weekend Heist - UI Style Guide", phone HUD) The heist HUD on
-- phones (touch + Device.compact()), laid out as one piece; the user approved the mockup and slot look A on 2026-12-22:
--   * bottom band: pockets | tool, weapon, PIGGY POP, MAX TOOL | buffs | FIRE / GRAB (PhoneHud.band, read by
--     WeaponController, which publishes HeistHud's BandPocketX and HotbarFit for HUD);
--   * the R$ slot and its picker are not built: the two Robux slots show themselves, first tap BUY?, second tap Roblox;
--   * pockets on two lines (PhoneHud.pockets); LOOTED with its texts inside, RAID beside it, the gift in the top bar's row;
--   * the pass card at PASS_SCALE with its own rays, float, sway and pulse.
--   * while a window (SHOP, UPGRADES) hides the tool slot, the other slots hide too (PhoneHud.covered; touch screens).
-- The same switch turns on, on every device, the Robux slots' new look (Shared/RobuxSlotLook), the MAX TOOL at its last
-- upgrade levels while it is lent (ToolSystem.statsFor, ToolController.statsOf), and the equipped class as the first icon of
-- the buff tray (PerkBadges' Class cell) in place of ClassBadge's big box (user, 2026-12-22: "e tanto spazio occupato per
-- poche info, non si puo aggiungere come icon tra i buff?").
-- LIVE = true: on everywhere (the user's OK, 2026-12-22). false puts everything back as it was; the ReplicatedStorage
-- attribute DevPhoneHud = true (set before Play) then turns it on in Studio only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LIVE = true -- (A, 2026-12-22) on, on the user's word ("Accendi")

local PhoneHud = {
	LIVE = LIVE,
	On = LIVE or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevPhoneHud") == true),
}

PhoneHud.LENT_LEVEL = 99 -- a lent tool's upgrades: past every ladder's end (ToolConfig.StatsFor clamps to the last level)
PhoneHud.GAUNTLET = "rbxassetid://114730183364805" -- the Jackpot Gauntlet from the front, fingers up (rendered from the game's model)
PhoneHud.PASS_SCALE = 0.58 -- the pass card in a phone's heist: 116 x 152 px (was 0.5, 100 x 131; user, 2026-12-22: "leggermente piu grande")
PhoneHud.PASS_RIGHT, PhoneHud.PASS_TOP = 30, 20 -- px from the safe area's right edge and top

local SLOT_GAP = 3 -- px between two slots (their boxes about 8)
local STICK = 106 -- px kept at the left for the thumbstick
local BUFFS_ROW, BUFFS_BLOCK = 4 * 25 + 3 * 4, 2 * 25 + 4 -- px: PerkBadges' four icons in a row, or two over two
local BUFFS_GAP = 5 -- px after the slots (PerkBadges)
local POCKETS_GAP = 8

export type Band = { Scale: number, Slot: number, Step: number, Left: number, Pocket: number }

-- The bottom band, px in a gui with the device's safe insets. width: the gui's; scale: the slots' usual scale; slots: how
-- many show; pocketW: the pockets' plate; right: where the buffs end (4 px before the FIRE / GRAB button). The slots stay
-- centred while everything fits, move left for the buffs, let them stack two over two, then shrink a little (to 86%).
function PhoneHud.band(width: number, scale: number, slots: number, pocketW: number, right: number): Band
	local function row(k: number): number
		return slots * 104 * k + (slots - 1) * SLOT_GAP
	end
	local function leftOf(k: number, buffs: number): number
		return math.min(width / 2 - row(k) / 2, right - buffs - BUFFS_GAP - row(k))
	end
	local k = scale
	local x = leftOf(k, BUFFS_ROW)
	if x - POCKETS_GAP - pocketW < STICK then
		x = leftOf(k, BUFFS_BLOCK)
		if x - POCKETS_GAP - pocketW < STICK then
			local free = right - BUFFS_BLOCK - BUFFS_GAP - POCKETS_GAP - pocketW - STICK - (slots - 1) * SLOT_GAP
			k = math.clamp(free / (slots * 104), scale * 0.86, scale)
			x = leftOf(k, BUFFS_BLOCK)
		end
	end
	x = math.floor(x + 0.5)
	return {
		Scale = k,
		Slot = 104 * k,
		Step = 104 * k + SLOT_GAP,
		Left = x,
		Pocket = math.max(12, math.floor(x - POCKETS_GAP - pocketW)),
	}
end

-- An open window (FolkStudUI's cover) hides HeistHud's tool slot; the weapon and Robux slots live in their own guis and
-- stayed in view under it. covered: is the tool slot hidden now; onCovered: call fn when that changes.
local function toolSlot(hud: Instance?): GuiObject?
	local s = if hud then hud:FindFirstChild("ToolSlot") else nil
	return if s and s:IsA("GuiObject") then s else nil
end
function PhoneHud.covered(hud: Instance?): boolean
	local s = if PhoneHud.On then toolSlot(hud) else nil
	return s ~= nil and not s.Visible
end
function PhoneHud.onCovered(hud: Instance?, fn: () -> ())
	local s = if PhoneHud.On then toolSlot(hud) else nil
	if s then
		s:GetPropertyChangedSignal("Visible"):Connect(fn)
	end
end

-- design width of digits and commas in FredokaOne at a text size (measured: the widest digit 0.51, a comma 0.2)
local function numberWidth(text: string, size: number): number
	local w = 0
	for c in text:gmatch(".") do
		w += if c == "," then 0.2 else 0.51
	end
	return w * size
end

type Kept = { [string]: any }
local kept: Kept? = nil

-- The pockets' plate (HeistHud.Stats.Stage) on a phone: the amount over "/ capacity", the plate as wide as the longer one,
-- the "+N" above it. on = false gives a screen that stopped being a phone the first look back. text: the longest number to
-- expect ("430,000"). Returns the plate's width in design px.
function PhoneHud.pockets(stage: Instance, on: boolean, scale: number, text: string): number
	local bag, drop = stage:FindFirstChild("Bag"), stage:FindFirstChild("BagDrop")
	local plate, icon, combo = stage:FindFirstChild("Plate"), stage:FindFirstChild("BagIcon"), stage:FindFirstChild("Combo")
	if not (bag and bag:IsA("TextLabel") and drop and drop:IsA("TextLabel") and plate and plate:IsA("GuiObject")
		and icon and icon:IsA("GuiObject") and combo and combo:IsA("GuiObject")) then
		return 262
	end
	if not on and not kept then
		return plate.Size.X.Offset
	end
	local first: Kept = kept or {
		bag = bag.Position, drop = drop.Position, plate = plate.Size, icon = icon.Position, combo = combo.AnchorPoint,
	}
	kept = first
	local cap, capDrop = stage:FindFirstChild("Cap"), stage:FindFirstChild("CapDrop")
	local iconFit = icon:FindFirstChild("PhoneFit")
	if on and not (cap and capDrop and iconFit) then
		local function line(name: string, from: TextLabel): TextLabel
			local l = from:Clone()
			l.Name = name
			local s = l:FindFirstChildOfClass("UIStroke")
			if s then
				s.Thickness = 2.6
			end
			l.Parent = stage
			return l
		end
		capDrop = line("CapDrop", drop)
		local c = line("Cap", bag)
		c.TextColor3 = Color3.new(1, 1, 1)
		cap = c
		local f = Instance.new("UIScale")
		f.Name = "PhoneFit"
		f.Parent = icon
		iconFit = f
	end
	if not (cap and cap:IsA("TextLabel") and capDrop and capDrop:IsA("TextLabel") and iconFit and iconFit:IsA("UIScale")) then
		return plate.Size.X.Offset
	end
	cap.Visible, capDrop.Visible = on, on
	iconFit.Scale = if on then 0.72 else 1
	if stage:GetAttribute("TwoLines") ~= (if on then true else nil) then
		stage:SetAttribute("TwoLines", if on then true else nil) -- (HUD.drawBag writes the two lines)
	end
	if not on then
		bag.Position, drop.Position, plate.Size, icon.Position, combo.AnchorPoint = first.bag, first.drop, first.plate, first.icon, first.combo
		return plate.Size.X.Offset
	end
	local small = math.clamp(math.ceil(12.5 / math.max(scale, 0.05)), 22, 29) -- 12.5 px on the screen
	local x = 72
	bag.Position, drop.Position = UDim2.fromOffset(x, 26), UDim2.fromOffset(x, 29)
	cap.TextSize, capDrop.TextSize = small, small
	cap.Position, capDrop.Position = UDim2.fromOffset(x, 58), UDim2.fromOffset(x, 60)
	icon.Position = UDim2.fromOffset(36, 40)
	combo.AnchorPoint = Vector2.new(0.11, 0.65) -- (MountainGrab moves its Position: the anchor puts the "+N" over the amount)
	local w = math.ceil(x + math.max(numberWidth(text, 40), 0.65 * small + numberWidth(text, small)) + 18)
	if plate.Size.X.Offset ~= w then
		plate.Size = UDim2.new(first.plate.X.Scale, w, first.plate.Y.Scale, first.plate.Y.Offset)
	end
	return w
end

return PhoneHud
