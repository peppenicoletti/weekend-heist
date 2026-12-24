--!nonstrict
-- EndingCutscene (Agent B, 2026-11-18, record B-2026-11-18-victory-cutscene): plays the 15 s victory cutscene (the story's
-- ending) for the players of the heist, then shows the VICTORY results screen (user brief 2026-11-18; vault note "Victory
-- Cutscene"); since 2026-11-18 that screen is Shared/ResultsPanel, the GAME OVER screen's look. Built like A's IntroCutscene, whose actors and poses (Shared/Intro/IntroRig) it reuses.
--   * When: the server's folder ReplicatedStorage.EndingScene appears (EndingService makes it at LoopState's Completed, the
--     real victory) and this player is in its Crew and in the game. Players still in the lobby see nothing.
--   * Order: the HUD's "VAULT BURNED!" banner stays Config.Banner s -> the gameplay goes off and the screen fades to black
--     -> the scene, every frame a function of t = server time - StartAt (the whole crew sees the same thing) -> the
--     results screen. With no scene (disabled, cast too late, an error, a rejoin after it) the results come directly.
--   * Gameplay off, from the fade on and for good (the heist is over): player attribute InCutscene (tools and weapons put
--     away), the controls disabled, every other ScreenGui hidden, the mouse free. Nothing turns it back on: the only ways
--     on are the screen's two buttons, which teleport.
--   * Everything of the scene is local to this client: the actors are copies, A's duct bulkhead and GUARD ACCESS door are moved and
--     lit here only (the duct's bulkhead and the GUARD ACCESS door), other players, enemies and loot are hidden here only. finish() puts it all back on every way out.
--     No money, token, gem or server state changes here: the reward was given by the server at the victory.
--   * Skip: the SKIP button (or Space) sends this player's vote; more than half of the crew ends the scene for everybody.
--   * Results: statistics, PLAY AGAIN (everybody to a new game) and RETURN TO LOBBY (this player, to another server's
--     lobby): both only ask the server (Remotes.Ending).
-- Studio only: ReplicatedStorage attribute DevEndingFreeze = a scene time holds the scene on that frame (for reviewing).
-- Christmas modes (B, 2026-12-17, XU-04, record B-2026-12-17-xmas-m1-foundations): a folder with Scene = "Escape" plays the
-- escape instead of the casino scene: A's Shared/Ending/XmasEscape (XU-20) when it exists, else a placeholder title on
-- the black cover until StartAt + Length; the results' last row shows the crate coins of the match (player attribute
-- XmasEarned, set by the server's Systems/XmasMatch).

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(shared:WaitForChild("Ending"):WaitForChild("EndingConfig"))
local Scene = require(shared:WaitForChild("Ending"):WaitForChild("EndingScene"))
local Rig = require(shared:WaitForChild("Intro"):WaitForChild("IntroRig"))

local V = Vector3.new
local rad = math.rad
local TEXT = Config.Text[Config.Language] or Config.Text.en
local BAR = 0.105 -- the black bars, as a share of the screen's height (the intro's)
local BIND = "WH_EndingCutscene"
local IS_STUDIO = RunService:IsStudio()
local camera = workspace.CurrentCamera

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

----------------------------------------------------------------------------------------------------
-- the screen: bars, subtitle, titles, skip, fade, results
----------------------------------------------------------------------------------------------------
local HEAVY = Font.fromEnum(Enum.Font.FredokaOne)
local BOLD = Font.fromEnum(Enum.Font.FredokaOne)
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 214, 40)
local hex = Color3.fromHex

local gui = Instance.new("ScreenGui")
gui.Name = "WH_Ending"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 950
gui.Enabled = false
gui.Parent = playerGui

local function frame(parent, name, color, size, pos, anchor)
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
local function label(parent, name, text, font, color, stroke)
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
		s.Color = BLACK
		s.LineJoinMode = Enum.LineJoinMode.Bevel
		s.Parent = l
	end
	return l
