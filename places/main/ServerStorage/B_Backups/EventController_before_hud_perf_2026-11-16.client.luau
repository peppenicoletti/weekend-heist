--!strict
-- EventController (Agent B, 2026-11-16): client side of the world events (record B-2026-11-16-world-events; server:
-- EventService + Systems/EventSystem, EnemySystem, LifeSystem; numbers in Shared.Events.EventConfig).
--   * Tells the server when PLAY is pressed (EventAction "Started"; MainMenu sets InMenu false).
--   * Banner under the vault bar: the warning countdown, then the event (rain time left and what you picked up, guards
--     left, the juggernaut's health bar), a big centre title when an event starts and when a bad one is beaten.
--   * Health bar above the slots (shown when hurt or during a bad event), red screen edges and a shake when hit, a knock
--     back from the juggernaut, low-health pulse.
--   * Rains: the server sends this player's drops (tokens: the user's Token.glb, Assets.Events.Token; gems: the vault's own
--     Assets.Diamond); they fall with a shadow on the floor, land with a bounce, spin; walking
--     close pulls them in (magnet) and collects them (sent to the server in batches, it checks and pays).
--   * Enemies: health bars over guards, a white flash when hit, a red "!" when a guard raises the baton, "-$" when it
--     steals, KO burst; the police guards (2026-11-16) are animated here by Shared.Events.PoliceRig (walk / run / idle,
--     shoot, death) and a red laser from their pistol shows who is aiming at whom before a burst; every shot has a
--     flash, a tracer and its sound; the juggernaut's attacks are drawn on the floor first (circle for the slam, line for the charge,
--     LihFolk AoE telegraph layers) and the slam sends a shock wave. The juggernaut (2026-11-16) is the user's
--     PoliceJuggernaut, animated with its own VFX by Shared.Events.JuggernautRig (the package's red dashed telegraphs
--     sit on top of a "Soft" progress fill here); its suppressive FIRE gets bullet hits in the zone and gun sounds, a
--     wasted charge a "STUNNED!" call.
--   * Out of the game: "YOU'RE OUT" and a spectator camera on the players still in (arrows / A D to switch);
--     GAME OVER screen with the run's numbers and PLAY AGAIN (EventAction "PlayAgain").

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")

local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig"))
-- the police guards' animations (the user's PoliceNPC package, played here on every client)
local PoliceRig = require(ReplicatedStorage.Shared.Events:WaitForChild("PoliceRig"))
local LOOP_RATE = 0.55 / EventConfig.Guard.ShotInterval -- ShootLoop (0.55 s) slowed to the server's shot rhythm
-- the juggernaut's animations and VFX (the user's PoliceJuggernaut package, played here on every client)
local JuggernautRig = require(ReplicatedStorage.Shared.Events:WaitForChild("JuggernautRig"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local fx = remotes:WaitForChild("EventFx") :: RemoteEvent
local action = remotes:WaitForChild("EventAction") :: RemoteEvent
local state = ReplicatedStorage:WaitForChild("EventState") :: Folder

local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
local STUD = "rbxassetid://3014551673" -- the Folk Stud UI stud tile (FolkStudUI)
local hex = Color3.fromHex
local PAL: { [string]: { Color3 } } = {
	gold = { hex("FFE600"), hex("FF8A00"), hex("B85A00") },
	blue = { hex("00BFFF"), hex("0062FF"), hex("003BB3") },
	red = { hex("FF1F2A"), hex("D8000F"), hex("8A0010") },
	purple = { hex("CC00FF"), hex("8A00F0"), hex("5E00B0") },
	lime = { hex("8CFF00"), hex("12E600"), hex("00A81A") },
}
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local GOLD = hex("FFC830")

----------------------------------------------------------------------------------------------------
-- small helpers
----------------------------------------------------------------------------------------------------

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0
	end
	o.Parent = parent
	return o
end

local function label(parent: Instance, name: string, text: string, size: number, color: Color3?, props: { [string]: any }?): TextLabel
	local l = new("TextLabel", {
		Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = text, TextSize = size, TextColor3 = color or WHITE,
		Size = UDim2.new(1, 0, 0, size * 1.25), TextXAlignment = Enum.TextXAlignment.Center,
	}, parent)
	new("UIStroke", { Thickness = if size >= 28 then 3.7 else 2.4, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	return l
end

local function gradient(o: GuiObject, pal: { Color3 })
	o.BackgroundColor3 = WHITE
	local g = o:FindFirstChildOfClass("UIGradient") or new("UIGradient", { Rotation = 90 }, o)
	g.Color = ColorSequence.new(pal[1], pal[2])
end

local function fmt(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function inMenu(): boolean
	return player:GetAttribute("InMenu") == true
end

local function myRoot(): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

----------------------------------------------------------------------------------------------------
-- sounds
----------------------------------------------------------------------------------------------------

local sfxGroup = SoundService:FindFirstChild("SFX")
local lastTake: { [string]: number } = {}
local function play(name: string, at: (Instance | Vector3)?, volMul: number?)
	local s = (EventConfig.Sounds :: any)[name]
	if not s then
		return
	end
	local ids = s.Ids
	local i = math.random(#ids)
	if #ids > 1 and i == lastTake[name] then
		i = i % #ids + 1
	end
	lastTake[name] = i
	local snd = Instance.new("Sound")
	snd.SoundId = ids[i]
	snd.Volume = s.Volume * (volMul or 1)
	snd.PlaybackSpeed = (s.Speed or 1) * (1 + (math.random() - 0.5) * 0.06)
	if s.Start or s.Cut then
		local start = s.Start or 0
		snd.PlaybackRegionsEnabled = true
		snd.PlaybackRegion = NumberRange.new(start, start + (s.Cut or 30))
		snd.TimePosition = start
	end
	if sfxGroup and sfxGroup:IsA("SoundGroup") then
		snd.SoundGroup = sfxGroup
	end
	local parent: Instance = SoundService
	if typeof(at) == "Vector3" then
		local a = Instance.new("Attachment")
		a.WorldPosition = at
		a.Parent = workspace.Terrain
		Debris:AddItem(a, 6)
		parent = a
	elseif typeof(at) == "Instance" then
		parent = at
	end
	if parent ~= SoundService then
		snd.RollOffMode = Enum.RollOffMode.InverseTapered
		snd.RollOffMinDistance = 10
		snd.RollOffMaxDistance = 160
	end
	snd.Parent = parent
	snd:Play()
	Debris:AddItem(snd, 8)
end

task.spawn(function()
	local list: { Instance } = {}
	for _, s in EventConfig.Sounds do
		for _, id in s.Ids do
			local snd = Instance.new("Sound")
			snd.SoundId = id
			table.insert(list, snd)
		end
	end
	pcall(function()
		ContentProvider:PreloadAsync(list)
	end)
end)

----------------------------------------------------------------------------------------------------
-- "in the game": PLAY pressed (or no menu at all)
----------------------------------------------------------------------------------------------------

local function sendStarted()
	action:FireServer("Started")
end
player:GetAttributeChangedSignal("InMenu"):Connect(function()
	if player:GetAttribute("InMenu") == false then
		sendStarted()
	end
end)
task.delay(4, function()
	if player:GetAttribute("InMenu") ~= true then
		sendStarted()
	end
end)

----------------------------------------------------------------------------------------------------
-- the screen
----------------------------------------------------------------------------------------------------

local gui = new("ScreenGui", { Name = "WH_Events", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 4, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)

-- red screen edges (hit flash, low-health pulse)
local vignette = new("Frame", { Name = "Vignette", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 1 }, gui)
local edges: { Frame } = {}
for _, e in { { "Top", UDim2.new(1, 0, 0.22, 0), UDim2.fromScale(0, 0), 90 }, { "Bottom", UDim2.new(1, 0, 0.22, 0), UDim2.fromScale(0, 0.78), -90 }, { "Left", UDim2.new(0.16, 0, 1, 0), UDim2.fromScale(0, 0), 0 }, { "Right", UDim2.new(0.16, 0, 1, 0), UDim2.fromScale(0.84, 0), 180 } } do
	local f = new("Frame", { Name = e[1], BackgroundColor3 = hex("FF0A14"), BackgroundTransparency = 1, Size = e[2], Position = e[3], ZIndex = 1 }, vignette)
	new("UIGradient", { Rotation = e[4], Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) }) }, f)
	table.insert(edges, f)
end
local vignetteLevel = 0 -- 0..1, decays
local function setVignette(a: number)
	for _, f in edges do
		f.BackgroundTransparency = 1 - math.clamp(a, 0, 1)
	end
end

-- banner under the vault bar
local banner = new("Frame", { Name = "Banner", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, -120), Size = UDim2.fromOffset(470, 74), ZIndex = 10 }, gui)
new("UICorner", { CornerRadius = UDim.new(0, 16) }, banner)
local bannerStroke = new("UIStroke", { Thickness = 4, Color = BLACK }, banner)
local bannerScale = new("UIScale", { Scale = 1 }, banner)
new("ImageLabel", { Name = "Studs", BackgroundTransparency = 1, Image = STUD, ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(28, 28), ImageTransparency = 0.86, Size = UDim2.fromScale(1, 1), ZIndex = 10 }, banner)
local bannerIcon = new("Frame", { Name = "Icon", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 38, 0.5, 0), Size = UDim2.fromOffset(52, 52), BackgroundColor3 = WHITE, ZIndex = 11 }, banner)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, bannerIcon)
new("UIStroke", { Thickness = 3.5, Color = BLACK }, bannerIcon)
local bannerIconText = label(bannerIcon, "Glyph", "$", 34, BLACK, { Size = UDim2.fromScale(1, 1), ZIndex = 12 })
bannerIconText:FindFirstChildOfClass("UIStroke"):Destroy()
local bannerTitle = label(banner, "Title", "", 30, WHITE, { Position = UDim2.new(0, 72, 0, 4), Size = UDim2.new(1, -84, 0, 36), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 })
local bannerSub = label(banner, "Sub", "", 19, WHITE, { Position = UDim2.new(0, 72, 0, 40), Size = UDim2.new(1, -84, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12 })
local bossBar = new("Frame", { Name = "BossBar", Position = UDim2.new(0, 72, 0, 44), Size = UDim2.new(1, -88, 0, 20), BackgroundColor3 = hex("1A0A14"), Visible = false, ZIndex = 12 }, banner)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, bossBar)
new("UIStroke", { Thickness = 2.5, Color = BLACK }, bossBar)
local bossGhost = new("Frame", { Name = "Ghost", Size = UDim2.fromScale(1, 1), BackgroundColor3 = hex("FFF2B0"), ZIndex = 13 }, bossBar)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, bossGhost)
local bossFill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), ZIndex = 14 }, bossBar)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, bossFill)
gradient(bossFill, PAL.red)
local bossText = label(bossBar, "Text", "", 15, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 15 })
local bannerShown = false
local bannerPal = "gold"
local function showBanner(on: boolean)
	if on == bannerShown then
		return
	end
	bannerShown = on
	TweenService:Create(banner, TweenInfo.new(if on then 0.45 else 0.3, if on then Enum.EasingStyle.Back else Enum.EasingStyle.Quad, if on then Enum.EasingDirection.Out else Enum.EasingDirection.In), {
		Position = UDim2.new(0.5, 0, 0, if on then 96 else -120),
	}):Play()
