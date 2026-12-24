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
--     wasted charge a "STUNNED!" call. Its health shows over its head (WH_BossBar: level, HP, damage trail, rage / stun).
--   * The event HUD (2026-11-16, user: "metti un timer per il prossimo evento, migliora la ui degli eventi rendi tutto piu
--     fluido e piu tecnico"): the child module EventHUD draws a tactical panel under the vault bar (next-event timer
--     with a BONUS / HOSTILE forecast, warning countdown, rain timer and take, raid hostiles, boss health), the centre
--     titles and the health readout; it replaced the old gold banner, big title and health bar. Fades, bars and the red
--     screen edges ease with dt, so they run at the same speed at any frame rate.
--   * Out of the game: "YOU'RE OUT" and a spectator camera on the players still in (arrows / A D to switch);
--     GAME OVER screen with the run's numbers, PLAY AGAIN (EventAction "PlayAgain") and RETURN TO LOBBY (EventAction
--     "Lobby": this player to another server's lobby). Since 2026-11-18 the screen is built by Shared/ResultsPanel, the
--     same builder as the VICTORY screen (user: "rendi la schermata di vittoria con la stessa gui di quando perdi").

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- random pitch 0.92-1.08 on every play (Agent A, 2026-11-21, user: "never make the same action boring")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local Device = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device")) :: any -- (B, 2026-12-19, phone UI) the popups on a compact screen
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
-- the tactical event HUD (panel, centre titles, health readout)
local EventHUD = require(script:WaitForChild("EventHUD"))
-- one music track per event (the lounge playlist ducks under it)
local EventMusic = require(script:WaitForChild("EventMusic"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local fx = remotes:WaitForChild("EventFx") :: RemoteEvent
local action = remotes:WaitForChild("EventAction") :: RemoteEvent
local state = ReplicatedStorage:WaitForChild("EventState", math.huge) :: Folder

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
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
-- (A, 2026-12-03, record A-2026-12-03-eight-item-list; user: "make sounds less loud and allarming, unboost some basses on
-- that", "just the raid sounds for now") the GUARD RAID's own sounds: quieter and through a bass cut (EventConfig.RaidSoft)
local RAID_SOFT = (EventConfig :: any).RaidSoft
local function raidSoftEq(snd: Sound, on: boolean)
	local eq = snd:FindFirstChild("WH_RaidSoft")
	if on and RAID_SOFT and not eq then
		local e = Instance.new("EqualizerSoundEffect")
		e.Name = "WH_RaidSoft"
		e.LowGain = RAID_SOFT.LowGain or -10
		e.MidGain = RAID_SOFT.MidGain or 0
		e.HighGain = RAID_SOFT.HighGain or 0
		e.Parent = snd
		eq = e
	end
	if eq and eq:IsA("EqualizerSoundEffect") then
		eq.Enabled = on
	end
end
-- (A, 2026-12-04, record A-2026-12-04-sound-mix; user: "anche juggernaut") every event in RaidSoft.Events (the raid and
-- the juggernaut)
local function softEvent(id: any): boolean
	return RAID_SOFT ~= nil and RAID_SOFT.Events ~= nil and typeof(id) == "string" and RAID_SOFT.Events[id] == true
end
local function raidSound(name: string): boolean
	return RAID_SOFT ~= nil and RAID_SOFT.Sounds[name] == true and softEvent(state:GetAttribute("Event"))
end
local function play(name: string, at: (Instance | Vector3)?, volMul: number?, speedMul: number?) -- (A, 2026-11-29 sound pass) speedMul = pitch ladder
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
	snd.PlaybackSpeed = (s.Speed or 1) * (speedMul or 1) * Feedback.pitch()
	if raidSound(name) then -- (A, 2026-12-03) softer in a GUARD RAID (2026-12-04: and a JUGGERNAUT)
		snd.Volume *= RAID_SOFT.Volume or 1
		raidSoftEq(snd, true)
	end
	if s.Start or s.Starts or s.Cut then
		-- (A, 2026-11-29 sound pass) Starts (one per id) supported
		local start = (if s.Starts then s.Starts[i] else nil) or s.Start or 0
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
local vignetteShown = -1
local function setVignette(a: number)
	local t = 1 - math.floor(math.clamp(a, 0, 1) * 100 + 0.5) / 100
	if t == vignetteShown then
		return
	end
	vignetteShown = t
	for _, f in edges do
		f.BackgroundTransparency = t
	end
end

-- the event HUD (EventHUD): built further down, once the helpers it uses exist
local hud: any = nil

-- big centre title (EventHUD's band)
local function bigText(text: string, sub: string, color: Color3, tag: string?)
	if hud then
		hud:Title(text, sub, color, tag)
	end
end

-- floating "+25 TOKENS" / "-$120 STOLEN!"
local popRow = 0
local function popup(text: string, color: Color3, size: number?)
	popRow = (popRow + 1) % 4
	-- (B, 2026-12-19, phone UI) a compact screen: k = Device.hudScale() on the row's offset, the scale and the rise (the
	-- 500 x 34 rows were drawn at full size there); k = 1 elsewhere, as before
	local k = if Device.compact() then Device.hudScale() else 1 -- (B, 2026-12-19, phone UI)
	local l = label(gui, "Popup", text, size or 26, color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, (popRow - 1.5) * 40 * k, 0.66, 0), Size = UDim2.fromOffset(500, 34), ZIndex = 45 })
	local st = l:FindFirstChildOfClass("UIStroke")
	local scale = new("UIScale", { Scale = 0.5 * k }, l)
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = k }):Play()
	TweenService:Create(l, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = l.Position - UDim2.fromOffset(0, 70 * k) }):Play()
	task.delay(0.9, function()
		TweenService:Create(l, TweenInfo.new(0.5), { TextTransparency = 1 }):Play()
		if st then
			TweenService:Create(st, TweenInfo.new(0.5), { Transparency = 1 }):Play()
		end
	end)
	Debris:AddItem(l, 1.5)
end

