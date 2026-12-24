--!strict
-- LobbyHud (Agent B, 2026-11-18): the 2D interface of the hideout lobby (required by MainMenu).
-- User 2026-11-18: "la gui della lobby è terribile ... utilizza lo stesso stile che sta in game" -> the screens are built
--   with the game's own kit (ReplicatedStorage/FolkStudUI, M.lobby) in Edit into StarterGui, disabled; this module only
--   binds and fills them. The first version drew its own dark panels (ServerStorage/B_Backups/LobbyHud_before_game_style_2026-11-18).
--   * WH_LobbyRail: SHOP and SETTINGS tiles (right, where the game's rail is). WH_LobbyStats: the gems (attribute Gems).
--     WH_LobbyTop: the title.
--   * The Black Market (2026-11-19, record B-2026-11-19-black-market-skill-tree; user: one window, two sections): two screens
--     with the same frame, standing in the same place, one per tab. A tab button (Action "tab", Offer = the screen) swaps
--     them in place: no pop, the blur stays.
--     - WH_LobbyShop, tab EQUIPMENT: the gem balance and six slots marked COMING SOON for the gear to come. Nothing is sold
--       yet. Opened by the SHOP rail tile and the stall's ProximityPrompt (attribute LobbyAction = "Shop").
--     - WH_LobbyTalents, tab SKILL TREE: the gem skill tree. Opened by the SKILLS rail tile; child module TalentsWindow paints
--       it and asks the server (Remotes.Talents).
--   * WH_LobbySettings: effects and music volume, graphics, reduce effects (Shared/Menu/MenuSettings). The SKIP INTRO row is
--     hidden since 2026-12-14 (no vault intro); StarterGui's template keeps it for GameSettings' RETURN TO LOBBY row.
--   * WH_LobbyRobux ("Robux Shop", 2026-11-19): one card per Shared/RobuxShopConfig item. COMING SOON until the server
--     sends a price ("Prices" on Remotes.RobuxShop); then the card's Buy button shows the price and asks the server
--     ("Buy", key), which opens Roblox's purchase prompt. An owned pass reads OWNED. It also opens from the boutique's
--     counter prompt (attribute LobbyAction = "Robux").
--     Since 2026-11-20 its prices, labels and Buy are bound by StarterPlayerScripts/RobuxShopClient for the whole visit
--     (it opens in the heist too, from the right block's SHOP tile); this module only opens and closes it here.
--     Layout by Agent A (2026-11-19, record A-2026-11-19-robux-shop-layout; FolkStudUI.robuxShop): one scrolling page
--     with side tabs, a featured offer (the first one the player does not own), passes, token and gem packs whose
--     "+N% MORE" / BEST VALUE labels are computed here from the live prices, and boosts.
--   * WH_LobbyHeist (2026-11-20, record B-2026-11-20-difficulty-maps; was WH_LobbyCrew, "How many players?"): the first
--     player on a pad plans the heist in one window: the map (CASINO; COMING SOON plates), the difficulty (NORMAL / HARD /
--     IMPOSSIBLE with what each changes; a locked one is dark with "WIN NORMAL TO UNLOCK"), 1..4 players, START. The
--     server sends Remotes.Lobby "Choose" (max crew, seconds when full, { Locked, Map, Difficulty, Cleared, Seconds }),
--     "ChooseCancel" and "Match" (map, difficulty: a heist is now running, so both are shown locked with a RUNNING tag and
--     only the players can change); START sends "SetSize" (players, map, difficulty). The server checks the unlocks again.
--     (B, 2026-11-27, save data v2) "Choose"'s info also has Last = the leader's saved last choice { Map, Difficulty, Size }
--     (LobbyService: only while still open to them): the first window of this visit starts from it, through the same
--     checks as the visit's own last pick (an open map, a difficulty unlocked, 1..max players).
-- LobbyHud.start() shows them and returns a handle; Close() hides them (MainMenu calls it when a pad sends the player in).

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MenuSettings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Menu"):WaitForChild("MenuSettings"))
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
-- shared cues (Agent A, 2026-11-22, feedback cues: every lobby action readable with the sound off)
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any

export type Handle = { Close: () -> () }

local LobbyHud = {}

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

function LobbyHud.start(): Handle
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local conns: { RBXScriptConnection } = {}
	local function screen(name: string): ScreenGui?
		local g = playerGui:WaitForChild(name, 5)
		return if g and g:IsA("ScreenGui") then g else nil
	end
	local rail, stats, top = screen("WH_LobbyRail"), screen("WH_LobbyStats"), screen("WH_LobbyTop")
	local shop, settings, crew = screen("WH_LobbyShop"), screen("WH_LobbySettings"), screen("WH_LobbyHeist")
	local robux = screen("WH_LobbyRobux")
	local talents = screen("WH_LobbyTalents")
	if not (rail and stats and top and shop and settings and crew and robux) then
		warn("LobbyHud: the lobby screens are missing from PlayerGui (StarterGui/WH_Lobby*)")
		return { Close = function() end }
	end
	local railGui, statsGui, topGui, shopGui, settingsGui, crewGui = rail :: ScreenGui, stats :: ScreenGui, top :: ScreenGui, shop :: ScreenGui, settings :: ScreenGui, crew :: ScreenGui
	local robuxGui = robux :: ScreenGui
	-- the windows the rail opens, one at a time
	local windows: { ScreenGui } = { shopGui, robuxGui, settingsGui }
	if talents then
		table.insert(windows, talents)
	else
		warn("LobbyHud: StarterGui/WH_LobbyTalents is missing: no SKILL TREE tab")
	end
	local lobbyRemote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Lobby") :: RemoteEvent
	local closed = false

	-- the Black Market's tabs: EQUIPMENT (WH_LobbyShop) and SKILL TREE (WH_LobbyTalents) share one frame in one place, so a
	-- tab swaps the two screens at once (no pop; the blur stays on)
	local tabScreens: { [string]: ScreenGui } = { WH_LobbyShop = shopGui }
	if talents then
		tabScreens.WH_LobbyTalents = talents
	end
	local function switchTo(name: any)
		local target = if typeof(name) == "string" then tabScreens[name] else nil
		if not target or target.Enabled or closed then
			return
		end
		for _, g in tabScreens do
			if g ~= target and g.Enabled then
				-- a close still running on it ends here (FolkStudUI.show counts its turns in ShowTurn)
				local turn = g:GetAttribute("ShowTurn")
				g:SetAttribute("ShowTurn", (if typeof(turn) == "number" then turn else 0) + 1)
				g.Enabled = false
			end
		end
		local pop = (target :: any).Root.Stage:FindFirstChild("Pop")
		if pop and pop:IsA("UIScale") then
			pop.Scale = 1
		end
		target.Enabled = true
		if Folk.selectFirst then
			task.delay(0.05, Folk.selectFirst, target)
		end
	end

	-- the kit's runtime: hover / press, fit to the screen, the tiles open and close the windows
	Folk.hudLive(railGui, { WH_LobbyShop = shopGui, WH_LobbyRobux = robuxGui, WH_LobbySettings = settingsGui, WH_LobbyTalents = talents })
	if talents then
		require(script:WaitForChild("TalentsWindow") :: ModuleScript).bind(talents, Folk, conns, function()
			return closed
		end, { tab = switchTo })
	end
	-- the Robux shop window is bound for the whole visit by StarterPlayerScripts/RobuxShopClient (Agent A, 2026-11-20): it
	-- opens in the heist too; here the rail tile and the counter prompt only open and close it
	Folk.live(statsGui)
	Folk.live(topGui)
	-- INVITE and the next gem unlock (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist -
	-- Video Tips", ideas 4 and 5):
	--   * the rail's INVITE tile (StarterGui WH_LobbyRail, lime, "+") opens Roblox's invite prompt; it and its shadow are
	--     hidden, and the rail shortened back, when this player cannot send invites (SocialService.CanSendGameInviteAsync);
	--   * under the lobby's gem counter: the cheapest thing the gems can open next (a skill level or a Black Market item)
	--     with "N / cost GEMS" and a thin bar, and the next difficulty to unlock ("HARD: WIN NORMAL TO UNLOCK").
	do
		local SocialService = game:GetService("SocialService")
		local TweenService = game:GetService("TweenService")
		local Shared = ReplicatedStorage:WaitForChild("Shared")
		local railStage = (railGui :: any).Root.Stage
		local tile = railStage:FindFirstChild("TileINVITE")
		local tileShadow = railStage:FindFirstChild("TileINVITEShadow")
		local railRoot = (railGui :: any).Root
		-- (Agent A, 2026-11-22, UI quality pass) the SHOP tile's "!" while the starter pack is not owned
		local robuxTile = railStage:FindFirstChild("TileROBUX")
		local shopBadge = robuxTile and robuxTile:FindFirstChild("Badge")
		local function paintBadge()
			if shopBadge and shopBadge:IsA("GuiObject") then
				shopBadge.Visible = player:GetAttribute("Pass_StarterPack") ~= true
			end
		end
		paintBadge()
		table.insert(conns, player:GetAttributeChangedSignal("Pass_StarterPack"):Connect(paintBadge))
		local function showInvite(on: boolean)
			if tile and tile:IsA("GuiObject") then
				tile.Visible = on
			end
			if tileShadow and tileShadow:IsA("GuiObject") then
				tileShadow.Visible = on
			end
			-- (B, 2026-12-15, record B-2026-12-15-classes) one tile more (CLASSES, slot 1 under SHOP; the gap before SETTINGS
			-- is 12 px): 732 with INVITE, 610 without (was 620 / 496), so a phone keeps 3 rows of 2
			-- (B, 2026-12-17, record B-2026-12-17-update1-gate) minus the root's CutHeight: the tiles that
			-- ServerScriptService/Update1Gate took out (the CLASSES tile while UPDATE 1 is not released)
			local cut = railRoot:GetAttribute("CutHeight")
			railRoot.Size = UDim2.fromOffset(railRoot.Size.X.Offset, (if on then 732 else 610) - (if typeof(cut) == "number" then cut else 0))
		end
		if tile and tile:IsA("GuiButton") then
			showInvite(false)
			task.spawn(function()
				local ok, can = pcall(function()
					return SocialService:CanSendGameInviteAsync(player)
				end)
				if ok and can == true and not closed then
					showInvite(true)
				end
			end)
			table.insert(conns, tile.Activated:Connect(function()
				task.spawn(function()
					pcall(function()
						local opts = Instance.new("ExperienceInviteOptions")
						opts.PromptMessage = "Help us burn the vault before Monday!"
						SocialService:PromptGameInvite(player, opts)
					end)
				end)
			end))
		end

		local TalentConfig = require(Shared:WaitForChild("TalentConfig")) :: any
		local GearConfigN = require(Shared:WaitForChild("GearConfig")) :: any
		local DifficultyConfigN = require(Shared:WaitForChild("DifficultyConfig")) :: any
		local statsRoot = (statsGui :: any).Root
		local FONT = Font.fromEnum(Enum.Font.FredokaOne)
		local CYAN = Color3.fromHex("7FE6FF")
		local function line(name: string, y: number, size: number, color: Color3): TextLabel
			local l = Instance.new("TextLabel")
			l.Name = name
			l.BackgroundTransparency = 1
			l.Position = UDim2.fromOffset(16, y)
			l.Size = UDim2.fromOffset(280, size + 6)
			l.FontFace = FONT
			l.TextSize = size
			l.TextColor3 = color
			l.TextXAlignment = Enum.TextXAlignment.Left
			l.Text = ""
			local s = Instance.new("UIStroke")
			s.Thickness = 2.2
			s.Color = Color3.new(0, 0, 0)
			s.LineJoinMode = Enum.LineJoinMode.Bevel
			s.Parent = l
			l.Parent = statsRoot
			return l
		end
		-- (2026-11-22, UI quality pass) on a dark plate under the gem plate, at the top right
		local nplate = Instance.new("Frame")
		nplate.Name = "NextPlate"
		nplate.Position = UDim2.fromOffset(0, 72)
		nplate.Size = UDim2.fromOffset(300, 104)
		nplate.BackgroundColor3 = Color3.fromHex("160628")
		nplate.BackgroundTransparency = 0.16
		nplate.BorderSizePixel = 0
		nplate.ZIndex = 0
		local npc = Instance.new("UICorner")
		npc.CornerRadius = UDim.new(0, 18)
		npc.Parent = nplate
		local nps = Instance.new("UIStroke")
		nps.Thickness = 3
		nps.Color = Color3.new(0, 0, 0)
		nps.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		nps.Parent = nplate
		nplate.Parent = statsRoot
		local nextName = line("NextUnlock", 82, 18, Color3.new(1, 1, 1))
		local nextValue = line("NextUnlockValue", 106, 16, CYAN)
		local track = Instance.new("Frame")
		track.Name = "NextUnlockBar"
		track.Position = UDim2.fromOffset(16, 130)
		track.Size = UDim2.fromOffset(268, 10)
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
		fill.BackgroundColor3 = CYAN
		fill.BorderSizePixel = 0
		local fc = Instance.new("UICorner")
		fc.CornerRadius = UDim.new(1, 0)
		fc.Parent = fill
		fill.Parent = track
		track.Parent = statsRoot
		local diffLine = line("NextDifficulty", 150, 16, Color3.fromHex("FFB020"))

		-- the cheapest next skill level (not blocked) or Black Market item not owned
		local nextIsGear = false
		local function nextUnlock(): (string?, number?)
			local levels: { [string]: number } = {}
			for id in TalentConfig.Nodes do
				local v = player:GetAttribute("Tal_" .. id)
				levels[id] = if typeof(v) == "number" then v else 0
			end
			local name: string?, cost: number? = nil, nil
			nextIsGear = false
			for id, node in TalentConfig.Nodes do
				local c = TalentConfig.NextCost(id, levels[id] or 0)
				if c and TalentConfig.Blocked(id, levels) == nil and (cost == nil or c < (cost :: number)) then
					name, cost = string.upper(node.Name), c
				end
			end
			local gearText = player:GetAttribute("Gear")
			local owned = if typeof(gearText) == "string" then string.split(gearText, ",") else {}
			for _, g in GearConfigN.Items do
				-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: a retired item (the ROYAL VAULT) is never the
				-- next unlock (GearConfig.IsRetired is false for everything when RackV2 is off)
				if GearConfigN.IsRetired and GearConfigN.IsRetired(g.Id) then
					continue
				end
				if not table.find(owned, g.Id) and typeof(g.Gems) == "number" and (cost == nil or g.Gems < (cost :: number)) then
					name, cost = g.Name, g.Gems
					nextIsGear = true
				end
			end
			return name, cost
		end
		local shown = -1
		local function refreshNext()
			local gems = player:GetAttribute("Gems")
			gems = if typeof(gems) == "number" then gems else 0
			local name, cost = nextUnlock()
			local on = name ~= nil and cost ~= nil
			nextName.Visible, nextValue.Visible, track.Visible = on, on, on
			if on then
				nextName.Text = "NEXT: " .. (name :: string)
				nextValue.Text = if gems >= (cost :: number)
					then (if nextIsGear then "READY: OPEN THE MARKET" else "READY: OPEN SKILLS")
					else string.format("%d / %d GEMS", math.floor(gems :: number), cost :: number)
				local fr = math.clamp((gems :: number) / math.max(1, cost :: number), 0, 1)
				if math.abs(fr - shown) > 0.002 then
					shown = fr
					TweenService:Create(fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(fr, 1) }):Play()
				end
			end
			-- the next difficulty of the open map (the Casino): "HARD: WIN NORMAL TO UNLOCK"
			local cleared = DifficultyConfigN.Parse(player:GetAttribute("HeistCleared"))
			local top = DifficultyConfigN.TopUnlocked(cleared[DifficultyConfigN.DefaultMap] or 0)
			local nextD = DifficultyConfigN.Difficulties[top + 1]
			diffLine.Visible = nextD ~= nil
			nplate.Visible = nextName.Visible or diffLine.Visible
			if nextD then
				diffLine.Text = string.format("%s: %s", nextD.Name, DifficultyConfigN.LockText(nextD.Index))
			end
		end
		for _, n in { "Gems", "Gear", "HeistCleared" } do
			table.insert(conns, player:GetAttributeChangedSignal(n):Connect(refreshNext))
		end
		table.insert(conns, player.AttributeChanged:Connect(function(n: string)
			if n:sub(1, 4) == "Tal_" then
				refreshNext()
			end
		end))
		refreshNext()
	end
	-- EQUIPMENT (2026-11-20, record B-2026-11-20-black-market-gear): one card per Shared/GearConfig item. BUY asks the server
	-- (Remotes.BlackMarket "Buy", id; Systems/GearSystem checks and saves); the player attribute Gear lists what is owned
	local gearRemote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("BlackMarket", 10) :: RemoteEvent?
	Folk.live(shopGui, {
		tab = switchTo,
		buygear = function(id: any)
			local r = gearRemote
			if r and typeof(id) == "string" and not closed then
				r:FireServer("Buy", id)
			end
		end,
	})
	do
		local Shared = ReplicatedStorage:WaitForChild("Shared")
		local GearConfig = require(Shared:WaitForChild("GearConfig")) :: any
		local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
		local WeaponConfig = require(Shared:WaitForChild("Weapons"):WaitForChild("WeaponConfig")) :: any
		local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
		local assets = ReplicatedStorage:WaitForChild("Assets")
		local stage = (shopGui :: any).Root.Stage
		local foot = stage:FindFirstChild("Foot")
		local footText = if foot then foot.Text else ""
		local footTurn = 0
		local function short(n: number): string
			return if n >= 1e6 then string.format("%.2fM", n / 1e6) elseif n >= 1e4 then string.format("%dK", math.floor(n / 1000 + 0.5)) else formatNumber(n)
		end
		local function tokenPrice(g: any): number?
			if g.Kind == "Tool" then
				local d = ToolConfig.ById[g.Id]
				return d and d.Cost
			elseif g.Kind == "Weapon" then
				local d = WeaponConfig.ById[g.Id]
				return d and d.Cost
			end
			for _, b in LoopConfig.Bags do
				if b.Id == g.Id then
					return b.Cost
				end
			end
			return nil
		end
		local previews: { { Model: Model, Rest: CFrame } } = {}
		local cards: { [string]: any } = {}
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user 2026-12-18: the bags are removed) RACK V2: a retired item (the
		-- ROYAL VAULT, Shared/GearConfig.Retired) has no card: it and its shadow are hidden and the other cards close up
		-- around the same centre, the same gap between them. Off: Retired is empty and nothing here runs. Once per window
		-- (the stage's RetiredLayout attribute: a second start() must not move the cards again).
		if GearConfig.Retired and next(GearConfig.Retired) ~= nil and stage:GetAttribute("RetiredLayout") ~= true then
			stage:SetAttribute("RetiredLayout", true)
			local slots: { GuiObject } = {}
			for _, card in stage:GetChildren() do
				if card:IsA("GuiObject") and typeof(card:GetAttribute("GearId")) == "string" then
					table.insert(slots, card)
				end
			end
			table.sort(slots, function(a: GuiObject, b: GuiObject): boolean
				return a.Position.X.Offset < b.Position.X.Offset
			end)
			if #slots >= 2 then
				local w = slots[1].Size.X.Offset
				local step = slots[2].Position.X.Offset - slots[1].Position.X.Offset
				local centre = (slots[1].Position.X.Offset + slots[#slots].Position.X.Offset + w) / 2
				local keep: { GuiObject } = {}
				for _, card in slots do
					local shadow = stage:FindFirstChild(card.Name .. "Shadow")
					if GearConfig.IsRetired(card:GetAttribute("GearId")) then
						card.Visible = false
						if shadow and shadow:IsA("GuiObject") then
							shadow.Visible = false
						end
					else
						table.insert(keep, card)
					end
				end
				local x0 = centre - (w + step * (#keep - 1)) / 2
				for i, card in keep do
					local dx = math.floor(x0 + step * (i - 1) + 0.5) - card.Position.X.Offset
					for _, o in { card, stage:FindFirstChild(card.Name .. "Shadow") } do
						if o and o:IsA("GuiObject") then
							o.Position = UDim2.new(o.Position.X.Scale, o.Position.X.Offset + dx, o.Position.Y.Scale, o.Position.Y.Offset)
						end
					end
				end
			end
		end
		for _, card in stage:GetChildren() do
			local id = card:GetAttribute("GearId")
			local g = if typeof(id) == "string" then GearConfig.ById[id] else nil
			if g and GearConfig.IsRetired and GearConfig.IsRetired(id) then
				g = nil -- (B, 2026-12-18) RACK V2: a retired item's card stays hidden, no preview, no BUY
			end
			if g then
				cards[id] = card
				local need = card:FindFirstChild("Need")
				local price = tokenPrice(g)
				if need then
					-- (2026-11-22, UI quality pass: one short line; 2026-11-23: without "IN HEIST:", so it is drawn bigger on a
					-- phone; the footer says the gear is bought in every heist)
					need.Text = "AFTER " .. string.upper(g.AfterName)
				end
				-- the 3D preview, turning slowly while the window is open
				local folder = assets:FindFirstChild(if g.Kind == "Tool" then "Tools" elseif g.Kind == "Bag" then "Bags" else "Weapons")
				local template = folder and folder:FindFirstChild(id)
				local vp = card:FindFirstChild("Preview")
				if template and template:IsA("Model") and vp and vp:IsA("ViewportFrame") then
					local m = template:Clone()
					for _, d in m:GetDescendants() do
						if d:IsA("BasePart") and d.Transparency >= 0.99 then
							d:Destroy() -- hidden effect meshes would only widen the frame
						end
					end
					m:PivotTo(CFrame.new())
					local cf, size = m:GetBoundingBox()
					m:PivotTo(CFrame.new(-cf.Position))
					m.Parent = vp
					local cam = Instance.new("Camera")
					cam.FieldOfView = 30
					local dist = size.Magnitude * 1.75
					cam.CFrame = CFrame.lookAt(Vector3.new(0.35, 0.3, -1).Unit * dist, Vector3.zero)
					cam.Parent = vp
					vp.CurrentCamera = cam
					table.insert(previews, { Model = m, Rest = m:GetPivot() })
				end
			end
		end
		local function refreshGear()
			local owned: { [string]: boolean } = {}
			local text = player:GetAttribute("Gear")
			if typeof(text) == "string" then
				for id in text:gmatch("[^,]+") do
					owned[id] = true
				end
			end
			local gemsAttr = player:GetAttribute("Gems")
			local gems = if typeof(gemsAttr) == "number" then gemsAttr else 0
			for id, card in cards do
				local g = GearConfig.ById[id]
				local buy, own = card:FindFirstChild("Buy"), card:FindFirstChild("Owned")
				if buy then
					buy.Visible = not owned[id]
					-- grey while the gems are short (the server still answers why)
					local face = buy:FindFirstChild("Face")
					local grad = face and face:FindFirstChildOfClass("UIGradient")
					local can = gems >= g.Gems
					buy.BackgroundColor3 = if can then Color3.fromHex("2B7410") else Color3.fromHex("4B475F")
					if grad then
						grad.Color = if can then ColorSequence.new(Color3.fromHex("A6F25A"), Color3.fromHex("58C21F")) else ColorSequence.new(Color3.fromHex("BCB9CC"), Color3.fromHex("8E8AA3"))
					end
				end
				if own then
					own.Visible = owned[id] == true
				end
			end
		end
		refreshGear()
		table.insert(conns, player:GetAttributeChangedSignal("Gear"):Connect(refreshGear))
		table.insert(conns, player:GetAttributeChangedSignal("Gems"):Connect(refreshGear))
		if gearRemote then
			table.insert(conns, (gearRemote :: RemoteEvent).OnClientEvent:Connect(function(kind: unknown, ok: unknown, text: unknown)
				if kind == "Result" and typeof(text) == "string" and foot then
					footTurn += 1
					local turn = footTurn
					foot.Text = text
					foot.TextColor3 = if ok == true then Color3.fromHex("8CFF00") else Color3.fromHex("FF6A6A")
					-- (Agent A, 2026-11-22) the answer also sounds and moves: a bright click, or the refusal and a shake
					if ok == true then
						Feedback.play("Good")
					else
						Feedback.refuse()
						Feedback.shake(foot, 8)
					end
					task.delay(3.5, function()
						if footTurn == turn then
							foot.Text = footText
							foot.TextColor3 = Color3.new(1, 1, 1)
						end
					end)
				end
			end))
		end
		table.insert(conns, game:GetService("RunService").RenderStepped:Connect(function()
			if not shopGui.Enabled then
				return
			end
			local t = os.clock()
			for i, p in previews do
				p.Model:PivotTo(CFrame.Angles(0, t * 0.7 + i, 0) * p.Rest)
			end
		end))
	end
	-- (Agent A, 2026-11-22) the effects volume is heard at its new level right after +/-
	local function previewVolume(key: any)
		if key == "EffectsVolume" then
			task.delay(0.06, function()
				Feedback.play("Good")
			end)
		end
	end
	Folk.live(settingsGui, {
		minus = function(key: any)
			MenuSettings.Set(key, MenuSettings.Get(key) - 1)
			previewVolume(key)
		end,
		plus = function(key: any)
			MenuSettings.Set(key, MenuSettings.Get(key) + 1)
			previewVolume(key)
		end,
		toggle = function(key: any)
			MenuSettings.Set(key, not MenuSettings.Get(key))
		end,
	})
	-- the pad's heist plan (WH_LobbyHeist): map, difficulty, players, START
	-- (Agent A, 2026-12-11, record A-2026-12-11-pad-create-game; user: "per lo start copi quest ui quando entri nel pad",
	-- mockups approved) the "Create Game" layout (FolkStudUI.heistPlan): MAX PLAYERS - n +, DIFFICULTY < name > (every
	-- difficulty can be looked at; a locked one shows its padlock and what to win, and PLAY turns grey LOCKED), PLAY (the
	-- old START, "SetSize"), HEIST RULES (what the shown difficulty changes), SAVES (the slots, only when they are on; the
	-- rules then shrink above them), MAPS (the Casino; the COMING SOON maps shake). The X asks the server to let the
	-- player off the pad ("LeavePad"): LobbyService holds everyone on a pad until they press it.
	local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig")) :: any
	local planStage = (crewGui :: any).Root.Stage
	local planWin: Instance = planStage:WaitForChild("Plan")
	local rulesTall: Instance? = planStage:FindFirstChild("Rules")
	local rulesSmall: Instance? = planStage:FindFirstChild("RulesSmall")
	local savesPanel: Instance? = planStage:FindFirstChild("Saves")
	local mapsPanel: Instance? = planStage:FindFirstChild("Maps")
	local plan = {
		Map = DifficultyConfig.DefaultMap, Diff = DifficultyConfig.DefaultDifficulty, Size = 1, Max = 4,
		Locked = false, LockedMap = DifficultyConfig.DefaultMap, LockedDiff = DifficultyConfig.DefaultDifficulty,
		Cleared = {} :: { [string]: number }, Until = 0, Full = 3,
	}
	-- (B, 2026-11-27, save data v2) the saved last choice was used (or the player already picked in this visit)
	local savedPadUsed = false
	-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety; mockups t1-t4 approved by the user) heist save slots:
	-- a slot that holds a heist takes its difficulty's colour and shows the % looted; picking it shows the saved map and
	-- difficulty, START becomes CONTINUE and DELETE SAVE shows (asked again in a small box). The server sends the slots with
	-- "Choose" (info.Saves) and again with "Saves"; START sends the slot as SetSize's 5th value. All of it stays hidden
	-- unless the server says the slots are on (Shared/SaveSlotConfig). (2026-12-11: in the SAVES window on the left)
	local slots = { On = false, Count = 3, Pick = 1, Picked = false, Asking = false, Data = {} :: { [string]: any } }
	local SLOT_LOOK: { [string]: { string } } = { -- the button's face (top, bottom) and its lip
		Empty = { "#7a4bb8", "#55309a", "#24103f" }, Normal = { "#a6f25a", "#58c21f", "#2b7410" },
		Hard = { "#ffb34a", "#ff7a12", "#8a3a00" }, Impossible = { "#ff7a6a", "#e3292b", "#6e0b0b" },
	}
	local LOOK_BLUE, LOOK_GREY, LOOK_LIME = { "#6fd0ff", "#2193ea", "#0d4c8a" }, { "#bcb9cc", "#8e8aa3", "#4b475f" }, { "#a6f25a", "#58c21f", "#2b7410" }
	local function setSlots(info: any, keepPick: boolean?)
		local s: any = if typeof(info) == "table" then info else {}
		slots.On = s.On == true and s.Ready == true
		slots.Count = if typeof(s.Count) == "number" then math.clamp(math.floor(s.Count), 1, 3) else 3
		slots.Data = if typeof(s.Slots) == "table" then s.Slots else {}
		slots.Asking = false
		if not keepPick or slots.Pick > slots.Count then
			-- the heist played last, else the first empty slot, else slot 1
			local best: number?, bestAt, empty: number? = nil, -1, nil
			for n = 1, slots.Count do
				local d = slots.Data[tostring(n)]
				if typeof(d) == "table" then
					local at = tonumber(d.At) or 0
					if d.Ok == true and at > bestAt then
						best, bestAt = n, at
					end
				elseif not empty then
					empty = n
				end
			end
			slots.Pick = best or empty or 1
		end
	end
	local function whenText(d: any): string
		local days = math.floor(math.max(0, os.time() - (tonumber(d.At) or os.time())) / 86400)
		return if days <= 0 then "TODAY" elseif days == 1 then "YESTERDAY" else tostring(days) .. " DAYS AGO"
	end
	local function shownPct(d: any): number
		-- (A, 2026-12-03, record A-2026-12-03-four-adjustments) the same LOOTED number as the heist HUD (Shared/LootedDisplay)
		return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LootedDisplay")).Percent(math.clamp(tonumber(d.Pct) or 0, 0, 100) / 100)
	end
	-- "43% LOOTED · 38 MIN · YESTERDAY"
	local function saveLine(d: any): string
		return string.format("%d%% LOOTED · %d MIN · %s", shownPct(d), math.floor((tonumber(d.Play) or 0) / 60), whenText(d))
	end
	local function hideCrew(silent: boolean?)
		-- (Agent A, 2026-11-22) it closes like the kit's windows (a short Back-In shrink and its sound) instead of
		-- vanishing; by hand, so a window still open keeps its blur (FolkStudUI.show(false) would clear it)
		if not crewGui.Enabled then
			return
		end
		local turn = (crewGui:GetAttribute("ShowTurn") or 0) + 1
		crewGui:SetAttribute("ShowTurn", turn)
		if not silent then
			Folk.cue("Close")
		end
		local pop = planStage:FindFirstChild("Pop")
		if pop and pop:IsA("UIScale") then
			local tw = game:GetService("TweenService"):Create(pop, TweenInfo.new(0.13, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0.8 })
			tw.Completed:Once(function()
				if crewGui:GetAttribute("ShowTurn") == turn then
					crewGui.Enabled = false
				end
			end)
			tw:Play()
		else
			crewGui.Enabled = false
		end
	end
	local starting = false -- (a double click on START sends it once)
	local leftByX = -math.huge -- (2026-12-11) when the X was pressed: the window's close says nothing more
	local function nameOf(map: string, diff: string): string
		local m, d = DifficultyConfig.MapById[map], DifficultyConfig.ById[diff]
		return (if m then m.Name else "CASINO") .. ", " .. (if d then d.Name else "NORMAL")
	end
	local function topFor(mapId: string): number
		return DifficultyConfig.TopUnlocked(plan.Cleared[mapId] or 0)
	end
	local function kid(parent: Instance?, name: string): any
		return if parent then parent:FindFirstChild(name) else nil
	end
	local function putText(o: Instance?, str: string, colour: Color3?)
		if o and (o:IsA("TextLabel") or o:IsA("TextButton")) then
			o.Text = str
			if colour then
				o.TextColor3 = colour
			end
		end
	end
	local function showGlow(parent: Instance?, name: string, on: boolean)
		local g = kid(parent, name)
		if g and g:IsA("GuiObject") then
			g.Visible = on
		end
	end
	local function setRest(b: Instance?, on: boolean)
		if b and b:IsA("GuiObject") then
			local rest = if on then 1.04 else 1
			if b:GetAttribute("PopRest") ~= rest then
				b:SetAttribute("PopRest", rest)
				local pop = b:FindFirstChild("Pop")
				if pop and pop:IsA("UIScale") then
					pop.Scale = rest
				end
			end
		end
	end
	-- a kit button's colours: its face's gradient (top, bottom) and its lip
	local function paintButton(b: Instance?, look: { string })
		if b and b:IsA("GuiObject") then
			b.BackgroundColor3 = Color3.fromHex(look[3])
			local face = b:FindFirstChild("Face")
			local g = face and face:FindFirstChildOfClass("UIGradient")
			if g then
				g.Color = ColorSequence.new(Color3.fromHex(look[1]), Color3.fromHex(look[2]))
			end
		end
	end
	-- what a difficulty changes, on the HEIST RULES rows (the old cards' three values and gold line)
	local function extraOf(d: any): string
		return if (d.ExtraLives or 0) > 0 and d.FreeBat then string.format("+%d LIFE + FREE BAT", d.ExtraLives)
			elseif (d.ExtraLives or 0) > 0 then string.format("+%d LIFE", d.ExtraLives)
			elseif d.FreeBat then "FREE BAT" else "THE HEIST AS IT IS"
	end
	local function fillRules(panel: Instance?, d: any)
		if not panel then
			return
		end
		putText(kid(kid(panel, "Rule1"), "Text"), string.format("PRICES X%g", d.Prices or 1))
		putText(kid(kid(panel, "Rule2"), "Text"), string.format("GUARDS X%g", d.Guards or 1))
		putText(kid(kid(panel, "Rule3"), "Text"), string.format("GEMS X%g", d.Gems or 1))
		putText(kid(kid(panel, "RuleExtra"), "Text"), extraOf(d))
	end
	local function paintPlan()
		local locked = plan.Locked
		-- (A, 2026-11-30, heist save slots) the picked slot holds a heist that can go on: its own map and difficulty show
		local slotsShown = slots.On and not locked
		local held: any = if slotsShown then slots.Data[tostring(slots.Pick)] else nil
		local saved = typeof(held) == "table" and held.Ok == true
		local stuck = typeof(held) == "table" and not saved -- a save that cannot go on: nothing starts over it
		local map = if locked then plan.LockedMap elseif saved then held.Map else plan.Map
		local diff = if locked then plan.LockedDiff elseif saved then held.Diff else plan.Diff
		local d = DifficultyConfig.ById[diff] or DifficultyConfig.ById[DifficultyConfig.DefaultDifficulty]
		local top = topFor(map)
		local closedDiff = not locked and not saved and d.Index > top
		-- MAPS: the gold ring on the map shown; RUNNING on it while a heist runs here
		for _, m in DifficultyConfig.Maps do
			if m.Open then
				local on = m.Id == map
				showGlow(mapsPanel, "GlowMap" .. m.Id, on)
				local tag = kid(kid(mapsPanel, "Map" .. m.Id), "Tag")
				if tag then
					tag.Visible = locked and on
				end
			end
		end
		-- MAX PLAYERS
		putText(kid(kid(planWin, "SizeValue"), "Label"), tostring(plan.Size))
		paintButton(kid(planWin, "SizeMinus"), if plan.Size > 1 then LOOK_BLUE else LOOK_GREY)
		paintButton(kid(planWin, "SizePlus"), if plan.Size < plan.Max then LOOK_BLUE else LOOK_GREY)
		-- DIFFICULTY: the name in its colour; a locked one grey with its padlock
		local dv = kid(planWin, "DiffValue")
		local dl, lk = kid(dv, "Label"), kid(dv, "Lock")
		putText(dl, d.Name, if closedDiff then Color3.fromHex("8E8AA3") else d.Color)
		if lk and lk:IsA("GuiObject") then
			lk.Visible = closedDiff
		end
		if dl and dl:IsA("GuiObject") then
			dl.Position = UDim2.fromOffset(if closedDiff then 122 else 106, dl.Position.Y.Offset)
			dl.Size = UDim2.fromOffset(if closedDiff then 158 else 190, dl.Size.Y.Offset)
		end
		local fixed = locked or saved
		paintButton(kid(planWin, "DiffPrev"), if fixed then LOOK_GREY else LOOK_BLUE)
		paintButton(kid(planWin, "DiffNext"), if fixed then LOOK_GREY else LOOK_BLUE)
		local note, noteCol = "", Color3.fromHex("FFB3A8")
		if locked then
			note, noteCol = "A HEIST IS RUNNING: YOUR CREW JOINS IT", Color3.fromHex("FFF1A8")
		elseif saved then
			note, noteCol = "THIS SAVE IS ON " .. d.Name, Color3.fromHex("FFF1A8")
		elseif stuck then
			note = "THIS SAVE CAN'T GO ON: DELETE IT"
		elseif closedDiff then
			note = DifficultyConfig.LockText(d.Index)
		elseif slotsShown then
			note, noteCol = string.format("SAVES ITSELF IN SLOT %d", slots.Pick), Color3.fromHex("D8C8FF")
		end
		putText(kid(planWin, "DiffNote"), note, noteCol)
		-- PLAY (CONTINUE for a save; grey LOCKED for a difficulty not won yet)
		local start = kid(planWin, "Start")
		local blocked = closedDiff or stuck
		local word = if closedDiff then "LOCKED" elseif saved then "CONTINUE" else "PLAY"
		for _, name in { "Label", "LabelDrop" } do
			putText(kid(start, name), word)
		end
		paintButton(start, if blocked then LOOK_GREY else LOOK_LIME)
		-- HEIST RULES (the tall window, or the short one above SAVES)
		if rulesTall and rulesTall:IsA("GuiObject") then
			rulesTall.Visible = not slotsShown
		end
		if rulesSmall and rulesSmall:IsA("GuiObject") then
			rulesSmall.Visible = slotsShown
		end
		if savesPanel and savesPanel:IsA("GuiObject") then
			savesPanel.Visible = slotsShown
		end
		fillRules(rulesTall, d)
		fillRules(rulesSmall, d)
		local nextD = DifficultyConfig.Difficulties[top + 1]
		local wonD = DifficultyConfig.Difficulties[top]
		putText(kid(rulesTall, "Foot"), if locked then "THE RUNNING HEIST'S RULES"
			elseif nextD and wonD then "WIN " .. wonD.Name .. " TO UNLOCK " .. nextD.Name
			else "EVERY DIFFICULTY IS OPEN")
		-- SAVES: SAVE 1-2-3, the picked one ringed in gold
		for n = 1, 3 do
			local b = kid(savesPanel, "Slot" .. n)
			local shown = slotsShown and n <= slots.Count
			local sd: any = if shown then slots.Data[tostring(n)] else nil
			local has = typeof(sd) == "table"
			if b and b:IsA("GuiObject") then
				b.Visible = shown
				paintButton(b, SLOT_LOOK[if has then (if SLOT_LOOK[sd.Diff] and sd.Diff ~= "Empty" then sd.Diff else "Normal") else "Empty"])
				local sdd = if has then DifficultyConfig.ById[sd.Diff] else nil
				putText(kid(b, "SlotName"), if has then string.format("SAVE %d · %s", n, if sdd then sdd.Name else "NORMAL") else "SAVE " .. n,
					if has then Color3.fromHex("FFF1A8") else Color3.fromHex("FFD84A"))
				putText(kid(b, "Line"), if has and sd.Ok == true then string.format("%d%% LOOTED", shownPct(sd)) elseif has then "CAN'T GO ON" else "EMPTY",
					if has then Color3.new(1, 1, 1) else Color3.fromHex("BDA9DF"))
				putText(kid(b, "Meta1"), if has then string.format("%d MIN", math.floor((tonumber(sd.Play) or 0) / 60)) else "")
				putText(kid(b, "Meta2"), if has then whenText(sd) else "")
			end
			showGlow(savesPanel, "GlowSlot" .. n, shown and n == slots.Pick)
			setRest(b, shown and n == slots.Pick)
		end
		local canDelete = slotsShown and typeof(held) == "table"
		local del = kid(savesPanel, "DeleteSave")
		if del and del:IsA("GuiObject") then
			del.Visible = canDelete
		end
		local ask = planStage:FindFirstChild("Confirm")
		if ask and ask:IsA("GuiObject") then
			local asking = slots.Asking and canDelete
			ask.Visible = asking
			local what = ask:FindFirstChild("What")
			if asking and what and what:IsA("TextLabel") then
				local dd = DifficultyConfig.ById[held.Diff]
				what.Text = string.format("SLOT %d · %s · %s", slots.Pick, if dd then dd.Name else "NORMAL", saveLine(held))
			end
		end
	end
	-- a refused press shakes its button and says no (Agent A, 2026-11-22: the press did nothing)
	local function refusedCard(action: string, id: any)
		for _, b in planStage:GetDescendants() do
			if b:IsA("GuiButton") and b:GetAttribute("Action") == action and b:GetAttribute("Offer") == id then
				Feedback.shake(b, 6)
				break
			end
		end
		Feedback.refuse()
	end
	local function heldSave(): any
		local h: any = if slots.On and not plan.Locked then slots.Data[tostring(slots.Pick)] else nil
		return if typeof(h) == "table" and h.Ok == true then h else nil
	end
	local function open(): boolean
		return crewGui.Enabled and not closed
	end
	Folk.live(crewGui, {
		map = function(id: any)
			if heldSave() then -- (A, 2026-11-30, heist save slots) a save keeps its own map
				refusedCard("map", id)
				return
			end
			if open() and not plan.Locked and DifficultyConfig.IsOpenMap(id) then
				savedPadUsed = true -- (B, 2026-11-27, save data v2)
				plan.Map = id
				paintPlan()
			elseif open() then
				refusedCard("map", id)
			end
		end,
		-- (2026-12-11) < and >: every difficulty in turn, locked ones too (they show what to win)
		diffStep = function(step: any)
			local dir = if step == -1 then -1 else 1
			if not open() then
				return
			end
			if plan.Locked or heldSave() then
				refusedCard("diffStep", step)
				return
			end
			local list = DifficultyConfig.Difficulties
			local cur = DifficultyConfig.ById[plan.Diff]
			local i = ((if cur then cur.Index else 1) - 1 + dir) % #list + 1
			savedPadUsed = true -- (B, 2026-11-27, save data v2)
			plan.Diff = list[i].Id
			paintPlan()
		end,
		-- (2026-12-11) - and +: 1..the pad's most
		size = function(step: any)
			if not open() then
				return
			end
			local v = plan.Size + (if step == -1 then -1 else 1)
			if v < 1 or v > plan.Max then
				refusedCard("size", step)
				return
			end
			savedPadUsed = true -- (B, 2026-11-27, save data v2)
			plan.Size = v
			paintPlan()
		end,
		start = function()
			if open() and not starting and not slots.Asking then
				local map = if plan.Locked then plan.LockedMap else plan.Map
				local diff = if plan.Locked then plan.LockedDiff else plan.Diff
				-- (A, 2026-11-30, heist save slots) the slot goes along; a slot that holds a heist continues it (the server uses the save's own map and difficulty)
				local useSlots = slots.On and not plan.Locked
				local held: any = if useSlots then slots.Data[tostring(slots.Pick)] else nil
				local goOn = typeof(held) == "table" and held.Ok == true
				if typeof(held) == "table" and not goOn then -- a save that cannot go on: nothing starts over it
					refusedCard("start", nil)
					return
				end
				local d = DifficultyConfig.ById[diff]
				if not plan.Locked and not goOn and (not d or d.Index > topFor(map)) then -- (2026-12-11) a difficulty not won yet
					refusedCard("start", nil)
					return
				end
				starting = true
				if goOn then
					map, diff = held.Map, held.Diff
				end
				lobbyRemote:FireServer("SetSize", plan.Size, map, diff, if useSlots then slots.Pick else nil)
				hideCrew(true) -- (the "HEIST SET" cue below is its sound)
				Feedback.tag((if goOn then "CONTINUING: " else "HEIST SET: ") .. nameOf(map, diff), Feedback.Colors.Good, "Good")
			end
		end,
		-- (2026-12-11) the X: off the pad (the server holds the player there until this)
		close = function()
			if not crewGui.Enabled then
				return
			end
			leftByX = os.clock()
			lobbyRemote:FireServer("LeavePad")
			hideCrew()
			Feedback.tag("YOU LEFT THE PAD", Feedback.Colors.Grey)
		end,
		-- (A, 2026-11-30, heist save slots)
		slot = function(n: any)
			local v = tonumber(n)
			if open() and slots.On and not plan.Locked and not slots.Asking and v and v >= 1 and v <= slots.Count then
				slots.Pick = math.floor(v)
				slots.Picked = true
				paintPlan()
			end
		end,
		delete = function()
			if open() and slots.On and not plan.Locked and typeof(slots.Data[tostring(slots.Pick)]) == "table" then
				slots.Asking = true
				paintPlan()
			end
		end,
		delno = function()
			if slots.Asking then
				slots.Asking = false
				paintPlan()
			end
		end,
		delyes = function()
			if open() and slots.Asking then
				slots.Asking = false
				lobbyRemote:FireServer("DeleteSave", slots.Pick)
				slots.Data[tostring(slots.Pick)] = nil -- shown at once; the server answers "Saves" with what is stored
				paintPlan()
			end
		end,
	})
	-- the time left to answer
	local timerLabel = planStage:FindFirstChild("Timer") and planStage.Timer:FindFirstChild("Label")
	local lastLeft = -1
	table.insert(conns, game:GetService("RunService").Heartbeat:Connect(function()
		if not crewGui.Enabled or not timerLabel then
			return
		end
		local left = math.max(0, math.ceil(plan.Until - os.clock()))
		if left ~= lastLeft then
			lastLeft = left
			timerLabel.Text = "AUTO START " .. tostring(left)
		end
	end))

	-- settings values
	local setStage = settingsGui:FindFirstChild("Root") and (settingsGui :: any).Root.Stage
	-- (A, 2026-12-14, record A-2026-12-14-remove-intro-scene; user OK on a before/after mockup) the vault intro is gone, so its
	-- SKIP INTRO row goes from the lobby's window: hidden, and the window one row (78 + a 12 gap) shorter. StarterGui's
	-- template keeps the row: GameSettings turns it into the heist's RETURN TO LOBBY row.
	do
		local skipRow = setStage and setStage:FindFirstChild("RowSkipIntro")
		if skipRow and skipRow:IsA("GuiObject") and skipRow.Visible then
			local STEP = 90
			skipRow.Visible = false
			local skipShadow = setStage:FindFirstChild("RowSkipIntroShadow")
			if skipShadow and skipShadow:IsA("GuiObject") then
				skipShadow.Visible = false
			end
			for _, n in { "Window", "WindowShadow" } do
				local f = setStage:FindFirstChild(n)
				if f and f:IsA("GuiObject") then
					f.Size -= UDim2.fromOffset(0, STEP)
				end
			end
			local setRoot = settingsGui:FindFirstChild("Root")
			if setRoot and setRoot:IsA("GuiObject") then
				setRoot.Size -= UDim2.fromOffset(0, STEP)
			end
			local needH = settingsGui:GetAttribute("NeedH")
			if typeof(needH) == "number" then
				settingsGui:SetAttribute("NeedH", needH - STEP) -- the kit fits the window to the screen again
			end
		end
	end
	local function refreshSettings()
		if not setStage then
			return
		end
		for _, key in { "EffectsVolume", "MusicVolume" } do
			local row = setStage:FindFirstChild("Row" .. key)
			local value = row and row:FindFirstChild("Value")
			if value and value:IsA("TextLabel") then
				value.Text = tostring(MenuSettings.Get(key :: any))
				Folk.setPips(row:FindFirstChild("Pips"), MenuSettings.Get(key :: any)) -- (2026-11-22) the pips of the kit window
			end
		end
		for _, key in { "ReduceEffects", "SkipIntro" } do
			local row = setStage:FindFirstChild("Row" .. key)
			local on, off = row and row:FindFirstChild("On"), row and row:FindFirstChild("Off")
			if on and off and on:IsA("GuiObject") and off:IsA("GuiObject") then
				local v = MenuSettings.Get(key :: any) == true
				on.Visible = v
				off.Visible = not v
			end
		end
	end
	refreshSettings()
	table.insert(conns, MenuSettings.Changed:Connect(refreshSettings))

	-- gems
	local function setText(gui: ScreenGui, path: { string }, text: string)
		local o: Instance? = gui
		for _, name in path do
			o = o and o:FindFirstChild(name)
		end
		if o and o:IsA("TextLabel") then
			o.Text = text
		end
	end
	local gemsBefore: number? = nil
	local function refreshGems()
		local v = player:GetAttribute("Gems")
		local text = formatNumber(if typeof(v) == "number" then v else 0)
		setText(statsGui, { "Root", "Stage", "Gems" }, text)
		setText(shopGui, { "Root", "Stage", "Balance", "Gems" }, text)
		-- (Agent A, 2026-11-22: gems changed silently) a "+N" / "-N" by the lobby's gem counter
		local now = if typeof(v) == "number" then v else 0
		local root = statsGui:FindFirstChild("Root")
		local stage = root and root:FindFirstChild("Stage")
		local label = stage and stage:FindFirstChild("Gems")
		if gemsBefore and now ~= gemsBefore and label and label:IsA("TextLabel") and statsGui.Enabled then
			local up = now > gemsBefore
			Feedback.float(label, (if up then "+" else "-") .. formatNumber(math.abs(now - gemsBefore)), if up then Feedback.Colors.Gem else Feedback.Colors.Bad, if up then -1 else 1)
		end
		gemsBefore = now
	end
	refreshGems()
	table.insert(conns, player:GetAttributeChangedSignal("Gems"):Connect(refreshGems))

	-- the stall's prompt opens the shop, the boutique's counter the Robux shop
	local windowFor = { Shop = shopGui, Robux = robuxGui }
	table.insert(conns, ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
		local target = windowFor[prompt:GetAttribute("LobbyAction") :: any]
		if who == player and target and not target.Enabled and not closed then
			for _, g in windows do
				if g ~= target and g.Enabled then
					Folk.show(g, false)
				end
			end
			Folk.show(target, true)
		end
	end))

	-- the pad's heist plan: the leader's window opens with the running match (if any) and the leader's unlocks
	table.insert(conns, lobbyRemote.OnClientEvent:Connect(function(kind: unknown, maxCrew: unknown, fullSeconds: unknown, info: unknown)
		if closed then
			return
		end
		if kind == "Choose" then
			plan.Max = if typeof(maxCrew) == "number" then math.clamp(maxCrew, 1, 4) else 4
			plan.Size = math.clamp(plan.Size, 1, plan.Max)
			plan.Full = if typeof(fullSeconds) == "number" then fullSeconds else 3
			local i = if typeof(info) == "table" then info :: any else {}
			plan.Cleared = if typeof(i.Cleared) == "table" then i.Cleared else DifficultyConfig.Parse(player:GetAttribute("HeistCleared"))
			plan.Locked = i.Locked == true
			if typeof(i.Map) == "string" then
				plan.LockedMap = i.Map
			end
			if typeof(i.Difficulty) == "string" then
				plan.LockedDiff = i.Difficulty
			end
			plan.Until = os.clock() + (if typeof(i.Seconds) == "number" then i.Seconds else 25)
			setSlots(i.Saves) -- (A, 2026-11-30, heist save slots) the leader's save slots, as stored
			-- (B, 2026-11-27, save data v2) the first window of this visit starts from the saved last choice (the checks below
			-- still apply); after that the visit's own last pick stays, as before
			local last = if not savedPadUsed and typeof(i.Last) == "table" then i.Last :: any else nil
			if last then
				savedPadUsed = true
				if typeof(last.Map) == "string" then
					plan.Map = last.Map
				end
				if typeof(last.Difficulty) == "string" then
					plan.Diff = last.Difficulty
				end
				if typeof(last.Size) == "number" and last.Size == last.Size then
					plan.Size = math.clamp(math.floor(last.Size), 1, plan.Max)
				end
			end
			-- the last pick of this visit stays, if it is still open
			if not DifficultyConfig.IsOpenMap(plan.Map) then
				plan.Map = DifficultyConfig.DefaultMap
			end
			local d = DifficultyConfig.ById[plan.Diff]
			if not d or d.Index > topFor(plan.Map) then
				plan.Diff = DifficultyConfig.DefaultDifficulty
			end
			lastLeft = -1
			starting = false
			paintPlan()
			for _, g in windows do
				if g.Enabled then
					Folk.show(g, false)
				end
			end
			-- a close still running must not shut the window that opens now (FolkStudUI.show checks ShowTurn)
			crewGui:SetAttribute("ShowTurn", (crewGui:GetAttribute("ShowTurn") or 0) + 1)
			if not crewGui.Enabled then
				Folk.cue("Open")
			end
			crewGui.Enabled = true
			Folk.pop(crewGui)
			if Folk.selectFirst then
				task.delay(0.08, Folk.selectFirst, crewGui)
			end
		elseif kind == "Saves" then -- (A, 2026-11-30, heist save slots) the slots again (after DELETE SAVE)
			setSlots(maxCrew, true)
			if crewGui.Enabled then
				paintPlan()
			end
		elseif kind == "ChooseCancel" then
			-- why the window closes (Agent A, 2026-11-22): the time ran out (defaults picked) or the leader stepped off
			if crewGui.Enabled then
				if os.clock() >= plan.Until - 0.6 then
					local map = if plan.Locked then plan.LockedMap else DifficultyConfig.DefaultMap
					local diff = if plan.Locked then plan.LockedDiff else DifficultyConfig.DefaultDifficulty
					-- (A, 2026-11-30, heist save slots) no answer: the heist played last goes on (the server's rule: HeistSave.Latest)
					local goOn: any, goAt = nil, -1
					if slots.On and not plan.Locked then
						for n = 1, slots.Count do
							local d: any = slots.Data[tostring(n)]
							local at = if typeof(d) == "table" then tonumber(d.At) or 0 else -1
							if typeof(d) == "table" and d.Ok == true and at > goAt then
								goOn, goAt = d, at
							end
						end
					end
					if goOn then
						Feedback.tag("AUTO CONTINUE: " .. nameOf(goOn.Map, goOn.Diff), Feedback.Colors.Gold, "Good")
					else
						Feedback.tag("AUTO START: " .. nameOf(map, diff), Feedback.Colors.Gold, "Good")
					end
				else
					-- only when the player really stepped off (a pad reset at a game over sends this too)
					task.delay(0.35, function()
						if os.clock() - leftByX > 2 and player:GetAttribute("PadName") == nil and player:GetAttribute("InLobby") == true then
							Feedback.tag("YOU LEFT THE PAD", Feedback.Colors.Grey)
						end
					end)
				end
			end
			hideCrew()
		elseif kind == "Match" then
			-- a crew just left: the heist is set; an open window shows it locked
			plan.Locked = true
			if typeof(maxCrew) == "string" then
				plan.LockedMap = maxCrew
			end
			if typeof(fullSeconds) == "string" then
				plan.LockedDiff = fullSeconds
			end
			if crewGui.Enabled then
				paintPlan()
				-- (Agent A, 2026-11-22) say why the choices just locked
				Feedback.tag("A HEIST IS RUNNING: " .. nameOf(plan.LockedMap, plan.LockedDiff), Feedback.Colors.Gold, "Click")
			end
		end
	end))

	railGui.Enabled = true
	statsGui.Enabled = true
	topGui.Enabled = true

	local handle = {} :: Handle
	function handle.Close()
		if closed then
			return
		end
		closed = true
		for _, c in conns do
			c:Disconnect()
		end
		for _, g in { railGui, statsGui, topGui, shopGui, settingsGui, crewGui, robuxGui } do
			g.Enabled = false
		end
		if talents then
			talents.Enabled = false
		end
		-- (B, 2026-12-15, record B-2026-12-15-classes) the CLASSES window closes with the lobby (a pad sends the player in):
		-- StarterPlayerScripts/ClassClient sees Enabled go off and gives back the camera, the HUD, the touch controls and movement
		local classesGui = playerGui:FindFirstChild("WH_LobbyClasses")
		if classesGui and classesGui:IsA("ScreenGui") then
			classesGui.Enabled = false
		end
		-- a window that was open leaves the kit's blur on: take it off
		local blur = Lighting:FindFirstChild("FolkStudBlur")
		if blur and blur:IsA("BlurEffect") then
			blur.Size = 0
		end
	end
	return handle
end

return LobbyHud
