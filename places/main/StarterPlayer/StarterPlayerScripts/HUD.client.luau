--!strict
-- Weekend Heist HUD client (Folk Stud UI style). Binds the screens built in StarterGui from ReplicatedStorage.FolkStudUI:
--   HeistHud    objective + burn bar, bag and token stats, crosshair, combo counter (driven by MountainGrab), notice, end banner
--   FolkUpgrade upgrade window with tabs on top (General / Tool / Bag): opens from the U key, the kiosk prompt
--               (Action "OpenUpgrades"), the Q key (Agent B; B from 2026-11-16, Q since 2026-11-21) or the on-screen UPGRADES button (UpgradeRail). Rows come from LoopConfig.Upgrades;
--               Tool rows show only for the equipped tool.
--   UpgradeRail (Agent B, 2026-11-16) the UPGRADES tile (the game's block, at the left edge since 2026-11-21): toggles the window like U;
--               its red "!" shows while at least one upgrade (General, the equipped tool's, the bag level) is affordable.
--               Under it the MOUSE tile (and the V key) frees the first-person cursor and locks it again (user: "aggiungi
--               un button per unlockare il mouse tipo v, e mettilo a schermo"); hidden on touch-only devices.
-- Reads replicated attributes only (ReplicatedStorage.LoopState and the player's attributes). Buying goes through
-- Remotes/BuyUpgrade, validated on the server. Also: the mouse is hidden in first person and shown while a window is
-- open (the window's Modal button frees it), and the coin "ching" plays on an upgrade (loud) and on token payouts (light).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")

local M = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))
-- screen family, input in use, scale rules and binds (Agent A, 2026-11-19: every device)
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local state = ReplicatedStorage:WaitForChild("LoopState", math.huge)
-- (Agent A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades) the upgrade prices shown take the General upgrade
-- DISCOUNT off, as the server does (ShopPrice.Upgrade)
local ShopPriceUp = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any
local function upCost(cost: number): number
	return ShopPriceUp.Upgrade(player, cost)
end
local buyUpgrade = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("BuyUpgrade") :: RemoteEvent

local hud = playerGui:WaitForChild("HeistHud") :: ScreenGui
local upgradeGui = playerGui:WaitForChild("FolkUpgrade") :: ScreenGui
-- shared cues (Agent A, 2026-11-21, user: every action readable with the sound off; random pitch 0.92-1.08)
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
-- the recommended next purchase (Agent A, 2026-11-22, record A-2026-11-22-quests): NEXT BEST follows it
local Advisor = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Advisor")) :: any
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no more bags (the upgrade window below, the tags)
local RACK_V2 = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 == true
-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) Shared/UpgradeHubFlag.On: the UPGRADES window v2 (HUD/UpgradeHub,
-- built before M.live below; vault "Upgrades Window v2"); nil: the window as built
local upgradeHub = if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UpgradeHubFlag")) :: any).On
	then require(script:WaitForChild("UpgradeHub")) :: any
	else nil
-- The notice band shows over open windows (Agent A, 2026-11-21: a refusal while buying was hidden under the window,
-- DisplayOrder 5 against 40-45). It follows the HUD's Enabled, so menus and cutscenes still hide it.
local noticeLayer = Instance.new("ScreenGui")
noticeLayer.Name = "WH_Notice"
noticeLayer.IgnoreGuiInset = hud.IgnoreGuiInset
noticeLayer.ResetOnSpawn = false
noticeLayer.DisplayOrder = 70
noticeLayer.ZIndexBehavior = hud.ZIndexBehavior
noticeLayer.Enabled = hud.Enabled
noticeLayer.Parent = playerGui
hud:GetPropertyChangedSignal("Enabled"):Connect(function()
	noticeLayer.Enabled = hud.Enabled
end)
hud:WaitForChild("Notice").Parent = noticeLayer
-- floats, flashes and cue sounds only while the heist HUD shows (not in the lobby, the menu or a cutscene)
local function hudLive(): boolean
	return hud.Enabled and player:GetAttribute("InGame") == true
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

-- 9,999 / 754K / 1.2M: a big count kept short (the vault bar)
local function shortNumber(n: number): string
	n = math.floor(n)
	if n < 10000 then
		return formatNumber(n)
	elseif n < 1000000 then
		return string.format("%dK", n // 1000)
	elseif n < 1000000000 then
		return (string.format("%.1fM", n / 1000000):gsub("%.0M$", "M"))
	end
	return (string.format("%.1fB", n / 1000000000):gsub("%.0B$", "B"))
end

local function attr(instance: Instance, name: string): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else 0
end

-- a label and its hard drop shadow change together
local function setText(label: Instance?, str: string)
	if not label or not label:IsA("TextLabel") or label.Text == str then
		return -- (unchanged: no text relayout)
	end
	label.Text = str
	local drop = label.Parent and label.Parent:FindFirstChild(label.Name .. "Drop")
	if drop and drop:IsA("TextLabel") then
		drop.Text = str
	end
end

-- (B, 2026-12-01, mobile UI audit H1) how far the left rail is pushed down on a phone so the LOOTED plate fits above it: the rail's
-- kit refits once a second, so a new push waits 1.5 s for the last one to land
local mountainShift, mountainShiftAt = 0, 0
-- (B, 2026-12-01, mobile UI round 2 R2-H1) the LOOTED plate's design values (the percentage, its shadow and the caption), read once before
-- the phone layout touches them, so a desktop screen gets exactly these back
local mountainOrig: { [string]: any }? = nil

-- HUD regions scale with the screen height (the camera size is near zero for a moment at start, so refit on change)
local function fit()
	local k = Device.hudScale()
	-- (B, 2026-12-19, phone icons; user: "la ui ... risultano comunque troppo grandi per mobile") a phone (touch and a compact
	-- screen) draws the bag / token readouts at 0.78 of the HUD's scale (the bag plate about 118 x 32 px, its numbers 18 px)
	-- and the tool slot and the zone title at 0.8 (the slot about 48 px, the title 17 px); the notice and the end banner keep
	-- k. The slot's scale goes on HeistHud as HotbarScale (nil elsewhere): WeaponController, PerkBadges, FurnaceUpgrade and
	-- RackDisplay size the hotbar with it. PC, tablets and gamepads: every region at k, as before
	local phone = Device.input() == "touch" and Device.compact()
	local kStats = if phone then k * 0.78 else k
	local kSlot = if phone then k * 0.8 else k
	-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the new phone HUD (Shared/PhoneHud): the bottom band's places come
	-- from WeaponController (HotbarFit: the slots' shrink on the smallest phones; BandPocketX: the pockets' left edge, px)
	local PhoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
	local newPhone = phone and PhoneHud.On
	if newPhone then
		local bandFit = hud:GetAttribute("HotbarFit")
		kSlot *= if typeof(bandFit) == "number" then math.clamp(bandFit, 0.5, 1) else 1
	end
	local kTop = if phone then k * 0.8 else k
	local regionScale: { [string]: number } = { Top = kTop, Stats = kStats, Currency = kStats, ToolSlot = kSlot }
	for _, name in { "Top", "Stats", "Currency", "ToolSlot", "Notice", "Completed" } do
		local region = hud:FindFirstChild(name) or noticeLayer:FindFirstChild(name)
		local scale = region and region:FindFirstChild("Fit")
		if scale and scale:IsA("UIScale") then
			scale.Scale = regionScale[name] or k
		end
	end
	local hotbarScale: number? = if phone then kSlot else nil
	if hud:GetAttribute("HotbarScale") ~= hotbarScale then
		hud:SetAttribute("HotbarScale", hotbarScale)
	end
	-- On touch the bottom left corner is the thumbstick's (seen in Studio's phone emulation, 2026-11-19: the bag
	-- readout sat on it): the readout moves beside the tool slot, to its left.
	local statsRegion = hud:FindFirstChild("Stats")
	if statsRegion and statsRegion:IsA("GuiObject") then
		-- (Agent A, 2026-11-24, HUD layout: one spacing scale, 16 px from the edges on PC)
		if Device.input() == "touch" then
			-- (2026-11-24, follow-up 2, user: "i counter di inventario e token li voglio un po piu a sinistra") 40 px further
			-- left than beside the hotbar, still clear of the thumbstick's usual place
			-- (2026-11-25) and as far again as the tool slot moved left when the weapon slot shows beside it (WeaponController
			-- centres the pair and puts the shift on HeistHud as HotbarShift, design px)
			local shift = hud:GetAttribute("HotbarShift")
			local sh = if typeof(shift) == "number" then shift else 0
			-- (B, 2026-12-19, phone icons) the slot's half, the gap and the shift are at the slot's scale, the readout's 215 at
			-- the readouts' own (one k off a phone)
			local reach = if phone then (52 + 14 + sh) * kSlot + 215 * kStats else (52 + 14 + 215 + sh) * k
			statsRegion.Position = UDim2.new(0.5, -reach - 40, 1, -16)
			local pocketX = hud:GetAttribute("BandPocketX")
			if newPhone and typeof(pocketX) == "number" then -- (A, 2026-12-22)
				statsRegion.Position = UDim2.new(0, pocketX, 1, -16)
			end
		else
			statsRegion.Position = UDim2.new(0, 16, 1, -16)
		end
	end
	-- (Agent A, 2026-11-24, HUD layout follow-up 1; user: "togli il contatore di gemme dalla ui del gioco ... metti il
	-- contatore di token sopra ai numeri dell'inventario, la ui dei token la facciamo senza background") the token readout
	-- (icon + number, no plate; the gem parts are hidden in StarterGui) sits above the bag counter, same left edge, high
	-- enough to leave the bag's "+N" grab counter its place between them (it spans 33 design px above the bag region)
	if PhoneHud.On and statsRegion then -- (A, 2026-12-22) the pockets on two lines (a tablet too: there "136,099/430,000" ran behind the tool slot); on a phone their width goes to WeaponController (PocketW, px)
		local pocketStage = statsRegion:FindFirstChild("Stage")
		if pocketStage then
			local cap, space = player:GetAttribute("BagCapacity"), player:GetAttribute("BagSpace")
			local most = math.max(if typeof(cap) == "number" then cap else 0, if typeof(space) == "number" then space else 0)
			local digits = tostring(math.floor(most)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
			local w = math.ceil(PhoneHud.pockets(pocketStage, newPhone or Device.input() == "touch", kStats, digits) * kStats) + 2
			if newPhone and hud:GetAttribute("PocketW") ~= w then
				hud:SetAttribute("PocketW", w)
			end
		end
	end
	local curRegion = hud:FindFirstChild("Currency")
	local curFit = curRegion and curRegion:FindFirstChild("Fit")
	if curRegion and curRegion:IsA("GuiObject") and curFit and curFit:IsA("UIScale") and statsRegion and statsRegion:IsA("GuiObject") then
		curFit.Scale = kStats -- (B, 2026-12-19, phone icons: kStats, the readouts' scale; k off a phone)
		curRegion.AnchorPoint = Vector2.new(0, 1)
		local sp = statsRegion.Position
		curRegion.Position = UDim2.new(sp.X.Scale, sp.X.Offset, 1, math.floor(sp.Y.Offset - 112 * kStats + 0.5))
	end
	-- (Agent A, 2026-11-24, HUD layout; user: the BURN THE VAULT bar goes, the quests take its place at the top centre)
	-- The Top region now only holds the zone title (TOOLS / BAGS ...) and the event line (EventController, under Top.Next):
	-- they stack 8 px under the quest / tutorial panel, or from the top edge when neither shows. The zone title's top is
	-- 124 design px into the region.
	local topRegion = hud:FindFirstChild("Top")
	local topFit = topRegion and topRegion:FindFirstChild("Fit")
	local width = hud.AbsoluteSize.X
	if topRegion and topRegion:IsA("GuiObject") and topFit and topFit:IsA("UIScale") and width > 0 then
		topFit.Scale = kTop -- (B, 2026-12-19, phone icons: kTop; k off a phone)
		local below = if Device.compact() then 12 else 16
		for _, panelName in { "WH_Tutorial", "WH_Quests" } do
			local tut = playerGui:FindFirstChild(panelName)
			local tutRoot = tut and tut:FindFirstChild("Root")
			local tutStage = tutRoot and tutRoot:FindFirstChild("Stage")
			if tut and tut:IsA("ScreenGui") and tut.Enabled and tutRoot and tutRoot:IsA("GuiObject")
				and tutStage and tutStage:IsA("GuiObject") and tutStage.Visible and tutRoot.AbsoluteSize.Y > 0 then
				below = math.max(below, tutRoot.AbsolutePosition.Y + tutRoot.AbsoluteSize.Y - hud.AbsolutePosition.Y + 8)
			end
		end
		topRegion.Position = UDim2.new(0.5, 0, 0, math.floor(below - 124 * kTop))
	end
	-- the game's tiles: 16 px from the left edge on PC, 12 on a phone, where they start a little higher (under Roblox's
	-- buttons, clear of the thumbstick); the kit's fit reads HomePosition
	local railGui = playerGui:FindFirstChild("UpgradeRail")
	local railRoot = railGui and railGui:FindFirstChild("Root")
	if railRoot and railRoot:IsA("GuiObject") then
		-- (B, 2026-12-01, mobile UI audit H1) on a phone the rail's top sat under the LOOTED plate (the plate shrank to 60% and still
		-- hid behind the SHOP tile): the rail goes down by what the plate at the full HUD scale needs (plate bottom + 12 px), as far as
		-- 20% of the screen; the plate (below) then keeps the full scale and its caption stays readable
		if Device.compact() and railRoot.AbsoluteSize.Y > 0 and os.clock() - mountainShiftAt > 1.5 then
			local tb = game:GetService("GuiService").TopbarInset
			local plateBottom = (if tb.Height > 0 then tb.Height else 58) + 4 + 76 * k
			local err = plateBottom + 12 - (railRoot.AbsolutePosition.Y - hud.AbsolutePosition.Y)
			local want = if err > 1 then mountainShift + math.ceil(err) else math.max(0, mountainShift + math.ceil(err))
			want = math.min(want, math.floor(hud.AbsoluteSize.Y * 0.2))
			if want ~= mountainShift then
				mountainShift = want
				mountainShiftAt = os.clock()
			end
		end
		local home = if Device.compact() then UDim2.new(0, 12, 0.5, -40 + mountainShift) else UDim2.new(0, 16, 0.5, 0)
		if railRoot:GetAttribute("HomePosition") ~= home then
			railRoot:SetAttribute("HomePosition", home)
		end
	end
	-- (Agent A, 2026-11-26, record A-2026-11-26-looted-yields-light; user: "poco sopra tra lo shop e le impostazioni
	-- roblox", then "in mezzo tra le ui di roblox e la ui dello shop") the mountain's looted % sits at the left edge,
	-- halfway between Roblox's buttons (GuiService.TopbarInset) and the top of the SHOP / UPGRADES rail, left-aligned with
	-- the rail. Where that gap is short (a phone) it shrinks to fit, down to 60% of the HUD scale. (Earlier the same day it
	-- was in Roblox's top bar; from 2026-11-25 on the right, in the pass card's column.)
	local mountainRegion = hud:FindFirstChild("Mountain")
	local mountainFit = mountainRegion and mountainRegion:FindFirstChild("Fit")
	if mountainRegion and mountainRegion:IsA("GuiObject") and mountainFit and mountainFit:IsA("UIScale") then
		local bar = game:GetService("GuiService").TopbarInset
		local top = (if bar.Height > 0 then bar.Height else 58) + 4
		local origin = hud.AbsolutePosition
		local x = if Device.compact() then 12 else 16
		local bottom = top + 200
		local railGui2 = playerGui:FindFirstChild("UpgradeRail")
		local railTop = railGui2 and railGui2:FindFirstChild("Root")
		if railTop and railTop:IsA("GuiObject") and railTop.AbsoluteSize.Y > 0 then
			x = math.floor(railTop.AbsolutePosition.X - origin.X + 0.5)
			bottom = railTop.AbsolutePosition.Y - origin.Y - 12 -- (the SHOP tile's key badge reaches above the rail)
		end
		-- (B, 2026-12-17, record B-2026-12-17-classes-stronger; user: "mettilo sopra allo shop") the ClassBadge docked just
		-- above SHOP (its gui's attribute AboveRail) takes the bottom of the gap: LOOTED and the RAID BONUS chip stay over it
		local classBadge = playerGui:FindFirstChild("WH_ClassBadge")
		local classRoot = classBadge and classBadge:FindFirstChild("Root")
		if classBadge and classBadge:IsA("ScreenGui") and classBadge.Enabled and classBadge:GetAttribute("AboveRail") == true
			and classRoot and classRoot:IsA("GuiObject") and classRoot.AbsoluteSize.Y > 0 then
			bottom = math.min(bottom, classRoot.AbsolutePosition.Y - origin.Y - 8)
		end
		local ms = k -- (B, 2026-12-01, mobile UI audit H1: was k * 0.82 on a phone, which drew LOOTED at 7-8 px; the rail now makes room)
		ms = math.max(k * 0.6, math.min(ms, (bottom - top - 4) / 76)) -- (the plate is 220 x 76 design px)
		-- (B, 2026-12-19, phone icons) a phone draws the plate itself at 0.8 of that (mp: about 93 x 34 px at 780 x 360); the RAID
		-- BONUS chip keeps ms (its title would read 9 px). The caption keeps its 11.5 px (below): where it is too long for the room
		-- right of the coin at that size (measured in the language shown: "SACcheggiato" is 66 px against 60), the plate goes
		-- wide: the coin smaller in the top row, the caption along the whole bottom row; a caption too long even for that keeps
		-- the plate larger, up to ms. Off a phone mp = ms
		local mStage = mountainRegion:FindFirstChild("Stage")
		local mCaption = mStage and mStage:FindFirstChild("Caption")
		local mp = ms
		local wide = false
		if phone then
			mp = if newPhone then math.min(ms * 0.8, 96 / 220) else ms * 0.8 -- (A, 2026-12-22) 96 px at most
			if mCaption and mCaption:IsA("TextLabel") then
				local tb = mCaption.TextBounds
				local ratio = mCaption:GetAttribute("WidthRatio")
				if tb.X > 0 and tb.Y > 0 and (typeof(ratio) ~= "number" or math.abs(ratio - tb.X / tb.Y) > 0.01) then
					ratio = tb.X / tb.Y -- (kept on the label: the bounds read 0 while the HUD is hidden)
					mCaption:SetAttribute("WidthRatio", ratio)
				end
				if typeof(ratio) == "number" then
					local capPx = ratio * math.clamp(math.ceil(11.5 / mp), 22, 35) * mp -- (its width on the screen)
					if capPx + 4 > (if newPhone then 220 - 82 - 8 else 220 - 78) * mp then -- (right of the coin: design x 78-220)
						wide = true
						mp = math.min(ms, math.max(mp, (capPx + 4) / (220 - 16))) -- (the bottom row: design x 8-212)
					end
				end
			end
		end
		-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 2) while the RAID BONUS chip shows, LOOTED and the chip
		-- stack in the gap (8 design px apart); where the gap is too short for both, the chip sits right of LOOTED
		local chip = hud:FindFirstChild("RaidBonus")
		local chipFit = chip and chip:FindFirstChild("Fit")
		local chipOn = chip ~= nil and chip:IsA("GuiObject") and chip.Visible and chipFit ~= nil and chipFit:IsA("UIScale")
		local stackH = 76
		local chipSide = false
		-- (A, 2026-12-22) the new phone HUD: the chip 8 px right of LOOTED, at most 128 x 50 px, ending 8 px before the quest
		-- strip or the tutorial panel (cs: its own scale; ms elsewhere)
		local cs = ms
		if newPhone and chipOn then
			chipSide = true
			local limit = width / 2 - 98
			for _, panelName in { "WH_Quests", "WH_Tutorial" } do
				local pGui = playerGui:FindFirstChild(panelName)
				local pRoot = if pGui and pGui:IsA("ScreenGui") and pGui.Enabled then pGui:FindFirstChild("Root") else nil
				local pStage = pRoot and pRoot:FindFirstChild("Stage")
				if pRoot and pRoot:IsA("GuiObject") and pRoot.Visible and pRoot.AbsoluteSize.X > 0
					and not (pStage and pStage:IsA("GuiObject") and not pStage.Visible) then
					limit = math.min(limit, pRoot.AbsolutePosition.X - origin.X - 8)
				end
			end
			cs = math.min(ms, 128 / 236, 0.5, math.max(0.42, (limit - x - 220 * mp - 8) / 236))
		elseif chipOn then
			-- (B, 2026-12-19, phone icons) the plate at mp, the gap and the chip at ms (one scale off a phone)
			if bottom - top - 4 >= (if phone then 76 * mp + (8 + 100) * ms else (76 + 8 + 100) * ms) then
				stackH = 76 + 8 + 100
			else
				chipSide = true
			end
		end
		local stackPx = if phone then 76 * mp + (stackH - 76) * ms else stackH * ms
		local my = math.floor((top + bottom) / 2 - stackPx / 2 + 0.5)
		if newPhone then -- (A, 2026-12-22) at the top of the gap: the chip beside it ends above the class badge beside SHOP
			my = top
		end
		mountainRegion.AnchorPoint = Vector2.new(0, 0)
		mountainFit.Scale = mp
		-- (B, 2026-12-01, mobile UI audit H1) the LOOTED caption keeps 12 px on screen where the plate is squeezed
		local mPct = mStage and mStage:FindFirstChild("Pct")
		local mPctDrop = mStage and mStage:FindFirstChild("PctDrop")
		local mIcon = mStage and mStage:FindFirstChild("Icon") -- (B, 2026-12-19, phone icons)
		if mCaption and mCaption:IsA("TextLabel") and mPct and mPct:IsA("TextLabel") and mPctDrop and mPctDrop:IsA("TextLabel") then
			local o = mountainOrig
			if not o then
				o = {
					capText = mCaption.TextSize, capPos = mCaption.Position, capSize = mCaption.Size,
					pctText = mPct.TextSize, pctPos = mPct.Position, pctSize = mPct.Size, dropPos = mPctDrop.Position,
					iconPos = if mIcon and mIcon:IsA("GuiObject") then mIcon.Position else nil, -- (B, 2026-12-19, phone icons)
				}
				mountainOrig = o
			end
			if Device.compact() or Device.input() == "touch" then
				-- (B, 2026-12-01, mobile UI round 2 R2-H1) the caption reads 11.5 px or more on screen (up to 35 design px: LOOTED is then
				-- 122 px wide, which fits the plate's text area), the percentage takes the rest of the plate's 76 px, and the two text
				-- boxes are stacked so they never overlap (a text box is as high as its text size); both sit in the plate's text area
				-- to the right of the coin
				local s2 = math.clamp(math.ceil(11.5 / mp), 22, 35) -- (B, 2026-12-19, phone icons: at the plate's own scale)
				local s1 = math.min(50, 72 - s2)
				local cx = if newPhone then 82 else 150 -- (A, 2026-12-22: the labels start at cx, so 150 ran out of the plate and under the RAID chip)
				-- (B, 2026-12-19, phone icons) wide (above): the caption centred on the plate's bottom row, the percentage right of
				-- the smaller coin in the top row (design x 58-216)
				local capX, pctX = if wide then 110 else cx, if wide then 137 else cx
				if newPhone and wide then -- (A, 2026-12-22) centred by its own measured width
					local ratio = mCaption:GetAttribute("WidthRatio")
					capX = math.max(8, 110 - (if typeof(ratio) == "number" then ratio * s2 else 180) / 2)
					pctX = 64
				end
				mCaption.TextSize = s2
				mCaption.Size = UDim2.fromOffset(0, s2)
				mCaption.Position = UDim2.fromOffset(capX, 74 - s2 / 2)
				for _, l in { mPct, mPctDrop } do
					l.TextSize = s1
					l.Size = UDim2.fromOffset(0, s1)
				end
				mPct.Position = UDim2.fromOffset(pctX, 2 + s1 / 2)
				mPctDrop.Position = UDim2.fromOffset(pctX, 2 + s1 / 2 + 3)
			else
				mCaption.TextSize, mCaption.Position, mCaption.Size = o.capText, o.capPos, o.capSize
				mPct.TextSize, mPct.Position, mPct.Size = o.pctText, o.pctPos, o.pctSize
				mPctDrop.TextSize, mPctDrop.Position, mPctDrop.Size = o.pctText, o.dropPos, o.pctSize
			end
			-- (B, 2026-12-19, phone icons) the coin: 40 design px in the top row while wide (above), else its own size and place
			if mIcon and mIcon:IsA("GuiObject") then
				local iconFit = mIcon:FindFirstChild("PhoneFit")
				if wide and not iconFit then
					local f = Instance.new("UIScale")
					f.Name = "PhoneFit"
					f.Parent = mIcon
					iconFit = f
				end
				if iconFit and iconFit:IsA("UIScale") then
					iconFit.Scale = if wide then 0.625 else 1
				end
				local iconAt = if wide then UDim2.fromOffset(34, 24) else o.iconPos
				if iconAt and mIcon.Position ~= iconAt then
					mIcon.Position = iconAt
				end
			end
		end
		mountainRegion.Position = UDim2.fromOffset(x, math.max(top, my))
		if chip and chip:IsA("GuiObject") and chipFit and chipFit:IsA("UIScale") then
			chipFit.Scale = cs
			local y0 = math.max(top, my)
			-- (B, 2026-12-19, phone icons) beside / under the plate as drawn (mp), the gap at the chip's scale (one scale off a phone)
			local besideX = if newPhone then 220 * mp + 8 elseif phone then 220 * mp + 8 * ms else (220 + 8) * ms
			local underY = if phone then 76 * mp + 8 * ms else (76 + 8) * ms
			chip.Position = if chipSide
				then UDim2.fromOffset(x + math.floor(besideX + 0.5), y0)
				else UDim2.fromOffset(x, y0 + math.floor(underY + 0.5))
			-- (B, 2026-12-19, readiness UI-S4) the quest strip (WH_Quests, DisplayOrder 6) draws over this gui: a chip that would
			-- run under the shown strip (a phone: the chip beside LOOTED) goes 6 px below it, right of the left rail and of what
			-- sits beside it (ClassBadge, TalentBadge), above the perk tray, on the screen. This refit runs every 0.5 s: the chip
			-- comes back beside LOOTED when the strip folds (HIDE) or goes.
			-- (B, 2026-12-19, finish) the tutorial panel (WH_Tutorial: the same top-centre spot in the first heist) counts like
			-- the strip. Under them the chip keeps off the zone title's spot (HeistHud.Top.ZoneTitle, where the top-centre stack
			-- of notices goes): left of it, or under it when the left has no room. A sliver of overlap with a tile beside the rail
			-- (1.3 px with the TalentBadge at 667 x 375) moves it those few px, not a whole column to the right.
			local panels: { GuiObject } = {}
			if chipOn then
				for _, panelName in { "WH_Quests", "WH_Tutorial" } do
					local pGui = playerGui:FindFirstChild(panelName)
					local pRoot = if pGui and pGui:IsA("ScreenGui") and pGui.Enabled then pGui:FindFirstChild("Root") else nil
					local pStage = pRoot and pRoot:FindFirstChild("Stage")
					if pRoot and pRoot:IsA("GuiObject") and pRoot.Visible and pRoot.AbsoluteSize.Y > 0
						and not (pStage and pStage:IsA("GuiObject") and not pStage.Visible) then
						table.insert(panels, pRoot)
					end
				end
			end
			local cx, cy, cw, ch = chip.Position.X.Offset, chip.Position.Y.Offset, 236 * cs, 100 * cs
			local function hits(o: GuiObject, x: number, y: number): boolean
				local op, oz = o.AbsolutePosition - origin, o.AbsoluteSize
				return x < op.X + oz.X and x + cw > op.X and y < op.Y + oz.Y and y + ch > op.Y
			end
			local floorY: number? = nil -- 6 px under the lowest panel the chip went under
			for _ = 1, 2 do -- (under one panel, then under the other one if they stack)
				local moved = false
				for _, p in panels do
					if hits(p, cx, cy) then
						cy = p.AbsolutePosition.Y - origin.Y + p.AbsoluteSize.Y + 6
						floorY = cy
						moved = true
					end
				end
				if not moved then
					break
				end
			end
			if floorY then
				local talentGui = playerGui:FindFirstChild("WH_TalentBadge")
				local beside: { Instance? } = { railTop, classRoot, talentGui and talentGui:FindFirstChild("Root") }
				local function besideHit(x: number, y: number): GuiObject?
					for _, o in beside do
						local og = o and o:FindFirstAncestorWhichIsA("ScreenGui")
						if o and o:IsA("GuiObject") and o.Visible and o.AbsoluteSize.X > 0 and og and og.Enabled and hits(o, x, y) then
							return o :: GuiObject
						end
					end
					return nil
				end
				local function push(limit: number)
					for _ = 1, 5 do -- (a push can meet the next one)
						local o = besideHit(cx, cy)
						if not o then
							break
						end
						local op, oz = o.AbsolutePosition - origin, o.AbsoluteSize
						local upBy, downBy = cy + ch - op.Y, op.Y + oz.Y - cy -- how far up / down clears it
						if upBy <= 4 and cy - upBy >= limit - 4 then
							cy -= upBy -- a sliver: up (still 2 px under the panel)
						elseif downBy <= 4 then
							cy += downBy
						else
							cx = op.X + oz.X + 8
						end
					end
				end
				push(floorY :: number)
				-- the zone title's spot: the Top region follows the panels (above); its title is mostly blank, the spot is the
				-- top-centre stack's
				local zl, zt, zr, zb = math.huge, math.huge, -math.huge, -math.huge
				if topRegion and topRegion:IsA("GuiObject") and topRegion.Visible then
					for _, zName in { "ZonePlate", "ZoneTitle" } do
						local z = topRegion:FindFirstChild(zName)
						if z and z:IsA("GuiObject") and z.Visible and z.AbsoluteSize.X > 0 and z.AbsoluteSize.Y > 0 then
							local zp, zz = z.AbsolutePosition - origin, z.AbsoluteSize
							zl, zt = math.min(zl, zp.X), math.min(zt, zp.Y)
							zr, zb = math.max(zr, zp.X + zz.X), math.max(zb, zp.Y + zz.Y)
						end
					end
				end
				if zr > zl and cx < zr + 6 and cx + cw > zl - 6 and cy < zb and cy + ch > zt then
					local lx = zl - 6 - cw
					if lx >= 8 and not besideHit(lx, cy) then
						cx = lx
					else
						cy = zb + 6
						push(cy)
					end
				end
				local tray = hud:FindFirstChild("PerkBadges")
				if tray and tray:IsA("GuiObject") and tray.Visible and tray.AbsoluteSize.Y > 0 then
					local tp, tz = tray.AbsolutePosition - origin, tray.AbsoluteSize
					if cx < tp.X + tz.X and cx + cw > tp.X and cy + ch > tp.Y - 6 then
						cy = tp.Y - 6 - ch
					end
				end
				local hs = hud.AbsoluteSize
				cx = math.max(0, math.min(cx, hs.X - cw - 8))
				cy = math.max(0, math.min(cy, hs.Y - ch - 8))
				chip.Position = UDim2.fromOffset(math.floor(cx + 0.5), math.floor(cy + 0.5))
			end
		end
	end
end
fit()
-- (the tutorial's panel comes and goes, and moves with the screen: a light refit keeps the objective beside it)
task.spawn(function()
	while true do
		task.wait(0.5)
		fit()
	end
end)
hud:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
game:GetService("GuiService"):GetPropertyChangedSignal("TopbarInset"):Connect(fit)
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
Device.Changed:Connect(fit)
hud:GetAttributeChangedSignal("HotbarShift"):Connect(fit) -- (2026-11-25) the weapon slot came or went: re-place the readouts
hud:GetAttributeChangedSignal("HotbarFit"):Connect(fit) -- (A, 2026-12-22) the new phone HUD's band (WeaponController)
hud:GetAttributeChangedSignal("BandPocketX"):Connect(fit) -- (A, 2026-12-22)

-- goal: burn bar and breakdown ---------------------------------------------------------------
local top = hud:WaitForChild("Top")
local bar = top:WaitForChild("Bar") :: Frame
local barFill = bar:WaitForChild("Fill") :: Frame
local completed = hud:WaitForChild("Completed") :: Frame
-- (B, 2026-12-17, Christmas update, record B-2026-12-17-xmas-m1-foundations) a Christmas end is no burned vault: the
-- banner says why it ended (the Blitz timer or the loot done) and that the escape comes
local ModeConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Christmas"):WaitForChild("ModeConfig")) :: any

local barWidth = -1
-- User 2026-11-17: what is LEFT in the vault, counted like the bag (bag spots: a bundle, a gold bar and a diamond take 1,
-- a pack of 5 / 25 / 100 takes 3 / 8 / 20). The bar starts full and drains as the mountain empties. Before (user
-- 2026-11-13): burned items / all items, one per item, filling up.
local lastBarPulse = 0
local vaultEmptyShown = false
local function refreshGoal()
	local total = math.max(attr(state, "TotalSpots"), 1)
	local left = math.clamp(attr(state, "VaultSpots"), 0, total)
	local width = math.max(28, left / total * (bar:GetAttribute("BarWidth") or 560))
	if width ~= barWidth then
		-- (Agent A, 2026-11-22) a visible drop pulses the bar a little, at most every 1.5 s
		if barWidth > 0 and width < barWidth - 0.5 and os.clock() - lastBarPulse > 1.5 and hudLive() then
			lastBarPulse = os.clock()
			local sc = bar:FindFirstChild("FbPop")
			if not (sc and sc:IsA("UIScale")) then
				sc = Instance.new("UIScale")
				sc.Name = "FbPop"
				sc.Parent = bar
			end
			Feedback.pop(sc :: UIScale, 0.035)
		end
		barWidth = width
		TweenService:Create(barFill, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Size = UDim2.new(0, width, 1, 0) }):Play()
	end
	-- the mountain is gone but the machines still burn (Agent A, 2026-11-22): say it once
	if attr(state, "TotalSpots") > 0 and attr(state, "VaultSpots") <= 0 and not vaultEmptyShown and state:GetAttribute("Completed") ~= true and hudLive() then
		vaultEmptyShown = true
		Feedback.tag("VAULT EMPTY! BURN THE REST", Color3.fromRGB(255, 230, 0), "Good")
	elseif left > 0 then
		vaultEmptyShown = false
	end
	barFill.Visible = left > 0 -- (the fill keeps a 28 px stub for its round corners; an empty vault shows none)
	-- (Agent A, 2026-11-22, UI quality pass round 3, approved mockup) short numbers on the bar: 754K / 754K
	setText(bar:FindFirstChild("Value"), string.format("%s / %s", shortNumber(left), shortNumber(total)))
	-- (the line under the bar, IN VAULT / CARRIED / IN MACHINES, was removed at the user's request on 2026-11-14: the bar
	-- shows what is left, the bag counter what is carried, and the count above each machine what it still has to burn)
	local isDone = state:GetAttribute("Completed") == true
	if isDone and not completed.Visible then
		if ModeConfig.IsXmas() then
			setText(completed:FindFirstChild("Title"), if state:GetAttribute("LootDone") == true then "ALL LOOTED!" else "TIME'S UP!")
			setText(completed:FindFirstChild("Sub"), "ESCAPE!")
		end
		completed.Visible = true
		local scale = completed:FindFirstChild("Fit") :: UIScale
		local k = scale.Scale
		scale.Scale = k * 0.6
		TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = k }):Play()
	end
end

-- the mountain's looted % (Agent A, 2026-11-25, user: "aggiungere percentuale ui montagna scavata"; approved mockup,
-- "si ma numero un po' piu piccolo"): HeistHud.Mountain shows how much of the money mountain is gone, counted like the
-- bag and the old vault bar (bag spots: a bundle, gold bar or diamond 1, a pack of 5 / 25 / 100 3 / 8 / 20; LoopState
-- TotalSpots / VaultSpots). Whole percent, rounded down: 100% only once the mountain is empty. fit() places it.
-- (A, 2026-12-03, record A-2026-12-03-four-adjustments; user: "make looted percentage tricked ... a bit mr beast loading
-- bar style progression, but not so much") the number shown goes through Shared/LootedDisplay (a shifted real ^ 0.4 since
-- 2026-12-04, record A-2026-12-04-looted-slower: slow by hand, the first tools speed it up; display only:
-- 100% only once the vault is really empty), never goes back within a heist (the highest value shown is kept; a big drop
-- of the real share, a new TotalSpots or a full vault is a new heist and starts over), and counts up over a moment when
-- it rises by 2 or more.
local LootedDisplay = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LootedDisplay"))
local mountainHud = hud:FindFirstChild("Mountain")
local mountainShown = -1
local mountainBest = 0 -- the highest % shown this heist
local mountainReal = 0 -- the last real share seen
local mountainTotal = -1
local mountainCount = Instance.new("NumberValue")
local mountainTween: Tween? = nil
local function drawMountain(pct: number)
	if pct ~= mountainShown and mountainHud then
		mountainShown = pct
		local st = mountainHud:FindFirstChild("Stage")
		setText(st and st:FindFirstChild("Pct"), pct .. "%")
	end
end
mountainCount.Changed:Connect(function(v)
	drawMountain(math.floor(v + 1e-6))
end)
local function refreshMountain()
	if not mountainHud or not mountainHud:IsA("GuiObject") then
		return
	end
	local total = attr(state, "TotalSpots")
	mountainHud.Visible = total > 0
	if total <= 0 then
		return
	end
	local left = math.clamp(attr(state, "VaultSpots"), 0, total)
	local real = 1 - left / total
	if total ~= mountainTotal or left >= total or real < mountainReal - 0.2 then
		-- a new heist (or the first look): start over from what the vault really holds
		mountainTotal = total
		mountainBest = 0
		if mountainTween then
			mountainTween:Cancel()
			mountainTween = nil
		end
		mountainCount.Value = LootedDisplay.Percent(real)
	end
	mountainReal = real
	local pct = math.max(mountainBest, LootedDisplay.Percent(real))
	if pct >= 100 and left > 0 then
		pct = 99 -- (never 100 while anything is left)
	end
	mountainBest = pct
	if pct - mountainCount.Value >= 2 and not Feedback.reduced() then
		if mountainTween then
			mountainTween:Cancel()
		end
		local tw = TweenService:Create(mountainCount, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = pct })
		mountainTween = tw
		tw:Play()
	elseif pct ~= mountainCount.Value then
		if mountainTween then
			mountainTween:Cancel()
			mountainTween = nil
		end
		mountainCount.Value = pct
	end
	drawMountain(math.floor(mountainCount.Value + 1e-6))
end
state:GetAttributeChangedSignal("TotalSpots"):Connect(refreshMountain)
state:GetAttributeChangedSignal("VaultSpots"):Connect(refreshMountain)
refreshMountain()

-- RAID BONUS chip (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 2; mockup OKed by the user 2026-12-04):
-- while a won GUARD RAID's or JUGGERNAUT's reward runs (ServerScriptService/EventBuffService: player attributes
-- BuffWalk, BuffGrabSpeed (a multiplier), BuffGrabAmount, BuffUntil (server time), BuffFrom), a dark plate under LOOTED
-- shows the event's icon, the time left, the three bonuses (walk speed, grab speed, grab amount) and a gold bar that
-- drains over the reward's 3 minutes. fit() places it (under LOOTED, or beside it where the gap is short).
do
	local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig")) :: any
	local DURATION = (EventConfig.Buffs and EventConfig.Buffs.Duration) or 180
	local icons = ReplicatedStorage:WaitForChild("UiIcons")
	local FONT = Font.fromEnum(Enum.Font.FredokaOne)
	local GOLD, GREEN = Color3.fromHex("FFD84A"), Color3.fromHex("7CFF4F")
	local function new(class: string, props: { [string]: any }, parent: Instance?): any
		local i = Instance.new(class)
		for key, v in props do
			(i :: any)[key] = v
		end
		i.Parent = parent
		return i
	end
	local function label(parent: Instance, text: string, size: number, color: Color3, props: { [string]: any }): TextLabel
		local t = new("TextLabel", { BackgroundTransparency = 1, FontFace = FONT, Text = text, TextSize = size, TextColor3 = color, ZIndex = 6 }, parent)
		for key, v in props do
			(t :: any)[key] = v
		end
		new("UIStroke", { Thickness = 2, Color = Color3.new(0, 0, 0) }, t)
		return t
	end
	local chip = new("Frame", { Name = "RaidBonus", BackgroundTransparency = 1, Size = UDim2.fromOffset(236, 100), Visible = false })
	new("UIScale", { Name = "Fit" }, chip)
	local st = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }, chip)
	local pop = new("UIScale", { Name = "Pop" }, st)
	local plate = new("Frame", { Name = "Plate", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("160628"), BackgroundTransparency = 0.16, ZIndex = 4 }, st)
	new("UICorner", { CornerRadius = UDim.new(0, 16) }, plate)
	new("UIStroke", { Thickness = 3, Color = GOLD, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, plate)
	local icon = new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Position = UDim2.fromOffset(6, 4), Size = UDim2.fromOffset(50, 50), ZIndex = 6 }, st)
	local title = label(st, "RAID BONUS", 21, Color3.new(1, 1, 1), { Name = "Title", Position = UDim2.fromOffset(60, 8), Size = UDim2.fromOffset(100, 24), TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true })
	new("UITextSizeConstraint", { MaxTextSize = 21, MinTextSize = 12 }, title)
	local timeLeft = label(st, "3:00", 26, GOLD, { Name = "Time", Position = UDim2.fromOffset(160, 6), Size = UDim2.fromOffset(66, 28), TextXAlignment = Enum.TextXAlignment.Right })
	local values: { TextLabel } = {}
	local valueIcons: { ImageLabel } = {} -- (B, 2026-12-19, readiness UI-S5) the three icons, for sizeValues below
	for i, iconName in { "shoe", "hand", "bag" } do
		local x = 10 + (i - 1) * 74
		valueIcons[i] = new("ImageLabel", { BackgroundTransparency = 1, Image = icons:GetAttribute(iconName) or "", Position = UDim2.fromOffset(x, 52), Size = UDim2.fromOffset(30, 30), ZIndex = 6 }, st)
		values[i] = label(st, "+0%", 19, GREEN, { Name = "Value" .. i, Position = UDim2.fromOffset(x + 30, 54), Size = UDim2.fromOffset(42, 26), TextXAlignment = Enum.TextXAlignment.Left })
	end
	-- (B, 2026-12-19, readiness UI-S5) on a compact screen the chip is drawn at about 0.53 (the gap beside LOOTED) and the
	-- values read 10 px: there the three icons are smaller and the values take their room, about 12 px on screen (a value
	-- too long for its 50 x 30 box scales down to it); elsewhere the design sizes
	local valueKey = ""
	local function sizeValues()
		local sc = chip:FindFirstChild("Fit")
		local s = if sc and sc:IsA("UIScale") then math.max(sc.Scale, 0.2) else 1
		local compact = Device.compact()
		local key = if compact then string.format("c%.3f", s) else "d"
		if key == valueKey then
			return
		end
		valueKey = key
		for i, v in values do
			local x = 10 + (i - 1) * 74
			local ic = valueIcons[i]
			local lim = v:FindFirstChildOfClass("UITextSizeConstraint")
			if compact then
				if not lim then
					lim = new("UITextSizeConstraint", {}, v)
				end
				ic.Position, ic.Size = UDim2.fromOffset(x - 2, 56), UDim2.fromOffset(22, 22)
				v.Position, v.Size = UDim2.fromOffset(x + 21, 52), UDim2.fromOffset(50, 30)
				v.TextScaled = true
				if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).On and Device.input() == "touch" then -- (A, 2026-12-22)
					title.Position, title.Size = UDim2.fromOffset(58, 5), UDim2.fromOffset(100, 30)
					timeLeft.TextSize = 30
				end
				if lim then
					lim.MinTextSize = 1
					lim.MaxTextSize = math.clamp(math.ceil(12 / s), 19, 30)
				end
			else
				ic.Position, ic.Size = UDim2.fromOffset(x, 52), UDim2.fromOffset(30, 30)
				v.Position, v.Size = UDim2.fromOffset(x + 30, 54), UDim2.fromOffset(42, 26)
				v.TextScaled = false
				if lim then
					lim.MaxTextSize = 100
				end
			end
		end
	end
	local barBack = new("Frame", { Name = "Bar", Position = UDim2.fromOffset(14, 86), Size = UDim2.fromOffset(208, 7), BackgroundColor3 = Color3.fromHex("3A1A5C"), BorderSizePixel = 0, ZIndex = 5 }, st)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, barBack)
	local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = 6 }, barBack)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
	chip.Parent = hud

	local function pct(v: any): string
		return "+" .. math.floor((if typeof(v) == "number" then v else 0) * 100 + 0.5) .. "%"
	end
	local shownFrom: string? = nil
	local function update()
		local untilAt = player:GetAttribute("BuffUntil")
		local left = if typeof(untilAt) == "number" then untilAt - workspace:GetServerTimeNow() else 0
		local on = left > 0 and hudLive()
		if chip.Visible ~= on then
			chip.Visible = on
			fit()
			if on then
				pop.Scale = 1
				Feedback.pop(pop, 0.3)
			end
		end
		if not on then
			return
		end
		sizeValues() -- (B, 2026-12-19, readiness UI-S5)
		local from = player:GetAttribute("BuffFrom")
		from = if typeof(from) == "string" then from else ""
		if from ~= shownFrom then
			shownFrom = from
			local raid = string.find(from, "GuardRaid", 1, true) ~= nil
			local jugg = string.find(from, "Juggernaut", 1, true) ~= nil
			title.Text = if raid and jugg then "DOUBLE BONUS" elseif jugg then "JUGGERNAUT" else "RAID BONUS"
			if Device.input() == "touch" and Device.compact()
				and (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).On then -- (A, 2026-12-22) one short word at a size to read
				title.Text = if raid and jugg then "DOUBLE" elseif jugg then "BOSS" else "RAID"
			end
			icon.Image = icons:GetAttribute(if jugg and not raid then "skull" else "siren") or ""
		end
		local s = math.ceil(left)
		setText(timeLeft, string.format("%d:%02d", s // 60, s % 60))
		setText(values[1], pct(player:GetAttribute("BuffWalk")))
		local gs = player:GetAttribute("BuffGrabSpeed")
		setText(values[2], pct(if typeof(gs) == "number" then gs - 1 else 0))
		setText(values[3], pct(player:GetAttribute("BuffGrabAmount")))
		fill.Size = UDim2.fromScale(math.clamp(left / DURATION, 0, 1), 1)
	end
	for _, name in { "BuffUntil", "BuffFrom", "BuffWalk", "BuffGrabSpeed", "BuffGrabAmount", "InGame" } do
		player:GetAttributeChangedSignal(name):Connect(update)
	end
	task.spawn(function()
		while true do
			update()
			task.wait(0.25)
		end
	end)
end

-- stats: bag and tokens --------------------------------------------------------------------------
-- bottom left: bag space; right centre: tokens and gems (Gems has no source yet, user 2026-11-12; at the right edge
-- since 2026-11-21)
local statsStage = hud:WaitForChild("Stats"):WaitForChild("Stage")
local currencyStage = hud:WaitForChild("Currency"):WaitForChild("Stage")
-- Bag counter (bag spots used / capacity; the bag holds items, one spot each: bundle, gold bar, diamond (user 2026-11-13); no $).
-- During a grab session MountainGrab sets Stats.Stage attribute HoldBag: the number waits while the "+N" grows, then
-- counts up smoothly once the "+N" has merged into it (user 2026-11-12). Decreases (deposits) show at once.
local bagShown = attr(player, "BagSpace")
local bagCount = Instance.new("NumberValue")
local bagCountTween: Tween? = nil
-- Bag fill state (Agent A, 2026-11-21: "bag full" was a small white notice): the number turns amber from 80 % and red
-- when full, a pulsing "FULL! GO BURN IT" sits over it until the bag empties, and filling up thuds and pops.
local BAG_COLORS = { ok = Color3.fromRGB(140, 255, 0), near = Color3.fromRGB(255, 190, 0), full = Color3.fromRGB(255, 70, 70) }
local bagState = "ok"
local fullHint: TextLabel? = nil
local fullPulse: Tween? = nil
local function makeFullHint(): TextLabel
	local bagLabel = statsStage:FindFirstChild("Bag")
	local l = Instance.new("TextLabel")
	l.Name = "FullHint"
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0, 0.5)
	l.Position = UDim2.fromOffset(98, -126) -- (2026-11-24: above the token readout, which sits over the bag now)
	l.Size = UDim2.fromOffset(0, 40)
	l.AutomaticSize = Enum.AutomaticSize.X
	l.FontFace = if bagLabel and bagLabel:IsA("TextLabel") then bagLabel.FontFace else Font.fromEnum(Enum.Font.FredokaOne)
	l.TextSize = 34
	l.TextColor3 = BAG_COLORS.full
	l.Text = "FULL! GO BURN IT"
	l.ZIndex = 9
	l.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3.2
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = l
	l.Parent = statsStage
	return l
end
local bagNearArmed = true -- (A, 2026-11-29 sound pass) BagNear ping: once at 85%, re-armed below 60%
local function paintBag(n: number)
	local cap = attr(player, "BagCapacity")
	-- (A, 2026-12-11) the MAX TOOL: no bag limit while it runs (BagUnlimited), so never "near" or "full" then; when it ends
	-- above the capacity the counter turns red with FULL! GO BURN IT
	local unlimited = player:GetAttribute("BagUnlimited") == true
	if cap > 0 and not unlimited then
		if bagNearArmed and n >= cap * 0.85 and n < cap and hudLive() then
			bagNearArmed = false
			Feedback.bagNear()
		elseif n < cap * 0.6 then
			bagNearArmed = true
		end
	end
	local state = if unlimited then "ok" elseif cap > 0 and n >= cap then "full" elseif cap > 0 and n >= cap * 0.8 then "near" else "ok"
	if state == bagState then
		return
	end
	local was = bagState
	bagState = state
	local label = statsStage:FindFirstChild("Bag")
	if label and label:IsA("TextLabel") then
		TweenService:Create(label, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { TextColor3 = BAG_COLORS[state] }):Play()
	end
	local hint = fullHint or makeFullHint()
	fullHint = hint
	if fullPulse then
		fullPulse:Cancel()
		fullPulse = nil
	end
	hint.Visible = state == "full"
	hint.TextTransparency = 0
	if state == "full" then
		if was ~= "full" and hudLive() then
			Feedback.play("BagFull")
			local pop = statsStage:FindFirstChild("Pop")
			Feedback.pop(if pop and pop:IsA("UIScale") then pop else nil, 0.2)
			Feedback.tag(if RACK_V2 then "FULL!" else "BAG FULL!", BAG_COLORS.full) -- (B, 2026-12-18: RackV2, no bag)
		end
		if not Feedback.reduced() then
			fullPulse = TweenService:Create(hint, TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { TextTransparency = 0.45 })
			fullPulse:Play()
		end
	end
end
local function drawBag(n: number)
	if statsStage:GetAttribute("TwoLines") == true then -- (A, 2026-12-22) the new phone HUD (Shared/PhoneHud.pockets)
		setText(statsStage:FindFirstChild("Bag"), formatNumber(n))
		setText(statsStage:FindFirstChild("Cap"), "/ " .. formatNumber(attr(player, "BagCapacity")))
	else
		setText(statsStage:FindFirstChild("Bag"), string.format("%s/%s", formatNumber(n), formatNumber(attr(player, "BagCapacity"))))
	end
	paintBag(n)
end
bagCount.Changed:Connect(function(v)
	drawBag(math.floor(v + 0.5))
end)
local function refreshBag()
	local target = attr(player, "BagSpace")
	local held = statsStage:GetAttribute("HoldBag") == true
	if target < bagShown or (not held and target ~= bagShown) then
		if bagCountTween then
			bagCountTween:Cancel()
		end
		if target > bagShown then
			bagCount.Value = bagShown
			local tween = TweenService:Create(bagCount, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
			bagCountTween = tween
			tween:Play()
			local pop = statsStage:FindFirstChild("Pop")
			if pop and pop:IsA("UIScale") then
				pop.Scale = 1.1
				TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end
		else
			-- a deposit counts down quickly instead of snapping (Agent A, 2026-11-22)
			bagCount.Value = bagShown
			local tween = TweenService:Create(bagCount, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
			bagCountTween = tween
			tween:Play()
		end
		bagShown = target
	elseif not (bagCountTween and bagCountTween.PlaybackState == Enum.PlaybackState.Playing) then
		drawBag(bagShown) -- (a running count-up draws itself and ends on bagShown)
	end
end
statsStage:GetAttributeChangedSignal("HoldBag"):Connect(refreshBag)
statsStage:GetAttributeChangedSignal("TwoLines"):Connect(function() -- (A, 2026-12-22)
	drawBag(bagShown)
end)

-- Upgrade purchases are predicted (user 2026-11-13: no delay in the upgrade UI). A click changes the row's level, value
-- and cost and the token counter at once and plays the ching; the server still validates and applies the purchase
-- (Remotes/BuyUpgrade, UpgradeSystem.Buy). Its attributes confirm it; one it refused (no answer within PENDING_TIMEOUT)
-- goes back to the server's values.
local PENDING_TIMEOUT = 4 -- s
local BUY_GAP = 0.35 -- s between two purchases (the server drops requests closer than 0.3 s)
type Pending = { Attr: string, Level: number, Cost: number, At: number }
local pending: { Pending } = {}
local predictedChings = 0 -- predicted purchases whose ching already played
local function serverLevel(attrName: string): number
	return math.max(1, attr(player, attrName))
end
-- drops the purchases the server confirmed (its level reached them) or never answered
local function prune()
	local now = os.clock()
	for i = #pending, 1, -1 do
		local p = pending[i]
		if serverLevel(p.Attr) >= p.Level then
			table.remove(pending, i)
		elseif now - p.At > PENDING_TIMEOUT then
			table.remove(pending, i)
			predictedChings = math.max(0, predictedChings - 1)
		end
	end
end
local function shownLevel(attrName: string): number
	local level = serverLevel(attrName)
	for _, p in pending do
		if p.Attr == attrName and p.Level > level then
			level = p.Level
		end
	end
	return level
end
local function shownTokens(): number
	local tokens = attr(player, "Tokens")
	for _, p in pending do
		tokens -= p.Cost
	end
	return tokens
end

-- Token counter counts up smoothly with a pop on every payout (user 2026-11-12); spending shows at once.
local tokensShown = attr(player, "Tokens")
local tokenCount = Instance.new("NumberValue")
tokenCount.Value = tokensShown
local tokenTween: Tween? = nil
tokenCount.Changed:Connect(function(v)
	setText(currencyStage:FindFirstChild("Tokens"), formatNumber(math.floor(v + 0.5)))
end)
local function refreshTokens()
	prune()
	local target = shownTokens() -- with the purchases still waiting for the server already spent
	if target == tokensShown then
		setText(currencyStage:FindFirstChild("Tokens"), formatNumber(target))
		return
	end
	if tokenTween then
		tokenTween:Cancel()
	end
	if target > tokensShown then
		tokenCount.Value = tokensShown
		local tween = TweenService:Create(tokenCount, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
		tokenTween = tween
		tween:Play()
		local pop = currencyStage:FindFirstChild("Pop")
		if pop and pop:IsA("UIScale") then
			pop.Scale = 1.08
			TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	else
		-- spending (Agent A, 2026-11-21: it snapped): a quick count-down, a red flash and a "-N" drifting down
		local spent = tokensShown - target
		tokenCount.Value = tokensShown
		local tween = TweenService:Create(tokenCount, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
		tokenTween = tween
		tween:Play()
		local label = currencyStage:FindFirstChild("Tokens")
		if label and label:IsA("TextLabel") and hudLive() then
			Feedback.flash(label, Feedback.Colors.Bad, 0.25)
			Feedback.float(label, "-" .. formatNumber(spent), Feedback.Colors.Bad, 1)
		end
	end
	tokensShown = target
end

local gemsShown = attr(player, "Gems")
local gemStreak, lastGemAt = 0, -math.huge -- (A, 2026-11-29 sound pass)
local function refreshStats()
	refreshBag()
	refreshTokens()
	local gems = attr(player, "Gems")
	setText(currencyStage:FindFirstChild("Gems"), formatNumber(gems))
	if gems ~= gemsShown then
		-- (Agent A, 2026-11-21: gems changed silently) a "+N" / "-N" by the gem counter
		local label = currencyStage:FindFirstChild("Gems")
		if label and label:IsA("TextLabel") and label.Visible and hudLive() then -- (hidden in the heist since 2026-11-24)
			local up = gems > gemsShown
			Feedback.float(label, (if up then "+" else "-") .. formatNumber(math.abs(gems - gemsShown)), if up then Feedback.Colors.Gem else Feedback.Colors.Bad, if up then -1 else 1)
			Feedback.flash(label, if up then Color3.new(1, 1, 1) else Feedback.Colors.Bad, 0.2)
		end
		if gems > gemsShown and hudLive() then
			-- (A, 2026-11-29 sound pass) gem chime, rising a little for quick consecutive gains (cap +0.3)
			local nowGem = os.clock()
			gemStreak = if nowGem - lastGemAt < 1.2 then math.min(gemStreak + 1, 6) else 0
			lastGemAt = nowGem
			Feedback.play("Gem", { speed = 1 + 0.05 * gemStreak })
		end
		gemsShown = gems
	end
end

-- notice: big outlined words, no band (Shared/NoticeText) ----------------------------------------------------------------
-- Kinds (Agent A, 2026-11-21, LoopState.Notify's third argument, or Feedback.notice on the client): "good" green words +
-- a bright click, "bad" red words + shake + the refusal sound, "info" gold words. A reason after the colon nudges
-- what it is about: "tokens" the token counter, "bag" / "empty" the bag counter. A refusal this client already showed
-- (the Upgrade window's BUY, under a second ago) does not buzz twice when the server's notice arrives.
local notice = noticeLayer:WaitForChild("Notice") :: CanvasGroup
-- (Agent A, 2026-11-24, user: "sostituisci le scritte pillola ... piu grandi ... piu engaging ... togliere del tutto il
-- background a pillola", approved before/after mockup) no pill any more: big outlined words from Shared/NoticeText, a
-- headline in the kind's colour (green = done, red = refused, gold = info) with the detail in white under it, the icon
-- beside the headline, placed under the top-centre stack each time one shows. The old Band / Text parts stay, hidden.
local uiIconsN = ReplicatedStorage:WaitForChild("UiIcons")
local NoticeText = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NoticeText")) :: any
local banner = NoticeText.new(notice)
-- (B, 2026-12-19, phone UI) on a small screen (Device.compact) the words are ONE short line right under the quest strip
-- (Shared/NoticeText banner.slim; PC, gamepad and tablets keep the two lines), and the LocalPlayer attribute NoticeUp is
-- true while this band's words are on screen (its layer on, within the banner's time), so other pop-ups (ToolController's
-- WH_ToolToast) can wait for them
banner.slim = true
local noticeUpUntil = 0
do
	local rawShow = banner.show
	local function syncUp()
		local up = noticeLayer.Enabled and os.clock() < noticeUpUntil
		if player:GetAttribute("NoticeUp") ~= up then
			player:SetAttribute("NoticeUp", up)
		end
	end
	banner.show = function(self: any, ...: any): number
		local secs = rawShow(self, ...)
		noticeUpUntil = os.clock() + secs
		syncUp()
		task.delay(secs + 0.05, syncUp)
		return secs
	end
	noticeLayer:GetPropertyChangedSignal("Enabled"):Connect(syncUp)
end
local lastLocalRefuse = -math.huge
local lastLocalReason = ""
-- (Agent A, 2026-11-25) world-event notices from EventController: kind "<colour>:<event>", the event's icon
local EVENT_ICONS: { [string]: string } = { rain = "token", gemrain = "gem", raid = "siren", boss = "skull", won = "check" }
local function nudge(reason: string)
	if reason == "tokens" then
		Feedback.shake(currencyStage, 7)
		local label = currencyStage:FindFirstChild("Tokens")
		if label and label:IsA("TextLabel") then
			Feedback.flash(label, Feedback.Colors.Bad, 0.3)
		end
	elseif reason == "bag" or reason == "empty" or reason == "emptypad" then
		Feedback.shake(statsStage, 7)
	end
end
-- (B, 2026-11-27, release review #4) the server's weapon notices say "{WEAPON_KEY}" (they said "Q", which opens the
-- upgrades): here it becomes this player's Slot2 control (Shared/Device): "2" on a keyboard, the pad's button (RB / R1),
-- and on touch the weapon slot's tap (the slot by the tool slot; Device has no touch word for Slot2)
local WEAPON_KEY_TOKEN = "{WEAPON_KEY}"
local function weaponKeyWord(): string
	if Device.input() == "touch" then
		return "Tap the weapon slot"
	end
	local word = Device.keyName("Slot2")
	return if word ~= "" then word else "2"
end
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing) NQ: the notice queue (presentNotice below); NQ.show is what this
-- function was
local NQ: any = { items = {}, at = -math.huge, text = "", MIN = 0.9, MAX = 3, HOLD = 30, running = false, spin = false }
NQ.gate = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PromptGate"))
-- (B, 2026-12-19, phone UI) a small screen (Device.compact) stays calmer. At once only a refusal (bad), a world-event alert
-- and a revive; everything else (gifts, rewards, thanks, info, the answer to a tap: on a phone every thumbstick or camera
-- touch is a tap) queues and shows NQ.PHONE_GAP s after the last notice; "+N WORDS" notices of one kind merge into one line
-- that adds up ("+1,200 TOKENS"), on screen or waiting; in a heist's first NQ.CALM s (from when its HUD first shows after
-- InGame came on) only a refusal shows. PC, gamepad and tablets keep the queue of before (NQ.MIN, no calm, no merge).
NQ.PHONE_GAP, NQ.CALM = 4, 3
NQ.armed, NQ.calmAt = false, -math.huge
local function nqArm()
	if NQ.armed and hudLive() then
		NQ.armed = false
		NQ.calmAt = os.clock()
	end
end
player:GetAttributeChangedSignal("InGame"):Connect(function()
	NQ.armed = player:GetAttribute("InGame") == true
	nqArm()
end)
hud:GetPropertyChangedSignal("Enabled"):Connect(nqArm)
NQ.armed = player:GetAttribute("InGame") == true
nqArm()
function NQ.calm(): boolean
	return Device.compact() and (NQ.armed or os.clock() - NQ.calmAt < NQ.CALM)
end
function NQ.gap(): number
	return if Device.compact() then NQ.PHONE_GAP else NQ.MIN
end
-- "+1,200 TOKENS: PLAYTIME GIFT" -> 1200, "TOKENS: PLAYTIME GIFT"; nil for any other words
function NQ.plus(message: string): (number?, string?)
	local n, rest = string.match(message, "^%+%s*([%d,]+)%s+(.+)$")
	local v = if n then tonumber((string.gsub(n, ",", ""))) else nil
	if not v or not rest then
		return nil, nil
	end
	return v, string.upper(rest)
end
function NQ.show(message: string, kind: string, isLocal: boolean?)
	if string.find(message, WEAPON_KEY_TOKEN, 1, true) then
		local word = weaponKeyWord()
		message = (string.gsub(message, "{WEAPON_KEY}", function()
			return word
		end))
	end
	local base, reason = string.match(kind, "^(%a+):?(%a*)$")
	base = base or "info"
	reason = reason or ""
	local echo = base == "bad" and not isLocal and reason == lastLocalReason and os.clock() - lastLocalRefuse < 1
	if echo then
		return -- the same refusal, already shown and heard at the click
	end
	if isLocal and base == "bad" then
		lastLocalRefuse = os.clock()
		lastLocalReason = reason
	end
	-- (Agent A, 2026-11-23, user's phone screenshot: "quello rosso in alto al centro" must go) a full bag when grabbing and an
	-- empty bag at a burn machine get no pill at the top: the short word under the crosshair says it (BAG FULL! is shown
	-- where the grab is refused; BAG EMPTY here), the bag counter shakes. Walking onto the burn pad stays silent.
	local bagFull = reason == "bag" and string.find(string.upper(message), "BAG FULL", 1, true) ~= nil
	if RACK_V2 and reason == "bag" and string.find(string.upper(message), "FULL", 1, true) then
		bagFull = true -- (B, 2026-12-18) RackV2: a "full" refusal reworded without the bag still gets the tag, not a pill
	end
	if base == "bad" and (bagFull or reason == "empty" or reason == "emptypad") then
		if noticeLayer.Enabled and hudLive() then
			if not bagFull then
				Feedback.tag(if RACK_V2 then "NOTHING TO BURN" else "BAG EMPTY", Feedback.Colors.Bad, if reason == "empty" then "Refuse" else nil)
			end
			nudge(reason)
		end
		return
	end
	-- (Agent A, 2026-11-25, record A-2026-11-25-events-upgrades-gauntlet) a world-event notice: its icon and no sound of
	-- its own (the event plays its own); the red ones (a raid, the juggernaut) are alerts (NoticeText)
	local eventIcon = EVENT_ICONS[reason]
	if eventIcon then
		local img = uiIconsN:GetAttribute(eventIcon)
		banner:show(message, base, if typeof(img) == "string" then img else nil, nil, base == "bad")
		return
	end
	-- the icon beside the headline: tokens, the bag, a heart for a revive (CrewClient), a tick for other good news
	local iconKey = if reason == "tokens" then "token" elseif reason == "bag" or reason == "empty" or reason == "emptypad" then "bag" elseif reason == "revive" then "heart" elseif base == "good" then "check" else nil
	local img = if iconKey then uiIconsN:GetAttribute(iconKey) else nil
	banner:show(message, base, if typeof(img) == "string" then img else nil)
	local live = noticeLayer.Enabled and hudLive()
	if base == "bad" and live then
		-- (Agent A, 2026-11-22, user) "emptypad": walking onto the burn pad with an empty bag only shows the text, no sound
		if reason ~= "emptypad" and os.clock() - Feedback.lastRefuseAt > 0.6 then
			Feedback.refuse() -- (not again when the click already buzzed for it)
		end
		Feedback.shake(banner.body, 9)
		nudge(reason)
	elseif base == "good" and live then
		Feedback.play("Good")
	end
end
-- (A, 2026-12-15) the queue's loop: the first notice shows once the last one has had NQ.MIN s
function NQ.kick()
	if NQ.running or #NQ.items == 0 then
		return
	end
	NQ.running = true
	task.spawn(function()
		while #NQ.items > 0 do
			local it = NQ.items[1]
			local t = os.clock()
			if not noticeLayer.Enabled or NQ.gate.quiet() == "total" then
				if t - it.at > NQ.HOLD or player:GetAttribute("InLobby") == true then
					table.remove(NQ.items, 1)
				end
			elseif t - NQ.at >= NQ.gap() and not NQ.calm() then -- (B, 2026-12-19, phone UI: NQ.gap / NQ.calm; elsewhere NQ.MIN as before)
				table.remove(NQ.items, 1)
				NQ.at, NQ.text, NQ.cur = t, it.message, it
				NQ.show(it.message, it.kind, it.isLocal)
			end
			task.wait(0.1)
		end
		NQ.running = false
	end)
end
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; Shared/PromptGate) the notices queue instead of replacing each other:
-- each stays at least NQ.MIN s, the same words merge, at most NQ.MAX wait (the oldest goes). At once: a refusal (bad), a
-- world-event alert and the answer to the player's own press. An earned-thing notice waits while its layer is hidden or
-- the screen must stay quiet (a scene, the pad, the tutorial's end banners, knocked out: PromptGate "total"), up to
-- NQ.HOLD s. YOUR FREE WHEEL SPIN IS READY! (WheelService) is guidance: in the heist it waits for a calm moment (8 s
-- after any pop-up, no card or window, not in the tutorial or an event), never in a first session. In the lobby this band is
-- hidden (HeistHud off), so a notice there goes to it at once as before.
local function presentNotice(message: string, kind: string, isLocal: boolean?)
	local Gate = NQ.gate
	if not noticeLayer.Enabled and player:GetAttribute("InLobby") == true then
		NQ.show(message, kind, isLocal) -- the lobby: this band is hidden there (the lobby's own banners show it), as before
		return
	end
	local base, reason = string.match(kind, "^(%a+):?(%a*)$")
	local now = os.clock()
	-- the answer to a press shows at once; a second one from the same press waits its turn
	-- (B, 2026-12-19, phone UI) a small screen: at once only a refusal, a world-event alert or a revive (only a refusal in a
	-- heist's first NQ.CALM s); the rest queues (NQ.gap, the merge below)
	local phone = Device.compact()
	local atOnce = if phone then base == "bad" or (not NQ.calm() and (EVENT_ICONS[reason or ""] ~= nil or reason == "revive"))
		else base == "bad" or EVENT_ICONS[reason or ""] ~= nil or (Gate.recentInput(1.2) and now - NQ.at >= NQ.MIN)
	if atOnce then
		local cut = NQ.cur
		if cut and now - NQ.at < NQ.MIN and cut.message ~= message then
			cut.at = now -- cut short: it shows again after this one
			table.insert(NQ.items, 1, cut)
		end
		NQ.at, NQ.text, NQ.cur = now, message, nil
		NQ.show(message, kind, isLocal)
		if cut then
			NQ.kick()
		end
		return
	end
	if string.find(string.upper(message), "FREE WHEEL SPIN", 1, true) then
		if NQ.spin or Gate.firstSession() then
			return
		end
		NQ.spin = true
		task.spawn(function()
			if Gate.wait(Gate.P.Guide, { within = 180, hold = 0.5, name = "free spin", abort = function()
				return player:GetAttribute("InLobby") == true -- back in the lobby: the band is hidden there
			end }) then
				NQ.at, NQ.text = os.clock(), message
				NQ.show(message, kind, isLocal)
			end
			NQ.spin = false
		end)
		return
	end
	-- (B, 2026-12-19, phone UI) a small screen: "+N WORDS" adds up with the same words of the same kind, on screen (the line
	-- shows again with the sum) or waiting
	if phone then
		local n, words = NQ.plus(message)
		if n and words then
			local cur = NQ.cur
			if cur and cur.kind == kind and NQ.text == cur.message and os.clock() < noticeUpUntil and noticeLayer.Enabled then
				local cn, cw = NQ.plus(cur.message)
				if cn and cw == words then
					local sum = "+" .. formatNumber(cn + n) .. " " .. words
					cur.message = sum
					NQ.at, NQ.text = now, sum
					NQ.show(sum, kind, isLocal)
					return
				end
			end
			for _, it in NQ.items do
				local qn, qw = NQ.plus(it.message)
				if qn and qw == words and it.kind == kind then
					it.message = "+" .. formatNumber(qn + n) .. " " .. words
					return
				end
			end
		end
	end
	if message == NQ.text and now - NQ.at < 2 then
		return
	end
	for _, it in NQ.items do
		if it.message == message then
			return
		end
	end
	table.insert(NQ.items, { message = message, kind = kind, isLocal = isLocal, at = now })
	while #NQ.items > NQ.MAX do
		table.remove(NQ.items, 1)
	end
	NQ.kick()
end
local function showNotice()
	local message = player:GetAttribute("Notice")
	if typeof(message) ~= "string" then
		return
	end
	local kind = player:GetAttribute("NoticeKind")
	presentNotice(message, if typeof(kind) == "string" then kind else "info")
end
Feedback.Noticed:Connect(function(message: string, kind: string)
	presentNotice(message, kind, true)
end)

-- upgrade window --------------------------------------------------------------------------------
-- every row: current level, "now -> next" value, the next level's token cost, or MAX
local Upgrades = LoopConfig.Upgrades
-- bags (user 2026-11-14): definitions by id and the equipped one. Bags are bought and equipped at the BAG zone rack
-- (BagService, StarterPlayerScripts.BagRack); the Bag tab only levels up the equipped bag
local bagDefs: { [string]: any } = {}
for _, def in LoopConfig.Bags do
	bagDefs[def.Id] = def
end
local bagLevelRow = upgradeGui:WaitForChild("Root"):WaitForChild("Stage"):WaitForChild("SecBag"):WaitForChild("RowBag") :: Frame
local function equippedBag(): string
	local id = player:GetAttribute("BagId")
	return if typeof(id) == "string" and bagDefs[id] then id else LoopConfig.DefaultBag
end
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2: no
-- more bags, so no BAG tab: hidden, not deleted (SecBag / RowBag stay for the line above; refreshUpgrade leaves them alone).
-- Each tool's CAPACITY upgrade (the Hand's too) gets a row in the Tool tab: the window was built with none, so a copy of a
-- built tool row (the same parts and art: FolkStudUI.upgradeRow) is made here, before the Tool tab's row scan and M.live
-- below (M.live binds the BUY buttons it finds when it runs). Named Row<id> / Row<id>Shadow like every row (FolkStudUI
-- .setUpgradeRow finds it), marked with its tool, its BUY offering the upgrade's id (UpgradeSystem.Buy), placed after its
-- tool's last row. refreshUpgrade fills it like any tool row (level pips, values, price). Off: the window as built.
if RACK_V2 then
	local capStage = upgradeGui:WaitForChild("Root"):WaitForChild("Stage")
	for _, name in { "TabBag", "TabBagShadow" } do
		local tab = capStage:FindFirstChild(name)
		if tab and tab:IsA("GuiObject") then
			tab.Visible = false
		end
	end
	local sec = capStage:WaitForChild("SecTool")
	local template = sec:FindFirstChild("RowHandGrabAmount")
	local templateShadow = sec:FindFirstChild("RowHandGrabAmountShadow")
	local art = ReplicatedStorage:WaitForChild("UiIcons"):GetAttribute("bag")
	if template and template:IsA("Frame") then
		for toolId, info in Upgrades.Tools do
			for _, def in info.Upgrades do
				if (def :: any).Capacity and not sec:FindFirstChild("Row" .. def.Id) then
					local lastY = 0 -- the tool's last row (refreshTool stacks a tool's rows in this order)
					for _, other in sec:GetChildren() do
						if other:IsA("Frame") and other:GetAttribute("Tool") == toolId then
							lastY = math.max(lastY, other.Position.Y.Offset)
						end
					end
					if templateShadow and templateShadow:IsA("Frame") then
						local shadow = templateShadow:Clone()
						shadow.Name = "Row" .. def.Id .. "Shadow"
						shadow.Position = UDim2.new(shadow.Position.X.Scale, shadow.Position.X.Offset, 0, lastY + 7)
						shadow.Visible = false
						shadow.Parent = sec
					end
					local row = template:Clone()
					row.Name = "Row" .. def.Id
					row:SetAttribute("Tool", toolId)
					row.Position = UDim2.new(row.Position.X.Scale, row.Position.X.Offset, 0, lastY + 1)
					row.Visible = false
					local icon = row:FindFirstChild("Icon")
					if icon and typeof(art) == "string" then
						for _, img in icon:GetChildren() do
							if img:IsA("ImageLabel") then
								img.Image = art
							end
						end
					end
					setText(row:FindFirstChild("Title"), string.upper(def.Name or "CAPACITY"))
					setText(row:FindFirstChild("Desc"), "CARRY MORE LOOT")
					local buy = row:FindFirstChild("Buy")
					if buy then
						buy:SetAttribute("Offer", def.Id)
					end
					row.Parent = sec
				end
			end
		end
	end
end
local function fmt(def, value: number): string
	return string.format(def.Format or "%s", value)
end
-- Affordability (Agent A, 2026-11-21: a BUY too expensive looked like any other): each row's next cost is kept, and
-- its BUY dims (a dark veil fades over its face) with a pink price while the shown tokens are short; it clears as
-- tokens come in.
local rowCosts: { [string]: number } = {}
local function findRow(id: string): Frame?
	local stage = upgradeGui:FindFirstChild("Root") and upgradeGui.Root:FindFirstChild("Stage")
	if not stage then
		return nil
	end
	for _, sec in stage:GetChildren() do
		local row = sec:IsA("ScrollingFrame") and sec:FindFirstChild("Row" .. id)
		if row and row:IsA("Frame") then
			return row
		end
	end
	return nil
end
local SHORT_PRICE = Color3.fromRGB(255, 160, 160)
local maxedSeen: { [string]: boolean } = {}
local function celebrateMax(id: string)
	local row = findRow(id)
	local plate = row and row:FindFirstChild("Maxed")
	if not (plate and plate:IsA("GuiObject")) then
		return
	end
	local sc = plate:FindFirstChild("FbPop")
	if not (sc and sc:IsA("UIScale")) then
		sc = Instance.new("UIScale")
		sc.Name = "FbPop"
		sc.Parent = plate
	end
	Feedback.pop(sc :: UIScale, 0.3)
	local label = plate:FindFirstChild("Label")
	if label and label:IsA("TextLabel") then
		Feedback.flash(label, Color3.fromRGB(255, 230, 0), 0.4)
	end
	Feedback.play("Good")
end
local function veilOf(buy: GuiObject): Frame
	local veil = buy:FindFirstChild("ShortVeil")
	if veil and veil:IsA("Frame") then
		return veil
	end
	local face = buy:FindFirstChild("Face")
	local f = Instance.new("Frame")
	f.Name = "ShortVeil"
	f.BackgroundColor3 = Color3.fromRGB(40, 40, 52)
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Size = if face and face:IsA("GuiObject") then face.Size else UDim2.fromScale(1, 1)
	f.ZIndex = buy.ZIndex
	local corner = Instance.new("UICorner")
	local faceCorner = face and face:FindFirstChildOfClass("UICorner")
	corner.CornerRadius = if faceCorner then faceCorner.CornerRadius else UDim.new(0, 13)
	corner.Parent = f
	f.Parent = buy -- (after the face: drawn over it, under the icon and the price)
	return f
end
-- BEST BUY (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 3; user: "it has to be more visible and
-- pleasing to see, one best next buy at a time, if not on the tab with the best buy reccomended the tab has a "!" on
-- it"; mockup OKed 2026-12-04; was the small NEXT BEST tag of 2026-11-22): the one purchase Shared/Advisor recommends,
-- when it is a row of this window, gets a gold ring with a white shine running along it, a BEST BUY! ribbon with a crown
-- on its top-left corner and an arrow bobbing over its BUY. The tab holding it gets a red "!" while another tab is open;
-- the rail's UPGRADES "!" shows too (refreshRail). A rack item gets its rack sign (RackDisplay); HOT MACHINES (bought at
-- the burn machine) the quest panel. One set of instances, moved to the pick's row.
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys; user: "ci devono essere best buy separati per comprare tool e bag e
-- per gli upgrade"; mockups approved 2026-12-15) this window marks the BEST UPGRADE now (Advisor.PickUpgrade, its own pick,
-- there is always one until all is maxed), in green: a lime ring, a BEST UPGRADE! ribbon with a check, a lime arrow. The
-- racks keep the gold BEST BUY! (tools, bags, weapons); HOT MACHINES' marks are at the burn machine (FurnaceUpgrade).
local BEST_TABS: { [string]: boolean } = { General = true, Tool = true, Bag = true } -- Advisor.Where values that are tabs of this window
if RACK_V2 then
	BEST_TABS.Bag = nil -- (B, 2026-12-18) RackV2: no Bag tab (Advisor's CAPACITY picks are in the Tool tab)
end
local bestDeco: { ring: Frame, ribbon: Frame, arrow: ImageLabel, tweens: { Tween } }? = nil
local bestBangs: { [string]: Frame } = {}
local bestPick: string? = nil -- the tab holding the pick (nil: not in this window)
local function bestNew(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	for k, v in props do
		(i :: any)[k] = v
	end
	i.Parent = parent
	return i
end
local function bestDecoration()
	if bestDeco then
		return bestDeco
	end
	local icons = ReplicatedStorage:FindFirstChild("UiIcons")
	local FONT = Font.fromEnum(Enum.Font.FredokaOne)
	local ring = bestNew("Frame", { Name = "BestRing", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 8, 1, 8), BackgroundTransparency = 1, ZIndex = 9 })
	bestNew("UICorner", { CornerRadius = UDim.new(0, 18) }, ring)
	local rs = bestNew("UIStroke", { Thickness = 6, Color = Color3.new(1, 1, 1), ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, ring)
	local shine = bestNew("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("58C21F")),
			ColorSequenceKeypoint.new(0.45, Color3.fromHex("A6F25A")),
			ColorSequenceKeypoint.new(0.5, Color3.fromHex("FFFFFF")),
			ColorSequenceKeypoint.new(0.55, Color3.fromHex("A6F25A")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("58C21F")),
		}),
		Rotation = 20,
		Offset = Vector2.new(-1, 0),
	}, rs)
	local ribbon = bestNew("Frame", { Name = "BestRibbon", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(10, 4), Size = UDim2.fromOffset(220, 34), BackgroundColor3 = Color3.fromHex("8CFF00"), ZIndex = 12, Rotation = -4 })
	bestNew("UICorner", { CornerRadius = UDim.new(0, 10) }, ribbon)
	bestNew("UIStroke", { Thickness = 3, Color = Color3.new(0, 0, 0), ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, ribbon)
	bestNew("UIGradient", { Color = ColorSequence.new(Color3.fromHex("D8FF7A"), Color3.fromHex("58C21F")), Rotation = 90 }, ribbon)
	bestNew("ImageLabel", { Name = "Check", BackgroundTransparency = 1, Image = if icons then icons:GetAttribute("check") or "" else "", Position = UDim2.fromOffset(4, -6), Size = UDim2.fromOffset(40, 40), ZIndex = 13 }, ribbon)
	local t = bestNew("TextLabel", { Name = "Label", BackgroundTransparency = 1, FontFace = FONT, Text = "BEST UPGRADE!", TextSize = 22, TextColor3 = Color3.new(1, 1, 1), Position = UDim2.fromOffset(44, 0), Size = UDim2.fromOffset(170, 34), ZIndex = 13 }, ribbon)
	bestNew("UIStroke", { Thickness = 2.5, Color = Color3.new(0, 0, 0) }, t)
	-- the arrow icon points right; Rotation 90 points it down at the BUY. (A, 2026-12-15) Lime, as the approved mockup
	-- (the icon itself is gold).
	local arrow = bestNew("ImageLabel", { Name = "BestArrow", BackgroundTransparency = 1, ImageColor3 = Color3.fromHex("8CFF00"), Image = if icons then icons:GetAttribute("arrow") or "" else "", AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(44, 44), Rotation = 90, ZIndex = 14 })
	local tweens = {
		TweenService:Create(shine, TweenInfo.new(1.6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Offset = Vector2.new(1, 0) }),
	}
	bestDeco = { ring = ring, ribbon = ribbon, arrow = arrow, tweens = tweens }
	return bestDeco :: any
end
-- the arrow's bob: over the BUY pointing down, or (the list's top row, where the list would cut it) left of the BUY
-- pointing right
local bestBob: Tween? = nil
local function placeArrow(arrow: ImageLabel, row: Frame)
	local buy = row:FindFirstChild("Buy")
	local bx = if buy and buy:IsA("GuiObject") then buy.Position.X.Offset else 676
	local by = if buy and buy:IsA("GuiObject") then buy.Position.Y.Offset else 51
	local bw = if buy and buy:IsA("GuiObject") then buy.Size.X.Offset else 140
	local bh = if buy and buy:IsA("GuiObject") then buy.Size.Y.Offset else 62
	local top = row.Position.Y.Offset < 24
	local from: UDim2, to: UDim2
	if top then
		arrow.AnchorPoint = Vector2.new(1, 0.5)
		arrow.Rotation = 0
		from = UDim2.fromOffset(bx - bw / 2 - 2, by)
		to = UDim2.fromOffset(bx - bw / 2 - 10, by)
	else
		arrow.AnchorPoint = Vector2.new(0.5, 1)
		arrow.Rotation = 90
		from = UDim2.fromOffset(bx, by - bh / 2 + 4)
		to = UDim2.fromOffset(bx, by - bh / 2 - 4)
	end
	if bestBob then
		bestBob:Cancel()
	end
	arrow.Position = from
	bestBob = TweenService:Create(arrow, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = to })
	;(bestBob :: Tween):Play()
end
local function bestBang(key: string): Frame?
	if bestBangs[key] then
		return bestBangs[key]
	end
	local stage = upgradeGui:FindFirstChild("Root") and upgradeGui.Root:FindFirstChild("Stage")
	local tab = if upgradeHub then upgradeHub.entry(key) else stage and stage:FindFirstChild("Tab" .. key) -- (A, 2026-12-20: v2, the list's entry)
	if not (tab and tab:IsA("GuiObject")) then
		return nil
	end
	-- (B, 2026-12-19, phone UI; every device: a bug) the "!" sat over the tab's label (a long one, STRUMENTO in Italian, runs to
	-- the tab's right end): now on the tab's top-right corner above the label's line, a little smaller (28 for 34)
	local bang = bestNew("Frame", { Name = "BestBang", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -6, 0, -6), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = Color3.fromHex("E8343A"), ZIndex = 30, Visible = false }, tab)
	bestNew("UICorner", { CornerRadius = UDim.new(1, 0) }, bang)
	bestNew("UIStroke", { Thickness = 3, Color = Color3.new(0, 0, 0), ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, bang)
	local t = bestNew("TextLabel", { Name = "Text", BackgroundTransparency = 1, FontFace = Font.fromEnum(Enum.Font.FredokaOne), Text = "!", TextSize = 22, TextColor3 = Color3.new(1, 1, 1), Size = UDim2.fromScale(1, 1), ZIndex = 31 }, bang) -- (B, 2026-12-19: 22 for 26, the smaller "!")
	bestNew("UIStroke", { Thickness = 2, Color = Color3.new(0, 0, 0) }, t)
	bestNew("UIScale", { Name = "FbPop" }, bang)
	bestBangs[key] = bang
	return bang
end
local function paintNextBest()
	local rec = Advisor.PickUpgrade(player) -- (A, 2026-12-15: the BEST UPGRADE, its own kept pick; was Pick, the one BEST BUY)
	local where = Advisor.Where(rec)
	local row: Frame? = nil
	if rec and where and BEST_TABS[where] then
		row = findRow(if rec.Kind == "BagLevel" then "Bag" else rec.Id)
	end
	bestPick = if row then (if upgradeHub then upgradeHub.keyOf(rec.Id) else where) else nil -- (A, 2026-12-20: v2, the entry holding it)
	local deco = bestDecoration()
	-- the pick's row draws over its neighbours (the arrow and the ribbon reach over the row above; the rows' child order
	-- is not their order on screen): one ZIndex up while it holds the decorations, its own back after
	local held = deco.ring.Parent
	if held and held ~= row and held:IsA("GuiObject") then
		local z = held:GetAttribute("BestZ")
		if typeof(z) == "number" then
			held.ZIndex = z
			held:SetAttribute("BestZ", nil)
		end
	end
	if row then
		if row:GetAttribute("BestZ") == nil then
			row:SetAttribute("BestZ", row.ZIndex)
			row.ZIndex += 1
		end
		if deco.ring.Parent ~= row then
			deco.ring.Parent = row
			deco.ribbon.Parent = row
			deco.arrow.Parent = row
			-- the list's top row: the ribbon sits on the row's bottom edge, so the list does not cut it (A, 2026-12-15: it sat
			-- 13 px lower than on the other rows, and the longer BEST UPGRADE! ribbon hid the item's name there)
			local face = row:FindFirstChild("Face")
			deco.ribbon.Position = UDim2.fromOffset(10, if row.Position.Y.Offset < 24 then (if face and face:IsA("GuiObject") then face.Size.Y.Offset else 102) else 4)
			placeArrow(deco.arrow, row)
			if upgradeHub then
				-- (A, 2026-12-22) v3: a small BEST tag beside the name (the ribbon hid it); no ribbon, no arrow
				upgradeHub.best(row)
				deco.ribbon.Parent = nil
				deco.arrow.Parent = nil
				if bestBob then
					bestBob:Cancel()
					bestBob = nil
				end
			end
			for _, tw in deco.tweens do
				tw:Play()
			end
		end
	elseif deco.ring.Parent then
		deco.ring.Parent = nil
		deco.ribbon.Parent = nil
		deco.arrow.Parent = nil
		if upgradeHub then
			upgradeHub.best(nil) -- (A, 2026-12-22) v3
		end
		for _, tw in deco.tweens do
			tw:Pause()
		end
		if bestBob then
			bestBob:Cancel()
			bestBob = nil
		end
	end
	-- the "!" on the tab holding the pick, while another tab is open
	local open = upgradeGui:GetAttribute("Tab")
	for key in (if upgradeHub then upgradeHub.keys else BEST_TABS) do -- (A, 2026-12-20: v2, the list's entries)
		local want = not upgradeHub and bestPick == key and open ~= key -- (A, 2026-12-22) v3: the green counts sit there
		local bang = if want then bestBang(key) else bestBangs[key]
		if bang and bang.Visible ~= want then
			bang.Visible = want
			local sc = bang:FindFirstChild("FbPop")
			if want and sc and sc:IsA("UIScale") then
				Feedback.pop(sc, 0.4)
			end
		end
	end
end
upgradeGui:GetAttributeChangedSignal("Tab"):Connect(function()
	paintNextBest()
end)
local function paintBuys()
	local tokens = shownTokens()
	for id, cost in rowCosts do
		local row = findRow(id)
		local buy = row and row:FindFirstChild("Buy")
		if buy and buy:IsA("GuiObject") then
			local short = cost > tokens
			-- (2026-11-22, UI quality pass) lime when it can be bought, grey when the tokens are short (was a dark veil and pink numbers)
			local pal = if short then M.COLOR.btnGrey else M.COLOR.btnLime
			buy.BackgroundColor3 = pal[3]
			local face = buy:FindFirstChild("Face")
			local fgr = face and face:FindFirstChildOfClass("UIGradient")
			if fgr then
				fgr.Color = ColorSequence.new(pal[1], pal[2])
			end
			local price = buy:FindFirstChild("Price")
			if price and price:IsA("TextLabel") then
				local pc = Color3.new(1, 1, 1)
				if price.TextColor3 ~= pc then
					TweenService:Create(price, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { TextColor3 = pc }):Play()
				end
			end
		end
	end
	if upgradeHub then
		upgradeHub.paint() -- (A, 2026-12-20) v2: the token pill, the locked tools' rows
	end
	paintNextBest()
end
local function refreshUpgrade()
	prune()
	local function setRow(def)
		local level = shownLevel("Up_" .. def.Id)
		local cur, nxt = def.Levels[level], def.Levels[level + 1]
		if not cur then
			return
		end
		rowCosts[def.Id] = if nxt then upCost(nxt.Cost) else math.huge
		-- (Agent A, 2026-11-22) the moment a row reaches MAXED: its plate pops gold with a bright click
		local isMax = nxt == nil
		if maxedSeen[def.Id] == false and isMax then
			task.defer(celebrateMax, def.Id)
		end
		maxedSeen[def.Id] = isMax
		M.setUpgradeRow(upgradeGui, def.Id, {
			level = level, max = #def.Levels, maxed = nxt == nil, cost = if nxt then upCost(nxt.Cost) else 0,
			valueText = if nxt then fmt(def, cur.Value) .. " > " .. fmt(def, nxt.Value) else fmt(def, cur.Value),
		})
	end
	for _, def in Upgrades.General do
		setRow(def)
	end
	for _, tool in Upgrades.Tools do
		for _, def in tool.Upgrades do
			setRow(def)
		end
	end
	if RACK_V2 then -- (B, 2026-12-18, record B-2026-12-18-rack-viewer) no Bag tab: the CAPACITY rows above are the bag
		paintBuys()
		return
	end
	-- Bag tab (user 2026-11-14): one row, the equipped bag's level (bags are bought and equipped at the BAG zone rack)
	local eqId = equippedBag()
	local eqDef = bagDefs[eqId]
	local level = shownLevel("BagLevel")
	local cur, nxt = eqDef.Capacity[level], eqDef.Capacity[level + 1]
	rowCosts.Bag = if nxt and eqDef.LevelCost[level] then upCost(eqDef.LevelCost[level]) else math.huge
	if cur then
		M.setUpgradeRow(upgradeGui, "Bag", {
			level = level, max = #eqDef.Capacity, maxed = nxt == nil, cost = if nxt then upCost(eqDef.LevelCost[level] or 0) else 0,
			valueText = if nxt then formatNumber(cur) .. " > " .. formatNumber(nxt) .. " ITEMS" else formatNumber(cur) .. " ITEMS",
		})
	end
	setText(bagLevelRow:FindFirstChild("Title"), string.upper(eqDef.Name))
	setText(bagLevelRow:FindFirstChild("Desc"), "MORE ROOM IN THIS BAG")
	-- (2026-11-22) no bag: a locked-looking row with no level bar
	local noBag = player:GetAttribute("BagId") == ""
	local trk = bagLevelRow:FindFirstChild("Track")
	if trk and trk:IsA("GuiObject") then
		trk.Visible = not noBag
	end
	if noBag then
		-- no bag yet (tutorial, 2026-11-18): the hands carry LoopConfig.Hands; nothing to level up here
		M.setUpgradeRow(upgradeGui, "Bag", { level = 0, max = #eqDef.Capacity, maxed = false, cost = 0,
			valueText = "HANDS: " .. formatNumber(LoopConfig.Hands.Capacity) .. " ITEMS" })
		local buy = bagLevelRow:FindFirstChild("Buy")
		if buy and buy:IsA("GuiObject") then
			buy.Visible = false
		end
		setText(bagLevelRow:FindFirstChild("Title"), "NO BAG YET")
		setText(bagLevelRow:FindFirstChild("Desc"), "BUY ONE AT THE BAG PAD")
	end
	paintBuys()
end

-- Tool tab: only the equipped tool's rows (no header), stacked in their built order
local toolSection = upgradeGui:WaitForChild("Root"):WaitForChild("Stage"):WaitForChild("SecTool") :: ScrollingFrame
local toolRows = {}
for _, row in toolSection:GetChildren() do
	if row:IsA("Frame") and row:GetAttribute("Tool") then
		table.insert(toolRows, { Row = row, Shadow = toolSection:FindFirstChild(row.Name .. "Shadow") :: Frame?, Y = row.Position.Y.Offset })
	end
end
table.sort(toolRows, function(a, b) return a.Y < b.Y end)
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")
-- (Agent A, 2026-11-23, user: the "double" upgrade is the most fundamental, cheap and important one, so it comes first)
-- these rows lead their tool's list; the others keep their built order
local FIRST_ROWS = { RowHandGrabAmount = true, RowDieDouble = true, RowChipDouble = true, RowGoldenTouch = true }
-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) the tool whose upgrades the window sells: the one in hand,
-- or during a MAX TOOL (Systems/MaxToolShop: LentTool / OwnTool) the player's own (the lent tool's are not sold)
local function upgradeTool(): string
	local tool = player:GetAttribute("Tool")
	local lent = player:GetAttribute("LentTool")
	local own = player:GetAttribute("OwnTool")
	if typeof(lent) == "string" and lent ~= "" and typeof(own) == "string" and own ~= "" then
		tool = own
	end
	return if typeof(tool) == "string" then tool else Upgrades.DefaultTool
end
local function refreshTool()
	local tool = upgradeTool()
	-- bottom-centre tool slot shows the equipped tool's icon
	local info = Upgrades.Tools[tool]
	local slotIcon = hud:FindFirstChild("ToolSlot") and hud.ToolSlot:FindFirstChild("Stage") and hud.ToolSlot.Stage:FindFirstChild("Icon")
	local iconId = if info then uiIcons:GetAttribute(info.Icon) else nil
	if slotIcon and slotIcon:IsA("ImageLabel") and typeof(iconId) == "string" then
		slotIcon.Image = iconId
	end
	local y = if #toolRows > 0 then toolRows[1].Y else 0
	local ordered = {}
	for _, r in toolRows do
		if FIRST_ROWS[r.Row.Name] then
			table.insert(ordered, r)
		end
	end
	for _, r in toolRows do
		if not FIRST_ROWS[r.Row.Name] then
			table.insert(ordered, r)
		end
	end
	for _, r in ordered do
		local on = r.Row:GetAttribute("Tool") == tool
		r.Row.Visible = on
		if r.Shadow then
			r.Shadow.Visible = on
		end
		if on then
			r.Row.Position = UDim2.fromOffset(r.Row.Position.X.Offset, y)
			if r.Shadow then
				r.Shadow.Position = UDim2.fromOffset(r.Shadow.Position.X.Offset, y + 6)
			end
			y += r.Row.Size.Y.Offset + 12
		end
	end
	toolSection.CanvasSize = UDim2.fromOffset(0, y + 8)
	M.fitUpgrade(upgradeGui) -- the window's fixed height (2026-11-25; it followed the rows before)
	if upgradeHub then
		upgradeHub.toolChanged() -- (A, 2026-12-20) v2: the IN HAND chips
	end
end

local predictBuy: ((string) -> (string?, number?))? = nil -- set below, once the ching exists
local function refusedBuy(id: string, need: number)
	local row = findRow(id)
	local buy = row and row:FindFirstChild("Buy")
	if buy and buy:IsA("GuiObject") then
		Feedback.shake(buy, 7)
	end
	Feedback.notice(string.format("NEED %s MORE TOKENS", formatNumber(need)), "bad:tokens")
end
local lastBuyAt = -math.huge
if upgradeHub then
	-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) v2: the new window replaces the built one's parts in
	-- this player's copy, before M.live below binds its buttons
	upgradeHub.build(upgradeGui, {
		upgradeTool = upgradeTool,
		shownTokens = shownTokens,
		formatNumber = formatNumber,
		firstRows = FIRST_ROWS,
		rowCosts = rowCosts, -- (A, 2026-12-22) v3: the green counts, the gold bars
		refresh = function()
			refreshUpgrade()
		end,
	})
end
M.live(upgradeGui, {
	buy = function(id)
		if typeof(id) ~= "string" then
			return
		end
		local now = os.clock()
		if now - lastBuyAt < BUY_GAP then
			return -- the server would drop it, and the shown purchase would come back
		end
		lastBuyAt = now
		if predictBuy then
			local why, need = predictBuy(id)
			if why == "tokens" and need then
				refusedBuy(id, need)
			end
		end
		buyUpgrade:FireServer(id)
	end,
	tab = function(key)
		if upgradeHub then
			upgradeHub.select(key, true) -- (A, 2026-12-20) v2: a tool not owned opens its Robux prompt too
		else
			M.setTab(upgradeGui, key)
		end
	end,
	-- (A, 2026-12-20) v2: the pane's Robux button of a tool not owned
	robux = if upgradeHub then function()
		upgradeHub.prompt(nil)
	end else nil,
})

-- first person: the cursor shows only while a window is open, or while the player freed it (V / the MOUSE tile, below)
local mouseFree = false -- (Agent B, 2026-11-16)
-- the TOOLS / BAGS rack windows (StarterPlayerScripts.RackShop, 2026-11-17) count as open windows too
local rackGuis: { ScreenGui } = {}
-- the Robux shop and the settings window, opened from the right block in the heist (Agent A, 2026-11-20), count too;
-- only in the heist (in the lobby the cursor is free anyway)
local sideGuis: { ScreenGui } = {}
-- (A, 2026-12-17, readiness B1, record A-2026-12-16-fix-ui) a screen that takes clicks frees the mouse with a hidden Modal
-- button named FreeMouse (REVIVE, the LEAVE / STAY confirm, the nudge cards, spectate and GAME OVER, the results, the
-- ending), or is the gift window: the cursor shows while one is up (in first person it stayed hidden). Watched below.
local clickScreenUp = false
local function windowOpen(): boolean
	if upgradeGui.Enabled then
		return true
	end
	for _, gui in rackGuis do
		if gui.Enabled then
			return true
		end
	end
	if player:GetAttribute("InGame") == true then
		for _, gui in sideGuis do
			if gui.Enabled then
				return true
			end
		end
	end
	return false
end
local function syncMouse()
	local open = windowOpen()
	UserInputService.MouseIconEnabled = open or mouseFree or clickScreenUp
	local crosshair = hud:FindFirstChild("Crosshair")
	if crosshair and crosshair:IsA("GuiObject") then
		crosshair.Visible = not open and not mouseFree and not clickScreenUp
	end
	-- the objective sits where the window's title is, so it steps aside while a window is open
	local topRegion = hud:FindFirstChild("Top")
	if topRegion and topRegion:IsA("GuiObject") then
		topRegion.Visible = not open
	end
end
upgradeGui:GetPropertyChangedSignal("Enabled"):Connect(syncMouse)
syncMouse()
do
	-- the watcher (A, 2026-12-17, readiness B1): a FreeMouse button counts while Modal and drawn (every parent Visible, its
	-- ScreenGui Enabled); outside the heist the cursor is only ever shown here (the lobby keeps it on anyway)
	local buttons: { [GuiButton]: boolean } = {}
	local hooked: { [Instance]: boolean } = {}
	local queued = false
	local function drawn(inst: Instance): boolean
		local p: Instance? = inst
		while p and p ~= playerGui do
			if p:IsA("GuiObject") and not p.Visible then
				return false
			elseif p:IsA("LayerCollector") and not p.Enabled then
				return false
			end
			p = p.Parent
		end
		return p == playerGui
	end
	local function check()
		queued = false
		local up = false
		for b in buttons do
			if b.Modal and drawn(b) then
				up = true
				break
			end
		end
		if not up then
			local gift = playerGui:FindFirstChild("WH_GiftWindow")
			up = gift ~= nil and drawn(gift)
		end
		if up ~= clickScreenUp then
			clickScreenUp = up
			if up or player:GetAttribute("InGame") == true then
				syncMouse()
			end
		end
	end
	local function queue()
		if not queued then
			queued = true
			task.defer(check)
		end
	end
	local function hookChain(inst: Instance)
		local p: Instance? = inst
		while p and p ~= playerGui do
			local node = p :: Instance
			if not hooked[node] and (node:IsA("GuiObject") or node:IsA("LayerCollector")) then
				hooked[node] = true
				node:GetPropertyChangedSignal(if node:IsA("LayerCollector") then "Enabled" else "Visible"):Connect(queue)
				node.Destroying:Connect(function()
					hooked[node] = nil
				end)
			end
			p = node.Parent
		end
	end
	local function add(d: Instance)
		if d.Name == "FreeMouse" and d:IsA("GuiButton") and not buttons[d] then
			local b = d :: GuiButton
			buttons[b] = true
			b:GetPropertyChangedSignal("Modal"):Connect(queue)
			b.AncestryChanged:Connect(function()
				if b:IsDescendantOf(playerGui) then
					hookChain(b)
				end
				queue()
			end)
			-- kept while only unparented (drawn() is false then), so a re-parent adds no second set of connections
			b.Destroying:Connect(function()
				buttons[b] = nil
				queue()
			end)
			hookChain(b)
			queue()
		elseif d.Name == "WH_GiftWindow" and d:IsA("LayerCollector") then
			hookChain(d)
			queue()
		end
	end
	playerGui.DescendantAdded:Connect(add)
	playerGui.ChildRemoved:Connect(queue)
	for _, d in playerGui:GetDescendants() do
		add(d)
	end
	-- (A, 2026-12-17, readiness S7) the lobby keeps the cursor on every frame until the heist; once the menu is gone and
	-- the player is in the heist, the cursor follows the windows again (it stayed on until the first window toggle)
	local function heistCursor()
		task.defer(function()
			if player:GetAttribute("InGame") == true and player:GetAttribute("InMenu") ~= true then
				syncMouse()
			end
		end)
	end
	player:GetAttributeChangedSignal("InMenu"):Connect(heistCursor)
	player:GetAttributeChangedSignal("InGame"):Connect(heistCursor)
end
task.spawn(function()
	-- (2026-11-22, user, perf audit #24) the TOOLS / BAGS rack windows (FolkTools / FolkBags) were removed: both racks buy
	-- at the pad since 2026-11-17, and waiting 2 x 30 s for them held back the two windows below. rackGuis stays empty.
	for _, name in { "WH_LobbyRobux", "WH_GameSettings", "WH_FurnaceUpgrade" } do -- (A, 2026-11-25: + the HOT MACHINES window at the furnace)
		local gui = playerGui:WaitForChild(name, 30)
		if gui and gui:IsA("ScreenGui") then
			table.insert(sideGuis, gui)
			gui:GetPropertyChangedSignal("Enabled"):Connect(function()
				if player:GetAttribute("InGame") == true then
					syncMouse()
				end
			end)
		end
	end
	syncMouse()
end)

-- the tutorial's Upgrade step (TutStep is its index in TutorialConfig.Steps)
local upgradeStep: number? = nil
do
	local ok, cfg = pcall(require, ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TutorialConfig", 10))
	if ok and type(cfg) == "table" and type(cfg.Steps) == "table" then
		for i, st in cfg.Steps do
			if type(st) == "table" and st.Id == "Upgrade" then
				upgradeStep = i
				break
			end
		end
	end
end
-- (B, 2026-12-19, readiness item 3) no UPGRADES window once this player is out (Eliminated), at GAME OVER (EventState
-- GameOver) or under a results screen (ResultsPanel's local attribute ResultsOpen): the Q / U keys, the pad's Y, the rail
-- tile and the kiosk prompt all open it through openUpgrades
-- (B, 2026-12-19, finish) ResultsOpen is set on phones / touch only (its readers hide the hotbar on it): ResultsShown, set
-- by ResultsPanel on every device, also covers the PC VICTORY screen
local function upgradesBlocked(): boolean
	local es = ReplicatedStorage:FindFirstChild("EventState")
	return player:GetAttribute("Eliminated") == true or player:GetAttribute("ResultsOpen") == true
		or player:GetAttribute("ResultsShown") == true or (es ~= nil and es:GetAttribute("GameOver") == true)
		-- (B, 2026-12-19, finish review) and while the REVIVE card is up (ReviveClient's local ReviveCard): the paid card
		-- starts with no pad selection, so the D-pad's up (the Upgrades bind) reached the game and opened UPGRADES under the
		-- card (DisplayOrder 40 under 70), whose first button then took the pad's selection unseen
		or player:GetAttribute("ReviveCard") == true
end
local function openUpgrades(on: boolean)
	if on and upgradesBlocked() then -- (B, 2026-12-19, readiness item 3)
		return
	end
	if on == upgradeGui.Enabled then
		if not on then
			-- (B, 2026-12-19, finish) a close while the window is already off (a cutscene turned it off with the HUD) counts a
			-- turn in FolkStudUI.show's ShowTurn, so the cutscene's end does not bring it back (EventCutscenes compares it)
			upgradeGui:SetAttribute("ShowTurn", (tonumber(upgradeGui:GetAttribute("ShowTurn")) or 0) + 1)
		end
		return
	end
	refreshUpgrade()
	if on and upgradeHub then
		upgradeHub.select(upgradeHub.currentKey(), false) -- (A, 2026-12-20) v2: every time on the tool in hand (user)
	end
	-- (A, 2026-12-17, readiness ADHD S5) in the tutorial's Upgrade step the window opens on the Tool tab, where BIGGER
	-- BUCKET is (it opened on General, and a pointer had to send the player to TOOL first)
	if on and upgradeStep ~= nil and player:GetAttribute("TutStep") == upgradeStep then
		M.setTab(upgradeGui, "Tool")
	end
	M.show(upgradeGui, on)
end
-- (B, 2026-12-19, readiness item 3) an open window closes when one of them comes
local function closeIfBlocked()
	if upgradesBlocked() then
		openUpgrades(false) -- (B, 2026-12-19, finish) also while a cutscene holds it off: openUpgrades counts that close
	end
end
player:GetAttributeChangedSignal("Eliminated"):Connect(closeIfBlocked)
player:GetAttributeChangedSignal("ResultsOpen"):Connect(closeIfBlocked)
player:GetAttributeChangedSignal("ResultsShown"):Connect(closeIfBlocked) -- (B, 2026-12-19, finish)
player:GetAttributeChangedSignal("ReviveCard"):Connect(closeIfBlocked) -- (B, 2026-12-19, finish review)
task.spawn(function()
	local es = ReplicatedStorage:WaitForChild("EventState", 30)
	if es then
		es:GetAttributeChangedSignal("GameOver"):Connect(closeIfBlocked)
	end
end)

-- the kiosk prompt opens the window (the server ignores this action)
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who == player and prompt:GetAttribute("Action") == "OpenUpgrades" then
		openUpgrades(true)
	end
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	-- Q or U (Q since 2026-11-21, user: "cambia bind cosi che gli upgrade si aprano con q"; it was B from 2026-11-16;
	-- shown on the UPGRADES tile) (Shared/Device.Binds.Upgrades: Q or U, gamepad Y or D-pad up)
	if Device.isKey("Upgrades", input.KeyCode) then
		openUpgrades(not upgradeGui.Enabled)
	end
end)
Device.on("Upgrades", function(down)
	if down then
		openUpgrades(not upgradeGui.Enabled)
	end
end)

-- the on-screen UPGRADES button (Agent B, 2026-11-16, record B-2026-11-16-world-events; user: "fai la gui, cioe il tasto
-- che cliccando ti fa entrare negli upgrade"): StarterGui.UpgradeRail, a FolkStudUI left-rail tile placed on the right at
-- the tokens' height. It toggles the window like the U key; its "!" tag shows while an upgrade is affordable (the same
-- levels and costs as the window's rows, on the shown levels).
local rail = playerGui:WaitForChild("UpgradeRail", 10)
local railTag: GuiObject? = nil
-- The right block (Agent A, 2026-11-20, record A-2026-11-20-game-rail-shop-button; FolkStudUI.gameRail; user: SHOP over
-- UPGRADES + SETTINGS over UNLOCK MOUSE): SHOP opens the Robux shop (StarterGui/WH_LobbyRobux, bound for the whole visit
-- by StarterPlayerScripts/RobuxShopClient), SETTINGS the settings window (GameSettings, through Device's action bus:
-- "SettingsTile" toggles it, "SettingsClose" closes it). One of the three windows at a time.
local function openSide(offer: string)
	local shop = playerGui:FindFirstChild("WH_LobbyRobux")
	if offer == "Settings" then
		if upgradeGui.Enabled then
			openUpgrades(false)
		end
		if shop and shop:IsA("ScreenGui") and shop.Enabled then
			M.show(shop, false)
		end
		Device.fire("SettingsTile", true)
	elseif shop and shop:IsA("ScreenGui") then
		local opening = not shop.Enabled
		if opening then
			if upgradeGui.Enabled then
				openUpgrades(false)
			end
			Device.fire("SettingsClose", true)
		end
		M.show(shop, opening)
	end
end
upgradeGui:GetPropertyChangedSignal("Enabled"):Connect(function()
	if upgradeGui.Enabled then
		local shop = playerGui:FindFirstChild("WH_LobbyRobux")
		if shop and shop:IsA("ScreenGui") and shop.Enabled then
			M.show(shop, false)
		end
		Device.fire("SettingsClose", true)
	end
end)
local setMouseFree: (boolean, boolean?) -> () = function() end -- set below, once the rail is known
if rail and rail:IsA("ScreenGui") then
	M.live(rail, {
		open = function(offer)
			if offer == "Mouse" then
				setMouseFree(not mouseFree)
			elseif offer == "WH_LobbyRobux" or offer == "Settings" then
				openSide(offer)
			else
				openUpgrades(not upgradeGui.Enabled)
			end
		end,
	})
	local upTile = rail:FindFirstChild("TileUPGRADES", true)
	local tag = upTile and upTile:FindFirstChild("Tag")
	railTag = if tag and tag:IsA("GuiObject") then tag else nil
end
-- G opens the SHOP, P the SETTINGS, in the heist (Agent A, 2026-11-21, record A-2026-11-21-armory-east-binds; user:
-- "aggiungi bind a shop e impostazioni"; Shared/Device.Binds.Shop / .Settings). Keyboard only here: the gamepad's
-- D-pad down for the settings stays with GameSettings. Like the tiles, one of the three windows at a time.
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if player:GetAttribute("InGame") ~= true or player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true then
		return
	end
	if Device.isKey("Shop", input.KeyCode) then
		openSide("WH_LobbyRobux")
	elseif Device.isKey("Settings", input.KeyCode) then
		openSide("Settings")
	end
end)

-- free mouse (Agent B, 2026-11-16, record B-2026-11-16-world-events; user: "aggiungi un button per unlockare il mouse tipo
-- v, e mettilo a schermo"): V or the MOUSE tile shows a free cursor in first person through an invisible Modal button
-- (the same way the windows free it). The tile turns green while the cursor is free. Locking again makes the engine jump
-- the view once (measured by A on window close), so the view is held for a few frames, like FolkStudUI does for windows.
-- Back to locked when the menu opens. Touch-only devices have no cursor: the tile hides there.
do
	local mouseTile = rail and rail:FindFirstChild("TileMOUSE", true)
	local mouseShadow = rail and rail:FindFirstChild("TileMOUSEShadow", true)
	local face = mouseTile and mouseTile:FindFirstChild("Face")
	local faceGrad = face and face:FindFirstChildOfClass("UIGradient")
	local lockedColors = if faceGrad then faceGrad.Color else nil
	local freeColors = ColorSequence.new(M.COLOR.lime[1], M.COLOR.lime[2])
	local modal: TextButton? = nil
	if rail and rail:IsA("ScreenGui") then
		local stage = rail:FindFirstChild("Stage", true)
		local b = Instance.new("TextButton")
		b.Name = "FreeMouseModal"
		b.Modal = true
		b.Text = ""
		b.BackgroundTransparency = 1
		b.Size = UDim2.fromOffset(1, 1)
		b.Visible = false
		b.Parent = stage or rail
		modal = b
	end
	-- the MOUSE tile and the key badges follow the input in use (Agent A, 2026-11-19): a cursor exists only with a
	-- mouse, so the tile shows on keyboard and mouse alone; the badges show the key, the gamepad's button, or nothing
	local function syncInput()
		local withMouse = Device.input() == "keyboard"
		if mouseTile and mouseTile:IsA("GuiObject") then
			mouseTile.Visible = withMouse
			if mouseShadow and mouseShadow:IsA("GuiObject") then
				mouseShadow.Visible = withMouse
			end
			local key = mouseTile:FindFirstChild("Key")
			if key and key:IsA("GuiObject") then
				Device.badge(key, "Mouse")
			end
		end
		local upTile = rail and rail:FindFirstChild("TileUPGRADES", true)
		local upKey = upTile and upTile:FindFirstChild("Key")
		if upKey and upKey:IsA("GuiObject") then
			Device.badge(upKey, "Upgrades")
		end
		local shopTile = rail and rail:FindFirstChild("TileSHOP", true)
		local shopKey = shopTile and shopTile:FindFirstChild("Key")
		if shopKey and shopKey:IsA("GuiObject") then
			Device.badge(shopKey, "Shop")
		end
		local setTile = rail and rail:FindFirstChild("TileSETTINGS", true)
		local setKey = setTile and setTile:FindFirstChild("Key")
		if setKey and setKey:IsA("GuiObject") then
			Device.badge(setKey, "Settings")
		end
	end
	syncInput()
	Device.Changed:Connect(function()
		syncInput()
		if Device.input() ~= "keyboard" and mouseFree then
			setMouseFree(false, true)
		end
	end)
	local HOLD = "WH_FreeMouseHold"
	local function holdView()
		local cam = workspace.CurrentCamera
		if not cam or cam.CameraType ~= Enum.CameraType.Custom then
			return
		end
		local rot = cam.CFrame.Rotation
		local stop = os.clock() + 0.15
		RunService:UnbindFromRenderStep(HOLD)
		RunService:BindToRenderStep(HOLD, Enum.RenderPriority.Camera.Value + 1, function()
			local c = workspace.CurrentCamera
			if os.clock() > stop or not c or c.CameraType ~= Enum.CameraType.Custom then
				RunService:UnbindFromRenderStep(HOLD)
				return
			end
			local focus = c.Focus.Position
			c.CFrame = CFrame.new(focus) * rot * CFrame.new(0, 0, (c.CFrame.Position - focus).Magnitude)
		end)
	end
	setMouseFree = function(on: boolean, quiet: boolean?)
		if on == mouseFree then
			return
		end
		mouseFree = on
		if modal then
			modal.Visible = on
		end
		if faceGrad and lockedColors then
			faceGrad.Color = if on then freeColors else lockedColors
		end
		-- the wide button says what it does (user 2026-11-20: "UNLOCK MOUSE")
		local label = mouseTile and mouseTile:FindFirstChild("Label")
		if label and label:IsA("TextLabel") then
			label.Text = if on then "LOCK MOUSE" else "UNLOCK MOUSE"
		end
		syncMouse()
		if not on and not quiet and not upgradeGui.Enabled then
			holdView()
		end
	end
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if Device.isKey("Mouse", input.KeyCode) and Device.input() == "keyboard" then
			setMouseFree(not mouseFree)
		end
	end)
	player:GetAttributeChangedSignal("InMenu"):Connect(function()
		if player:GetAttribute("InMenu") == true then
			setMouseFree(false, true)
		end
	end)
end
local function anyAffordable(): boolean
	local tokens = attr(player, "Tokens")
	local function can(def): boolean
		if def.BuyAt then
			return false -- (A, 2026-11-25, furnace rework) HOT MACHINES is bought at the burn machine, not in this window
		end
		local level = shownLevel("Up_" .. def.Id)
		local nxt = def.Levels[level + 1]
		return def.Levels[level] ~= nil and nxt ~= nil and upCost(nxt.Cost) <= tokens
	end
	for _, def in Upgrades.General do
		if can(def) then
			return true
		end
	end
	local info = Upgrades.Tools[upgradeTool()] -- (A, 2026-12-04: the own tool during a MAX TOOL)
	if info then
		for _, def in info.Upgrades do
			if can(def) then
				return true
			end
		end
	end
	local eqDef = bagDefs[equippedBag()]
	local level = shownLevel("BagLevel")
	if not RACK_V2 and eqDef and eqDef.Capacity[level] ~= nil and eqDef.Capacity[level + 1] ~= nil then -- (B, 2026-12-18: RackV2, no bag levels)
		local cost = eqDef.LevelCost[level]
		return typeof(cost) == "number" and upCost(cost) <= tokens
	end
	return false
end
local function refreshRail()
	local tag = railTag
	if tag then
		-- (A, 2026-12-04, item 3) also while the BEST BUY is a row of the upgrade window (paintNextBest)
		local on = anyAffordable() -- (A, 2026-12-15: the window always holds a BEST UPGRADE now, so it no longer lights the "!")
		if tag.Visible ~= on then
			tag.Visible = on
			-- (Agent A, 2026-11-22) something just became affordable: the "!" pops in with a soft blip
			if on and hudLive() then
				local sc = tag:FindFirstChild("FbPop")
				if not (sc and sc:IsA("UIScale")) then
					sc = Instance.new("UIScale")
					sc.Name = "FbPop"
					sc.Parent = tag
				end
				Feedback.pop(sc :: UIScale, 0.6)
				Feedback.play("Good", { volume = 0.7 })
			end
		end
	end
end

-- coin "ching": loud when an upgrade is bought, lighter when tokens are paid out ------------------------
local chingSource = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds"):WaitForChild("CoinChing") :: Sound
local lastTokens = attr(player, "Tokens")
local lastUpgradeCount = attr(player, "UpgradeCount")
local lastTokenChing = 0
local gainPending, gainScheduled = 0, false
local function playChing(volumeScale: number, speed: number)
	if chingSource.SoundId == "" then
		return
	end
	-- (A, 2026-11-29 sound pass) pooled voice with SFX group (was a Clone per play, no group); Feedback.playId adds the
	-- 0.92-1.08 pitch itself, so the caller's `speed` (Feedback.pitch()) is not applied twice
	Feedback.playId(chingSource.SoundId, chingSource.Volume * volumeScale, 1, 0.04)
end
local COUNTUP_MIN = 200 -- (A, 2026-11-29 sound pass) a payout from here (about a Pack100) gets the count-up instead of one ching
local lastCountUp = -math.huge
local function onEconomyChanged(name: string)
	if name == "UpgradeCount" then
		local count = attr(player, "UpgradeCount")
		if count > lastUpgradeCount then
			-- purchases this client predicted played their ching at the click
			local fresh = count - lastUpgradeCount
			local skip = math.min(fresh, predictedChings)
			predictedChings -= skip
			if fresh > skip then
				playChing(1, Feedback.pitch())
			end
		end
		lastUpgradeCount = count
	elseif name == "Tokens" then
		local tokens = attr(player, "Tokens")
		local now = os.clock()
		if tokens > lastTokens and now - lastTokenChing > 0.15 then
			lastTokenChing = now
			local delta = tokens - lastTokens
			if delta >= COUNTUP_MIN and now - lastCountUp > 1 and hudLive() then
				-- (A, 2026-11-29 sound pass) big payout: accelerating chip ticks + ching, steps grow with log2 of the amount
				lastCountUp = now
				Feedback.countUp(math.clamp(math.floor(math.log(delta / COUNTUP_MIN, 2)) + 3, 3, 12))
			else
				playChing(0.45, Feedback.pitch())
			end
		end
		if tokens > lastTokens then
			-- (Agent A, 2026-11-21) a gold "+N" by the counter for every payout; payouts in the same moment merge
			gainPending += tokens - lastTokens
			if not gainScheduled then
				gainScheduled = true
				task.delay(0.12, function()
					gainScheduled = false
					local label = currencyStage:FindFirstChild("Tokens")
					if gainPending > 0 and label and label:IsA("TextLabel") and hudLive() then
						Feedback.float(label, "+" .. formatNumber(gainPending), Feedback.Colors.Gold, -1)
					end
					gainPending = 0
				end)
			end
		end
		lastTokens = tokens
	end
end

-- a purchase shown at the click: the same checks as the server's (UpgradeSystem.Buy), on the shown values
predictBuy = function(id: string)
	local levels, attrName, needTool = nil, nil, nil
	if id == "Bag" then
		-- the equipped bag's capacity levels
		local def = bagDefs[equippedBag()]
		levels = {}
		for i = 1, #def.Capacity do
			levels[i] = { Cost = if i == 1 then 0 else def.LevelCost[i - 1] }
		end
		attrName = "BagLevel"
	else
		for _, def in Upgrades.General do
			if def.Id == id then
				levels, attrName = def.Levels, "Up_" .. id
			end
		end
		for toolId, tool in Upgrades.Tools do
			for _, def in tool.Upgrades do
				if def.Id == id then
					levels, attrName, needTool = def.Levels, "Up_" .. id, toolId
				end
			end
		end
	end
	if not levels or not attrName then
		return
	end
	if needTool then
		if (if upgradeHub then not upgradeHub.owns(needTool) else upgradeTool() ~= needTool) then -- (A, 2026-12-04: the own tool during a MAX TOOL; A, 2026-12-20: v2, any tool owned)
			return "tool" -- the server asks to equip that tool first
		end
	end
	prune()
	local level = shownLevel(attrName)
	local nextLevel = levels[level + 1]
	if not nextLevel then
		return "maxed" -- the server's notice says so
	end
	local nextCost = upCost(nextLevel.Cost) -- (2026-11-26) with the DISCOUNT upgrade, as the server takes it
	if shownTokens() < nextCost then
		return "tokens", nextCost - shownTokens()
	end
	table.insert(pending, { Attr = attrName, Level = level + 1, Cost = nextCost, At = os.clock() })
	predictedChings += 1
	playChing(1, Feedback.pitch())
	-- the bought row lights up (its level flashes lime, the BUY pops)
	local row = findRow(id)
	local track = row and row:FindFirstChild("Track")
	local lvl = track and track:FindFirstChild("Level")
	if lvl and lvl:IsA("TextLabel") then
		Feedback.flash(lvl, Feedback.Colors.Good, 0.35)
	end
	local buy = row and row:FindFirstChild("Buy")
	local bpop = buy and buy:FindFirstChild("Pop")
	Feedback.pop(if bpop and bpop:IsA("UIScale") then bpop else nil, 0.16)
	if upgradeHub then
		upgradeHub.bought(row) -- (A, 2026-12-22) v3: the row lights up (it has no level text to flash)
	end
	refreshUpgrade()
	refreshTokens()
	-- a purchase the server refused has nothing to confirm it: show the server's values again after the timeout
	task.delay(PENDING_TIMEOUT + 0.05, function()
		refreshUpgrade()
		refreshTokens()
	end)
end

-- end banner rays spin while it shows
local rays = completed:FindFirstChild("Rays")
RunService.RenderStepped:Connect(function()
	if completed.Visible and rays and rays:IsA("GuiObject") and not Feedback.reduced() then -- (still under reduced motion)
		rays.Rotation = (os.clock() * 22) % 360
	end
end)

-- A publish changes several attributes in the same server step (Vault, Carried, InMachines, Burned; or the bag
-- attributes; or every Up_ at join): each refresh runs once at the end of that step instead of once per attribute
-- (Agent A, 2026-11-13, performance audit; same frame, same result).
local queued: { [() -> ()]: boolean } = {}
local function queue(refresh: () -> ())
	if not queued[refresh] then
		queued[refresh] = true
		task.defer(function()
			queued[refresh] = nil
			refresh()
		end)
	end
end
state.AttributeChanged:Connect(function()
	queue(refreshGoal)
end)
player.AttributeChanged:Connect(function(name)
	if name == "NoticeId" then
		showNotice()
	else
		onEconomyChanged(name)
		queue(refreshStats)
		queue(refreshRail)
		if name == "Tokens" or name == "Discount" then
			queue(paintBuys)
		end
		if name == "BagLevel" or name == "BagId" or name == "BagsOwned" or name:sub(1, 3) == "Up_" or name == "Discount" then
			queue(refreshUpgrade)
		elseif name == "Tool" or name == "LentTool" or name == "OwnTool" then
			queue(refreshTool)
		end
	end
end)

refreshGoal()
refreshStats()
refreshUpgrade()
refreshTool()
refreshRail()

-- NEXT goal (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist - Video Tips", idea 3; user:
-- "per la numero 3 puoi fare tutto"): under the zone title, the next item on the racks that this player can work toward
-- (the cheaper of the next tool and the next bag, at the price the rack labels show: ShopPrice.For) with a thin bar of
-- the tokens toward it; lime with READY once it can be bought. Hidden while the tutorial's panel shows (it has its own
-- goals), outside the heist HUD, and once every tool and bag is owned.
do
	local ShopPrice = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice"))
	local ToolConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Tools"):WaitForChild("ToolConfig"))
	local FONT = Font.fromEnum(Enum.Font.FredokaOne)
	local GOLD, LIME = Color3.fromRGB(255, 200, 40), Color3.fromRGB(140, 255, 0)
	local holder = Instance.new("Frame")
	holder.Name = "Next"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.fromOffset(330, 192)
	holder.Size = UDim2.fromOffset(470, 44)
	holder.Visible = false
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 26)
	label.FontFace = FONT
	label.TextSize = 22
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.4
	stroke.Color = Color3.new(0, 0, 0)
	stroke.LineJoinMode = Enum.LineJoinMode.Bevel
	stroke.Parent = label
	label.Parent = holder
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.AnchorPoint = Vector2.new(0.5, 0)
	track.Position = UDim2.new(0.5, 0, 0, 30)
	track.Size = UDim2.fromOffset(300, 10)
	track.BackgroundColor3 = Color3.fromRGB(34, 16, 44)
	track.BorderSizePixel = 0
	local tc = Instance.new("UICorner")
	tc.CornerRadius = UDim.new(1, 0)
	tc.Parent = track
	local ts = Instance.new("UIStroke")
	ts.Thickness = 2
	ts.Color = Color3.new(0, 0, 0)
	ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ts.Parent = track
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = GOLD
	fill.BorderSizePixel = 0
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(1, 0)
	fc.Parent = fill
	fill.Parent = track
	track.Parent = holder
	holder.Parent = top

	local function ownedTools(): { [string]: boolean }
		local set: { [string]: boolean } = {}
		local raw = player:GetAttribute("ToolsOwned")
		if typeof(raw) == "string" then
			for id in raw:gmatch("[^,]+") do
				set[(id:split(":")[1])] = true
			end
		end
		return set
	end
	local function ownedBags(): { [string]: boolean }
		local set: { [string]: boolean } = {}
		local raw = player:GetAttribute("BagsOwned")
		if typeof(raw) == "string" then
			for part in raw:gmatch("[^,]+") do
				set[(part:split(":")[1])] = true
			end
		end
		return set
	end
	local function gearOwned(id: string): boolean
		local text = player:GetAttribute("Gear")
		return typeof(text) == "string" and table.find(string.split(text, ","), id) ~= nil
	end
	-- the next item of a ladder (the first one not owned), unless it is Black Market gear still locked
	local function nextGoal(): (string?, number?)
		local name: string?, cost: number? = nil, nil
		local tools = ownedTools()
		for number = 2, #ToolConfig.Tools + 1 do
			local def = ToolConfig.ByNumber[number]
			if def and not tools[def.Id] then
				if not (def.BlackMarket and not gearOwned(def.Id)) then
					name, cost = def.Name, ShopPrice.For(player, def.Cost)
				end
				break
			end
		end
		local bags = ownedBags()
		for _, def in LoopConfig.Bags do
			if not RACK_V2 and not bags[def.Id] then -- (B, 2026-12-18) RackV2: no bags to aim for
				local c = ShopPrice.For(player, def.Cost)
				if not (def.BlackMarket and not gearOwned(def.Id)) and (cost == nil or c < (cost :: number)) then
					name, cost = def.Name, c
				end
				break
			end
		end
		return name, cost
	end
	local shownFill = -1
	local function refreshNext()
		local name, cost = nextGoal()
		local tut = player:GetAttribute("TutStep")
		local show = name ~= nil and cost ~= nil and hudLive() and not (typeof(tut) == "number" and tut > 0)
		-- (A, 2026-11-22, record A-2026-11-22-quests) the next purchase is shown by the quest panel (QuestClient) now: this
		-- frame stays, never visible (EventController places its event line under HeistHud.Top.Next)
		holder.Visible = false
		if true then
			return
		end
		local have = attr(player, "Tokens")
		local ready = have >= (cost :: number)
		local str = if ready
			then string.format("NEXT: %s   READY!", string.upper(name :: string))
			else string.format("NEXT: %s   %s / %s", string.upper(name :: string), formatNumber(have), formatNumber(cost :: number))
		if label.Text ~= str then
			label.Text = str
		end
		label.TextColor3 = if ready then LIME else Color3.new(1, 1, 1)
		local f = math.clamp(have / math.max(1, cost :: number), 0, 1)
		if math.abs(f - shownFill) > 0.002 then
			shownFill = f
			TweenService:Create(fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(f, 1) }):Play()
		end
		fill.BackgroundColor3 = if ready then LIME else GOLD
	end
	for _, name in { "Tokens", "ToolsOwned", "BagsOwned", "Gear", "TutStep", "InGame", "Pass_VIP" } do
		player:GetAttributeChangedSignal(name):Connect(refreshNext)
	end
	hud:GetPropertyChangedSignal("Enabled"):Connect(refreshNext)
	task.spawn(function()
		while true do
			refreshNext()
			if upgradeGui.Enabled then
				paintNextBest() -- (a tool switch changes the rows in view)
			end
			task.wait(1)
		end
	end)
end