-- (B, 2026-12-19, phone UI) a compact screen: a rain's drops add up on ONE "+N TOKENS" line at the HUD's scale (a new drop
-- raises N and pops the line; it fades 1.2 s after the last one) instead of a row per drop, four rows staggered
-- (B, 2026-12-19, phone UI) one line per kind: a rain mixing tokens and gems keeps a "+N TOKENS" and a "+N GEMS" line (the
-- second one a row under the first while both show) instead of restarting one line at each change of kind
local merged: { [string]: any } = {}
local function mergedPopup(kind: string, value: number, color: Color3, big: boolean)
	local m = merged[kind]
	if m and not m.Label.Parent then
		m = nil
	end
	if not m then
		local k = Device.hudScale()
		local row = 0 -- (B, 2026-12-19, phone UI) the first row, or the second when the other kind's line holds the first
		for other, o in merged do
			if other ~= kind and o.Label.Parent and o.Row == 0 then
				row = 1
			end
		end
		local l = label(gui, "Popup", "", 26, color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.66, -math.floor(35 * k) + row * math.floor(36 * k)), Size = UDim2.fromOffset(500, 34), ZIndex = 45 })
		m = { Label = l, Stroke = l:FindFirstChildOfClass("UIStroke"), Scale = new("UIScale", { Scale = k }, l), Base = k, Kind = kind, Value = 0, Turn = 0, Fades = {}, Row = row }
		merged[kind] = m
	end
	for _, t in m.Fades do
		t:Cancel()
	end
	table.clear(m.Fades)
	m.Value += value
	m.Turn += 1
	local turn = m.Turn
	m.Label.Text = string.format("+%s %s", fmt(m.Value), if kind == "Token" then "TOKENS" else (if m.Value == 1 then "GEM" else "GEMS"))
	m.Label.TextTransparency = 0
	if m.Stroke then
		m.Stroke.Transparency = 0
	end
	m.Scale.Scale = m.Base * (if big then 1.35 else 1.2)
	TweenService:Create(m.Scale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = m.Base }):Play()
	task.delay(1.2, function()
		if merged[kind] ~= m or m.Turn ~= turn then -- (B, 2026-12-19, phone UI) per kind
			return
		end
		table.insert(m.Fades, TweenService:Create(m.Label, TweenInfo.new(0.4), { TextTransparency = 1 }))
		if m.Stroke then
			table.insert(m.Fades, TweenService:Create(m.Stroke, TweenInfo.new(0.4), { Transparency = 1 }))
		end
		for _, t in m.Fades do
			t:Play()
		end
		task.delay(0.45, function()
			if merged[kind] == m and m.Turn == turn then -- (B, 2026-12-19, phone UI) per kind
				merged[kind] = nil
				m.Label:Destroy()
			end
		end)
	end)
end

-- health readout (EventHUD): shown for a while after a hit
local hpShownAt = -10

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
	local tl = label(b, "T", text, 26, WHITE, { Size = UDim2.fromScale(1, 1), ZIndex = 32 })
	-- (UI pass 2026-11-22) the arrow icon slot (UiIcons.arrow, drawn pointing right); a plain "<" / ">" until it exists
	local uiIcons = ReplicatedStorage:FindFirstChild("UiIcons")
	local arrowId = if uiIcons then uiIcons:GetAttribute("arrow") else nil
	if typeof(arrowId) == "string" and arrowId ~= "" then
		tl.Text = ""
		new("ImageLabel", { Name = "Arrow", BackgroundTransparency = 1, Image = arrowId, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(30, 30), Rotation = if name == "Prev" then 180 else 0, ZIndex = 33 }, b)
	end
	return b
end
local prevButton = arrowButton("Prev", "<", -60)
local nextButton = arrowButton("Next", ">", 60)
local freeMouse = new("TextButton", { Name = "FreeMouse", BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(0, 0), Modal = true, Visible = false }, gui)

-- game over: the shared results screen (Shared/ResultsPanel, the VICTORY screen's builder too)
local ResultsPanel = require(ReplicatedStorage.Shared:WaitForChild("ResultsPanel"))
local results = ResultsPanel.build(gui, { Name = "GameOver", Title = "GAME OVER", TitleColor = ResultsPanel.Colors.Red, Rows = 5, ZIndex = 40 })
local over = results.Root
local statRows: { TextLabel } = results.Rows
local againButton = results.Again
local againText = results.AgainText
local lobbyButton = results.Lobby
local lobbyText = results.LobbyText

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

-- (A, 2026-12-03, record A-2026-12-03-eight-item-list; user: "add highlight to diamonds and tokens dropped by events etc...";
-- answer: every event drop, not through walls) one Highlight per kind over a Model that holds that kind's drops (Roblox
-- draws only a few Highlights at once: LihFolk "Highlights and Selection Effects", one container per class). It comes
-- with the first drop and goes once none is left (the loop after placeDrop). Tokens gold, gems cyan: an outline and a
-- light fill, Occluded (not through walls).
local GLOW: { [string]: { Fill: Color3, Outline: Color3 } } = {
	Token = { Fill = hex("FFC830"), Outline = hex("FFF0A0") },
	Gem = { Fill = hex("38C8FF"), Outline = hex("D2F6FF") },
}
local glowModels: { [string]: Model } = {}
local function glowParent(kind: string): Instance
	local c = GLOW[kind]
	if not c then
		return fxFolder
	end
	local m = glowModels[kind]
	if not m or not m.Parent then
		m = Instance.new("Model")
		m.Name = "WH_Glow_" .. kind
		m.Parent = fxFolder
		glowModels[kind] = m
	end
	local gm = m :: Model
	if not gm:FindFirstChildOfClass("Highlight") then
		new("Highlight", { Name = "WH_DropGlow", Adornee = gm, DepthMode = Enum.HighlightDepthMode.Occluded, FillColor = c.Fill, FillTransparency = 0.72, OutlineColor = c.Outline, OutlineTransparency = 0 }, gm)
	end
	return gm
end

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
	m.Parent = glowParent(kind) -- (A, 2026-12-03) inside its kind's glow
	return m, main
end

local function placeDrop(d: Drop, cf: CFrame)
	d.Model:PivotTo(cf)
end

