--!strict
-- TestHeistClient (Agent A, 2026-11-28, record A-2026-11-28-test-heist): the test heist's RESET button and the /testmode
-- replies in the chat (server: ServerScriptService/Systems/TestHeist, which checks the tester on every press itself).
--   * The button shows for a tester in a test heist (player attribute WH_TestTester) while in the heist (InGame). Top
--     centre, right of the quest strip. First press: "SURE?" for 3 s; a second press sends Remotes/TestHeist "Reset".
--     While the server builds (ReplicatedStorage WH_TestHeistBusy) it reads "RESETTING...". With the mouse locked in first
--     person, V (UNLOCK MOUSE) frees the cursor to press it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("TestHeist", math.huge) :: RemoteEvent -- (the server makes Remotes after the mountain)

remote.OnClientEvent:Connect(function(kind: unknown, text: unknown)
	if kind == "Msg" and typeof(text) == "string" then
		local channels = TextChatService:FindFirstChild("TextChannels")
		local sys = channels and channels:FindFirstChild("RBXSystem")
		if sys and sys:IsA("TextChannel") then
			sys:DisplaySystemMessage(text)
		end
	end
end)

local RED = Color3.fromRGB(255, 42, 42)
local YELLOW = Color3.fromRGB(255, 210, 31)
local GREY = Color3.fromRGB(150, 150, 160)
local FONT = Font.fromEnum(Enum.Font.FredokaOne) -- the kit's font (FolkStudUI)

local gui = Instance.new("ScreenGui")
gui.Name = "WH_TestHeist"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 40
gui.Enabled = false
local button = Instance.new("TextButton")
button.Name = "Reset"
button.AnchorPoint = Vector2.new(0.5, 0)
button.Position = UDim2.new(0.5, 235, 0, 14)
button.Size = UDim2.fromOffset(150, 46)
button.BackgroundColor3 = RED
button.BorderSizePixel = 0
button.AutoButtonColor = true
button.FontFace = FONT
button.Text = "RESET 60%"
button.TextSize = 22
button.TextColor3 = Color3.new(1, 1, 1)
button.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = button
local border = Instance.new("UIStroke")
border.Name = "Border"
border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
border.Thickness = 3
border.Color = Color3.new(0, 0, 0)
border.Parent = button
local textStroke = Instance.new("UIStroke")
textStroke.Name = "UIStroke"
textStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
textStroke.Thickness = 3.7
textStroke.LineJoinMode = Enum.LineJoinMode.Bevel
textStroke.Color = Color3.new(0, 0, 0)
textStroke.Parent = button
gui.Parent = player:WaitForChild("PlayerGui")

local armedUntil = 0
local function refresh()
	local busy = ReplicatedStorage:GetAttribute("WH_TestHeistBusy") == true
	gui.Enabled = player:GetAttribute("WH_TestTester") == true and player:GetAttribute("InGame") == true
	if busy then
		button.Text = "RESETTING..."
		button.BackgroundColor3 = GREY
	elseif os.clock() < armedUntil then
		button.Text = "SURE?"
		button.BackgroundColor3 = YELLOW
	else
		button.Text = "RESET 60%"
		button.BackgroundColor3 = RED
	end
end

button.Activated:Connect(function()
	if ReplicatedStorage:GetAttribute("WH_TestHeistBusy") == true then
		return
	end
	if os.clock() < armedUntil then
		armedUntil = 0
		remote:FireServer("Reset")
	else
		armedUntil = os.clock() + 3
		task.delay(3.05, refresh)
	end
	refresh()
end)
player:GetAttributeChangedSignal("WH_TestTester"):Connect(refresh)
player:GetAttributeChangedSignal("InGame"):Connect(refresh)
ReplicatedStorage:GetAttributeChangedSignal("WH_TestHeistBusy"):Connect(refresh)
refresh()

-- (A, 2026-11-28, record A-2026-11-28-dev-button; user: "in studio fai ancora un tasto chiamato dev che da tutti upgrade
-- tutti soldi e tutto spazio con un solo click ..., solo in playtest a kristo_fermici e pep_penicoletti") the DEV button:
-- Studio Play only, for the accounts the server marks WH_DevTester, in the heist. Top centre, left of the quest strip. One
-- press sends Remotes/TestHeist "Dev" (Systems/TestHeist checks Studio and the account again).
if game:GetService("RunService"):IsStudio() then
	local devGui = Instance.new("ScreenGui")
	devGui.Name = "WH_DevButton"
	devGui.ResetOnSpawn = false
	devGui.IgnoreGuiInset = true
	devGui.DisplayOrder = 40
	devGui.Enabled = false
	local devButton = Instance.new("TextButton")
	devButton.Name = "Dev"
	devButton.AnchorPoint = Vector2.new(0.5, 0)
	devButton.Position = UDim2.new(0.5, -215, 0, 14)
	devButton.Size = UDim2.fromOffset(110, 46)
	devButton.BackgroundColor3 = Color3.fromRGB(155, 48, 255)
	devButton.BorderSizePixel = 0
	devButton.AutoButtonColor = true
	devButton.FontFace = FONT
	devButton.Text = "DEV"
	devButton.TextSize = 24
	devButton.TextColor3 = Color3.new(1, 1, 1)
	devButton.Parent = devGui
	local devCorner = Instance.new("UICorner")
	devCorner.CornerRadius = UDim.new(0, 10)
	devCorner.Parent = devButton
	local devBorder = Instance.new("UIStroke")
	devBorder.Name = "Border"
	devBorder.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	devBorder.Thickness = 3
	devBorder.Color = Color3.new(0, 0, 0)
	devBorder.Parent = devButton
	local devText = Instance.new("UIStroke")
	devText.Name = "UIStroke"
	devText.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	devText.Thickness = 3.7
	devText.LineJoinMode = Enum.LineJoinMode.Bevel
	devText.Color = Color3.new(0, 0, 0)
	devText.Parent = devButton
	devGui.Parent = player:WaitForChild("PlayerGui")
	local function devRefresh()
		devGui.Enabled = player:GetAttribute("WH_DevTester") == true and player:GetAttribute("InGame") == true
	end
	devButton.Activated:Connect(function()
		remote:FireServer("Dev")
	end)
	player:GetAttributeChangedSignal("WH_DevTester"):Connect(devRefresh)
	player:GetAttributeChangedSignal("InGame"):Connect(devRefresh)
	devRefresh()
end