end
local ICON = { TokenRain = "$", GemRain = "\u{25C6}", GuardRaid = "!", Juggernaut = "!!" }
local function styleBanner(id: string)
	local ev = EventConfig.Events[id]
	if not ev then
		return
	end
	bannerPal = ev.Color
	gradient(banner, PAL[ev.Color] or PAL.gold)
	bannerStroke.Color = BLACK
	bannerTitle.Text = ev.Name
	bannerIconText.Text = ICON[id] or "?"
	bannerIconText.TextColor3 = (PAL[ev.Color] or PAL.gold)[3]
end

-- big centre title
local bigTitle = label(gui, "BigTitle", "", 64, WHITE, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.36), Size = UDim2.fromOffset(900, 80), TextTransparency = 1, ZIndex = 20 })
local bigSub = label(gui, "BigSub", "", 26, WHITE, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.36), Size = UDim2.fromOffset(900, 32), TextTransparency = 1, ZIndex = 20 })
bigSub.Position = UDim2.new(0.5, 0, 0.36, 52)
local bigScale = new("UIScale", { Scale = 1 }, bigTitle)
local bigToken = 0
local function bigText(text: string, sub: string, color: Color3)
	bigToken += 1
	local my = bigToken
	bigTitle.Text = text
	bigTitle.TextColor3 = color
	bigSub.Text = sub
	for _, l in { bigTitle, bigSub } do
		l.TextTransparency = 0
		local st = l:FindFirstChildOfClass("UIStroke")
		if st then
			st.Transparency = 0
		end
	end
	bigScale.Scale = 0.4
	TweenService:Create(bigScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(1.9, function()
		if my ~= bigToken then
			return
		end
		for _, l in { bigTitle, bigSub } do
			TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
			local st = l:FindFirstChildOfClass("UIStroke")
			if st then
				TweenService:Create(st, TweenInfo.new(0.5), { Transparency = 1 }):Play()
			end
		end
	end)
end

-- floating "+25 TOKENS" / "-$120 STOLEN!"
local popRow = 0
local function popup(text: string, color: Color3, size: number?)
	popRow = (popRow + 1) % 4
	local l = label(gui, "Popup", text, size or 26, color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, (popRow - 1.5) * 40, 0.66, 0), Size = UDim2.fromOffset(500, 34), ZIndex = 45 })
	local st = l:FindFirstChildOfClass("UIStroke")
	local scale = new("UIScale", { Scale = 0.5 }, l)
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(l, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = l.Position - UDim2.fromOffset(0, 70) }):Play()
	task.delay(0.9, function()
		TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		if st then
			TweenService:Create(st, TweenInfo.new(0.5), { Transparency = 1 }):Play()
		end
	end)
	Debris:AddItem(l, 1.5)
end

-- health bar above the slots
local hp = new("Frame", { Name = "Health", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -112), Size = UDim2.fromOffset(240, 26), BackgroundColor3 = hex("1A0A12"), BackgroundTransparency = 0, ZIndex = 8 }, gui)
new("UICorner", { CornerRadius = UDim.new(0, 10) }, hp)
local hpStroke = new("UIStroke", { Thickness = 3, Color = BLACK }, hp)
local hpGhost = new("Frame", { Name = "Ghost", Size = UDim2.fromScale(1, 1), BackgroundColor3 = hex("FFF2B0"), ZIndex = 9 }, hp)
new("UICorner", { CornerRadius = UDim.new(0, 10) }, hpGhost)
local hpFill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), ZIndex = 10 }, hp)
new("UICorner", { CornerRadius = UDim.new(0, 10) }, hpFill)
gradient(hpFill, { hex("FF4A5A"), hex("D8000F") })
local hpText = label(hp, "Text", "\u{2665} 100", 17, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 11 })
local hpGroup = new("CanvasGroup", { Name = "HealthGroup", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), GroupTransparency = 1, ZIndex = 8 }, gui)
hp.Parent = hpGroup
local hpShownAt = -10
local ghostFrac = 1

-- out / spectate
local outScreen = new("Frame", { Name = "Out", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 30 }, gui)
local outShade = new("Frame", { BackgroundColor3 = BLACK, BackgroundTransparency = 0.45, Size = UDim2.new(1, 0, 0, 200), Position = UDim2.new(0, 0, 1, -200), ZIndex = 30 }, outScreen)
new("UIGradient", { Rotation = -90, Transparency = NumberSequence.new(0, 1) }, outShade)
local outTitle = label(outScreen, "Title", "YOU'RE OUT!", 56, hex("FF3040"), { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -120), Size = UDim2.fromOffset(700, 70), ZIndex = 31 })
local outSub = label(outScreen, "Sub", "", 24, WHITE, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -80), Size = UDim2.fromOffset(700, 30), ZIndex = 31 })
local function arrowButton(name: string, text: string, x: number): TextButton
	local b = new("TextButton", { Name = name, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, x, 1, -26), Size = UDim2.fromOffset(64, 44), Text = "", AutoButtonColor = true, ZIndex = 31 }, outScreen)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, b)
	new("UIStroke", { Thickness = 3, Color = BLACK }, b)
	gradient(b, PAL.gold)
	label(b, "T", text, 26, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 32 })
	return b