-- (A, 2026-12-03, record A-2026-12-03-eight-item-list) the loot on the floor (a KO'd guard's sack, an out player's bag:
-- the server's Workspace.WH_LootPiles) glows green too, the nearest PILE_GLOW_MAX within PILE_GLOW_RANGE studs (a raid's
-- guards have Highlights of their own); and a drop kind's glow goes once it has no drop left
local PILE_GLOW_MAX, PILE_GLOW_RANGE = 4, 140
local PILE_FILL, PILE_OUTLINE = hex("8CFF5A"), hex("E2FFD0")
local pileGlows: { [Instance]: Highlight } = {}
task.spawn(function()
	while true do
		task.wait(0.5)
		for _, m in glowModels do
			local hl = m:FindFirstChildOfClass("Highlight")
			if hl and #m:GetChildren() <= 1 then
				hl:Destroy()
			end
		end
		local want: { [Instance]: boolean } = {}
		local folder = workspace:FindFirstChild("WH_LootPiles")
		local root = myRoot()
		if folder and root then
			local near: { { any } } = {}
			for _, pile in folder:GetChildren() do
				local pos: Vector3? = if pile:IsA("Model") then pile:GetPivot().Position elseif pile:IsA("BasePart") then pile.Position else nil
				if pos then
					local d = (pos - root.Position).Magnitude
					if d <= PILE_GLOW_RANGE then
						table.insert(near, { pile, d })
					end
				end
			end
			table.sort(near, function(a, b)
				return a[2] < b[2]
			end)
			for i = 1, math.min(PILE_GLOW_MAX, #near) do
				want[near[i][1]] = true
			end
		end
		for pile, hl in pileGlows do
			if not want[pile] or not pile.Parent then
				hl:Destroy()
				pileGlows[pile] = nil
			end
		end
		for pile in want do
			if not pileGlows[pile] then
				pileGlows[pile] = new("Highlight", { Name = "WH_LootGlow", Adornee = pile, DepthMode = Enum.HighlightDepthMode.Occluded, FillColor = PILE_FILL, FillTransparency = 0.72, OutlineColor = PILE_OUTLINE, OutlineTransparency = 0 }, pile)
			end
		end
	end
end)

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

-- (A, 2026-11-29 sound pass) token pickups: pitch ladder 1.0 -> 1.4 within 0.6 s windows, max 8 plays per second
local tokLast, tokStep, tokStamps = 0, 0, {}
local function collect(d: Drop)
	d.State = "Gone"
	table.insert(pending, d.Id)
	collectedValue[d.Kind] = (collectedValue[d.Kind] or 0) + d.Value
	-- (A, 2026-11-29 sound pass) ladder + cap for tokens
	if d.Kind == "Token" then
		local now = os.clock()
		while #tokStamps > 0 and now - tokStamps[1] > 1 do
			table.remove(tokStamps, 1)
		end
		if #tokStamps < 8 then
			table.insert(tokStamps, now)
			if now - tokLast > 0.6 then
				tokStep = 0
			else
				tokStep += 1
			end
			tokLast = now
			play("TokenPickup", nil, if d.Big then 1.2 else 0.85, math.min(1.4, 1 + tokStep * 0.05))
		end
	else
		play("GemPickup", nil, if d.Big then 1.2 else 0.85)
	end
	burst(d.Main.Position, if d.Big then 8 else 4, if d.Kind == "Token" then { GOLD, hex("FFF3A0") } else { hex("38C8FF"), WHITE, hex("FF4FD8") }, 9, 0.18, 0.4)
	if Device.compact() then -- (B, 2026-12-19, phone UI) one updating "+N TOKENS" line (mergedPopup)
		mergedPopup(d.Kind, d.Value, if d.Kind == "Token" then GOLD else hex("7FE6FF"), d.Big)
	else
		popup(string.format("+%s %s", fmt(d.Value), if d.Kind == "Token" then "TOKENS" else (if d.Value == 1 then "GEM" else "GEMS")), if d.Kind == "Token" then GOLD else hex("7FE6FF"), if d.Big then 30 else 22)
	end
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

type EnemyView = { Model: Model, Bar: Frame?, Fill: Frame?, Billboard: BillboardGui?, Highlight: Highlight?, Kind: string, Bang: BillboardGui?, Rig: any?, Laser: BasePart?, JRig: any?, Boss: { Name: TextLabel, Ghost: Frame, Hp: TextLabel }? }
local enemyViews: { [Model]: EnemyView } = {}
local enemiesFolder = workspace:WaitForChild("WH_Enemies", 30)

local function headOf(model: Model): BasePart?
	local h = model:FindFirstChild("Head")
	return if h and h:IsA("BasePart") then h else nil
end

-- (A, 2026-12-07, record A-2026-12-07-fix-list; user: "animazione o ragdoll quando ogni poliziotto muore"; chose "Ragdoll":
-- pushed the way the hit went, gone after about 3 s, on the client) a knocked-out police officer falls as a ragdoll: a
-- local copy of the rig in its pose at the KO, its body joints (Motor6D) turned into BallSocketConstraints with limited
-- swing and twist (other joints, e.g. the pistol's, into welds), pushed along the hit's direction (EnemySystem's KO event;
-- none: backwards from the officer's facing) and up, tumbling, then fading out from RAGDOLL_FADE s. The server's officer
-- is hidden on this client (LocalTransparencyModifier) and still removed by the server about 3.9 s after the KO. At most
-- RAGDOLL_MAX at once and only within RAGDOLL_RANGE studs of the camera (otherwise the Death clip plays as before). The
-- juggernaut keeps its own Death clip.
local RAGDOLL_MAX, RAGDOLL_RANGE, RAGDOLL_FADE = 8, 220, 2.4
local RAGDOLL_PUSH, RAGDOLL_UP, RAGDOLL_SPIN = 24, 15, 5
local LIMB_LIMITS: { [string]: { number } } = { -- part1 name -> { swing degrees, twist degrees }
	Head = { 40, 30 }, UpperTorso = { 25, 15 },
	LeftUpperArm = { 85, 45 }, RightUpperArm = { 85, 45 }, LeftLowerArm = { 70, 10 }, RightLowerArm = { 70, 10 },
	LeftHand = { 30, 10 }, RightHand = { 30, 10 },
	LeftUpperLeg = { 60, 25 }, RightUpperLeg = { 60, 25 }, LeftLowerLeg = { 65, 8 }, RightLowerLeg = { 65, 8 },
	LeftFoot = { 25, 8 }, RightFoot = { 25, 8 },
}
local ragdollCount = 0
local function policeRagdoll(model: Model, hitDir: any)
	local root = model:FindFirstChild("HumanoidRootPart")
	local cam = workspace.CurrentCamera
	if ragdollCount >= RAGDOLL_MAX or not (root and root:IsA("BasePart")) or not cam
		or (root.Position - cam.CFrame.Position).Magnitude > RAGDOLL_RANGE then
		return
	end
	local okClone, copy = pcall(function()
		return model:Clone()
	end)
	if not okClone or not copy then
		return
	end
	ragdollCount += 1
	local dir = if typeof(hitDir) == "Vector3" and hitDir.Magnitude > 0.01 then Vector3.new(hitDir.X, 0, hitDir.Z).Unit else -root.CFrame.LookVector
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = 1
			d.CanCollide = false -- (this client only: the ragdoll must not land on the hidden body, nor the player bump it)
		end
	end
	local view = enemyViews[model]
	if view and view.Billboard then
		view.Billboard.Enabled = false
	end
	copy.Name = "PoliceRagdoll"
	for _, d in copy:GetDescendants() do
		if d:IsA("Humanoid") or d:IsA("BaseScript") or d:IsA("BillboardGui") or d:IsA("ProximityPrompt") or d:IsA("Highlight") or d:IsA("Sound") then
			d:Destroy()
		end
	end
	local joints = {}
	for _, d in copy:GetDescendants() do
		if d:IsA("Motor6D") then
			table.insert(joints, d)
		end
	end
	for _, m in joints do
		local p0, p1 = m.Part0, m.Part1
		if p0 and p1 and p0.Name ~= "HumanoidRootPart" and p1.Name ~= "HumanoidRootPart" then
			local lim = LIMB_LIMITS[p1.Name]
			if lim then
				local a0 = Instance.new("Attachment")
				a0.Name = "RagA0"
				a0.CFrame = m.C0 * CFrame.Angles(0, 0, -math.pi / 2) -- primary axis (X) down the limb
				a0.Parent = p0
				local a1 = Instance.new("Attachment")
				a1.Name = "RagA1"
				a1.CFrame = p1.CFrame:ToObjectSpace(p0.CFrame * a0.CFrame) -- the same point and turn as a0 in this pose
				a1.Parent = p1
				local bs = Instance.new("BallSocketConstraint")
				bs.Attachment0, bs.Attachment1 = a0, a1
				bs.LimitsEnabled = true
				bs.UpperAngle = lim[1]
				bs.TwistLimitsEnabled = true
				bs.TwistLowerAngle, bs.TwistUpperAngle = -lim[2], lim[2]
				bs.Restitution = 0
				bs.Parent = p1
				local nc = Instance.new("NoCollisionConstraint")
				nc.Part0, nc.Part1 = p0, p1
				nc.Parent = p1
			else
				local w = Instance.new("WeldConstraint")
				w.Part0, w.Part1 = p0, p1
				w.Parent = p1
			end
		end
		m:Destroy()
	end
	local hrp = copy:FindFirstChild("HumanoidRootPart")
	if hrp then
		hrp:Destroy()
	end
	local parts: { BasePart } = {}
	for _, d in copy:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanQuery, d.CanTouch = false, false
			d.CanCollide = LIMB_LIMITS[d.Name] ~= nil or d.Name == "LowerTorso"
			d.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.6, 0, 1, 1)
			d.LocalTransparencyModifier = 0
			table.insert(parts, d)
		end
	end
	copy.Parent = workspace
	local v = dir * RAGDOLL_PUSH + Vector3.new(0, RAGDOLL_UP, 0)
	local spin = Vector3.yAxis:Cross(dir) * RAGDOLL_SPIN
	for _, p in parts do
		p.AssemblyLinearVelocity = v
		if p.Name == "UpperTorso" or p.Name == "LowerTorso" then
			p.AssemblyAngularVelocity = spin
		end
	end
	task.delay(RAGDOLL_FADE, function()
		for _, d in copy:GetDescendants() do
			if d:IsA("BasePart") then
				TweenService:Create(d, TweenInfo.new(0.8), { Transparency = 1 }):Play()
			elseif d:IsA("Decal") then
				TweenService:Create(d, TweenInfo.new(0.8), { Transparency = 1 }):Play()
			end
		end
		task.wait(0.9)
		copy:Destroy()
		ragdollCount -= 1
	end)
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
	elseif head and kind == "Juggernaut" then
		-- the boss's health over its head (user 2026-11-16: "Sì, sopra la testa", once the event pill was gone): name and
		-- level, a bar with a light trail of the damage and the HP inside; red when enraged, "STUNNED x2" while dazed
		local bb = new("BillboardGui", { Name = "WH_BossBar", Adornee = head, Size = UDim2.fromOffset(250, 50), StudsOffsetWorldSpace = Vector3.new(0, 4.5, 0), AlwaysOnTop = true, MaxDistance = 300, LightInfluence = 0, ResetOnSpawn = false }, playerGui)
		local name = label(bb, "Name", "JUGGERNAUT", 17, hex("E2C4FF"), { Size = UDim2.new(1, 0, 0, 20) })
		local bar = new("Frame", { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = hex("1A0A14") }, bb)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, bar)
		new("UIStroke", { Thickness = 2.5, Color = BLACK }, bar)
		local ghost = new("Frame", { Name = "Ghost", Size = UDim2.fromScale(1, 1), BackgroundColor3 = hex("FFF2B0") }, bar)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, ghost)
		local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1) }, bar)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, fill)
		gradient(fill, PAL.purple)
		local hp = label(bar, "HP", "", 14, WHITE, { Size = UDim2.fromScale(1, 1) })
		v.Billboard, v.Bar, v.Fill = bb, bar, fill
		v.Boss = { Name = name, Ghost = ghost, Hp = hp }
	end
	local ghostToken = 0
	local function refresh()
		local h, m = model:GetAttribute("Health"), model:GetAttribute("MaxHealth")
		if v and v.Fill and typeof(h) == "number" and typeof(m) == "number" and m > 0 then
			local frac = math.clamp(h / m, 0, 1)
			TweenService:Create(v.Fill, TweenInfo.new(0.15), { Size = UDim2.fromScale(frac, 1) }):Play()
			local boss = v.Boss
			if boss then
				-- the light trail catches up a moment after the hit
				ghostToken += 1
				local my = ghostToken
				task.delay(0.45, function()
					if my == ghostToken and boss.Ghost.Parent then
						TweenService:Create(boss.Ghost, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(frac, 1) }):Play()
					end
				end)
				boss.Hp.Text = fmt(math.ceil(h)) .. " / " .. fmt(m)
			end
		end
	end
	-- the boss's name line and colours follow its level, rage and stun
	local function refreshBoss()
		local boss = v and v.Boss
		if not boss or not v.Fill then
			return
		end
		local lv = model:GetAttribute("Level")
		local enraged = model:GetAttribute("Enraged") == true
		local stunned = model:GetAttribute("Act") == "Stun"
		boss.Name.Text = "JUGGERNAUT  LV " .. tostring(lv or 1) .. (if stunned then "  -  STUNNED x2" elseif enraged then "  -  ENRAGED" else "")
		boss.Name.TextColor3 = if stunned then hex("FFD24A") elseif enraged then hex("FF6A6A") else hex("E2C4FF")
		gradient(v.Fill, if enraged then PAL.red else PAL.purple)
		if v.Billboard then
			v.Billboard.Enabled = model:GetAttribute("Dead") ~= true
		end
	end
	model:GetAttributeChangedSignal("Health"):Connect(refresh)
	model:GetAttributeChangedSignal("MaxHealth"):Connect(refresh)
	for _, a in { "Level", "Enraged", "Act", "Dead" } do
		model:GetAttributeChangedSignal(a):Connect(refreshBoss)
	end
	refresh()
	refreshBoss()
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

