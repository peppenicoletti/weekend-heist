-- LobbyPadFade (Agent A, 2026-11-21, record A-2026-11-21-lobby-quality-pass)
-- A pad's labels (PadGui, and ModeGui when it shows) fade out when the camera comes within a few studs of them,
-- so a player standing on a pad doesn't get a label across the screen. Client only, visual only, no remotes.
-- LobbyService (server) only writes the labels' Text; this only writes transparency.
local RunService = game:GetService("RunService")

local NEAR, FAR = 8, 14 -- studs from the camera: hidden at NEAR, full at FAR

local lobby = workspace:WaitForChild("Lobby")
local gate = lobby:WaitForChild("HeistGate")
local pads = gate:WaitForChild("Pads")

type Item = { obj: Instance, prop: string, base: number }
local cache: { [BillboardGui]: { items: { Item }, alpha: number } } = {}

local function collect(gui: BillboardGui)
	local items: { Item } = {}
	for _, d in gui:GetDescendants() do
		if d:IsA("TextLabel") then
			table.insert(items, { obj = d, prop = "TextTransparency", base = d.TextTransparency })
		elseif d:IsA("UIStroke") then
			table.insert(items, { obj = d, prop = "Transparency", base = d.Transparency })
		elseif d:IsA("Frame") then
			table.insert(items, { obj = d, prop = "BackgroundTransparency", base = d.BackgroundTransparency })
		end
	end
	return { items = items, alpha = 1 }
end

local function apply(entry, alpha: number)
	for _, it in entry.items do
		if it.obj.Parent then
			(it.obj :: any)[it.prop] = 1 - (1 - it.base) * alpha
		end
	end
	entry.alpha = alpha
end

local acc = 0
RunService.RenderStepped:Connect(function(dt)
	acc += dt
	if acc < 1 / 30 then
		return
	end
	acc = 0
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	-- (A, 2026-12-18, record A-2026-12-18-pad-camera-blur) hidden while PadView's pad shot is on: they would show
	-- through the window's see-through sheets (PadView sets this player attribute on this client only)
	local viewOn = game:GetService("Players").LocalPlayer:GetAttribute("PadViewOn") == true
	for gui, entry in cache do
		if not gui.Parent then
			cache[gui] = nil
		end
	end
	for _, pad in pads:GetChildren() do
		local counter = pad:FindFirstChild("Counter")
		if counter and counter:IsA("BasePart") then
			local d = (camPos - counter.Position).Magnitude
			local alpha = if viewOn then 0 else math.clamp((d - NEAR) / (FAR - NEAR), 0, 1)
			for _, gui in counter:GetChildren() do
				if gui:IsA("BillboardGui") then
					local entry = cache[gui]
					if not entry or #entry.items == 0 then
						entry = collect(gui)
						cache[gui] = entry
					end
					if math.abs(entry.alpha - alpha) > 0.02 or (alpha == 0 and entry.alpha ~= 0) or (alpha == 1 and entry.alpha ~= 1) then
						apply(entry, alpha)
					end
				end
			end
		end
	end
end)

----------------------------------------------------------------------------------------------------
-- Pad chip (Agent A, 2026-11-22, feedback cues; user: every action readable with the sound off). While the player
-- stands on a heist pad (LobbyService sets PadName / PadSlot), a chip at the bottom centre says "YOU'RE IN 2/4"
-- (lime) or "PAD FULL: NOT IN THIS CREW" (red), and once the countdown runs, "GO IN n" pops every second with a casino
-- tick (louder and orange in the last 3). Stepping on plays a bright click, stepping off a soft one, a full pad the
-- refusal. The pad's own labels keep fading near the camera (above): the chip carries the same news on screen.
----------------------------------------------------------------------------------------------------
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local player = Players.LocalPlayer
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local TICK = "rbxassetid://9114551884" -- Pro Sound Effects "Gambling Chips 1" (Creator Store, Roblox-licensed)
local LIME, RED, GOLD, HOT = Color3.fromRGB(140, 255, 0), Color3.fromRGB(255, 80, 80), Color3.fromRGB(255, 214, 0), Color3.fromRGB(255, 130, 40)

