--!strict
-- Grey-box HUD for the core loop. Reads replicated attributes only (no remotes):
--   ReplicatedStorage.LoopState: Total, Vault, Carried, InMachines, Burned, Completed
--   LocalPlayer: BagMoney, BagCapacity, BagLevel, Tokens, Notice, NoticeId
-- Also rewrites the upgrade kiosk prompt text locally so each player sees their own next cost.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))

local player = Players.LocalPlayer
local state = ReplicatedStorage:WaitForChild("LoopState")

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function attr(instance: Instance, name: string): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else 0
end

-- UI ------------------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "LoopHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false

local function makeLabel(parent: Instance, name: string, size: UDim2, position: UDim2, textSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = size
	label.Position = position
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.TextScaled = true
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = textSize
	constraint.Parent = label
	label.Parent = parent
	return label
end

-- Goal bar (top centre): Burned / Total.
local goal = Instance.new("Frame")
goal.Name = "Goal"
goal.AnchorPoint = Vector2.new(0.5, 0)
goal.Position = UDim2.new(0.5, 0, 0, 8)
goal.Size = UDim2.new(0.5, 0, 0, 70)
goal.BackgroundTransparency = 1
goal.Parent = gui
local goalSize = Instance.new("UISizeConstraint")
goalSize.MaxSize = Vector2.new(560, 70)
goalSize.MinSize = Vector2.new(260, 70)
goalSize.Parent = goal

local goalTitle = makeLabel(goal, "Title", UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 0, 0), 18)
goalTitle.Text = "BURNED"

local barBack = Instance.new("Frame")
barBack.Name = "Bar"
barBack.Position = UDim2.new(0, 0, 0, 22)
barBack.Size = UDim2.new(1, 0, 0, 22)
barBack.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
barBack.BorderSizePixel = 0
barBack.Parent = goal
Instance.new("UICorner").Parent = barBack

local barFill = Instance.new("Frame")
barFill.Name = "Fill"
barFill.Size = UDim2.new(0, 0, 1, 0)
barFill.BackgroundColor3 = Color3.fromRGB(255, 140, 40)
barFill.BorderSizePixel = 0
barFill.Parent = barBack
Instance.new("UICorner").Parent = barFill

local barText = makeLabel(barBack, "Value", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), 16)
barText.ZIndex = 2

local vaultText = makeLabel(goal, "Vault", UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 0, 48), 16)

-- Personal panel (bottom left): bag and tokens.
local panel = Instance.new("Frame")
panel.Name = "Personal"
panel.AnchorPoint = Vector2.new(0, 1)
panel.Position = UDim2.new(0, 12, 1, -12)
panel.Size = UDim2.new(0, 220, 0, 64)
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
panel.BackgroundTransparency = 0.25
panel.Parent = gui
Instance.new("UICorner").Parent = panel

local bagText = makeLabel(panel, "Bag", UDim2.new(1, -16, 0, 26), UDim2.new(0, 8, 0, 4), 20)
bagText.TextXAlignment = Enum.TextXAlignment.Left
local tokenText = makeLabel(panel, "Tokens", UDim2.new(1, -16, 0, 26), UDim2.new(0, 8, 0, 34), 20)
tokenText.TextXAlignment = Enum.TextXAlignment.Left
tokenText.TextColor3 = Color3.fromRGB(255, 215, 90)

-- Notice toast (centre) and completion banner.
local notice = makeLabel(gui, "Notice", UDim2.new(0.6, 0, 0, 32), UDim2.new(0.2, 0, 0.7, 0), 24)
notice.TextTransparency = 1
notice.TextStrokeTransparency = 1

local banner = makeLabel(gui, "Completed", UDim2.new(0.8, 0, 0, 60), UDim2.new(0.1, 0, 0.35, 0), 44)
banner.Text = "VAULT BURNED! (prototype end)"
banner.TextColor3 = Color3.fromRGB(120, 255, 140)
banner.Visible = false

gui.Parent = player:WaitForChild("PlayerGui")

