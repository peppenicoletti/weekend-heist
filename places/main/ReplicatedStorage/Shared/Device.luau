--!strict
-- Device (Agent A, 2026-11-19, record A-2026-11-19-one-tool-slot-all-devices; vault note "Weekend Heist - Devices and
-- Controls"): one place for what the player plays on and with. User 2026-11-19: "full support for all devices ... scale
-- all the ui and commands to make it device friendly ... binds and instructions too".
--   * Device.kind(): the screen family, "phone" | "tablet" | "desktop" | "tv". Device.input(): what the player uses right
--     now, "touch" | "gamepad" | "keyboard" (UserInputService.PreferredInput). Device.Changed fires when either or the
--     view's size changes.
--   * Scale rules for every screen: Device.hudScale() (regions designed on a 1080-high screen) and
--     Device.windowScale(needW, needH) (windows that must fit whole).
--   * The controls: Device.Binds (keys and buttons of each action: the scripts that own an action read them here),
--     Device.keyName(action) (the word to show, "E" / "RT" / "" on touch), Device.glyph(action) (the controller button's
--     image, "" otherwise), Device.sentence(texts) (picks a text's touch / gamepad wording).
--   * The action bus: Device.fire(action, down) / Device.on(action, fn). On-screen buttons (the touch pad, the HUD's
--     slots) fire; the script that owns the action listens, beside its own key handling.
--   * Studio only: ReplicatedStorage attributes DevDevice ("phone" | "tablet" | "desktop" | "tv") and DevInput ("touch" |
--     "gamepad" | "keyboard") force a kind and an input, to look at a layout without the device.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Device = {}

export type Kind = "phone" | "tablet" | "desktop" | "tv"
export type Input = "touch" | "gamepad" | "keyboard"

local IS_STUDIO = RunService:IsStudio()
-- a touch screen whose short side is under this is a phone (375-430 px in landscape; the smallest tablets are 600+)
Device.PHONE_SHORT_SIDE = 520

local changed = Instance.new("BindableEvent")
Device.Changed = changed.Event

function Device.viewport(): Vector2
	local cam = workspace.CurrentCamera
	return if cam then cam.ViewportSize else Vector2.new(1920, 1080)
end

local function forced(name: string): string?
	if not IS_STUDIO then
		return nil
	end
	local v = ReplicatedStorage:GetAttribute(name)
	return if typeof(v) == "string" and v ~= "" then v else nil
end

function Device.kind(): Kind
	local f = forced("DevDevice")
	if f == "phone" or f == "tablet" or f == "desktop" or f == "tv" then
		return f :: Kind
	end
	local v = Device.viewport()
	local short = math.min(v.X, v.Y)
	local okD, display = pcall(function()
		return (GuiService :: any).ViewportDisplaySize
	end)
	if okD and display == Enum.DisplaySize.Large then
		return "tv"
	end
	-- A small display (Roblox's own word for phones, tablets and handhelds) or a screen with touch and no mouse is a
	-- phone or a tablet, by its short side. A touch laptop has a mouse and a medium display: it stays a desktop.
	-- (Studio's device emulator keeps the mouse and keyboard, so touch-and-no-mouse alone missed it: 2026-11-19.)
	local small = okD and display == Enum.DisplaySize.Small
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	-- (an emulated iPad reports a medium display and a mouse: the touch in use tells it apart from a desktop)
	if small or touchOnly or Device.input() == "touch" then
		return if short < Device.PHONE_SHORT_SIDE then "phone" else "tablet"
	end
	return "desktop"
end

function Device.input(): Input
	local f = forced("DevInput")
	if f == "touch" or f == "gamepad" or f == "keyboard" then
		return f :: Input
	end
	local ok, pref = pcall(function()
		return (UserInputService :: any).PreferredInput
	end)
	if ok and typeof(pref) == "EnumItem" then
		if pref.Name == "Touch" then
			return "touch"
		elseif pref.Name == "Gamepad" or pref.Name == "MicroGamepad" then
			return "gamepad"
		end
		return "keyboard"
	end
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "touch"
	elseif last.Name:sub(1, 7) == "Gamepad" then
		return "gamepad"
	end
	return if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then "touch" else "keyboard"
end

-- small screens (a phone, or a window as small as one) get the compact arrangements
function Device.compact(): boolean
	return Device.kind() == "phone" or Device.viewport().Y < 520
end

----------------------------------------------------------------------------------------------------
-- Scale
----------------------------------------------------------------------------------------------------
-- HUD regions are designed on a 1080-high screen. Phones would draw them at 0.35, so they have a floor (taps stay 44 px
-- and text 12 px); a TV is watched from the sofa, so it grows a little; nothing grows past its cap.
function Device.hudScale(): number
	local v = Device.viewport()
	local kind = Device.kind()
	if kind == "tv" then
		return math.clamp(v.Y / 1080 * 1.2, 0.8, 1.3)
	elseif kind == "phone" then
		return math.clamp(v.Y / 640, 0.58, 0.7)
	elseif kind == "tablet" then
		return math.clamp(v.Y / 1080, 0.7, 1)
	end
	return math.clamp(v.Y / 1080, 0.6, 1)
end

-- a window that needs needW x needH design pixels and must fit whole
function Device.windowScale(needW: number, needH: number): number
	local v = Device.viewport()
	local kind = Device.kind()
	local cap = if kind == "tv" then 1.2 else 1
	local side = if Device.compact() then 8 else 16
	return math.max(0.2, math.min(cap, v.Y / needH, (v.X - side) / needW))
end

-- the free part of Roblox's top bar (its buttons sit left of X.Min) and its height
function Device.topbar(): Rect
	local ok, r = pcall(function()
		return GuiService.TopbarInset
	end)
	return if ok and typeof(r) == "Rect" then r else Rect.new(0, 0, Device.viewport().X, 58)
end

----------------------------------------------------------------------------------------------------
-- Controls
----------------------------------------------------------------------------------------------------
export type Bind = { keys: { Enum.KeyCode }, pad: { Enum.KeyCode }, mouse: boolean?, touch: string? }
local K = Enum.KeyCode
-- every action's keys (keyboard) and buttons (gamepad); mouse = the left button too; touch = the word on its button
Device.Binds = {
	Use = { keys = { K.E }, pad = { K.ButtonR2 }, mouse = true, touch = "TAP" }, -- grab cash / use the tool / attack
	-- gamepad: the bumpers for the two slots and Y for the upgrades (their pictures read at badge size; a D-pad's
	-- direction does not: measured 2026-11-19), the D-pad as a second way
	Slot1 = { keys = { K.One, K.KeypadOne }, pad = { K.ButtonL1, K.DPadLeft } }, -- the tool in hand (the weapon goes away)
	Slot2 = { keys = { K.Two, K.KeypadTwo }, pad = { K.ButtonR1, K.DPadRight } }, -- the weapon in hand, or away again
	-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) the MAX TOOL slot when the weapon slot is there too
	-- (StarterPlayerScripts/MaxToolClient; without a weapon the MAX TOOL slot takes Slot2)
	Slot3 = { keys = { K.Three, K.KeypadThree }, pad = { K.ButtonL2 } },
	-- (A, 2026-12-13, record A-2026-12-13-throwable-slot) the MAX TOOL slot when the weapon and the PIGGY POP slots are both
	-- there (StarterPlayerScripts/MaxToolClient, PiggyPopClient); no gamepad button
	Slot4 = { keys = { K.Four, K.KeypadFour }, pad = {} },
	Reload = { keys = { K.R }, pad = { K.ButtonB } },
	Upgrades = { keys = { K.Q, K.U }, pad = { K.ButtonY, K.DPadUp } }, -- Q (B, 2026-11-21; user: "gli upgrade si aprano con q"; was B)
	Settings = { keys = { K.P }, pad = { K.DPadDown } }, -- P (user 2026-11-21: "aggiungi bind a shop e impostazioni")
	Shop = { keys = { K.G }, pad = {} }, -- the Robux shop: the heist's SHOP tile (user 2026-11-21)
	Mouse = { keys = { K.V }, pad = {} }, -- frees the cursor in first person (keyboard and mouse only)
	-- the pass card's purchase (A, 2026-11-24; was H, user then: "copia anche il bind di R"; R by context: with the weapon
	-- out R reloads (Reload above), otherwise it opens the pass: PassAdvisor checks WeaponOut)
	PassCard = { keys = { K.R }, pad = {} },
	Interact = { keys = { K.E }, pad = { K.ButtonX } }, -- ProximityPrompts (their own defaults)
	Skip = { keys = { K.Space }, pad = { K.ButtonB } }, -- cutscenes
	Back = { keys = { K.Escape }, pad = { K.ButtonB } }, -- closes the open window
} :: { [string]: Bind }

local lookup: { [string]: { [Enum.KeyCode]: boolean } } = {}
for action, bind in Device.Binds do
	local set = {}
	for _, k in bind.keys do
		set[k] = true
	end
	for _, k in bind.pad do
		set[k] = true
	end
	lookup[action] = set
end
-- does this input press the action (a key, a gamepad button, or the left mouse button where the bind takes it)?
function Device.is(action: string, input: InputObject): boolean
	local set = lookup[action]
	if not set then
		return false
	end
	if set[input.KeyCode] then
		return true
	end
	local bind = Device.Binds[action]
	return bind.mouse == true and input.UserInputType == Enum.UserInputType.MouseButton1
end
function Device.isKey(action: string, key: Enum.KeyCode): boolean
	local set = lookup[action]
	return set ~= nil and set[key] == true
end

local KEY_WORD: { [Enum.KeyCode]: string } = {
	[K.One] = "1", [K.Two] = "2", [K.Three] = "3", [K.Four] = "4", [K.Space] = "SPACE", [K.Escape] = "ESC",
}
-- a PlayStation pad names its buttons differently
local function playstation(): boolean
	local ok, s = pcall(function()
		return UserInputService:GetStringForKeyCode(K.ButtonA)
	end)
	return ok and s == "ButtonCross"
end
local PAD_XBOX: { [Enum.KeyCode]: string } = {
	[K.ButtonA] = "A", [K.ButtonB] = "B", [K.ButtonX] = "X", [K.ButtonY] = "Y",
	[K.ButtonR2] = "RT", [K.ButtonL2] = "LT", [K.ButtonR1] = "RB", [K.ButtonL1] = "LB",
	[K.DPadUp] = "D-PAD UP", [K.DPadDown] = "D-PAD DOWN", [K.DPadLeft] = "D-PAD LEFT", [K.DPadRight] = "D-PAD RIGHT",
}
local PAD_PS: { [Enum.KeyCode]: string } = {
	[K.ButtonA] = "CROSS", [K.ButtonB] = "CIRCLE", [K.ButtonX] = "SQUARE", [K.ButtonY] = "TRIANGLE",
	[K.ButtonR2] = "R2", [K.ButtonL2] = "L2", [K.ButtonR1] = "R1", [K.ButtonL1] = "L1",
}
-- the word for an action's control on the input in use: "E", "RT", and on touch the bind's own word or ""
function Device.keyName(action: string): string
	local bind = Device.Binds[action]
	if not bind then
		return ""
	end
	local input = Device.input()
	if input == "touch" then
		return bind.touch or ""
	elseif input == "gamepad" then
		local key = bind.pad[1]
		if not key then
			return ""
		end
		return (if playstation() then PAD_PS[key] else nil) or PAD_XBOX[key] or key.Name
	end
	local key = bind.keys[1]
	if not key then
		return if bind.mouse then "CLICK" else ""
	end
	return KEY_WORD[key] or key.Name:upper()
end
-- the controller button's picture for an action ("" when the player is not on a gamepad, or it has none)
function Device.glyph(action: string): string
	local bind = Device.Binds[action]
	if not bind or Device.input() ~= "gamepad" or not bind.pad[1] then
		return ""
	end
	local ok, image = pcall(function()
		return UserInputService:GetImageForKeyCode(bind.pad[1])
	end)
	return if ok and typeof(image) == "string" then image else ""
end
-- picks a sentence's wording for the input in use: texts = { key = "...", touch = "...", pad = "..." }; "%s" in it is
-- replaced by the action's control name
function Device.sentence(texts: { key: string, touch: string?, pad: string? }, action: string?): string
	local input = Device.input()
	local s = if input == "touch" then texts.touch or texts.key elseif input == "gamepad" then texts.pad or texts.key else texts.key
	if action and string.find(s, "%s", 1, true) then
		s = string.format(s, Device.keyName(action))
	end
	return s
end

-- a key badge: the key's letter on a keyboard, the button's picture on a gamepad (an ImageLabel "Glyph" added on first
-- use), hidden on touch. `frame` is a small plate with a TextLabel "Text", or the TextLabel itself.
function Device.badge(frame: GuiObject, action: string)
	local input = Device.input()
	local own = frame:IsA("TextLabel")
	local label = if own then frame else frame:FindFirstChild("Text")
	local glyph = frame:FindFirstChild("Glyph")
	local image = Device.glyph(action)
	local showGlyph = input == "gamepad" and image ~= ""
	if showGlyph and not glyph then
		local g = Instance.new("ImageLabel")
		g.Name = "Glyph"
		g.BackgroundTransparency = 1
		g.AnchorPoint = Vector2.new(0.5, 0.5)
		g.Position = UDim2.fromScale(0.5, 0.5)
		g.Size = UDim2.fromScale(1.6, 1.6)
		g.ScaleType = Enum.ScaleType.Fit
		g.ZIndex = frame.ZIndex + 2
		g.Parent = frame
		glyph = g
	end
	if glyph and glyph:IsA("ImageLabel") then
		glyph.Image = image
		glyph.Visible = showGlyph
	end
	local word = if showGlyph then "" else Device.keyName(action)
	if label and label:IsA("TextLabel") then
		label.Text = word
		if not own then
			label.Visible = not showGlyph
		end
	end
	if not own then
		-- the plate behind the letter goes with a picture
		if frame:GetAttribute("BadgeBack") == nil then
			frame:SetAttribute("BadgeBack", frame.BackgroundTransparency)
		end
		local back = frame:GetAttribute("BadgeBack")
		frame.BackgroundTransparency = if showGlyph then 1 elseif typeof(back) == "number" then back else 0
		local st = frame:FindFirstChildOfClass("UIStroke")
		if st then
			st.Enabled = not showGlyph
		end
	end
	frame.Visible = showGlyph or (input == "keyboard" and word ~= "")
end

----------------------------------------------------------------------------------------------------
-- The action bus
----------------------------------------------------------------------------------------------------
local listeners: { [string]: { (boolean) -> () } } = {}
function Device.on(action: string, fn: (boolean) -> ())
	local list = listeners[action]
	if not list then
		list = {}
		listeners[action] = list
	end
	table.insert(list, fn)
end
function Device.fire(action: string, down: boolean)
	local list = listeners[action]
	if list then
		for _, fn in list do
			task.spawn(fn, down)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Changes
----------------------------------------------------------------------------------------------------
if RunService:IsClient() then
	local queued = false
	local lastKey = ""
	local function check()
		queued = false
		local v = Device.viewport()
		local key = Device.kind() .. "|" .. Device.input() .. "|" .. math.floor(v.X) .. "x" .. math.floor(v.Y)
		if key ~= lastKey then
			lastKey = key
			changed:Fire()
		end
	end
	local function queue()
		if not queued then
			queued = true
			task.defer(check)
		end
	end
	local camConn: RBXScriptConnection? = nil
	local function watchCamera()
		if camConn then
			camConn:Disconnect()
		end
		local cam = workspace.CurrentCamera
		if cam then
			camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(queue)
		end
		queue()
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
	watchCamera()
	pcall(function()
		(UserInputService :: any):GetPropertyChangedSignal("PreferredInput"):Connect(queue)
	end)
	pcall(function()
		(GuiService :: any):GetPropertyChangedSignal("ViewportDisplaySize"):Connect(queue)
	end)
	UserInputService.LastInputTypeChanged:Connect(queue)
	UserInputService.GamepadConnected:Connect(queue)
	UserInputService.GamepadDisconnected:Connect(queue)
	ReplicatedStorage:GetAttributeChangedSignal("DevDevice"):Connect(queue)
	ReplicatedStorage:GetAttributeChangedSignal("DevInput"):Connect(queue)
end

return Device