end
local function corner(parent, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = r
	c.Parent = parent
end
local function limit(l, maxSize)
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.MinTextSize = 8
	c.Parent = l
end

-- a visible Modal button frees the mouse (the game locks it in first person)
local modal = Instance.new("TextButton")
modal.Name = "FreeMouse"
modal.Modal = true
modal.Text = ""
modal.BackgroundTransparency = 1
modal.Size = UDim2.fromOffset(1, 1)
modal.Visible = false
modal.Parent = gui

local barTop = frame(gui, "BarTop", BLACK, UDim2.fromScale(1, BAR), UDim2.fromScale(0, 0))
local barBottom = frame(gui, "BarBottom", BLACK, UDim2.fromScale(1, BAR), UDim2.fromScale(0, 1 - BAR))
barTop.Visible = false
barBottom.Visible = false

-- subtitle: inside the bottom bar, so it never covers a face or an action; readable on a phone
local subHolder = frame(gui, "Subtitle", BLACK, UDim2.fromScale(0.9, BAR * 0.6), UDim2.fromScale(0.5, 1 - BAR / 2), Vector2.new(0.5, 0.5))
subHolder.BackgroundTransparency = 1
subHolder.Visible = false
local subText = label(subHolder, "Text", "", BOLD, WHITE, 2.5)
limit(subText, 44)
-- (2026-11-22, UI quality pass) subtitles in capitals, like the intro's
subText:GetPropertyChangedSignal("Text"):Connect(function()
	local up = string.upper(subText.Text)
	if subText.Text ~= up then
		subText.Text = up
	end
end)

-- the two titles of the last shot
local function titleLine(name, text, y, height, color, stroke)
	local h = frame(gui, name, BLACK, UDim2.fromScale(0.86, height), UDim2.fromScale(0.5, y), Vector2.new(0.5, 0.5))
	h.BackgroundTransparency = 1
	h.Visible = false
	label(h, "Text", text, HEAVY, color, stroke)
	local s = Instance.new("UIScale")
	s.Parent = h
	return h, s
end
local title1, title1Scale = titleLine("Title1", TEXT.Title1, 0.2, 0.09, WHITE, 4)
local title2, title2Scale = titleLine("Title2", TEXT.Title2, 0.335, 0.17, GOLD, 6)

-- skip: in the top bar, away from the subtitle
local skip = Instance.new("TextButton")
skip.Name = "Skip"
skip.Text = ""
skip.AutoButtonColor = false
skip.BackgroundColor3 = WHITE
skip.AnchorPoint = Vector2.new(1, 0.5)
skip.Position = UDim2.fromScale(0.985, BAR / 2)
skip.Size = UDim2.fromScale(0.13, BAR * 0.62)
skip.Visible = false
skip.Parent = gui
corner(skip, UDim.new(0.3, 0))
local skipStroke = Instance.new("UIStroke")
skipStroke.Thickness = 3
skipStroke.Color = BLACK
skipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
skipStroke.Parent = skip
skipStroke.Thickness = 4
-- (Agent A, 2026-11-22, UI quality pass) the kit's dark button, like the intro's SKIP
local skipGrad = Instance.new("UIGradient")
skipGrad.Rotation = 90
skipGrad.Color = ColorSequence.new(Color3.fromHex("5B2A95"), Color3.fromHex("45207A"))
skipGrad.Parent = skip
local skipRatio = Instance.new("UISizeConstraint")
skipRatio.MinSize = Vector2.new(110, 44) -- a full tap target on a phone (Agent A, 2026-11-19; was 96 x 30)
skipRatio.Parent = skip
local skipHolder = frame(skip, "Holder", WHITE, UDim2.fromScale(0.84, 0.66), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
skipHolder.BackgroundTransparency = 1
local skipText = label(skipHolder, "Text", TEXT.Skip, HEAVY, WHITE, 3)
skipHolder.ZIndex = 3
skipText.ZIndex = 4

local fade = frame(gui, "Fade", BLACK, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0))
fade.BackgroundTransparency = 1
fade.ZIndex = 20

-- the VICTORY results screen: the shared results screen, the GAME OVER screen's look (user 2026-11-18: "rendi la
-- schermata di vittoria con la stessa gui di quando perdi"; Shared/ResultsPanel)
local ResultsPanel = require(shared:WaitForChild("ResultsPanel"))
local Feedback = require(shared:WaitForChild("Feedback")) :: any -- (A, 2026-11-29 sound pass) Victory stinger
-- Unlock (B, 2026-11-20, record B-2026-11-20-difficulty-maps): a gold line when the win opened the next difficulty
-- (B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return) Again = true: PLAY AGAIN beside LOBBY, both crew votes
local results = ResultsPanel.build(gui, { Name = "Results", Title = TEXT.Title2, TitleColor = ResultsPanel.Colors.Gold, Rows = 6, ZIndex = 30, Unlock = true, Again = true })
local statRows = results.Rows
local againButton, againText = results.Again, results.AgainText
local lobbyButton, lobbyText = results.Lobby, results.LobbyText
local message = results.Message

----------------------------------------------------------------------------------------------------
-- gameplay off (from the fade on, for good: the heist is over)
----------------------------------------------------------------------------------------------------
local locked = false
local function lockGameplay()
	if locked then
		return
	end
	locked = true
	player:SetAttribute("InCutscene", true) -- tools and weapons are put away (ToolController, WeaponController)
	-- the movement keys, sticks and jump do nothing from here on (this game has no PlayerModule in PlayerScripts to switch
	-- off, measured 2026-11-18; a wait for it held the whole ending back 5 s), and the character stands still
	pcall(function()
		ContextActionService:BindActionAtPriority("WH_EndingFreeze", function()
			return Enum.ContextActionResult.Sink
		end, false, 10000, table.unpack(Enum.PlayerActions:GetEnumItems()))
	end)
	modal.Visible = true
	gui.Enabled = true
	task.spawn(function()
		while locked do
			for _, g in playerGui:GetChildren() do
				if g:IsA("ScreenGui") and g ~= gui and g.Enabled then
					g.Enabled = false
				end
			end
			if player:GetAttribute("InCutscene") ~= true then
				player:SetAttribute("InCutscene", true)
			end
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if hum and hum.WalkSpeed ~= 0 then
				hum.WalkSpeed = 0 -- on this client only: it moves its own character
				hum.JumpPower = 0
				hum.JumpHeight = 0
			end
			UserInputService.MouseIconEnabled = true
			task.wait(0.25)
		end
	end)
end

----------------------------------------------------------------------------------------------------
-- one run of the scene
----------------------------------------------------------------------------------------------------
local current = nil

-- hiding everybody else (players, enemies, loot, what is left of the mountain) on this client
local hiddenParts, hiddenOff, hiddenNames = {}, {}, {}
local function hideTree(root)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			if d.LocalTransparencyModifier ~= 1 then
				d.LocalTransparencyModifier = 1
			end
			hiddenParts[d] = true
		elseif d:IsA("BillboardGui") or d:IsA("Highlight") or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Trail") or d:IsA("Light") then
			if d.Enabled then
				d.Enabled = false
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
	-- the mountain is gone at a real victory; Studio's DevEnding hides what is still there
	local casino = workspace:FindFirstChild("Casino")
	local vault = casino and casino:FindFirstChild("Vault")
	local mountain = vault and vault:FindFirstChild("Mountain")
	if mountain then
		hideTree(mountain)
	end
end
local function showAll()
	for d in hiddenParts do
		if d.Parent then
			d.LocalTransparencyModifier = 0
		end
	end
	for d in hiddenOff do
		if d.Parent then
			d.Enabled = true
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

-- the scene's sounds, made once and loaded ahead (a sound starts past its file's silent lead-in)
local sounds = nil
local function loadSounds()
	if sounds then
		return sounds
	end
	local made = {}
	sounds = made
	local sfx = SoundService:FindFirstChild("SFX")
	local list = {}
	for name, s in Config.Sounds do
		local snd = Instance.new("Sound")
		snd.Name = "WH_Ending_" .. name
		snd.SoundId = s.Id
		snd.Volume = s.Volume
		snd.PlaybackSpeed = s.Speed or 1
		if sfx and sfx:IsA("SoundGroup") then
			snd.SoundGroup = sfx
		end
		snd.Parent = SoundService
		made[name] = snd
		table.insert(list, snd)
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(list)
		end)
	end)
	return made
