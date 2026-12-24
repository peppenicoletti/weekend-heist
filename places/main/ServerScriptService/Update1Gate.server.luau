--!strict
-- Update1Gate (Agent B, 2026-12-17, record B-2026-12-17-update1-gate; user: "visto che l'agente A deve pubblicare dei fix,
-- fai in modo che le robe che verranno aggiunte nell'update 1 come le classi non vengano pubblicate anch'esse"): while
-- UPDATE 1 is not released (Shared/ReleaseFlags.Update1 false: every live server until the update's publish), this takes
-- its lobby UI out of StarterGui at server start, before anyone joins, so every player gets the lobby as it was before
-- the classes:
--   * WH_LobbyRail: no CLASSES tile; the tiles under it (SHOP, SKILLS, SETTINGS, INVITE) move up one step (the root's
--     GridStep) with their Slot / SlotTop, the root is one step shorter, and the root attribute CutHeight tells
--     MainMenu/LobbyHud (its INVITE hide) how much shorter.
--   * WH_LobbyRobux: no +1 CLASS SLOT card (the PC grid keeps its empty 3rd place, as before; the phone list closes the
--     gap, its canvas too) and HIGH ROLLER's line says "+ 5 MORE".
--   * WH_LobbyClasses (the CLASSES window) is removed.
--   * (B, 2026-12-19, pre-publish: no Update 1 on live) A's Christmas guis (WH_LobbyCrates, WH_XmasTile, WH_XmasBanner,
--     WH_XmasHud) are removed too, and what only UPDATE 1 reads leaves ReplicatedStorage for ServerStorage/Update1Hidden
--     (Assets/ClassStage, FolkXmasUI, Shared/XmasUI, Shared/Classes/ClassReveal), so live clients never download them.
--     Later added to that list: A's Santa boss (2026-12-20: Assets/Events/Santa, Shared/Events/SantaRig, SantaAnimData) and
--     the Christmas crates' shared modules (B, 2026-12-20: Shared/Skins, Shared/Christmas/CrateOdds). Every new UPDATE 1
--     asset under ReplicatedStorage needs its line at the end of this script (the names are exact; a rename is silent).
-- The rest is off in its own scripts: ClassService (no remotes, no class), Systems/ClassSystem, ClassClient, ClassBadge,
-- Shared/RobuxShopConfig (ClassSlot off sale). With Update1 on (Studio by default; live from the update's publish) this
-- does nothing. Studio: the ReplicatedStorage attribute DevUpdate1Off = true, set in Edit before Play, shows the live view.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage") -- (B, 2026-12-19, pre-publish: no Update 1 on live)
local StarterGui = game:GetService("StarterGui")

local ReleaseFlags = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any
if ReleaseFlags.Update1 then
	return
end

local function shiftUp(o: GuiObject, by: number)
	o.Position -= UDim2.fromOffset(0, by)
	-- FolkStudUI.live keeps a rail tile's column place here once it has laid the rail out (a copy already in a PlayerGui)
	local home = o:GetAttribute("ColumnHome")
	if typeof(home) == "UDim2" then
		o:SetAttribute("ColumnHome", home - UDim2.fromOffset(0, by))
	end
end

-- the lobby rail without its CLASSES tile
local function cutRail(container: Instance)
	local gui = container:FindFirstChild("WH_LobbyRail")
	local root = gui and gui:FindFirstChild("Root")
	local stage = root and root:FindFirstChild("Stage")
	local tile = stage and stage:FindFirstChild("TileCLASSES")
	if not (root and root:IsA("GuiObject") and stage and tile and tile:IsA("GuiObject")) then
		return
	end
	local step = root:GetAttribute("GridStep")
	local by: number = if typeof(step) == "number" and step > 0 then step else 122
	local slot = tile:GetAttribute("Slot")
	local mySlot: number = if typeof(slot) == "number" then slot else 1
	local myY = tile.Position.Y.Offset
	for _, n in { "TileCLASSES", "TileCLASSESShadow" } do
		local o = stage:FindFirstChild(n)
		if o then
			o:Destroy()
		end
	end
	for _, c in stage:GetChildren() do
		if c:IsA("GuiObject") then
			local s, top = c:GetAttribute("Slot"), c:GetAttribute("SlotTop")
			if typeof(s) == "number" and typeof(top) == "number" then
				if s > mySlot then
					c:SetAttribute("Slot", s - 1)
					c:SetAttribute("SlotTop", top - by)
					shiftUp(c, by)
				end
			elseif c.Position.Y.Offset > myY then
				shiftUp(c, by)
			end
		end
	end
	root.Size -= UDim2.fromOffset(0, by)
	local colH = root:GetAttribute("ColumnHeight")
	if typeof(colH) == "number" then
		root:SetAttribute("ColumnHeight", colH - by)
	end
	local cut = root:GetAttribute("CutHeight")
	root:SetAttribute("CutHeight", (if typeof(cut) == "number" then cut else 0) + by)
end

-- the Robux shop without the +1 CLASS SLOT card; HIGH ROLLER's line without it
local function cutShop(container: Instance)
	local gui = container:FindFirstChild("WH_LobbyRobux")
	local scroll = gui and gui:FindFirstChild("Scroll", true)
	if not (scroll and scroll:IsA("ScrollingFrame")) then
		return
	end
	for _, listName in { "Content", "ContentCompact" } do
		local list = scroll:FindFirstChild(listName)
		local card = list and list:FindFirstChild("CardClassSlot")
		if list and list:IsA("GuiObject") and card and card:IsA("GuiObject") then
			local y = card.Position.Y.Offset
			local rowMate, prevTop = false, -math.huge
			for _, c in list:GetChildren() do
				if c ~= card and c:IsA("GuiObject") and typeof(c:GetAttribute("ProductKey")) == "string" then
					local cy = c.Position.Y.Offset
					if cy == y then
						rowMate = true
					elseif cy < y and cy > prevTop then
						prevTop = cy
					end
				end
			end
			card:Destroy()
			local sh = list:FindFirstChild("CardClassSlotShadow")
			if sh then
				sh:Destroy()
			end
			-- alone in its row (the phone list): what follows moves up by one row (the card before it to this one)
			if not rowMate and prevTop > -math.huge then
				local by = y - prevTop
				for _, c in list:GetChildren() do
					if c:IsA("GuiObject") and c.Position.Y.Offset > y then
						c.Position -= UDim2.fromOffset(0, by)
					end
				end
				list.Size -= UDim2.fromOffset(0, by)
				local attr = if listName == "ContentCompact" then "CanvasCompact" else "CanvasPC"
				local canvas = scroll:GetAttribute(attr)
				if typeof(canvas) == "number" then
					scroll:SetAttribute(attr, canvas - by)
					if scroll.CanvasSize.Y.Offset == canvas then
						scroll.CanvasSize -= UDim2.fromOffset(0, by)
					end
				end
			end
		end
	end
	for _, o in gui:GetDescendants() do
		if o:IsA("TextLabel") and o:FindFirstAncestor("OfferHighRoller") and string.find(o.Text, "+ 6 MORE", 1, true) then
			o.Text = (string.gsub(o.Text, "%+ 6 MORE", "+ 5 MORE"))
		end
	end
end

local function cutAll(container: Instance)
	cutRail(container)
	cutShop(container)
	local classes = container:FindFirstChild("WH_LobbyClasses")
	if classes then
		classes:Destroy()
	end
	-- (B, 2026-12-19, pre-publish: no Update 1 on live) A's Christmas guis (built by FolkXmasUI, 2,316 instances):
	-- out of StarterGui too, so they never reach a live client (XmasClient only destroyed the player's copies)
	for _, n in { "WH_LobbyCrates", "WH_XmasTile", "WH_XmasBanner", "WH_XmasHud" } do
		local g = container:FindFirstChild(n)
		if g then
			g:Destroy()
		end
	end
end

cutAll(StarterGui)
-- a player already here (never on a live server: this runs at its start) gets the same on their copies
for _, p in Players:GetPlayers() do
	local pg = p:FindFirstChildOfClass("PlayerGui")
	if pg then
		cutAll(pg)
	end
end

-- (B, 2026-12-19, pre-publish: no Update 1 on live) what only UPDATE 1 reads goes from ReplicatedStorage to
-- ServerStorage/Update1Hidden, so live clients never download or preload it (WHLoading preloads all of Assets). Every
-- reader returns at its Update1 gate before touching it: Assets/ClassStage (ClassClient -> ClassScene, FindFirstChild),
-- Shared/Classes/ClassReveal (ClassClient -> ClassWindow, FindFirstChild), FolkXmasUI and Shared/XmasUI (XmasClient's
-- modules). Shared/Classes/ClassConfig and Shared/Christmas stay (read ungated).
local function hideFromClients(parent: Instance?, name: string)
	local o = parent and parent:FindFirstChild(name)
	if not o then
		return
	end
	local box = ServerStorage:FindFirstChild("Update1Hidden")
	if not box then
		local f = Instance.new("Folder")
		f.Name = "Update1Hidden"
		f.Parent = ServerStorage
		box = f
	end
	o.Parent = box
end
local shared = ReplicatedStorage:FindFirstChild("Shared")
hideFromClients(ReplicatedStorage:FindFirstChild("Assets"), "ClassStage")
hideFromClients(ReplicatedStorage, "FolkXmasUI")
hideFromClients(shared, "XmasUI")
hideFromClients(shared and shared:FindFirstChild("Classes"), "ClassReveal")
-- (B, 2026-12-20, pre-publish audit) A's Santa boss (XU-23: Assets/Events/Santa, Shared/Events/SantaRig + SantaAnimData)
-- is Update 1 only: nothing on live requires or reads it (EnemySystem, EventController and EndingCutscene take Token and
-- Police* by name), so it goes to Update1Hidden too. SantaRig requires SantaAnimData through script.Parent: both move.
local assets = ReplicatedStorage:FindFirstChild("Assets")
local sharedEvents = shared and shared:FindFirstChild("Events")
hideFromClients(assets and assets:FindFirstChild("Events"), "Santa")
hideFromClients(sharedEvents, "SantaRig")
hideFromClients(sharedEvents, "SantaAnimData")
-- (B, 2026-12-20, record B-2026-12-20-xmas-build) the CHRISTMAS CRATES' shared modules: Shared/Skins (SkinConfig) and
-- Shared/Christmas/CrateOdds are read only by Systems/XmasCrates and XmasUiReal, both Update 1 only (XmasService returns
-- before requiring XmasCrates; RobuxShopService reaches it only for a cane pack row, which exists only with Update 1).
-- Shared/Christmas itself stays (ModeConfig and XmasEconomy are read ungated).
hideFromClients(shared, "Skins")
hideFromClients(shared and shared:FindFirstChild("Christmas"), "CrateOdds")
-- (B, 2026-12-20, pre-publish audit, record B-2026-12-20-phone-robux-picker) A's Shared/Christmas/MapLighting (XU-15,
-- the Workshop map's light) is Update 1 only and nothing requires it yet: it goes too (a Christmas server, Update 1 on,
-- returns above and keeps it)
hideFromClients(shared and shared:FindFirstChild("Christmas"), "MapLighting")
