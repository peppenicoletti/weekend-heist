--!strict
-- MenuPanels (Agent B): the 3D main menu, client-only. Two tilted panels floating in the casino in front of the menu
-- camera (SurfaceGuis in PlayerGui adorned to invisible client parts, so they are clickable on PC and touch):
--   left:  WEEKEND HEIST title + PLAY / SETTINGS / UPDATE LOG / CREDITS
--   right: the open section, slides in from the right (Settings rows; Update Log and Credits are empty for now)
-- MenuPanels.build(menuCF, callbacks) -> handle { Show(), Hide(), Destroy(), Open("Settings" | "UpdateLog" | "Credits" | nil) }

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local MenuSettings = require(script.Parent:WaitForChild("MenuSettings"))

local FONT = Enum.Font.FredokaOne
local WHITE = Color3.fromRGB(240, 242, 247)
local GOLD = Color3.fromRGB(255, 205, 90)
local BTN = Color3.fromRGB(46, 48, 54)
local BTN_HOVER = Color3.fromRGB(66, 69, 77)
local PANEL = Color3.fromRGB(30, 32, 37)
local SND_CLICK = "rbxassetid://9112955977" -- Creator Store, Roblox-licensed (Courtesy of Pro Sound Effects): 1965 Jaguar E-Type Car Interior Switches 19
local PPS = 100 -- SurfaceGui pixels per stud

export type Callbacks = { OnPlay: () -> () }
export type Handle = { Show: () -> (), Hide: () -> (), Destroy: () -> (), Open: (id: string?) -> () }

local MenuPanels = {}

local function corner(parent: Instance, scale: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale, 0)
	c.Parent = parent
end