-- First person: hide the mouse cursor; aiming uses the centre dot below.
game:GetService("UserInputService").MouseIconEnabled = false

-- Bag panel scale, punched by MountainGrab when bundles arrive.
local panelScale = Instance.new("UIScale")
panelScale.Name = "GrabPunch"
panelScale.Parent = panel

-- Centre dot for first-person aiming (the grab aim uses the true viewport centre).
local crosshairGui = Instance.new("ScreenGui")
crosshairGui.Name = "Crosshair"
crosshairGui.ResetOnSpawn = false
crosshairGui.IgnoreGuiInset = true
local dot = Instance.new("Frame")
dot.Name = "Dot"
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.fromScale(0.5, 0.5)
dot.Size = UDim2.fromOffset(6, 6)
dot.BackgroundColor3 = Color3.new(1, 1, 1)
dot.BackgroundTransparency = 0.15
dot.BorderSizePixel = 0
local dotCorner = Instance.new("UICorner")
dotCorner.CornerRadius = UDim.new(1, 0)
dotCorner.Parent = dot
local dotStroke = Instance.new("UIStroke")
dotStroke.Color = Color3.new(0, 0, 0)
dotStroke.Transparency = 0.5
dotStroke.Thickness = 1
dotStroke.Parent = dot
dot.Parent = crosshairGui
crosshairGui.Parent = player.PlayerGui

-- Bindings ------------------------------------------------------------------------------------

local function refreshGoal()
	local total = math.max(attr(state, "Total"), 1)
	local burned = attr(state, "Burned")
	barFill.Size = UDim2.new(math.clamp(burned / total, 0, 1), 0, 1, 0)
	barText.Text = string.format("%s / %s", formatNumber(burned), formatNumber(total))
	vaultText.Text = string.format(
		"In vault: %s   Carried: %s   In machines: %s",
		formatNumber(attr(state, "Vault")),
		formatNumber(attr(state, "Carried")),
		formatNumber(attr(state, "InMachines"))
	)
	banner.Visible = state:GetAttribute("Completed") == true
end

local kioskPrompts: { ProximityPrompt } = {}

local function refreshKiosk()
	local level = attr(player, "BagLevel")
	local nextInfo = LoopConfig.BagLevels[level + 1]
	for _, prompt in kioskPrompts do
		if nextInfo then
			prompt.ActionText = string.format("Bag Lv %d (%d tokens)", level + 1, nextInfo.Cost)
		else
			prompt.ActionText = "Bag maxed"
		end
	end
end

local function refreshPersonal()
	bagText.Text = string.format(
		"Bag: %s / %s",
		formatNumber(attr(player, "BagMoney")),
		formatNumber(attr(player, "BagCapacity"))
	)
	tokenText.Text = string.format("Tokens: %s", formatNumber(attr(player, "Tokens")))
	refreshKiosk()
end

local noticeTween: Tween? = nil
local function showNotice()
	local text = player:GetAttribute("Notice")
	if typeof(text) ~= "string" then
		return
	end
	if noticeTween then
		noticeTween:Cancel()
	end
	notice.Text = text
	notice.TextTransparency = 0
	notice.TextStrokeTransparency = 0.5
	local tween = TweenService:Create(
		notice,
		TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.6),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	)
	noticeTween = tween
	tween:Play()
end

state.AttributeChanged:Connect(refreshGoal)
player.AttributeChanged:Connect(function(name)
	if name == "NoticeId" then
		showNotice()
	else
		refreshPersonal()
	end
end)

local casino = workspace:WaitForChild("Casino")
local function collectKiosks()
	table.clear(kioskPrompts)
	for _, descendant in casino:GetDescendants() do
		if descendant:IsA("ProximityPrompt") and descendant:GetAttribute("Action") == "UpgradeBag" then
			table.insert(kioskPrompts, descendant)
		end
	end
	refreshKiosk()
end
casino.DescendantAdded:Connect(function(descendant)
	if descendant:IsA("ProximityPrompt") then
		collectKiosks()
	end
end)

collectKiosks()
refreshGoal()
refreshPersonal()
