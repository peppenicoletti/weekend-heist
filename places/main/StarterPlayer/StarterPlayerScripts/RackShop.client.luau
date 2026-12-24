--!strict
-- RackShop (Agent A, 2026-11-17). User: "tools and bags are all blacked out and are revealed as you unlock them; they are
-- bought in order; the tools keep turning on their pedestals, locked too; instead of buying at the pad, a key near it
-- opens a window that shows all the data". Asked, they chose: the next item to buy is shown in full, a locked one keeps
-- its name and short description, one window per rack (list + detail), silhouettes on the pedestals and in the window.
--   * The pad prompts of the TOOLS and BAG racks (Action "ToolRack" / "BagRack") open a window (StarterGui.FolkTools /
--     FolkBags, built with FolkStudUI.rackShop): the rack's ladder on the left, the selected item on the right.
--     B, 2026-11-17 (user: "togli questo menu e facciamo come era prima quando ti avvicini al tool lo prendi e lo
--     equipaggi"): the TOOLS prompt no longer opens FolkTools; it buys / equips at the pad again (B's ToolService).
--     The silhouettes and the order rule stay. Same for the BAG rack (user 2026-11-17: "Sì, anche le borse"): its
--     prompt buys / equips at the pad again (A's BagService), so neither window opens from a pad any more.
--   * An item is "equipped", "owned", "next" (the first one not owned: shown in full, with its price and a Buy button)
--     or "locked" (a black silhouette; its price and data are hidden).
--   * The same states darken the display models on the pedestals, for this player only.
--     The models keep turning (B's ToolController and the BagRack client move them; this script only recolours them).
--   * Floating labels (user 2026-11-17, after a reference image; they replace the pedestal plaques and the wall titles,
--     which were removed from the map): over every item its name, an icon with a number (a tool's average cash per
--     second, a bag's room) and the price, OWNED / EQUIPPED, or "BUY THE X FIRST".
--   * Zone title (user 2026-11-17): a small TOOLS / BAGS title at the top of the screen while the player stands at
--     that rack.
--   * The ARMORY (Agent B, 2026-11-21, record B-2026-11-21-armory-like-racks; user: "rendi le armi come gli equipment quindi
--     quelli non comprati sono neri"): a third rack "Weapon" (Casino.ArmoryRack, WeaponId, player attributes WeaponsOwned /
--     Weapon). Weapons are bought in order now (WeaponSystem), so the same states, silhouettes and floating labels apply;
--     its stat is the damage per hit. No window: its pads buy / equip through WeaponService, as the other racks' pads do.
--   * Buying and equipping go through Remotes/RackShop. The server (RackShopService, then ToolSystem / LoopState)
--     checks everything and answers through the player's attributes (ToolsOwned, Tool, BagsOwned, BagId, Tokens).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local LoopConfig = require(sharedFolder:WaitForChild("LoopConfig"))
local Economy = require(sharedFolder:WaitForChild("Economy"))
local BagModels = require(sharedFolder:WaitForChild("BagModels"))
local toolsFolder = sharedFolder:WaitForChild("Tools")
local ToolConfig = require(toolsFolder:WaitForChild("ToolConfig"))
local ToolModels = require(toolsFolder:WaitForChild("ToolModels"))
local WeaponConfig = require(sharedFolder:WaitForChild("Weapons"):WaitForChild("WeaponConfig")) -- (B, 2026-11-21)
local ShopPrice = require(sharedFolder:WaitForChild("ShopPrice")) -- the VIP price on the labels (B, 2026-11-21)
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user: "rimuovere zona bag e i bag stessi") ReleaseFlags.RackV2: no bags,
-- so no Bag rack here (no pad states, silhouettes or watchers for bags). Off (live today): the three racks as before.
local RACK_V2 = (require(sharedFolder:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local rackShop = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("RackShop") :: RemoteEvent
local casino = workspace:WaitForChild("Casino")

local HAND = "Hand"
-- a locked model: a black silhouette, backlit by the racks' lit niches and felt (Agent A, 2026-11-24, user: "mi piaceva
-- ... vedere i tool e zaini non ancora sbloccati in nero"; the 2026-11-23 build had made it plum under a cloth)
local DARK = Color3.fromRGB(12, 9, 18)
local ASK_GAP = 0.5 -- seconds between two requests (the server also limits them)
local SPIN = 0.9 -- radians per second of the card's model

type Item = { Id: string, Number: number, Name: string, Desc: string, Def: any }
type Rack = {
	Kind: string, -- the remote's kind: "Tool" | "Bag"
	Folder: string, -- the rack in Workspace.Casino
	IdAttribute: string, -- on each pad Model and on its prompt
	Action: string, -- the prompts' Action attribute
	GuiName: string,
	Tilt: CFrame, -- how a model sits in the previews
	Items: { Item },
	Index: { [string]: number },
	Selected: string,
	Gui: ScreenGui?,
	Ready: boolean,
	Models: { [string]: Model }, -- the card's models
	Thumbs: { [string]: Model }, -- the rows' models
	Shown: Model?,
	Build: (id: string) -> Model?,
	Owned: () -> { [string]: boolean },
	Equipped: () -> string,
	Lines: (item: Item) -> { { string } },
}

----------------------------------------------------------------------------------------------------
-- What this player owns
----------------------------------------------------------------------------------------------------

local function toolsOwned(): { [string]: boolean }
	local set: { [string]: boolean } = { [HAND] = true }
	local raw = player:GetAttribute("ToolsOwned")
	if typeof(raw) == "string" then
		for id in raw:gmatch("[^,]+") do
			set[id] = true
		end
	end
	return set
end
local function toolEquipped(): string
	local id = player:GetAttribute("Tool")
	return if typeof(id) == "string" then id else HAND
end
-- BagsOwned is "Id:level,..."
local function bagLevels(): { [string]: number }
	local raw = player:GetAttribute("BagsOwned")
	-- the starter bag only until the server has published (tutorial 2026-11-18: "" = no bag at all)
	local levels: { [string]: number } = if typeof(raw) == "string" then {} else { [LoopConfig.DefaultBag] = 1 }
	if typeof(raw) == "string" then
		for id, level in raw:gmatch("(%w+):(%d+)") do
			levels[id] = tonumber(level) or 1
		end
	end
	return levels
end
local function bagsOwned(): { [string]: boolean }
	local set: { [string]: boolean } = {}
	for id in bagLevels() do
		set[id] = true
	end
	return set
end
local function bagEquipped(): string
	local id = player:GetAttribute("BagId")
	return if typeof(id) == "string" then id else LoopConfig.DefaultBag
end
local function tokens(): number
	local n = player:GetAttribute("Tokens")
	return if typeof(n) == "number" then n else 0
end
-- weapons (B, 2026-11-21): WeaponsOwned is "BaseballBat,CardFan"; Weapon is the one in the weapon slot
local function weaponsOwned(): { [string]: boolean }
	local set: { [string]: boolean } = {}
	local raw = player:GetAttribute("WeaponsOwned")
	if typeof(raw) == "string" then
		for id in raw:gmatch("[^,]+") do
			set[id] = true
		end
	end
	return set
end
local function weaponEquipped(): string
	local id = player:GetAttribute("Weapon")
	return if typeof(id) == "string" then id else ""
end

----------------------------------------------------------------------------------------------------
-- The two ladders and their data lines
----------------------------------------------------------------------------------------------------

local LIFT_TEXT: { [number]: string } = { [1] = "BUNDLES", [5] = "PACKS OF 5", [25] = "PACKS OF 25", [100] = "PACKS OF 100" }
-- a tool: its pace from the base to the last upgrade level, what it lifts, and each upgrade from first to last value
local function toolLines(item: Item): { { string } }
	local def = item.Def
	local lines: { { string } } = {}
	local eco = (Economy.Tools :: any)[def.Id]
	if eco then
		table.insert(lines, { "ITEMS PER SECOND", string.format("%.1f > %.1f", eco.Rate[1], eco.Rate[2]) })
		table.insert(lines, { "LIFTS", LIFT_TEXT[eco.Lift] or ("PACKS OF " .. tostring(eco.Lift)) })
	end
	for _, up in def.Upgrades do
		if #lines >= Folk.RACK_LINES then
			break
		end
		local values = up.Values
		table.insert(lines, { up.Name, string.format(up.Format, values[1]) .. " > " .. string.format(up.Format, values[#values]) })
	end
	return lines
end
-- a bag: its room at each level, the level prices, the tool it is sized for, and this player's level if owned
local function bagLines(item: Item): { { string } }
	local def = item.Def
	local lines: { { string } } = { { "HOLDS", Economy.Format(def.Capacity[1]) .. " ITEMS" } }
	for level = 2, #def.Capacity do
		table.insert(lines, { "LEVEL " .. level, Economy.Format(def.Capacity[level]) .. " ITEMS" })
	end
	local costs: { string } = {}
	for _, cost in def.LevelCost do
		table.insert(costs, Economy.Format(ShopPrice.Upgrade(player, cost))) -- (A, 2026-11-26) with DISCOUNT
	end
	if #costs > 0 then
		table.insert(lines, { "LEVEL PRICES", table.concat(costs, " / ") })
	end
	local tool = if def.Tool == HAND then "HAND" elseif ToolConfig.ById[def.Tool] then ToolConfig.ById[def.Tool].Name else nil
	if tool then
		table.insert(lines, { "MADE FOR", tool })
	end
	local level = bagLevels()[def.Id]
	if level and #lines < Folk.RACK_LINES then
		table.insert(lines, { "YOUR LEVEL", string.format("%d / %d", level, #def.Capacity) })
	end
	return lines
end

local function newRack(kind: string, folder: string, idAttribute: string, action: string, guiName: string, tilt: CFrame): Rack
	return {
		Kind = kind, Folder = folder, IdAttribute = idAttribute, Action = action, GuiName = guiName, Tilt = tilt,
		Items = {}, Index = {}, Selected = "", Gui = nil, Ready = false, Models = {}, Thumbs = {}, Shown = nil,
		Build = function(_id: string): Model? return nil end, Owned = toolsOwned, Equipped = toolEquipped, Lines = toolLines,
	}
end

-- tools 2-10 in number order (10: the Black Market's Jackpot Gauntlet, B 2026-11-20); they sit on the rack turned a
-- quarter and tipped towards the viewer (B's ToolService)
-- (2026-11-22, user, perf audit #24) no window any more: StarterGui.FolkTools / FolkBags were removed (GuiName "")
local toolRack = newRack("Tool", "ToolRack", "ToolId", "ToolRack", "", CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(math.rad(-20), 0, 0))
for number = 2, #ToolConfig.Tools + 1 do
	local def = ToolConfig.ByNumber[number]
	if def then
		table.insert(toolRack.Items, { Id = def.Id, Number = def.Number, Name = def.Name, Desc = def.Desc, Def = def })
	end
end
toolRack.Build = function(id: string): Model?
	return ToolModels.Build(id)
end

local bagRack = newRack("Bag", "BagRack", "BagId", "BagRack", "", CFrame.Angles(0, math.rad(-25), 0))
for i, def in LoopConfig.Bags do
	table.insert(bagRack.Items, { Id = def.Id, Number = i, Name = def.Name, Desc = def.Desc or "", Def = def })
end
bagRack.Build = function(id: string): Model?
	return BagModels.Build(id)
end
bagRack.Owned = bagsOwned
bagRack.Equipped = bagEquipped
bagRack.Lines = bagLines

-- the ARMORY's weapons 1-4 in number order (B, 2026-11-21); no window (GuiName ""), so Build and Tilt are unused
local weaponRack = newRack("Weapon", "ArmoryRack", "WeaponId", "ArmoryRack", "", CFrame.new())
for _, def in WeaponConfig.Weapons do
	table.insert(weaponRack.Items, { Id = def.Id, Number = def.Number, Name = def.Name, Desc = def.Desc or "", Def = def })
end
weaponRack.Owned = weaponsOwned
weaponRack.Equipped = weaponEquipped
weaponRack.Lines = function(item: Item): { { string } }
	return { { "DAMAGE", tostring(item.Def.Damage) } }
end

local racks: { Rack } = if RACK_V2 then { toolRack, weaponRack } else { toolRack, bagRack, weaponRack }
for _, rack in racks do
	for i, item in rack.Items do
		rack.Index[item.Id] = i
	end
	rack.Selected = if rack.Items[1] then rack.Items[1].Id else ""
end

-- owned (equipped or not), next (the first one not owned: the one before it is owned, or it is the first) or locked
-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): an item that needs its gem unlock
-- (player attribute Gear) stays locked until then, and its label says so
local function gearLocked(item: any): boolean
	if not (item.Def and item.Def.BlackMarket) then
		return false
	end
	local text = player:GetAttribute("Gear")
	return not (typeof(text) == "string" and table.find(string.split(text, ","), item.Id) ~= nil)
end
local function stateOf(rack: Rack, index: number, owned: { [string]: boolean }, equipped: string): string
	local item = rack.Items[index]
	if owned[item.Id] then
		return if item.Id == equipped then "equipped" else "owned"
	end
	if gearLocked(item) then
		return "locked"
	end
	local before = rack.Items[index - 1]
	if not before or owned[before.Id] then
		return "next"
	end
	return "locked"
end

----------------------------------------------------------------------------------------------------
-- Silhouettes: a model recoloured near black on this client, and put back when it is revealed
----------------------------------------------------------------------------------------------------

-- The original properties are kept per model in ordinary tables. (A weak table keyed by Instance loses a key as soon as
-- Lua holds no other reference to that Instance, measured in Play: a revealed model then stayed black.)
type Saved = { [Instance]: { [string]: any } }
type DarkEntry = { Conn: RBXScriptConnection, Saved: Saved, World: boolean }
local function darkenInstance(saved: Saved, inst: Instance)
	if saved[inst] then
		return
	end
	if inst:IsA("BasePart") then
		local props: { [string]: any } = { Color = inst.Color, Material = inst.Material, Reflectance = inst.Reflectance }
		-- a textured mesh keeps its texture over the colour (B, 2026-11-21: the Casino Pistol stayed in colour): off too
		if inst:IsA("MeshPart") and inst.TextureID ~= "" then
			props.TextureID = inst.TextureID
			inst.TextureID = ""
		end
		saved[inst] = props
		inst.Color = DARK
		inst.Material = Enum.Material.SmoothPlastic -- Neon would stay bright
		inst.Reflectance = 0
	elseif inst:IsA("SurfaceAppearance") then
		-- (B, 2026-11-21) it would paint the part: kept aside while the model is dark
		saved[inst] = { Parent = inst.Parent }
		inst.Parent = nil
	elseif inst:IsA("Decal") then
		saved[inst] = { Color3 = inst.Color3 }
		inst.Color3 = Color3.new(0, 0, 0)
	elseif inst:IsA("SurfaceGui") or inst:IsA("BillboardGui") or inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("Trail") or inst:IsA("Light") then
		saved[inst] = { Enabled = (inst :: any).Enabled }
		;(inst :: any).Enabled = false
	end
end
local darkModels: { [Model]: DarkEntry } = {}
local function isDark(model: Model): boolean
	return darkModels[model] ~= nil
end
-- world: a pedestal model (it can stream out; pruneDark drops it then). The windows' own models are kept.
local function setDark(model: Model?, on: boolean, world: boolean?)
	if not model then
		return
	end
	if on then
		if darkModels[model] then
			return
		end
		local saved: Saved = {}
		for _, d in model:GetDescendants() do
			darkenInstance(saved, d)
		end
		-- parts of a pedestal model that stream in later
		local conn = model.DescendantAdded:Connect(function(d: Instance)
			darkenInstance(saved, d)
		end)
		darkModels[model] = { Conn = conn, Saved = saved, World = world == true }
	else
		local entry = darkModels[model]
		if not entry then
			return
		end
		entry.Conn:Disconnect()
		darkModels[model] = nil
		for inst, props in entry.Saved do
			for key, value in props do
				(inst :: any)[key] = value
			end
		end
	end
end
-- pedestal models that left the world (streamed out) are forgotten
local function pruneDark()
	for model, entry in darkModels do
		if entry.World and not model:IsDescendantOf(workspace) then
			entry.Conn:Disconnect()
			darkModels[model] = nil
		end
	end
end

----------------------------------------------------------------------------------------------------
-- The pedestals: silhouettes and plaques
----------------------------------------------------------------------------------------------------

-- Floating labels: one BillboardGui per item, cloned from the template StarterGui.RackLabel (FolkStudUI.rackLabel) and
-- kept in PlayerGui, because its bottom line differs per player. It hangs on the pad's display point.
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")
local LIME = Color3.fromHex("8CFF00")
local LABEL_GAP = 1.6 -- studs from a pad's display point to the bottom of its label
-- a ScreenGui that survives a respawn (Agent A, 2026-11-22; found by the perf session): a plain Folder in PlayerGui was
-- emptied on an extra-life respawn, so the cached labels were gone and setRackLabel errored ("Title is not a valid
-- member"); BillboardGuis work the same under a ScreenGui
local labelFolder = Instance.new("ScreenGui")
labelFolder.Name = "RackLabels"
labelFolder.ResetOnSpawn = false
labelFolder.Parent = playerGui
local labels: { [string]: BillboardGui } = {}
local labelShown: { [string]: string } = {} -- what each label shows now, so an unchanged one is not written again
local lockBoards: { [string]: BillboardGui } = {} -- the padlock over each locked silhouette, by its label's name
local padPoints: { [string]: { Vector3 } } = {} -- the display points of each rack's pads (the zone title measures from them)

-- the main menu, or a cutscene: no labels and no zone title
local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true or player:GetAttribute("InCutscene") == true
end

-- a long name goes on two lines, broken at the space nearest its middle
local function twoLines(name: string): string
	if #name <= 10 then
		return name
	end
	local best: number? = nil
	for at in name:gmatch("() ") do
		local pos = at :: any
		if not best or math.abs(pos - #name / 2) < math.abs(best - #name / 2) then
			best = pos
		end
	end
	return if best then name:sub(1, best - 1) .. "\n" .. name:sub(best + 1) else name
end

local function labelOf(rack: Rack, item: Item): BillboardGui
	local key = rack.Kind .. item.Id
	local gui = labels[key]
	if not gui then
		local template = playerGui:FindFirstChild("RackLabel")
		if template and template:IsA("BillboardGui") then
			gui = template:Clone()
		else
			local coin = uiIcons:GetAttribute("token")
			gui = Folk.rackLabel(nil, { statIcon = uiIcons:GetAttribute("cash2"), coinIcon = coin, outlined = { [coin] = true } })
		end
		gui.Name = key
		gui.ResetOnSpawn = false
		gui.Enabled = false
		-- the pads are closer since the Black Market's 10th tool and 8th bag (B, 2026-11-20): 3.5 / 3.09 studs apart
		local k = if rack.Kind == "Bag" then 0.86 else 0.92
		gui.Size = UDim2.new(gui.Size.X.Scale * k, gui.Size.X.Offset, gui.Size.Y.Scale * k, gui.Size.Y.Offset)
		gui.Parent = labelFolder
		labels[key] = gui
	end
	return gui
end

-- a tool: its average cash per second (Economy.Tools[id].Cash, measured). A bag: its room at this player's level
local function statOf(rack: Rack, item: Item): (string, any)
	if rack.Kind == "Weapon" then
		-- a weapon: its damage per hit (B, 2026-11-21)
		return tostring(item.Def.Damage) .. " DMG", uiIcons:GetAttribute("fire")
	end
	if rack.Kind == "Tool" then
		local eco = (Economy.Tools :: any)[item.Id]
		return "$" .. Economy.Format(if eco and eco.Cash then eco.Cash else 0) .. "/s", uiIcons:GetAttribute("cash2")
	end
	local capacity = item.Def.Capacity
	-- no ": " before the stats, a backpack for the bags' size (user 2026-11-21, record A-2026-11-21-rack-label-stats)
	return Economy.Format(capacity[bagLevels()[item.Id] or 1] or capacity[1]), uiIcons:GetAttribute("backpack") or uiIcons:GetAttribute("bag")
end

-- a pad's display point: the Attachment Plate/Display. (A search by name through the whole pad can return a part of
-- the tool's display model instead, found in Play: the tool labels stayed empty.)
local function displaySpot(pad: Instance): Attachment?
	local plate = pad:FindFirstChild("Plate")
	local spot = if plate then plate:FindFirstChild("Display") else nil
	return if spot and spot:IsA("Attachment") then spot else nil
end

-- Affordability on the labels (Agent A, 2026-11-21: "not enough tokens" was only a white notice): the price of the next
-- item turns red while the tokens are short, and back as they come in. A refused buy or a locked item shakes the
-- nearest label (below, on the server's notice).
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local SHORT_PRICE = Color3.fromRGB(255, 95, 95)
local labelCost: { [BillboardGui]: number } = {}
local function paintPrice(gui: BillboardGui)
	local price = gui:FindFirstChild("Price")
	local value = price and price:FindFirstChild("Value")
	if not (value and value:IsA("TextLabel")) then
		return
	end
	local own = value:GetAttribute("FbOwnColor")
	if typeof(own) ~= "Color3" then
		own = value.TextColor3
		value:SetAttribute("FbOwnColor", own)
	end
	local cost = labelCost[gui]
	-- (Agent A, 2026-11-22, UI quality pass) the price sits on a pill: lime while affordable, grey while the tokens are short
	local pill = gui:FindFirstChild("PricePill")
	local pg = pill and pill:FindFirstChildOfClass("UIGradient")
	if pg then
		local short = cost ~= nil and tokens() < cost
		pg.Color = if short then ColorSequence.new(Color3.fromHex("BCB9CC"), Color3.fromHex("8E8AA3")) else ColorSequence.new(Color3.fromHex("A6F25A"), Color3.fromHex("58C21F"))
		value.TextColor3 = Color3.new(1, 1, 1)
		return
	end
	local want = if cost and tokens() < cost then SHORT_PRICE else own :: Color3
	if value.TextColor3 ~= want then
		TweenService:Create(value, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { TextColor3 = want }):Play()
	end
end
-- (Agent A, 2026-11-23, record A-2026-11-23-equip-armory-redesign) the floating labels, the prompt card, the plates and
-- the wall plaques are drawn by StarterPlayerScripts/RackDisplay from these attributes, written on each pad Model on this
-- client only. The old floating labels (below) are off.
local LEGACY_LABELS = false
-- what this player has now in that slot, for the card's "now -> new" line
local function equippedStat(rack: Rack): string
	if rack.Kind == "Bag" then
		local cap = player:GetAttribute("BagCapacity")
		return if typeof(cap) == "number" then Economy.Format(cap) else "0"
	end
	local equipped = rack.Equipped()
	if rack.Kind == "Tool" then
		local eco = (Economy.Tools :: any)[equipped]
		return "$" .. Economy.Format(if eco and eco.Cash then eco.Cash else 0) .. "/s"
	end
	local def = (WeaponConfig :: any).ById and (WeaponConfig :: any).ById[equipped]
	return if def then tostring(def.Damage) .. " DMG" else "0"
end
local function writePadState(rack: Rack, index: number, pad: Model, state: string)
	local item = rack.Items[index]
	local stat, statIcon = statOf(rack, item)
	local note = ""
	local teaser = false
	if state == "locked" then
		local before = rack.Items[index - 1]
		if gearLocked(item) then
			note = "BLACK MARKET"
		else
			note = if before then "BUY THE " .. before.Name .. " FIRST" else "LOCKED"
			-- the one right after NEXT is the silhouette; the later ones are under a cloth
			teaser = before ~= nil and stateOf(rack, index - 1, rack.Owned(), rack.Equipped()) == "next"
		end
	end
	pad:SetAttribute("RackKind", rack.Kind)
	pad:SetAttribute("RackIndex", index)
	pad:SetAttribute("RackName", item.Name)
	pad:SetAttribute("RackStat", stat)
	pad:SetAttribute("RackStatIcon", if typeof(statIcon) == "string" then statIcon else "")
	pad:SetAttribute("RackPrice", if state == "next" then ShopPrice.For(player, item.Def.Cost) else 0)
	pad:SetAttribute("RackNote", note)
	pad:SetAttribute("RackHave", equippedStat(rack))
	pad:SetAttribute("RackState", if teaser then "teaser" else state) -- last: RackDisplay redraws on this one
end
local function updateLabel(rack: Rack, index: number, pad: Model, state: string)
	writePadState(rack, index, pad, state)
	if not LEGACY_LABELS then
		return
	end
	local item = rack.Items[index]
	local gui = labelOf(rack, item)
	local spot = displaySpot(pad)
	if not spot then
		gui.Enabled = false
		return
	end
	gui.Adornee = spot
	-- All labels at one height, in a row like the reference image: LABEL_GAP above the display point. Every display
	-- model is fitted to about 2.4 studs around that point (ToolService, BagModels), and it tips and turns.
	gui.StudsOffset = Vector3.new(0, LABEL_GAP + gui.Size.Y.Scale / 2, 0)
	local stat, icon = statOf(rack, item)
	local data: { [string]: any } = { title = twoLines(item.Name), stat = stat, statIcon = icon }
	if state == "next" then
		data.price = Economy.Format(ShopPrice.For(player, item.Def.Cost)) -- VIP: 20% off (B, 2026-11-21)
	elseif state == "locked" and gearLocked(item) then
		data.note = "UNLOCK IT IN THE BLACK MARKET"
	elseif state == "locked" then
		local before = rack.Items[index - 1]
		data.note = string.format("BUY THE %s FIRST", if before then before.Name else "ONE BEFORE")
	elseif state == "equipped" then
		data.note = "EQUIPPED"
		data.noteColor = LIME
	else
		data.note = "OWNED"
	end
	local shown = stat .. "|" .. tostring(data.price) .. "|" .. tostring(data.note)
	if labelShown[gui.Name] ~= shown then
		local before = labelShown[gui.Name]
		labelShown[gui.Name] = shown
		Folk.setRackLabel(gui, data)
		-- (Agent A, 2026-11-22) a label that just became EQUIPPED pops, so the change reads from a few studs away
		-- (and a label that just turned OWNED after showing its price: a purchase)
		local justOwned = data.note == "OWNED" and string.sub(before or "", -4) == "|nil"
		if before and ((data.note == "EQUIPPED" and not string.find(before, "|EQUIPPED", 1, true)) or justOwned) then
			local note = gui:FindFirstChild("Note")
			if note and note:IsA("GuiObject") then
				local sc = note:FindFirstChild("FbPop")
				if not (sc and sc:IsA("UIScale")) then
					sc = Instance.new("UIScale")
					sc.Name = "FbPop"
					sc.Parent = note
				end
				Feedback.pop(sc :: UIScale, 0.4)
			end
		end
	end
	labelCost[gui] = if state == "next" then ShopPrice.For(player, item.Def.Cost) else nil
	paintPrice(gui)
	gui.Enabled = not inMenu()
	-- (Agent A, 2026-11-22, UI quality pass round 3, approved mockup) a padlock over a locked item's silhouette
	local lockId = uiIcons:GetAttribute("lock")
	local lock = lockBoards[gui.Name]
	if state == "locked" and typeof(lockId) == "string" and lockId ~= "" then
		if not lock then
			local b = Instance.new("BillboardGui")
			b.Name = gui.Name .. "Lock"
			b.Size = UDim2.fromScale(1.2, 1.2)
			b.StudsOffset = Vector3.new(0, 0, 1.3) -- towards the camera, in front of the dark model
			b.LightInfluence = 0
			b.MaxDistance = 55
			b.ResetOnSpawn = false
			local img = Instance.new("ImageLabel")
			img.Name = "Lock"
			img.BackgroundTransparency = 1
			img.Size = UDim2.fromScale(1, 1)
			img.ScaleType = Enum.ScaleType.Fit
			img.Image = lockId
			img.Parent = b
			b.Parent = labelFolder
			lockBoards[gui.Name] = b
			lock = b
		end
		local board = lock :: BillboardGui
		board.Adornee = spot
		board:SetAttribute("On", true)
		board.Enabled = not inMenu()
	elseif lock then
		lock:SetAttribute("On", false)
		lock.Enabled = false
	end
end

-- a short flash where a model was just revealed
local lastRevealTing = 0
local function revealFx(model: Model)
	-- a bright "ting" when the next item is revealed; under reduced motion no flash ball (Agent A, 2026-11-22)
	local me = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local near = me and me:IsA("BasePart") and (me.Position - model:GetPivot().Position).Magnitude < 60
	if near and os.clock() - lastRevealTing > 0.3 then -- (near the rack, and not a burst when the data arrives)
		lastRevealTing = os.clock()
		Feedback.playId("rbxassetid://9116682514", 0.3, 1.2) -- Pro Sound Effects "Metal Impacts 7" (the tools' ring)
	end
	if Feedback.reduced() then
		return
	end
	local cf, size = model:GetBoundingBox()
	local ball = Instance.new("Part")
	ball.Name = "RackRevealFlash"
	ball.Shape = Enum.PartType.Ball
	ball.Material = Enum.Material.Neon
	ball.Color = Color3.fromRGB(255, 214, 64)
	ball.Transparency = 0.25
	ball.Size = Vector3.one * 0.6
	ball.CFrame = CFrame.new(cf.Position)
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.CastShadow = false
	ball.Parent = workspace
	TweenService:Create(ball, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.one * (size.Magnitude * 1.3), Transparency = 1 }):Play()
	task.delay(0.45, function()
		ball:Destroy()
	end)
end

local focusWatched: { [Instance]: boolean } = {} -- the pads whose RackFocus is watched
local function refreshPads(rack: Rack)
	local folder = casino:FindFirstChild(rack.Folder)
	if not folder then
		return
	end
	pruneDark()
	local owned, equipped = rack.Owned(), rack.Equipped()
	local points: { Vector3 } = {}
	local seen: { [string]: boolean } = {}
	for _, pad in folder:GetChildren() do
		local id = pad:GetAttribute(rack.IdAttribute)
		local index = if typeof(id) == "string" then rack.Index[id] else nil
		if index and pad:IsA("Model") then
			local state = stateOf(rack, index, owned, equipped)
			local locked = state == "locked"
			local display = pad:FindFirstChild("DisplayModel")
			if display and display:IsA("Model") then
				local wasDark = isDark(display)
				-- (Agent A, 2026-12-24, user: "costruiscilo come nelle bozze") the one in the rack viewer (RackFocus) shows
				-- in its own colours, locked or not; on the stand it is a black silhouette again
				setDark(display, locked and pad:GetAttribute("RackFocus") == nil, true)
				if wasDark and not locked then
					revealFx(display)
				end
			end
			if not focusWatched[pad] then
				focusWatched[pad] = true
				pad:GetAttributeChangedSignal("RackFocus"):Connect(function()
					refreshPads(rack)
				end)
			end
			updateLabel(rack, index, pad, state)
			seen[rack.Kind .. rack.Items[index].Id] = true
			local spot = displaySpot(pad)
			if spot then
				table.insert(points, spot.WorldPosition)
			end
		end
	end
	padPoints[rack.Kind] = points
	-- the label of a pad that streamed out goes with it
	for _, item in rack.Items do
		local key = rack.Kind .. item.Id
		local gui = labels[key]
		if gui and not seen[key] then
			gui.Enabled = false
			gui.Adornee = nil
			local lock = lockBoards[key]
			if lock then
				lock.Enabled = false
				lock.Adornee = nil
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- The windows
----------------------------------------------------------------------------------------------------

-- a model centred on the origin of its ViewportFrame, and a camera that keeps it in frame from every side
local function centre(model: Model, tilt: CFrame)
	local cf = model:GetBoundingBox()
	local offset = model:GetPivot():ToObjectSpace(cf)
	model:PivotTo(tilt * offset:Inverse())
end
local function frame(view: ViewportFrame, model: Model, yaw: number, pitch: number)
	local camera = view:FindFirstChildOfClass("Camera")
	if not camera then
		camera = Instance.new("Camera")
		camera.Parent = view
	end
	local _, size = model:GetBoundingBox()
	camera.FieldOfView = 30
	local distance = (size.Magnitude / 2) / math.sin(math.rad(15)) * 1.04
	camera.CFrame = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0) * CFrame.new(0, 0, distance)
	view.CurrentCamera = camera
end

local function stageOf(rack: Rack): any
	local gui = rack.Gui :: any
	return gui.Root.Stage
end

-- a fresh model of an item, centred for a preview
local function build(rack: Rack, id: string): Model?
	local ok, model = pcall(rack.Build, id)
	if ok and model then
		centre(model, rack.Tilt)
		return model
	end
	return nil
end

-- the rows' models are built the first time the window opens; the card's model of an item the first time it is selected
local function ensureModels(rack: Rack)
	if rack.Ready or not rack.Gui then
		return
	end
	rack.Ready = true
	local stage = stageOf(rack)
	for _, item in rack.Items do
		local row = stage.List:FindFirstChild("Row" .. item.Id)
		local view = if row then row.Thumb:FindFirstChild("View") else nil
		if view and view:IsA("ViewportFrame") then
			local thumb = build(rack, item.Id)
			if thumb then
				thumb.Parent = view
				frame(view, thumb, math.rad(-25), math.rad(-14))
				rack.Thumbs[item.Id] = thumb
			end
		end
	end
end

local messageUntil = 0
local messageText = ""
local function refreshWindow(rack: Rack)
	local gui = rack.Gui
	if not gui then
		return
	end
	local owned, equipped = rack.Owned(), rack.Equipped()
	for i, item in rack.Items do
		local state = stateOf(rack, i, owned, equipped)
		local line = if state == "equipped" then "EQUIPPED"
			elseif state == "owned" then "OWNED"
			elseif state == "next" then Economy.Format(ShopPrice.For(player, item.Def.Cost)) .. " TOKENS" -- (A, 2026-11-26) VIP / DISCOUNT
			else "LOCKED"
		Folk.setRackRow(gui, item.Id, { state = state, text = line, selected = item.Id == rack.Selected })
		setDark(rack.Thumbs[item.Id], state == "locked")
	end
	local index = rack.Index[rack.Selected]
	local item = if index then rack.Items[index] else nil
	if not item then
		return
	end
	local state = stateOf(rack, index, owned, equipped)
	local data: { [string]: any } = {
		title = string.format("%d  %s", item.Number, item.Name),
		desc = item.Desc,
		state = state,
		tokens = if os.clock() < messageUntil then messageText else string.format("YOU HAVE %s TOKENS", Economy.Format(tokens())),
	}
	if state == "locked" then
		local before = rack.Items[index - 1]
		data.status = "LOCKED"
		data.lines = { { "PRICE", "???" }, { "DATA", "???" }, { "TO UNLOCK", "BUY THE " .. (if before then before.Name else "ONE BEFORE") } }
		data.action = { kind = "locked", label = "LOCKED" }
	elseif state == "next" then
		data.status = Economy.Format(ShopPrice.For(player, item.Def.Cost))
		data.coin = true
		data.lines = rack.Lines(item)
		data.action = { kind = "buy", label = Economy.Format(ShopPrice.For(player, item.Def.Cost)) }
	elseif state == "owned" then
		data.status = "OWNED"
		data.lines = rack.Lines(item)
		data.action = { kind = "equip", label = "EQUIP" }
	else
		data.status = "EQUIPPED"
		data.lines = rack.Lines(item)
		data.action = { kind = "done", label = "EQUIPPED!" }
	end
	Folk.setRackCard(gui, data)
	-- the card's model
	local view = stageOf(rack).Card.Preview:FindFirstChild("View")
	local model = rack.Models[item.Id]
	if not model and rack.Ready then
		local new = build(rack, item.Id)
		if new then
			rack.Models[item.Id] = new
			model = new
		end
	end
	if view and view:IsA("ViewportFrame") then
		if rack.Shown ~= model then
			if rack.Shown then
				rack.Shown.Parent = nil
			end
			rack.Shown = model
			if model then
				model.Parent = view
				frame(view, model, 0, math.rad(-12))
			end
		end
		setDark(model, state == "locked")
	end
end

-- a short message on the card's bottom line (the server's notice is behind the window)
local function message(rack: Rack, text: string)
	messageText = text
	messageUntil = os.clock() + 1.8
	refreshWindow(rack)
	task.delay(1.85, function()
		if os.clock() >= messageUntil then
			refreshWindow(rack)
		end
	end)
end

local function anyOpen(): boolean
	for _, rack in racks do
		if rack.Gui and rack.Gui.Enabled then
			return true
		end
	end
	return false
end

local function close(rack: Rack)
	if rack.Gui and rack.Gui.Enabled then
		Folk.show(rack.Gui, false)
	end
end

local function open(rack: Rack, id: string?)
	local gui = rack.Gui
	if not gui then
		return
	end
	if id and rack.Index[id] then
		rack.Selected = id
	end
	ensureModels(rack)
	messageUntil = 0
	refreshWindow(rack)
	-- one window at a time
	for _, other in racks do
		if other ~= rack then
			close(other)
		end
	end
	local upgrade = playerGui:FindFirstChild("FolkUpgrade")
	if upgrade and upgrade:IsA("ScreenGui") and upgrade.Enabled then
		Folk.show(upgrade, false)
	end
	if not gui.Enabled then
		Folk.show(gui, true)
	end
end

local lastAsk = 0
local function act(rack: Rack)
	local index = rack.Index[rack.Selected]
	if not index then
		return
	end
	local item = rack.Items[index]
	local state = stateOf(rack, index, rack.Owned(), rack.Equipped())
	if state ~= "next" and state ~= "owned" then
		return
	end
	if state == "next" and tokens() < ShopPrice.For(player, item.Def.Cost) then
		message(rack, string.format("NOT ENOUGH TOKENS: YOU HAVE %s", Economy.Format(tokens())))
		return
	end
	if rack.Kind == "Bag" and state == "owned" then
		-- the server refuses a bag that cannot hold what is carried now
		local carried = player:GetAttribute("BagSpace")
		local room = item.Def.Capacity[bagLevels()[item.Id] or 1]
		if typeof(carried) == "number" and room and carried > room then
			message(rack, "EMPTY YOUR BAG FIRST")
			return
		end
	end
	local now = os.clock()
	if now - lastAsk < ASK_GAP then
		return
	end
	lastAsk = now
	rackShop:FireServer(rack.Kind, item.Id)
end

for _, rack in racks do
	if rack.GuiName == "" then
		continue -- the armory has no window (B, 2026-11-21)
	end
	task.spawn(function()
		local gui = playerGui:WaitForChild(rack.GuiName, 60)
		if not gui or not gui:IsA("ScreenGui") then
			return
		end
		gui.Enabled = false
		rack.Gui = gui
		Folk.live(gui, {
			select = function(id: string)
				if rack.Index[id] then
					rack.Selected = id
					messageUntil = 0
					refreshWindow(rack)
				end
			end,
			act = function()
				act(rack)
			end,
		})
		-- the pad prompts hide while a window is open (E would open it again over itself)
		gui:GetPropertyChangedSignal("Enabled"):Connect(function()
			ProximityPromptService.Enabled = not anyOpen()
		end)
	end)
end

-- the Upgrade window and a rack window never show together
task.spawn(function()
	local upgrade = playerGui:WaitForChild("FolkUpgrade", 60)
	if upgrade and upgrade:IsA("ScreenGui") then
		upgrade:GetPropertyChangedSignal("Enabled"):Connect(function()
			if upgrade.Enabled then
				for _, rack in racks do
					close(rack)
				end
			end
		end)
	end
end)

-- a pad's prompt opens its rack's window on that pad's item (nothing is asked of the server here)
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player then
		return
	end
	local action = prompt:GetAttribute("Action")
	if action == "ToolRack" or action == "BagRack" or action == "ArmoryRack" then
		return -- B 2026-11-17: the pads buy / equip (ToolService, BagService; the armory: WeaponService), no window
	end
	for _, rack in racks do
		if action == rack.Action then
			local id = prompt:GetAttribute(rack.IdAttribute)
			open(rack, if typeof(id) == "string" then id else nil)
			return
		end
	end
end)

----------------------------------------------------------------------------------------------------
-- Keeping it current
----------------------------------------------------------------------------------------------------

local function refreshRack(rack: Rack)
	refreshPads(rack)
	if rack.Gui and rack.Gui.Enabled then
		refreshWindow(rack)
	end
end

-- something bought: the window pops, and the selection moves to the item that was just revealed
local function watchOwned(rack: Rack, attribute: string)
	local known = rack.Owned()
	player:GetAttributeChangedSignal(attribute):Connect(function()
		local now = rack.Owned()
		local bought: string? = nil
		for id in now do
			if not known[id] and rack.Index[id] then
				bought = id
			end
		end
		known = now
		refreshRack(rack)
		if bought and rack.Gui and rack.Gui.Enabled then
			Folk.pop(rack.Gui)
		end
	end)
end
watchOwned(toolRack, "ToolsOwned")
if not RACK_V2 then
	watchOwned(bagRack, "BagsOwned")
end
watchOwned(weaponRack, "WeaponsOwned")
player:GetAttributeChangedSignal("Weapon"):Connect(function()
	refreshRack(weaponRack)
end)
player:GetAttributeChangedSignal("Tool"):Connect(function()
	refreshRack(toolRack)
end)
if not RACK_V2 then
	player:GetAttributeChangedSignal("BagId"):Connect(function()
		refreshRack(bagRack)
	end)
end
player:GetAttributeChangedSignal("Gear"):Connect(function()
	refreshRack(toolRack)
	if not RACK_V2 then
		refreshRack(bagRack)
	end
	refreshRack(weaponRack)
end)
-- the VIP pass changes the prices shown (B, 2026-11-21)
player:GetAttributeChangedSignal("Pass_VIP"):Connect(function()
	for _, rack in racks do
		refreshRack(rack)
	end
end)
-- (A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades) and so does the General upgrade DISCOUNT
player:GetAttributeChangedSignal("Discount"):Connect(function()
	for _, rack in racks do
		refreshRack(rack)
	end
end)
player:GetAttributeChangedSignal("Tokens"):Connect(function()
	for _, rack in racks do
		if rack.Gui and rack.Gui.Enabled then
			refreshWindow(rack)
		end
	end
	for gui in labelCost do
		paintPrice(gui)
	end
end)
-- a press on a rack pad clicks at once, before the server's answer (Agent A, 2026-11-22: a dropped press was silent)
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player then
		return
	end
	for _, rack in racks do
		local folder = casino:FindFirstChild(rack.Folder)
		if folder and prompt:IsDescendantOf(folder) then
			Feedback.play("Click")
			return
		end
	end
end)
-- a refused purchase at a pad (the server's notice, kind "bad:tokens" / "bad:locked") shakes the label beside the player
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	local kind = player:GetAttribute("NoticeKind")
	if kind ~= "bad:tokens" and kind ~= "bad:locked" then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local best: BillboardGui? = nil
	local bestDistance = 14
	for _, gui in labels do
		local spot = gui.Adornee
		if gui.Enabled and spot and spot:IsA("Attachment") then
			local d = (spot.WorldPosition - root.Position).Magnitude
			if d < bestDistance then
				best, bestDistance = gui, d
			end
		end
	end
	if best then
		local part = best:FindFirstChild(if kind == "bad:tokens" then "Price" else "Note")
		if part and part:IsA("GuiObject") then
			Feedback.shake(part, 10)
		end
	end
end)
-- the crew's prices are set at the first PLAY
Economy.OnPrices(function()
	for _, rack in racks do
		refreshRack(rack)
	end
end)

-- pedestals stream in and out, and the server adds the display models after the pads: look again shortly after
for _, rack in racks do
	task.spawn(function()
		local folder = casino:WaitForChild(rack.Folder, 60)
		if not folder then
			return
		end
		local queued = false
		local function later()
			if queued then
				return
			end
			queued = true
			task.delay(0.2, function()
				queued = false
				refreshPads(rack)
			end)
		end
		folder.DescendantAdded:Connect(function(inst: Instance)
			if inst:IsA("Model") or inst:IsA("Attachment") then
				later()
			end
		end)
		refreshPads(rack)
	end)
end

-- the labels hide in the main menu and in cutscenes
local function syncMenu()
	local show = not inMenu()
	for _, gui in labels do
		gui.Enabled = show and gui.Adornee ~= nil
	end
	for _, lock in lockBoards do
		lock.Enabled = show and lock.Adornee ~= nil and lock:GetAttribute("On") == true
	end
end
player:GetAttributeChangedSignal("InMenu"):Connect(syncMenu)
player:GetAttributeChangedSignal("InCutscene"):Connect(syncMenu)

----------------------------------------------------------------------------------------------------
-- Zone title (user 2026-11-17): a small TOOLS / BAGS title at the top of the screen, only while the player stands at
-- that rack. It shows within ZONE_IN studs of one of the rack's pedestals and goes away past ZONE_OUT (the gap between
-- the two stops it flickering at the edge). It lives in the HUD's Top region (FolkStudUI.zoneTitle).
----------------------------------------------------------------------------------------------------

local ZONE_IN, ZONE_OUT = 12, 14
local STAT_IN, STAT_OUT = 16, 19
local ZONE_TITLE: { [string]: { Text: string, Color: Color3 } } = {
	Tool = { Text = "TOOLS", Color = Color3.fromRGB(47, 208, 255) },
	Bag = { Text = "BAGS", Color = Color3.fromRGB(255, 79, 210) },
	Weapon = { Text = "WEAPONS", Color = Color3.fromRGB(255, 74, 74) }, -- (B, 2026-11-21)
}
local zoneNow: string? = nil
local function setZone(kind: string?)
	-- (Agent A, 2026-11-23) the HUD's TOOLS / BAGS / WEAPONS pill is off: the wall plaques (RackDisplay) name the racks now
	if true then
		return
	end
	if kind == zoneNow then
		return
	end
	local hud = playerGui:FindFirstChild("HeistHud")
	local top = if hud then hud:FindFirstChild("Top") else nil
	if not top then
		return
	end
	zoneNow = kind
	local title = if kind then ZONE_TITLE[kind] else nil
	if title then
		Folk.setZoneTitle(top, title.Text, title.Color)
	else
		Folk.setZoneTitle(top, nil)
	end
end
local zoneAt = 0
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now < zoneAt then
		return
	end
	zoneAt = now + 0.15
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local best: string? = nil
	local bestDistance = math.huge
	if root and root:IsA("BasePart") and not inMenu() then
		local at = root.Position
		for kind, points in padPoints do
			for _, point in points do
				local d = Vector2.new(point.X - at.X, point.Z - at.Z).Magnitude
				if d < bestDistance then
					bestDistance = d
					best = kind
				end
			end
		end
	end
	if best and bestDistance <= (if best == zoneNow then ZONE_OUT else ZONE_IN) then
		setZone(best)
	else
		setZone(nil)
	end
	-- (Agent A, 2026-11-22, UI quality pass round 3, approved mockup) far away a label shows its name and its pill; its
	-- stat line comes in within STAT_IN studs and goes past STAT_OUT
	local at = if root and root:IsA("BasePart") then root.Position else nil
	for _, gui in labels do
		local spot = gui.Adornee
		local near = false
		if at and spot and spot:IsA("Attachment") then
			local d = (spot.WorldPosition - at).Magnitude
			near = d <= (if gui:GetAttribute("Far") == false then STAT_OUT else STAT_IN)
		end
		if gui:GetAttribute("Far") ~= not near then
			Folk.setRackNear(gui, near)
		end
	end
end)

-- while a window is open: its model turns, and it closes when the player walks away from the rack
local checkAt = 0
RunService.RenderStepped:Connect(function(dt: number)
	for _, rack in racks do
		local gui = rack.Gui
		if gui and gui.Enabled then
			local model = rack.Shown
			if model and model.Parent then
				model:PivotTo(CFrame.Angles(0, SPIN * dt, 0) * model:GetPivot())
			end
			local now = os.clock()
			if now >= checkAt then
				checkAt = now + 0.25
				local character = player.Character
				local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
				local folder = casino:FindFirstChild(rack.Folder)
				local near = false
				if root and root:IsA("BasePart") and folder then
					for _, pad in folder:GetChildren() do
						if pad:IsA("Model") and (pad:GetPivot().Position - root.Position).Magnitude <= LoopConfig.InteractRange then
							near = true
							break
						end
					end
				end
				if not near then
					close(rack)
				end
			end
		end
	end
end)