-- (Agent A, 2026-11-22) declared here, defined further down with the hit-direction marks: stepEnemies uses it
local hitDirection: (Vector3?, Color3?) -> ()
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
			-- (Agent A, 2026-11-22) a guard taking aim at me: an orange mark at the edge toward it and a dry click, once per aim
			local actAt = (model:GetAttribute("ActAt") or 0) :: number
			if target == player and since < EventConfig.Guard.FirstShot and ((v :: any).AimWarnAt or -1) ~= actAt then
				(v :: any).AimWarnAt = actAt
				hitDirection(from, Color3.fromRGB(255, 150, 40))
				Feedback.playId("rbxassetid://9116320625", 0.25, 1.4)
			end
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

-- Where a hit came from (Agent A, 2026-11-22: LifeSystem sends `from`, nothing used it): a red bar on a circle around
-- the crosshair, turned toward the attacker (behind = at the bottom), fading in about a second. Pool of 4. The same
-- layer flashes the screen's edge in an event's colour when the event goes live (edgeFlash).
local dirGui: ScreenGui? = nil
local dirBars: { Frame } = {}
local dirNext = 0
local function dirLayer(): ScreenGui
	local g = dirGui
	if g and g.Parent then
		return g
	end
	local ng = Instance.new("ScreenGui")
	ng.Name = "WH_HitDirection"
	ng.IgnoreGuiInset = true
	ng.ResetOnSpawn = false
	ng.DisplayOrder = 7
	ng.Parent = player:WaitForChild("PlayerGui")
	dirGui = ng
	dirBars = {}
	return ng
end
hitDirection = function(from: Vector3?, colour: Color3?)
	local cam = workspace.CurrentCamera
	if typeof(from) ~= "Vector3" or not cam then
		return
	end
	local rel = cam.CFrame:PointToObjectSpace(from)
	local flat = Vector2.new(rel.X, -rel.Z)
	if flat.Magnitude < 0.5 then
		return
	end
	local angle = math.atan2(flat.X, flat.Y) -- 0 = ahead, positive = to the right
	local g = dirLayer()
	dirNext = dirNext % 4 + 1
	local bar = dirBars[dirNext]
	if not bar then
		local b = Instance.new("Frame")
		b.AnchorPoint = Vector2.new(0.5, 0.5)
		b.BorderSizePixel = 0
		b.BackgroundColor3 = Color3.fromRGB(255, 50, 50)
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.5, 0)
		c.Parent = b
		local st = Instance.new("UIStroke")
		st.Thickness = 2.5
		st.Parent = b
		b.Parent = g
		dirBars[dirNext] = b
		bar = b
	end
	bar.BackgroundColor3 = colour or Color3.fromRGB(255, 50, 50) -- (red for a hit, orange for a guard taking aim)
	local vp = cam.ViewportSize
	local k = math.clamp(vp.Y / 900, 0.55, 1.15)
	local radius = vp.Y * 0.3
	bar.Position = UDim2.fromOffset(vp.X / 2 + math.sin(angle) * radius, vp.Y / 2 - math.cos(angle) * radius)
	bar.Rotation = math.deg(angle)
	bar.Size = UDim2.fromOffset(170 * k, 20 * k)
	bar.BackgroundTransparency = 0.05
	local stroke = bar:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = 0
	end
	bar.Visible = true
	if not Feedback.reduced() then
		TweenService:Create(bar, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(130 * k, 18 * k) }):Play()
	end
	local fade = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.25)
	TweenService:Create(bar, fade, { BackgroundTransparency = 1 }):Play()
	if stroke then
		TweenService:Create(stroke, fade, { Transparency = 1 }):Play()
	end
