--!strict
-- RackViewer (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/"Rack Viewer and Tool
-- Capacity - Design"; user 2026-12-18: the rack seen through the camera, a label over every item, < > to browse, the
-- STATS, BUY / EQUIP with tokens, and the Robux INSTANT buy of an item for this match).
-- RACK V2 only: Shared/ReleaseFlags.RackV2 (off on live; in Studio only with the ReplicatedStorage attribute DevRackV2 =
-- true set in Edit before Play). Off: this script returns at once and the pads buy at E as before.
--   * Opening: E / gamepad X / a tap on the pad's card (StarterPlayerScripts/RackDisplay, button VIEW) at a TOOLS
--     (Casino/ToolRack) or ARMORY (Casino/ArmoryRack) pad. The server buys nothing on that prompt then (ToolService /
--     WeaponService return under RackV2): BUY / EQUIP go through Remotes.RackShop (RackShopService, kinds "Tool" and
--     "Weapon", which checks the rack, the order, the Black Market, the tutorial and the price), the Robux INSTANT through
--     Remotes.RobuxShop ("Buy", "MatchTool_<ToolId>" / "MatchTool_<WeaponId>"; Systems/MatchToolShop decides). Nothing is
--     decided here. (B, 2026-12-19, record B-2026-12-18-rack-viewer) INSTANT for the tools and the armory's weapons.
--   * (Agent A, 2026-12-24, record A-2026-12-24-rack-viewer-look; the user approved the mockups: "sì, costruiscilo come nelle
--     bozze") the look: the camera stands near ONE item, about twice as big as before; the pad's attribute RackFocus (its
--     best yaw in degrees, on this client only) tells RackDisplay to swing it slowly on that side instead of turning it all
--     the way round, before a dark niche, and RackShop to show a locked one in its own colours. On the stands and in the
--     strip a locked item stays a black silhouette (the user's choice, 2026-11-24).
--     The panel compares with the tool (or weapon) in hand: "old -> new", green up, orange down; for a tool its money per
--     second first (Shared/Economy, as the pad's card). A strip of tiles, bottom, jumps to any item. A locked item's button
--     goes to the one to buy first; short of tokens, the button says how many are missing. INSTANT shows only when it can
--     be bought. Gone: the floating labels, SPEED, the state line, the small lines under the names, the keys' bar.
--   * Camera: Scriptable while open. P = the pad's Plate/Display point, F = the rack's ViewFront attribute (the Map
--     package's RackLayoutV2: ToolRack +X, ArmoryRack -X; the same by default), R = (-F) x up = screen right. It stands
--     CAM_DIST (a weapon: CAM_DIST_WEAPON) studs in front of P, CAM_UP studs up, moved along R so the item sits in the middle of the free screen left
--     of the panel (at most 0.22 of the view's width); FOV 50.
--     0.5 s in, 0.3 s between items, 0.3 s out; ">" is the next RackNumber, on the screen's right on both racks.
--     CameraType, CFrame, FieldOfView and CameraSubject are put back exactly, then the view is held a few frames (the
--     holdView of ReplicatedStorage/FolkStudUI, a local function there, copied below) so the mouse lock does not jump it.
--     A cutscene that starts while the viewer is open takes the camera as it is (the cutscenes save the camera before
--     they set InCutscene): the viewer lets go without touching it, and once InCutscene is off again, a camera the
--     cutscene gave back as this viewer left it (Scriptable at the viewer's spot, FOV 50) is put back to normal.
--   * While open: the player attribute InRackView = true (on this client only). ToolController, WeaponController and
--     RackDisplay read it as a menu (no viewmodel, no tool or weapon input, no pad card); InMenu / InCutscene are never set
--     (many scripts read those). Movement and the game's keys are sunk (ContextActionService at a high priority; an Input
--     Action System context too, for a PlayerModule that uses it), the touch controls and the proximity prompts are off,
--     the mouse is free (a Modal button named FreeMouse: the HUD shows the cursor for it), this player's character is
--     hidden and other characters between the camera and the rack fade, as do the map's parts in the way. The ScreenGui
--     is a FolkStud "upgrade" window: the HUD around it hides (FolkStudUI.coverWatch) and pop-ups wait (Shared/PromptGate).
--   * Closes on X (the panel's corner), BACK (bottom left), Q, Backspace, Esc (Roblox's menu opens too) or gamepad B. While
--     it is open Roblox's player list is off (it is drawn over every game screen and covered the X). It closes by itself on death, a respawn, a teleport, the Roblox menu, a
--     cutscene, the heist's end, being downed or out, another window, the pad going away or the character 20+ studs from
--     where it opened.
-- (B, 2026-12-19, phone icons; user: the icons and windows are still too big on phones) a phone (touch + compact screen):
-- the < > arrows at 0.82 of the HUD's scale (44 px wide or more), clear tap areas of TAP_PX px or more on screen over X,
-- BUY and INSTANT (tapArea: the drawn buttons stay; BUY's and INSTANT's meet halfway in the gap between them), and the
-- panel's small texts at 11 px or more on screen (P.MinText); the panel keeps its size. PC, gamepad and tablets as before
-- (layout).

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
if (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 ~= true then
	return
end

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
local WeaponConfig = require(Shared:WaitForChild("Weapons"):WaitForChild("WeaponConfig")) :: any
local WeaponModels = require(Shared:WaitForChild("Weapons"):WaitForChild("WeaponModels")) :: any
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")
local kit = Folk.kit

----------------------------------------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------------------------------------

local FOV = 50
local IN_TIME, STEP_TIME, OUT_TIME = 0.5, 0.3, 0.3
local AWAY = 20 -- studs from where the viewer opened: it closes
local CAM_DIST, CAM_DIST_WEAPON, CAM_UP, CAM_AIM = 8.5, 7, 0.9, -0.15 -- studs from the item, over it, and where it looks (over the item)
local SINK_PRIORITY = Enum.ContextActionPriority.High.Value + 1000
local ACTION = "WH_RackViewer"
local TAP_PX = 45 -- (B, 2026-12-19, phone icons) a phone: the smallest tap area on screen
local HIDE_STEP, HOLD_STEP, HOLD_SECS = "WH_RackViewerHide", "WH_RackViewerHold", 0.15
local ROBUX_ICON = "rbxasset://textures/ui/common/robux.png"
local LIFT_TEXT: { [number]: string } = { [1] = "BUNDLES", [5] = "PACKS OF 5", [25] = "PACKS OF 25", [100] = "PACKS OF 100" }
local hex = Color3.fromHex
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local SOFT, GOLD_TEXT = hex("D8C8FF"), hex("FFD84A")
local UP_TEXT, DOWN_TEXT = hex("A6F25A"), hex("FFB34A") -- better / worse than what is in hand
local OLD_TEXT, NOTE_TEXT = hex("CBBBE6"), hex("FFB8A8")
local COLOR = Folk.COLOR
local WIN = Folk.WIN
local FONT = Folk.FONT
local PLATE = hex("28094A")
local HEAD_GOLD = ColorSequence.new({
	ColorSequenceKeypoint.new(0, hex("FFE56B")),
	ColorSequenceKeypoint.new(0.55, hex("FFBF1F")),
	ColorSequenceKeypoint.new(1, hex("FF9D12")),
})

local TILE, TILE_GAP = 88, 10 -- the strip's tiles, in design px
local TILE_LOCKED = { hex("35195C"), hex("22103F"), hex("14041F") }
local HERO_TOP, HERO_BOTTOM = hex("2C7A1C"), hex("17510F")
-- the yaw (degrees from how the server placed it) that shows each item best; the swing goes both ways from it
local BEST_YAW: { [string]: number } = {
	CashBucket = 30, LuckyDie = 30, BillRake = 235, BandMagnet = 75, IndustrialVacuum = 145, DominoChip = 70, JackpotGauntlet = 150,
	BaseballBat = 75, CardFan = 190, CasinoPistol = 110, RoyalFlush = 115,
}
-- the tools' pictures (the same as HUD/UpgradeHub and PassAdvisor); a weapon's tile shows its model
local TOOL_ART: { [string]: string } = {
	CashBucket = "rbxassetid://111963052396269",
	LuckyDie = "rbxassetid://87617947584629",
	BillRake = "rbxassetid://114921848726210",
	BandMagnet = "rbxassetid://117253748851634",
	IndustrialVacuum = "rbxassetid://101463541961724",
	DominoChip = "rbxassetid://78502312956201",
	JackpotGauntlet = "rbxassetid://126000806099290",
}

type RackInfo = { Kind: string, Attr: string, Front: Vector3, Title: string }
local RACKS: { [string]: RackInfo } = {
	ToolRack = { Kind = "Tool", Attr = "ToolId", Front = Vector3.new(1, 0, 0), Title = "EQUIPMENT" },
	ArmoryRack = { Kind = "Weapon", Attr = "WeaponId", Front = Vector3.new(-1, 0, 0), Title = "ARMORY" },
}

type Item = { Pad: Model, Display: Attachment, Def: any, Number: number }
type View = {
	Rack: Instance,
	Info: RackInfo,
	Front: Vector3,
	Right: Vector3,
	Items: { Item },
	Index: number,
	OpenAt: Vector3,
	InGame: any,
	InLobby: any,
}
-- Old "": nothing to compare with. Dir: 1 better, -1 worse, 0 the same
type Row = { Icon: string, Label: string, Old: string, New: string, Dir: number }

----------------------------------------------------------------------------------------------------
-- What the player has
----------------------------------------------------------------------------------------------------

local function icon(name: string): string
	local v = uiIcons:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end
local function tokens(): number
	local n = player:GetAttribute("Tokens")
	return if typeof(n) == "number" then n else 0
end
local function flag(name: string): boolean
	return player:GetAttribute(name) == true
end
-- "a,b,c" -> set
local function listSet(attr: string): { [string]: boolean }
	local set: { [string]: boolean } = {}
	local raw = player:GetAttribute(attr)
	if typeof(raw) == "string" then
		for id in string.gmatch(raw, "[^,]+") do
			set[id] = true
		end
	end
	return set
end
local function defFor(info: RackInfo, id: string): any
	return if info.Kind == "Tool" then ToolConfig.ById[id] else WeaponConfig.ById[id]
end
local function beforeOf(info: RackInfo, def: any): any
	return if info.Kind == "Tool" then ToolConfig.ByNumber[def.Number - 1] else WeaponConfig.Weapons[def.Number - 1]
end
-- the server's rules (ToolSystem / WeaponSystem.BuyOrEquip), for the words only: "equipped" | "owned" | "next" | "locked"
-- | "market" (a Black Market item not unlocked), and the reason a locked one is locked
local function stateOf(info: RackInfo, def: any): (string, string)
	local owned = listSet(if info.Kind == "Tool" then "ToolsOwned" else "WeaponsOwned")
	if owned[def.Id] then
		if info.Kind == "Tool" then
			return (if player:GetAttribute("Tool") == def.Id then "equipped" else "owned"), ""
		end
		return (if player:GetAttribute("Weapon") == def.Id and flag("WeaponOut") then "equipped" else "owned"), ""
	end
	if def.BlackMarket and not listSet("Gear")[def.Id] then
		return "market", "UNLOCK IT IN THE LOBBY"
	end
	local before = beforeOf(info, def)
	if before and not owned[before.Id] then
		return "locked", "BUY THE " .. tostring(before.Name) .. " FIRST"
	end
	return "next", ""
end
-- the price this player pays (VIP and DISCOUNT), as the server charges it
local function priceOf(def: any): number
	local ok, v = pcall(ShopPrice.For, player, def.Cost)
	return if ok and typeof(v) == "number" then v else (tonumber(def.Cost) or 0)
end
local function round(n: number): number
	return math.floor(n + 0.5)
end
-- the biggest cash pack any tool lifts in this mode (the Christmas mode has its own top), 100 when unknown
local function topLift(): number
	local folder = Shared:FindFirstChild("Christmas")
	local xeMod = if folder then folder:FindFirstChild("XmasEconomy") else nil
	local mcMod = if folder then folder:FindFirstChild("ModeConfig") else nil
	if not (xeMod and xeMod:IsA("ModuleScript") and mcMod and mcMod:IsA("ModuleScript")) then
		return 100
	end
	local ok, v = pcall(function()
		local xe = require(xeMod) :: any
		local mc = require(mcMod) :: any
		return xe.TopLift(mc.CurrentId())
	end)
	return if ok and typeof(v) == "number" and v > 0 then v else 100
end

type ToolStats = { Capacity: number?, PerGrab: number?, Stream: boolean, Reach: number?, Lift: number, Cash: number }
-- the bare hand (ToolConfig has no row for it): what is known of it, the rest is not compared
local function handStats(): ToolStats
	local cap = player:GetAttribute("BagCapacity")
	local eco = (Economy.Tools :: any).Hand
	return {
		Capacity = if typeof(cap) == "number" and cap > 0 then cap else nil, PerGrab = nil, Stream = false, Reach = nil, Lift = 1,
		Cash = if eco and typeof(eco.Cash) == "number" then eco.Cash else 0,
	}
end
-- a tool's numbers: this player's upgrade levels when owned, the base levels otherwise
local function toolStats(def: any, owned: boolean): ToolStats
	local levelOf: any = nil
	if owned then
		levelOf = function(upId: string): number
			local v = player:GetAttribute("Up_" .. upId)
			return if typeof(v) == "number" then v else 1
		end
	end
	-- (B, 2026-12-18, RackV2) with the crew's share of every grab (ToolConfig.CurrentYield), as ToolController delivers it
	local ok, st = pcall(ToolConfig.StatsFor, def.Id, levelOf, ToolConfig.CurrentYield())
	local s: { [string]: number } = if ok and type(st) == "table" then st else {}
	local cap: number? = s.Capacity
	if cap then
		-- (B, 2026-12-18, RackV2) what this player would carry: the held tool's is BagCapacity (the class and the talents on
		-- top); any other tool's is its own scaled by that same share (BagCapacity / ToolCapacity, 1 when unknown), rounded down
		local bagCap, toolCap = player:GetAttribute("BagCapacity"), player:GetAttribute("ToolCapacity")
		-- (B, 2026-12-18, RackV2, review) not with the tutorial's empty hands (BagId ""): BagCapacity is then the hands' 16
		-- (LoopState.capacityOf), no share of any tool's, so the other tools read their own capacity
		local ratio = if typeof(bagCap) == "number" and bagCap > 0 and typeof(toolCap) == "number" and toolCap > 0
			and player:GetAttribute("BagId") ~= "" then bagCap / toolCap else 1
		local held = player:GetAttribute("Tool") == def.Id and typeof(bagCap) == "number" and bagCap > 0
		cap = if held then bagCap :: number else math.floor(cap * ratio + 1e-6)
	end
	local per = 0
	if def.Mode == "Dice" then
		per = 3.5 * (s.Dice or 1) * (s.PerPip or 1) * (s.Multiplier or 1) * (s.Yield or 1) -- (B, 2026-12-18, RackV2) the crew's share, as a roll
	elseif def.Mode == "Chain" then
		per = (s.ChainItems or 0) * (s.Chips or 1)
	else
		per = s.Items or 0
	end
	local okL, lift = pcall(Economy.ToolLift, def.Id)
	local eco = (Economy.Tools :: any)[def.Id]
	return {
		Capacity = cap, PerGrab = round(per), Stream = def.Mode == "Stream",
		Reach = round((if def.Shape == "Around" then s.Radius else (s.Reach or s.Radius)) or 0),
		Lift = if okL and typeof(lift) == "number" then math.min(lift, topLift()) else 0,
		Cash = if eco and typeof(eco.Cash) == "number" then eco.Cash else 0,
	}
end
local function better(new: number, old: number): number
	return if new > old + 1e-6 then 1 elseif new < old - 1e-6 then -1 else 0
end
-- "old -> new" of one number (no old when there is nothing in hand to compare, or it is the same)
local function row(iconName: string, name: string, new: number, old: number?, write: (number) -> string, unit: string): Row
	local dir = if old then better(new, old) else 0
	return { Icon = icon(iconName), Label = name, Old = if old and dir ~= 0 then write(old) else "", New = write(new) .. unit, Dir = dir }
end
-- a tool's rows, compared with the tool in hand (hand: nil when this one is in hand)
local function toolRows(s: ToolStats, hand: ToolStats?): { Row }
	local rows: { Row } = {}
	if s.Capacity then
		table.insert(rows, row("backpack", "CAPACITY", s.Capacity, if hand then hand.Capacity else nil, Economy.Format, ""))
	end
	if s.Stream or (hand and hand.Stream) then
		-- a steady stream has no "per grab" to compare
		table.insert(rows, { Icon = icon("hand"), Label = "PER GRAB", Old = "", New = if s.Stream then "NONSTOP" else Economy.Format(s.PerGrab or 0), Dir = 0 })
	else
		table.insert(rows, row("hand", "PER GRAB", s.PerGrab or 0, if hand then hand.PerGrab else nil, Economy.Format, ""))
	end
	table.insert(rows, row("magnet", "REACH", s.Reach or 0, if hand then hand.Reach else nil, tostring, " STUDS"))
	if s.Lift > 0 then
		if hand and hand.Lift > 0 and hand.Lift ~= s.Lift then
			table.insert(rows, row("cash2", "PACKS OF", s.Lift, hand.Lift, tostring, ""))
		else
			table.insert(rows, { Icon = icon("cash2"), Label = "PICKS UP", Old = "", New = LIFT_TEXT[s.Lift] or ("PACKS OF " .. tostring(s.Lift)), Dir = 0 })
		end
	end
	return rows
end
local function rateOf(def: any): number
	return 1 / math.max(0.05, tonumber(if def.Kind == "Melee" then def.Cooldown else def.FireDelay) or 1)
end
local function oneDecimal(n: number): string
	return (string.gsub(string.format("%.1f", n), "%.0$", ""))
end
-- a weapon's rows, compared with the weapon the player has (hand: nil when it is this one, or none)
local function weaponRows(def: any, hand: any): { Row }
	local rows: { Row } = {
		row("skull", "DAMAGE", tonumber(def.Damage) or 0, if hand then tonumber(hand.Damage) or 0 else nil, tostring, ""),
		row("clock", if def.Kind == "Melee" then "SWINGS / S" else "SHOTS / S", rateOf(def), if hand then rateOf(hand) else nil, oneDecimal, ""),
		row("arrow", "RANGE", round(tonumber(def.Range) or 0), if hand then round(tonumber(hand.Range) or 0) else nil, tostring, " STUDS"),
	}
	if def.MagSize then
		table.insert(rows, row("ticket", "MAGAZINE", def.MagSize, if hand and hand.MagSize then hand.MagSize else nil, tostring, ""))
	end
	return rows
end
-- the weapon to compare with (nil: none yet, or this very one)
local function weaponInHand(def: any): any
	local id = player:GetAttribute("Weapon")
	if typeof(id) ~= "string" or id == def.Id or not listSet("WeaponsOwned")[id] then
		return nil
	end
	return WeaponConfig.ById[id]
end
-- the tool to compare with (nil: this very one is in hand)
local function toolInHand(def: any): ToolStats?
	local id = player:GetAttribute("Tool")
	if id == def.Id then
		return nil
	end
	local held = if typeof(id) == "string" then ToolConfig.ById[id] else nil
	return if held then toolStats(held, true) else handStats()
end

----------------------------------------------------------------------------------------------------
-- Robux INSTANT: the "MatchTool_<Id>" rows of Shared/RobuxShopConfig (Robux package); prices only as Roblox gives them
----------------------------------------------------------------------------------------------------

local robuxPrices: { [string]: number } = {}
local infoAsked: { [number]: boolean } = {}
local queueRefresh: () -> () = function() end
local shakeInstant: () -> () = function() end
local lastInstantAt = -math.huge
-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) a tool's or a weapon's row: "MatchTool_<Id>", Grant.MatchTool = that
-- id (ToolId or WeaponId; tool and weapon ids never collide)
local function instantOf(def: any): any
	local item = ShopConfig.ByKey[(ShopConfig.MatchToolPrefix or "MatchTool_") .. tostring(def.Id)]
	return if item and type(item.Grant) == "table" and item.Grant.MatchTool == def.Id then item else nil
end
-- the server's "Prices" message (RobuxShopService, as RobuxShopClient reads it), else Roblox's product info, once
local function robuxPrice(item: any): number?
	local p = robuxPrices[item.Key]
	if p then
		return p
	end
	local id = item.Id
	if typeof(id) == "number" and id > 0 and not infoAsked[id] then
		infoAsked[id] = true
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(id, Enum.InfoType.Product)
			end)
			if ok and type(info) == "table" and typeof((info :: any).PriceInRobux) == "number" then
				robuxPrices[item.Key] = (info :: any).PriceInRobux
				queueRefresh()
			end
		end)
	end
	return nil
end
local remotes: Instance? = nil
local robuxRemote: RemoteEvent? = nil
task.spawn(function()
	local r = ReplicatedStorage:WaitForChild("Remotes")
	remotes = r
	local rs = r:WaitForChild("RobuxShop", 60)
	if rs and rs:IsA("RemoteEvent") then
		robuxRemote = rs
		rs.OnClientEvent:Connect(function(kind: unknown, data: unknown)
			if kind == "Prices" and typeof(data) == "table" then
				for k, v in data :: { [any]: any } do
					if typeof(k) == "string" and typeof(v) == "number" then
						robuxPrices[k] = v
					end
				end
				queueRefresh()
			elseif kind == "Refused" and os.clock() - lastInstantAt < 4 then
				shakeInstant() -- RobuxShopClient says why at the centre of the screen
			end
		end)
	end
end)
local function rackRemote(): RemoteEvent?
	local r = remotes
	local e = if r then r:FindFirstChild("RackShop") else nil
	return if e and e:IsA("RemoteEvent") then e else nil
end

----------------------------------------------------------------------------------------------------
-- The screen (kit style: ReplicatedStorage/FolkStudUI)
----------------------------------------------------------------------------------------------------

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o: any = (Instance.new :: any)(class)
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0
	end
	for k, v in props do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function textWidth(str: string, size: number): number
	local ok, v = pcall(function()
		return TextService:GetTextSize(str, size, Enum.Font.FredokaOne, Vector2.new(4000, 400)).X
	end)
	return if ok then v else #str * size * 0.6
end
-- the kit's text: Fredoka One, a black outline, hugging its text; align "left" / "right" / centre
local function label(parent: Instance, name: string, str: string, x: number, y: number, size: number, z: number, col: Color3?, align: string?): any
	local a = if align == "left" then 0 elseif align == "right" then 1 else 0.5
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = str, TextSize = size, TextColor3 = col or WHITE,
		ZIndex = z, AnchorPoint = Vector2.new(a, 0.5), Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(0, size * 1.3),
		AutomaticSize = Enum.AutomaticSize.X,
	}, parent)
	new("UIStroke", { Thickness = if size >= 20 then 3.7 else 2.6, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	return l
end
-- a little give under the mouse (the kit's own runtime, FolkStudUI.live, is not wired to this screen)
local function pressable(b: any)
	local pop = b:FindFirstChild("Pop")
	if not pop then
		return
	end
	b.MouseEnter:Connect(function()
		pop.Scale = 1.04
	end)
	b.MouseLeave:Connect(function()
		pop.Scale = 1
	end)
	b.MouseButton1Down:Connect(function()
		pop.Scale = 0.96
	end)
	b.MouseButton1Up:Connect(function()
		pop.Scale = 1
	end)
end

local gui = new("ScreenGui", {
	Name = "WH_RackViewer", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 41,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false,
}, nil)
gui:SetAttribute("FolkStud", "upgrade") -- a window: the HUD hides around it, pop-ups wait (see the header)
local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, gui)
new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true, Selectable = false }, root)
local visuals = new("Frame", { Name = "Visuals", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, root)
gui.Parent = playerGui
Folk.coverWatch(gui)
local ui: any = {}
local P: any = nil -- the STATS panel's parts (buildPanel)
local press: (string?) -> () = function(_a: string?) end

local function group(name: string, anchor: Vector2, w: number, h: number): any
	local f = new("Frame", { Name = name, BackgroundTransparency = 1, AnchorPoint = anchor, Size = UDim2.fromOffset(w, h) }, visuals)
	new("UIScale", { Name = "Fit" }, f)
	return f
end
-- (B, 2026-12-19, phone icons) a clear button over a drawn one (b), so a phone's tap area is TAP_PX px or more on screen:
-- layout sizes and shows it (hidden elsewhere). It presses b's action (the same press() as b) and gives b's little press
local function tapArea(b: any, action: string): any
	local t = new("TextButton", { Name = "TapArea", BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Selectable = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), ZIndex = 20,
		Visible = false }, b)
	local pop = b:FindFirstChild("Pop")
	local function at(scale: number)
		if pop then
			pop.Scale = scale
		end
	end
	t.MouseButton1Down:Connect(function()
		at(0.96)
	end)
	t.MouseButton1Up:Connect(function()
		at(1)
	end)
	t.MouseLeave:Connect(function()
		at(1)
	end)
	t.Activated:Connect(function()
		press(action)
	end)
	return t