end
local prevButton = arrowButton("Prev", "\u{25C0}", -60)
local nextButton = arrowButton("Next", "\u{25B6}", 60)
local freeMouse = new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true, Visible = false }, gui)

-- game over
local over = new("Frame", { Name = "GameOver", BackgroundColor3 = BLACK, BackgroundTransparency = 0.4, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 40 }, gui)
local panel = new("Frame", { Name = "Panel", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(520, 400), ZIndex = 41 }, over)
new("UICorner", { CornerRadius = UDim.new(0, 22) }, panel)
new("UIStroke", { Thickness = 5, Color = BLACK }, panel)
gradient(panel, { hex("2A1036"), hex("12061A") })
new("ImageLabel", { BackgroundTransparency = 1, Image = STUD, ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(28, 28), ImageTransparency = 0.9, Size = UDim2.fromScale(1, 1), ZIndex = 41 }, panel)
local overScale = new("UIScale", { Scale = 1 }, panel)
label(panel, "Title", "GAME OVER", 58, hex("FF3040"), { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 70), ZIndex = 42 })
local statRows: { TextLabel } = {}
for i = 1, 5 do
	local row = label(panel, "Stat" .. i, "", 24, WHITE, { Position = UDim2.fromOffset(0, 96 + (i - 1) * 40), Size = UDim2.new(1, 0, 0, 32), ZIndex = 42 })
	table.insert(statRows, row)
end
local againButton = new("TextButton", { Name = "PlayAgain", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.fromOffset(280, 62), Text = "", AutoButtonColor = true, Modal = true, ZIndex = 42 }, panel)
new("UICorner", { CornerRadius = UDim.new(0, 16) }, againButton)
new("UIStroke", { Thickness = 4, Color = BLACK }, againButton)
gradient(againButton, PAL.gold)
local againText = label(againButton, "T", "PLAY AGAIN", 30, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 43 })