end

local function child(root, ...)
	local at = root
	for _, name in { ... } do
		if not at then
			return nil
		end
		at = at:FindFirstChild(name)
	end
	return at
end

local function build(folder)
	local fx = Instance.new("Folder")
	fx.Name = "WH_EndingFx"
	fx.Parent = workspace
	local casino = workspace:FindFirstChild("Casino")
	local map = child(casino, "Map")
	local r = {
		Folder = folder, StartAt = 0, Fx = fx, Actors = {}, Tracks = Scene.tracks(), Ground = {}, Floor = RaycastParams.new(), Sounds = {}, W = {},
		Shot = "", LastT = -1, BeganAt = os.clock(), Ended = false, Voted = false, VoteAt = 0, HideAt = 0,
	}
	local W = r.W

	-- the floors the actors stand on
	local floors = {}
	for _, p in { child(map, "Floors"), child(casino, "Vault", "VaultFloor"), child(map, "RaidArea", "GuardRoomWest", "Floor") } do
		table.insert(floors, p)
	end
	r.Floor.FilterType = Enum.RaycastFilterType.Include
	r.Floor.FilterDescendantsInstances = floors

	-- the crew: the server's seat models (the intro's four), or a default robber when one is missing here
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
	-- the two officers: the raid's police, friendly this time (no weapon in the hand)
	local police = child(ReplicatedStorage, "Assets", "Events")
	for index, name in Scene.Cops do
		local src = police and police:FindFirstChild(name)
		if src and src:IsA("Model") then
			local copy = src:Clone()
			for _, d in copy:GetDescendants() do
				if d:IsA("BasePart") and (d.Name == "Pistol" or d.Name == "Baton") then
					d:Destroy()
				end
			end
			local actor = Rig.build(copy, fx, nil)
			copy:Destroy()
			if actor then
				actor.Model.Name = "Officer" .. index
				r.Actors[index] = actor
			end
		end
	end

	-- A's air duct in the vault: the bulkhead over the crew's way out (moved here only; finish() puts it back)
	local bulk = child(map, "VaultDucts", "West", "Bulkhead")
	if bulk and bulk:IsA("Model") then
		W.Bulk = bulk
		W.BulkPivot = bulk:GetPivot()
		W.BulkTravel = bulk:GetAttribute("Travel") or 6.3
		W.BulkClip = bulk:GetAttribute("ClipY") or 11.95
		local parts = {}
		for _, d in bulk:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(parts, d)
			end
		end
		W.BulkParts = parts
	end
	-- A's west GUARD ACCESS door: its two leaves swing into the hall about their hinges (here only)
	local guardDoor = child(map, "RaidArea", "GuardDoorWest")
	local leaves = {}
	local frameCF = guardDoor and guardDoor:GetAttribute("Frame")
	if guardDoor and typeof(frameCF) == "CFrame" then
		for _, leaf in guardDoor:GetChildren() do
			local hx = leaf:GetAttribute("HingeX")
			if leaf:IsA("Model") and typeof(hx) == "number" then
				local hinge = (frameCF * CFrame.new(hx, 0, 0)).Position
				local pivot = leaf:GetPivot()
				local v = pivot.Position - hinge
				-- a turn of +90 degrees about Y takes the leaf's free end to x = v.Z: toward the hall (the map's centre)
				local toHall = if hinge.X < 0 then 1 else -1
				table.insert(leaves, { Model = leaf, Pivot = pivot, Hinge = V(hinge.X, 0, hinge.Z), Sign = if v.Z * toHall > 0 then 1 else -1 })
			end
		end
	end
	W.Leaves = leaves

	-- the daylight behind the door: a bright wall at the back of the guard room, and warm light into the hall
	local function holder(name, cf, size)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Transparency = 1
		p.Size = size or V(0.4, 0.4, 0.4)
		p.CFrame = cf
		p.Parent = fx
		return p
	end
	-- (B, 2026-11-21, vertical layout) the west guard room is 56 east and 56 south of where it was
	-- (A, 2026-12-20, record A-2026-12-20-map-light-layout) layout B: the guard room is 6 east of where it was
	local sky = holder("Daylight", CFrame.new(-64.5, 8.7, 126), V(0.2, 17, 23.4))
	sky.Material = Enum.Material.Neon
	sky.Color = Config.Daylight
	sky.Transparency = 0
	local glow = Instance.new("PointLight")
	glow.Color = Config.Daylight
	glow.Range = 30
	glow.Brightness = 0
	glow.Shadows = false
	glow.Parent = holder("RoomLight", CFrame.new(-60, 9.5, 126))
	W.Glow = glow
	local beamAt = V(-66, 9.5, 126)
	local spot = Instance.new("SpotLight")
	spot.Color = Config.Daylight
	spot.Face = Enum.NormalId.Front
	spot.Angle = 85
	spot.Range = 54
	spot.Brightness = 0
	spot.Shadows = false
	spot.Parent = holder("DoorLight", CFrame.lookAt(beamAt, beamAt + V(1, -0.22, 0)))
	W.Spot = spot

	-- the look
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "WH_EndingGrade"
	grade.Enabled = false
	grade.Parent = Lighting
	W.Grade = grade

	-- the sounds (made and loaded during the banner, see loadSounds)
	r.Sounds = loadSounds()
	local music = SoundService:FindFirstChild("Music")
	if music and music:IsA("SoundGroup") then
		W.Music = music
		W.MusicBase = music.Volume
	end
	W.Fov = camera.FieldOfView
	return r
