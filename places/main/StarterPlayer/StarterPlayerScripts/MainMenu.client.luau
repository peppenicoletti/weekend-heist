--!strict
-- MainMenu (Agent B): runs the join flow on this client.
--   ReplicatedFirst/WHLoading ("Loading: N%") -> vault intro (Shared/Menu/IntroVault, skippable by click/tap/key,
--   or skipped by the SkipIntro setting) -> 3D menu in the casino (Shared/Menu/MenuPanels) -> PLAY: the camera
--   flies to the character and the game starts.
-- While the menu is open: LocalPlayer attribute InMenu = true, the HUD ScreenGuis, the world BillboardGuis and the
-- core GUI are hidden, movement keys and U are sunk; everything is restored exactly as it was on PLAY.
-- Music: "Kick in the Door (a)" plays from the intro through the menu (SoundGroup Music) and fades out on PLAY.
-- Automated tests (agents can't click 3D buttons):
--   LocalPlayer:SetAttribute("MenuPlay", true)        -> presses PLAY (skips the intro if it is running)
--   ReplicatedStorage:SetAttribute("DevSkipMenu", true) -> Studio only: no intro, no menu, straight into the game

local ContextActionService = game:GetService("ContextActionService")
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
local IntroVault = require(Menu:WaitForChild("IntroVault"))
local MenuPanels = require(Menu:WaitForChild("MenuPanels"))

-- menu view: from the spawn side, looking across the burn machine and upgrade machine to the money mountain
local MENU_CF = CFrame.lookAt(Vector3.new(34, 13, 34), Vector3.new(-30, 7, -8))
-- Creator Store, Roblox-licensed (Courtesy of APM Music): "Kick in the Door (a)", Juice Music / Big Promo Beats, 168 s
local MENU_MUSIC = "rbxassetid://9042064244"
local MUSIC_VOLUME = 0.45

player:SetAttribute("InMenu", true)
MenuSettings.ApplyAll()

-- hide the game UI while the menu is open ---------------------------------------------------------------------
local hiddenGuis: { [ScreenGui]: boolean } = {}
local function isOurs(g: Instance): boolean
	return g.Name == "WHLoading" or g.Name:sub(1, 3) == "WH_"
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

-- world labels (machine signs, vault sign...) would float over the menu panels
local hiddenBillboards: { [BillboardGui]: boolean } = {}
local function hideBillboard(b: Instance)
	if b:IsA("BillboardGui") and b.Enabled and player:GetAttribute("InMenu") then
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

-- menu music (starts with the intro, fades out on PLAY)
local music = Instance.new("Sound")
music.Name = "WH_MenuMusic"
music.SoundId = MENU_MUSIC
music.Looped = true
music.Volume = MUSIC_VOLUME
local musicGroup = game:GetService("SoundService"):FindFirstChild("Music")
if musicGroup and musicGroup:IsA("SoundGroup") then
	music.SoundGroup = musicGroup
end
music.Parent = game:GetService("SoundService")

local coreTypes = { Enum.CoreGuiType.PlayerList, Enum.CoreGuiType.Backpack, Enum.CoreGuiType.Health, Enum.CoreGuiType.EmotesMenu }
local coreWas: { [Enum.CoreGuiType]: boolean } = {}
for _, t in coreTypes do
	coreWas[t] = StarterGui:GetCoreGuiEnabled(t)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(t, false)
	end)
end

-- free cursor (the game camera is first person) and no character input ---------------------------------------
local cursorGui = Instance.new("ScreenGui")
cursorGui.Name = "WH_MenuCursor"
cursorGui.ResetOnSpawn = false
local modal = Instance.new("TextButton")
modal.Modal = true -- frees the mouse while first-person mouse lock is active
modal.BackgroundTransparency = 1
modal.Text = ""
modal.Size = UDim2.fromOffset(0, 0)
modal.Parent = cursorGui
cursorGui.Parent = playerGui
local cursorConn = RunService.RenderStepped:Connect(function()
	UserInputService.MouseIconEnabled = true
end)

-- no character input: sink movement, jump and U (touch controls live in TouchGui, hidden above with the HUD)
ContextActionService:BindActionAtPriority("WH_MenuSink", function()
	return Enum.ContextActionResult.Sink
end, false, Enum.ContextActionPriority.High.Value + 10,
	Enum.KeyCode.U, Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Space,
	Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right,
	Enum.KeyCode.Thumbstick1, Enum.KeyCode.ButtonA)

camera.CameraType = Enum.CameraType.Scriptable
camera.CFrame = MENU_CF

-- PLAY: camera to the character, restore everything ---------------------------------------------------------
local panels: MenuPanels.Handle
local playing = false
local function play()
	if playing then
		return
	end
	playing = true
	panels.Hide()
	local fade = TweenService:Create(music, TweenInfo.new(1.6), { Volume = 0 })
	fade.Completed:Once(function()
		music:Destroy()
	end)
	fade:Play()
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
	cursorConn:Disconnect()
	cursorGui:Destroy()
	task.delay(0.5, function()
		panels.Destroy()
	end)
end

panels = MenuPanels.build(MENU_CF, { OnPlay = function()
	task.spawn(play)
end })

local introHandle: IntroVault.Handle? = nil
local function scriptedPlay()
	if introHandle then
		introHandle.Skip()
	end
	task.spawn(play)
end
player:GetAttributeChangedSignal("MenuPlay"):Connect(function()
	if player:GetAttribute("MenuPlay") == true then
		scriptedPlay()
	end
end)
local devSkip = RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevSkipMenu") == true

-- loading screen handoff -------------------------------------------------------------------------------------
local loading = playerGui:WaitForChild("WHLoading", 15) :: ScreenGui?
if loading then
	while not loading:GetAttribute("Ready") and loading.Parent do
		task.wait(0.05)
	end
end
local function dropLoading(time: number)
	if not (loading and loading.Parent) then
		return
	end
	local l = loading :: ScreenGui
	l:SetAttribute("Handoff", true)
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

-- intro (or straight to the menu) ----------------------------------------------------------------------------
if devSkip or player:GetAttribute("MenuPlay") == true then
	dropLoading(0.2)
	task.spawn(play)
	return
end
music:Play()
if player:GetAttribute("SkipIntro") == true then
	camera.CFrame = MENU_CF
	dropLoading(0.6)
	panels.Show()
else
	local arrivedOnce = false
	local skipConn: RBXScriptConnection? = nil
	local intro
	intro = IntroVault.play(MENU_CF, function()
		if arrivedOnce then
			return
		end
		arrivedOnce = true
		if skipConn then
			skipConn:Disconnect()
		end
		panels.Show()
	end)
	introHandle = intro
	dropLoading(0.9)
	skipConn = UserInputService.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch or t == Enum.UserInputType.Keyboard
			or t == Enum.UserInputType.Gamepad1 then
			intro.Skip()
			dropLoading(0.2)
		end
	end)
end
