--!strict
-- IntroCutscene (Agent A, 2026-11-18): plays the 30 s story cutscene when this player's crew enters the heist from a
-- lobby pad (user brief 2026-11-18; vault note "Weekend Heist - Intro Story Cutscene").
--   * When: MainMenu.enterHeist() calls the BindableFunction ReplicatedStorage.IntroCutsceneApi: "Prepare" under the
--     loading cover (true = a scene is ready, holding its first frame), "Go" once the cover can lift (this client tells
--     the server it is ready and the scene's clock starts; true = it runs), then "Play" (returns when the scene is over:
--     end, skip, error or timeout). After that MainMenu's play() takes the camera to the character as always.
--     (A, 2026-12-11, record A-2026-12-11-double-loading-trailer; user: "quando si entra in partita ce ancora il caricamento
--     quando inizia il trailer") "Prepare" used to send "Ready" itself, before MainMenu waited for the map's light under the
--     cover, so the scene's first seconds and its music ran behind the loading screen. "Go" sends it now.
--   * What it draws comes from the server's scene folder (ReplicatedStorage.IntroScenes, made by Systems/IntroCast):
--     the four seat models and StartAt. Every frame is a function of t = server time - StartAt, so the whole crew sees
--     the same thing and ends together. Who does what: Shared/Intro/IntroScene; poses: IntroRig; numbers: IntroConfig.
--   * Everything is local to this client: the actors are copies, the vault's west duct (bulkhead, grille, lamp) and the
--     burn machine are moved or lit here only, other players, enemies and loot are hidden here only. finish() puts it all back, on
--     every way out. No money, token, upgrade or server state changes.
--   * Skip: the SKIP button (or Space) sends this player's vote; the server ends the scene for the crew when more than
--     half have voted (IntroConfig.VotesNeeded).

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local introFolder = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Intro")
local Config = require(introFolder:WaitForChild("IntroConfig"))
local Rig = require(introFolder:WaitForChild("IntroRig"))
local Scene = require(introFolder:WaitForChild("IntroScene"))

local V = Vector3.new
local rad = math.rad
local TEXT: { [string]: string } = (Config.Text :: any)[Config.Language] or Config.Text.en
local BAR = 0.105 -- the black bars, as a share of the screen's height
local BIND = "WH_IntroCutscene"
local IS_STUDIO = RunService:IsStudio()

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

----------------------------------------------------------------------------------------------------
-- the screen: bars, subtitle, calendar card, title, skip, fade
----------------------------------------------------------------------------------------------------
local HEAVY = Font.fromEnum(Enum.Font.FredokaOne)
local BOLD = Font.fromEnum(Enum.Font.FredokaOne)

local gui = Instance.new("ScreenGui")
gui.Name = "WH_Intro" -- "WH_": MainMenu leaves it on while the player is still in the menu state
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 900
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local function frame(parent: Instance, name: string, color: Color3, size: UDim2, pos: UDim2, anchor: Vector2?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor or Vector2.zero
	f.Parent = parent
	return f
end
local function label(parent: Instance, name: string, text: string, font: Font, color: Color3, stroke: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.Text = text
	l.TextColor3 = color
	l.TextScaled = true
	l.Size = UDim2.fromScale(1, 1)
	l.Parent = parent
	if stroke > 0 then
		local s = Instance.new("UIStroke")
		s.Thickness = stroke
		s.Color = Color3.new(0, 0, 0)
		s.LineJoinMode = Enum.LineJoinMode.Bevel
		s.Parent = l
	end
	return l
end
local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(r, 0)
	c.Parent = parent
end
local function outline(parent: Instance, thickness: number, color: Color3?): UIStroke
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color or Color3.new(0, 0, 0)
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end
local function scaleOf(parent: Instance): UIScale
	local s = Instance.new("UIScale")
	s.Parent = parent
	return s
end

local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local barTop = frame(gui, "BarTop", BLACK, UDim2.fromScale(1, BAR), UDim2.fromScale(0, 0))
local barBottom = frame(gui, "BarBottom", BLACK, UDim2.fromScale(1, BAR), UDim2.fromScale(0, 1 - BAR))
-- (B, 2026-12-19, phone UI) the letterbox bars reach the screen's edges: they go in their own gui that ignores every inset
-- (ScreenInsets None: a phone's notch side and Roblox's top bar), on and off with WH_Intro and just under it (the subtitle
-- and SKIP sit on them); the subtitle, the card and SKIP stay in WH_Intro's safe area. A PC's screen has no insets there.
local barGui = Instance.new("ScreenGui") -- (B, 2026-12-19, phone UI)
barGui.Name = "WH_IntroBars" -- "WH_": MainMenu leaves it on, like WH_Intro
barGui.ScreenInsets = Enum.ScreenInsets.None
barGui.ResetOnSpawn = false
barGui.DisplayOrder = gui.DisplayOrder - 1
barGui.Enabled = gui.Enabled
barGui.Parent = gui.Parent
barTop.Parent = barGui
barBottom.Parent = barGui
gui:GetPropertyChangedSignal("Enabled"):Connect(function() -- (B, 2026-12-19, phone UI)
	barGui.Enabled = gui.Enabled
end)

-- subtitle: inside the bottom bar, so it never covers a face or an action
local subHolder = frame(gui, "Subtitle", BLACK, UDim2.fromScale(0.9, BAR * 0.6), UDim2.fromScale(0.5, 1 - BAR / 2), Vector2.new(0.5, 0.5))
subHolder.BackgroundTransparency = 1
local subText = label(subHolder, "Text", "", BOLD, WHITE, 3) -- UI pass 2026-11-22: caps, white, stroke 3
local subLimit = Instance.new("UITextSizeConstraint")
subLimit.MaxTextSize = 44
subLimit.MinTextSize = 10
subLimit.Parent = subText

-- the calendar card: SAT, SUN, MON with the police light on MON
local card = frame(gui, "Calendar", BLACK, UDim2.fromScale(0.44, 0.24), UDim2.fromScale(0.5, BAR + 0.03), Vector2.new(0.5, 0))
card.BackgroundTransparency = 1
card.Visible = false
local cardRatio = Instance.new("UIAspectRatioConstraint")
cardRatio.AspectRatio = 3.1
cardRatio.Parent = card
type Tile = { Frame: Frame, Scale: UIScale, Stroke: UIStroke, LightA: Frame?, LightB: Frame? }
local tiles: { Tile } = {}
for i, day in { TEXT.Sat, TEXT.Sun, TEXT.Mon } do
	local police = i == 3
	local f = frame(card, "Day" .. i, if police then Color3.fromRGB(255, 78, 84) else WHITE, UDim2.fromScale(0.3, 1), UDim2.fromScale(0.165 + (i - 1) * 0.335, 0.5), Vector2.new(0.5, 0.5))
	corner(f, 0.12)
	local st = outline(f, 4)
	local head = frame(f, "Head", if police then Color3.fromRGB(150, 20, 34) else Color3.fromRGB(126, 62, 214), UDim2.fromScale(1, 0.26), UDim2.fromScale(0, 0))
	corner(head, 0.3)
	local dayHolder = frame(f, "DayHolder", WHITE, UDim2.fromScale(0.86, 0.44), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	dayHolder.BackgroundTransparency = 1
	label(dayHolder, "Day", day, HEAVY, if police then WHITE else Color3.fromRGB(34, 26, 52), if police then 3 else 0)
	local noteHolder = frame(f, "NoteHolder", WHITE, UDim2.fromScale(0.84, 0.19), UDim2.fromScale(0.5, 0.85), Vector2.new(0.5, 0.5))
	noteHolder.BackgroundTransparency = 1
	local tile: Tile = { Frame = f, Scale = scaleOf(f), Stroke = st }
	if i == 1 then
		label(noteHolder, "Note", TEXT.Today, BOLD, Color3.fromRGB(126, 62, 214), 0)
	elseif police then
		label(noteHolder, "Note", TEXT.Police, HEAVY, WHITE, 2)
		tile.LightA = frame(head, "LightA", Color3.fromRGB(70, 130, 255), UDim2.fromScale(0.16, 0.62), UDim2.fromScale(0.36, 0.5), Vector2.new(0.5, 0.5))
		tile.LightB = frame(head, "LightB", Color3.fromRGB(255, 60, 60), UDim2.fromScale(0.16, 0.62), UDim2.fromScale(0.64, 0.5), Vector2.new(0.5, 0.5))
		corner(tile.LightA :: Frame, 0.5)
		corner(tile.LightB :: Frame, 0.5)
	end
	tiles[i] = tile
end

-- the title: over the crew's heads in the last shot
local titleHolder = frame(gui, "Title", BLACK, UDim2.fromScale(0.9, 0.3), UDim2.fromScale(0.5, BAR + 0.015), Vector2.new(0.5, 0))
titleHolder.BackgroundTransparency = 1
titleHolder.Visible = false
local titleScale = scaleOf(titleHolder)
local goal1Holder = frame(titleHolder, "Goal1", BLACK, UDim2.fromScale(1, 0.3), UDim2.fromScale(0.5, 0), Vector2.new(0.5, 0))
goal1Holder.BackgroundTransparency = 1
label(goal1Holder, "Text", TEXT.Goal1, HEAVY, WHITE, 3.7)
local goal2Holder = frame(titleHolder, "Goal2", BLACK, UDim2.fromScale(1, 0.42), UDim2.fromScale(0.5, 0.3), Vector2.new(0.5, 0))
goal2Holder.BackgroundTransparency = 1
local goal2 = label(goal2Holder, "Text", TEXT.Goal2, HEAVY, WHITE, 3.7)
local goal2Grad = Instance.new("UIGradient")
goal2Grad.Color = ColorSequence.new(Color3.fromRGB(255, 226, 60), Color3.fromRGB(255, 122, 20))
goal2Grad.Rotation = 90
goal2Grad.Parent = goal2
local verbsHolder = frame(titleHolder, "Verbs", BLACK, UDim2.fromScale(0.7, 0.2), UDim2.fromScale(0.5, 0.77), Vector2.new(0.5, 0))
verbsHolder.BackgroundTransparency = 1
verbsHolder.Visible = false
local verbsScale = scaleOf(verbsHolder)
-- UI pass 2026-11-22: ALL CAPS words, each with its UiIcons icon, and an arrow slot between them (UiIcons "arrow", hidden while nil)
do
	local uiIcons = ReplicatedStorage:FindFirstChild("UiIcons")
	local function iconImage(name: string): string?
		local v = if uiIcons then uiIcons:GetAttribute(name) else nil
		return if typeof(v) == "string" and v ~= "" then v else nil
	end
	local verbIcons = { "cash2", "fire", "upgrade" }
	local words: { string } = {}
	for w in string.gmatch(TEXT.Verbs, "[^\u{2022}]+") do
		local t = (w:gsub("^%s+", ""))
		t = (t:gsub("%s+$", ""))
		if t ~= "" then
			table.insert(words, string.upper(t))
		end
	end
	local n = #words
	local function centre(i: number): number
		return 0.5 + (i - (n + 1) / 2) * 0.335
	end
	for i, word in words do
		local item = frame(verbsHolder, "Verb" .. i, BLACK, UDim2.fromScale(0.3, 1), UDim2.fromScale(centre(i), 0.5), Vector2.new(0.5, 0.5))
		item.BackgroundTransparency = 1
		local img = Instance.new("ImageLabel")
		img.Name = "Icon"
		img.BackgroundTransparency = 1
		img.AnchorPoint = Vector2.new(0, 0.5)
		img.Position = UDim2.fromScale(0.02, 0.5)
		img.Size = UDim2.fromScale(0.2, 0.9)
		local ratio = Instance.new("UIAspectRatioConstraint")
		ratio.DominantAxis = Enum.DominantAxis.Height
		ratio.Parent = img
		local id = iconImage(verbIcons[i] or "")
		img.Image = id or ""
		img.Visible = id ~= nil
		img.Parent = item
		local txt = label(item, "Text", word, HEAVY, Color3.fromRGB(120, 255, 80), 3)
		txt.AnchorPoint = Vector2.new(0, 0.5)
		txt.Position = UDim2.fromScale(0.24, 0.5)
		txt.Size = UDim2.fromScale(0.76, 0.8)
		txt.TextXAlignment = Enum.TextXAlignment.Left
		-- 2026-12-07 (B): icon + word are one group centred in the slot (BURN sat left of the screen centre).
		-- The word box shrinks to the word's own aspect inside the same max box, so the text size is unchanged.
		-- If the measure fails, the left-aligned layout above stays.
		local okSize, wordSize = pcall(function()
			return TextService:GetTextSize(word, 100, Enum.Font.FredokaOne, Vector2.new(100000, 100000))
		end)
		if okSize and typeof(wordSize) == "Vector2" and wordSize.X > 0 and wordSize.Y > 0 then
			local fit = Instance.new("UIAspectRatioConstraint")
			fit.AspectRatio = wordSize.X / wordSize.Y * 1.02
			fit.AspectType = Enum.AspectType.FitWithinMaxSize
			fit.Parent = txt
			txt.TextXAlignment = Enum.TextXAlignment.Center
			img.AnchorPoint = Vector2.zero
			txt.AnchorPoint = Vector2.zero
			img.LayoutOrder = 1
			txt.LayoutOrder = 2
			local row = Instance.new("UIListLayout")
			row.FillDirection = Enum.FillDirection.Horizontal
			row.HorizontalAlignment = Enum.HorizontalAlignment.Center
			row.VerticalAlignment = Enum.VerticalAlignment.Center
			row.SortOrder = Enum.SortOrder.LayoutOrder
			row.Padding = UDim.new(0.05, 0)
			row.Parent = item
		end
		if i < n then
			local arrow = Instance.new("ImageLabel")
			arrow.Name = "Arrow" .. i
			arrow.BackgroundTransparency = 1
			arrow.AnchorPoint = Vector2.new(0.5, 0.5)
			arrow.Position = UDim2.fromScale((centre(i) + centre(i + 1)) / 2, 0.5)
			arrow.Size = UDim2.fromScale(0.05, 0.7)
			local ar = Instance.new("UIAspectRatioConstraint")
			ar.DominantAxis = Enum.DominantAxis.Height
			ar.Parent = arrow
			local aid = iconImage("arrow")
			arrow.Image = aid or ""
			arrow.Visible = aid ~= nil
			arrow.Parent = verbsHolder
		end
	end
	-- 2026-12-07 (B): each arrow sits halfway between the edges of its two words, so the gaps on both sides match.
	-- Only for slots whose icon + word group is centred (it has a UIListLayout).
	local function groupWidth(item: Instance): number?
		local row = item:FindFirstChildOfClass("UIListLayout")
		local icon = item:FindFirstChild("Icon")
		local txt = item:FindFirstChild("Text")
		if not row or not item:IsA("GuiObject") or not txt or not txt:IsA("GuiObject") then
			return nil
		end
		local w = txt.AbsoluteSize.X
		if icon and icon:IsA("GuiObject") and icon.Visible then
			w += icon.AbsoluteSize.X + row.Padding.Scale * item.AbsoluteSize.X + row.Padding.Offset
		end
		return w
	end
	local function placeArrows()
		local holderW = verbsHolder.AbsoluteSize.X
		if holderW <= 0 then
			return
		end
		for i = 1, n - 1 do
			local arrow = verbsHolder:FindFirstChild("Arrow" .. i)
			local a = verbsHolder:FindFirstChild("Verb" .. i)
			local b = verbsHolder:FindFirstChild("Verb" .. (i + 1))
			local wa = if a then groupWidth(a) else nil
			local wb = if b then groupWidth(b) else nil
			if arrow and arrow:IsA("GuiObject") and wa and wb then
				local rightEdge = centre(i) + wa / 2 / holderW
				local leftEdge = centre(i + 1) - wb / 2 / holderW
				arrow.Position = UDim2.fromScale((rightEdge + leftEdge) / 2, 0.5)
			end
		end
	end
	verbsHolder:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeArrows)
	for i = 1, n do
		local item = verbsHolder:FindFirstChild("Verb" .. i)
		local txt = item and item:FindFirstChild("Text")
		if txt and txt:IsA("GuiObject") then
			txt:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeArrows)
		end
	end
	placeArrows()
end

-- skip: in the top bar, away from the subtitle
local skip = Instance.new("TextButton")
skip.Name = "Skip"
-- UI pass 2026-11-22: the kit's button (dark plum gradient, black stroke 4, corner 11, 5 px lip), inset 12 px from the right
local SKIP_PLUM = ColorSequence.new(Color3.fromHex("5B2A95"), Color3.fromHex("45207A"))
local SKIP_LIME = ColorSequence.new(Color3.fromHex("A6F25A"), Color3.fromHex("58C21F"))
local skipLip = frame(gui, "SkipLip", Color3.fromHex("1B0A38"), UDim2.fromScale(0.13, BAR * 0.66), UDim2.new(1, -12, BAR / 2, 5), Vector2.new(1, 0.5))
skipLip.Visible = false
skipLip.ZIndex = 1
corner(skipLip, 0) ;(skipLip:FindFirstChildOfClass("UICorner") :: UICorner).CornerRadius = UDim.new(0, 11)
outline(skipLip, 4)
local skipLipLimit = Instance.new("UISizeConstraint")
skipLipLimit.MinSize = Vector2.new(110, 44)
skipLipLimit.Parent = skipLip
skip.AutoButtonColor = true
skip.BackgroundColor3 = WHITE
skip.Text = ""
skip.AnchorPoint = Vector2.new(1, 0.5)
skip.Position = UDim2.new(1, -12, BAR / 2, 0)
skip.Size = UDim2.fromScale(0.13, BAR * 0.66)
skip.Visible = false
skip.ZIndex = 2
skip.Parent = gui
corner(skip, 0)
;(skip:FindFirstChildOfClass("UICorner") :: UICorner).CornerRadius = UDim.new(0, 11)
local skipGrad = Instance.new("UIGradient")
skipGrad.Color = SKIP_PLUM
skipGrad.Rotation = 90
skipGrad.Parent = skip
local skipStroke = outline(skip, 4)
local skipLimit = Instance.new("UISizeConstraint")
skipLimit.MinSize = Vector2.new(110, 44) -- a full tap target on a phone (Agent A, 2026-11-19; was 92 x 34)
skipLimit.Parent = skip
local skipHolder = frame(skip, "Holder", WHITE, UDim2.fromScale(0.86, 0.66), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
skipHolder.BackgroundTransparency = 1
local skipText = label(skipHolder, "Text", TEXT.Skip, HEAVY, WHITE, 3)
skipHolder.ZIndex = 3 -- (2026-11-22) above the button on a Global screen
skipText.ZIndex = 4

-- UI pass 2026-11-22: the four emoji over the robbers' heads are gone (approved mockup 10); the table stays empty so the loops below do nothing
local emotes: { TextLabel } = {}

local fade = frame(gui, "Fade", BLACK, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0))
fade.BackgroundTransparency = 1
fade.ZIndex = 20

----------------------------------------------------------------------------------------------------
-- one run of the scene
----------------------------------------------------------------------------------------------------
type Run = {
	Folder: Folder,
	StartAt: number,
	Fx: Folder,
	Actors: { [number]: Rig.Actor },
	Tracks: { Scene.Track },
	Ground: { [number]: number },
	Floor: RaycastParams,
	Undo: { () -> () },
	Sounds: { [string]: Sound },
	W: { [string]: any }, -- handles of the world things this scene moves
	Shot: string,
	LastT: number,
	BeganAt: number,
	Ended: boolean,
	Voted: boolean,
	VoteAt: number,
	HideAt: number,
	Holding: boolean, -- (A, 2026-12-11) prepared, the first frame held: the clock starts at "Go"
	-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue) the cut the server picked (nil = the full scene), its length and
	-- last fade, the segment on screen, the moment of a solo SKIP (0 = none)
	Cut: any?,
	Length: number,
	FadeOut: number,
	Seg: number,
	SoloSkip: number,
}
local current: Run? = nil
local played: { [Instance]: boolean } = {}
local camera = workspace.CurrentCamera :: Camera

local function myScene(): Folder?
	local root = ReplicatedStorage:FindFirstChild("IntroScenes")
	if not root then
		return nil
	end
	local me = tostring(player.UserId)
	for _, f in root:GetChildren() do
		if f:IsA("Folder") and not played[f] then
			local crew = f:GetAttribute("Crew")
			if typeof(crew) == "string" and table.find(crew:split(","), me) then
				local at = f:GetAttribute("StartAt")
				local len = f:GetAttribute("Length") -- (A, 2026-12-16) the cut's length, set at the start
				if typeof(at) ~= "number" or at <= 0 or serverNow() < at + (if typeof(len) == "number" then len else Config.Length) - 3 then
					return f
				end
			end
		end
	end
	return nil
end

-- (A, 2026-12-15, record A-2026-12-14-match-scene-light; user: "quasi istantanea la transizione dalla fine del timer del pad
-- in lobby fino alla vista della cutscene iniziale") this client's scene: its cast's avatars start loading as soon as the
-- server has made them (the folder's Ready), while the loading screens are still up, so "Prepare" finds them in
do
	local warmed: { [Instance]: boolean } = {}
	local function warm(f: Instance)
		if warmed[f] or not f:IsA("Folder") then
			return
		end
		local crew = f:GetAttribute("Crew")
		if not (typeof(crew) == "string" and table.find(crew:split(","), tostring(player.UserId))) then
			return
		end
		local function now()
			if warmed[f] or f:GetAttribute("Ready") ~= true then
				return
			end
			warmed[f] = true
			task.spawn(function()
				pcall(function()
					ContentProvider:PreloadAsync({ f })
				end)
			end)
		end
		now()
		f:GetAttributeChangedSignal("Ready"):Connect(now)
	end
	task.spawn(function()
		local scenesRoot = ReplicatedStorage:WaitForChild("IntroScenes", 60)
		if scenesRoot then
			for _, f in scenesRoot:GetChildren() do
				warm(f)
			end
			scenesRoot.ChildAdded:Connect(warm)
		end
	end)
end

-- ===== hiding everybody else (players, enemies, loot) on this client =====
local hiddenParts: { [Instance]: boolean } = {}
local hiddenOff: { [Instance]: boolean } = {}
local hiddenNames: { [Humanoid]: Enum.HumanoidDisplayDistanceType } = {}
local function hideTree(root: Instance)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			if (d :: any).LocalTransparencyModifier ~= 1 then
				(d :: any).LocalTransparencyModifier = 1
			end
			hiddenParts[d] = true
		elseif d:IsA("BillboardGui") or d:IsA("Highlight") or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Trail") or d:IsA("Light") then
			if (d :: any).Enabled then
				(d :: any).Enabled = false
				hiddenOff[d] = true
			end
		elseif d:IsA("Humanoid") then
			if d.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
				hiddenNames[d] = d.DisplayDistanceType
				d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			end
		end
	end
end
local function hidePass()
	for _, pl in Players:GetPlayers() do
		if pl.Character then
			hideTree(pl.Character)
		end
	end
	for _, n in { "WH_Enemies", "WH_LootPiles" } do
		local f = workspace:FindFirstChild(n)
		if f then
			hideTree(f)
		end
	end
end
local function showAll()
	for d in hiddenParts do
		if d.Parent then
			(d :: any).LocalTransparencyModifier = 0
		end
	end
	for d in hiddenOff do
		if d.Parent then
			(d :: any).Enabled = true
		end
	end
	for h, was in hiddenNames do
		if h.Parent then
			h.DisplayDistanceType = was
		end
	end
	table.clear(hiddenParts)
	table.clear(hiddenOff)
	table.clear(hiddenNames)
end

-- ===== building a run =====
local function child(root: Instance?, ...: string): Instance?
	local at = root
	for _, name in { ... } do
		if not at then
			return nil
		end
		at = at:FindFirstChild(name)
	end
	return at
end

local function build(folder: Folder): Run
	local fx = Instance.new("Folder")
	fx.Name = "WH_IntroFx"
	fx.Parent = workspace
	local casino = workspace:FindFirstChild("Casino")
	local map = child(casino, "Map")
	local r: Run = {
		Folder = folder, StartAt = 0, Fx = fx, Actors = {}, Tracks = {}, Ground = {}, Floor = RaycastParams.new(), Undo = {}, Sounds = {}, W = {},
		Shot = "", LastT = -1, BeganAt = os.clock(), Ended = false, Voted = false, VoteAt = 0, HideAt = 0,
		Holding = false, Cut = nil, Length = Config.Length, FadeOut = Config.FadeOut, Seg = 0, SoloSkip = 0,
	}
	local W = r.W

	-- the floors the actors stand on
	local floors: { Instance } = {}
	local function floor(p: Instance?)
		if p then
			table.insert(floors, p)
		end
	end
	floor(child(map, "Floors"))
	floor(child(map, "MoneyBurn", "Dais"))
	floor(child(map, "MoneyBurn", "DaisTrim"))
	floor(workspace:FindFirstChildWhichIsA("SpawnLocation"))
	r.Floor.FilterType = Enum.RaycastFilterType.Include
	r.Floor.FilterDescendantsInstances = floors

	-- the crew: the server's seat models, or a default robber when one is missing here
	local defaults = child(ReplicatedStorage, "Assets", "Intro")
	for seat = 1, Config.Seats do
		local src = folder:FindFirstChild("Seat" .. seat)
		local actor = if src and src:IsA("Model") then Rig.build(src, fx, Config.Cast.MaxAccessory) else nil
		if not actor and defaults then
			local d = defaults:FindFirstChild("Robber" .. seat)
			if d and d:IsA("Model") then
				actor = Rig.build(d, fx, nil)
			end
		end
		if actor then
			actor.Model.Name = "Actor" .. seat
			r.Actors[seat] = actor
		end
	end

	-- where the game starts: the real characters' places (seat i = the crew's i-th player), else the spawn's slots.
	-- (B, 2026-12-01, record B-2026-12-01-trailer-v2-intro-crew-fix) a seat without a player takes its spawn slot only
	-- when that slot is free (3 studs from every crew character and every place already given), else the first free
	-- one of two rows: a solo player spawns on slot 2, and the muscle used to end the scene standing inside him.
	local slots: { Vector3 } = {}
	local crew = (folder:GetAttribute("Crew") :: string):split(",")
	local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation")
	local base = if spawn then spawn.CFrame else CFrame.new(0, 1, 46)
	local function slotAt(k: number): Vector3
		local p = (base * CFrame.new(((k - 1) % 4 - 1.5) * 4, 0, if k > 4 then 4 else 0)).Position
		return V(p.X, 0, p.Z)
	end
	local taken: { Vector3 } = {}
	for seat, id in crew do
		local pl = Players:GetPlayerByUserId(tonumber(id) or 0)
		local root = pl and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local at = V(root.Position.X, 0, root.Position.Z)
			if (at - slotAt(math.min(seat, 4))).Magnitude < 30 then
				table.insert(taken, at)
				if seat <= Config.Seats then
					slots[seat] = at
				end
			end
		end
	end
	local function free(p: Vector3): boolean
		for _, q in taken do
			if (p - q).Magnitude < 3 then
				return false
			end
		end
		return true
	end
	for seat = 1, Config.Seats do
		if not slots[seat] then
			local pick = slotAt(seat)
			if not free(pick) then
				for k = 1, 8 do
					if free(slotAt(k)) then
						pick = slotAt(k)
						break
					end
				end
			end
			slots[seat] = pick
			table.insert(taken, pick)
		end
	end
	r.Tracks = Scene.tracks(slots)

	-- the vault's west duct (Map/VaultDucts/West): its bulkhead (down in the map), its grille, its alarm lamp
	local duct = child(map, "VaultDucts", "West")
	local plate = child(duct, "Bulkhead")
	if plate and plate:IsA("Model") then
		W.Plate = plate
		W.PlatePivot = plate:GetPivot()
		W.Travel = (plate:GetAttribute("Travel") :: number?) or 5.8
	end
	local grille = child(duct, "Grille")
	if grille and grille:IsA("Model") then
		W.Grille = grille
		W.GrillePivot = grille:GetPivot()
	end
	local lamp = child(duct, "Frame", "AlarmLamp")
	if lamp and lamp:IsA("BasePart") then
		W.Lamp = lamp
		W.LampColor = lamp.Color
		W.LampMaterial = lamp.Material
		W.LampLight = lamp:FindFirstChildWhichIsA("PointLight")
	end
	W.Machine = child(casino, "BurnMachines", "BurnMachine1")

	-- lights and dust of the scene
	local function holder(name: string, at: Vector3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = V(0.4, 0.4, 0.4)
		p.CFrame = CFrame.new(at)
		p.Parent = fx
		return p
	end
	local gold = Instance.new("PointLight")
	gold.Color = Color3.fromRGB(255, 214, 120)
	gold.Range = 60
	gold.Brightness = 0
	gold.Shadows = false
	gold.Parent = holder("GoldLight", V(-24, 10, -40))
	W.Gold = gold
	local burn = Instance.new("PointLight")
	burn.Color = Color3.fromRGB(255, 140, 50)
	burn.Range = 34
	burn.Brightness = 0
	burn.Shadows = false
	burn.Parent = holder("BurnLight", V(0, 6, 34))
	W.BurnLight = burn
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(196, 190, 204))
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(1, 5.2) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
	dust.Lifetime = NumberRange.new(0.7, 1.3)
	dust.Speed = NumberRange.new(3, 8)
	dust.SpreadAngle = Vector2.new(80, 80)
	dust.Rotation = NumberRange.new(0, 360)
	dust.Acceleration = V(0, 1.5, 0)
	dust.Drag = 2
	dust.Rate = 0
	dust.EmissionDirection = Enum.NormalId.Top
	local dustPart = holder("Dust", V(-50.6, 6.4, -22))
	dust.Parent = dustPart
	W.Dust = dust
	W.DustPart = dustPart

	-- the bundles (scene props: copies of the asset, nothing from the vault)
	local asset = child(ReplicatedStorage, "Assets", "MoneyBundle")
	for _, name in { "BundleRookie", "BundleBrain", "Toss1", "Toss2", "Toss3" } do
		if asset and asset:IsA("BasePart") then
			local b = asset:Clone()
			b.Name = name
			b.Anchored = true
			b.CanCollide = false
			b.CanQuery = false
			b.CanTouch = false
			b.Transparency = 1
			for _, d in b:GetDescendants() do
				if d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt") then
					d:Destroy()
				end
			end
			b.Parent = fx
			W[name] = b
			W[name .. "Size"] = b.Size
		end
	end

	-- the look
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "WH_IntroGrade"
	grade.Enabled = false
	grade.Parent = Lighting
	W.Grade = grade

	-- the sounds (kept loaded; a sound starts past its file's silent lead-in)
	local sfx = SoundService:FindFirstChild("SFX")
	for name, s in Config.Sounds :: { [string]: any } do
		local snd = Instance.new("Sound")
		snd.Name = "WH_Intro_" .. name
		snd.SoundId = s.Id
		snd.Volume = s.Volume
		snd.PlaybackSpeed = s.Speed or 1
		if sfx and sfx:IsA("SoundGroup") then
			snd.SoundGroup = sfx
		end
		snd.Parent = SoundService
		r.Sounds[name] = snd
	end
	-- the lobby's music is silent while the scene plays; the scene has its own track (IntroConfig.MusicTrack)
	local music = SoundService:FindFirstChild("WH_MenuMusic")
	if music and music:IsA("Sound") then
		W.Music = music
		W.MusicBase = music.Volume
	end
	local own = Instance.new("Sound")
	own.Name = "WH_Intro_Music"
	own.SoundId = Config.MusicTrack.Id
	own.Volume = 0
	local group = SoundService:FindFirstChild("Music")
	if group and group:IsA("SoundGroup") then
		own.SoundGroup = group
	end
	own.Parent = SoundService
	W.Own = own
	W.Fov = camera.FieldOfView
	return r
end

-- ===== the world at time t =====
local function turnAbout(point: Vector3, angle: number): CFrame
	return CFrame.new(point) * CFrame.Angles(0, angle, 0) * CFrame.new(-point)
end

local function world(r: Run, t: number)
	local W = r.W
	local VT = Config.Vent
	-- the grille: kicked out of the duct, it flies, lands flat and rattles. (Agent B, 2026-11-22, record
	-- B-2026-11-22-duct-bulkhead-overlap; user: the intro's overlap) It first shoots straight out of the duct (3.8 studs,
	-- the first 30% of the flight) and only then turns and falls: turning while still in the mouth took it 2 studs into
	-- the wall and through the duct's frame, and it landed 0.9 into the wall. It lands at x -48.0 (was -49.2), on the floor.
	local grille = W.Grille :: Model?
	if grille then
		local rest = W.GrillePivot :: CFrame
		if t < VT.Kick then
			grille:PivotTo(rest)
		else
			local x = math.clamp((t - VT.Kick) / (VT.GrilleLand - VT.Kick), 0, 1)
			local OUT, SHOOT = 3.8, 0.3 -- studs straight out of the west wall (+X), and the share of the flight that takes
			local cf: CFrame
			if x <= SHOOT then
				local s = x / SHOOT
				local e = 1 - (1 - s) * (1 - s)
				cf = CFrame.new(rest.Position + V(OUT * e, 0.4 * e * e, 0)) * rest.Rotation
			else
				local v = (x - SHOOT) / (1 - SHOOT)
				local pos = (rest.Position + V(OUT, 0.4, 0)):Lerp(V(-48.0, 0.62, -14.2), v) + V(0, 2.0 * 4 * v * (1 - v), 0)
				cf = CFrame.new(pos) * rest.Rotation * CFrame.Angles(0, v * 1.1, -v * math.pi / 2 - v * (1 - v) * 4)
			end
			local settle = if x >= 1 then math.exp(-(t - VT.GrilleLand) * 8) * math.abs(math.sin((t - VT.GrilleLand) * 24)) * 0.5 else 0
			grille:PivotTo(CFrame.new(0, settle, 0) * cf)
		end
	end
	-- the bulkhead: up in its housing, it slams down, bounces, rattles while the muscle pushes and hangs
	local plate = W.Plate :: Model?
	if plate then
		local up = W.Travel :: number
		if t >= VT.Land then
			local since = t - VT.Land
			up = 0.35 * math.exp(-since * 9) * math.abs(math.sin(since * 22))
			if t >= VT.Push and t < VT.Fall then
				up += (if t >= VT.Hang then 0.04 else 0.1 + 0.1 * math.abs(math.sin((t - VT.Push) * 9))) + math.sin(t * 70) * 0.02
			end
		elseif t >= VT.Drop then
			local x = (t - VT.Drop) / (VT.Land - VT.Drop)
			up = up * (1 - x * x)
		end
		plate:PivotTo(CFrame.new(0, up, 0) * W.PlatePivot)
	end
	-- the alarm lamp
	if W.Lamp then
		local on = t >= Config.Alarm.From and t < Config.Alarm.To and (t * 2.6) % 1 < 0.55
		local lamp = W.Lamp :: BasePart
		lamp.Material = if on then Enum.Material.Neon else W.LampMaterial
		lamp.Color = if on then Color3.fromRGB(255, 70, 70) else W.LampColor
		if W.LampLight then
			(W.LampLight :: PointLight).Brightness = if on then 3.4 else 0
		end
	end
	-- a warm light from the mountain's side while they look at it
	local goldLight = W.Gold :: PointLight?
	if goldLight then
		goldLight.Brightness = if t >= 4.2 and t < 9 then 1.2 else 0
	end
	-- the burn machine: a short real burn on this client (B's BurnMachineAnimator follows the attribute)
	local B = Config.Burn
	local machine = W.Machine :: Instance?
	if machine then
		if t >= B.On and t < B.Off and not W.BurnSet then
			if machine:GetAttribute("Burning") ~= true then
				W.BurnSet = true
				machine:SetAttribute("Burning", true)
			end
		elseif (t >= B.Off or t < B.On) and W.BurnSet then
			W.BurnSet = false
			machine:SetAttribute("Burning", false)
		end
	end
	local burnLight = W.BurnLight :: PointLight?
	if burnLight then
		local on = t >= B.On and t < B.Off
		burnLight.Brightness = if on then 2.2 + 1.2 * math.sin(t * 23) + 3 * math.exp(-(t - B.On) * 4) else 0
	end
	-- the rookie's bundle: in the hand from the grab to the cut
	local rb = W.BundleRookie :: BasePart?
	if rb then
		local a = r.Actors[4]
		if a and a.Hand and t >= 7.2 and t < 9 then
			rb.Transparency = 0
			rb.CFrame = a.Hand.CFrame * a.HandFix * CFrame.new(0, -a.HandReach, 0)
		else
			rb.Transparency = 1
		end
	end
	-- the rookie makes it rain: three more bundles go up and come down around him
	local a4 = r.Actors[4]
	for i = 1, 3 do
		local b = W["Toss" .. i] :: BasePart?
		if b then
			local x = (t - Config.Toss.From - (i - 1) * 0.16) / 0.85
			if x >= 0 and x < 1 and a4 and a4.Head and t < Config.Toss.To then
				local ang = i * 2.1
				local at = a4.Head.Position + V(math.cos(ang) * (0.6 + 2.4 * x), 1.0 + 17 * x - 22 * x * x, math.sin(ang) * (0.6 + 2.4 * x))
				b.Transparency = 0
				b.CFrame = CFrame.new(at) * CFrame.Angles(x * 7 + i, x * 5, i)
			else
				b.Transparency = 1
			end
		end
	end
	-- the brain's bundle: in the hand, thrown onto the belt, carried into the machine's mouth
	local bb = W.BundleBrain :: BasePart?
	if bb then
		local a = r.Actors[3]
		local size = W.BundleBrainSize :: Vector3
		local belt, mouth = V(-8.0, 4.95, 30.0), V(-2.3, 5.0, 30.35)
		if t >= 22.42 and t < B.Throw and a and a.Hand then
			bb.Transparency = 0
			bb.Size = size
			bb.CFrame = a.Hand.CFrame * a.HandFix * CFrame.new(0, -a.HandReach, 0)
			W.ThrowFrom = bb.Position
		elseif t >= B.Throw and t < B.Land then
			local x = (t - B.Throw) / (B.Land - B.Throw)
			local from = (W.ThrowFrom :: Vector3?) or V(-8.6, 6.4, 36.4)
			bb.Transparency = 0
			bb.Size = size
			bb.CFrame = CFrame.new(from:Lerp(belt, x) + V(0, 2.6 * 4 * x * (1 - x), 0)) * CFrame.Angles(x * 9, x * 5, 0)
		elseif t >= B.Land and t < B.Mouth then
			local x = (t - B.Land) / (B.Mouth - B.Land)
			local k = 1 - math.clamp((x - 0.7) / 0.3, 0, 1) * 0.85
			bb.Transparency = 0
			bb.Size = size * k
			bb.CFrame = CFrame.new(belt:Lerp(mouth, x)) * CFrame.Angles(0, rad(90), 0)
		else
			bb.Transparency = 1
		end
	end
end

-- camera shake from the hits of the scene
local function shake(t: number): number
	local a = 0
	local function hit(at: number, size: number, fall: number)
		if t >= at then
			a += size * math.exp(-(t - at) * fall)
		end
	end
	hit(Config.Vent.GrilleLand, 0.25, 9)
	for seat, at in Config.Lands do
		hit(at, if seat == 2 or seat == 4 then 0.5 else 0.25, 9)
	end
	hit(Config.Clank, 0.35, 7)
	hit(Config.Vent.Land, 1.2, 5)
	hit(Config.Vent.Butt, 0.6, 7)
	hit(Config.Burn.On, 0.3, 5)
	hit(Config.Title.From, 0.22, 8)
	return a
end

-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue) a cut's own time -> the full scene's time, and the segment's index
local function cutTime(cut: any, te: number): (number, number)
	local acc = 0
	local segs = cut.Segs
	for i, seg in segs do
		local len = seg[2] - seg[1]
		if te < acc + len or i == #segs then
			return seg[1] + (te - acc), i
		end
		acc += len
	end
	return te, 0
end

-- ===== sounds and music =====
local function playSound(r: Run, name: string, late: number)
	local snd = r.Sounds[name]
	local s = (Config.Sounds :: any)[name]
	if not snd or not s then
		return
	end
	snd.TimePosition = (s.Start or 0) + late * snd.PlaybackSpeed
	snd:Play()
	if s.Cut then
		task.delay(s.Cut / snd.PlaybackSpeed, function()
			if snd.Parent and snd.TimePosition >= (s.Start or 0) + s.Cut * 0.9 then
				snd:Stop()
			end
		end)
	end
end

local function audio(r: Run, t: number, early: boolean?, te: number?)
	local last = r.LastT
	for name, s in Config.Sounds :: { [string]: any } do
		for _, at in s.At :: { number } do
			if at > last and at <= t and t - at < 0.4 then
				playSound(r, name, t - at)
			end
		end
	end
	-- dust: where each of the four lands, where the grille lands, at the duct when the bulkhead slams, under the muscle
	local dust, dustPart = r.W.Dust :: ParticleEmitter?, r.W.DustPart :: BasePart?
	if dust and dustPart then
		local function puff(at: number, where: Vector3, n: number)
			if last < at and t >= at and t - at < 0.4 then
				dustPart.CFrame = CFrame.new(where)
				dust:Emit(n)
			end
		end
		for seat, at in Config.Lands do
			local a = r.Actors[seat]
			if a then
				puff(at, a.Root.Position - V(0, a.Stand - 0.4, 0), 10)
			end
		end
		puff(Config.Vent.GrilleLand, V(-48.0, 0.8, -14.2), 8) -- where the grille lands (B, 2026-11-22: was x -49.2)
		puff(Config.Vent.Land, V(-50.6, 6.6, -22), 26)
		puff(Config.Vent.Butt, V(-47.4, 0.8, -22), 14)
	end
	-- the scene's own track: its parts, at the volume of the moment
	local own = r.W.Own :: Sound?
	if own and own.Parent then
		local track = Config.MusicTrack
		-- (A, 2026-12-16) a cut has its own music parts and volume keys, in its own time
		local cut = r.Cut
		local mt = if cut and te then te else t
		local keys = if cut then cut.Music else Config.Music
		local vol = keys[1][2]
		for i = 1, #keys - 1 do
			local a, b = keys[i], keys[i + 1]
			if mt >= a[1] then
				local x = math.clamp((mt - a[1]) / math.max(0.001, b[1] - a[1]), 0, 1)
				vol = a[2] + (b[2] - a[2]) * x
			end
		end
		local want: number? = nil -- the track's own time now; nil between its parts
		for _, part in (if cut then cut.MusicParts else track.Parts) do
			if mt >= part[1] and mt < part[2] then
				want = part[3] + (mt - part[1])
			end
		end
		if want and vol > 0.001 and not early then
			if not own.IsPlaying then
				own.TimePosition = want
				own:Play()
				if r.W.OwnAt == nil then
					r.W.OwnAt = os.clock() -- the moment the loading's music starts to go (below)
				end
			elseif math.abs(own.TimePosition - want) > 0.35 then
				own.TimePosition = want
			end
			own.Volume = track.Volume * vol
		elseif own.IsPlaying then
			own:Stop()
		end
	end
	-- the lobby's music goes silent and stays so. (A, 2026-12-20, record A-2026-12-20-loading-music; user: "se c'è la
	-- cutscene iniziale si dissolve infrettissima e si muove all'audio della cutscene") it is the loading's music now (it
	-- starts with the opening screen, ReplicatedFirst/WHLoading): it plays on until the scene's own track begins, then goes
	-- in 0.35 s, so there is no gap and almost no overlap; without that track it goes 1 s after the scene's start. Before:
	-- over 0.8 s from the scene's start, whatever its track did.
	local menu = r.W.Music :: Sound?
	if menu and menu.Parent then
		local now = os.clock()
		if not early and r.W.GoAt == nil then
			r.W.GoAt = now
		end
		local ownAt, goAt = r.W.OwnAt :: number?, r.W.GoAt :: number?
		local k = if ownAt then 1 - (now - ownAt) / 0.35 elseif goAt then 1 - (now - goAt - 1) / 0.35 else 1
		menu.Volume = (r.W.MusicBase :: number) * math.clamp(k, 0, 1)
	end
end

-- ===== the screen at time t =====
local subShown = ""
local function screen(r: Run, t: number, fadeOut: number, te: number?)
	-- subtitle (A, 2026-12-16: a cut's subtitles are in its own time)
	local text, alpha = "", 0
	local lt = if r.Cut and te then te else t
	for _, line in (if r.Cut then r.Cut.Lines else Config.Lines) do
		local from, to = line[1] :: number, line[2] :: number
		if lt >= from and lt < to then
			text = TEXT[line[3] :: string] or ""
			alpha = math.min(1, (lt - from) / 0.15, (to - lt) / 0.2)
		end
	end
	if text ~= "" and text ~= subShown then
		subShown = text
		subText.Text = string.upper(text)
	end
	subText.TextTransparency = 1 - alpha
	local st = subText:FindFirstChildWhichIsA("UIStroke")
	if st then
		st.Transparency = 1 - alpha
	end
	-- calendar
	local C = Config.Calendar
	local showCard = t >= C.From and t < C.To
	card.Visible = showCard
	if showCard then
		local out = math.clamp((C.To - t) / 0.2, 0, 1)
		for i, tile in tiles do
			local x = (t - C.From - (i - 1) * 0.16) / 0.26
			local s = if x <= 0 then 0 else Rig.backOut(x)
			if i == 3 and t >= C.Police then
				s *= 1 + 0.12 * math.exp(-(t - C.Police) * 5) * math.abs(math.sin((t - C.Police) * 20))
				local blink = (t * 3.2) % 1 < 0.5
				if tile.LightA and tile.LightB then
					tile.LightA.BackgroundTransparency = if blink then 0 else 0.75
					tile.LightB.BackgroundTransparency = if blink then 0.75 else 0
				end
			end
			local weekend = i < 3 and t >= C.Weekend
			if weekend then
				s *= 1 + 0.1 * math.exp(-(t - C.Weekend) * 4) * math.abs(math.sin((t - C.Weekend) * 16))
			end
			tile.Stroke.Color = if weekend then Color3.fromRGB(255, 200, 40) else BLACK
			tile.Stroke.Thickness = if weekend then 6 else 4
			tile.Scale.Scale = math.max(0.001, s * out)
		end
	end
	-- title
	local T = Config.Title
	local showTitle = t >= T.From and t < T.To + 0.3
	titleHolder.Visible = showTitle
	if showTitle then
		titleScale.Scale = math.max(0.001, Rig.backOut((t - T.From) / 0.3) * math.clamp((T.To + 0.3 - t) / 0.3, 0, 1))
		verbsHolder.Visible = t >= T.Verbs
		verbsScale.Scale = math.max(0.001, Rig.backOut((t - T.Verbs) / 0.25))
	end
	-- the symbols over the heads
	local view = camera.ViewportSize
	for seat, l in emotes do
		local a = r.Actors[seat]
		local tr = r.Tracks[seat]
		local shown = false
		if a and tr and a.Head then
			local text, age, left = Scene.emoteAt(tr, t)
			if text then
				local p, on = camera:WorldToViewportPoint(a.Head.Position + V(0, a.Head.Size.Y * 0.5 + 0.9, 0))
				if on and p.Z > 1 then
					local px = math.clamp(view.Y * 1.4 / p.Z, 26, view.Y * 0.15) -- about a head's size, bigger when near
					local pop = Rig.backOut(age / 0.18) * math.clamp(left / 0.12, 0, 1)
					l.Text = text
					l.Size = UDim2.fromOffset(px * pop, px * pop)
					l.Position = UDim2.fromOffset(p.X, p.Y + math.sin(age * 7) * px * 0.06)
					shown = pop > 0.02
				end
			end
		end
		l.Visible = shown
	end
	-- skip
	local skipAt = (r.Folder:GetAttribute("SkipAt") :: number?) or 0
	-- (A, 2026-12-16) solo: SKIP from the first frame, and it ends the scene at once (vote); a crew: majority, after Skip.After
	local solo = ((r.Folder:GetAttribute("Need") :: number?) or 1) <= 1
	local sk = if te then te else t
	local canSkip = not r.Holding and serverNow() >= r.StartAt and sk >= (if solo then 0 else Config.Skip.After) and skipAt <= 0
		and r.SoloSkip <= 0 and sk < r.FadeOut -- (review 2026-12-17) never before the scene's first frame
	skip.Visible = canSkip and game:GetService("ReplicatedFirst"):GetAttribute("WH_LightReady") == true -- (A, 2026-11-26) no SKIP until the light is in
	skipLip.Visible = canSkip
	if canSkip then
		local need = (r.Folder:GetAttribute("Need") :: number?) or 1
		local votes = (r.Folder:GetAttribute("Votes") :: number?) or 0
		skipText.Text = if need > 1 then string.format("%s  %d/%d", TEXT.Skip, votes, need) else TEXT.Skip
		skipGrad.Color = if r.Voted then SKIP_LIME else SKIP_PLUM
		skipStroke.Thickness = if r.Voted then 5 else 4
	end
	fade.BackgroundTransparency = 1 - math.clamp(fadeOut, 0, 1)
end

-- ===== ending: everything back, on every way out =====
local function finish(r: Run)
	if r.Ended then
		return
	end
	r.Ended = true
	if current == r then
		current = nil
	end
	pcall(function()
		RunService:UnbindFromRenderStep(BIND)
	end)
	local W = r.W
	local function safe(fn: () -> ())
		local ok, err = pcall(fn)
		if not ok then
			warn("[IntroCutscene] restore: " .. tostring(err))
		end
	end
	safe(function()
		if W.Plate then
			(W.Plate :: Model):PivotTo(W.PlatePivot)
		end
		if W.Grille then
			(W.Grille :: Model):PivotTo(W.GrillePivot)
		end
	end)
	safe(function()
		if W.Lamp then
			(W.Lamp :: BasePart).Material = W.LampMaterial;
			(W.Lamp :: BasePart).Color = W.LampColor
		end
		if W.LampLight then
			(W.LampLight :: PointLight).Brightness = 0
		end
	end)
	safe(function()
		if W.BurnSet and W.Machine then
			W.BurnSet = false;
			(W.Machine :: Instance):SetAttribute("Burning", false)
		end
	end)
	safe(function()
		-- the lobby's music stays silent (MainMenu's play() ends it); the scene's own track fades out under the handoff
		local own = W.Own :: Sound?
		if own then
			task.spawn(function()
				local from = own.Volume
				local t0 = os.clock()
				while own.Parent and os.clock() - t0 < 1.2 do
					own.Volume = from * (1 - (os.clock() - t0) / 1.2)
					task.wait()
				end
				own:Destroy()
			end)
		end
	end)
	safe(function()
		for _, snd in r.Sounds do
			snd:Stop()
			snd:Destroy()
		end
	end)
	safe(function()
		if W.Grade then
			(W.Grade :: Instance):Destroy()
		end
	end)
	safe(showAll)
	safe(function()
		r.Fx:Destroy() -- the actors, the bundles, the lights
	end)
	safe(function()
		camera.FieldOfView = (W.Fov :: number?) or 70
		-- behind the player's own character, so MainMenu's flight into the head is a short push
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if head and head:IsA("BasePart") and root and root:IsA("BasePart") then
			local look = root.CFrame.LookVector
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(head.Position - look * 5.5 + V(0, 1.6, 0), head.Position + look * 12)
		end
	end)
	-- the screen: only the black stays, and lifts while the camera lands
	barTop.Visible = false
	barBottom.Visible = false
	subHolder.Visible = false
	card.Visible = false
	titleHolder.Visible = false
	skip.Visible = false
	skipLip.Visible = false
	for _, l in emotes do
		l.Visible = false
	end
	fade.BackgroundTransparency = 0
	task.spawn(function()
		task.wait(0.12)
		local t0 = os.clock()
		while os.clock() - t0 < 0.5 and not current do
			fade.BackgroundTransparency = (os.clock() - t0) / 0.5
			RunService.RenderStepped:Wait()
		end
		if not current then
			fade.BackgroundTransparency = 1
			gui.Enabled = false
		end
	end)
end

-- ===== one frame =====
local function step(r: Run)
	local folder = r.Folder
	-- Studio only, for reviewing a frame: ReplicatedStorage attribute DevIntroFreeze = a scene time holds the scene there
	local frozen = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevIntroFreeze") else nil
	if r.Holding then
		r.BeganAt = os.clock() -- (A, 2026-12-11) the scene's time limit counts from "Go"
	end
	if typeof(frozen) ~= "number" and (not folder.Parent or os.clock() - r.BeganAt > Config.Length + 12) then
		finish(r)
		return
	end
	local now = serverNow()
	local t = now - r.StartAt
	local fadeOut = (t - r.FadeOut) / (r.Length - r.FadeOut)
	local ends = r.Length
	local skipAt = (folder:GetAttribute("SkipAt") :: number?) or 0
	if skipAt > 0 then
		local since = now - skipAt
		fadeOut = math.max(fadeOut, since / Config.Skip.Fade)
		ends = math.min(ends, skipAt - r.StartAt + Config.Skip.Fade)
	end
	-- (A, 2026-12-16) a solo SKIP: a short fade here, no wait for the server
	if r.SoloSkip > 0 then
		local since = os.clock() - r.SoloSkip
		if since >= Config.SoloSkipFade then
			finish(r)
			return
		end
		fadeOut = math.max(fadeOut, since / Config.SoloSkipFade)
	end
	if typeof(frozen) == "number" then
		r.BeganAt = os.clock()
		t = frozen
		fadeOut = 0
	elseif t >= ends then
		finish(r)
		return
	end
	local early = t < 0 -- before the first frame's moment the picture holds: the scene's own music waits for it
	t = math.max(t, 0)
	-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue) a cut: t is the full scene's time from here on, te the cut's own;
	-- at a new segment the sounds and dust of the skipped stretch stay quiet
	local te = t
	if r.Cut and typeof(frozen) ~= "number" then
		local seg
		t, seg = cutTime(r.Cut, te)
		if seg ~= r.Seg then
			r.Seg = seg
			if not r.Holding then
				r.LastT = t - 0.001
			end
		end
	end

	-- the crew
	local heads: { Vector3 } = {}
	for seat = 1, Config.Seats do
		local a = r.Actors[seat]
		local tr = r.Tracks[seat]
		if a and tr then
			local eye = (r.Ground[seat] or 0.4) + a.Stand + 1.5 * a.Unit
			local pos, yaw, pose = Scene.actorAt(tr, t, seat, eye)
			local hit = workspace:Raycast(V(pos.X, 14, pos.Z), V(0, -24, 0), r.Floor)
			local gy = if hit then hit.Position.Y else (r.Ground[seat] or 0.4)
			r.Ground[seat] = gy
			Rig.apply(a, pose, CFrame.new(pos.X, gy + pos.Y, pos.Z) * CFrame.Angles(0, yaw, 0))
			heads[seat] = V(pos.X, eye + pos.Y, pos.Z)
		end
	end
	world(r, t)

	-- the camera
	local pos, aim, fov, shot = Scene.cameraAt(t, heads)
	local cf = CFrame.lookAt(pos, aim)
	local amp = shake(t)
	if amp > 0.01 then
		cf = cf * CFrame.new(math.sin(t * 61) * amp * 0.22, math.sin(t * 47 + 1.3) * amp * 0.22, 0) * CFrame.Angles(0, 0, math.sin(t * 53) * amp * 0.012)
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = cf
	camera.FieldOfView = fov
	if shot ~= r.Shot then
		r.Shot = shot
		local def = Scene.Shots[shot]
		local g = def and Scene.Grades[def.Grade]
		local grade = r.W.Grade :: ColorCorrectionEffect?
		if grade and g then
			grade.Brightness = g.Brightness
			grade.Contrast = g.Contrast
			grade.Saturation = g.Saturation
			grade.TintColor = g.Tint
			grade.Enabled = true
		end
	end

	screen(r, t, fadeOut, te)
	if not r.Holding then -- (A, 2026-12-11) no sound before "Go": the first ones come with the clock
		audio(r, t, early, te)
	end
	if os.clock() >= r.HideAt then
		r.HideAt = os.clock() + 0.5
		hidePass()
	end
	if not r.Holding then
		r.LastT = t
	end
end

-- ===== the calls from MainMenu =====
local function vote()
	local r = current
	if not r or r.Ended or not skip.Visible or os.clock() - r.VoteAt < Config.Skip.VoteGap + 0.05 then
		return
	end
	-- (A, 2026-12-16) solo: the scene ends here at once; the server is told as before
	if ((r.Folder:GetAttribute("Need") :: number?) or 1) <= 1 and r.SoloSkip <= 0 then
		r.SoloSkip = os.clock()
	end
	local remote = child(ReplicatedStorage, "Remotes", "Intro")
	if remote and remote:IsA("RemoteEvent") then
		r.VoteAt = os.clock()
		r.Voted = not r.Voted
		remote:FireServer("Skip", r.Folder.Name, r.Voted)
	end
end
skip.Activated:Connect(vote)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonB then
		vote()
	end
end)

local function prepare(): boolean
	if current then
		return false
	end
	local remote = child(ReplicatedStorage, "Remotes", "Intro")
	if not Config.Enabled or not remote or not remote:IsA("RemoteEvent") then
		return false
	end
	-- this crew's scene, then its cast
	local folder: Folder? = nil
	local t0 = os.clock()
	repeat
		folder = myScene()
		if not folder then
			task.wait(0.1)
		end
	until folder or os.clock() - t0 > 1.5
	if not folder then
		return false
	end
	played[folder] = true
	t0 = os.clock()
	while folder.Parent and folder:GetAttribute("Ready") ~= true and os.clock() - t0 < Config.Cast.Deadline + 2 do
		task.wait(0.05)
	end
	if not folder.Parent or folder:GetAttribute("Ready") ~= true then
		return false
	end
	local r = build(folder)
	current = r
	-- the avatars and sounds load under the cover (never longer than a moment)
	local loaded = false
	task.spawn(function()
		local list: { Instance } = {}
		for _, a in r.Actors do
			table.insert(list, a.Model)
		end
		for _, s in r.Sounds do
			table.insert(list, s)
		end
		if r.W.Own then
			table.insert(list, r.W.Own)
		end
		pcall(function()
			ContentProvider:PreloadAsync(list)
		end)
		loaded = true
	end)
	t0 = os.clock()
	while not loaded and os.clock() - t0 < 2.5 do
		task.wait(0.05)
	end
	-- (A, 2026-12-11) no "Ready" yet: the first frame holds under the cover until MainMenu's "Go" (see the header)
	r.Holding = true
	r.StartAt = serverNow() + 1e6 -- far ahead: the picture holds on the first frame (as before StartAt)
	r.BeganAt = os.clock()
	-- the first frame, under the cover
	subShown = ""
	subText.Text = ""
	barTop.Visible = true
	barBottom.Visible = true
	subHolder.Visible = true
	fade.BackgroundTransparency = 1
	gui.Enabled = true
	hidePass()
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 6, function()
		local ok, err = pcall(step, r)
		if not ok then
			warn("[IntroCutscene] " .. tostring(err))
			finish(r)
		end
	end)
	return true