end

-- TOKENS, top left
ui.TopLeft = group("Tokens", Vector2.new(0, 0), 250, 60)
do
	local p = kit.rect(ui.TopLeft, "Plate", 0, 0, 240, 56, 28, 3, PLATE)
	kit.ink(p, 3)
	kit.sticker(p, "Icon", icon("token"), 30, 28, 44, 4)
	ui.TokensValue = label(p, "Value", "0", 60, 28, 28, 5, WHITE, "left")
end
-- the rack's name and the place in it, top middle
ui.TopMid = group("Title", Vector2.new(0.5, 0), 420, 60)
do
	local p = kit.rect(ui.TopMid, "Plate", 0, 0, 420, 56, 28, 3)
	kit.grad(p, HEAD_GOLD)
	kit.ink(p, 4)
	ui.Title = label(p, "Title", "EQUIPMENT", 26, 28, 28, 5, WHITE, "left")
	ui.Count = label(p, "Count", "1 / 1", 394, 28, 26, 5, WHITE, "right")
end
-- X, on the panel's corner (layout). The tutorial rings it: Root/Visuals/Close/Close keeps its name and place
ui.TopRight = group("Close", Vector2.new(0.5, 0.5), 70, 66)
ui.TopRight.ZIndex = 5
ui.Close = kit.button(ui.TopRight, "Close", 3, 0, 64, 60, 14, COLOR.btnRed, 6, { plain = true, action = "close", lip = 5 })
ui.Close.Selectable = false -- a gamepad closes with B
label(ui.Close, "X", "X", 32, 27, 34, 8, WHITE, nil)
pressable(ui.Close)
ui.Close.Activated:Connect(function()
	press("close")
end)
ui.CloseTap = tapArea(ui.Close, "close") -- (B, 2026-12-19, phone icons) a phone: TAP_PX px or more (layout)
-- BACK, bottom left (Agent A, 2026-12-24; user: the X was the only way out, hard to reach on a phone, under the player list
-- on a PC). Its size, text and key are set in layout
ui.Back = group("Back", Vector2.new(0, 1), 216, 88)
ui.BackBtn = kit.button(ui.Back, "Button", 0, 0, 216, 84, 18, COLOR.btnRed, 6, { plain = true, action = "close", lip = 6 })
ui.BackBtn.Selectable = false
pressable(ui.BackBtn)
ui.BackLabel = label(ui.BackBtn, "Label", "BACK", 108, 39, 36, 8, WHITE, nil)
ui.BackKey = kit.rect(ui.BackBtn, "Key", 16, 21, 40, 36, 10, 8, PLATE)
kit.ink(ui.BackKey, 2)
ui.BackKeyText = label(ui.BackKey, "Value", "Q", 20, 18, 20, 9, GOLD_TEXT, nil)
ui.BackBtn.Activated:Connect(function()
	press("close")
end)
-- the arrows, with their key underneath
local function arrow(name: string, glyph: string, action: string, anchor: Vector2): (any, any, any, any)
	local g = group(name, anchor, 100, 172)
	local b = kit.button(g, "Button", 4, 0, 92, 124, 18, COLOR.btnBlue, 6, { plain = true, action = action, lip = 6 })
	b.Selectable = false -- the gamepad's selection starts on BUY; LB / RB browse
	label(b, "Glyph", glyph, 46, 56, 64, 8, WHITE, nil)
	pressable(b)
	b.Activated:Connect(function()
		press(action)
	end)
	local chip = kit.rect(g, "Key", 20, 138, 60, 32, 10, 5, PLATE)
	kit.ink(chip, 2)
	local k = label(chip, "Value", "A", 30, 16, 18, 6, GOLD_TEXT, nil)
	return g, b, chip, k