local chipGui = Instance.new("ScreenGui")
chipGui.Name = "WH_PadChip"
chipGui.ResetOnSpawn = false
chipGui.IgnoreGuiInset = false
chipGui.DisplayOrder = 25
chipGui.Parent = player:WaitForChild("PlayerGui")
-- (Agent A, 2026-11-22, UI quality pass) hidden while the pad's window is open (it sat under the window's bottom edge)
task.spawn(function()
	local plan = player:WaitForChild("PlayerGui"):WaitForChild("WH_LobbyHeist", 30)
	if plan and plan:IsA("ScreenGui") then
		local function sync()
			chipGui.Enabled = not plan.Enabled
		end
		plan:GetPropertyChangedSignal("Enabled"):Connect(sync)
		sync()
	end
end)

local chip = Instance.new("CanvasGroup")
chip.Name = "Chip"
-- bottom centre: the lobby's "START THE HEIST!" title holds the top
chip.AnchorPoint = Vector2.new(0.5, 1)
chip.Position = UDim2.new(0.5, 0, 1, -30)
chip.Size = UDim2.fromOffset(0, 58)
chip.AutomaticSize = Enum.AutomaticSize.X
chip.BackgroundColor3 = Color3.fromRGB(30, 22, 52)
chip.BackgroundTransparency = 0.05
chip.GroupTransparency = 1
chip.Visible = false
chip.Parent = chipGui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 16)
corner.Parent = chip
local outline = Instance.new("UIStroke")
outline.Thickness = 3.5
outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
outline.Parent = chip
local pad = Instance.new("UIPadding")
pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 20), UDim.new(0, 20)
pad.Parent = chip
local list = Instance.new("UIListLayout")
list.FillDirection = Enum.FillDirection.Horizontal
list.VerticalAlignment = Enum.VerticalAlignment.Center
list.HorizontalAlignment = Enum.HorizontalAlignment.Center
list.Padding = UDim.new(0, 16)
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Parent = chip
local chipScale = Instance.new("UIScale")
chipScale.Parent = chip

local function label(name: string, order: number, colour: Color3): (TextLabel, UIScale)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.LayoutOrder = order
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromOffset(0, 44)
	l.AutomaticSize = Enum.AutomaticSize.X
	l.FontFace = FONT
	l.TextSize = 30
	l.TextColor3 = colour
	l.Text = ""
	local st = Instance.new("UIStroke")
	st.Thickness = 3
	st.LineJoinMode = Enum.LineJoinMode.Round
	st.Parent = l
	local sc = Instance.new("UIScale")
	sc.Parent = l
	l.Parent = chip
	return l, sc
end
local statusLabel = label("Status", 1, LIME)
local timerLabel, timerScale = label("Timer", 2, GOLD)