local function text(parent: Instance, name: string, str: string, size: UDim2, pos: UDim2, maxSize: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.Font = FONT
	t.Text = str
	t.TextColor3 = WHITE
	t.TextScaled = true
	t.Size = size
	t.Position = pos
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.Parent = t
	t.Parent = parent
	return t
end

function MenuPanels.build(menuCF: CFrame, callbacks: Callbacks): Handle
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local folder = Instance.new("Folder")
	folder.Name = "WH_Menu (client)"
	folder.Parent = workspace
	local guis: { Instance } = {}

	local click = Instance.new("Sound")
	click.SoundId = SND_CLICK
	click.Volume = 0.5
	-- -- (A, 2026-11-29 sound pass) the click sits in the UI group (child of SFX)
	local okFb, Fb = pcall(function() return require(script.Parent.Parent:WaitForChild("Feedback", 5)) end)
	local sfx = if okFb and Fb then Fb.groupFor("UI") else SoundService:FindFirstChild("SFX")
	if sfx and sfx:IsA("SoundGroup") then
		click.SoundGroup = sfx
	end
	click.Parent = SoundService
	local function playClick()
		click.TimePosition = 0
		click.PlaybackSpeed = 0.92 + math.random() * 0.16 -- (Agent A, 2026-11-22: a fresh pitch on every click)
		click:Play()
	end

	-- a tilted, invisible board with a SurfaceGui on the side that faces the camera
	local function board(name: string, size: Vector2, cf: CFrame): (Part, CanvasGroup)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = true
		p.CastShadow = false
		p.Transparency = 1
		p.Size = Vector3.new(size.X, size.Y, 0.05)
		p.CFrame = cf
		p.Parent = folder
		local sg = Instance.new("SurfaceGui")
		sg.Name = "WH_" .. name
		sg.Face = Enum.NormalId.Back
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = PPS
		sg.LightInfluence = 0
		sg.Brightness = 1.15
		sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		sg.ResetOnSpawn = false
		sg.Adornee = p
		sg.Parent = playerGui
		table.insert(guis, sg)
		local cg = Instance.new("CanvasGroup")
		cg.Size = UDim2.fromScale(1, 1)
		cg.BackgroundTransparency = 1
		cg.GroupTransparency = 1
		cg.Parent = sg
		return p, cg
	end

	-- left: title + navigation ----------------------------------------------------------------------------
	local leftCF = menuCF * CFrame.new(-3.15, 0.35, -7.5) * CFrame.Angles(0, math.rad(-20), 0)
	local left, leftUI = board("MenuLeft", Vector2.new(5.2, 4.4), leftCF)
	local title = text(leftUI, "Title", "WEEKEND HEIST", UDim2.fromScale(1, 0.18), UDim2.fromScale(0, 0.01), 80)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextStrokeTransparency = 0.8 -- solid white letters with a faint edge (a UIStroke made the thin font look hollow)
	title.TextStrokeColor3 = Color3.fromRGB(10, 12, 18)
	local list = Instance.new("Frame")
	list.Name = "Buttons"
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromScale(0, 0.22)
	list.Size = UDim2.fromScale(0.72, 0.76)
	list.Parent = leftUI
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.035, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	type Nav = { Button: TextButton, Label: TextLabel, Id: string }
	local navs: { Nav } = {}
	local openId: string? = nil
	local setOpen: (id: string?) -> ()

	local function navButton(id: string, label: string, order: number, onClick: () -> ())
		local b = Instance.new("TextButton")
		b.Name = id
		b.LayoutOrder = order
		b.AutoButtonColor = false
		b.Text = ""
		b.BackgroundColor3 = BTN
		b.BackgroundTransparency = 0.04
		b.Size = UDim2.fromScale(1, 0.2)
		b.Parent = list
		corner(b, 0.22)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.fromRGB(80, 84, 94)
		stroke.Thickness = 1.5
		stroke.Transparency = 0.4
		stroke.Parent = b
		local scale = Instance.new("UIScale")
		scale.Parent = b
		local l = text(b, "Label", label, UDim2.fromScale(0.9, 0.34), UDim2.fromScale(0.05, 0.33), 28)
		local function hover(on: boolean)
			local active = openId == id
			TweenService:Create(b, TweenInfo.new(0.15), { BackgroundColor3 = if on or active then BTN_HOVER else BTN }):Play()
			TweenService:Create(scale, TweenInfo.new(0.15), { Scale = if on then 1.04 else 1 }):Play()
			TweenService:Create(l, TweenInfo.new(0.15), { TextColor3 = if on or active then GOLD else WHITE }):Play()
		end
		b.MouseEnter:Connect(function()
			hover(true)
		end)
		b.MouseLeave:Connect(function()
			hover(false)
		end)
		b.Activated:Connect(function()
			playClick()
			TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.96 }):Play()
			task.delay(0.07, function()
				TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
			end)
			onClick()
		end)
		table.insert(navs, { Button = b, Label = l, Id = id })
	end

	-- right: section panel ----------------------------------------------------------------------------------
	local rightHome = menuCF * CFrame.new(3.35, 0.1, -7.9) * CFrame.Angles(0, math.rad(18), 0)
	local rightAway = rightHome * CFrame.new(6, 0, 0)
	local right, rightUI = board("MenuRight", Vector2.new(5.4, 4.2), rightAway)
	local bg = Instance.new("Frame")
	bg.Name = "Panel"
	bg.BackgroundColor3 = PANEL
	bg.BackgroundTransparency = 0.06
	bg.Size = UDim2.fromScale(1, 1)
	bg.Parent = rightUI
	corner(bg, 0.06)
	local bgStroke = Instance.new("UIStroke")
	bgStroke.Color = Color3.fromRGB(85, 90, 100)
	bgStroke.Thickness = 2
	bgStroke.Transparency = 0.35
	bgStroke.Parent = bg
	local header = text(bg, "Header", "", UDim2.fromScale(0.8, 0.1), UDim2.fromScale(0.06, 0.05), 40)
	header.TextXAlignment = Enum.TextXAlignment.Left
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Text = "X"
	close.Font = FONT
	close.TextScaled = true
	close.TextColor3 = WHITE
	close.BackgroundColor3 = BTN
	close.AutoButtonColor = true
	close.Size = UDim2.fromScale(0.08, 0.1)
	close.Position = UDim2.fromScale(0.88, 0.05)
	close.Parent = bg
	corner(close, 0.25)
	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromScale(0.06, 0.2)
	body.Size = UDim2.fromScale(0.88, 0.74)
	body.Parent = bg

	-- settings rows (built once, shown only in the SETTINGS section)
	local settingsRows = Instance.new("Frame")
	settingsRows.Name = "Settings"
	settingsRows.BackgroundTransparency = 1
	settingsRows.Size = UDim2.fromScale(1, 1)
	settingsRows.Visible = false
	settingsRows.Parent = body
	local rowsLayout = Instance.new("UIListLayout")
	rowsLayout.Padding = UDim.new(0.06, 0)
	rowsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowsLayout.Parent = settingsRows

	local refreshers: { () -> () } = {}
	local function row(order: number, label: string): Frame
		local r = Instance.new("Frame")
		r.BackgroundTransparency = 1
		r.Size = UDim2.fromScale(1, 0.18)
		r.LayoutOrder = order
		r.Parent = settingsRows
		local l = text(r, "Label", label, UDim2.fromScale(0.42, 0.5), UDim2.fromScale(0, 0.25), 22)
		l.TextXAlignment = Enum.TextXAlignment.Left
		return r
	end
	local function volumeRow(order: number, label: string, key: MenuSettings.Key)
		local r = row(order, label)
		local bar = Instance.new("Frame")
		bar.BackgroundTransparency = 1
		bar.Position = UDim2.fromScale(0.46, 0.2)
		bar.Size = UDim2.fromScale(0.54, 0.6)
		bar.Parent = r
		local segs: { TextButton } = {}
		for i = 1, 10 do
			local s = Instance.new("TextButton")
			s.Text = ""
			s.AutoButtonColor = false
			s.Size = UDim2.fromScale(0.085, 1)
			s.Position = UDim2.fromScale((i - 1) * 0.1, 0)
			s.Parent = bar
			corner(s, 0.25)
			s.Activated:Connect(function()
				playClick()
				local current = MenuSettings.Get(key) :: number
				MenuSettings.Set(key, if current == i and i == 1 then 0 else i)
			end)
			segs[i] = s
		end
		local function refresh()
			local v = MenuSettings.Get(key) :: number
			for i, s in segs do
				s.BackgroundColor3 = if i <= v then GOLD else Color3.fromRGB(60, 63, 71)
			end
		end
		table.insert(refreshers, refresh)
	end
	local function toggleRow(order: number, label: string, key: MenuSettings.Key)
		local r = row(order, label)
		local t = Instance.new("TextButton")
		t.Font = FONT
		t.TextScaled = true
		t.AutoButtonColor = false
		t.Size = UDim2.fromScale(0.26, 0.7)
		t.Position = UDim2.fromScale(0.74, 0.15)
		t.Parent = r
		corner(t, 0.4)
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0.2, 0)
		pad.PaddingBottom = UDim.new(0.2, 0)
		pad.Parent = t
		t.Activated:Connect(function()
			playClick()
			MenuSettings.Set(key, not MenuSettings.Get(key))
		end)
		local function refresh()
			local on = MenuSettings.Get(key) == true
			t.Text = if on then "ON" else "OFF"
			t.BackgroundColor3 = if on then GOLD else Color3.fromRGB(60, 63, 71)
			t.TextColor3 = if on then Color3.fromRGB(30, 24, 10) else WHITE
		end
		table.insert(refreshers, refresh)
	end
	volumeRow(1, "EFFECTS VOLUME", "EffectsVolume")
	volumeRow(2, "MUSIC VOLUME", "MusicVolume")
	toggleRow(3, "REDUCE EFFECTS", "ReduceEffects")
	toggleRow(4, "SKIP INTRO", "SkipIntro")
	local settingsConn = MenuSettings.Changed:Connect(function()
		for _, f in refreshers do
			f()
		end
	end)
	for _, f in refreshers do
		f()
	end

	-- sections ----------------------------------------------------------------------------------------------
	local sectionTitle = { Settings = "SETTINGS", UpdateLog = "UPDATE LOG", Credits = "CREDITS" }
	local rightTween: Tween? = nil
	local function slideRight(show: boolean)
		if rightTween then
			rightTween:Cancel()
		end
		local info = TweenInfo.new(if show then 0.45 else 0.3, Enum.EasingStyle.Quart, if show then Enum.EasingDirection.Out else Enum.EasingDirection.In)
		rightTween = TweenService:Create(right, info, { CFrame = if show then rightHome else rightAway })
		;(rightTween :: Tween):Play()
		TweenService:Create(rightUI, info, { GroupTransparency = if show then 0 else 1 }):Play()
	end
	-- the empty sections say so (Agent A, 2026-11-22: UPDATE LOG and CREDITS opened blank)
	local soonLabel: TextLabel? = nil
	local function comingSoon(): TextLabel
		local existing = soonLabel
		if existing and existing.Parent then
			return existing
		end
		local l = Instance.new("TextLabel")
		l.Name = "ComingSoon"
		l.BackgroundTransparency = 1
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.fromScale(0.5, 0.55)
		l.Size = UDim2.fromScale(0.85, 0.16)
		l.FontFace = header.FontFace
		l.TextScaled = true
		l.TextColor3 = GOLD
		l.Text = "COMING SOON"
		l.Parent = settingsRows.Parent
		soonLabel = l
		return l
	end
	setOpen = function(id: string?)
		openId = id
		for _, n in navs do
			local active = n.Id == id
			n.Button.BackgroundColor3 = if active then BTN_HOVER else BTN
			n.Label.TextColor3 = if active then GOLD else WHITE
		end
		if id then
			header.Text = (sectionTitle :: any)[id] or id
			settingsRows.Visible = id == "Settings"
			comingSoon().Visible = id ~= "Settings"
			slideRight(true)
		else
			slideRight(false)
		end
	end
	close.Activated:Connect(function()
		playClick()
		setOpen(nil)
	end)

	navButton("Play", "PLAY", 1, function()
		setOpen(nil)
		callbacks.OnPlay()
	end)
	for i, id in { "Settings", "UpdateLog", "Credits" } do
		navButton(id, (sectionTitle :: any)[id], i + 1, function()
			setOpen(if openId == id then nil else id)
		end)
	end

	-- show / hide ------------------------------------------------------------------------------------------
	local leftAway = leftCF * CFrame.new(-4, 0, 0)
	left.CFrame = leftAway
	local handle = {} :: Handle
	function handle.Show()
		local info = TweenInfo.new(0.6, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		TweenService:Create(left, info, { CFrame = leftCF }):Play()
		TweenService:Create(leftUI, info, { GroupTransparency = 0 }):Play()
	end
	function handle.Hide()
		local info = TweenInfo.new(0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
		TweenService:Create(left, info, { CFrame = leftAway }):Play()
		TweenService:Create(leftUI, info, { GroupTransparency = 1 }):Play()
		slideRight(false)
	end
	function handle.Open(id: string?)
		setOpen(id)
	end
	function handle.Destroy()
		settingsConn:Disconnect()
		for _, g in guis do
			g:Destroy()
		end
		folder:Destroy()
		click:Destroy()
	end
	return handle
end

return MenuPanels