end
ui.Prev, ui.PrevBtn, ui.PrevKey, ui.PrevKeyText = arrow("Prev", "<", "prev", Vector2.new(0, 0.5))
ui.Next, ui.NextBtn, ui.NextKey, ui.NextKeyText = arrow("Next", ">", "next", Vector2.new(1, 0.5))
-- the strip of tiles, bottom (buildStrip fills it for the rack that opens)
ui.Strip = group("Strip", Vector2.new(0.5, 1), 100, 108)

-- the STATS panel, right (a kit window: plum body, gold header with the item's name, rows, BUY, INSTANT)
ui.Panel = group("Panel", Vector2.new(1, 0), 470, 700)
local function buildPanel(compact: boolean)
	for _, c in ui.Panel:GetChildren() do
		if not c:IsA("UIScale") then
			c:Destroy()
		end
	end
	local L = if compact
		then { W = 420, Pad = 13, Head = 52, NameSize = 28, Desc = 50, DescSize = 19, HeroH = 72, HeroCap = 18, HeroSize = 33, RowH = 43, RowGap = 6, LabelSize = 20, ValueSize = 24, NoteH = 36, NoteSize = 20, MainH = 74, InstH = 68, MainText = 31, MainSub = 16, MainPrice = 29, Coin = 34, InstText = 25, InstSub = 17, InstPrice = 26, Robux = 28 }
		else { W = 470, Pad = 18, Head = 68, NameSize = 33, Desc = 58, DescSize = 20, HeroH = 94, HeroCap = 19, HeroSize = 40, RowH = 52, RowGap = 8, LabelSize = 20, ValueSize = 26, NoteH = 42, NoteSize = 21, MainH = 86, InstH = 76, MainText = 34, MainSub = 17, MainPrice = 32, Coin = 38, InstText = 28, InstSub = 17, InstPrice = 28, Robux = 32 }
	local W = L.W
	P = { L = L, Rows = {} }
	local stage = new("Frame", { Name = "Stage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, ui.Panel)
	P.Pop = new("UIScale", { Name = "Pop" }, stage)
	P.Shadow = kit.rect(stage, "WindowShadow", 0, 9, W, 600, 18, 1, WIN.lip)
	kit.ink(P.Shadow, 5)
	P.Window = kit.rect(stage, "Window", 0, 0, W, 600, 18, 1)
	kit.ink(P.Window, 5)
	kit.grad(P.Window, WIN.top, WIN.bottom)
	local head = kit.rect(stage, "Header", 0, 0, W, L.Head, 18, 2)
	kit.grad(head, HEAD_GOLD)
	local sq = kit.rect(head, "Square", 0, L.Head - 26, W, 26, nil, 2)
	kit.grad(sq, ColorSequence.new(hex("FFBF1F"), hex("FF9D12")))
	kit.rect(head, "Line", 0, L.Head - 5, W, 5, nil, 3, BLACK)
	local gloss = kit.rect(head, "Gloss", 14, 6, W - 120, 10, 5, 3, WHITE)
	gloss.BackgroundTransparency = 0.62
	P.Name = label(head, "Name", "", L.Pad + 2, (L.Head - 5) / 2, L.NameSize, 5, WHITE, "left")
	P.HeadLock = kit.art(head, "Lock", icon("lock"), 0, (L.Head - 5) / 2, L.Head - 22, 5)
	P.Desc = new("TextLabel", {
		Name = "Desc", BackgroundTransparency = 1, Position = UDim2.fromOffset(L.Pad + 2, L.Head + 8), Size = UDim2.fromOffset(W - 2 * L.Pad - 4, L.Desc - 6),
		FontFace = FONT, TextSize = L.DescSize, TextWrapped = true, TextColor3 = SOFT, TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 4, Text = "",
	}, stage)
	new("UIStroke", { Thickness = 2.4, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, P.Desc)
	-- "old -> new" with its little triangle: the money per second and every row
	local function pairOf(parent: any, size: number, cy: number): any
		return {
			Old = label(parent, "Old", "", 0, cy, size, 5, OLD_TEXT, "left"),
			Arrow = kit.art(parent, "Arrow", icon("arrow"), 0, cy, size * 0.95, 5),
			New = label(parent, "Value", "", 0, cy, size, 5, WHITE, "left"),
			Tri = label(parent, "Better", "", 0, cy, math.floor(size * 0.62), 5, UP_TEXT, "left"),
			Size = size,
		}
	end
	local hero = kit.rect(stage, "Money", L.Pad, 0, W - 2 * L.Pad, L.HeroH, 14, 3)
	kit.grad(hero, HERO_TOP, HERO_BOTTOM)
	kit.ink(hero, 3)
	P.Hero = hero
	P.HeroCap = label(hero, "Label", "MONEY PER SECOND", (W - 2 * L.Pad) / 2, L.HeroH * 0.25, L.HeroCap, 5, hex("D9FFC4"), nil)
	P.HeroPair = pairOf(hero, L.HeroSize, L.HeroH * 0.66)
	for i = 1, 4 do
		local plate = kit.rect(stage, "Row" .. i, L.Pad, 0, W - 2 * L.Pad, L.RowH, 12, 3)
		kit.grad(plate, WIN.row[1], WIN.row[2])
		kit.ink(plate, 2)
		P.Rows[i] = {
			Plate = plate, Icon = kit.art(plate, "Icon", "", 28, L.RowH / 2, L.RowH - 16, 4),
			Label = label(plate, "Label", "", 54, L.RowH / 2, L.LabelSize, 5, SOFT, "left"), Pair = pairOf(plate, L.ValueSize, L.RowH / 2),
		}
	end
	-- "BUY THE ... FIRST", over a locked item's button
	P.Note = label(stage, "Note", "", W / 2, 0, L.NoteSize, 5, NOTE_TEXT, nil)
	P.NoteIcon = kit.art(stage, "NoteLock", icon("lock"), 0, 0, L.NoteSize + 8, 5)
	local bw = W - 2 * L.Pad
	-- BUY / EQUIP (tokens)
	P.Main = kit.button(stage, "Main", L.Pad, 0, bw, L.MainH, 16, COLOR.btnLime, 6, { plain = true, action = "buy", lip = 6 })
	pressable(P.Main)
	local faceH = L.MainH - 6
	-- how much of the price the player has, behind the button's text
	P.Fill = kit.rect(P.Main, "Have", 0, 0, 10, faceH, 15, 7)
	kit.grad(P.Fill, hex("FFE56B"), hex("FFA51A"))
	P.MainLabel = label(P.Main, "Label", "BUY", bw / 2, faceH / 2, L.MainText, 8, WHITE, nil)
	P.MainSub = label(P.Main, "Sub", "", bw / 2, faceH * 0.74, L.MainSub, 8, WHITE, nil)
	P.MainIcon = kit.art(P.Main, "Coin", icon("token"), 0, faceH / 2, L.Coin, 8)
	P.MainPrice = label(P.Main, "Price", "", bw - 22, faceH / 2, L.MainPrice, 8, WHITE, "right")
	P.MainKey = kit.rect(P.Main, "Key", 12, faceH / 2 - 17, 34, 34, 9, 8, PLATE)
	kit.ink(P.MainKey, 2)
	P.MainKeyText = label(P.MainKey, "Value", "E", 17, 17, 20, 9, GOLD_TEXT, nil)
	P.Main.Activated:Connect(function()
		press("buy")
	end)
	P.MainTap = tapArea(P.Main, "buy") -- (B, 2026-12-19, phone icons) a phone: TAP_PX px tall or more (layout)
	-- INSTANT (Robux, this match only)
	P.Inst = kit.button(stage, "Instant", L.Pad, 0, bw, L.InstH, 14, COLOR.btnPurple, 6, { plain = true, action = "instant", lip = 5 })
	pressable(P.Inst)
	local ih = L.InstH - 5
	P.InstLabel = label(P.Inst, "Label", "INSTANT", 20, ih * 0.38, L.InstText, 8, WHITE, "left")
	P.InstSub = label(P.Inst, "Sub", "THIS MATCH ONLY", 20, ih * 0.76, L.InstSub, 8, GOLD_TEXT, "left")
	P.InstIcon = kit.art(P.Inst, "Robux", ROBUX_ICON, 0, ih / 2, L.Robux, 8)
	P.InstPrice = label(P.Inst, "Price", "", bw - 20, ih / 2, L.InstPrice, 8, WHITE, "right")
	P.Inst.Activated:Connect(function()
		press("instant")
	end)
	P.InstTap = tapArea(P.Inst, "instant") -- (B, 2026-12-19, phone icons) the same press("instant") as the button (layout)
	-- the most the panel takes (the money, 4 rows and INSTANT): its scale and its top stay the same from item to item
	P.MaxH = L.Head + 8 + L.Desc + L.HeroH + 10 + 4 * (L.RowH + L.RowGap) + 4 + L.MainH + 12 + L.InstH + L.Pad + 9
end

local layoutCompact: boolean? = nil
local panelLeft = 0 -- screen px: the free part of the screen is left of this
local function layout()
	local vp = Device.viewport()
	local s = Device.hudScale()
	local compact = Device.compact() == true
	if compact ~= layoutCompact then
		layoutCompact = compact
		buildPanel(compact)
	end
	local L = P.L
	local okT, tbRect = pcall(Device.topbar)
	local tb = if okT and typeof(tbRect) == "Rect" then tbRect.Max.Y else 58
	local top = tb + 8
	for _, g in { ui.TopLeft, ui.TopMid, ui.Prev, ui.Next, ui.Back } do
		g.Fit.Scale = s
	end
	local input = Device.input()
	local phone = compact and input == "touch"
	ui.TopLeft.Position = UDim2.fromOffset(16, top)
	-- the panel: on the right, in the room under the top row (a phone: from the top, narrower; Roblox's buttons are on the left)
	local roomTop = if compact then 14 else top + 40 * s
	local roomBottom = vp.Y - (if compact then 8 else 24 * s)
	local margin = if compact then 20 else 30
	local scale = math.max(0.3, math.min(s, (roomBottom - roomTop) / P.MaxH, vp.X * 0.45 / L.W))
	ui.Panel.Fit.Scale = scale
	local panelTop = roomTop + math.max(0, (roomBottom - roomTop - P.MaxH * scale) / 2)
	ui.Panel.Position = UDim2.new(1, -margin, 0, panelTop)
	panelLeft = vp.X - margin - L.W * scale
	-- X, on the panel's corner
	local xs = math.max(s * 1.15, 44 / 64)
	ui.TopRight.Fit.Scale = xs
	ui.TopRight.Position = UDim2.new(1, -margin - 12, 0, panelTop + 12)
	local mid = panelLeft / 2
	ui.TopMid.Position = UDim2.new(0, mid, 0, top)
	ui.TopMid.Visible = not compact
	ui.Prev.Position = UDim2.new(0, 12, 0.5, 0)
	ui.Next.Position = UDim2.new(0, panelLeft - 12, 0.5, 0)
	local keys = input ~= "touch"
	ui.PrevKey.Visible = keys
	ui.NextKey.Visible = keys
	ui.BackKey.Visible = keys
	P.Keys = keys
	if input == "gamepad" then
		ui.PrevKeyText.Text, ui.NextKeyText.Text, P.MainKeyText.Text, ui.BackKeyText.Text = "LB", "RB", "A", "B"
	else
		ui.PrevKeyText.Text, ui.NextKeyText.Text, P.MainKeyText.Text, ui.BackKeyText.Text = "A", "D", "E", "Q"
	end
	-- BACK: with its key, or (touch) its word alone, 46 px tall or more
	local backW, backH = if keys then 216 else 146, 84
	if not keys then
		backH = math.max(76, math.ceil(46 / math.max(s, 0.05)))
	end
	ui.Back.Size = UDim2.fromOffset(backW, backH)
	ui.BackBtn.Size = UDim2.fromOffset(backW, backH)
	ui.BackBtn.Position = UDim2.fromOffset(backW / 2, backH / 2)
	ui.BackLabel.Position = UDim2.fromOffset(if keys then 134 else backW / 2, (backH - 6) / 2)
	ui.Back.Position = UDim2.new(0, 14, 1, if compact then -10 else -16)
	-- the strip: between BACK and the panel, in the middle of the free screen when there is room; smaller tiles if not
	local backRight = 14 + backW * s + 14
	local n = math.max(1, ui.TileCount or 1)
	local stripW = n * TILE + (n - 1) * TILE_GAP
	local stripScale = math.min(s, (panelLeft - 8 - backRight) / stripW)
	ui.Strip.Size = UDim2.fromOffset(stripW, 108)
	ui.Strip.Fit.Scale = stripScale
	ui.Strip.Position = UDim2.new(0, math.max(mid, backRight + stripW * stripScale / 2), 1, if compact then -8 else -14)
	-- (B, 2026-12-19, phone icons) a phone: see the header. Elsewhere every size as built (the arrows at s, as above)
	local arrowScale = if phone then math.max(s * 0.82, 44.5 / 92) else s
	ui.Prev.Fit.Scale = arrowScale
	ui.Next.Fit.Scale = arrowScale
	local closeTap = math.ceil(TAP_PX / math.max(xs, 0.05))
	ui.CloseTap.Visible = phone
	ui.CloseTap.Size = if phone then UDim2.fromOffset(math.max(64, closeTap), math.max(60, closeTap)) else UDim2.fromScale(1, 1)
	-- BUY's area ends 6 design px under it and INSTANT's starts there (half the 12-px gap): they never overlap
	local tapH = math.ceil(TAP_PX / math.max(scale, 0.05))
	P.MainTap.Visible = phone
	P.MainTap.AnchorPoint = Vector2.new(0.5, 1)
	P.MainTap.Position = if phone then UDim2.new(0.5, 0, 1, 6) else UDim2.fromScale(0.5, 1)
	P.MainTap.Size = if phone then UDim2.new(1, 0, 0, math.max(L.MainH + 6, tapH)) else UDim2.fromScale(1, 1)
	P.InstTap.Visible = phone
	P.InstTap.AnchorPoint = Vector2.new(0.5, 0)
	P.InstTap.Position = if phone then UDim2.new(0.5, 0, 0, -6) else UDim2.fromScale(0.5, 0)
	P.InstTap.Size = if phone then UDim2.new(1, 0, 0, math.max(L.InstH + 6, tapH)) else UDim2.fromScale(1, 1)
	P.MinText = if phone then math.ceil(11 / math.max(scale, 0.05)) else 0
	local function textAt(l: any, size: number)
		if l then
			l.TextSize = math.max(size, P.MinText)
			l.Size = UDim2.fromOffset(0, l.TextSize * 1.3)
		end
	end
	for _, r in P.Rows do
		textAt(r.Label, L.LabelSize)
	end
	textAt(P.HeroCap, L.HeroCap)
	textAt(P.Note, L.NoteSize)
	textAt(P.MainSub, L.MainSub)
	textAt(P.InstSub, L.InstSub)
end

----------------------------------------------------------------------------------------------------
-- The strip: a tile for every item of the rack. Tap one to see it. Lime = in hand, gold = the next one to buy, a padlock =
-- locked (a black silhouette, but in its colours while it is the one in view)
----------------------------------------------------------------------------------------------------

type Tile = { Button: any, Art: any, Ring: any, Check: any, Lock: any, Hand: any }
local tiles: { Tile } = {}

-- a weapon has no picture: its own model in a still ViewportFrame
local function weaponView(parent: any, id: string): any
	local vf = new("ViewportFrame", {
		Name = "Icon", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(TILE / 2, TILE / 2 - 2),
		Size = UDim2.fromOffset(TILE - 10, TILE - 10), ZIndex = 8, Ambient = hex("D8D8D8"), LightColor = WHITE, LightDirection = Vector3.new(-1, -2, -1),
	}, parent)
	local ok, model = pcall(WeaponModels.Build, id)
	if not ok or typeof(model) ~= "Instance" or not model:IsA("Model") then
		return vf
	end
	local cf, size = model:GetBoundingBox()
	-- seen from the side the item is longest on, tipped up a little
	local wide = size.Z >= size.X
	local dir = if wide then Vector3.new(1, 0.25, 0.25) else Vector3.new(0.25, 0.25, 1)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.CFrame = CFrame.lookAt(cf.Position + cf:VectorToWorldSpace(dir.Unit) * (math.max(size.X, size.Y, size.Z) * 0.56 / math.tan(math.rad(15)) + 0.4), cf.Position)
	cam.Parent = vf
	vf.CurrentCamera = cam
	model.Parent = vf
	return vf
end
local function buildStrip(info: RackInfo, items: { Item })
	for _, c in ui.Strip:GetChildren() do
		if not c:IsA("UIScale") then
			c:Destroy()
		end
	end
	table.clear(tiles)
	ui.TileCount = #items
	for i, it in items do
		local action = "go" .. tostring(i)
		local b = kit.button(ui.Strip, "Tile" .. i, (i - 1) * (TILE + TILE_GAP), 12, TILE, TILE, 16, COLOR.plum, 6, { plain = true, action = action, lip = 5 })
		b.Selectable = false -- a gamepad browses with LB / RB
		pressable(b)
		b.Activated:Connect(function()
			press(action)
		end)
		local art: any = if info.Kind == "Tool"
			then kit.art(b, "Icon", TOOL_ART[it.Def.Id] or icon("handTool"), TILE / 2, TILE / 2 - 2, TILE - 16, 8)
			else weaponView(b, it.Def.Id)
		local ring = kit.rect(b, "Ring", -4, -4, TILE + 8, TILE + 8, 20, 7)
		ring.BackgroundTransparency = 1
		kit.ink(ring, 5, WHITE)
		local check = kit.art(b, "Check", icon("check"), TILE - 8, 6, 36, 10)
		local lock = kit.art(b, "Lock", icon("lock"), TILE - 8, 6, 34, 10)
		local hand = label(b, "Hand", "IN HAND", TILE / 2, TILE - 6, 17, 10, WHITE, nil)
		tiles[i] = { Button = b, Art = art, Ring = ring, Check = check, Lock = lock, Hand = hand }
	end
end
local function paintTile(info: RackInfo, it: Item, t: Tile, focused: boolean)
	local state = stateOf(info, it.Def)
	local mine = state == "equipped"
	local locked = state == "locked" or state == "market"
	Folk.paintButton(t.Button, if mine then COLOR.btnLime elseif state == "next" then COLOR.btnGold elseif locked then TILE_LOCKED else COLOR.plum)
	t.Ring.Visible = focused
	t.Check.Visible = state == "equipped" or state == "owned"
	t.Lock.Visible = locked
	t.Hand.Visible = mine
	t.Button.Position = UDim2.fromOffset(t.Button.Position.X.Offset, 12 + TILE / 2 - (if focused then 7 else 0))
	-- the silhouette: black while locked, unless it is the one in view
	local dark = locked and not focused
	t.Art.ImageColor3 = if dark then BLACK else WHITE
end

----------------------------------------------------------------------------------------------------
-- The viewer
----------------------------------------------------------------------------------------------------

local view: View? = nil
local closing = false
local reopenAt = 0
local instantReady = false
type Saved = { Type: Enum.CameraType, CFrame: CFrame, Fov: number, Subject: Instance? }
local saved: Saved? = nil
-- the camera as this viewer let go of it when a cutscene took over (healCamera)
local leftover: { CF: CFrame, Fov: number, Type: Enum.CameraType }? = nil
local savedPrompts = true
local savedTouch: boolean? = nil
local camTween: Tween? = nil
local conns: { RBXScriptConnection } = {}
local ownParts: { [BasePart]: number } = {} -- this player's parts, hidden, with what they had
local crowd: { [BasePart]: number } = {} -- other players' parts faded
local blockers: { [BasePart]: number } = {} -- map parts in the way, faded
local nextCrowdAt = 0

-- ReplicatedStorage/FolkStudUI's holdView (a local function there): the view is held where it was for a few frames after
-- the Modal button goes, after the camera scripts, while the normal camera is in use, so the mouse lock does not jump it
local function holdView(rot: CFrame)
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Custom then
		return
	end
	local stop = os.clock() + HOLD_SECS
	RunService:UnbindFromRenderStep(HOLD_STEP)
	RunService:BindToRenderStep(HOLD_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		local c = workspace.CurrentCamera
		if os.clock() > stop or not c or c.CameraType ~= Enum.CameraType.Custom then
			RunService:UnbindFromRenderStep(HOLD_STEP)
			return
		end
		local focus = c.Focus.Position
		c.CFrame = CFrame.new(focus) * rot * CFrame.new(0, 0, (c.CFrame.Position - focus).Magnitude)
	end)
end

-- the pads of a rack, in RackNumber order (a pad whose display point has not streamed in yet is left out)
local function collect(rack: Instance, info: RackInfo): { Item }
	local list: { Item } = {}
	for _, pad in rack:GetChildren() do
		if pad:IsA("Model") then
			local id = pad:GetAttribute(info.Attr)
			local plate = pad:FindFirstChild("Plate")
			local disp = if plate then plate:FindFirstChild("Display") else nil
			local def = if typeof(id) == "string" then defFor(info, id) else nil
			if def and disp and disp:IsA("Attachment") then
				table.insert(list, {
					Pad = pad :: Model, Display = disp :: Attachment, Def = def,
					Number = tonumber(pad:GetAttribute("RackNumber")) or def.Number, Label = nil,
				})
			end
		end
	end
	table.sort(list, function(a: Item, b: Item): boolean
		if a.Number ~= b.Number then
			return a.Number < b.Number
		end
		return a.Pad.Name < b.Pad.Name
	end)
	return list
end

local CAM_CLEAR = 1.6 -- studs of room the camera wants around it
-- nothing solid within CAM_CLEAR studs of pos (the rack, characters and see-through parts do not count)
local function clearAt(pos: Vector3, v: View): boolean
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { v.Rack }
	for _, pl in Players:GetPlayers() do
		if pl.Character then
			table.insert(exclude, pl.Character)
		end
	end
	op.FilterDescendantsInstances = exclude
	for _, part in workspace:GetPartBoundsInRadius(pos, CAM_CLEAR, op) do
		if part.Transparency < 0.95 and not part:IsA("Terrain") then
			return false
		end
	end
	return true
end

-- where the camera stands for this item (see the header)
local function framing(v: View, it: Item): CFrame
	local p = it.Display.WorldPosition
	local d = if v.Info.Kind == "Weapon" then CAM_DIST_WEAPON else CAM_DIST -- the weapons are smaller
	local cam = workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1920, 1080)
	local visibleW = 2 * d * math.tan(math.rad(FOV / 2)) * (vp.X / math.max(1, vp.Y))
	local shiftPx = vp.X / 2 - panelLeft / 2
	local shift = math.clamp(shiftPx * visibleW / math.max(1, vp.X), 0, 0.22 * visibleW)
	-- room for the camera (playtest 2026-12-18: the last tool pad stands by the vault wall and a pillar, and the camera
	-- ended up inside them): first less of the move along R, then a camera nearer the item; if nothing is clear, as planned
	local function spot(dd: number, sh: number): Vector3
		return p + v.Front * dd + Vector3.new(0, CAM_UP, 0) + v.Right * sh
	end
	local chosenD, chosenS = d, shift
	if not clearAt(spot(d, shift), v) then
		local found = false
		for _, k in { 0.66, 0.33, 0 } do
			if clearAt(spot(d, shift * k), v) then
				chosenS, found = shift * k, true
				break
			end
		end
		if not found then
			for dd = d - 0.5, 6, -0.5 do
				if clearAt(spot(dd, shift), v) then
					chosenD, found = dd, true
					break
				elseif clearAt(spot(dd, 0), v) then
					chosenD, chosenS, found = dd, 0, true
					break
				end
			end
		end
	end
	return CFrame.lookAt(spot(chosenD, chosenS), p + Vector3.new(0, CAM_AIM, 0) + v.Right * chosenS)
end

-- map parts between the camera and the item fade (put back when the view moves on or closes); the rack and characters never
local function updateBlockers(from: Vector3, to: Vector3)
	local v = view
	if not v then
		return
	end
	local keep: { [BasePart]: boolean } = {}
	local exclude: { Instance } = { v.Rack }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	for _, target in { to, to + Vector3.new(0, 1.2, 0), to - Vector3.new(0, 0.8, 0) } do
		local list = table.clone(exclude)
		for _ = 1, 6 do
			params.FilterDescendantsInstances = list
			local hit = workspace:Raycast(from, target - from, params)
			if not hit then
				break
			end
			local part = hit.Instance
			if part:IsA("BasePart") and part.Transparency < 0.95 and (hit.Position - to).Magnitude > 3 then
				keep[part] = true
			end
			table.insert(list, part)
		end
	end
	for part, old in blockers do
		if not keep[part] then
			part.LocalTransparencyModifier = old
			blockers[part] = nil
		end
	end
	for part in keep do
		if blockers[part] == nil then
			blockers[part] = part.LocalTransparencyModifier
			part.LocalTransparencyModifier = 0.8
		end
	end
end

-- other players between the camera and the rack fade
local function updateCrowd()
	local cam = workspace.CurrentCamera
	local v = view
	if not cam or not v then
		return
	end
	local from = cam.CFrame.Position
	local it = v.Items[v.Index]
	local to = if it then it.Display.WorldPosition else from + cam.CFrame.LookVector * 15
	local dist = (to - from).Magnitude
	local dir = (to - from).Unit
	local want: { [BasePart]: boolean } = {}
	for _, p in Players:GetPlayers() do
		local ch = p.Character
		local r = if p ~= player and ch then ch:FindFirstChild("HumanoidRootPart") else nil
		if ch and r and r:IsA("BasePart") then
			local rel = r.Position - from
			local along = rel:Dot(dir)
			if along > 0 and along < dist - 1 and (rel - dir * along).Magnitude < 4.5 then
				for _, d in ch:GetDescendants() do
					if d:IsA("BasePart") then
						want[d] = true
					end
				end
			end
		end
	end
	for part, old in crowd do
		if not want[part] then
			if part.Parent then
				part.LocalTransparencyModifier = old
			end
			crowd[part] = nil
		end
	end
	for part in want do
		if crowd[part] == nil then
			crowd[part] = part.LocalTransparencyModifier
		end
		part.LocalTransparencyModifier = 0.75
	end
end

-- every frame, after the camera scripts (their transparency controller shows the character at this distance)
local function hideStep()
	for part in ownParts do
		part.LocalTransparencyModifier = 1
	end
	local now = os.clock()
	if now >= nextCrowdAt then
		nextCrowdAt = now + 0.2
		updateCrowd()
	end
end

-- the item in view: its pad's RackFocus (this client only; RackDisplay and RackShop read it, see the header)
local focusedPad: Model? = nil
local function focusPad(it: Item?)
	local pad = if it then it.Pad else nil
	if focusedPad and focusedPad ~= pad then
		focusedPad:SetAttribute("RackFocus", nil)
	end
	focusedPad = pad
	if it and pad then
		pad:SetAttribute("RackFocus", BEST_YAW[it.Def.Id] or 0)
	end
end

local function frameItem(time: number)
	local v = view
	if not v then
		return
	end
	local it = v.Items[v.Index]
	local cam = workspace.CurrentCamera
	if not it or not cam then
		return
	end
	focusPad(it)
	local cf = framing(v, it)
	if camTween then
		camTween:Cancel()
		camTween = nil
	end
	if Feedback.reduced() then
		time = math.min(time, 0.12)
	end
	if time <= 0 then
		cam.CFrame = cf
		cam.FieldOfView = FOV
	else
		local tw = TweenService:Create(cam, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = cf, FieldOfView = FOV })
		camTween = tw
		tw:Play()
	end
	updateBlockers(cf.Position, it.Display.WorldPosition)
end

-- the size that fits str in room px (never under least)
local function fit(str: string, size: number, room: number, least: number): number
	local w = textWidth(str, size)
	return if w > room then math.max(least, math.floor(size * room / w)) else size
end
local function sized(l: any, str: string, size: number)
	l.TextSize = size
	l.Size = UDim2.fromOffset(0, size * 1.3)
	l.Text = str
end
-- BUY's face. live: the key is worth pressing (its chip shows). have: 0-1, how much of the price the player has
local function setMain(pal: any, text: string, sub: string, price: number?, live: boolean, have: number?)
	local b = P.Main
	local L = P.L
	Folk.paintButton(b, pal)
	local bw = b.Size.X.Offset
	local faceH = b.Size.Y.Offset - 6
	local chip = live and P.Keys == true
	P.MainKey.Visible = chip
	local left = if chip then 60 else 20
	P.MainSub.Text = sub
	P.MainSub.Visible = sub ~= ""
	P.Fill.Visible = have ~= nil and have * bw >= 30
	if have then
		P.Fill.Size = UDim2.fromOffset(math.clamp(have, 0, 1) * bw, faceH)
	end
	P.MainPrice.Visible = price ~= nil
	P.MainIcon.Visible = price ~= nil
	if price then
		local ptxt = Economy.Format(price)
		P.MainPrice.Text = ptxt
		local pw = textWidth(ptxt, P.MainPrice.TextSize)
		local coinAt = bw - 20 - pw - P.MainIcon.Size.X.Offset / 2 - 8
		P.MainIcon.Position = UDim2.fromOffset(coinAt, faceH / 2)
		sized(P.MainLabel, text, fit(text, L.MainText, coinAt - P.MainIcon.Size.X.Offset / 2 - 10 - left, 14))
		P.MainLabel.AnchorPoint = Vector2.new(0, 0.5)
		P.MainLabel.Position = UDim2.fromOffset(left, faceH / 2)
	else
		sized(P.MainLabel, text, fit(text, L.MainText, bw - left - 20, 14))
		P.MainLabel.AnchorPoint = Vector2.new(0.5, 0.5)
		P.MainLabel.Position = UDim2.fromOffset(if chip then left + (bw - left - 16) / 2 else bw / 2, if sub ~= "" then faceH * 0.36 else faceH / 2)
	end
end
-- "old -> new" and its triangle. at: the right edge (align "right") or the middle (centre) of it; room: the most it takes
local function setPair(p: any, old: string, new: string, dir: number, at: number, align: string, room: number)
	local cy = p.New.Position.Y.Offset
	local size = p.Size
	local function widths(s: number): (number, number, number, number)
		local a = if old ~= "" then s * 0.95 + 14 else 0
		return (if old ~= "" then textWidth(old, s) else 0), a, textWidth(new, s), (if dir ~= 0 then s * 0.6 + 8 else 0)
	end
	local o, a, w, t = widths(size)
	if o + a + w + t > room then
		size = math.max(12, math.floor(size * room / (o + a + w + t)))
		o, a, w, t = widths(size)
	end
	local x = if align == "right" then at - (o + a + w + t) else at - (o + a + w + t) / 2
	p.Old.Visible = old ~= ""
	p.Arrow.Visible = old ~= ""
	if old ~= "" then
		sized(p.Old, old, size)
		p.Old.Position = UDim2.fromOffset(x, cy)
		p.Arrow.Size = UDim2.fromOffset(size * 0.95, size * 0.95)
		p.Arrow.Position = UDim2.fromOffset(x + o + a / 2, cy)
	end
	sized(p.New, new, size)
	p.New.Position = UDim2.fromOffset(x + o + a, cy)
	p.New.TextColor3 = if dir > 0 then UP_TEXT elseif dir < 0 then DOWN_TEXT else WHITE
	p.Tri.Visible = dir ~= 0
	if dir ~= 0 then
		sized(p.Tri, if dir > 0 then "▲" else "▼", math.floor(size * 0.6))
		p.Tri.TextColor3 = p.New.TextColor3
		p.Tri.Position = UDim2.fromOffset(x + o + a + w + 7, cy)
	end
end
-- the item to buy first in this rack: the next one in order; else (a Black Market one stands there) the one before def
local function firstToBuy(v: View, def: any): number?
	for i, it in v.Items do
		if stateOf(v.Info, it.Def) == "next" then
			return i
		end
	end
	local before = beforeOf(v.Info, def)
	for i, it in v.Items do
		if before and it.Def.Id == before.Id then
			return i
		end
	end
	return nil
end

local function refresh()
	local v = view
	if not v or not P then
		return
	end
	local it = v.Items[v.Index]
	if not it then
		return
	end
	local info, def = v.Info, it.Def
	local L = P.L
	local W = L.W
	local state, note = stateOf(info, def)
	local price = priceOf(def)
	local have = tokens()
	local paying = player:GetAttribute("MatchToolPaying") == def.Id
	ui.TokensValue.Text = Economy.Format(have)
	ui.Title.Text = info.Title
	ui.Count.Text = string.format("%d / %d", v.Index, #v.Items)
	-- the header: the item's name, shrunk to fit beside the X (and a locked one's padlock)
	local name = tostring(def.Name)
	local locked = state == "locked" or state == "market"
	local lockW = if locked then L.Head - 22 + 10 else 0
	local size = fit(name, L.NameSize, W - 2 * L.Pad - 62 - lockW, math.max(16, P.MinText or 0)) -- (B, 2026-12-19, phone icons) a phone: 11 px or more
	sized(P.Name, name, size)
	P.HeadLock.Visible = locked
	P.HeadLock.Position = UDim2.fromOffset(L.Pad + 2 + textWidth(name, size) + 10 + (L.Head - 22) / 2, (L.Head - 5) / 2)
	P.Desc.Text = string.upper(tostring(def.Desc or ""))
	local y = L.Head + 8 + L.Desc
	local bw = W - 2 * L.Pad
	-- a tool's money per second, against the one in hand (the same numbers as the pad's card)
	local rows: { Row }
	P.Hero.Visible = info.Kind == "Tool"
	if info.Kind == "Tool" then
		local st = toolStats(def, state == "owned" or state == "equipped")
		local hand = toolInHand(def)
		local dir = if hand then better(st.Cash, hand.Cash) else 0
		P.Hero.Position = UDim2.fromOffset(L.Pad, y)
		setPair(P.HeroPair, if hand and dir ~= 0 then "$" .. Economy.Format(hand.Cash) else "", "$" .. Economy.Format(st.Cash), dir, bw / 2, "centre", bw - 24)
		y += L.HeroH + 10
		rows = toolRows(st, hand)
	else
		rows = weaponRows(def, weaponInHand(def))
	end
	for i, slot in P.Rows do
		local r = rows[i]
		slot.Plate.Visible = r ~= nil
		if r then
			slot.Plate.Position = UDim2.fromOffset(L.Pad, y)
			slot.Icon.Image = r.Icon
			slot.Label.Text = r.Label
			setPair(slot.Pair, r.Old, r.New, r.Dir, bw - 14, "right", bw - 54 - textWidth(r.Label, slot.Label.TextSize) - 14 - 12)
			y += L.RowH + L.RowGap
		end
	end
	-- a locked one: what to buy first, over the button that goes there
	local goal = if state == "locked" then firstToBuy(v, def) else nil
	local goalName = if goal then string.upper(tostring(v.Items[goal].Def.Name)) else ""
	local noteText = if state == "locked" and goal then "BUY THE " .. goalName .. " FIRST" elseif locked then note else ""
	P.Note.Visible = noteText ~= ""
	P.NoteIcon.Visible = noteText ~= ""
	if noteText ~= "" then
		local ns = fit(noteText, math.max(L.NoteSize, P.MinText or 0), bw - 44, 12)
		sized(P.Note, noteText, ns)
		local nw = textWidth(noteText, ns)
		P.Note.Position = UDim2.fromOffset(W / 2 + 16, y + L.NoteH / 2)
		P.NoteIcon.Position = UDim2.fromOffset(W / 2 + 16 - nw / 2 - 20, y + L.NoteH / 2)
		y += L.NoteH
	else
		y += 4
	end
	-- BUY / EQUIP / GO TO
	P.Main.Position = UDim2.fromOffset(W / 2, y + L.MainH / 2)
	if state == "equipped" then
		setMain(COLOR.btnGrey, "EQUIPPED", "", nil, false)
	elseif state == "owned" then
		setMain(COLOR.btnBlue, "EQUIP", "", nil, true)
	elseif state == "locked" then
		setMain(COLOR.btnBlue, if goal then "GO TO " .. goalName else "LOCKED", "", nil, true)
	elseif state == "market" then
		setMain(COLOR.btnOrange, "BLACK MARKET", "", nil, false)
	elseif paying then
		setMain(COLOR.btnGrey, "PAYING...", "", nil, false)
	elseif have >= price then
		setMain(COLOR.btnLime, "BUY", "", price, true)
	else
		setMain(COLOR.btnGrey, Economy.Format(math.ceil(price - have)) .. " MORE", "", price, false, have / math.max(1, price))
	end
	y += L.MainH
	-- INSTANT: only when it can be bought (MatchToolShop decides again): the next one in order, on sale, after the tutorial
	-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) a weapon too
	local inst = instantOf(def)
	local showInst = inst ~= nil and state == "next" and not paying and ShopConfig.OnSale(inst) == true
		and (tonumber(player:GetAttribute("TutStep")) or 0) <= 0
	P.Inst.Visible = showInst
	instantReady = showInst
	if showInst then
		y += 12
		P.Inst.Position = UDim2.fromOffset(W / 2, y + L.InstH / 2)
		y += L.InstH
		local rp = robuxPrice(inst)
		local ptxt = if rp then Economy.Format(rp) else "..."
		P.InstPrice.Text = ptxt
		P.InstIcon.Position = UDim2.fromOffset(bw - 20 - textWidth(ptxt, P.InstPrice.TextSize) - P.InstIcon.Size.X.Offset / 2 - 6, (L.InstH - 5) / 2)
	end
	y += L.Pad
	P.Window.Size = UDim2.fromOffset(W, y)
	P.Shadow.Size = UDim2.fromOffset(W, y)
	ui.Panel.Size = UDim2.fromOffset(W, y + 9)
	ui.Prev.Visible = v.Index > 1
	ui.Next.Visible = v.Index < #v.Items
	for i, other in v.Items do
		local t = tiles[i]
		if t then
			paintTile(info, other, t, i == v.Index)
		end
	end
end
local refreshQueued = false
queueRefresh = function()
	if refreshQueued or not view then
		return
	end
	refreshQueued = true
	task.defer(function()
		refreshQueued = false
		if view and not closing then
			refresh()
		end
	end)
end
shakeInstant = function()
	if view and P and P.Inst.Visible then
		Feedback.shake(P.Inst, 10)
	end
end

----------------------------------------------------------------------------------------------------
-- Opening and closing
----------------------------------------------------------------------------------------------------

local OTHER_WINDOWS = { WH_Revive = true, WH_Wheel = true, WH_GameSettings = true }
-- another window is up (Shared/PromptGate's rule: a FolkStud "lobby" / "upgrade" screen whose Root shows, and a few named ones)
local function otherWindowOpen(): boolean
	for _, g in playerGui:GetChildren() do
		if g ~= gui and g:IsA("ScreenGui") and g.Enabled then
			local kind = g:GetAttribute("FolkStud")
			if kind == "lobby" or kind == "upgrade" or OTHER_WINDOWS[g.Name] then
				local r = g:FindFirstChild("Root")
				if not (r and r:IsA("GuiObject") and not r.Visible) then
					return true
				end
			end
		end
	end
	return false
end
local function heistOver(): boolean
	local ls = ReplicatedStorage:FindFirstChild("LoopState")
	return ls ~= nil and ls:GetAttribute("Completed") == true
end
-- why the viewer may not be open now (nil: it may)
local function closeReason(): string?
	if flag("InCutscene") then
		return "cutscene"
	elseif flag("InMenu") then
		return "menu"
	elseif flag("Downed") or flag("Eliminated") or flag("ResultsOpen") or flag("ReviveCard") then
		return "out"
	elseif heistOver() then
		return "over"
	end
	return nil
end

-- a camera a cutscene (or the menu) gave back as this viewer left it goes back to normal, once nothing else holds it
local function healCamera()
	local l = leftover
	local cam = workspace.CurrentCamera
	if not l or view or not cam or flag("InCutscene") or flag("InMenu") then
		return
	end
	leftover = nil
	if cam.CameraType == Enum.CameraType.Scriptable and (cam.CFrame.Position - l.CF.Position).Magnitude < 1 then
		cam.CameraType = l.Type
		local ch = player.Character
		local hum = if ch then ch:FindFirstChildOfClass("Humanoid") else nil
		if hum then
			cam.CameraSubject = hum
		end
	end
	if math.abs(cam.FieldOfView - FOV) < 0.01 and math.abs(l.Fov - FOV) > 0.01 then
		cam.FieldOfView = l.Fov
	end
end

-- (B, 2026-12-18, RackV2; playtest: they stayed on under the viewer) FolkStudUI's cover leaves the class badge (BAGMAN ...)
-- and the final talent's badge (GOLD RUSH ...), screens of no FolkStud kind: their Root hides while the viewer is open and
-- only what this hid comes back. The PIGGY POP and MAX TOOL slots hide by themselves (their clients read InRackView as a menu).
local BADGES = { "WH_ClassBadge", "WH_TalentBadge" }
local badgesHidden: { [GuiObject]: boolean } = {}
local function coverBadges(on: boolean)
	if not on then
		for r in badgesHidden do
			if r.Parent then
				r.Visible = true
			end
		end
		table.clear(badgesHidden)
		return
	end
	for _, name in BADGES do
		local g = playerGui:FindFirstChild(name)
		local r = if g then g:FindFirstChild("Root") else nil
		if r and r:IsA("GuiObject") and r.Visible and not badgesHidden[r] then
			badgesHidden[r] = true
			r.Visible = false
		end
	end
end

-- Roblox's player list is drawn over every screen of the game, top right: off while the viewer is open (user 2026-12-24)
local listHidden = false
local function coverPlayerList(on: boolean)
	pcall(function()
		if on and not listHidden and StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList) then
			listHidden = true
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		elseif not on and listHidden then
			listHidden = false
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, true)
		end
	end)