end

-- ===== the world at time t =====
local function turnAbout(point, angle)
	return CFrame.new(point) * CFrame.Angles(0, angle, 0) * CFrame.new(-point)
end

local function world(r, t)
	local W = r.W
	local K, D = Config.Bulkhead, Config.Door
	-- the bulkhead over the duct: Monday has come, it slides up into its housing and stays there
	if W.Bulk then
		local up = 0
		if t >= K.Up then
			up = W.BulkTravel
		elseif t >= K.From then
			local x = (t - K.From) / (K.Up - K.From)
			up = W.BulkTravel * (1 - (1 - x) ^ 3)
		end
		W.Bulk:PivotTo(CFrame.new(0, up, 0) * W.BulkPivot)
		for _, p in W.BulkParts do
			local inside = p.Position.Y > W.BulkClip
			p.LocalTransparencyModifier = if inside then 1 else 0
			local g = p:FindFirstChildWhichIsA("SurfaceGui")
			if g then
				g.Enabled = not inside
			end
		end
	end
	-- the GUARD ACCESS door: a knock shakes it, then both leaves swing into the hall; the daylight comes in with them
	local open = 0
	if t >= D.From then
		open = Rig.smooth((t - D.From) / (D.Open - D.From))
	end
	local shake = 0
	if t >= D.Knock and t < D.From then
		shake = math.sin((t - D.Knock) * 70) * 1.2 * math.exp(-(t - D.Knock) * 9)
	end
	for _, leaf in W.Leaves do
		leaf.Model:PivotTo(turnAbout(leaf.Hinge, leaf.Sign * rad(D.Angle * open + shake)) * leaf.Pivot)
	end
	if W.Glow then
		W.Glow.Brightness = 2.4 * open
	end
	if W.Spot then
		W.Spot.Brightness = 5 * open
	end
end

-- ===== sounds and music =====
local winRang = false -- (Agent A, 2026-11-22) the scene played its win jingle
local function playSound(r, name, late)
	local snd = r.Sounds[name]
	local s = Config.Sounds[name]
	if not snd or not s then
		return
	end
	if name == "Win" then
		winRang = true
	end
	snd.TimePosition = (s.Start or 0) + late * snd.PlaybackSpeed
	snd:Play()
	if s.Cut then
		task.delay(s.Cut / snd.PlaybackSpeed, function()
			if snd.Parent then
				snd:Stop()
			end
		end)
	end
end