end
local edgeFrame: Frame? = nil
local function edgeFlash(colour: Color3)
	local g = dirLayer()
	local f = edgeFrame
	if not f or not f.Parent then
		local nf = Instance.new("Frame")
		nf.Name = "EventEdge"
		nf.BackgroundTransparency = 1
		nf.Size = UDim2.fromScale(1, 1)
		local st = Instance.new("UIStroke")
		st.Thickness = 28
		st.Transparency = 1
		st.Parent = nf
		nf.Parent = g
		edgeFrame = nf
		f = nf
	end
	local st = (f :: Frame):FindFirstChildOfClass("UIStroke")
	if not st then
		return
	end
	local cam = workspace.CurrentCamera
	st.Thickness = 28 * math.clamp((if cam then cam.ViewportSize.Y else 800) / 900, 0.55, 1.15)
	-- (a stroke draws outside its frame: inset the frame by the stroke so the band lands on screen)
	local fr = f :: Frame
	fr.AnchorPoint = Vector2.new(0.5, 0.5)
	fr.Position = UDim2.fromScale(0.5, 0.5)
	fr.Size = UDim2.new(1, -2 * st.Thickness, 1, -2 * st.Thickness)
	st.Color = colour
	st.Transparency = if Feedback.reduced() then 0.55 else 0.15
	TweenService:Create(st, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.15), { Transparency = 1 }):Play()
end
-- a loot pile blinks its label for its last 8 seconds (Agent A, 2026-11-22: it vanished with no warning)
local function blinkLootLater(at: Vector3)
	task.delay(0.3, function()
		local folder = workspace:FindFirstChild("WH_LootPiles")
		if not folder then
			return
		end
		local best: Model? = nil
		local bestDistance = 6
		for _, m in folder:GetChildren() do
			if m:IsA("Model") and m:GetAttribute("FbBlink") ~= true then
				local d = (m:GetPivot().Position - at).Magnitude
				if d < bestDistance then
					best, bestDistance = m, d
				end
			end
		end
		local pile = best
		if not pile then
			return
		end
		pile:SetAttribute("FbBlink", true)
		local linger = if typeof(EventConfig.Loot) == "table" and typeof(EventConfig.Loot.Linger) == "number" then EventConfig.Loot.Linger else 45
		task.delay(math.max(0, linger - 8.3), function()
			local bb = pile.Parent and pile:FindFirstChild("Label", true)
			local text = bb and bb:FindFirstChildWhichIsA("TextLabel")
			if not text then
				return
			end
			local stroke = text:FindFirstChildOfClass("UIStroke")
			local baseText = text.TextTransparency
			local baseStroke = if stroke then stroke.Transparency else 0
			for i = 1, 16 do
				if not pile.Parent then
					return
				end
				local dim = i % 2 == 1
				text.TextTransparency = if dim then 0.7 else baseText
				if stroke then
					stroke.Transparency = if dim then 0.7 else baseStroke
				end
				task.wait(if i > 10 then 0.25 else 0.5)
			end
		end)
	end)
end

local function onHurt(amount: number, from: Vector3?)
	hitDirection(from)
	vignetteLevel = math.min(1, vignetteLevel + 0.45 + amount / 60)
	shake(1.2 + amount / 15, 0.22)
	play("PlayerHit", nil, 0.9)
	hpShownAt = os.clock()
	if hud then
		hud:HealthHit()
	end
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

local lastBeat = 0
local function stepHealth(now: number, dt: number)
	local h = myHumanoid()
	local health = if h then h.Health else 0
	local max = if h then h.MaxHealth else 100
	local frac = if max > 0 then math.clamp(health / max, 0, 1) else 0
	if health < lastHealth - 0.01 then
		hpShownAt = now
	end
	lastHealth = health
	local ev = state:GetAttribute("Event")
	local badEvent = state:GetAttribute("Phase") ~= "Idle" and typeof(ev) == "string" and EventConfig.Events[ev] ~= nil and not EventConfig.Events[ev].Good
	local show = not inMenu() and player:GetAttribute("Eliminated") ~= true and state:GetAttribute("GameOver") ~= true and (frac < 0.999 or now - hpShownAt < 3 or badEvent)
	if hud then
		hud:Health(health, max, show, dt)
	end
	-- red edges: a hit flash that decays, plus a pulse when low
	vignetteLevel = math.max(0, vignetteLevel - 1.6 * dt)
	local low = if frac < 0.35 and health > 0 then (0.35 - frac) / 0.35 * (0.35 + 0.25 * math.sin(now * 6)) else 0
	setVignette(math.max(vignetteLevel, low))
	-- a heartbeat under 25 % health (Agent A, 2026-11-22: the low-health pulse was visual only)
	if frac < 0.25 and health > 0 and show and now - lastBeat > 0.85 then
		lastBeat = now
		Feedback.playId("rbxassetid://9113480917", 0.22, 1.5, 0.12)
	end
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
		focus = Vector3.new(0, 3, 30) -- (A, 2026-12-20, record A-2026-12-20-map-light-layout) the burn dais is 8 south
		wantPos = Vector3.new(math.sin(a) * 42, 17, 30 + math.cos(a) * 26) -- (same record) 42 and 17, were 60 and 21: inside the side walls (x +-48; a wall hid the hall for a third of the turn) and under the chandeliers (y 20.5)
		outSub.Text = if state:GetAttribute("GameOver") == true then "" else "NOBODY LEFT TO WATCH"
		prevButton.Visible = false
		nextButton.Visible = false
	end
	local cp = camPos or wantPos
	cp = cp:Lerp(wantPos, math.clamp(dt * 5, 0, 1))
	camPos = cp
	camera.CFrame = CFrame.lookAt(cp, focus)
end

