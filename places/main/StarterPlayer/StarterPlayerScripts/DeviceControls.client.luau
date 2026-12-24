--!strict
-- DeviceControls (Agent A, 2026-11-19, record A-2026-11-19-one-tool-slot-all-devices; vault note "Weekend Heist - Devices
-- and Controls"): the on-screen action buttons for phones and tablets, and the gamepad's selection frame. User 2026-11-19: "add action buttons": a big
-- button at the right thumb to grab or use the tool (held to keep grabbing), FIRE and RELOAD when the gun is out;
-- tapping the cash still works and the two slots are tappable (ToolController, WeaponController).
--   * The pad (PlayerGui.WH_TouchPad, FolkStudUI.touchPad) shows while the player uses touch (Shared/Device.input()), is in
--     the game and has no window open. It sits by Roblox's own jump button (found in PlayerGui.TouchGui; without it, at
--     that button's usual place).
--   * The buttons fire Device's actions "Use" (down and up) and "Reload"; MountainGrab, ToolController and
--     WeaponController listen and do what their keys do. Nothing here decides anything about the game.
--   * (Agent A, 2026-11-23, user: "rimuovi il tasto grab da telefono, basta che il player clicca sullo schermo per prendere
--     soldi e magari lo trasformi in un tasto toggle per le aspira polveri") the big button shows only for a weapon (FIRE,
--     held) and for a vacuum (a stream tool: VACUUM / STOP, an on-off toggle). The Hand and the other tools are used by
--     tapping the screen (MountainGrab / ToolController TouchTapInWorld).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) -- (Agent A, 2026-11-22, feedback cues)
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Device = require(Shared:WaitForChild("Device"))
local LoopConfig = require(Shared:WaitForChild("LoopConfig"))
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
local WeaponConfig = require(Shared:WaitForChild("Weapons"):WaitForChild("WeaponConfig"))
local M = require(ReplicatedStorage:WaitForChild("FolkStudUI"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local icons = ReplicatedStorage:WaitForChild("UiIcons")
local HAND = LoopConfig.Upgrades.DefaultTool

local handIcon = icons:GetAttribute("handTool")
local pad = M.touchPad(playerGui, { icon = if typeof(handIcon) == "string" then handIcon else nil })
local useHolder = pad:WaitForChild("Use") :: Frame
local reloadHolder = pad:WaitForChild("Reload") :: Frame
local useButton = useHolder:WaitForChild("Button") :: TextButton
local reloadButton = reloadHolder:WaitForChild("Button") :: TextButton
local useLabel = useButton:WaitForChild("Label") :: TextLabel
local useIcon = useButton:FindFirstChild("Icon") :: Frame?
local useFit = useHolder:WaitForChild("Fit") :: UIScale
local reloadFit = reloadHolder:WaitForChild("Fit") :: UIScale

-- sizes in pixels: the big button a little larger than Roblox's jump button, never under a 44 px tap
local USE_DESIGN, RELOAD_DESIGN = 150, 104
local GAP = 12

local function inPlay(): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InMenu") ~= true
		and player:GetAttribute("InCutscene") ~= true and player:GetAttribute("Eliminated") ~= true
end
-- a window over the game (upgrades, settings, a results screen)
local function windowOpen(): boolean
	-- (B, 2026-12-01, mobile UI audit R1 / E3) the revive card and the game-over / victory screens cover the pad (ReviveClient sets
	-- ReviveCard, ResultsPanel sets ResultsOpen; local attributes): no FIRE / RELOAD button over GIVE UP or RETURN TO LOBBY
	if player:GetAttribute("ReviveCard") == true or player:GetAttribute("ResultsOpen") == true then
		return true
	end
	for _, g in playerGui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then
			local kind = g:GetAttribute("FolkStud")
			if (typeof(kind) == "string" and kind ~= "hud" and kind ~= "heist") or g.Name == "WH_GameSettings" or g.Name == "WH_Results" then
				return true
			end
		end
	end
	return false
end

-- ===== holding =====
local function setPop(button: TextButton, scale: number, time: number)
	local pop = button:FindFirstChild("Pop")
	if pop and pop:IsA("UIScale") then
		TweenService:Create(pop, TweenInfo.new(time, Enum.EasingStyle.Quad), { Scale = scale }):Play()
	end
end
local releases: { () -> () } = {}
-- the vacuum toggle (2026-11-23): "Use" stays down from one press to the next
local vacuumOn = false
local vacuumAt = 0 -- when the pad last turned it on
local lastLook = ""
local function weaponOut(): boolean
	return player:GetAttribute("WeaponOut") == true
end
local function vacuumMode(): boolean
	local tool = player:GetAttribute("Tool")
	local def = if typeof(tool) == "string" then ToolConfig.ById[tool] else nil
	return def ~= nil and def.Mode == "Stream" and not weaponOut()
end
local function setVacuum(on: boolean)
	if vacuumOn == on then
		return
	end
	vacuumOn = on
	if on then
		vacuumAt = os.clock()
	end
	Device.fire("Use", on)
	lastLook = "" -- (repaint: VACUUM / STOP)
end
-- the stream as the server runs it (ToolStream), so a tap on the screen that starts or stops the vacuum shows here too
local function streaming(): boolean
	return vacuumOn or player:GetAttribute("ToolStream") == true
end
-- held = true: the action is down while the finger is, wherever it lifts; false: one press
local function bind(button: TextButton, action: string, held: boolean)
	local active: InputObject? = nil
	local function up()
		if active then
			active = nil
			setPop(button, 1, 0.12)
			if held and not (action == "Use" and vacuumMode()) then
				Device.fire(action, false)
			end
		end
	end
	table.insert(releases, up)
	button.InputBegan:Connect(function(input)
		if active or (input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1) then
			return
		end
		active = input
		setPop(button, 0.9, 0.06)
		if action == "Use" and vacuumMode() then
			Feedback.play("Click")
			-- a toggle: the finger lifting changes nothing. A stream a tap on the screen started is stopped here too.
			local on = not streaming()
			vacuumOn = not on
			setVacuum(on)
			local conn: RBXScriptConnection? = nil
			conn = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
				local st = input.UserInputState
				if st == Enum.UserInputState.End or st == Enum.UserInputState.Cancel then
					if conn then
						conn:Disconnect()
					end
					if active == input then
						up()
					end
				end
			end)
			return
		end
		if action == "Reload" then
			Feedback.play("Click") -- (Agent A, 2026-11-22: RELOAD was silent)
		end
		Device.fire(action, true)
		local conn: RBXScriptConnection? = nil
		conn = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
			local st = input.UserInputState
			if st == Enum.UserInputState.End or st == Enum.UserInputState.Cancel then
				if conn then
					conn:Disconnect()
				end
				if active == input then
					up()
				end
			end
		end)
	end)
	-- a mouse button let go anywhere (a touch-screen laptop, Studio)
	button.InputEnded:Connect(function(input)
		if active == input then
			up()
		end
	end)