local function audio(r, t)
	local last = r.LastT
	for name, s in Config.Sounds do
		for _, at in s.At do
			if at > last and at <= t and t - at < 0.4 then
				playSound(r, name, t - at)
			end
		end
	end
	local music = r.W.Music
	if music and music.Parent then
		local keys = Config.Music
		local vol = keys[1][2]
		for i = 1, #keys - 1 do
			local a, b = keys[i], keys[i + 1]
			if t >= a[1] then
				vol = a[2] + (b[2] - a[2]) * math.clamp((t - a[1]) / math.max(0.001, b[1] - a[1]), 0, 1)
			end
		end
		music.Volume = r.W.MusicBase * vol
	end
end

-- ===== the screen at time t =====
local subShown = ""
local function screen(r, t, cover)
	local text, alpha = "", 0
	for _, line in Config.Lines do
		local from, to = line[1], line[2]
		if t >= from and t < to then
			text = TEXT[line[3]] or ""
			alpha = math.min(1, (t - from) / 0.15, (to - t) / 0.2)
		end
	end
	if text ~= "" and text ~= subShown then
		subShown = text
		subText.Text = text
	end
	subText.TextTransparency = 1 - alpha
	local st = subText:FindFirstChildWhichIsA("UIStroke")
	if st then
		st.Transparency = 1 - alpha
	end
	-- the titles: the first, then VICTORY! under it, with a little bounce
	local T = Config.Title
	title1.Visible = t >= T.First
	if t >= T.First then
		title1Scale.Scale = math.max(0.001, Rig.backOut((t - T.First) / 0.3))
	end
	title2.Visible = t >= T.Second
	if t >= T.Second then
		local since = t - T.Second
		title2Scale.Scale = math.max(0.001, Rig.backOut(since / 0.32) * (1 + 0.04 * math.sin(since * 7)))
	end
	-- skip
	local skipAt = r.Folder:GetAttribute("SkipAt") or 0
	local canSkip = t >= Config.Skip.After and skipAt <= 0 and t < Config.FadeOut
	skip.Visible = canSkip
	if canSkip then
		local need = r.Folder:GetAttribute("Need") or 1
		local votes = r.Folder:GetAttribute("Votes") or 0
		skipText.Text = if need > 1 then string.format("%s  %d/%d", TEXT.Skip, votes, need) else TEXT.Skip
		skip.BackgroundColor3 = if r.Voted then Color3.fromRGB(120, 255, 80) else WHITE
		skipStroke.Thickness = if r.Voted then 4 else 3
	end
	fade.BackgroundTransparency = 1 - math.clamp(cover, 0, 1)
end

-- ===== ending: everything back, on every way out (the screen stays black: the results lift it) =====
local function finish(r)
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
	local function safe(fn)
		local ok, err = pcall(fn)
		if not ok then
			warn("[EndingCutscene] restore: " .. tostring(err))
		end
	end
	safe(function()
		for _, leaf in W.Leaves or {} do
			leaf.Model:PivotTo(leaf.Pivot)
		end
	end)
	safe(function()
		if W.Bulk then
			W.Bulk:PivotTo(W.BulkPivot)
			for _, p in W.BulkParts do
				p.LocalTransparencyModifier = 0
				local g = p:FindFirstChildWhichIsA("SurfaceGui")
				if g then
					g.Enabled = true
				end
			end
		end
	end)
	safe(function()
		for _, snd in r.Sounds do
			if snd.Name ~= "WH_Ending_Win" and snd.Name ~= "WH_Ending_Coins" then
				snd:Stop()
			end
			game:GetService("Debris"):AddItem(snd, 6) -- the jingle may ring out over the results
		end
	end)
	safe(function()
		if W.Music and W.Music.Parent then
			W.Music.Volume = W.MusicBase
		end
	end)
	safe(function()
		if W.Grade then
			W.Grade:Destroy()
		end
	end)
	safe(showAll)
	safe(function()
		r.Fx:Destroy() -- the actors, the lights
	end)
	safe(function()
		camera.FieldOfView = W.Fov or 70
	end)
	barTop.Visible = false
	barBottom.Visible = false
	subHolder.Visible = false
	title1.Visible = false
	title2.Visible = false
	skip.Visible = false
	fade.BackgroundTransparency = 0
end

