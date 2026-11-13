--!strict
-- WHLoading (Agent B): the first screen of Weekend Heist, the FENIDRE STUDIOS logo animation (replaces the old
-- "Loading: N%" text). Same beats as the user's reference video, in the logo's blue/cyan, over the blurred casino:
--   falling light streaks -> the F mark pops in while two crescents swing in -> two drops orbit the mark ->
--   a hexagon closes around it -> an energy comet sweeps across and reveals FENIDRE / STUDIOS -> hold ->
--   the logo glitches apart -> fade to black -> StarterPlayerScripts/MainMenu takes over (vault intro, menu).
-- Loading stays real: content preloads during the animation; if it isn't done the logo holds with a thin bar.
-- Handoff contract with MainMenu (unchanged): ScreenGui "WHLoading", Frame "Background", attribute Ready -> Handoff.
-- Art: WeekendHeist/tools/logo_layers.py (layers cut from the user's logo + generated sprites). Sounds: Creator Store,
-- Roblox-licensed, Courtesy of Pro Sound Effects.

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local IMG = {
	markBlue = "rbxassetid://130463122736804",
	markCyan = "rbxassetid://103798179569628",
	fenidre = "rbxassetid://81786294495881",
	studios = "rbxassetid://113642722583395",
	crescent = "rbxassetid://122806541441269",
	drop = "rbxassetid://126307449348220",
	hexagon = "rbxassetid://119154765502661",
	cometCore = "rbxassetid://100234482865716",
	cometGlow = "rbxassetid://78072509536941", -- soft edges (v2)
	streak = "rbxassetid://124686501427424",
	glow = "rbxassetid://117106084018461",
}
local SND = {
	whooshA = "rbxassetid://9120711836", -- Whoosh Fast Swish By 4 (SFX)
	whooshB = "rbxassetid://9120714219", -- Whoosh Fast Swish By 3 (SFX)
	comet = "rbxassetid://9119466680", -- Spirit Pass Bys Fast Overlapping Whooshes 4 (SFX)
	zap = "rbxassetid://9116274415", -- Lightning Flashes Quick Electrical Bursts 36 (SFX)
}
local BLUE = Color3.fromRGB(0, 82, 252)
local CYAN = Color3.fromRGB(0, 255, 255)
local ICE = Color3.fromRGB(190, 245, 255)
-- same view as MainMenu's menu camera (keep both in sync)
local MENU_CF = CFrame.lookAt(Vector3.new(34, 13, 34), Vector3.new(-30, 7, -8))
local C = 1254 -- the logo canvas is the original 1254 x 1254 image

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

local bg = Instance.new("Frame") -- tint over the blurred casino; goes black at the end (MainMenu fades it out)
bg.Name = "Background"
bg.Size = UDim2.fromScale(1, 1)
bg.BackgroundColor3 = Color3.fromRGB(4, 6, 18)
bg.BackgroundTransparency = 0
bg.BorderSizePixel = 0
bg.Parent = gui

local streaks = Instance.new("Frame")
streaks.Name = "Streaks"
streaks.BackgroundTransparency = 1
streaks.Size = UDim2.fromScale(1, 1)
streaks.ClipsDescendants = true
streaks.Parent = bg

local logo = Instance.new("CanvasGroup")
logo.Name = "Logo"
logo.BackgroundTransparency = 1
logo.AnchorPoint = Vector2.new(0.5, 0.5)
logo.Position = UDim2.fromScale(0.5, 0.5)
logo.Size = UDim2.fromScale(0.56, 0.56)
logo.SizeConstraint = Enum.SizeConstraint.RelativeYY
logo.ZIndex = 2
logo.Parent = bg
local logoScale = Instance.new("UIScale")
logoScale.Parent = logo

local function img(name: string, image: string, x: number, y: number, w: number, h: number, z: number, parent: Instance?): ImageLabel
	local i = Instance.new("ImageLabel")
	i.Name = name
	i.Image = image
	i.BackgroundTransparency = 1
	i.Position = UDim2.fromScale(x / C, y / C)
	i.Size = UDim2.fromScale(w / C, h / C)
	i.ZIndex = z
	i.ImageTransparency = 1
	i.Parent = parent or logo
	return i
end
local MARK = Vector2.new(677 / C, 486 / C) -- centre of the F mark on the canvas
local hexagon = img("Hexagon", IMG.hexagon, 0, 0, 780, 780, 1)
hexagon.AnchorPoint = Vector2.new(0.5, 0.5)
hexagon.Position = UDim2.fromScale(MARK.X, MARK.Y)
hexagon.ImageColor3 = BLUE
local hexScale = Instance.new("UIScale")
hexScale.Parent = hexagon
local markBlue = img("MarkBlue", IMG.markBlue, 333, 163, 688, 647, 3)
local markCyan = img("MarkCyan", IMG.markCyan, 361, 222, 607, 589, 3)
local reveal = Instance.new("Frame") -- FENIDRE / STUDIOS are uncovered by the comet, left to right
reveal.Name = "Reveal"
reveal.BackgroundTransparency = 1
reveal.ClipsDescendants = true
reveal.Size = UDim2.fromScale(0, 1)
reveal.ZIndex = 3
reveal.Parent = logo
local fenidre = img("Fenidre", IMG.fenidre, 128, 848, 1011, 133, 3, reveal)
local studios = img("Studios", IMG.studios, 269, 1009, 719, 59, 3, reveal)
local words = { { i = fenidre, x = 128 / C, w = 1011 / C }, { i = studios, x = 269 / C, w = 719 / C } }
local function setReveal(frac: number)
	frac = math.clamp(frac, 0.001, 1)
	reveal.Size = UDim2.fromScale(frac, 1)
	for _, wd in words do -- keep the words fixed on the canvas while their clipping frame grows
		wd.i.Position = UDim2.fromScale(wd.x / frac, wd.i.Position.Y.Scale)
		wd.i.Size = UDim2.fromScale(wd.w / frac, wd.i.Size.Y.Scale)
	end
end
setReveal(0.001)
local flash = img("Flash", IMG.glow, 677 - 420, 486 - 420, 840, 840, 4)
flash.ImageColor3 = ICE

-- effects around the logo (same square, not clipped)
local fx = Instance.new("Frame")
fx.Name = "FX"
fx.BackgroundTransparency = 1
fx.AnchorPoint = Vector2.new(0.5, 0.5)
fx.Position = UDim2.fromScale(0.5, 0.5)
fx.Size = UDim2.fromScale(0.56, 0.56)
fx.SizeConstraint = Enum.SizeConstraint.RelativeYY
fx.ZIndex = 5
fx.Parent = bg
local function fxImg(name: string, image: string, w: number, h: number, color: Color3): ImageLabel
	local i = Instance.new("ImageLabel")
	i.Name = name
	i.Image = image
	i.BackgroundTransparency = 1
	i.AnchorPoint = Vector2.new(0.5, 0.5)
	i.Size = UDim2.fromScale(w, h)
	i.ImageColor3 = color
	i.ImageTransparency = 1
	i.ZIndex = 6
	i.Parent = fx
	return i
end
local crescentL = fxImg("CrescentL", IMG.crescent, 0.42, 0.42, ICE)
local crescentR = fxImg("CrescentR", IMG.crescent, 0.42, 0.42, ICE)
local dropA = fxImg("DropA", IMG.drop, 0.4, 0.4, CYAN)
local dropB = fxImg("DropB", IMG.drop, 0.4, 0.4, BLUE)
local cometGlow = fxImg("CometGlow", IMG.cometGlow, 1.25, 0.32, CYAN)
local cometCore = fxImg("CometCore", IMG.cometCore, 1.25, 0.32, Color3.new(1, 1, 1))

local bar = Instance.new("Frame") -- only shown if loading outlasts the animation
bar.Name = "Bar"
bar.AnchorPoint = Vector2.new(0.5, 0)
bar.Position = UDim2.fromScale(0.5, 0.81)
bar.Size = UDim2.fromScale(0.18, 0.004)
bar.BackgroundColor3 = Color3.fromRGB(30, 40, 70)
bar.BorderSizePixel = 0
bar.BackgroundTransparency = 1
bar.Parent = bg
local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = CYAN
barFill.BorderSizePixel = 0
barFill.BackgroundTransparency = 1
barFill.Parent = bar

gui.Parent = playerGui

-- blurred casino behind ------------------------------------------------------------------------------------------
local blur = Instance.new("BlurEffect")
blur.Name = "WH_LogoBlur"
blur.Size = 18
blur.Parent = Lighting
local camConn = RunService.RenderStepped:Connect(function()
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = MENU_CF
end)

-- sounds ------------------------------------------------------------------------------------------------------
local sfx = SoundService:WaitForChild("SFX", 3)
local function play(id: string, volume: number, stopAfter: number?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	if sfx and sfx:IsA("SoundGroup") then
		s.SoundGroup = sfx
	end
	s.Parent = SoundService
	s:Play()
	task.delay(stopAfter or 4, function()
		if stopAfter then
			TweenService:Create(s, TweenInfo.new(0.2), { Volume = 0 }):Play()
			task.wait(0.25)
		end
		s:Destroy()
	end)
end

-- real loading in the background ---------------------------------------------------------------------------------
local done, total, finished = 0, 1, false
local logoAssets: { Instance } = {}
for _, i in gui:GetDescendants() do
	if i:IsA("ImageLabel") then
		table.insert(logoAssets, i)
	end
end
pcall(function()
	ContentProvider:PreloadAsync(logoAssets) -- the logo art first, so the animation never shows empty boxes
end)
task.spawn(function()
	local list: { Instance } = {}
	for _, root in { workspace:FindFirstChild("Casino"), ReplicatedStorage:FindFirstChild("Assets"), ReplicatedStorage:FindFirstChild("UiIcons") } do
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
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	finished = true
end)

-- falling light streaks (the whole time) ---------------------------------------------------------------------------
local raining = true
local rng = Random.new()
task.spawn(function()
	while raining do
		local s = Instance.new("ImageLabel")
		s.Image = IMG.streak
		s.BackgroundTransparency = 1
		s.ImageColor3 = if rng:NextNumber() < 0.5 then ICE else CYAN
		s.ImageTransparency = rng:NextNumber(0.02, 0.4)
		local h = rng:NextNumber(0.1, 0.24)
		s.Size = UDim2.fromScale(rng:NextNumber(0.003, 0.007), h)
		s.SizeConstraint = Enum.SizeConstraint.RelativeYY
		s.AnchorPoint = Vector2.new(0.5, 1)
		s.Rotation = 14
		local x = rng:NextNumber(-0.1, 1.05)
		s.Position = UDim2.fromScale(x, -0.02)
		s.Parent = streaks
		local t = rng:NextNumber(0.45, 0.85)
		local tw = TweenService:Create(s, TweenInfo.new(t, Enum.EasingStyle.Linear), { Position = UDim2.fromScale(x - 0.28, 1.15 + h) })
		tw.Completed:Once(function()
			s:Destroy()
		end)
		tw:Play()
		task.wait(0.028)
	end
end)

local function tween(o: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end
local function fxPos(x: number, y: number): UDim2 -- (0.5, 0.5) = centre of the logo square
	return UDim2.fromScale(x, y)
end
local WORD_Y = 915 / C

-- timeline -----------------------------------------------------------------------------------------------------
-- 0.0: reveal the blurred casino behind the dark tint
tween(bg, 0.6, { BackgroundTransparency = 0.62 }) -- light tint: the blurred casino must read behind the logo
task.wait(0.6)

-- 0.6: the mark pops in, crescents swing in from both sides
play(SND.whooshA, 0.45)
markBlue.Position = UDim2.fromScale((333 - 40) / C, (163 - 40) / C)
markCyan.Position = UDim2.fromScale((361 + 40) / C, (222 + 40) / C)
logoScale.Scale = 0.6
tween(logoScale, 0.32, { Scale = 1.06 }, Enum.EasingStyle.Back)
tween(markBlue, 0.3, { ImageTransparency = 0, Position = UDim2.fromScale(333 / C, 163 / C) }, Enum.EasingStyle.Back)
tween(markCyan, 0.3, { ImageTransparency = 0, Position = UDim2.fromScale(361 / C, 222 / C) }, Enum.EasingStyle.Back)
crescentL.Position = fxPos(-0.35, MARK.Y)
crescentR.Position = fxPos(1.35, MARK.Y)
crescentL.Rotation = -120
crescentR.Rotation = 180 + 120
tween(crescentL, 0.32, { Position = fxPos(MARK.X - 0.32, MARK.Y), Rotation = 0, ImageTransparency = 0 }, Enum.EasingStyle.Quart)
tween(crescentR, 0.32, { Position = fxPos(MARK.X + 0.32, MARK.Y), Rotation = 180, ImageTransparency = 0 }, Enum.EasingStyle.Quart)
task.wait(0.3)
tween(logoScale, 0.2, { Scale = 1 })
task.wait(0.05)
tween(crescentL, 0.28, { ImageTransparency = 1, Size = UDim2.fromScale(0.55, 0.55), Rotation = -25 })
tween(crescentR, 0.28, { ImageTransparency = 1, Size = UDim2.fromScale(0.55, 0.55), Rotation = 205 })

-- 0.95: two drops orbit the mark
play(SND.whooshB, 0.4)
do
	local t0 = os.clock()
	local DUR = 0.75
	while true do
		local k = math.clamp((os.clock() - t0) / DUR, 0, 1)
		local e = 1 - (1 - k) ^ 2
		for i, d in { dropA, dropB } do
			local a = math.rad(150 + (i - 1) * 180 + e * 280)
			local r = 0.3 - 0.06 * e
			d.Position = fxPos(MARK.X + math.cos(a) * r, MARK.Y - math.sin(a) * r)
			d.Rotation = -math.deg(a) + 90
			d.ImageTransparency = if k < 0.15 then 1 - k / 0.15 elseif k > 0.7 then (k - 0.7) / 0.3 else 0
			local sc = 0.75 + 0.35 * math.sin(math.pi * k)
			d.Size = UDim2.fromScale(0.4 * sc, 0.4 * sc)
		end
		if k >= 1 then
			break
		end
		RunService.RenderStepped:Wait()
	end
end

-- 1.7: the hexagon closes around the mark
hexScale.Scale = 1.5
hexagon.Rotation = 30
tween(hexScale, 0.38, { Scale = 1 }, Enum.EasingStyle.Back)
tween(hexagon, 0.38, { Rotation = 0, ImageTransparency = 0.05 }, Enum.EasingStyle.Back)
task.wait(0.45)

-- 2.15: the comet sweeps across and reveals FENIDRE / STUDIOS
play(SND.comet, 0.5)
do
	local t0 = os.clock()
	local DUR = 0.5
	cometGlow.ImageTransparency = 0.05
	cometCore.ImageTransparency = 0
	fenidre.ImageTransparency = 0
	local flashed = false
	while true do
		local k = math.clamp((os.clock() - t0) / DUR, 0, 1)
		local e = k * k * (3 - 2 * k)
		local headX = -0.3 + 1.7 * e -- the comet's head, in logo-square coordinates
		cometGlow.Position = fxPos(headX - 0.35, WORD_Y) -- the head sits at 78 % of the sprite's width
		cometCore.Position = cometGlow.Position
		setReveal((headX - 0.08) / 0.85)
		if not flashed and headX > MARK.X then
			flashed = true
			flash.ImageTransparency = 0.25
			tween(flash, 0.45, { ImageTransparency = 1 })
			logoScale.Scale = 1.04
			tween(logoScale, 0.3, { Scale = 1 })
		end
		if k >= 1 then
			break
		end
		RunService.RenderStepped:Wait()
	end
	setReveal(1)
	tween(cometGlow, 0.2, { ImageTransparency = 1 })
	tween(cometCore, 0.2, { ImageTransparency = 1 })
	local y = studios.Position.Y.Scale
	studios.Position = UDim2.fromScale(studios.Position.X.Scale, y + 0.02)
	tween(studios, 0.35, { ImageTransparency = 0, Position = UDim2.fromScale(studios.Position.X.Scale, y) })
end

-- 2.7: hold (longer if loading isn't finished: a thin bar appears under the logo)
local holdStart = os.clock()
local barShown = false
while os.clock() - holdStart < 0.8 or not finished do
	if not finished and os.clock() - holdStart > 0.8 and not barShown then
		barShown = true
		tween(bar, 0.3, { BackgroundTransparency = 0.3 })
		tween(barFill, 0.3, { BackgroundTransparency = 0 })
	end
	if barShown then
		barFill.Size = UDim2.fromScale(math.clamp(done / total, 0, 1), 1)
	end
	hexagon.ImageTransparency = 0.05 + 0.15 * (0.5 + 0.5 * math.sin(os.clock() * 4))
	RunService.RenderStepped:Wait()
end
if barShown then
	barFill.Size = UDim2.fromScale(1, 1)
	tween(bar, 0.2, { BackgroundTransparency = 1 })
	tween(barFill, 0.2, { BackgroundTransparency = 1 })
end

-- 3.5: the logo glitches apart
play(SND.zap, 0.22, 0.6)
do
	local t0 = os.clock()
	while os.clock() - t0 < 0.42 do
		local k = (os.clock() - t0) / 0.42
		logo.Position = UDim2.fromScale(0.5 + rng:NextNumber(-0.012, 0.012) * (1 + k * 2), 0.5 + rng:NextNumber(-0.004, 0.004))
		markCyan.Position = UDim2.fromScale((361 + rng:NextNumber(-25, 25)) / C, 222 / C)
		markBlue.Position = UDim2.fromScale((333 + rng:NextNumber(-25, 25)) / C, 163 / C)
		logo.GroupColor3 = if rng:NextNumber() < 0.5 then Color3.fromRGB(120, 140, 200) else Color3.new(1, 1, 1)
		logo.GroupTransparency = k * k * 0.8 + (if rng:NextNumber() < 0.25 then 0.4 else 0)
		task.wait(0.04)
	end
end
tween(logo, 0.2, { GroupTransparency = 1 })

-- 4.0: fade to black, hand over to MainMenu (vault intro)
raining = false
tween(bg, 0.45, { BackgroundTransparency = 0 })
task.wait(0.5)
camConn:Disconnect()
blur:Destroy()
logo.Visible = false
fx.Visible = false
streaks.Visible = false
gui:SetAttribute("Ready", true)

local deadline = os.clock() + 20
while not gui:GetAttribute("Handoff") and os.clock() < deadline do
	task.wait(0.1)
end
if not gui:GetAttribute("Handoff") then
	-- MainMenu never arrived (script error?): don't trap the player behind a black screen
	TweenService:Create(bg, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
	task.wait(0.8)
	gui:Destroy()
end