local lastOutSound = -10 -- (A, 2026-11-29 sound pass)
local function startSpectating()
	if spectating then
		return
	end
	spectating = true
	camPos = camera.CFrame.Position
	outScreen.Visible = state:GetAttribute("GameOver") ~= true
	freeMouse.Visible = true
	UserInputService.MouseIconEnabled = true
	-- (A, 2026-11-29 sound pass) one PlayerOut only: game over plays Defeat in showGameOver (it used to play PlayerOut twice in a frame)
	if state:GetAttribute("GameOver") ~= true and os.clock() - lastOutSound > 1 then
		lastOutSound = os.clock()
		play("PlayerOut")
	end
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
		-- (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag; user: count it like LOOTED) in bag spots, like LOOTED (was items)
		local total = (loop:GetAttribute("TotalSpots") or 0) :: number
		local burned = (loop:GetAttribute("BurnedSpots") or 0) :: number
		burnedPct = if total > 0 then math.floor(burned / total * 100 + 0.5) else 0
	end
	statRows[1].Text = string.format("TIME PLAYED   %d:%02d", math.floor(played / 60), played % 60)
	statRows[2].Text = string.format("VAULT BURNED   %d%%", burnedPct)
	statRows[3].Text = string.format("EVENTS   %d", state:GetAttribute("Count") or 0)
	statRows[4].Text = string.format("TOKENS   %s", fmt((player:GetAttribute("Tokens") or 0) :: number))
	statRows[5].Text = string.format("GEMS   %s", fmt((player:GetAttribute("Gems") or 0) :: number))
	statRows[4].TextColor3 = ResultsPanel.Colors.Tokens
	statRows[5].TextColor3 = ResultsPanel.Colors.Gems
	-- why it ended (Agent A, 2026-11-22: GAME OVER gave no reason): the only way to lose is the whole crew knocked out
	if results.Message.Text == "" then
		results.Message.Text = "THE WHOLE CREW WAS KNOCKED OUT"
	end
	results.Show()
	-- (A, 2026-11-29 sound pass) game over stinger = Defeat (once)
	lastOutSound = os.clock()
	Feedback.play("Defeat")
	startSpectating()
	outScreen.Visible = false
end

againButton.MouseButton1Click:Connect(function()
	againText.Text = "RESTARTING..."
	action:FireServer("PlayAgain")
end)
lobbyButton.MouseButton1Click:Connect(function()
	lobbyText.Text = "LEAVING..."
	action:FireServer("Lobby")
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

----------------------------------------------------------------------------------------------------
-- Event notices (Agent A, 2026-11-25, record A-2026-11-25-events-upgrades-gauntlet; user: "tutti gli avvisi ... come
-- nella foto vanno tolti, col text grande ... facciamo questi avvisi e senza timer, solo poco prima avvisiamo e quando
-- parte, e poco prima che finisce e quando finisce" + "sugli avvisi importanti come raid ... un'animazione sul testo con
-- un suono di allarme in sottofondo ... fatto bene e polished"; approved mockup events-upgrades/1_event_notices.png).
-- The big HUD notice (Shared/NoticeText through Feedback.notice, kind "<colour>:<event>": HUD adds the event's icon),
-- with no timer: when the event is announced (EventConfig.Warning s before), when it starts (a bad event: after its
-- entrance cutscene), shortly before it ends (a rain ENDING_SOON s before its end, a raid at its last guard, the
-- juggernaut under BOSS_LOW of its health) and when it ends. A raid's and the juggernaut's red notices are alerts: the
-- words flash and beat (NoticeText), the screen's edge flashes red and a siren plays under them.
----------------------------------------------------------------------------------------------------
local ENDING_SOON = 5
local BOSS_LOW = 0.2
local EVENT_REASON: { [string]: string } = { TokenRain = "rain", GemRain = "gemrain", GuardRaid = "raid", Juggernaut = "boss" }
local EVENT_LINES: { [string]: { [string]: string } } = {
	-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue; readiness audit S3) "Run into": a click grabs no drop, walking does
	TokenRain = { Warn = "TOKEN RAIN INCOMING! Run into the tokens!", Start = "TOKEN RAIN! Run into the falling tokens!", Soon = "TOKEN RAIN ENDING! Run into the last tokens!" },
	GemRain = { Warn = "GEM RAIN INCOMING! Run into the gems!", Start = "GEM RAIN! Run into the falling gems!", Soon = "GEM RAIN ENDING! Run into the last gems!" },
	GuardRaid = { Warn = "GUARD RAID INCOMING! Get your weapon out", Start = "GUARD RAID! Knock the guards out", Soon = "LAST GUARD! Finish the raid" },
	Juggernaut = { Warn = "JUGGERNAUT INCOMING! Get your weapon out", Start = "JUGGERNAUT! Take it down", Soon = "JUGGERNAUT ALMOST DOWN! Finish it" },
}
-- the siren under an alert (Creator Store, Roblox-licensed): Pro Sound Effects "Damage Zone Alarm 2 (SFX)", 9114024787,
-- a fast two-tone police-like alarm; looped, faded in and out, slower and lower for the juggernaut, random pitch
local SIREN_ID = "rbxassetid://9114024787"
local SIREN_VOLUME = 0.22 -- (A, 2026-11-29 sound pass) 0.3 -> 0.22
local siren: Sound? = nil
local sirenTurn = 0
local function playSiren(seconds: number, low: boolean?, soft: boolean?) -- soft: (A, 2026-12-03) the raid's, quieter
	sirenTurn += 1
	local myTurn = sirenTurn
	local s = siren
	if not s or not s.Parent then
		local ns = Instance.new("Sound")
		ns.Name = "WH_EventSiren"
		ns.SoundId = SIREN_ID
		ns.Looped = true
		ns.Volume = 0
		if sfxGroup and sfxGroup:IsA("SoundGroup") then
			ns.SoundGroup = sfxGroup
		end
		ns.Parent = SoundService
		siren = ns
		s = ns
	end
	local snd = s :: Sound
	raidSoftEq(snd, soft == true)
	snd.PlaybackSpeed = (if low then 0.86 else 1) * Feedback.pitch()
	snd.TimePosition = 0
	snd.Volume = 0
	snd:Play()
	TweenService:Create(snd, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Volume = SIREN_VOLUME * (if soft and RAID_SOFT then RAID_SOFT.Siren or 1 else 1) }):Play()
	task.delay(math.max(0.3, seconds - 0.7), function()
		if sirenTurn ~= myTurn then
			return
		end
		local tw = TweenService:Create(snd, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Volume = 0 })
		tw:Play()
		tw.Completed:Once(function()
			if sirenTurn == myTurn then
				snd:Stop()
			end
		end)
	end)