-- ===== one frame =====
local function step(r)
	local folder = r.Folder
	local frozen = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevEndingFreeze") else nil
	if typeof(frozen) ~= "number" and (not folder.Parent or os.clock() - r.BeganAt > Config.Length + 12) then
		finish(r)
		return
	end
	local now = serverNow()
	local t = now - r.StartAt
	local cover = math.max(1 - t / 0.35, (t - Config.FadeOut) / (Config.Length - Config.FadeOut))
	local ends = Config.Length
	local skipAt = folder:GetAttribute("SkipAt") or 0
	if skipAt > 0 then
		cover = math.max(cover, (now - skipAt) / Config.Skip.Fade)
		ends = math.min(ends, skipAt - r.StartAt + Config.Skip.Fade)
	end
	if typeof(frozen) == "number" then
		r.BeganAt = os.clock()
		t = frozen
		cover = 0
	elseif t >= ends then
		finish(r)
		return
	end
	t = math.max(t, 0)

	-- the crew and the officers
	for index = 1, Scene.Actors do
		local a = r.Actors[index]
		local tr = r.Tracks[index]
		if a and tr then
			local eye = (r.Ground[index] or 0.4) + a.Stand + 1.5 * a.Unit
			local pos, yaw, pose = Scene.actorAt(tr, t, index, eye)
			local hit = workspace:Raycast(V(pos.X, 14, pos.Z), V(0, -24, 0), r.Floor)
			local gy = if hit then hit.Position.Y else (r.Ground[index] or 0.4)
			r.Ground[index] = gy
			Rig.apply(a, pose, CFrame.new(pos.X, gy, pos.Z) * CFrame.Angles(0, yaw, 0))
		end
	end
	world(r, t)

	-- the camera
	local pos, aim, fov, shot = Scene.cameraAt(t)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(pos, aim)
	camera.FieldOfView = fov
	if shot ~= r.Shot then
		r.Shot = shot
		local def = Scene.Shots[shot]
		local g = def and Scene.Grades[def.Grade]
		local grade = r.W.Grade
		if grade and g then
			grade.Brightness = g.Brightness
			grade.Contrast = g.Contrast
			grade.Saturation = g.Saturation
			grade.TintColor = g.Tint
			grade.Enabled = true
		end
	end

	screen(r, t, cover)
	audio(r, t)
	if os.clock() >= r.HideAt then
		r.HideAt = os.clock() + 0.5
		hidePass()
	end
	r.LastT = t
end

-- ===== skip =====
local function vote()
	local r = current
	if not r or r.Ended or not skip.Visible or os.clock() - r.VoteAt < Config.Skip.VoteGap + 0.05 then
		return
	end
	local remote = child(ReplicatedStorage, "Remotes", "Ending")
	if remote and remote:IsA("RemoteEvent") then
		r.VoteAt = os.clock()
		r.Voted = not r.Voted
		remote:FireServer("Skip", r.Voted)
	end
end
skip.Activated:Connect(vote)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonB then
		vote()
	end
end)

