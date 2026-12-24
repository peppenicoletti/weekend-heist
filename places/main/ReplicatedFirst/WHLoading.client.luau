--!strict
-- WHLoading (Agent B): the first screen of Weekend Heist, a clean loading screen.
-- 2026-11-18, user: "al posto dello sfondo nero mettiamo lo sfondo del casino sfocato" -> the casino from the menu view,
--   blurred (Lighting/WH_LoadingBlur) under a dark tint, is the background; it goes back to full dark for the handover.
-- 2026-11-18, user: "aggiungi una schermata di caricamento semplice e pulita" -> dark background, the gold WEEKEND HEIST
--   title, a thin bar that follows the real loading and a game tip (look: ReplicatedFirst/LoadingScreen, shared with
--   MainMenu's trips). It stays at least MIN_SHOW seconds so it never flashes, then fades and hands over.
-- 2026-11-17: the FENIDRE STUDIOS logo animation was removed (ServerStorage/B_Backups/WHLoading_before_no_logo_2026-11-17).
-- "Loaded" means: content preloaded, game.Loaded, the character's HumanoidRootPart, the server's Remotes and LoopState
--   (at most 20 s for these) and the menu area streamed in (5 s): when the character spawns the engine puts the camera
--   back on it, which broke the vault intro when it started before that.
-- Handoff contract with MainMenu (unchanged): ScreenGui "WHLoading", Frame "Background", attribute Ready -> Handoff.
-- (A, 2026-12-11) plus Continue (MainMenu -> here, before the end) and Progress (here -> MainMenu): see the end.
-- 2026-12-14 (Agent A, record A-2026-12-14-remove-intro-scene; user OK on a before/after mockup): the vault intro is gone, so
--   on a lobby server this screen shows the lobby, blurred (LOBBY_CF), and the lobby's light is ready sooner (see viewCF).
-- 2026-12-15 (Agent A, record A-2026-12-14-match-scene-light; user: "riduci il piu possibile il caricamento alla partita"): the
--   content preload runs beside the other steps (waited for at most PRELOAD_GRACE s after them), and on a crew's match
--   server there is no MIN_SHOW (MainMenu's cover takes this screen over, so it cannot flash) and no streaming wait (MainMenu's
--   arrival streams the casino in, beside the story scene's preparation).

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local LoadingScreen = require(script.Parent:WaitForChild("LoadingScreen"))

-- (A, 2026-12-20, record A-2026-12-20-loading-music; user: "fai iniziare già subito la musica nel caricamento di entrata del
-- gioco") the menu music starts with this screen: SoundService.WH_MenuMusic, the lobby's track. MainMenu takes this Sound
-- over (it goes on into the lobby, no restart), the story intro fades it in 0.35 s as its own track begins, and the heist's
-- start fades it (MainMenu play()). Gated with the new look (LoadingScreen.V2). The Music group may not be here yet: until
-- it comes, its volume is applied by hand.
if LoadingScreen.V2 then
	local SoundService = game:GetService("SoundService")
	local MENU_MUSIC = "rbxassetid://9045730577" -- APM "Getaway": keep in sync with MainMenu's MENU_MUSIC
	local MUSIC_VOLUME = 0.41 -- MainMenu's MUSIC_VOLUME
	local GROUP_VOLUME = 0.375 -- SoundService.Music's volume, used only until the group is here
	if not SoundService:FindFirstChild("WH_MenuMusic") then
		local music = Instance.new("Sound")
		music.Name = "WH_MenuMusic"
		music.SoundId = MENU_MUSIC
		music.Looped = true
		local group = SoundService:FindFirstChild("Music")
		if group and group:IsA("SoundGroup") then
			music.SoundGroup = group
			music.Volume = MUSIC_VOLUME
		else
			music.Volume = MUSIC_VOLUME * GROUP_VOLUME
			task.spawn(function()
				local g = SoundService:WaitForChild("Music", 60)
				if g and g:IsA("SoundGroup") and music.Parent and music.SoundGroup == nil then
					-- the same loudness under the group (a fade in progress keeps its place)
					music.Volume = math.min(10, music.Volume / math.max(0.01, g.Volume))
					music.SoundGroup = g
				end
			end)
		end
		music.Parent = SoundService
		music:Play()
	end
end

-- (A, 2026-12-14, record A-2026-12-14-remove-intro-scene) what this screen looks at. A lobby server: the lobby from its back
-- wall (MainMenu's MENU_CF; keep both in sync), where the player is going: the engine computes the light only around the
-- camera's Focus (ReplicatedFirst/LightGate), so the lobby's light is computed during this screen, not under a cover after
-- it (the vault intro used to hide that wait). A crew's match server (ServerKind "Match"): the casino (MainMenu's CASINO_CF),
-- where its heist starts. Before, every server looked at the casino view (34, 13, 34).
-- (A, 2026-12-14, record A-2026-12-14-light-where-you-land; Agent B's file, user-requested) measured since: the light comes
-- with the engine's warm-up after the join (265-320 frames), wherever the Focus is, so LightGate no longer waits on it.
local LOBBY_CF = CFrame.lookAt(Vector3.new(0, 15, 348), Vector3.new(0, 7, 305))
local CASINO_CF = CFrame.lookAt(Vector3.new(34, 13, 34), Vector3.new(-30, 7, -8))
local function viewCF(): CFrame
	return if ReplicatedStorage:GetAttribute("ServerKind") == "Match" then CASINO_CF else LOBBY_CF
end
-- seconds the screen stays at least, from the first rendered frame (user 2026-11-18: "tipo 4 sec"; 1.5 since 2026-11-22, Agent A,
-- user: the shortest wait at the start, "Minimo 1,5 s": it still never flashes, and it goes as soon as everything is loaded)
local MIN_SHOW = 1.5
local TINT = 0.42 -- the dark tint's transparency over the blurred casino (user 2026-11-18: the blurred casino, not black)
local BLUR = 24

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

-- screen ------------------------------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "WHLoading"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local bg = Instance.new("Frame") -- dark; MainMenu fades it out
bg.Name = "Background"
bg.Size = UDim2.fromScale(1, 1)
bg.BackgroundColor3 = Color3.fromRGB(4, 6, 18)
bg.BackgroundTransparency = 0
bg.BorderSizePixel = 0
bg.Parent = gui

local screen = LoadingScreen.build(bg)
gui.Parent = playerGui
screen.Fade(0, 0) -- at once: tweens do not run before the first rendered frame
-- the casino shows blurred behind a dark tint from the first rendered frame (it fills in as it loads)
local blur = Lighting:FindFirstChild("WH_LoadingBlur") :: BlurEffect?
if not (blur and blur:IsA("BlurEffect")) then
	local nb = Instance.new("BlurEffect")
	nb.Name = "WH_LoadingBlur"
	nb.Parent = Lighting
	blur = nb
end
(blur :: BlurEffect).Size = BLUR

local camConn: RBXScriptConnection
camConn = RunService.RenderStepped:Connect(function()
	if not gui.Parent or gui:GetAttribute("Handoff") then
		camConn:Disconnect() -- (A, 2026-12-11) MainMenu took the screen away early (enterHeist's 60 s limit): the camera is its own
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	local view = viewCF()
	camera.CFrame = view
	camera.Focus = CFrame.new(view.Position + view.LookVector * 30) -- the Focus with the view (LightGate no longer follows it)
end)

-- real loading in the background ---------------------------------------------------------------------------------
-- (A, 2026-12-15) PreloadAsync no longer comes first: it runs beside the rest (game.Loaded, the character, the server, the
-- streaming), and once those are done the screen waits for it at most PRELOAD_GRACE s; what is left loads behind the game
local PRELOAD_GRACE = 1
local done, total, stage, finished, preloaded = 0, 1, 0, false, false
task.spawn(function()
	local list: { Instance } = {}
	for _, root in { workspace:FindFirstChild("Casino"), workspace:FindFirstChild("Lobby"), ReplicatedStorage:FindFirstChild("Assets"), ReplicatedStorage:FindFirstChild("UiIcons") } do
		if root then
			for _, d in root:GetDescendants() do
				if d:IsA("MeshPart") or d:IsA("Decal") or d:IsA("Texture") or d:IsA("Sound") or d:IsA("ImageLabel") or d:IsA("ImageButton") or d:IsA("ParticleEmitter") or d:IsA("SurfaceAppearance") then
					table.insert(list, d)
				end
			end
		end
	end
	total = math.max(1, #list)
	pcall(function()
		ContentProvider:PreloadAsync(list, function()
			done += 1
		end)
	end)
	preloaded = true
end)
task.spawn(function()
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	stage = 1
	-- the character first, and the server: its scripts create ReplicatedStorage.Remotes and LoopState
	local deadline = os.clock() + 20
	while not (player.Character and player.Character:FindFirstChild("HumanoidRootPart") and ReplicatedStorage:FindFirstChild("Remotes")
		and ReplicatedStorage:FindFirstChild("LoopState")) and os.clock() < deadline do
		task.wait(0.05)
	end
	stage = 2
	-- StreamingEnabled: the area this screen looks at streams in (the lobby). (A, 2026-12-15) Not on a crew's match server:
	-- MainMenu's arrival streams the casino around the character, beside the story scene's preparation
	if ReplicatedStorage:GetAttribute("ServerKind") ~= "Match" then
		pcall(function()
			player:RequestStreamAroundAsync(viewCF().Position, 5)
		end)
	end
	task.wait(0.1) -- a beat for the engine's camera reset on spawn
	-- a crew's match server: 0.3 s (the cover and the story scene's preparation come next, the preload goes on under them)
	local graceEnd = os.clock() + (if ReplicatedStorage:GetAttribute("ServerKind") == "Match" then 0.3 else PRELOAD_GRACE)
	while not preloaded and os.clock() < graceEnd do
		task.wait(0.05)
	end
	finished = true
end)

-- the bar: 80 % for the content, the rest for the character, the server and the menu area ----------------------------
-- the first rendered frame: the clock and the tweens start here (measured in Studio: about 1.8 s after this script starts)
RunService.RenderStepped:Wait()
TweenService:Create(bg, TweenInfo.new(0.6), { BackgroundTransparency = TINT }):Play()
-- (A, 2026-12-11, record A-2026-12-11-double-loading-trailer; user: "ce un doppio caricamento all inizio") MainMenu says
-- what comes next as this gui's attribute Continue: true = its loading cover takes this screen over as it stands (straight
-- to the lobby, or a crew's match server: both wait for more under a cover), so the bar stops at CONTINUE_AT and nothing
-- fades; false = the vault intro, which starts in the dark, as before. Until MainMenu says (at most CHOICE_WAIT s after
-- the loading), the bar heads for CONTINUE_AT too: the whole bar is scaled down to it, so it keeps moving to the end.
-- The attribute Loaded tells MainMenu the loading is done (it waits for the saved SKIP INTRO until a moment after);
-- Progress is set only when this screen is kept up, so MainMenu knows what this screen actually did.
local CONTINUE_AT = 0.6
local CHOICE_WAIT = 4
local t0 = os.clock()
local shown = 0
local choiceBy = math.huge
local nextTip = os.clock() + 5
while true do
	if not gui.Parent then
		return -- (A, 2026-12-11) MainMenu took the screen away early (enterHeist's 60 s limit)
	end
	local choice = gui:GetAttribute("Continue")
	if os.clock() >= nextTip then
		nextTip += 5
		screen.SetTip(nil) -- (A, 2026-12-11) a new tip every 5 s, as MainMenu's cover does, so a long loading never looks stuck
	end
	-- (A, 2026-12-15) no minimum on a crew's match server: MainMenu's cover takes this screen over as it stands
	local minShow = if ReplicatedStorage:GetAttribute("ServerKind") == "Match" then 0 else MIN_SHOW
	if finished and os.clock() - t0 >= minShow then
		if choiceBy == math.huge then
			choiceBy = os.clock() + CHOICE_WAIT
			gui:SetAttribute("Loaded", os.clock()) -- the moment: MainMenu's settings wait ends 3.5 s after it
		end
		if choice ~= nil or os.clock() >= choiceBy then
			break
		end
	end
	-- (A, 2026-12-11) the content counts as all in once PreloadAsync has returned (preloaded): its callback count stays
	-- below the list's length (measured: the bar stood near 20 % at the end, then jumped)
	local target = 0.8 * (if preloaded then 1 else math.clamp(done / total, 0, 1)) + 0.1 * stage
	if not finished then
		target = math.min(target, 0.97)
	end
	if choice ~= false then
		target *= CONTINUE_AT
	end
	-- never ahead of the minimum time, never backwards
	target = math.min(target, 0.25 + 0.75 * (os.clock() - t0) / math.max(minShow, 0.5))
	shown = math.max(shown, shown + (target - shown) * 0.2)
	screen.SetProgress(shown)
	RunService.RenderStepped:Wait()
end
if not gui.Parent then
	return
end
if gui:GetAttribute("Continue") == true then
	-- MainMenu's cover takes over from here: the title, tip, tint, blur and this bar stay as they are
	camConn:Disconnect()
	gui:SetAttribute("Progress", shown)
	gui:SetAttribute("Ready", true)
else
	screen.SetProgress(1)
	task.wait(0.2)
	-- back to full dark for the handover (a test shortcut comes next; the vault intro, gone since 2026-12-14, started in the dark)
	screen.Fade(1, 0.3)
	TweenService:Create(bg, TweenInfo.new(0.3), { BackgroundTransparency = 0 }):Play()
	task.wait(0.34)
	bg.BackgroundTransparency = 0;
	(blur :: BlurEffect).Size = 0

	camConn:Disconnect()
	gui:SetAttribute("Ready", true)
end

local deadline = os.clock() + 20
while not gui:GetAttribute("Handoff") and os.clock() < deadline do
	task.wait(0.1)
end
if not gui:GetAttribute("Handoff") then
	-- MainMenu never arrived (script error?): don't trap the player behind a dark screen
	screen.Fade(1, 0.8) -- (A, 2026-12-11) a screen kept up for MainMenu's cover still shows its title
	TweenService:Create(bg, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
	task.wait(0.8);
	(blur :: BlurEffect).Size = 0
	gui:Destroy()
end