end
-- moment: "Warn" | "Start" | "Soon" (or any, with text); base: the colour ("good" / "gems" / "bad" / "info"), by default
-- the event's own; reason: the icon key HUD uses (EVENT_REASON by default, "won" for a tick)
local function eventNotice(id: string, moment: string, base: string?, text: string?, reason: string?)
	local ev = EventConfig.Events[id]
	if not ev or player:GetAttribute("InGame") ~= true or state:GetAttribute("GameOver") == true then
		return -- (not in the lobby or the menu: another crew's event; not over the results screen)
	end
	local lines = EVENT_LINES[id]
	local msg = text or (if lines then lines[moment] else nil)
	if not msg then
		return
	end
	local kind = base or (if not ev.Good then "bad" elseif id == "GemRain" then "gems" else "good")
	Feedback.notice(msg, kind .. ":" .. (reason or EVENT_REASON[id] or "rain"))
	if kind == "bad" then
		if moment == "Warn" then -- (A, 2026-11-29 sound pass) siren only at the warning, not again at the start
			playSiren(3.6, id == "Juggernaut", softEvent(id))
		end
		edgeFlash(PAL.red[1])
	end
end
local soonShown = false -- this event's "shortly before the end" notice has shown
local function eventStarted(id: string)
	soonShown = false
	local ev = EventConfig.Events[id]
	if not ev then
		return
	end
	if ev.Good then
		eventNotice(id, "Start")
		local endsAt = state:GetAttribute("EndsAt")
		if typeof(endsAt) == "number" then
			local wait = endsAt - workspace:GetServerTimeNow() - ENDING_SOON
			if wait > 1 then
				task.delay(wait, function()
					if not soonShown and state:GetAttribute("Event") == id and state:GetAttribute("Phase") == "Active" then
						soonShown = true
						eventNotice(id, "Soon")
					end
				end)
			end
		end
	else
		-- a bad event opens with its entrance cutscene (EventCutscenes; the HUD is hidden): its notice waits for the end
		task.spawn(function()
			local t0 = os.clock()
			local cutAt, cutLen = state:GetAttribute("CutAt"), state:GetAttribute("CutLen")
			if typeof(cutAt) == "number" and cutAt > 0 and typeof(cutLen) == "number" then
				local left = cutAt + cutLen - workspace:GetServerTimeNow()
				if left > 0 then
					task.wait(left + 0.15)
				end
			end
			while os.clock() - t0 < 14 and player:GetAttribute("InCutscene") == true do
				task.wait(0.1)
			end
			if state:GetAttribute("Event") == id and state:GetAttribute("Phase") == "Active" then
				eventNotice(id, "Start")
			end
		end)
	end
end

fx.OnClientEvent:Connect(function(kind: string, a: any, b: any, c: any, d: any, f: any)
	if kind == "Drops" then
		addDrops(a)
	elseif kind == "Warn" then
		local ev = EventConfig.Events[a]
		if ev then
			play(if ev.Good then "WarnGood" elseif a == "Juggernaut" then "WarnBoss" else "WarnGuards")
			-- (Agent A, 2026-11-25) the big HUD notice, no timer (see Event notices; it was "Bonus / Danger in N seconds!")
			eventNotice(a, "Warn")
		end
	elseif kind == "Start" then
		local ev = EventConfig.Events[a]
		if ev then
			collectedValue = { Token = 0, Gem = 0 }
			rainKind = if a == "TokenRain" or a == "GemRain" then a else nil
			eventStarted(a) -- (Agent A, 2026-11-25) the start notice, and the rain's "ending" one later
			-- the event is live now (Agent A, 2026-11-22): the screen's edge flashes in its colour (no second title: the
			-- user wants one notice per event)
			if player:GetAttribute("InGame") == true then -- (not in the lobby or the menu: another crew's event)
				edgeFlash((PAL[ev.Color] or PAL.gold)[1])
			end
			-- (no second title at the start: the notice came with the warning)
			if ev.Good then
				play("StartGood")
				if a == "TokenRain" then
					play("TokenRain")
				end
			else
				shake(1.5, 0.4)
				-- (A, 2026-11-29 sound pass) no second gong at the boss start (the warning keeps it)
			end
		end
	elseif kind == "End" then
		if b == "won" then
			eventNotice(a, "End", "good", if a == "Juggernaut" then "JUGGERNAUT DOWN! Grab the gems" else "RAID OVER! Grab what they dropped", "won")
			play("EventWon")
		elseif a == "TokenRain" or a == "GemRain" then
			local got = if a == "TokenRain" then collectedValue.Token else collectedValue.Gem
			if player:GetAttribute("InGame") == true then -- (only for players in this heist)
				-- (Agent A, 2026-11-25) the big HUD notice with the rain's take (was a "RAIN TOTAL" / "RAIN OVER" popup)
				local over = if a == "TokenRain" then "TOKEN RAIN OVER!" else "GEM RAIN OVER!"
				eventNotice(a, "End", nil, if got > 0 then string.format("%s +%s %s", over, fmt(got), if a == "TokenRain" then "tokens" else "gems") else over .. " Back to the money")
				-- (A, 2026-11-29 sound pass) rain payoff: Cascade + count-up when something was collected
				if got > 0 then
					Feedback.play("Cascade")
					Feedback.countUp(math.clamp(math.floor(3 + math.log10(got + 1) * 1.8), 3, 10))
				else
					Feedback.play("Close")
				end
			end
		elseif (a == "GuardRaid" or a == "Juggernaut") and player:GetAttribute("InGame") == true and state:GetAttribute("GameOver") ~= true then
			Feedback.play("EventLost") -- (A, 2026-11-29 sound pass) raid lost / timed out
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
				-- (Agent A, 2026-11-22) a knock-out sounds: a heavy thud at the enemy (Pro Sound Effects, the intro's)
				local me = myRoot()
				if player:GetAttribute("InGame") == true and me and (me.Position - pos).Magnitude < 160 then -- (this heist, in earshot)
					Feedback.playId("rbxassetid://9113480917", if big then 0.6 else 0.35, if big then 0.75 else 1.0, 0.12)
				end
				if big then
					shake(3, 0.6)
				end
			end
			if a:GetAttribute("Rig") == "Police" then
				policeRagdoll(a, b) -- (A, 2026-12-07, fix list) b: the hit's direction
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
			eventNotice("Juggernaut", "Enraged", "bad", "JUGGERNAUT ENRAGED! It hits faster now") -- (A, 2026-11-25: an alert)
			local h = new("Highlight", { Adornee = a, FillTransparency = 1, OutlineColor = hex("FF2A2A"), OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.Occluded }, a)
			h.Name = "WH_Enraged"
			shake(2, 0.4)
			play("BossRoar", headOf(a), 0.3) -- (Agent A, 2026-11-22: the enrage had no sound of its own)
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
		if typeof(a) == "Vector3" and player:GetAttribute("InGame") == true then
			blinkLootLater(a)
		end
	elseif kind == "LootTaken" then
		popup("+$" .. fmt(a) .. if b then (if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 then " (full!)" else " (bag full!)") else "", hex("8CFF5A"), 28) -- (B, 2026-12-18, RackV2)
		play("TokenPickup")
	elseif kind == "Out" then
		if typeof(a) == "Instance" and a:IsA("Player") and a ~= player then
			popup(string.upper(a.DisplayName) .. " IS OUT!", hex("FF4040"), 26)
			-- (Agent A, 2026-11-22) a soft gong: a teammate is out
			if player:GetAttribute("InGame") == true then
				Feedback.playId("rbxassetid://9114630843", 0.22, 1.1, 0.28, 1.2)
			end
		end
	elseif kind == "Restarting" then
		againText.Text = "RESTARTING..."
	elseif kind == "RestartFailed" then
		againText.Text = "PLAY AGAIN"
		popup(tostring(a), WHITE, 22)
	elseif kind == "LobbyFailed" then
		lobbyText.Text = "RETURN TO LOBBY"
		results.Message.Text = tostring(a)
	end
end)

----------------------------------------------------------------------------------------------------
-- frame loop
----------------------------------------------------------------------------------------------------

hud = EventHUD.new(gui, {
	State = state,
	InMenu = inMenu,
	BossModel = bossModel,
	Collected = function()
		return collectedValue
	end,
	Fmt = fmt,
	Panel = false, -- the event pill is off (user 2026-11-16): only the notices
})
EventMusic.start(state, inMenu)

RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	stepDrops(now)
	stepEnemies(dt)
	stepBits(dt)
	stepHealth(now, dt)
	hud:Step(dt)
	stepSpectate(dt)
	-- (A, 2026-11-17) also off during an entrance cutscene (EventCutscenes sets the player attribute EventCutscene)
	local en = not inMenu() and player:GetAttribute("EventCutscene") ~= true
	if gui.Enabled ~= en then
		gui.Enabled = en
	end
end)

----------------------------------------------------------------------------------------------------
-- Alarm edge and the last moments of a raid / the juggernaut (Agent A; the event line pill of 2026-11-22 is gone: user
-- 2026-11-25, no timer pills, the big notices of "Event notices" say it). While a dangerous event is announced or runs,
-- the screen's edge breathes a faint red. Only in the heist, never over a cutscene or the menu.
----------------------------------------------------------------------------------------------------
-- (the respawn countdown below ticks with it) Pro Sound Effects "Gambling Chips 1" (Creator Store, Roblox-licensed)
local LINE_TICK = "rbxassetid://9114551884"
local alarmFrame: Frame? = nil
local alarmTween: Tween? = nil
local alarmOn = false
local function setAlarm(on: boolean)
	if on == alarmOn then
		return
	end
	alarmOn = on
	local f = alarmFrame
	if not f or not f.Parent then
		local nf = Instance.new("Frame")
		nf.Name = "AlarmEdge"
		nf.BackgroundTransparency = 1
		nf.Size = UDim2.fromScale(1, 1)
		local st = Instance.new("UIStroke")
		st.Color = Color3.fromRGB(255, 40, 40)
		st.Thickness = 18
		st.Transparency = 1
		st.Parent = nf
		nf.Parent = dirLayer()
		alarmFrame = nf
		f = nf
	end
	local st = (f :: Frame):FindFirstChildOfClass("UIStroke")
	if not st then
		return
	end
	if alarmTween then
		alarmTween:Cancel()
		alarmTween = nil
	end
	if on then
		local cam = workspace.CurrentCamera
		st.Thickness = 22 * math.clamp((if cam then cam.ViewportSize.Y else 800) / 900, 0.55, 1.15)
		local fr = f :: Frame -- (inset by the stroke: it draws outside its frame)
		fr.AnchorPoint = Vector2.new(0.5, 0.5)
		fr.Position = UDim2.fromScale(0.5, 0.5)
		fr.Size = UDim2.new(1, -2 * st.Thickness, 1, -2 * st.Thickness)
		if Feedback.reduced() then
			st.Transparency = 0.75
		else
			st.Transparency = 0.84
			local tw = TweenService:Create(st, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.58 })
			alarmTween = tw
			tw:Play()
		end
	else
		TweenService:Create(st, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { Transparency = 1 }):Play()
	end