----------------------------------------------------------------------------------------------------
-- the results screen
----------------------------------------------------------------------------------------------------
local function fmt(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local resultsShown = false
local function showResults(folder)
	if resultsShown then
		return
	end
	resultsShown = true
	local state = ReplicatedStorage:FindFirstChild("EventState")
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	local played = (state and state:GetAttribute("Played")) or 0
	local bonus = folder:GetAttribute("Bonus") or 0
	-- (B, 2026-11-27, release review #24a) this player's own bonus as really added (2x GEMS doubles it: player attribute
	-- WinBonus from EndingService); the folder's Bonus is the base amount, and 0 ("-") in a Studio DevEnding
	local mine = player:GetAttribute("WinBonus")
	if bonus > 0 and typeof(mine) == "number" then
		bonus = mine
	end
	local burnedPct = 100
	if loop then
		-- (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag; user: count it like LOOTED) in bag spots, like LOOTED (was items)
		local total = loop:GetAttribute("TotalSpots") or 0
		local burned = loop:GetAttribute("BurnedSpots") or 0
		burnedPct = if total > 0 then math.floor(burned / total * 100 + 0.5) else 100
	end
	-- the GAME OVER screen's rows (EventController), plus the reward
	statRows[1].Text = string.format("%s   %d:%02d", TEXT.Time, math.floor(played / 60), played % 60)
	statRows[2].Text = string.format("%s   %d%%", TEXT.Burned, burnedPct)
	statRows[3].Text = string.format("%s   %d", TEXT.Events, (state and state:GetAttribute("Count")) or 0)
	statRows[4].Text = string.format("%s   %s", TEXT.Tokens, fmt(player:GetAttribute("Tokens") or 0))
	statRows[5].Text = string.format("%s   %s", TEXT.Gems, fmt(player:GetAttribute("Gems") or 0))
	statRows[6].Text = if bonus > 0 then string.format("%s   +%d %s", TEXT.Bonus, bonus, TEXT.Gems) else string.format("%s   -", TEXT.Bonus)
	statRows[4].TextColor3 = ResultsPanel.Colors.Tokens
	statRows[5].TextColor3 = ResultsPanel.Colors.Gems
	statRows[6].TextColor3 = ResultsPanel.Colors.Bonus
	if folder:GetAttribute("Scene") == "Escape" then -- (B, 2026-12-17) CHRISTMAS: the crate coins of this match
		local earned = player:GetAttribute("XmasEarned")
		statRows[6].Text = string.format("CANDY CANES   +%d", if typeof(earned) == "number" then earned else 0) -- (B, 2026-12-18: the user's currency name)
	end
	player:GetAttributeChangedSignal("Gems"):Connect(function()
		statRows[5].Text = string.format("%s   %s", TEXT.Gems, fmt(player:GetAttribute("Gems") or 0))
	end)
	barTop.Visible = false
	barBottom.Visible = false
	gui.Enabled = true
	modal.Visible = true
	-- behind the screen: a slow turn over the empty vault; the controls stay off
	pcall(function()
		RunService:UnbindFromRenderStep(BIND .. "Results")
	end)
	RunService:BindToRenderStep(BIND .. "Results", Enum.RenderPriority.Last.Value, function()
		local a = os.clock() * 0.07
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = 60
		camera.CFrame = CFrame.lookAt(V(math.sin(a) * 56, 18, -79 + math.cos(a) * 56), V(0, 3, -79)) -- mountain x2 (2026-11-21): was r 40 around z -64
	end)
	-- the CREW block (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5): everyone's stats, awards and the daily
	-- bonus, from the server (EndingService -> Systems/CrewStats), plus INVITE FRIENDS
	local crewJson = folder:GetAttribute("CrewStats")
	if typeof(crewJson) == "string" and crewJson ~= "" and (results :: any).SetCrew then
		local okJ, rows = pcall(function()
			return game:GetService("HttpService"):JSONDecode(crewJson)
		end)
		if okJ and typeof(rows) == "table" then
			(results :: any).SetCrew(rows)
		end
	end
	-- the win jingle rings here when the scene was skipped before it or did not play (Agent A, 2026-11-22)
	local win = Config.Sounds and Config.Sounds.Win
	if not winRang and win and win.Id then
		local snd = Instance.new("Sound")
		snd.SoundId = win.Id
		snd.Volume = win.Volume or 0.8
		local sfx = game:GetService("SoundService"):FindFirstChild("SFX")
		if sfx and sfx:IsA("SoundGroup") then
			snd.SoundGroup = sfx
		end
		snd.Parent = game:GetService("SoundService")
		snd.TimePosition = win.Start or 0
		snd:Play()
		game:GetService("Debris"):AddItem(snd, 6)
	end
	winRang = false
	results.Show()
	-- (A, 2026-11-29 sound pass) Victory stinger on the results, 1.2 s after the win jingle (13.1 s in the scene, or the fallback just above) so they do not stack
	task.delay(1.2, function()
		Feedback.play("Victory")
		Feedback.duck(0.25, 6)
	end)
	TweenService:Create(fade, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
end

local asked = 0
local function ask(what: string, button: TextLabel, text: string)
	if os.clock() - asked < 1.1 then
		return
	end
	asked = os.clock()
	local remote = child(ReplicatedStorage, "Remotes", "Ending")
	if remote and remote:IsA("RemoteEvent") then
		button.Text = text
		message.Text = ""
		remote:FireServer(what)
	end
end
againButton.Activated:Connect(function()
	ask("PlayAgain", againText, TEXT.Restarting)
end)
lobbyButton.Activated:Connect(function()
	ask("Lobby", lobbyText, TEXT.Leaving)
end)
task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Ending", 60)
	if remote and remote:IsA("RemoteEvent") then
		remote.OnClientEvent:Connect(function(kind, key)
			if kind == "Restarting" then
				againText.Text = TEXT.Restarting
			elseif kind == "Leaving" then
				lobbyText.Text = TEXT.Leaving
			elseif kind == "Failed" then
				againText.Text = TEXT.Again
				lobbyText.Text = TEXT.Lobby
				message.Text = TEXT[key] or TEXT.Failed
			end
		end)
	end
end)

----------------------------------------------------------------------------------------------------
-- the ending, from the server's folder
----------------------------------------------------------------------------------------------------
-- (B, 2026-12-17, Christmas update XU-04) the escape (Scene = "Escape"): A's module Shared/Ending/XmasEscape (XU-20:
-- Play(folder, fade) draws from StartAt and returns when it ends), else a placeholder title on the black cover until
-- StartAt + Length, or the crew's skip. The SKIP button (vote(), EndingService's window: StartAt + Skip.After to the
-- end) is up over both, above the black cover.
local function escapeSkip(folder, at: number, length: number)
	local r = { Folder = folder, Ended = false, VoteAt = 0, Voted = false, Escape = true }
	current = r
	skip.ZIndex = 27
	task.spawn(function()
		while not r.Ended and folder.Parent do
			local now = serverNow()
			local skipAt = folder:GetAttribute("SkipAt") or 0
			local can = at > 0 and now >= at + Config.Skip.After and skipAt <= 0 and now < at + length - 0.5
			skip.Visible = can
			if can then
				local need = folder:GetAttribute("Need") or 1
				local votes = folder:GetAttribute("Votes") or 0
				skipText.Text = if need > 1 then string.format("%s  %d/%d", TEXT.Skip, votes, need) else TEXT.Skip
				skip.BackgroundColor3 = if r.Voted then Color3.fromRGB(120, 255, 80) else WHITE
				skipStroke.Thickness = if r.Voted then 4 else 3
			end
			task.wait(0.05)
		end
		skip.Visible = false
	end)
	return r
end