end

-- handsOff: something else (a cutscene, the menu) has the camera now; it is left as it is
local function finish(handsOff: boolean)
	if not view then
		return
	end
	local s = saved
	RunService:UnbindFromRenderStep(HIDE_STEP)
	ContextActionService:UnbindAction(ACTION)
	local ctx: any = script:FindFirstChild("RackViewerSink")
	if ctx then
		pcall(function()
			ctx.Enabled = false
		end)
	end
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	for part, old in ownParts do
		if part.Parent then
			part.LocalTransparencyModifier = old
		end
	end
	table.clear(ownParts)
	for part, old in crowd do
		if part.Parent then
			part.LocalTransparencyModifier = old
		end
	end
	table.clear(crowd)
	for part, old in blockers do
		if part.Parent then
			part.LocalTransparencyModifier = old
		end
	end
	table.clear(blockers)
	local cam = workspace.CurrentCamera
	local restored = false
	if cam and s then
		if handsOff then
			leftover = { CF = cam.CFrame, Fov = s.Fov, Type = s.Type }
		elseif cam.CameraType == Enum.CameraType.Scriptable then
			cam.CameraType = s.Type
			local subject = s.Subject
			if subject == nil or not subject:IsDescendantOf(game) then
				local ch = player.Character
				subject = if ch then ch:FindFirstChildOfClass("Humanoid") else nil
			end
			if subject then
				cam.CameraSubject = subject
			end
			cam.CFrame = s.CFrame
			cam.FieldOfView = s.Fov
			restored = true
		elseif math.abs(cam.FieldOfView - FOV) < 0.01 then
			cam.FieldOfView = s.Fov -- someone else took the camera type meanwhile: only this viewer's FOV goes
		end
	end
	ProximityPromptService.Enabled = savedPrompts
	if savedTouch ~= nil then
		GuiService.TouchControlsEnabled = savedTouch
		savedTouch = nil
	end
	local sel = GuiService.SelectedObject
	if sel and sel:IsDescendantOf(gui) then
		GuiService.SelectedObject = nil
	end
	gui.Enabled = false
	visuals.Visible = true
	coverBadges(false) -- (B, 2026-12-18, RackV2)
	focusPad(nil)
	coverPlayerList(false)
	player:SetAttribute("InRackView", nil)
	if restored and s then
		holdView(s.CFrame.Rotation)
	end
	saved = nil
	view = nil
	closing = false
	reopenAt = os.clock() + 0.4