end
bind(useButton, "Use", true)
bind(reloadButton, "Reload", false)
local function releaseAll()
	for _, up in releases do
		up()
	end
	setVacuum(false)
end

-- ===== looks: what the big button does now =====
local function paint(button: TextButton, pal: { Color3 })
	local face = button:FindFirstChild("Face")
	local grad = face and face:FindFirstChildOfClass("UIGradient")
	if grad then
		grad.Color = ColorSequence.new(pal[1], pal[2])
	end
	button.BackgroundColor3 = pal[3]
end
local function refreshLook()
	local out = player:GetAttribute("WeaponOut") == true
	local tool = player:GetAttribute("Tool")
	local ammo = player:GetAttribute("WeaponAmmo")
	local weapon = player:GetAttribute("Weapon")
	local def = if typeof(weapon) == "string" then (WeaponConfig.ById :: any)[weapon] else nil
	local attack = if def and def.Kind == "Melee" then "HIT" elseif def and def.Thrown then "THROW" else "FIRE"
	local word = if out then attack elseif vacuumMode() and streaming() then "STOP" elseif vacuumMode() then "VACUUM" elseif typeof(tool) == "string" and tool ~= HAND then "USE" else "GRAB"
	local reload = out and typeof(ammo) == "number" and ammo >= 0
	local look = word .. tostring(reload)
	if look ~= lastLook then
		lastLook = look
		useLabel.Text = word
		paint(useButton, if out then M.COLOR.red elseif vacuumMode() and streaming() then M.COLOR.lime else M.COLOR.hudShop)
		-- (2026-11-23) the vacuum toggle is a word only, like FIRE (there is no vacuum icon; the hand's would mislead)
		local wordOnly = out or vacuumMode()
		if useIcon then
			useIcon.Visible = not wordOnly
		end
		useLabel.Position = UDim2.fromOffset(USE_DESIGN / 2, if wordOnly then USE_DESIGN / 2 - 4 else USE_DESIGN * 0.76)
		useLabel.TextSize = if out then 34 elseif wordOnly then 28 else 24
	end
	return reload
end

-- ===== place and show =====
local function jumpRect(): (Vector2, number)
	-- Roblox's jump button, in this screen's own coordinates; without it, where it usually is
	local touchGui = playerGui:FindFirstChild("TouchGui")
	local jump = touchGui and touchGui:FindFirstChild("JumpButton", true)
	if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
		local centre = jump.AbsolutePosition + jump.AbsoluteSize / 2 - pad.AbsolutePosition
		return centre, jump.AbsoluteSize.X
	end
	local size = pad.AbsoluteSize
	local small = math.min(size.X, size.Y) <= 500
	local js = if small then 70 else 120
	if small then
		return Vector2.new(size.X - 95 + js / 2, size.Y - 90 + js / 2), js
	end
	return Vector2.new(size.X - 170 + js / 2, size.Y - 210 + js / 2), js
end

local shown = false
local function update()
	local show = Device.input() == "touch" and inPlay() and not windowOpen()
	if show ~= shown then
		shown = show
		pad.Enabled = show
		if not show then
			releaseAll()
		end
	end
	if not show then
		return
	end
	-- the vacuum is off once it is no longer the tool in hand (another tool, the weapon out)
	if vacuumOn and not vacuumMode() then
		setVacuum(false)
	end
	-- the stream ended without the pad (a tap on the screen stopped it, or the server let it go): the button turns back
	if vacuumOn and os.clock() - vacuumAt > 1 and player:GetAttribute("ToolStream") ~= true then
		vacuumOn = false
		lastLook = ""
	end
	local reload = refreshLook()
	local centre, js = jumpRect()
	local size = pad.AbsoluteSize
	local du = math.clamp(js * 1.25, 84, 150)
	local dr = math.clamp(js * 0.8, 54, 96)
	useFit.Scale = du / USE_DESIGN
	reloadFit.Scale = dr / RELOAD_DESIGN
	-- the big button left of the jump button, a little higher; RELOAD above the jump button
	local ux = centre.X - js / 2 - GAP - du / 2
	local uy = math.min(centre.Y - du * 0.12, size.Y - du / 2 - 10)
	useHolder.Position = UDim2.fromOffset(ux, uy)
	useHolder.Visible = weaponOut() or vacuumMode() -- (no GRAB / USE button: a tap on the screen does it)
	reloadHolder.Position = UDim2.fromOffset(math.min(centre.X + js * 0.05, size.X - dr / 2 - 8), centre.Y - js / 2 - GAP - dr / 2)
	reloadHolder.Visible = reload
end

-- ===== gamepad: the frame around the selected button (the kit's look: a thick cyan ring) =====
do
	local frame = Instance.new("Frame")
	frame.Name = "WH_Selection"
	frame.BackgroundTransparency = 1
	frame.Position = UDim2.fromOffset(-6, -6)
	frame.Size = UDim2.new(1, 12, 1, 12)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 18)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(0, 214, 255)
	stroke.Thickness = 5
	stroke.Parent = frame
	frame.Parent = playerGui;
	(playerGui :: any).SelectionImageObject = frame
end

local last = 0
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	if now - last > 0.1 then
		last = now
		update()
	end
end)
Device.Changed:Connect(update)
update()