local function playEscapeInner(folder, at: number, length: number)
	local endingFolder = shared:FindFirstChild("Ending")
	local mod = if endingFolder then endingFolder:FindFirstChild("XmasEscape") else nil
	if mod and mod:IsA("ModuleScript") then
		local ok, err = pcall(function()
			require(mod).Play(folder, fade)
		end)
		if ok then
			return
		end
		warn("[EndingCutscene] XmasEscape: " .. tostring(err))
	end
	local holder = frame(gui, "XmasEscapePlaceholder", BLACK, UDim2.fromScale(0.8, 0.24), UDim2.fromScale(0.5, 0.45), Vector2.new(0.5, 0.5))
	holder.BackgroundTransparency = 1
	holder.ZIndex = 25
	local title = label(holder, "Title", "ESCAPE!", HEAVY, GOLD, 3)
	title.ZIndex = 26
	title.Size = UDim2.fromScale(1, 0.6)
	local earned = player:GetAttribute("XmasEarned")
	local sub = label(holder, "Coins", if typeof(earned) == "number" and earned > 0 then string.format("+%d CANDY CANES", earned) else "", BOLD, WHITE, 2)
	sub.ZIndex = 26
	sub.Size = UDim2.fromScale(1, 0.32)
	sub.Position = UDim2.fromScale(0, 0.66)
	local limit = os.clock() + math.max(0, at + length - serverNow()) + 5
	while folder.Parent and os.clock() < limit do
		local skipAt = folder:GetAttribute("SkipAt") or 0
		if serverNow() >= at + length or (skipAt > 0 and serverNow() >= skipAt) then
			break
		end
		task.wait(0.1)
	end
	holder:Destroy()
end

local function playEscape(folder)
	local at = folder:GetAttribute("StartAt") or 0
	local length = folder:GetAttribute("Length") or 0
	local r = escapeSkip(folder, at, length)
	local ok, err = pcall(playEscapeInner, folder, at, length)
	r.Ended = true
	skip.Visible = false
	skip.ZIndex = 1
	if current == r then
		current = nil
	end
	if not ok then
		error(err, 0)
	end
end

local started = false
local function begin(folder)
	if started then
		return
	end
	-- only the heist's players (the folder's attributes come with it)
	local crew = folder:GetAttribute("Crew")
	if typeof(crew) ~= "string" or not table.find(crew:split(","), tostring(player.UserId)) or player:GetAttribute("InGame") ~= true then
		return
	end
	started = true
	local wonAt = folder:GetAttribute("WonAt") or serverNow()
	if folder:GetAttribute("Enabled") ~= false then
		pcall(loadSounds)
	end
	-- 1. the HUD's banner has its moment
	local left = wonAt + Config.Banner - serverNow()
	if left > 0 then
		task.wait(left)
	end
	-- 2. gameplay off, fade to black
	lockGameplay()
	TweenService:Create(fade, TweenInfo.new(Config.Cover), { BackgroundTransparency = 0 }):Play()
	task.wait(Config.Cover)
	fade.BackgroundTransparency = 0
	-- 3. the scene, when the server has one and we are in time for it
	local at = 0
	local escape = folder:GetAttribute("Scene") == "Escape" -- (B, 2026-12-17) CHRISTMAS: the escape instead
	if escape then
		local okE, errE = pcall(playEscape, folder)
		if not okE then
			warn("[EndingCutscene] escape: " .. tostring(errE))
		end
	end
	if not escape and folder:GetAttribute("Enabled") ~= false then
		local t0 = os.clock()
		while folder.Parent and (folder:GetAttribute("StartAt") or 0) <= 0 and os.clock() - t0 < Config.Cast.Deadline + 6 do
			task.wait(0.05)
		end
		at = folder:GetAttribute("StartAt") or 0
	end
	if folder.Parent and at > 0 and (serverNow() < at + Config.Length - 2 or (IS_STUDIO and typeof(ReplicatedStorage:GetAttribute("DevEndingFreeze")) == "number")) then
		local ok, r = pcall(build, folder)
		if ok and r then
			r.StartAt = at
			r.BeganAt = os.clock()
			current = r
			while serverNow() < at do
				task.wait()
			end
			subShown = ""
			subText.Text = ""
			barTop.Visible = true
			barBottom.Visible = true
			subHolder.Visible = true
			hidePass()
			RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value, function()
				local fine, err = pcall(step, r)
				if not fine then
					warn("[EndingCutscene] " .. tostring(err))
					finish(r)
				end
			end)
			local limit = os.clock() + Config.Length + 10
			while not r.Ended and (os.clock() < limit or (IS_STUDIO and typeof(ReplicatedStorage:GetAttribute("DevEndingFreeze")) == "number")) do
				task.wait(0.05)
			end
			if not r.Ended then
				finish(r)
			end
		else
			warn("[EndingCutscene] build: " .. tostring(r))
			local fx = workspace:FindFirstChild("WH_EndingFx")
			if fx then
				fx:Destroy()
			end
		end
	end
	-- 4. the results, on every way here
	if sounds then
		for _, snd in sounds do
			game:GetService("Debris"):AddItem(snd, 6)
		end
	end
	showResults(folder)
end

local function watch(f)
	if f.Name == "EndingScene" and f:IsA("Folder") then
		task.spawn(function()
			local ok, err = pcall(begin, f)
			if not ok then
				warn("[EndingCutscene] " .. tostring(err))
				if current then
					finish(current)
				end
				if started then
					lockGameplay()
					pcall(showResults, f)
				end
			end
		end)
	end
end
ReplicatedStorage.ChildAdded:Connect(watch)
local existing = ReplicatedStorage:FindFirstChild("EndingScene")
if existing then
	watch(existing)
end