end

local close: (boolean?, boolean?) -> () = function(_i: boolean?, _h: boolean?) end
close = function(instant: boolean?, handsOff: boolean?)
	local v = view
	if not v then
		return
	end
	if closing then
		if handsOff then -- a cutscene took over during the way out
			if camTween then
				camTween:Cancel()
				camTween = nil
			end
			finish(true)
		end
		return
	end
	closing = true
	if camTween then
		camTween:Cancel()
		camTween = nil
	end
	visuals.Visible = false -- the Modal button stays until the camera is back (no mouse lock meanwhile)
	local cam = workspace.CurrentCamera
	local s = saved
	if handsOff or instant or not cam or not s or cam.CameraType ~= Enum.CameraType.Scriptable then
		finish(handsOff == true)
		return
	end
	Folk.cue("Close")
	local tw = TweenService:Create(cam, TweenInfo.new(if Feedback.reduced() then 0.1 else OUT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = s.CFrame, FieldOfView = s.Fov })
	camTween = tw
	tw.Completed:Once(function()
		if view == v and closing and camTween == tw then
			camTween = nil
			finish(flag("InCutscene") or flag("InMenu"))
		end
	end)
	tw:Play()
end
local function autoClose(why: string?)
	if why == "cutscene" or why == "menu" then
		close(true, true)
	else
		close(true)
	end