end
local lineAcc = 0
RunService.Heartbeat:Connect(function(dt)
	lineAcc += dt
	if lineAcc < 0.1 then
		return
	end
	lineAcc = 0
	local phase = state:GetAttribute("Phase")
	local id = state:GetAttribute("Event")
	local ev = if typeof(id) == "string" then EventConfig.Events[id] else nil
	local hudGui = player:FindFirstChildOfClass("PlayerGui") and (player :: any).PlayerGui:FindFirstChild("HeistHud")
	local live = ev ~= nil and player:GetAttribute("InGame") == true and player:GetAttribute("InCutscene") ~= true and not inMenu()
		and hudGui ~= nil and hudGui.Enabled
	-- shortly before the end of a raid (its last guard) or of the juggernaut (under BOSS_LOW of its health)
	if live and phase == "Active" and not soonShown and typeof(id) == "string" then
		if id == "GuardRaid" then
			local leftN, total = state:GetAttribute("GuardsLeft"), state:GetAttribute("GuardsTotal")
			if typeof(leftN) == "number" and typeof(total) == "number" and total > 1 and leftN == 1 then
				soonShown = true
				eventNotice(id, "Soon", "info")
			end
		elseif id == "Juggernaut" then
			local hp, max = state:GetAttribute("BossHealth"), state:GetAttribute("BossMax")
			if typeof(hp) == "number" and typeof(max) == "number" and max > 0 and hp > 0 and hp / max <= BOSS_LOW then
				soonShown = true
				eventNotice(id, "Soon", "info")
				Feedback.play("BossLow") -- (A, 2026-11-29 sound pass) boss at ~20% hp
			end
		end
	end
	setAlarm(live and ev ~= nil and (phase == "Active" or phase == "Warning") and not ev.Good)
end)

-- Last Stand (Agent A, 2026-11-22: its shield is invisible): the screen's edge flashes gold when the talent fires
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	local n = player:GetAttribute("Notice")
	if typeof(n) == "string" and string.sub(n, 1, 10) == "LAST STAND" and player:GetAttribute("InGame") == true then
		edgeFlash(GOLD)
		Feedback.playId("rbxassetid://9120972444", 0.3, 0.85, 0.02)
	end
end)

-- The respawn after an extra life (Agent A, 2026-11-22): a big "RESPAWNING n" counts down at the centre until the new
-- character arrives (LifeSystem's REVIVE_DELAY, about 4 s), with a tick each second. Not when the player is out.
local respawnLabel: TextLabel? = nil
local respawnTurn = 0
local function respawnCountdown()
	respawnTurn += 1
	local turn = respawnTurn
	local l = respawnLabel
	if not l or not l.Parent then
		local nl = Instance.new("TextLabel")
		nl.Name = "Respawning"
		nl.AnchorPoint = Vector2.new(0.5, 0.5)
		nl.Position = UDim2.fromScale(0.5, 0.42)
		nl.Size = UDim2.fromOffset(0, 60)
		nl.AutomaticSize = Enum.AutomaticSize.X
		nl.BackgroundTransparency = 1
		nl.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
		nl.TextColor3 = Color3.new(1, 1, 1)
		nl.TextSize = 46
		local st = Instance.new("UIStroke")
		st.Thickness = 4
		st.LineJoinMode = Enum.LineJoinMode.Round
		st.Parent = nl
		local sc = Instance.new("UIScale")
		sc.Parent = nl
		nl.Parent = dirLayer()
		respawnLabel = nl
		l = nl
	end
	local label = l :: TextLabel
	local sc = label:FindFirstChildOfClass("UIScale")
	for n = 4, 1, -1 do
		if turn ~= respawnTurn or player:GetAttribute("Eliminated") == true then
			break
		end
		label.Text = "RESPAWNING  " .. n
		label.Visible = true
		Feedback.playId(LINE_TICK, 0.35, 1.05)
		if sc and not Feedback.reduced() then
			sc.Scale = 1.2
			TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
		task.wait(1)
	end
	if turn == respawnTurn then
		label.Visible = false
	end
end
local function watchDeath(character: Model)
	if respawnLabel then
		respawnTurn += 1
		respawnLabel.Visible = false -- (the new character arrived)
	end
	local hum = character:WaitForChild("Humanoid", 10)
	if hum and hum:IsA("Humanoid") then
		hum.Died:Connect(function()
			task.delay(0.6, function()
				if player:GetAttribute("InGame") == true and player:GetAttribute("Eliminated") ~= true and player.Character == character then
					respawnCountdown()
				end
			end)
		end)
	end
end
player.CharacterAdded:Connect(watchDeath)
if player.Character then
	task.spawn(watchDeath, player.Character)
end