end

-- (A, 2026-12-11) the cover can lift: this client is ready, and the scene's clock starts StartLead s after the crew's
-- last "Ready" (or ReadyWait s after the first one). false = no scene after all (gone, or nearly over already).
local function go(): boolean
	local r = current
	if not r or r.Ended then
		return false
	end
	if not r.Holding then
		return true
	end
	local folder = r.Folder
	local remote = child(ReplicatedStorage, "Remotes", "Intro")
	if remote and remote:IsA("RemoteEvent") then
		remote:FireServer("Ready", folder.Name)
	end
	local t0 = os.clock()
	while not r.Ended and folder.Parent and ((folder:GetAttribute("StartAt") :: number?) or 0) <= 0 and os.clock() - t0 < Config.Cast.ReadyWait + 3 do
		task.wait(0.03)
	end
	local at = folder:GetAttribute("StartAt")
	-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue) the cut the server picked (set before StartAt)
	local cutName = folder:GetAttribute("Cut")
	local cut = if typeof(cutName) == "string" then (Config.Cuts :: any)[cutName] else nil
	r.Cut = cut
	r.Length = if cut then cut.Length else Config.Length
	r.FadeOut = if cut then cut.Length - Config.CutFade else Config.FadeOut
	r.Seg = 0
	if r.Ended or not folder.Parent or typeof(at) ~= "number" or at <= 0 or serverNow() > at + r.Length - 2 then
		finish(r)
		fade.BackgroundTransparency = 1
		gui.Enabled = false
		return false
	end
	r.StartAt = at
	r.BeganAt = os.clock()
	r.Holding = false
	return true
end

local function play()
	local r = current
	if not r then
		return
	end
	if r.Holding and not go() then
		return
	end
	local limit = os.clock() + Config.Length + 14
	while not r.Ended and (os.clock() < limit or (IS_STUDIO and typeof(ReplicatedStorage:GetAttribute("DevIntroFreeze")) == "number")) do
		task.wait(0.05)
	end
	if not r.Ended then
		finish(r)
	end
end

local api = Instance.new("BindableFunction")
api.Name = "IntroCutsceneApi"
api.OnInvoke = function(what: unknown): boolean
	if what == "Prepare" then
		local ok, res = pcall(prepare)
		if not ok then
			warn("[IntroCutscene] prepare: " .. tostring(res))
			if current then
				finish(current)
			end
			fade.BackgroundTransparency = 1
			gui.Enabled = false
			return false
		end
		return res == true
	elseif what == "Go" then
		local ok, res = pcall(go)
		if not ok then
			warn("[IntroCutscene] go: " .. tostring(res))
			if current then
				finish(current)
			end
			fade.BackgroundTransparency = 1
			gui.Enabled = false
			return false
		end
		return res == true
	elseif what == "Play" then
		pcall(play)
		return true
	end
	return false
end
api.Parent = ReplicatedStorage
