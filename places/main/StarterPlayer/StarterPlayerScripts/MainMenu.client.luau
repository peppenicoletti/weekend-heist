--!strict
-- MainMenu (Agent B): runs the join flow on this client.
--   ReplicatedFirst/WHLoading -> vault intro (Shared/Menu/IntroVault, skippable by click/tap/key, or skipped by the
--   SkipIntro setting) -> 3D menu in the casino (Shared/Menu/MenuPanels) -> PLAY.
-- Since 2026-12-14 (Agent A, record A-2026-12-14-remove-intro-scene; user: "puoi togliere l animazione iniziale? quella dove
-- si spacca il muro, e rimuovi tutto il caricamento in piu che quell animazione iniziale causa", then "Apertura col muro")
-- the vault intro does not play: the opening screen leads straight to the lobby under one cover (the old SKIP INTRO path),
-- with no wait for the saved SKIP INTRO setting. IntroVault stays in its place unused. The script before:
-- ServerStorage/Backups/RemoveOpening_2026-12-14/MainMenu_before.
-- Since 2026-11-22 (Agent A, record A-2026-11-22-no-main-menu; user: "secondo me puoi rimuovere direttamente il menu,
-- quando il player entra c'è solo l'animazione iniziale che porta direttamente alla lobby") the menu boards are not shown:
-- the intro's end (or the SkipIntro setting) calls goLobby, as PLAY did. MenuPanels is still built and destroyed unused
-- at goLobby, so the menu can come back by putting panels.Show() back in the two places marked below.
-- Since 2026-11-18 (user: a hub lobby with a HEIST gate and a SHOP; "l'animazione e il menu vanno prima di tutto appena
-- il gioco viene aperto") PLAY leads to the hideout lobby (Workspace.Lobby), not straight into the game:
--   * Lobby: the player walks around in third person, the menu music goes on, the lobby HUD shows (child module
--     LobbyHud: gems, SHOP and SETTINGS windows). The character has been there since it loaded (LobbyService).
--   * A pad of the HEIST gate sends the player in (ServerScriptService.LobbyService, Remotes.Lobby): "Depart" -> fade to
--     black; "Arrived" (the character is at the casino spawn) -> the hall view, then the camera flies to the character
--     and the game starts.
-- From the join until the game starts: LocalPlayer attribute InMenu = true, so the HUD ScreenGuis, the casino's
--   BillboardGuis and the game input stay off; everything is restored at the start (InMenu = false, which makes
--   EventController send "Started").
-- Music: "Kick in the Door (a)" plays from the intro through the menu and the lobby (SoundGroup Music) and fades out
--   when the game starts.
-- The script before the lobby is ServerStorage/B_Backups/MainMenu_before_lobby_2026-11-18.
-- Automated tests (agents can't click 3D buttons; Studio only on the server side):
--   LocalPlayer:SetAttribute("MenuLobby", true)         -> presses PLAY (skips the intro): the player is in the lobby
--   LocalPlayer:SetAttribute("MenuPlay", true)          -> the player is sent into the heist at once (no menu, no pad)
--   ReplicatedStorage:SetAttribute("DevSkipMenu", true) -> the same right after loading

local ContextActionService = game:GetService("ContextActionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local Menu = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Menu")
local MenuSettings = require(Menu:WaitForChild("MenuSettings"))
local MenuPanels = require(Menu:WaitForChild("MenuPanels"))
local LobbyHud = require(script:WaitForChild("LobbyHud"))
local LobbyAmbience = require(script:WaitForChild("LobbyAmbience"))
-- (A, 2026-11-26, record A-2026-11-26-looted-yields-light) the place's own light
local LightingBase = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LightingBase"))
local LoadingScreen = require(game:GetService("ReplicatedFirst"):WaitForChild("LoadingScreen"))
-- (A, 2026-12-10, record A-2026-12-10-lights-loading-priority) the light where the camera will be, before a cover lifts
local LightGate = require(game:GetService("ReplicatedFirst"):WaitForChild("LightGate"))

-- (B, 2026-11-30, record B-2026-11-30-two-places; user: "separa la lobby dal heist in due server diversi", "l'intro sbuca
-- nella lobby") the menu view, where the vault intro lands: the lobby from its back wall towards the HEIST gate (the lobby
-- place has no casino). It was the casino's view, which is now CASINO_CF.
local MENU_CF = CFrame.lookAt(Vector3.new(0, 15, 348), Vector3.new(0, 7, 305))
-- the trip's view behind the loading cover: from the spawn side, across the burn machine and upgrade machine to the money
-- mountain. Where there is no casino (the lobby place, while its crew teleports) the camera stays where it is.
local CASINO_CF = CFrame.lookAt(Vector3.new(34, 13, 34), Vector3.new(-30, 7, -8))
local function casinoView(): CFrame
	return if workspace:FindFirstChild("Casino") then CASINO_CF else camera.CFrame
end
-- Creator Store, Roblox-licensed (Courtesy of APM Music): "Getaway", album "Hustle and Heist", 124 s (A, 2026-12-13,
-- user "prova Getaway"; was "Kick in the Door (a)" 9042064244 at 0.45). Volume levelled by measured loudness: 177 vs 160.
local MENU_MUSIC = "rbxassetid://9045730577"
local MUSIC_VOLUME = 0.41

local lobby = workspace:WaitForChild("Lobby")

player:SetAttribute("InMenu", true)
MenuSettings.ApplyAll()

-- hide the game UI while in the lobby and the intro -----------------------------------------------------------------
local hiddenGuis: { [ScreenGui]: boolean } = {}
local touchAllowed = false -- the touch controls are off in the menu, on in the lobby (the player walks), off for the trip
local function isOurs(g: Instance): boolean
	return g.Name == "WHLoading" or g.Name:sub(1, 3) == "WH_" or (touchAllowed and g.Name == "TouchGui")
end
local function hide(g: Instance)
	if g:IsA("ScreenGui") and not isOurs(g) and g.Enabled and player:GetAttribute("InMenu") then
		hiddenGuis[g] = true
		g.Enabled = false
	end
end
for _, g in playerGui:GetChildren() do
	hide(g)
end
local guiAddedConn = playerGui.ChildAdded:Connect(function(g)
	task.defer(hide, g)
end)

-- the casino's world labels (machine signs, zone titles) stay off; the lobby's own (pad counters) stay on
local hiddenBillboards: { [BillboardGui]: boolean } = {}
local function hideBillboard(b: Instance)
	if b:IsA("BillboardGui") and b.Enabled and player:GetAttribute("InMenu") and not b:IsDescendantOf(lobby) then
		hiddenBillboards[b] = true
		b.Enabled = false
	end
end
for _, d in workspace:GetDescendants() do
	hideBillboard(d)
end
local billboardConn = workspace.DescendantAdded:Connect(function(d)
	if d:IsA("BillboardGui") then
		task.defer(hideBillboard, d)
	end
end)

-- menu music (plays in the lobby, fades out when the game starts). (A, 2026-12-20, record A-2026-12-20-loading-music) with
-- the new loading look (LoadingScreen.V2) the opening screen (ReplicatedFirst/WHLoading) starts it as the game loads: this
-- takes that Sound over, so it goes on into the lobby without a restart. A new one only when there is none.
local foundMusic = game:GetService("SoundService"):FindFirstChild("WH_MenuMusic")
local music: Sound
if foundMusic and foundMusic:IsA("Sound") then
	music = foundMusic
else
	music = Instance.new("Sound")
	music.Name = "WH_MenuMusic"
	music.SoundId = MENU_MUSIC
	music.Looped = true
	music.Volume = MUSIC_VOLUME
end
local musicGroup = game:GetService("SoundService"):FindFirstChild("Music")
if musicGroup and musicGroup:IsA("SoundGroup") and music.SoundGroup == nil then
	if music.IsPlaying then -- WHLoading's, at the group's volume by hand until now: the same loudness under the group
		music.Volume = math.min(10, music.Volume / math.max(0.01, musicGroup.Volume))
	end
	music.SoundGroup = musicGroup
end
music.Parent = game:GetService("SoundService")

-- the player list stays on in the lobby; the rest of the core UI is off until the game starts
local coreTypes = { Enum.CoreGuiType.Backpack, Enum.CoreGuiType.Health, Enum.CoreGuiType.EmotesMenu }
local coreWas: { [Enum.CoreGuiType]: boolean } = {}
for _, t in coreTypes do
	coreWas[t] = StarterGui:GetCoreGuiEnabled(t)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(t, false)
	end)
end

-- menu and lobby camera mode: Classic (free mouse for the menu, third person in the lobby); the game is first person ---
local gameCameraMode = player.CameraMode
local gameMaxZoom, gameMinZoom = player.CameraMaxZoomDistance, player.CameraMinZoomDistance
local function lobbyCamera(on: boolean)
	if on then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = 26
		player.CameraMinZoomDistance = 8
	else
		player.CameraMinZoomDistance = gameMinZoom
		player.CameraMaxZoomDistance = gameMaxZoom
		player.CameraMode = gameCameraMode
	end
end
lobbyCamera(true)
local cursorConn: RBXScriptConnection? = RunService.RenderStepped:Connect(function()
	UserInputService.MouseIconEnabled = true
end)

-- the game's own keys do nothing until the game starts (U / Q: the Upgrade window, Q since 2026-11-21 (was B), V: free
-- mouse); walking is sunk in the menu and on the trip, free in the lobby
local function sink(movement: boolean)
	ContextActionService:UnbindAction("WH_MenuSink")
	local keys: { Enum.KeyCode } = { Enum.KeyCode.U, Enum.KeyCode.Q, Enum.KeyCode.V }
	if movement then
		for _, k in { Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Space, Enum.KeyCode.Up, Enum.KeyCode.Down,
			Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.Thumbstick1, Enum.KeyCode.ButtonA } do
			table.insert(keys, k)
		end
	end
	ContextActionService:BindActionAtPriority("WH_MenuSink", function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 10, table.unpack(keys))
end
sink(true)

-- the lobby's own light, bloom and small animations on this client (child module LobbyAmbience); nil outside the lobby
local stopAmbience: (() -> ())? = nil

-- the trips (menu -> lobby, lobby -> casino) happen behind the loading screen (ReplicatedFirst/LoadingScreen: title, bar,
-- tip), the same look as the game's opening. Its background is the casino, blurred, under a dark tint (user 2026-11-18:
-- "al posto dello sfondo nero mettiamo lo sfondo del casino sfocato"): the camera is on the menu view meanwhile, and a
-- camera cut is hidden by a moment of full dark.
local TINT = 0.42 -- the dark tint's transparency over the blurred casino
local BLUR = 24
-- (A, 2026-12-14, record A-2026-12-14-no-min-cover; user: "no togli la copertina di 4 secondi prima di tutto") no minimum
-- loading time any more (was LOAD_TIME = 4, user 2026-11-18: "rendi i caricamenti piu lenti tipo 4 sec"): a trip's cover
-- lasts as long as its real loading. BAR_CREEP only paces the bar meanwhile and holds nothing; COVER_DARK is the cover's own
-- fade to dark, the one wait kept, so the camera never cuts in sight.
local BAR_CREEP = 2.8 -- seconds a trip's bar takes to creep to 75 %
local COVER_DARK = 0.35
local fadeGui = Instance.new("ScreenGui")
fadeGui.Name = "WH_LobbyFade"
fadeGui.IgnoreGuiInset = true
fadeGui.ResetOnSpawn = false
fadeGui.DisplayOrder = 950
-- (A, 2026-12-20, record A-2026-12-20-loading-music) with the new loading look (LoadingScreen.V2) the cover's own background
-- must draw over the tint (the `fade` frame below): Sibling, as the opening screen's ScreenGui (WHLoading). Global before.
if LoadingScreen.V2 then
	fadeGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
end
local fade = Instance.new("Frame")
fade.Size = UDim2.fromScale(1, 1)
fade.BackgroundColor3 = Color3.fromRGB(4, 6, 18)
fade.BackgroundTransparency = 1
fade.BorderSizePixel = 0
fade.Parent = fadeGui
local cover = LoadingScreen.build(fade)
-- (A, 2026-12-11, record A-2026-12-11-double-loading-trailer) whether the cover's title and bar are up: a cover that is
-- already up (taken over from the opening screen, see takeOver) keeps its bar and tip when a trip asks for the cover again
local coverShown = false
local function coverFade(transparency: number, seconds: number)
	coverShown = transparency < 1
	cover.Fade(transparency, seconds)
end
-- (A, 2026-12-11) true until the opening screen (ReplicatedFirst/WHLoading) has gone (see takeOver and dropLoading). A trip
-- that starts meanwhile (a crew's match server can send "Arrived" before it ends) brings no cover of its own under it, and
-- its arrival waits for it: one loading screen at a time, and nothing of the heist plays under the opening screen
local openingUp = true
local heistShown = false -- (A, 2026-12-11) enterHeist has lifted its cover: a late opening screen then only goes (takeOver)
local takeOverRef: ((cut: (() -> ())?, keepDark: boolean?) -> ())? = nil -- takeOver, defined further down
fadeGui.Parent = playerGui
local loadBlur = Lighting:FindFirstChild("WH_LoadingBlur") :: BlurEffect?
if not (loadBlur and loadBlur:IsA("BlurEffect")) then
	local nb = Instance.new("BlurEffect")
	nb.Name = "WH_LoadingBlur"
	nb.Size = 0
	nb.Parent = Lighting
	loadBlur = nb
end
-- (perf audit 2026-11-21, user) at Size 0 the blur is switched off, not left on as a full-screen pass that blurs nothing
do
	local bl = loadBlur :: BlurEffect
	bl.Enabled = bl.Size > 0
	bl:GetPropertyChangedSignal("Size"):Connect(function()
		local on = bl.Size > 0
		if bl.Enabled ~= on then
			bl.Enabled = on
		end
	end)
end
local function blurTo(size: number, time: number)
	local bl = loadBlur :: BlurEffect
	if time <= 0 then
		bl.Size = size
	else
		TweenService:Create(bl, TweenInfo.new(time), { Size = size }):Play()
	end
end
local function tintTo(transparency: number, time: number)
	TweenService:Create(fade, TweenInfo.new(time), { BackgroundTransparency = transparency }):Play()
end
local progress = Instance.new("NumberValue")
progress.Changed:Connect(function(v)
	cover.SetProgress(v)
end)
local progressTween: Tween? = nil
local function progressTo(value: number, time: number)
	if progressTween then
		progressTween:Cancel()
	end
	value = math.max(value, progress.Value) -- (A, 2026-12-11) never back: a cover kept up carries on from its value
	local t = TweenService:Create(progress, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = value })
	progressTween = t
	t:Play()
end
-- the loading screen comes up: `transparency` is TINT over the casino view, or 0 (full dark) to hide the scene
local function coverOn(transparency: number, time: number)
	-- (A, 2026-12-11) a cover already up carries on with its bar and tip: one loading, not two
	if not coverShown then
		if progressTween then
			progressTween:Cancel()
		end
		progress.Value = 0
		cover.SetProgress(0)
		cover.SetTip(nil)
	end
	tintTo(transparency, time)
	if transparency > 0 then
		blurTo(BLUR, time)
	end
	-- the title comes in once the background is dark enough to read it
	task.delay(time * 0.6, function()
		if fade.BackgroundTransparency < 0.8 then
			coverFade(0, math.max(0.12, time * 0.5))
		end
	end)
end
-- the loading screen goes: the title first, then the tint and the blur
local function coverOff(time: number)
	coverFade(1, time * 0.6)
	tintTo(1, time)
	blurTo(0, time)
end

-- the menu camera (the character stands in the lobby meanwhile) ----------------------------------------------------
camera.CameraType = Enum.CameraType.Scriptable
camera.CFrame = MENU_CF
-- the camera stays the menu's until PLAY: a character that spawns or respawns makes the engine put it back on it
local menuShown = false
local cameraGuard: RBXScriptConnection? = RunService.RenderStepped:Connect(function()
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
		if menuShown then
			camera.CFrame = MENU_CF
		end
	end
end)

-- START: camera to the character, restore everything ------------------------------------------------------------------
local hud: LobbyHud.Handle? = nil
local playing = false
local function play()
	if playing then
		return
	end
	playing = true
	if cameraGuard then
		cameraGuard:Disconnect()
		cameraGuard = nil
	end
	local fadeMusic = TweenService:Create(music, TweenInfo.new(1.6), { Volume = 0 })
	fadeMusic.Completed:Once(function()
		music:Destroy()
	end)
	fadeMusic:Play()
	local character = player.Character or player.CharacterAdded:Wait()
	local head = character:WaitForChild("Head", 10) :: BasePart?
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if head and root then
		local eye = head.Position + Vector3.new(0, 0.4, 0)
		local target = CFrame.lookAt(eye, eye + root.CFrame.LookVector)
		local t = TweenService:Create(camera, TweenInfo.new(1.3, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut), { CFrame = target })
		t:Play()
		t.Completed:Wait()
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	camera.CameraType = Enum.CameraType.Custom

	player:SetAttribute("InMenu", false)
	guiAddedConn:Disconnect()
	billboardConn:Disconnect()
	for g in hiddenGuis do
		if g.Parent then
			g.Enabled = true
		end
	end
	for b in hiddenBillboards do
		if b.Parent then
			b.Enabled = true
		end
	end
	for t, was in coreWas do
		pcall(function()
			StarterGui:SetCoreGuiEnabled(t, was)
		end)
	end
	ContextActionService:UnbindAction("WH_MenuSink")
	fadeGui:Destroy()
	blurTo(0, 0)
end

-- menu -> lobby -> casino ---------------------------------------------------------------------------------------------
local lobbyRemote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("Lobby") :: RemoteEvent
local state = "Loading" -- Loading -> Menu -> Lobby -> Leaving -> Arriving -> Game
local panels: MenuPanels.Handle
-- (Agent A, 2026-11-26, record A-2026-11-26-looted-yields-light; user: "la luce deve essere sempre caricata appena entro, nonostante
-- quante animazioni o cutscene skippate", then "fai in modo che non si puo skippare niente finche la luce e caricata")
-- The map lamps' light shows only some 4 s after they stream in (measured; longer at a low frame rate). ReplicatedFirst/
-- WH_LightReady sets the attribute WH_LightReady once they have been in long enough: until then the vault intro cannot be
-- skipped, and the lobby dip and the heist cover stay up (at most 20 s).
local function lightsReady(): boolean
	return game:GetService("ReplicatedFirst"):GetAttribute("WH_LightReady") == true
end
local function waitLightsReady(maxSeconds: number)
	local t0 = os.clock()
	while not lightsReady() and os.clock() - t0 < maxSeconds do
		RunService.RenderStepped:Wait()
	end
end
-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) the same wait with the loading cover up: its bar keeps
-- creeping and its tip changes every 5 s. Before, the cover was only faded in, so the bar and the tip stood still at
-- their last value for as long as the light took (up to 30 s on a slow phone), which reads as a frozen game.
-- (A, 2026-12-10, record A-2026-12-10-lights-loading-priority) it waits for the light at `at` (LightGate: the engine lights
-- only around the camera's Focus, which jumps 330 studs between the casino and the lobby; on a slow device the light came
-- back 30 s later), not only for the lamps' arrival
-- (A, 2026-12-14, record A-2026-12-14-light-where-you-land) LightGate no longer waits (its WARMUP_FRAMES is 0): measured, the
-- light comes with the engine's warm-up after the join wherever the Focus is, so every cover lifts once its loading is done.
local function waitLightsShown(at: Vector3, maxSeconds: number, upTo: number?)
	progressTo(if upTo then upTo - 0.02 else 0.97, 20)
	local nextTip = os.clock() + 5
	LightGate.Wait(at, maxSeconds, function()
		if os.clock() >= nextTip then
			nextTip += 5
			cover.SetTip(nil)
		end
	end)
	progressTo(upTo or 1, 0.15) -- (A, 2026-12-11) upTo: enterHeist fills the bar only once the scene can start
end
local direct = false -- a test hook is sending the player straight in: no menu panels

-- PLAY: from the menu to the lobby. No loading screen here (user 2026-11-19: "puoi rimuovere il caricamento da quando
-- clicchi play alla lobby?"): a short dip to dark hides the camera cut, nothing else.
local function goLobby()
	if state ~= "Menu" and state ~= "Loading" then
		return
	end
	state = "Lobby"
	tintTo(0, 0.2)
	task.wait(0.22)
	blurTo(0, 0) -- (A, 2026-12-11) a cover taken over from the opening screen has its blur on: off under the dark
	panels.Hide()
	task.delay(0.5, function()
		panels.Destroy()
	end)
	if cameraGuard then
		cameraGuard:Disconnect()
		cameraGuard = nil
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	-- start the lobby view behind the character, facing where it faces (the HEIST gate), slightly down so the
	-- marquee fits. The custom camera keeps the current camera's direction, which was the menu shot's, so the
	-- lobby opened looking sideways at the SHOP (Agent A, 2026-11-21, record A-2026-11-21-lobby-quality-pass)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local fwd = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		if fwd.Magnitude > 0.1 then
			fwd = fwd.Unit
			local focus = root.Position + Vector3.new(0, 1.5, 0)
			camera.CFrame = CFrame.lookAt(focus - fwd * 12.4 + Vector3.new(0, 1.5, 0), focus)
		end
	end
	camera.CameraType = Enum.CameraType.Custom
	stopAmbience = LobbyAmbience.start()
	sink(false)
	-- the touch controls come back for the walk
	touchAllowed = true
	for g in hiddenGuis do
		if g.Name == "TouchGui" and g.Parent then
			g.Enabled = true
			hiddenGuis[g] = nil
		end
	end
	-- (2026-11-26) under the dark dip, the lamps' light first (see lightsReady), with the loading title if it takes a moment.
	-- (A, 2026-12-10) the light at the character (LightGate), wherever the camera came from: the opening screen, the intro, a
	-- trip given up, the return from a heist. (A, 2026-12-14) no wait now: Ready at once (see LightGate)
	local lightAt = if root and root:IsA("BasePart") then root.Position else MENU_CF.Position
	if not LightGate.Ready(lightAt) then
		if coverShown then
			-- (A, 2026-12-11) a cover taken over from the opening screen is already up: it carries on (one loading, not two)
			waitLightsShown(lightAt, 45) -- (A, 2026-11-30) the bar and the tip move meanwhile
		elseif not LightGate.Wait(lightAt, 1.5) then
			-- (A, 2026-12-11, record A-2026-12-11-double-loading-trailer) first a moment in the dark alone: a short wait (after
			-- the vault intro, measured in Studio: 0.8 s) shows no loading title, so it reads as the cut it is; a longer one
			-- shows the title and the bar
			if progressTween then
				progressTween:Cancel()
			end
			progress.Value = 0
			cover.SetProgress(0)
			cover.SetTip(nil)
			coverFade(0, 0.2)
			waitLightsShown(lightAt, 43.5)
		end
	end
	coverFade(1, 0.2)
	task.wait(0.12) -- a few frames for the camera to settle behind the character
	if state == "Lobby" then
		hud = LobbyHud.start()
		tintTo(1, 0.35)
	end
	-- the lobby camera follows the character: if anything leaves it Scriptable the view would freeze. (Seen once in a
	-- Studio test; the cause was the MCP's execute_luau putting the camera type back, not the game. The guard stays as a
	-- safety net.) Studio's own Freecam is left alone.
	cameraGuard = RunService.RenderStepped:Connect(function()
		if state == "Lobby" and camera.CameraType ~= Enum.CameraType.Custom then
			local freecam = playerGui:FindFirstChild("Freecam")
			if not (freecam and freecam:IsA("ScreenGui") and freecam.Enabled) then
				local c = player.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				if h then
					camera.CameraSubject = h
				end
				camera.CameraType = Enum.CameraType.Custom
			end
		end
	end)
end

-- from the lobby's camera to the casino's menu view, with the game's own light and camera mode (once)
local onCasinoView = false
local function toCasinoView()
	if onCasinoView then
		return
	end
	onCasinoView = true
	if cameraGuard then
		cameraGuard:Disconnect()
		cameraGuard = nil
	end
	if cursorConn then
		cursorConn:Disconnect()
		cursorConn = nil
	end
	if stopAmbience then
		stopAmbience()
		stopAmbience = nil
	end
	lobbyCamera(false)
	camera.CameraType = Enum.CameraType.Scriptable
	local view = casinoView() -- (B, 2026-11-30, two places)
	camera.CFrame = view
	-- the view stays the casino's until the start, also if something puts the camera back on the character
	cameraGuard = RunService.RenderStepped:Connect(function()
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = view
		end
	end)
end

-- a pad's countdown ended: the loading screen comes up, the server moves the character
local leftAt = 0
local trips = 0 -- (B, 2026-11-30, two places) a trip given up (DepartCancel) must not end a later one with its late timer
local function leaveLobby(late: number?)
	if state ~= "Lobby" and state ~= "Menu" and state ~= "Loading" then
		return
	end
	local fromMenu = state ~= "Lobby"
	state = "Leaving"
	if hud then
		hud.Close()
		hud = nil
	end
	if fromMenu then
		direct = true
		panels.Hide()
	end
	sink(true)
	leftAt = os.clock()
	touchAllowed = false
	for _, g in playerGui:GetChildren() do
		hide(g)
	end
	-- (A, 2026-12-14, record A-2026-12-14-light-where-you-land) "already on the casino view" holds under the opening screen
	-- of a crew's match server; on a lobby server that screen looks at the lobby since 2026-12-14, so a trip sent from there
	-- (the Studio shortcuts DevSkipMenu / MenuPlay) cuts to the casino under the dark, as from the lobby (it flew from the
	-- lobby to the casino as the cover lifted)
	if fromMenu and not openingUp and (camera.CFrame.Position - casinoView().Position).Magnitude > 1 then
		fromMenu = false
	end
	if fromMenu then
		-- already on the casino view
		onCasinoView = true
		if not openingUp then -- (A, 2026-12-11) else the opening screen is the cover until this one takes it over
			coverOn(TINT, 0.3)
		end
	else
		-- full dark hides the cut from the lobby to the casino view, then the blurred casino shows behind the tint
		coverOn(0, 0.25)
		task.delay(0.3, function()
			if state == "Leaving" or state == "Arriving" then
				toCasinoView()
				blurTo(BLUR, 0)
				tintTo(TINT, 0.4)
			end
		end)
	end
	-- (A, 2026-12-11) after coverOn: a new cover's bar starts from 0, a cover kept up carries on from where it is
	progressTo(0.75, BAR_CREEP)
	-- if the server's answer is lost, go on anyway rather than stay behind the loading screen
	trips += 1
	local trip = trips
	task.delay(late or 7, function()
		if state == "Leaving" and trip == trips then
			script:SetAttribute("ArrivedLate", true)
		end
	end)
end

-- the character is at the casino spawn: the blurred hall sharpens, then the camera goes down to the character
local function enterHeist()
	if state ~= "Leaving" then
		return
	end
	state = "Arriving"
	-- (A, 2026-12-15, record A-2026-12-14-match-scene-light; user: "quasi istantanea la transizione dalla fine del timer del pad
	-- in lobby fino alla vista della cutscene iniziale") the casino around the character streams in from now on, beside the
	-- waits below (the opening screen, the story scene's preparation); it is waited for once the scene is prepared. Before,
	-- it came after them (and the opening screen streamed the same area first). The server put the character at the casino
	-- spawn before "Arrived".
	local streamDone = true
	do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if workspace.StreamingEnabled and root and root:IsA("BasePart") then
			streamDone = false
			local at = root.Position
			task.spawn(function()
				pcall(function()
					player:RequestStreamAroundAsync(at, 3)
				end)
				streamDone = true
			end)
		end
	end
	-- (A, 2026-12-11) a trip that began under the opening screen goes on once this cover has taken it over (see openingUp)
	local waitFrom = os.clock()
	while openingUp and os.clock() - waitFrom < 60 do
		task.wait(0.05)
	end
	if openingUp and takeOverRef then
		-- still up after 60 s (a very slow device): this cover takes it over now (bar, tip, tint and blur), so nothing of the
		-- heist plays under it
		takeOverRef()
	end
	if openingUp then
		-- (no takeover possible) it goes, and this cover comes up
		local g = playerGui:FindFirstChild("WHLoading")
		if g then
			g:SetAttribute("Handoff", true)
			g:Destroy()
		end
		openingUp = false
		if not coverShown then
			coverOn(TINT, 0.3)
		end
	end
	-- (A, 2026-11-26) the place's own light on arrival, whatever was skipped on the way
	LightingBase.Apply()
	-- (A, 2026-12-14, record A-2026-12-14-no-min-cover) no minimum time (was LOAD_TIME, 4 s in all and at least 0.5 s here):
	-- only the cover's own fade to dark, then the real loading below (the scene's first frame, the streaming, the crew)
	local dark = COVER_DARK - (os.clock() - leftAt)
	if dark > 0 then
		task.wait(dark)
	end
	progressTo(0.9, 0.15) -- (A, 2026-11-30) 100% only once the lamps' light is in (below)
	if not onCasinoView then
		toCasinoView()
	elseif not cameraGuard then
		-- sent straight from the menu: the menu's camera guard is still the right one
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = casinoView() -- (B, 2026-11-30, two places: was MENU_CF, the casino's view then)
	end
	if cursorConn then
		cursorConn:Disconnect()
		cursorConn = nil
	end
	lobbyCamera(false)
	-- (A, 2026-11-18) the crew's story cutscene (StarterPlayerScripts/IntroCutscene; record A-2026-11-18-intro-story-cutscene):
	-- "Prepare" sets its first frame under the cover and is true when a scene is ready; "Play" returns when it is over
	-- (end, skip, error or timeout) with the camera left Scriptable for play(). Without a scene nothing changes.
	local introApi = ReplicatedStorage:FindFirstChild("IntroCutsceneApi")
	local hasIntro = false
	if introApi and introApi:IsA("BindableFunction") then
		local ok, res = pcall(function()
			return introApi:Invoke("Prepare")
		end)
		hasIntro = ok and res == true
	end
	if hasIntro then
		-- (A, 2026-12-11) the scene draws its first frame from the next frame on: the light wait below is where its camera looks
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
	end
	-- (A, 2026-11-26) the casino around the character is streamed in before the cover lifts, so its lights are there even
	-- when every cutscene is skipped (a fresh match server streams the map as the player arrives); at most 3 s, under the cover
	-- (A, 2026-12-15) asked at the start of this arrival (streamDone, above); its own limit is 3 s
	while not streamDone do
		task.wait(0.03)
	end
	-- (2026-11-26) the lamps' light first (see lightsReady); (A, 2026-11-30) with the bar and the tip moving meanwhile;
	-- (A, 2026-12-10) the light where the camera looks when the cover lifts (LightGate)
	local lightAt = if camera.CameraType == Enum.CameraType.Scriptable then camera.CFrame.Position + camera.CFrame.LookVector * 20
		else camera.Focus.Position
	local barEnd = if hasIntro then 0.9 else 1 -- (A, 2026-12-11) full only once the scene can start (below)
	if LightGate.Ready(lightAt) then
		progressTo(barEnd, 0.15)
	else
		waitLightsShown(lightAt, 45, barEnd)
	end
	-- (A, 2026-12-11, record A-2026-12-11-double-loading-trailer; user: "quando si entra in partita ce ancora il caricamento
	-- quando inizia il trailer") only now, with the map and its light in, the scene's clock starts: "Go" is this client's
	-- "Ready", and the first frame comes StartLead s after the crew's last one, while the cover lifts. Before, "Prepare" sent
	-- it, so the scene and its music ran behind the cover during the waits above (measured in Studio: 2.9 s).
	-- In a crew it waits for the slower players (at most IntroConfig.Cast.ReadyWait s): meanwhile the bar creeps and the
	-- tips change, so it never looks stuck.
	if hasIntro and introApi and introApi:IsA("BindableFunction") then
		local api = introApi :: BindableFunction
		local result: boolean? = nil
		task.spawn(function()
			local ok, res = pcall(function()
				return api:Invoke("Go")
			end)
			result = ok and res == true
		end)
		local readyWait = 15
		pcall(function()
			readyWait = require(ReplicatedStorage.Shared.Intro.IntroConfig).Cast.ReadyWait
		end)
		progressTo(0.99, readyWait + 3) -- go()'s own limit
		local nextTip = os.clock() + 5
		while result == nil do
			if os.clock() >= nextTip then
				nextTip += 5
				cover.SetTip(nil)
			end
			task.wait(0.05)
		end
		hasIntro = result == true
		progressTo(1, 0.15)
	end
	heistShown = true
	coverOff(0.6)
	if hasIntro and introApi and introApi:IsA("BindableFunction") then
		pcall(function()
			introApi:Invoke("Play")
		end)
	else
		task.wait(0.35)
	end
	play()
	state = "Game"
end

-- (B, 2026-11-30, record B-2026-11-30-two-places) the lobby place has no heist of its own: when a crew's teleport fails
-- for good, LobbyService says why and sends "DepartCancel". The loading cover goes and the lobby comes back as after the
-- intro (goLobby).
local function backToLobby()
	if state ~= "Leaving" then
		return
	end
	onCasinoView = false
	if cameraGuard then
		cameraGuard:Disconnect()
		cameraGuard = nil
	end
	if stopAmbience then
		stopAmbience()
		stopAmbience = nil
	end
	lobbyCamera(true)
	if not cursorConn then
		cursorConn = RunService.RenderStepped:Connect(function()
			UserInputService.MouseIconEnabled = true
		end)
	end
	coverFade(1, 0.2)
	blurTo(0, 0.3)
	state = "Menu" -- goLobby's way in
	goLobby()
end

lobbyRemote.OnClientEvent:Connect(function(kind: unknown)
	if kind == "DepartCancel" then
		backToLobby()
	elseif kind == "Depart" then
		leaveLobby()
	elseif kind == "DepartTeleport" then
		-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes) the crew goes to its match server: the cover comes up at once and
		-- stays through the saves and the teleport (a failed teleport plays here: LobbyService then sends "Arrived")
		leaveLobby(60)
	elseif kind == "RejoinTeleport" then
		-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; the user's OK to edit without A) the REJOIN card's trip back
		-- into the crew's running match (ServerScriptService/RejoinOfferService, only with ReleaseFlags.RejoinPopup): the same
		-- cover, and (review) never a late entry into a heist on this lobby: the trip leaves the server, or its failure sends
		-- DepartCancel; with no word at all after 240 s, the lobby comes back
		leaveLobby(1e6)
		local trip = trips
		task.delay(240, function()
			if state == "Leaving" and trip == trips then
				backToLobby()
			end
		end)
	elseif kind == "Arrived" then
		leaveLobby()
		enterHeist()
	end
end)
script:GetAttributeChangedSignal("ArrivedLate"):Connect(enterHeist)

panels = MenuPanels.build(MENU_CF, { OnPlay = function()
	task.spawn(goLobby)
end })

-- Small screens (Agent A, 2026-11-19, record A-2026-11-19-one-tool-slot-all-devices; user: "the ui should look good on all
-- devices"): the menu's boards are a fixed slice of the view, so on a phone their buttons are about 20 px tall. There the
-- camera turns to the board in use (the menu, or the settings / update log / credits board once it has slid in) and
-- narrows its field of view until that board fills most of the screen. Only while the boards are up (state "Menu"); the
-- field of view goes back to the game's own when the menu is left or the screen is big.
do
	local DeviceRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Device"))
	local guiFolder = player:WaitForChild("PlayerGui")
	local baseFov = camera.FieldOfView
	local zoomed = false
	local look = MENU_CF.Position + MENU_CF.LookVector * 8
	local function board(name: string): BasePart?
		local sg = guiFolder:FindFirstChild(name)
		local a = if sg and sg:IsA("SurfaceGui") and sg.Enabled then sg.Adornee else nil
		return if a and a:IsA("BasePart") then a else nil
	end
	RunService:BindToRenderStep("WH_MenuCompactView", Enum.RenderPriority.Camera.Value + 2, function(dt: number)
		local active = state == "Menu" and menuShown and not direct and DeviceRules.compact()
			and camera.CameraType == Enum.CameraType.Scriptable
		if not active then
			if zoomed then
				zoomed = false
				camera.FieldOfView = baseFov
				look = MENU_CF.Position + MENU_CF.LookVector * 8
				if state == "Menu" or state == "Loading" then
					camera.CFrame = MENU_CF
				end
			end
			return
		end
		local eye = MENU_CF.Position
		local target = board("WH_MenuLeft")
		local right = board("WH_MenuRight")
		if right then
			-- the side board counts once it has slid into the view
			local dir = (right.Position - eye).Unit
			if math.deg(math.acos(math.clamp(dir:Dot(MENU_CF.LookVector), -1, 1))) < 32 then
				target = right
			end
		end
		if not target then
			return
		end
		local dist = (target.Position - eye).Magnitude
		local v = camera.ViewportSize
		local aspect = v.X / math.max(1, v.Y)
		local byHeight = 2 * math.deg(math.atan(target.Size.Y / 2 / dist)) / 0.86
		local across = 2 * math.atan(target.Size.X / 2 / dist) / 0.92
		local byWidth = 2 * math.deg(math.atan(math.tan(across / 2) / aspect))
		local fov = math.clamp(math.max(byHeight, byWidth), 20, baseFov)
		local k = 1 - math.exp(-dt * 6)
		look = look:Lerp(target.Position, k)
		camera.FieldOfView += (fov - camera.FieldOfView) * k
		camera.CFrame = CFrame.lookAt(eye, look)
		zoomed = true
	end)
end

-- test hooks
local function devDepart()
	if state == "Loading" or state == "Menu" or state == "Lobby" then
		direct = true
		lobbyRemote:FireServer("DevDepart")
	end
end
player:GetAttributeChangedSignal("MenuPlay"):Connect(function()
	if player:GetAttribute("MenuPlay") == true then
		devDepart()
	end
end)
player:GetAttributeChangedSignal("MenuLobby"):Connect(function()
	if player:GetAttribute("MenuLobby") == true and state == "Menu" then
		task.spawn(goLobby)
	end
end)

-- loading screen handoff -------------------------------------------------------------------------------------
local loading = playerGui:WaitForChild("WHLoading", 15) :: ScreenGui?
-- (A, 2026-12-11, record A-2026-12-11-double-loading-trailer; user: "ce un doppio caricamento all inizio") what comes after
-- the opening screen is decided before it ends and told to it as its attribute Continue: true when a cover comes next
-- (straight to the lobby: every join since 2026-12-14, or back from a heist; a crew's match server), which then takes the
-- opening screen over as it stands (takeOver); false for the test shortcuts (and, until 2026-12-14, the vault intro).
if not game:IsLoaded() then
	game.Loaded:Wait()
end
local arrival: any = nil
pcall(function()
	arrival = game:GetService("TeleportService"):GetLocalPlayerTeleportData()
end)
local isMatch = ReplicatedStorage:GetAttribute("ServerKind") == "Match"
local toLobby = (typeof(arrival) == "table" and arrival.WH_ToLobby == true) or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevToLobby") == true)
local continues = false
if loading then
	if isMatch or toLobby then
		continues = true
	elseif not ((RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevSkipMenu") == true) or player:GetAttribute("MenuPlay") == true) then
		-- (A, 2026-12-14, record A-2026-12-14-remove-intro-scene) no vault intro: straight to the lobby, at once. Before, it
		-- waited here for the saved SKIP INTRO (until 3.5 s after the opening screen's loading; the screen waited 4 s for it).
		continues = true
	end
	loading:SetAttribute("Continue", continues)
	while not loading:GetAttribute("Ready") and loading.Parent do
		task.wait(0.05)
	end
	if continues and loading.Parent and loading:GetAttribute("Progress") == nil then
		continues = false -- it did not wait for the choice (too late): it went dark as before, so the old handover follows
	end
else
	openingUp = false
end
-- (A, 2026-12-11) this cover takes the opening screen over as it stands (the same tint, blur, title, tip and bar), so the
-- player sees one loading screen; then the opening screen goes. Before, it filled its bar, went dark and left, and this
-- cover came up with its bar back at 0 (measured in Studio: 5.2 s, then 7.8 s more for the lobby's light). `cut` runs
-- under a moment of full dark (a camera cut), and keepDark leaves the screen dark after it.
local function takeOver(cut: (() -> ())?, keepDark: boolean?)
	local l = loading
	if not (l and l.Parent) then
		openingUp = false
		return
	end
	if heistShown or state == "Game" then
		-- the heist is already on screen (the opening screen outlasted enterHeist's wait): the opening screen only goes
		l:SetAttribute("Handoff", true)
		l:Destroy()
		openingUp = false
		return
	end
	local p = l:GetAttribute("Progress")
	local tipLabel = l:FindFirstChild("Tip", true)
	local from = if typeof(p) == "number" then math.clamp(p, 0, 1) else 0.6
	-- never back (a trip's cover may already be up under the opening screen, see dropLoading)
	if not coverShown or progress.Value < from then
		if progressTween then
			progressTween:Cancel()
		end
		progress.Value = from
	end
	cover.SetProgress(progress.Value)
	cover.SetTip(if tipLabel and tipLabel:IsA("TextLabel") and tipLabel.Text ~= "" then tipLabel.Text else nil)
	fade.BackgroundTransparency = TINT
	blurTo(BLUR, 0)
	coverFade(0, 0)
	RunService.RenderStepped:Wait() -- this cover is drawn before the opening screen goes
	l:SetAttribute("Handoff", true)
	l:Destroy()
	if state == "Leaving" or state == "Arriving" then
		progressTo(0.9, 4) -- a trip under way owns this cover: its bar keeps moving
	end
	if cut then
		tintTo(0, 0.15)
		task.wait(0.17)
		cut()
		if not keepDark then -- keepDark: the way to the lobby stays dark (goLobby's dip comes next)
			tintTo(TINT, 0.3)
		end
	end
	openingUp = false
end
takeOverRef = takeOver
local function dropLoading(time: number)
	if not (loading and loading.Parent) then
		openingUp = false
		return
	end
	local l = loading :: ScreenGui
	if l:GetAttribute("Progress") ~= nil then -- (A, 2026-12-11) set only when it stayed up for this cover
		-- (A, 2026-12-11) kept up for this cover: it takes the opening screen over. A trip already under way owns the cover
		-- and lifts it (a crew's match server sends "Arrived" as soon as the crew is in, often before the opening screen
		-- has ended: measured in Studio, a solo crew); otherwise (a test hook) the cover goes too.
		takeOver()
		if state ~= "Leaving" and state ~= "Arriving" then
			coverOff(time)
		end
		return
	end
	l:SetAttribute("Handoff", true)
	openingUp = false
	if (state == "Leaving" or state == "Arriving") and not coverShown then
		coverOn(TINT, time) -- (A, 2026-12-11) a trip began under the opening screen (a test hook): its cover comes up now
		if state == "Leaving" then
			progressTo(0.75, BAR_CREEP)
		end
	end
	local bg = l:FindFirstChild("Background")
	if bg and bg:IsA("Frame") then
		local t = TweenService:Create(bg, TweenInfo.new(time), { BackgroundTransparency = 1 })
		t.Completed:Once(function()
			l:Destroy()
		end)
		t:Play()
	else
		l:Destroy()
	end
end

-- intro, then the menu ------------------------------------------------------------------------------------------------
if state ~= "Loading" then
	dropLoading(0.2) -- a test hook already sent the player on
	return
end
-- (A-match, 2026-11-25, record A-2026-11-25-match-flow) a crew's match server (ReplicatedStorage ServerKind "Match"): no
-- vault intro and no lobby. The cover comes up as at a pad's departure and stays until the server sends the crew in
-- ("Arrived"; it waits at most about 30 s for the whole crew), then the story intro and the game as before.
if isMatch then
	direct = true
	if continues then
		-- (A, 2026-12-11) the opening screen stays as this cover: one loading from the join to the story intro
		local view = casinoView()
		local here = camera.CFrame
		local same = (here.Position - view.Position).Magnitude < 0.5 and here.LookVector:Dot(view.LookVector) > 0.999
		takeOver(if same then nil else function() -- a dip to dark only for a real camera cut
			camera.CFrame = view
		end)
		leaveLobby(75)
	else
		camera.CFrame = casinoView() -- (B, 2026-11-30, two places: was MENU_CF, the casino's view then)
		leaveLobby(75)
		dropLoading(0.4)
	end
	return
end
state = "Menu"
-- RETURN TO LOBBY (2026-11-18, the VICTORY results screen; record B-2026-11-18-victory-cutscene): EndingService teleports
-- the player to another server with the teleport data WH_ToLobby. No vault intro and no menu then: straight to the lobby.
if toLobby then
	direct = true -- no menu panels
	if not music.Playing then -- (A, 2026-12-20) WHLoading's goes on: no restart
		music:Play()
	end
	if continues then
		-- (A, 2026-12-11) goLobby waits for the lobby's light under it; the cut to the lobby view under the dark
		takeOver(function()
			camera.CFrame = MENU_CF
		end, true)
	else
		camera.CFrame = MENU_CF
		dropLoading(0.4)
	end
	task.spawn(goLobby)
	return
end
if (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevSkipMenu") == true) or player:GetAttribute("MenuPlay") == true then
	dropLoading(0.2)
	devDepart()
	return
end
if not music.Playing then -- (A, 2026-12-20) WHLoading's goes on: no restart
	music:Play()
end
-- (A, 2026-12-14, record A-2026-12-14-remove-intro-scene) no vault intro: straight to the lobby, as SKIP INTRO did. Before,
-- the saved SKIP INTRO setting chose between this and the vault intro (IntroVault, ~7.5 s, then goLobby).
if continues then
	-- (A, 2026-12-11) goLobby waits for the lobby's light under it; the cut to the lobby view under the dark
	takeOver(function()
		camera.CFrame = MENU_CF
	end, true)
else
	camera.CFrame = MENU_CF
	dropLoading(0.6)
end
menuShown = true
task.spawn(goLobby) -- (2026-11-22, user) no menu: straight to the lobby (was panels.Show())