----------------------------------------------------------------------------------------------------
-- The pad bar and the pad hold (Agent A, 2026-12-11, record A-2026-12-11-pad-create-game; user: "il player deve essere
-- capace di uscire dal pad solo tramite un tasto exit e non tramite movimento, quindi lo blocchiamo dentro finche preme
-- una x"; mockups approved). The chip gets the crew icon, the heist chosen (pad attributes ModeMap / ModeDiff, in the
-- difficulty's colour) and, at its right end, a red X with LEAVE PAD over it. LobbyService holds every crew member on
-- the pad (player attribute PadHold): while it is set, walking and jumping are off (the PlayerModule's controls:
-- keyboard, gamepad, the touch thumbstick and jump button) and so is Reset (ResetGuard). The X, or the gamepad's B while
-- the pad's window is shut, asks the server to let the player off ("LeavePad"); the server puts them off the pad.
----------------------------------------------------------------------------------------------------
-- (A, 2026-12-11 evening; user: "la x e un po troppo piccola, rimuovi le altre info e metti un tasto exit centrato piu
-- grande", then on the mockups: "intendo solo quando ha solezionato la modalita e sta per essere teletrasportato via,
-- comunque un po piu piccolo") while held, the chip's info is hidden and one red EXIT button stands alone at the bottom
-- centre (the crew count and the countdown stay on the pad's sign; the countdown still ticks). The chip still shows on a
-- pad without a hold.
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig")) :: any
local SEP = Color3.fromRGB(91, 42, 149)

local iconId = (ReplicatedStorage:FindFirstChild("UiIcons") :: any) and ReplicatedStorage.UiIcons:GetAttribute("friends")
local crewIcon = Instance.new("ImageLabel")
crewIcon.Name = "Icon"
crewIcon.LayoutOrder = 0
crewIcon.BackgroundTransparency = 1
crewIcon.Size = UDim2.fromOffset(42, 42)
crewIcon.Image = if typeof(iconId) == "string" then iconId elseif typeof(iconId) == "number" then "rbxassetid://" .. iconId else ""
crewIcon.Visible = crewIcon.Image ~= ""
crewIcon.Parent = chip
local function separator(name: string, order: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.LayoutOrder = order
	f.BorderSizePixel = 0
	f.BackgroundColor3 = SEP
	f.Size = UDim2.fromOffset(4, 30)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 2)
	c.Parent = f
	f.Parent = chip
	return f
end
local sepMode = separator("SepMode", 2)
local modeLabel = label("Mode", 3, Color3.new(1, 1, 1))
modeLabel.Visible = false
local sepTimer = separator("SepTimer", 4)
timerLabel.LayoutOrder = 5
-- the EXIT button (300 x 90 design px, scaled with the chip: about 240 x 72 on a 720 px tall screen, 186 x 56 on a phone)
local exit = Instance.new("CanvasGroup")
exit.Name = "Exit"
exit.AnchorPoint = Vector2.new(0.5, 1)
exit.Position = UDim2.new(0.5, 0, 1, -24)
exit.Size = UDim2.fromOffset(314, 106)
exit.BackgroundTransparency = 1
exit.GroupTransparency = 1
exit.Visible = false
exit.Parent = chipGui
local exitScale = Instance.new("UIScale")
exitScale.Parent = exit
-- the kit's red button (FolkStudUI's colours: face #FF7A6A to #E3292B, lip #6E0B0B, black outline, top shine; no studs)
local xButton = Instance.new("TextButton")
xButton.Name = "Leave"
xButton.AnchorPoint = Vector2.new(0.5, 1)
xButton.Position = UDim2.new(0.5, 0, 1, -7)
xButton.Size = UDim2.fromOffset(300, 90)
xButton.AutoButtonColor = false
xButton.Text = ""
xButton.BackgroundColor3 = Color3.fromHex("6E0B0B")
xButton.Parent = exit
local padB = Instance.new("Frame") -- the gamepad's B (shown when the gamepad was used last)
do
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 16)
	c.Parent = xButton
	local st = Instance.new("UIStroke")
	st.Name = "Outline"
	st.Thickness = 5
	st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	st.Parent = xButton
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.BorderSizePixel = 0
	face.BackgroundColor3 = Color3.new(1, 1, 1)
	face.Size = UDim2.new(1, 0, 1, -8)
	face.Parent = xButton
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(0, 15)
	fc.Parent = face
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(Color3.fromHex("FF7A6A"), Color3.fromHex("E3292B"))
	g.Parent = face
	local shine = Instance.new("Frame")
	shine.Name = "Shine"
	shine.BorderSizePixel = 0
	shine.BackgroundColor3 = Color3.new(1, 1, 1)
	shine.BackgroundTransparency = 0.7
	shine.Position = UDim2.fromOffset(8, 5)
	shine.Size = UDim2.new(1, -16, 0.26, 0)
	shine.ZIndex = 1
	shine.Parent = face
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(0, 9)
	sc.Parent = shine
	local x = Instance.new("TextLabel")
	x.Name = "Label"
	x.BackgroundTransparency = 1
	x.Size = UDim2.fromScale(1, 1)
	x.FontFace = FONT
	x.TextSize = 68
	x.TextColor3 = Color3.new(1, 1, 1)
	x.Text = "EXIT"
	x.ZIndex = 2
	x.Parent = face
	local xs = Instance.new("UIStroke")
	xs.Thickness = 4
	xs.LineJoinMode = Enum.LineJoinMode.Round
	xs.Parent = x
	padB.Name = "PadB"
	padB.AnchorPoint = Vector2.new(0, 0.5)
	padB.Position = UDim2.new(0, 16, 0.5, 0)
	padB.Size = UDim2.fromOffset(40, 40)
	padB.BackgroundColor3 = Color3.fromRGB(30, 22, 52)
	padB.ZIndex = 2
	padB.Visible = false
	padB.Parent = face
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0.5, 0)
	bc.Parent = padB
	local bs = Instance.new("UIStroke")
	bs.Thickness = 3
	bs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bs.Parent = padB
	local b = Instance.new("TextLabel")
	b.BackgroundTransparency = 1
	b.Size = UDim2.fromScale(1, 1)
	b.FontFace = FONT
	b.TextSize = 26
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = "B"
	b.ZIndex = 3
	b.Parent = padB
end
local xPop = Instance.new("UIScale")
xPop.Parent = xButton

local function lobbyRemote(): RemoteEvent?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local r = remotes and remotes:FindFirstChild("Lobby")
	return if r and r:IsA("RemoteEvent") then r else nil
end
local leaveAt = -math.huge
local function leave()
	local r = lobbyRemote()
	if not r or player:GetAttribute("PadHold") == nil or os.clock() - leaveAt < 0.6 then
		return
	end
	leaveAt = os.clock()
	r:FireServer("LeavePad")
	Feedback.tag("YOU LEFT THE PAD", Feedback.Colors.Grey)
end
xButton.Activated:Connect(leave)
xButton.MouseButton1Down:Connect(function()
	TweenService:Create(xPop, TweenInfo.new(0.08, Enum.EasingStyle.Quad), { Scale = 0.9 }):Play()
end)
xButton.MouseButton1Up:Connect(function()
	TweenService:Create(xPop, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end)
xButton.MouseLeave:Connect(function()
	xPop.Scale = 1
end)
-- the EXIT follows the chip's scale (and its pop when it shows)
local function placeExit()
	exitScale.Scale = chipScale.Scale
end
chip:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeExit)
chipScale:GetPropertyChangedSignal("Scale"):Connect(placeExit)
chip:GetPropertyChangedSignal("GroupTransparency"):Connect(function()
	exit.GroupTransparency = chip.GroupTransparency
end)

-- walking and jumping off while held (only what this script switched off is switched back on). The PlayerModule's
-- switch: since 2026 it is StarterPlayer.PlayerModule, whose API table's ControlModule.Enabled the module reads every
-- frame (its ControlModule:Disable() is deprecated and does nothing); an older place has PlayerScripts.PlayerModule
-- with GetControls():Disable().
local controls: { set: (boolean) -> () }? = nil
local function getControls(): { set: (boolean) -> () }?
	if controls then
		return controls
	end
	local ok, res = pcall(function(): any
		local pm = game:GetService("StarterPlayer"):FindFirstChild("PlayerModule")
		if pm and pm:IsA("ModuleScript") then
			local api = require(pm) :: any
			if type(api) == "table" and type(api.ControlModule) == "table" then
				return { set = function(on: boolean) api.ControlModule.Enabled = on end }
			end
		end
		local scripts = player:FindFirstChild("PlayerScripts")
		local old = scripts and scripts:FindFirstChild("PlayerModule")
		if old and old:IsA("ModuleScript") then
			local c = (require(old) :: any):GetControls()
			return { set = function(on: boolean) if on then c:Enable() else c:Disable() end end }
		end
		return nil
	end)
	controls = if ok and res then res else nil
	return controls
end
-- (A, 2026-12-18, record A-2026-12-18-pad-camera-blur; user: the player may move inside the pad but not walk off it)
-- walking and jumping stay on while held: StarterPlayerScripts/PadView's walls keep the character on the pad. Live for
-- everybody since 2026-12-20 (user; it was behind ReleaseFlags.Update1). false = the old frozen hold (keep it equal to
-- LobbyService's PAD_WALK and PadView's PAD_VIEW_LIVE).
local PAD_WALK = true
local holding = false
local function setHold(on: boolean)
	if on == holding then
		return
	end
	local c = getControls()
	if not c then
		return -- (tried again on the next tick)
	end
	holding = on
	if not PAD_WALK then
		c.set(not on)
	end
	if on then
		ContextActionService:BindActionAtPriority("WH_PadLeave", function(_, state)
			local plan = player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("WH_LobbyHeist")
			if plan and plan:IsA("ScreenGui") and plan.Enabled then
				return Enum.ContextActionResult.Pass -- (the window's own X)
			end
			if state == Enum.UserInputState.Begin then
				leave()
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.ButtonB)
	else
		ContextActionService:UnbindAction("WH_PadLeave")
	end
end
local function gamepadLast(): boolean
	local t = UserInputService:GetLastInputType()
	return t.Name:sub(1, 7) == "Gamepad"
end

local function baseScale(): number
	local cam = workspace.CurrentCamera
	return math.clamp((if cam then cam.ViewportSize.Y else 800) / 900, 0.62, 1.1)
end

local shown, wasOver, lastSecond = false, false, -1
local function popChip(k: number)
	if Feedback.reduced() then
		chipScale.Scale = k
		return
	end
	chipScale.Scale = k * 0.82
	TweenService:Create(chipScale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = k }):Play()
end
local hiddenAt = 0
local function hideChip()
	if not shown then
		-- (A, 2026-12-22, record A-2026-12-22-pad-exit-button) the kit's window cover (FolkStudUI coverUpdate, ReviveClient
		-- coverRelease) shows again what it hid when a window closes, also after this had hidden it: the EXIT then stayed on
		-- screen for the whole heist. Hidden stays hidden (the fade out below takes 0.21 s)
		if (chip.Visible or exit.Visible) and os.clock() - hiddenAt > 0.25 then
			chip.Visible = false
			exit.Visible = false
		end
		return
	end
	shown = false
	hiddenAt = os.clock()
	lastSecond = -1
	TweenService:Create(chip, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { GroupTransparency = 1 }):Play()
	task.delay(0.21, function()
		if not shown then
			chip.Visible = false
			exit.Visible = false
		end
	end)
	if player:GetAttribute("InLobby") == true then
		Feedback.play("Close") -- (stepped off the pad)
	end