----------------------------------------------------------------------------------------------------
-- camera shake (added after the camera scripts, removed before the next frame's)
----------------------------------------------------------------------------------------------------

local shakeUntil, shakeAmp = 0, 0
local shakeOffset = CFrame.identity
local function shake(amp: number, time: number)
	if amp > shakeAmp or os.clock() > shakeUntil then
		shakeAmp = amp
	end
	shakeUntil = math.max(shakeUntil, os.clock() + time)
end
RunService:BindToRenderStep("WH_EventShakeUndo", Enum.RenderPriority.Camera.Value - 1, function()
	if shakeOffset ~= CFrame.identity then
		camera.CFrame = camera.CFrame * shakeOffset:Inverse()
		shakeOffset = CFrame.identity
	end
end)
RunService:BindToRenderStep("WH_EventShake", Enum.RenderPriority.Camera.Value + 2, function()
	local now = os.clock()
	if now < shakeUntil then
		local k = shakeAmp * math.clamp((shakeUntil - now) * 4, 0, 1)
		shakeOffset = CFrame.Angles(math.rad((math.random() - 0.5) * k), math.rad((math.random() - 0.5) * k), 0)
		camera.CFrame = camera.CFrame * shakeOffset
	end
end)

----------------------------------------------------------------------------------------------------
-- world effects folder
----------------------------------------------------------------------------------------------------

local fxFolder = Instance.new("Folder")
fxFolder.Name = "WH_EventFx"
fxFolder.Parent = workspace

local function fxPart(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.Neon
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = fxFolder
	return p
end

-- little cubes thrown out of a point (gravity, shrink)
type Bit = { P: BasePart, V: Vector3, Born: number, Life: number, Size: Vector3, Spin: CFrame }
local bits: { Bit } = {}
local function burst(at: Vector3, count: number, colors: { Color3 }, speed: number, size: number, life: number, up: number?)
	for _ = 1, count do
		if #bits > 160 then
			break
		end
		local dir = Vector3.new(math.random() - 0.5, (up or 0.6) + math.random() * 0.6, math.random() - 0.5).Unit
		local s = Vector3.one * size * (0.7 + math.random() * 0.6)
		local p = fxPart(s, CFrame.new(at), colors[math.random(#colors)])
		table.insert(bits, { P = p, V = dir * speed * (0.6 + math.random() * 0.7), Born = os.clock(), Life = life * (0.7 + math.random() * 0.6), Size = s, Spin = CFrame.Angles(math.random() * 0.3, math.random() * 0.3, math.random() * 0.3) })
	end
end
local function stepBits(dt: number)
	local now = os.clock()
	for i = #bits, 1, -1 do
		local b = bits[i]
		local age = now - b.Born
		if age >= b.Life then
			b.P:Destroy()
			table.remove(bits, i)
		else
			b.V -= Vector3.new(0, 40 * dt, 0)
			b.P.CFrame = (b.P.CFrame + b.V * dt) * b.Spin
			b.P.Size = b.Size * (1 - age / b.Life)
		end
	end
end

-- a flat ring that grows and fades (shock waves, landings)
local function ring(at: Vector3, from: number, to: number, time: number, color: Color3, width: number?)
	local anchor = fxPart(Vector3.one * 0.1, CFrame.new(at + Vector3.new(0, 0.12, 0)), color)
	anchor.Transparency = 1
	local a = new("CylinderHandleAdornment", { Adornee = anchor, CFrame = CFrame.Angles(math.rad(90), 0, 0), Height = 0.08, Radius = from, InnerRadius = math.max(0, from - (width or 0.8)), Color3 = color, Transparency = 0.15, AlwaysOnTop = false }, anchor)
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local x = math.clamp((os.clock() - t0) / time, 0, 1)
		local r = from + (to - from) * (1 - (1 - x) ^ 3)
		a.Radius = r
		a.InnerRadius = math.max(0, r - (width or 0.8))
		a.Transparency = 0.15 + 0.85 * x
		if x >= 1 then
			conn:Disconnect()
			anchor:Destroy()
		end
	end)
end

----------------------------------------------------------------------------------------------------
-- rains: falling drops, magnet, pickups
----------------------------------------------------------------------------------------------------

type Drop = {
	Id: string, Kind: string, Value: number, Big: boolean, Pos: Vector3, From: Vector3, Fall: number, Born: number,
	Expire: number, Model: Model, Main: BasePart, Shadow: BasePart?, State: string, MagnetAt: number, MagnetFrom: Vector3, Phase: number,
}
local drops: { Drop } = {}
local pending: { string } = {}
local collectedValue = { Token = 0, Gem = 0 }
local rainKind: string? = nil
local MAX_DROPS = 140

-- the drops' models (user 2026-11-16): the token is the user's Token.glb (ReplicatedStorage.Assets.Events.Token, a casino
-- chip standing up, 3 studs), the gem is the vault mountain's own diamond (ReplicatedStorage.Assets.Diamond); the parts
-- below are only a fallback if an asset is missing
local assetsFolder = ReplicatedStorage:WaitForChild("Assets", 10)
local eventAssets = assetsFolder and assetsFolder:WaitForChild("Events", 10)
local tokenTemplate = eventAssets and eventAssets:FindFirstChild("Token")
local gemTemplate = assetsFolder and assetsFolder:FindFirstChild("Diamond")
local TOKEN_SIZE = 2 -- studs across (the asset is 3)
local GEM_SIZE = 1.9

local function buildDrop(kind: string, big: boolean): (Model, BasePart)
	local m = Instance.new("Model")
	local k = if big then 1.45 else 1
	local main: BasePart
	if kind == "Token" and tokenTemplate and tokenTemplate:IsA("Model") then
		m = tokenTemplate:Clone()
		m:ScaleTo(TOKEN_SIZE / 3 * k)
		main = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart") :: BasePart
	elseif kind == "Gem" and gemTemplate and gemTemplate:IsA("BasePart") then
		local gem = gemTemplate:Clone()
		gem.Anchored = true
		gem.CanCollide = false
		gem.CanQuery = false
		gem.CanTouch = false
		gem.CastShadow = false
		gem.Size = gem.Size * (GEM_SIZE / math.max(gem.Size.X, gem.Size.Z)) * k
		gem.Parent = m
		m.PrimaryPart = gem
		main = gem
	elseif kind == "Token" then
		-- a gold casino chip on its edge, a bright inlay ring
		local chip = fxPart(Vector3.new(0.28, 1.7, 1.7) * k, CFrame.identity, if big then hex("FF9A1A") else hex("FFC21A"), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		chip.Parent = m
		local inlay = fxPart(Vector3.new(0.32, 1.05, 1.05) * k, CFrame.identity, hex("FFF3A0"), Enum.Material.Neon, Enum.PartType.Cylinder)
		inlay.Name = "Inlay"
		inlay.Parent = m
		main = chip
	else
		-- a cut gem: a cube standing on a corner
		local gem = fxPart(Vector3.new(1.05, 1.05, 1.05) * k, CFrame.identity, if big then hex("FF4FD8") else hex("38C8FF"), Enum.Material.Neon)
		gem.Transparency = 0.1
		gem.Parent = m
		local core = fxPart(Vector3.new(0.6, 0.6, 0.6) * k, CFrame.identity, WHITE, Enum.Material.Neon)
		core.Name = "Core"
		core.Parent = m
		main = gem
	end
	if big then
		new("PointLight", { Color = if kind == "Token" then GOLD else hex("7FE6FF"), Range = 9, Brightness = 1.6 }, main)
	end
	if not m.PrimaryPart then
		m.PrimaryPart = main
	end
	m.Parent = fxFolder
	return m, main
end

local function placeDrop(d: Drop, cf: CFrame)
	d.Model:PivotTo(cf)
end

local function addDrops(list: { any })
	local now = os.clock()
	for _, info in list do
		if #drops >= MAX_DROPS then
			break
		end
		local kind = info.Kind
		local m, main = buildDrop(kind, info.Big == true)
		local pos = info.Pos :: Vector3
		local from = if typeof(info.From) == "Vector3" then info.From else pos + Vector3.new(math.random(-6, 6), 46, math.random(-6, 6))
		-- a shadow on the floor that grows as the drop comes down
		local shadow = fxPart(Vector3.new(0.06, 2.4, 2.4), CFrame.new(pos + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90)), BLACK, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		shadow.Transparency = 1
		local d: Drop = {
			Id = info.Id, Kind = kind, Value = info.Value, Big = info.Big == true, Pos = pos + Vector3.new(0, 1.3, 0), From = from,
			Fall = info.Fall or 1.3, Born = now, Expire = now + (info.Life or 30), Model = m, Main = main, Shadow = shadow,
			State = "Fall", MagnetAt = 0, MagnetFrom = pos, Phase = math.random() * 6,
		}
		placeDrop(d, CFrame.new(from))
		table.insert(drops, d)
	end
end

local function flushPending()
	if #pending > 0 then
		action:FireServer("Collect", pending)
		pending = {}
	end
end

local function collect(d: Drop)
	d.State = "Gone"
	table.insert(pending, d.Id)
	collectedValue[d.Kind] = (collectedValue[d.Kind] or 0) + d.Value
	play(if d.Kind == "Token" then "TokenPickup" else "GemPickup", nil, if d.Big then 1.2 else 0.85)
	burst(d.Main.Position, if d.Big then 8 else 4, if d.Kind == "Token" then { GOLD, hex("FFF3A0") } else { hex("38C8FF"), WHITE, hex("FF4FD8") }, 9, 0.18, 0.4)
	popup(string.format("+%s %s", fmt(d.Value), if d.Kind == "Token" then "TOKENS" else (if d.Value == 1 then "GEM" else "GEMS")), if d.Kind == "Token" then GOLD else hex("7FE6FF"), if d.Big then 30 else 22)
	d.Model:Destroy()
	if d.Shadow then
		d.Shadow:Destroy()
	end
end

local flushAt = 0
local function stepDrops(now: number)
	local root = myRoot()
	local me = if root then root.Position else nil
	for i = #drops, 1, -1 do
		local d = drops[i]
		if d.State == "Gone" then
			table.remove(drops, i)
			continue
		end
		local age = now - d.Born
		if now >= d.Expire then
			d.Model:Destroy()
			if d.Shadow then
				d.Shadow:Destroy()
			end
			table.remove(drops, i)
			continue
		end
		local spin = CFrame.Angles(0, now * 3 + d.Phase, 0)
		if d.State == "Fall" then
			local x = math.clamp(age / d.Fall, 0, 1)
			local e = x * x
			local pos = d.From:Lerp(d.Pos, e) + Vector3.new(0, math.sin(x * math.pi) * 2, 0)
			placeDrop(d, CFrame.new(pos) * spin)
			if d.Shadow then
				d.Shadow.Transparency = 1 - 0.55 * x
				d.Shadow.Size = Vector3.new(0.06, 0.8 + 1.8 * x, 0.8 + 1.8 * x)
			end
			if x >= 1 then
				d.State = "Idle"
				if d.Shadow then
					d.Shadow:Destroy()
					d.Shadow = nil
				end
				ring(d.Pos - Vector3.new(0, 1.2, 0), 0.4, 2.6, 0.35, if d.Kind == "Token" then GOLD else hex("38C8FF"), 0.35)
			end
		elseif d.State == "Idle" then
			local bounce = math.max(0, 1 - (age - d.Fall) / 0.35)
			local bob = math.sin(now * 3 + d.Phase) * 0.18 + math.abs(math.sin((age - d.Fall) * 12)) * bounce * 0.9
			local left = d.Expire - now
			local blink = left < 3 and math.floor(left * 6) % 2 == 0
			for _, p in d.Model:GetChildren() do
				if p:IsA("BasePart") then
					p.LocalTransparencyModifier = if blink then 0.7 else 0
				end
			end
			placeDrop(d, CFrame.new(d.Pos + Vector3.new(0, bob, 0)) * spin)
			if me and not inMenu() and player:GetAttribute("Eliminated") ~= true then
				local rel = d.Pos - me
				if Vector3.new(rel.X, 0, rel.Z).Magnitude <= EventConfig.Rain.Magnet and math.abs(rel.Y) < 7 then
					d.State = "Magnet"
					d.MagnetAt = now
					d.MagnetFrom = d.Main.Position
				end
			end
		elseif d.State == "Magnet" then
			if not me then
				d.State = "Idle"
			else
				local t = now - d.MagnetAt
				local x = math.clamp(t / 0.28, 0, 1)
				local target = me + Vector3.new(0, 0.5, 0)
				local pos = d.MagnetFrom:Lerp(target, x * x * x)
				placeDrop(d, CFrame.new(pos) * spin)
				if x >= 1 or (pos - target).Magnitude < 1.2 then
					collect(d)
					table.remove(drops, i)
				end
			end
		end
	end
	if now >= flushAt then
		flushAt = now + 0.15
		flushPending()
	end
end

----------------------------------------------------------------------------------------------------
-- enemies: bars, hit flash, wind-up "!", steals, KO
----------------------------------------------------------------------------------------------------

type EnemyView = { Model: Model, Bar: Frame?, Fill: Frame?, Billboard: BillboardGui?, Highlight: Highlight?, Kind: string, Bang: BillboardGui?, Rig: any?, Laser: BasePart?, JRig: any? }
local enemyViews: { [Model]: EnemyView } = {}
local enemiesFolder = workspace:WaitForChild("WH_Enemies", 30)

local function headOf(model: Model): BasePart?
	local h = model:FindFirstChild("Head")
	return if h and h:IsA("BasePart") then h else nil
end

local function viewFor(model: Model): EnemyView?
	local v = enemyViews[model]
	if v then
		return v
	end
	local kind = model:GetAttribute("WH_Enemy")
	if typeof(kind) ~= "string" then
		return nil
	end
	v = { Model = model, Kind = kind }
	enemyViews[model] = v
	if model:GetAttribute("Rig") == "Police" then
		local interval = model:GetAttribute("ShotInterval")
		v.Rig = PoliceRig.new(model, if typeof(interval) == "number" and interval > 0 then 0.55 / interval else LOOP_RATE)
	elseif model:GetAttribute("Rig") == "Juggernaut" then
		v.JRig = JuggernautRig.new(model)
	end
	local head = headOf(model)
	if head and kind == "Guard" then
		local bb = new("BillboardGui", { Name = "WH_Bar", Adornee = head, Size = UDim2.fromOffset(86, 26), StudsOffsetWorldSpace = Vector3.new(0, 2.4, 0), AlwaysOnTop = true, MaxDistance = 110, LightInfluence = 0, ResetOnSpawn = false }, playerGui)
		label(bb, "Name", "GUARD", 13, hex("BFD4FF"), { Size = UDim2.new(1, 0, 0, 14) })
		local bar = new("Frame", { Position = UDim2.fromOffset(0, 15), Size = UDim2.new(1, 0, 0, 10), BackgroundColor3 = hex("1A0A12") }, bb)
		new("UICorner", { CornerRadius = UDim.new(0, 5) }, bar)
		new("UIStroke", { Thickness = 2, Color = BLACK }, bar)
		local fill = new("Frame", { Size = UDim2.fromScale(1, 1) }, bar)
		new("UICorner", { CornerRadius = UDim.new(0, 5) }, fill)
		gradient(fill, PAL.red)
		v.Billboard, v.Bar, v.Fill = bb, bar, fill
	end
	local function refresh()
		local h, m = model:GetAttribute("Health"), model:GetAttribute("MaxHealth")
		if v and v.Fill and typeof(h) == "number" and typeof(m) == "number" and m > 0 then
			TweenService:Create(v.Fill, TweenInfo.new(0.15), { Size = UDim2.fromScale(math.clamp(h / m, 0, 1), 1) }):Play()
		end
	end
	model:GetAttributeChangedSignal("Health"):Connect(refresh)
	refresh()
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) then
			if v and v.Billboard then
				v.Billboard:Destroy()
			end
			if v and v.Bang then
				v.Bang:Destroy()
			end
			if v and v.Laser then
				v.Laser:Destroy()
			end
			enemyViews[model] = nil
		end
	end)
	return v
end

if enemiesFolder then
	for _, m in enemiesFolder:GetChildren() do
		if m:IsA("Model") then
			task.defer(viewFor, m)
		end
	end
	enemiesFolder.ChildAdded:Connect(function(m)
		if m:IsA("Model") then
			task.wait(0.2)
			viewFor(m)
		end
	end)
end

local function flash(model: Model, color: Color3)
	local v = viewFor(model)
	if not v then
		return
	end
	local h = v.Highlight
	if not h or not h.Parent then
		h = new("Highlight", { Adornee = model, DepthMode = Enum.HighlightDepthMode.Occluded, OutlineTransparency = 1, FillTransparency = 1 }, model)
		v.Highlight = h
	end
	local hl = h :: Highlight
	hl.FillColor = color
	hl.FillTransparency = 0.25
	TweenService:Create(hl, TweenInfo.new(0.18), { FillTransparency = 1 }):Play()
end

local function bang(model: Model, time: number)
	local v = viewFor(model)
	local head = headOf(model)
	if not v or not head then
		return
	end
	if v.Bang then
		v.Bang:Destroy()
	end
	local bb = new("BillboardGui", { Name = "WH_Bang", Adornee = head, Size = UDim2.fromOffset(60, 60), StudsOffsetWorldSpace = Vector3.new(0, 4 * model:GetScale(), 0), AlwaysOnTop = true, MaxDistance = 120, LightInfluence = 0, ResetOnSpawn = false }, playerGui)
	local l = label(bb, "T", "!", 52, hex("FF2A2A"), { Size = UDim2.fromScale(1, 1) })
	local sc = new("UIScale", { Scale = 0.3 }, l)
	TweenService:Create(sc, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	v.Bang = bb
	Debris:AddItem(bb, time)
	-- the baton glows red while it is up
	local baton = model:FindFirstChild("Baton")
	if baton and baton:IsA("BasePart") then
		local was, mat = baton.Color, baton.Material
		baton.Color = hex("FF2A2A")
		baton.Material = Enum.Material.Neon
		task.delay(time, function()
			if baton.Parent then
				baton.Color = was
				baton.Material = mat
			end
		end)
	end
end

local function worldPopup(at: Vector3, text: string, color: Color3)
	local a = Instance.new("Attachment")
	a.WorldPosition = at
	a.Parent = workspace.Terrain
	local bb = new("BillboardGui", { Size = UDim2.fromOffset(160, 40), AlwaysOnTop = true, MaxDistance = 120, LightInfluence = 0 }, a)
	local l = label(bb, "T", text, 26, color, { Size = UDim2.fromScale(1, 1) })
	local st = l:FindFirstChildOfClass("UIStroke")
	TweenService:Create(bb, TweenInfo.new(1.2), { StudsOffsetWorldSpace = Vector3.new(0, 3, 0) }):Play()
	task.delay(0.7, function()
		TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		if st then
			TweenService:Create(st, TweenInfo.new(0.5), { Transparency = 1 }):Play()
		end
	end)
	Debris:AddItem(a, 1.3)
end

-- police rigs (animation) and aiming lasers, every frame; rigs far from the camera are skipped
local function muzzleOf(model: Model): Attachment?
	local pistol = model:FindFirstChild("Pistol")
	local m = pistol and pistol:FindFirstChild("Muzzle")
	return if m and m:IsA("Attachment") then m else nil
end

local function stepEnemies(dt: number)
	local camPos = camera.CFrame.Position
	local serverNow = workspace:GetServerTimeNow()
	for model, v in enemyViews do
		local root = model:FindFirstChild("HumanoidRootPart")
		local near = root and root:IsA("BasePart") and (root.Position - camPos).Magnitude < 260
		if v.Rig and near then
			PoliceRig.Step(v.Rig, dt)
		end
		if v.JRig and (near or model:GetAttribute("Act") ~= "") then
			JuggernautRig.Step(v.JRig, dt)
		end
		-- the aiming laser: from the pistol's muzzle to the aimed player's chest; bright and pulsing until the first shot
		local aimAt = model:GetAttribute("AimAt")
		local target = if typeof(aimAt) == "number" and aimAt ~= 0 and model:GetAttribute("Act") == "Shoot" then Players:GetPlayerByUserId(aimAt) else nil
		local tchar = target and target.Character
		local troot = tchar and tchar:FindFirstChild("UpperTorso") or (tchar and tchar:FindFirstChild("HumanoidRootPart"))
		local mz = muzzleOf(model)
		if near and troot and troot:IsA("BasePart") and mz and model:GetAttribute("Dead") ~= true then
			local laser = v.Laser
			if not laser or not laser.Parent then
				laser = fxPart(Vector3.new(0.06, 0.06, 1), CFrame.identity, hex("FF2A2A"))
				laser.Name = "WH_GuardLaser"
				v.Laser = laser
			end
			local from = mz.WorldPosition
			local to = troot.Position
			local len = (to - from).Magnitude
			local l = laser :: BasePart
			l.Size = Vector3.new(0.06, 0.06, math.max(0.1, len))
			l.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -len / 2)
			local since = serverNow - ((model:GetAttribute("ActAt") or serverNow) :: number)
			l.Transparency = if since < EventConfig.Guard.FirstShot then 0.15 + 0.35 * (0.5 + 0.5 * math.sin(os.clock() * 30)) else 0.55
		elseif v.Laser then
			v.Laser:Destroy()
			v.Laser = nil
		end
	end
end

-- a police guard's shot: flash at the muzzle, a tracer, sparks where it lands, the shot sound; the rig recoils on it
local function guardShotFx(model: Model, to: Vector3, hit: boolean, normal: Vector3?)
	local v = enemyViews[model]
	if v and v.Rig then
		PoliceRig.Fired(v.Rig)
	end
	local mz = muzzleOf(model)
	local root = model:FindFirstChild("HumanoidRootPart")
	local from = if mz then mz.WorldPosition elseif root and root:IsA("BasePart") then root.Position + Vector3.new(0, 1.4, 0) else to
	local flashPart = fxPart(Vector3.one * 0.5, CFrame.new(from), hex("FFE27A"), Enum.Material.Neon, Enum.PartType.Ball)
	new("PointLight", { Color = hex("FFD27A"), Range = 10, Brightness = 3 }, flashPart)
	TweenService:Create(flashPart, TweenInfo.new(0.07), { Size = Vector3.one * 0.9, Transparency = 1 }):Play()
	Debris:AddItem(flashPart, 0.09)
	local len = (to - from).Magnitude
	if len > 0.5 then
		local tracer = fxPart(Vector3.new(0.07, 0.07, len), CFrame.lookAt(from, to) * CFrame.new(0, 0, -len / 2), hex("FFE9A0"))
		tracer.Transparency = 0.2
		TweenService:Create(tracer, TweenInfo.new(0.08), { Transparency = 1, Size = Vector3.new(0.02, 0.02, len) }):Play()
		Debris:AddItem(tracer, 0.1)
	end
	if not hit then
		burst(to + (normal or Vector3.zero) * 0.2, 4, { hex("FFE27A"), WHITE }, 9, 0.12, 0.25)
	end
	play("GuardShot", if mz then mz else from)
end

----------------------------------------------------------------------------------------------------
-- telegraphs (LihFolk "AoE Telegraphs": dark outline, base fill, growing progress fill, bright rim; damage at the pop)
----------------------------------------------------------------------------------------------------

local FLAT = CFrame.Angles(math.rad(90), 0, 0)
local function telegraph(data: { [string]: any })
	local duration = data.Duration or 1
	local red, dark, hot = hex("FF2A2A"), hex("2A0006"), hex("FFD0A0")
	if data.Shape == "Circle" then
		local center = data.Center :: Vector3
		local r = data.Radius :: number
		local anchor = fxPart(Vector3.one * 0.1, CFrame.new(center + Vector3.new(0, 0.1, 0)), red)
		anchor.Transparency = 1
		local function disc(radius: number, inner: number, color: Color3, transparency: number, lift: number): CylinderHandleAdornment
			return new("CylinderHandleAdornment", { Adornee = anchor, CFrame = CFrame.new(0, lift, 0) * FLAT, Height = 0.03, Radius = radius, InnerRadius = inner, Color3 = color, Transparency = transparency, AlwaysOnTop = false }, anchor)
		end
		local soft = data.Soft == true
		if not soft then
			disc(r + 0.35, 0, dark, 0.35, 0)
		end
		disc(r, 0, red, if soft then 0.82 else 0.72, 0.012)
		local prog = disc(0.1, 0, red, if soft then 0.6 else 0.45, 0.024)
		local edge = disc(0.1, 0, hot, if soft then 0.35 else 0.1, 0.03)
		if not soft then
			disc(r, r - 0.3, hot, 0.05, 0.036)
		end
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.RenderStepped:Connect(function()
			local x = math.clamp((os.clock() - t0) / duration, 0, 1)
			local e = 1 - (1 - x) ^ 2
			prog.Radius = math.max(0.1, r * e)
			edge.Radius = math.max(0.1, r * e)
			edge.InnerRadius = math.max(0, r * e - 0.25)
			if x >= 1 then
				conn:Disconnect()
				anchor:Destroy()
			end
		end)
	elseif data.Shape == "Line" then
		local from = data.From :: Vector3
		local dir = (data.Dir :: Vector3).Unit
		local len, w = data.Length :: number, data.Width :: number
		local base = CFrame.lookAt(from + Vector3.new(0, 0.1, 0), from + Vector3.new(0, 0.1, 0) + dir)
		local anchor = fxPart(Vector3.one * 0.1, base, red)
		anchor.Transparency = 1
		local function box(size: Vector3, offset: CFrame, color: Color3, transparency: number): BoxHandleAdornment
			return new("BoxHandleAdornment", { Adornee = anchor, Size = size, CFrame = offset, Color3 = color, Transparency = transparency, AlwaysOnTop = false }, anchor)
		end
		local soft = data.Soft == true
		if not soft then
			box(Vector3.new(w + 0.7, 0.03, len + 0.7), CFrame.new(0, 0, -len / 2), dark, 0.35)
		end
		box(Vector3.new(w, 0.03, len), CFrame.new(0, 0.012, -len / 2), red, if soft then 0.82 else 0.72)
		local prog = box(Vector3.new(w, 0.03, 0.1), CFrame.new(0, 0.024, 0), red, if soft then 0.6 else 0.45)
		if not soft then
			for _, s in { -1, 1 } do
				box(Vector3.new(0.3, 0.03, len), CFrame.new(s * (w / 2 - 0.15), 0.036, -len / 2), hot, 0.05)
			end
			box(Vector3.new(w, 0.03, 0.3), CFrame.new(0, 0.036, -len + 0.15), hot, 0.05)
		end
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.RenderStepped:Connect(function()
			local x = math.clamp((os.clock() - t0) / duration, 0, 1)
			local l = math.max(0.1, len * (1 - (1 - x) ^ 2))
			prog.Size = Vector3.new(w, 0.03, l)
			prog.CFrame = CFrame.new(0, 0.024, -l / 2)
			if x >= 1 then
				conn:Disconnect()
				anchor:Destroy()
			end
		end)
	end
end

----------------------------------------------------------------------------------------------------
-- health, hurt, knock back
----------------------------------------------------------------------------------------------------

local lastHealth = 100
local function myHumanoid(): Humanoid?
	local c = player.Character
	return if c then c:FindFirstChildOfClass("Humanoid") else nil
end

local function onHurt(amount: number, from: Vector3?)
	vignetteLevel = math.min(1, vignetteLevel + 0.45 + amount / 60)
	shake(1.2 + amount / 15, 0.22)
	play("PlayerHit", nil, 0.9)
	hpShownAt = os.clock()
	TweenService:Create(hpStroke, TweenInfo.new(0.05), { Color = hex("FF2A2A") }):Play()
	task.delay(0.15, function()
		TweenService:Create(hpStroke, TweenInfo.new(0.3), { Color = BLACK }):Play()
	end)
end

local function onKnock(v: Vector3)
	local root = myRoot()
	local h = myHumanoid()
	if not root or not h then
		return
	end
	h:ChangeState(Enum.HumanoidStateType.Freefall)
	root.AssemblyLinearVelocity = v
end

local function stepHealth(now: number)
	local h = myHumanoid()
	local health = if h then h.Health else 0
	local max = if h then h.MaxHealth else 100
	local frac = if max > 0 then math.clamp(health / max, 0, 1) else 0
	if health < lastHealth - 0.01 then
		hpShownAt = now
	end
	lastHealth = health
	hpFill.Size = UDim2.fromScale(frac, 1)
	if ghostFrac > frac then
		ghostFrac = math.max(frac, ghostFrac - 0.6 * (1 / 60))
	else
		ghostFrac = frac
	end
	hpGhost.Size = UDim2.fromScale(ghostFrac, 1)
	hpText.Text = "\u{2665} " .. tostring(math.ceil(health))
	local badEvent = state:GetAttribute("Phase") ~= "Idle" and EventConfig.Events[state:GetAttribute("Event") or ""] ~= nil and not EventConfig.Events[state:GetAttribute("Event") :: string].Good
	local show = not inMenu() and player:GetAttribute("Eliminated") ~= true and state:GetAttribute("GameOver") ~= true and (frac < 0.999 or now - hpShownAt < 3 or badEvent)
	local target = if show then 0 else 1
	hpGroup.GroupTransparency += (target - hpGroup.GroupTransparency) * 0.15
	-- red edges: a hit flash that decays, plus a pulse when low
	vignetteLevel = math.max(0, vignetteLevel - 1.6 * (1 / 60))
	local low = if frac < 0.35 and health > 0 then (0.35 - frac) / 0.35 * (0.35 + 0.25 * math.sin(now * 6)) else 0
	setVignette(math.max(vignetteLevel, low))
end

----------------------------------------------------------------------------------------------------
-- banner state
----------------------------------------------------------------------------------------------------

local function bossModel(): Model?
	if not enemiesFolder then
		return nil
	end
	for _, m in enemiesFolder:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("WH_Enemy") == "Juggernaut" and m:GetAttribute("Dead") ~= true then
			return m
		end
	end
	return nil
end

local bossGhostFrac = 1
local function stepBanner(now: number)
	local phase = state:GetAttribute("Phase")
	local id = state:GetAttribute("Event")
	local over = state:GetAttribute("GameOver") == true
	if over or inMenu() or typeof(id) ~= "string" or id == "" or phase == "Idle" then
		showBanner(false)
		return
	end
	showBanner(true)
	styleBanner(id)
	local serverNow = workspace:GetServerTimeNow()
	bossBar.Visible = false
	bannerSub.Visible = true
	if phase == "Warning" then
		local left = math.max(0, math.ceil((state:GetAttribute("StartsAt") or serverNow) :: number - serverNow))
		bannerSub.Text = if EventConfig.Events[id].Good then ("STARTS IN " .. left) else ("COMING IN " .. left .. "!")
		bannerScale.Scale = 1 + 0.04 * math.max(0, math.sin(now * 8))
	else
		bannerScale.Scale = 1
		if id == "TokenRain" or id == "GemRain" then
			local left = math.max(0, math.ceil((state:GetAttribute("EndsAt") or serverNow) :: number - serverNow))
			local got = if id == "TokenRain" then collectedValue.Token else collectedValue.Gem
			bannerSub.Text = string.format("%ds  \u{2022}  +%s %s", left, fmt(got), if id == "TokenRain" then "TOKENS" else "GEMS")
		elseif id == "GuardRaid" then
			bannerSub.Text = string.format("RAID %d  \u{2022}  GUARDS LEFT  %d / %d", state:GetAttribute("RaidNo") or 1, state:GetAttribute("GuardsLeft") or 0, state:GetAttribute("GuardsTotal") or 0)
		elseif id == "Juggernaut" then
			local m = bossModel()
			local h = if m then (m:GetAttribute("Health") or 0) :: number else (state:GetAttribute("BossHealth") or 0) :: number
			local mx = if m then (m:GetAttribute("MaxHealth") or 1) :: number else (state:GetAttribute("BossMax") or 1) :: number
			local frac = math.clamp(h / math.max(1, mx), 0, 1)
			bannerSub.Visible = false
			bossBar.Visible = true
			bossFill.Size = UDim2.fromScale(frac, 1)
			bossGhostFrac = if bossGhostFrac > frac then math.max(frac, bossGhostFrac - 0.5 / 60) else frac
			bossGhost.Size = UDim2.fromScale(bossGhostFrac, 1)
			bossText.Text = string.format("LV %d  \u{2022}  %s / %s%s", (if m then m:GetAttribute("Level") else nil) or state:GetAttribute("BossLevel") or 1, fmt(h), fmt(mx), if m and m:GetAttribute("Enraged") == true then "  ENRAGED!" else "")
		end
	end
end

----------------------------------------------------------------------------------------------------
-- out of the game: spectator camera; game over
----------------------------------------------------------------------------------------------------

local spectateIndex = 1
local spectating = false
local overShown = false

local function spectateTargets(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p ~= player and p:GetAttribute("InGame") == true and p:GetAttribute("Eliminated") ~= true and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			table.insert(list, p)
		end
	end
	return list
end

local camPos: Vector3? = nil
local function stepSpectate(dt: number)
	if not spectating then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	local list = spectateTargets()
	local target = list[((spectateIndex - 1) % math.max(1, #list)) + 1]
	local focus: Vector3, wantPos: Vector3
	if target and target.Character then
		local root = target.Character:FindFirstChild("HumanoidRootPart") :: BasePart
		focus = root.Position + Vector3.new(0, 2, 0)
		local back = -root.CFrame.LookVector
		wantPos = focus + Vector3.new(back.X, 0, back.Z).Unit * 13 + Vector3.new(0, 6, 0)
		outSub.Text = "SPECTATING  " .. string.upper(target.DisplayName)
		prevButton.Visible = #list > 1
		nextButton.Visible = #list > 1
	else
		-- nobody to watch: a slow turn over the casino hall, under the ceiling
		local a = os.clock() * 0.08
		focus = Vector3.new(0, 3, 22)
		wantPos = Vector3.new(math.sin(a) * 60, 21, 22 + math.cos(a) * 26)
		outSub.Text = if state:GetAttribute("GameOver") == true then "" else "NOBODY LEFT TO WATCH"
		prevButton.Visible = false
		nextButton.Visible = false
	end
	local cp = camPos or wantPos
	cp = cp:Lerp(wantPos, math.clamp(dt * 5, 0, 1))
	camPos = cp
	camera.CFrame = CFrame.lookAt(cp, focus)
end

local function startSpectating()
	if spectating then
		return
	end
	spectating = true
	camPos = camera.CFrame.Position
	outScreen.Visible = state:GetAttribute("GameOver") ~= true
	freeMouse.Visible = true
	UserInputService.MouseIconEnabled = true
	play("PlayerOut")
end

prevButton.MouseButton1Click:Connect(function()
	spectateIndex -= 1
end)
nextButton.MouseButton1Click:Connect(function()
	spectateIndex += 1
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not spectating then
		return
	end
	if input.KeyCode == Enum.KeyCode.Left or input.KeyCode == Enum.KeyCode.A then
		spectateIndex -= 1
	elseif input.KeyCode == Enum.KeyCode.Right or input.KeyCode == Enum.KeyCode.D then
		spectateIndex += 1
	end
end)

local function showGameOver()
	if overShown then
		return
	end
	overShown = true
	outScreen.Visible = false
	over.Visible = true
	freeMouse.Visible = true
	UserInputService.MouseIconEnabled = true
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	local played = (state:GetAttribute("Played") or 0) :: number
	local burnedPct = 0
	if loop then
		local total = (loop:GetAttribute("TotalItems") or 0) :: number
		local burned = (loop:GetAttribute("BurnedItems") or 0) :: number
		burnedPct = if total > 0 then math.floor(burned / total * 100 + 0.5) else 0
	end
	statRows[1].Text = string.format("TIME PLAYED   %d:%02d", math.floor(played / 60), played % 60)
	statRows[2].Text = string.format("VAULT BURNED   %d%%", burnedPct)
	statRows[3].Text = string.format("EVENTS   %d", state:GetAttribute("Count") or 0)
	statRows[4].Text = string.format("TOKENS   %s", fmt((player:GetAttribute("Tokens") or 0) :: number))
	statRows[5].Text = string.format("GEMS   %s", fmt((player:GetAttribute("Gems") or 0) :: number))
	statRows[4].TextColor3 = GOLD
	statRows[5].TextColor3 = hex("7FE6FF")
	overScale.Scale = 0.5
	TweenService:Create(overScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	play("PlayerOut")
	startSpectating()
	outScreen.Visible = false
end

againButton.MouseButton1Click:Connect(function()
	againText.Text = "RESTARTING..."
	action:FireServer("PlayAgain")
end)

local function checkOut()
	if player:GetAttribute("Eliminated") == true then
		task.delay(1.6, startSpectating)
	end
end
player:GetAttributeChangedSignal("Eliminated"):Connect(checkOut)
checkOut()
state:GetAttributeChangedSignal("GameOver"):Connect(function()
	if state:GetAttribute("GameOver") == true then
		task.delay(if player:GetAttribute("Eliminated") == true then 2 else 0.5, showGameOver)
	end
end)
if state:GetAttribute("GameOver") == true then
	task.defer(showGameOver)
end

----------------------------------------------------------------------------------------------------
-- server messages
----------------------------------------------------------------------------------------------------

fx.OnClientEvent:Connect(function(kind: string, a: any, b: any, c: any, d: any, f: any)
	if kind == "Drops" then
		addDrops(a)
	elseif kind == "Warn" then
		local ev = EventConfig.Events[a]
		if ev then
			styleBanner(a)
			play(if ev.Good then "WarnGood" elseif a == "Juggernaut" then "WarnBoss" else "WarnGuards")
		end
	elseif kind == "Start" then
		local ev = EventConfig.Events[a]
		if ev then
			collectedValue = { Token = 0, Gem = 0 }
			rainKind = if a == "TokenRain" or a == "GemRain" then a else nil
			bigText(ev.Name .. "!", ev.Desc, (PAL[ev.Color] or PAL.gold)[1])
			if ev.Good then
				play("StartGood")
				if a == "TokenRain" then
					play("TokenRain")
				end
			else
				shake(1.5, 0.4)
				if a == "Juggernaut" then
					play("WarnBoss")
				end
			end
		end
	elseif kind == "End" then
		if b == "won" then
			bigText(if a == "Juggernaut" then "JUGGERNAUT DOWN!" else "RAID OVER!", if a == "Juggernaut" then "Grab the gems!" else "Grab what they dropped!", PAL.lime[1])
			play("EventWon")
		elseif a == "TokenRain" or a == "GemRain" then
			local got = if a == "TokenRain" then collectedValue.Token else collectedValue.Gem
			if got > 0 then
				popup(string.format("RAIN TOTAL  +%s %s", fmt(got), if a == "TokenRain" then "TOKENS" else "GEMS"), if a == "TokenRain" then GOLD else hex("7FE6FF"), 30)
			end
		end
		rainKind = nil
	elseif kind == "Hurt" then
		onHurt(a, b)
	elseif kind == "Knock" then
		onKnock(a)
	elseif kind == "Reward" then
		if (a or 0) > 0 then
			popup("+" .. fmt(a) .. " TOKENS", GOLD, 28)
			play("TokenPickup")
		end
	elseif kind == "WindUp" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			bang(a, EventConfig.Guard.WindUp + 0.1)
		end
	elseif kind == "Swing" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			local head = headOf(a)
			play("GuardSwing", head)
		end
	elseif kind == "Steal" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			local head = headOf(a)
			play("Steal", head)
			if head then
				worldPopup(head.Position + Vector3.new(0, 1.5, 0), "-$" .. fmt(c or 0), hex("FF4040"))
			end
			if b == player then
				popup("-$" .. fmt(c or 0) .. " STOLEN!", hex("FF4040"), 30)
			end
		end
	elseif kind == "EnemyHit" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			flash(a, WHITE)
			local v = enemyViews[a]
			if v and v.JRig then
				JuggernautRig.Hit(v.JRig)
			end
		end
	elseif kind == "KO" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			local root = a:FindFirstChild("HumanoidRootPart")
			local pos = if root and root:IsA("BasePart") then root.Position else nil
			if pos then
				local big = a:GetAttribute("WH_Enemy") == "Juggernaut"
				burst(pos, if big then 40 else 14, { GOLD, WHITE, hex("FF4040") }, if big then 26 else 14, if big then 0.5 else 0.25, 0.9)
				ring(pos - Vector3.new(0, if big then 6 else 2.5, 0), 1, if big then 18 else 7, 0.5, GOLD, if big then 1.4 else 0.6)
				worldPopup(pos + Vector3.new(0, if big then 8 else 3, 0), "KO!", GOLD)
				if big then
					shake(3, 0.6)
				end
			end
		end
	elseif kind == "Telegraph" then
		telegraph(a)
	elseif kind == "Slam" then
		local center, radius = a :: Vector3, b :: number
		ring(center, 1, radius + 2, 0.45, hex("FFD0A0"), 1.6)
		if c ~= true then -- the police juggernaut's own clip throws its cracks, debris and shock ring
			ring(center, 0.5, radius * 0.6, 0.3, WHITE, 1)
			burst(center + Vector3.new(0, 0.5, 0), 26, { hex("8A7A6A"), hex("C8B8A0"), hex("FFD0A0") }, 22, 0.45, 0.7, 0.3)
		end
		play("Slam", center)
		local root = myRoot()
		if root then
			local d = (root.Position - center).Magnitude
			if d < radius * 3 then
				shake(4 * (1 - d / (radius * 3)) + 0.6, 0.45)
			end
		end
	elseif kind == "GuardShot" then
		if typeof(a) == "Instance" and a:IsA("Model") and typeof(b) == "Vector3" then
			guardShotFx(a, b, c == true, nil)
		end
	elseif kind == "ChargeUp" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			play("ChargeUp", headOf(a))
		end
	elseif kind == "Charge" then
		if typeof(a) == "Instance" and a:IsA("Model") and a:GetAttribute("Rig") ~= "Juggernaut" then -- (its clip has dust and speed streaks)
			local model = a
			task.spawn(function()
				for _ = 1, 14 do
					local root = model:FindFirstChild("HumanoidRootPart")
					if not root or not root:IsA("BasePart") then
						break
					end
					burst(root.Position - Vector3.new(0, 5, 0), 3, { hex("8A7A6A"), hex("C8B8A0") }, 10, 0.4, 0.5, 0.4)
					task.wait(0.06)
				end
			end)
		end
	elseif kind == "FireUp" then
		-- the juggernaut's suppressive fire: after the lead, bullets kick up sparks and dust all over the zone, with gun sounds
		if typeof(a) == "Instance" and a:IsA("Model") and typeof(b) == "Vector3" then
			local model, center, radius, lead, dur = a, b, (c or 10) :: number, (d or 1) :: number, (f or 1.6) :: number
			play("ChargeUp", headOf(model))
			task.delay(lead, function()
				local t0 = os.clock()
				while os.clock() - t0 < dur and model.Parent and model:GetAttribute("Dead") ~= true do
					for _ = 1, 3 do
						local ang, rr = math.random() * math.pi * 2, math.sqrt(math.random()) * radius
						local at = center + Vector3.new(math.cos(ang) * rr, 0.2, math.sin(ang) * rr)
						burst(at, 3, { hex("FFE27A"), WHITE, hex("8A7A6A") }, 10, 0.18, 0.3, 0.5)
					end
					play("BossFire", model:FindFirstChild("HumanoidRootPart"), 0.8)
					local root = myRoot()
					if root and (root.Position - center).Magnitude < radius + 1 then
						shake(0.6, 0.12)
					end
					task.wait(0.12)
				end
			end)
		end
	elseif kind == "Stun" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			local head = headOf(a)
			if head then
				worldPopup(head.Position + Vector3.new(0, 3, 0), "STUNNED!  x2", GOLD)
			end
			play("Slam", head, 0.7)
			popup("STUNNED! HIT IT NOW", GOLD, 28)
		end
	elseif kind == "Enrage" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			bigText("ENRAGED!", "It hits faster now", PAL.red[1])
			local h = new("Highlight", { Adornee = a, FillTransparency = 1, OutlineColor = hex("FF2A2A"), OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.Occluded }, a)
			h.Name = "WH_Enraged"
			shake(2, 0.4)
		end
	elseif kind == "Spawn" then
		if typeof(a) == "Instance" and a:IsA("Model") then
			local root = a:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				burst(root.Position, 10, { hex("8A7A6A"), hex("C8B8A0") }, 10, 0.4, 0.6, 0.5)
			end
		end
	elseif kind == "LootDrop" then
		play("LootSpill", a)
		burst(a + Vector3.new(0, 1, 0), 10, { GOLD, hex("50A040") }, 12, 0.3, 0.7)
	elseif kind == "LootTaken" then
		popup("+$" .. fmt(a) .. if b then " (bag full!)" else "", hex("8CFF5A"), 28)
		play("TokenPickup")
	elseif kind == "Out" then
		if typeof(a) == "Instance" and a:IsA("Player") and a ~= player then
			popup(string.upper(a.DisplayName) .. " IS OUT!", hex("FF4040"), 26)
		end
	elseif kind == "Restarting" then
		againText.Text = "RESTARTING..."
	elseif kind == "RestartFailed" then
		againText.Text = "PLAY AGAIN"
		popup(tostring(a), WHITE, 22)
	end
end)

----------------------------------------------------------------------------------------------------
-- frame loop
----------------------------------------------------------------------------------------------------

RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	stepDrops(now)
	stepEnemies(dt)
	stepBits(dt)
	stepHealth(now)
	stepBanner(now)
	stepSpectate(dt)
	gui.Enabled = not inMenu()
end)