end

-- to item i (a tile, an arrow, a locked item's button): a little longer for a far one
local function goTo(i: number)
	local v = view
	if not v or closing or i == v.Index or not v.Items[i] then
		return
	end
	local far = math.abs(i - v.Index)
	v.Index = i
	Folk.cue("Click")
	frameItem(STEP_TIME + math.min(far - 1, 4) * 0.06)
	refresh()
end
local function step(dir: number)
	local v = view
	if not v or closing then
		return
	end
	local i = v.Index + dir
	if i < 1 or i > #v.Items then
		Feedback.shake(if dir < 0 then ui.PrevBtn else ui.NextBtn, 6)
		return
	end
	goTo(i)
end

local function buy()
	local v = view
	if not v then
		return
	end
	local it = v.Items[v.Index]
	if not it then
		return
	end
	local def = it.Def
	local state = stateOf(v.Info, def)
	if state == "equipped" then
		Feedback.shake(P.Main, 6)
		return
	elseif state == "locked" and firstToBuy(v, def) then
		goTo(firstToBuy(v, def) :: number)
		return
	elseif state == "locked" or state == "market" or player:GetAttribute("MatchToolPaying") == def.Id then
		Feedback.refuse()
		Feedback.shake(P.Main, 10)
		return
	end
	local r = rackRemote()
	if not r then
		Feedback.refuse()
		Feedback.shake(P.Main, 10)
		return
	end
	Folk.cue("Click")
	r:FireServer(v.Info.Kind, def.Id) -- RackShopService checks everything and answers with a notice and the attributes
end

local function instant()
	local v = view
	if not v or not P.Inst.Visible then
		return
	end
	local it = v.Items[v.Index]
	local inst = if it then instantOf(it.Def) else nil -- (B, 2026-12-19, record B-2026-12-18-rack-viewer) weapons too
	local r = robuxRemote
	if not inst or not instantReady or not r then
		Feedback.refuse()
		Feedback.shake(P.Inst, 10)
		return
	end
	Folk.cue("Click")
	lastInstantAt = os.clock()
	r:FireServer("Buy", inst.Key) -- RobuxShopService asks Systems/MatchToolShop.BuyRefusal, then opens Roblox's window
end

local GAP: { [string]: number } = { buy = 0.4, instant = 1, close = 0.3, prev = 0.14, next = 0.14 }
local lastPress: { [string]: number } = {}
press = function(action: string?)
	if not view or closing or typeof(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastPress[action] or -math.huge) < (GAP[action] or 0.3) then
		return
	end
	lastPress[action] = now
	if action == "close" then
		close(false)
	elseif action == "prev" then
		step(-1)
	elseif action == "next" then
		step(1)
	elseif action == "buy" then
		buy()
	elseif action == "instant" then
		instant()
	elseif string.sub(action, 1, 2) == "go" then
		goTo(tonumber(string.sub(action, 3)) or 0)
	end
end

-- the keys while open: browse / buy / close, and every movement or game key is sunk (the default controls bind theirs at
-- Medium priority; this binds at High + 1000). D-pad up / down stay free: they move the gamepad's selection to INSTANT.
local SINK: { any } = {
	Enum.PlayerActions.CharacterForward, Enum.PlayerActions.CharacterBackward, Enum.PlayerActions.CharacterLeft,
	Enum.PlayerActions.CharacterRight, Enum.PlayerActions.CharacterJump,
	Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left,
	Enum.KeyCode.Right, Enum.KeyCode.Space, Enum.KeyCode.E, Enum.KeyCode.Return, Enum.KeyCode.KeypadEnter, Enum.KeyCode.Backspace,
	Enum.KeyCode.Q, Enum.KeyCode.U, Enum.KeyCode.G, Enum.KeyCode.P, Enum.KeyCode.R, Enum.KeyCode.F, Enum.KeyCode.V,
	Enum.KeyCode.X, Enum.KeyCode.Z, Enum.KeyCode.C, Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three,
	Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six, Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine,
	Enum.KeyCode.Zero, Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonB, Enum.KeyCode.ButtonX, Enum.KeyCode.ButtonY,
	Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL2, Enum.KeyCode.ButtonR2, Enum.KeyCode.ButtonL3,
	Enum.KeyCode.ButtonR3, Enum.KeyCode.DPadLeft, Enum.KeyCode.DPadRight, Enum.KeyCode.Thumbstick1,
}
local function onAction(_name: string, st: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if st == Enum.UserInputState.Begin and view and not closing then
		local k = input.KeyCode
		if k == Enum.KeyCode.A or k == Enum.KeyCode.Left or k == Enum.KeyCode.ButtonL1 or k == Enum.KeyCode.DPadLeft then
			press("prev")
		elseif k == Enum.KeyCode.D or k == Enum.KeyCode.Right or k == Enum.KeyCode.ButtonR1 or k == Enum.KeyCode.DPadRight then
			press("next")
		elseif k == Enum.KeyCode.E or k == Enum.KeyCode.Return or k == Enum.KeyCode.KeypadEnter then
			press("buy")
		elseif k == Enum.KeyCode.ButtonA then
			local sel = GuiService.SelectedObject
			if sel and sel:IsDescendantOf(gui) then
				press(sel:GetAttribute("Action") :: any)
			else
				press("buy")
			end
		elseif k == Enum.KeyCode.Q or k == Enum.KeyCode.Backspace or k == Enum.KeyCode.ButtonB then
			press("close")
		end
	end
	return Enum.ContextActionResult.Sink
end

-- the Input Action System's side of the sink, for a PlayerModule that moves through it (made once, off until open)
local function sinkContext(): any
	local ctx = script:FindFirstChild("RackViewerSink")
	if ctx then
		return ctx
	end
	local made: any = nil
	pcall(function()
		local c: any = (Instance.new :: any)("InputContext")
		c.Name = "RackViewerSink"
		c.Priority = 10000
		c.Sink = true
		c.Enabled = false
		local act: any = (Instance.new :: any)("InputAction")
		act.Name = "Block"
		for _, k in { Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.Space, Enum.KeyCode.ButtonA } do
			local b: any = (Instance.new :: any)("InputBinding")
			b.KeyCode = k
			b.Parent = act
		end
		act.Parent = c
		pcall(function()
			local mv: any = (Instance.new :: any)("InputAction")
			mv.Name = "BlockMove"
			mv.Type = (Enum :: any).InputActionType.Direction2D
			local b: any = (Instance.new :: any)("InputBinding")
			b.KeyCode = Enum.KeyCode.Thumbstick1
			b.Parent = mv
			mv.Parent = c
		end)
		c.Parent = script
		made = c
	end)
	return made
end

local function open(pad: Model, rack: Instance)
	if view or closing or os.clock() < reopenAt or closeReason() or otherWindowOpen() then
		return
	end
	local info = RACKS[rack.Name]
	local ch = player.Character
	local hum = if ch then ch:FindFirstChildOfClass("Humanoid") else nil
	local rootPart = if ch then ch:FindFirstChild("HumanoidRootPart") else nil
	local cam = workspace.CurrentCamera
	if not info or not ch or not hum or hum.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") or not cam then
		return
	end
	local items = collect(rack, info)
	local index = 0
	for i, it in items do
		if it.Pad == pad then
			index = i
		end
	end
	if index == 0 then
		return
	end
	leftover = nil
	local front = rack:GetAttribute("ViewFront")
	local f = if typeof(front) == "Vector3" and front.Magnitude > 0.1 then Vector3.new(front.X, 0, front.Z).Unit else info.Front
	local v: View = {
		Rack = rack, Info = info, Front = f, Right = (-f):Cross(Vector3.yAxis).Unit,
		Items = items, Index = index,
		OpenAt = (rootPart :: BasePart).Position, InGame = player:GetAttribute("InGame"), InLobby = player:GetAttribute("InLobby"),
	}
	view = v
	saved = { Type = cam.CameraType, CFrame = cam.CFrame, Fov = cam.FieldOfView, Subject = cam.CameraSubject }
	player:SetAttribute("InRackView", true)
	-- input
	ContextActionService:BindActionAtPriority(ACTION, onAction, false, SINK_PRIORITY, table.unpack(SINK))
	local ctx = sinkContext()
	if ctx then
		pcall(function()
			ctx.Enabled = true
		end)
	end
	savedPrompts = ProximityPromptService.Enabled
	ProximityPromptService.Enabled = false
	if UserInputService.TouchEnabled then
		savedTouch = GuiService.TouchControlsEnabled
		GuiService.TouchControlsEnabled = false
	end
	-- this player's character hides (kept with what each part had)
	for _, d in ch:GetDescendants() do
		if d:IsA("BasePart") then
			ownParts[d] = d.LocalTransparencyModifier
		end
	end
	table.insert(conns, ch.DescendantAdded:Connect(function(d: Instance)
		if d:IsA("BasePart") and ownParts[d] == nil then
			ownParts[d] = d.LocalTransparencyModifier
		end
	end))
	RunService:BindToRenderStep(HIDE_STEP, Enum.RenderPriority.Camera.Value + 2, hideStep)
	-- the screen
	buildStrip(info, items)
	layout()
	cam.CameraType = Enum.CameraType.Scriptable
	refresh()
	gui.Enabled = true
	coverBadges(true) -- (B, 2026-12-18, RackV2) the badges FolkStudUI's cover leaves
	coverPlayerList(true)
	Folk.cue("Open")
	if P and P.Pop and not Feedback.reduced() then
		P.Pop.Scale = 0.86
		TweenService:Create(P.Pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	frameItem(IN_TIME)
	if Device.input() == "gamepad" then
		task.delay(0.12, function()
			if view == v and not closing then
				Folk.selectFirst(gui)
			end
		end)
	end
	-- closing by itself
	table.insert(conns, hum.Died:Connect(function()
		close(true)
	end))
	table.insert(conns, player.CharacterRemoving:Connect(function()
		close(true)
	end))
	table.insert(conns, player.OnTeleport:Connect(function()
		close(true)
	end))
	table.insert(conns, GuiService.MenuOpened:Connect(function()
		close(true)
	end))
	table.insert(conns, player.AttributeChanged:Connect(function(name: string)
		if name == "InCutscene" or name == "InMenu" or name == "Downed" or name == "Eliminated" or name == "ResultsOpen"
			or name == "ReviveCard" or name == "InGame" or name == "InLobby" then
			local why = closeReason()
			if why then
				autoClose(why)
			elseif player:GetAttribute("InGame") ~= v.InGame or player:GetAttribute("InLobby") ~= v.InLobby then
				close(true)
			end
		end
	end))
	local nextPoll = 0
	table.insert(conns, RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if closing or now < nextPoll or view ~= v then
			return
		end
		nextPoll = now + 0.25
		local why = closeReason()
		local c = player.Character
		local r = if c then c:FindFirstChild("HumanoidRootPart") else nil
		local it = v.Items[v.Index]
		if why then
			autoClose(why)
		elseif not r or not r:IsA("BasePart") or ((r :: BasePart).Position - v.OpenAt).Magnitude > AWAY then
			close(true)
		elseif not it or not it.Display:IsDescendantOf(workspace) or not rack:IsDescendantOf(workspace) then
			close(false)
		elseif otherWindowOpen() then
			close(false)
		end
	end))
end

----------------------------------------------------------------------------------------------------
-- Wiring
----------------------------------------------------------------------------------------------------

-- E / X / the card's tap at a pad: the pad is the Model right under ToolRack / ArmoryRack
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player then
		return
	end
	local action = prompt:GetAttribute("Action")
	if action ~= "ToolRack" and action ~= "ArmoryRack" then
		return
	end
	local node: Instance = prompt
	local parent = node.Parent
	while parent and not RACKS[parent.Name] do
		node = parent
		parent = node.Parent
	end
	if parent and node:IsA("Model") and node:IsDescendantOf(workspace) then
		open(node, parent)
	end
end)
UserInputService.InputBegan:Connect(function(input: InputObject)
	if view and not closing and input.KeyCode == Enum.KeyCode.Escape then
		close(false)
	end
end)
-- live: tokens, prices (crew size), discounts, owned / equipped items, upgrade levels, the INSTANT window
player.AttributeChanged:Connect(function()
	queueRefresh()
end)
pcall(function()
	Economy.OnPrices(function()
		queueRefresh()
	end)
end)
-- (B, 2026-12-18, RackV2) PER GRAB and SPEED follow the crew's share (a crewmate joins or leaves)
ReplicatedStorage:GetAttributeChangedSignal("CoopYield"):Connect(function()
	queueRefresh()
end)
Device.Changed:Connect(function()
	if view and not closing then
		layout()
		refresh()
		frameItem(0.2)
	end
end)
-- the server's answer to a press: a refusal shakes BUY, a purchase pops it
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	if not view or closing or not P then
		return
	end
	local kind = player:GetAttribute("NoticeKind")
	if typeof(kind) == "string" and string.sub(kind, 1, 4) == "bad:" then
		Feedback.shake(P.Main, 10)
	elseif kind == "good" then
		Feedback.pop(P.Main:FindFirstChild("Pop"), 0.12)
	end
end)
-- a camera a cutscene gave back as this viewer left it (see the header)
local function healSoon(delay: number)
	if leftover then
		task.delay(delay, healCamera)
	end
end
player:GetAttributeChangedSignal("InCutscene"):Connect(function()
	healSoon(0.5)
end)
player:GetAttributeChangedSignal("InMenu"):Connect(function()
	healSoon(0.5)
end)
player.CharacterAdded:Connect(function()
	healSoon(1)
end)