end

local chipAcc = 0
RunService.Heartbeat:Connect(function(dt)
	chipAcc += dt
	if chipAcc < 0.1 then
		return
	end
	chipAcc = 0
	-- (A, 2026-12-11) the pad hold: on while the server holds this player (kept through the departure's cover)
	local held = player:GetAttribute("PadHold") ~= nil
	setHold(held)
	local name, slot = player:GetAttribute("PadName"), player:GetAttribute("PadSlot")
	local folder = if typeof(name) == "string" then pads:FindFirstChild(name) else nil
	local part = folder and folder:FindFirstChild("Pad")
	-- (InMenu stays true in the lobby: InLobby, no cutscene, and the walking camera; the main menu's camera is
	-- Scriptable, so the chip never shows over the menu board)
	local cam = workspace.CurrentCamera
	local on = part ~= nil and typeof(slot) == "number" and player:GetAttribute("InLobby") == true
		and player:GetAttribute("InCutscene") ~= true and cam ~= nil and cam.CameraType == Enum.CameraType.Custom
	if not on or not part then
		hideChip()
		return
	end
	local cap = part:GetAttribute("Capacity")
	cap = if typeof(cap) == "number" then cap else 4
	local count = part:GetAttribute("Count")
	count = if typeof(count) == "number" then count else 0
	local endsAt = part:GetAttribute("EndsAt")
	local over = (slot :: number) > cap
	if over then
		statusLabel.Text = "PAD FULL: NOT IN THIS CREW"
		statusLabel.TextColor3 = RED
	else
		statusLabel.Text = string.format("YOU'RE IN  %d/%d", math.min(count, cap), cap)
		statusLabel.TextColor3 = LIME
	end
	local left = if typeof(endsAt) == "number" and endsAt > 0 then math.ceil(endsAt - workspace:GetServerTimeNow()) else -1
	if left > 0 and not over then
		timerLabel.Visible = true
		timerLabel.Text = "GO IN " .. left
		timerLabel.TextColor3 = if left <= 3 then HOT else GOLD
	elseif left < 0 and not over then
		timerLabel.Visible = true
		timerLabel.Text = if slot == 1 then "PICK THE HEIST" else "THE LEADER IS CHOOSING"
		timerLabel.TextColor3 = Color3.new(1, 1, 1)
	else
		timerLabel.Visible = false
	end
	-- (A, 2026-12-11) the heist chosen, and the X while held
	local md, mm = part:GetAttribute("ModeDiff"), part:GetAttribute("ModeMap")
	local d = if typeof(md) == "string" and md ~= "" then DifficultyConfig.ById[md] else nil
	if d and not over then
		local m = if typeof(mm) == "string" then DifficultyConfig.MapById[mm] else nil
		modeLabel.Text = (if m then m.Name else "CASINO") .. " · " .. d.Name
		modeLabel.TextColor3 = d.Color
		modeLabel.Visible = true
	else
		modeLabel.Visible = false
	end
	sepMode.Visible = modeLabel.Visible
	sepTimer.Visible = timerLabel.Visible
	-- (A, 2026-12-11 evening) held: the EXIT alone (hidden once the countdown is over: the crew is leaving)
	exit.Visible = held and not (typeof(endsAt) == "number" and endsAt > 0 and left <= 0)
	padB.Visible = gamepadLast()
	chip.Visible = not held
	local k = baseScale()
	if not shown then
		shown = true
		chip.Visible = not held
		TweenService:Create(chip, TweenInfo.new(0.18, Enum.EasingStyle.Quad), { GroupTransparency = 0 }):Play()
		popChip(k)
		wasOver = over
		if over then
			Feedback.refuse()
		else
			Feedback.play("Good")
		end
	elseif over ~= wasOver then
		wasOver = over
		popChip(k)
		if over then
			Feedback.refuse()
		else
			Feedback.play("Good")
		end
	else
		chipScale.Scale = if chipScale.Scale < k * 0.8 then k else chipScale.Scale
	end
	-- the countdown ticks: one pop and one tick a second
	if left > 0 and not over and left ~= lastSecond then
		lastSecond = left
		Feedback.playId(TICK, if left <= 3 then 0.5 else 0.3, if left <= 3 then 1.15 else 1)
		if not Feedback.reduced() then
			timerScale.Scale = if left <= 3 then 1.3 else 1.15
			TweenService:Create(timerScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	elseif left <= 0 then
		if lastSecond == 1 and not over and typeof(endsAt) == "number" and endsAt > 0 then -- (not a cancelled countdown)
			-- GO: the crew departs (Agent A, 2026-11-22): a whoosh (Pro Sound Effects, the intro's swing whoosh)
			Feedback.playId("rbxassetid://9120972444", 0.4, 1.0, 0.02)
		end
		lastSecond = -1
	end
end)
