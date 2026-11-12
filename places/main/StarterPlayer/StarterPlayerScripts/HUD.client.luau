--!strict
-- Weekend Heist HUD client (Folk Stud UI style). Binds the screens built in StarterGui from ReplicatedStorage.FolkStudUI:
--   HeistHud    objective + burn bar, bag and token stats, crosshair, combo counter (driven by MountainGrab), notice, end banner
--   FolkUpgrade upgrade window with tabs on top (General / Tool / Bag): opens from the U key or the kiosk prompt
--               (Action "OpenUpgrades"). Rows come from LoopConfig.Upgrades; Tool rows show only for the equipped tool.
-- Reads replicated attributes only (ReplicatedStorage.LoopState and the player's attributes). Buying goes through
-- Remotes/BuyUpgrade, validated on the server. Also: the mouse is hidden in first person and shown while a window is
-- open (the window's Modal button frees it), and the coin "ching" plays on an upgrade (loud) and on token payouts (light).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")

local M = require(ReplicatedStorage:WaitForChild("FolkStudUI"))
local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local state = ReplicatedStorage:WaitForChild("LoopState")
local buyUpgrade = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BuyUpgrade") :: RemoteEvent

local hud = playerGui:WaitForChild("HeistHud") :: ScreenGui
local upgradeGui = playerGui:WaitForChild("FolkUpgrade") :: ScreenGui

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function attr(instance: Instance, name: string): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else 0
end

-- a label and its hard drop shadow change together
local function setText(label: Instance?, str: string)
	if not label or not label:IsA("TextLabel") then
		return
	end
	label.Text = str
	local drop = label.Parent and label.Parent:FindFirstChild(label.Name .. "Drop")
	if drop and drop:IsA("TextLabel") then
		drop.Text = str
	end
end

-- HUD regions scale with the screen height (the camera size is near zero for a moment at start, so refit on change)
local function fit()
	local k = math.clamp(workspace.CurrentCamera.ViewportSize.Y / 1080, 0.6, 1)
	for _, name in { "Top", "Stats", "Currency", "Notice", "Completed" } do
		local region = hud:FindFirstChild(name)
		local scale = region and region:FindFirstChild("Fit")
		if scale and scale:IsA("UIScale") then
			scale.Scale = k
		end
	end
end
fit()
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

-- goal: burn bar and breakdown ---------------------------------------------------------------
local top = hud:WaitForChild("Top")
local bar = top:WaitForChild("Bar") :: Frame
local barFill = bar:WaitForChild("Fill") :: Frame
local completed = hud:WaitForChild("Completed") :: Frame

local function refreshGoal()
	local total = math.max(attr(state, "Total"), 1)
	local burned = attr(state, "Burned")
	local width = math.max(28, math.clamp(burned / total, 0, 1) * (bar:GetAttribute("BarWidth") or 560))
	TweenService:Create(barFill, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Size = UDim2.new(0, width, 1, 0) }):Play()
	setText(bar:FindFirstChild("Value"), string.format("$%s / $%s", formatNumber(burned), formatNumber(total)))
	setText(top:FindFirstChild("Detail"), string.format(
		"IN VAULT $%s     CARRIED $%s     IN MACHINES $%s",
		formatNumber(attr(state, "Vault")),
		formatNumber(attr(state, "Carried")),
		formatNumber(attr(state, "InMachines"))
	))
	local isDone = state:GetAttribute("Completed") == true
	if isDone and not completed.Visible then
		completed.Visible = true
		local scale = completed:FindFirstChild("Fit") :: UIScale
		local k = scale.Scale
		scale.Scale = k * 0.6
		TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = k }):Play()
	end
end

-- stats: bag and tokens --------------------------------------------------------------------------
-- bottom left: bag space; left centre: tokens and gems (Gems has no source yet, user 2026-11-12)
local statsStage = hud:WaitForChild("Stats"):WaitForChild("Stage")
local currencyStage = hud:WaitForChild("Currency"):WaitForChild("Stage")
local function refreshStats()
	setText(statsStage:FindFirstChild("Bag"), string.format("%s/%s", formatNumber(attr(player, "BagSpace")), formatNumber(attr(player, "BagCapacity")))) -- bag spots used / capacity: the bag holds items (bundle 1, gold 3, diamond 10), no $ (user 2026-11-12)
	setText(currencyStage:FindFirstChild("Tokens"), formatNumber(attr(player, "Tokens")))
	setText(currencyStage:FindFirstChild("Gems"), formatNumber(attr(player, "Gems")))
end

-- notice: white text on a fading band ----------------------------------------------------------------
local notice = hud:WaitForChild("Notice") :: CanvasGroup
local noticeTween: Tween? = nil
local function showNotice()
	local message = player:GetAttribute("Notice")
	if typeof(message) ~= "string" then
		return
	end
	if noticeTween then
		noticeTween:Cancel()
	end
	setText(notice:FindFirstChild("Text"), message)
	notice.GroupTransparency = 0
	local tween = TweenService:Create(notice, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.6), { GroupTransparency = 1 })
	noticeTween = tween
	tween:Play()
end

-- upgrade window --------------------------------------------------------------------------------
-- every row: current level, "now -> next" value, the next level's token cost, or MAX
local Upgrades = LoopConfig.Upgrades
local function fmt(def, value: number): string
	return string.format(def.Format or "%s", value)
end
local function refreshUpgrade()
	local function setRow(def)
		local level = math.max(1, attr(player, "Up_" .. def.Id))
		local cur, nxt = def.Levels[level], def.Levels[level + 1]
		if not cur then
			return
		end
		M.setUpgradeRow(upgradeGui, def.Id, {
			level = level, max = #def.Levels, maxed = nxt == nil, cost = nxt and nxt.Cost or 0,
			valueText = if nxt then fmt(def, cur.Value) .. " > " .. fmt(def, nxt.Value) else fmt(def, cur.Value),
		})
	end
	for _, def in Upgrades.General do
		setRow(def)
	end
	for _, tool in Upgrades.Tools do
		for _, def in tool.Upgrades do
			setRow(def)
		end
	end
	local levels = LoopConfig.BagLevels
	local level = math.max(1, attr(player, "BagLevel"))
	local cur, nxt = levels[level], levels[level + 1]
	if cur then
		M.setUpgradeRow(upgradeGui, "Bag", {
			level = level, max = #levels, maxed = nxt == nil, cost = nxt and nxt.Cost or 0,
			valueText = if nxt then formatNumber(cur.Capacity) .. " > " .. formatNumber(nxt.Capacity) .. " items" else formatNumber(cur.Capacity) .. " items",
		})
	end
end

-- Tool tab: only the equipped tool's rows (no header), stacked in their built order
local toolSection = upgradeGui:WaitForChild("Root"):WaitForChild("Stage"):WaitForChild("SecTool") :: ScrollingFrame
local toolRows = {}
for _, row in toolSection:GetChildren() do
	if row:IsA("Frame") and row:GetAttribute("Tool") then
		table.insert(toolRows, { Row = row, Shadow = toolSection:FindFirstChild(row.Name .. "Shadow") :: Frame?, Y = row.Position.Y.Offset })
	end
end
table.sort(toolRows, function(a, b) return a.Y < b.Y end)
local function refreshTool()
	local tool = player:GetAttribute("Tool")
	tool = if typeof(tool) == "string" then tool else Upgrades.DefaultTool
	local y = if #toolRows > 0 then toolRows[1].Y else 0
	for _, r in toolRows do
		local on = r.Row:GetAttribute("Tool") == tool
		r.Row.Visible = on
		if r.Shadow then
			r.Shadow.Visible = on
		end
		if on then
			r.Row.Position = UDim2.fromOffset(r.Row.Position.X.Offset, y)
			if r.Shadow then
				r.Shadow.Position = UDim2.fromOffset(r.Shadow.Position.X.Offset, y + 6)
			end
			y += r.Row.Size.Y.Offset + 12
		end
	end
	toolSection.CanvasSize = UDim2.fromOffset(0, y + 8)
end

M.live(upgradeGui, {
	buy = function(id)
		if typeof(id) == "string" then
			buyUpgrade:FireServer(id)
		end
	end,
	tab = function(key)
		M.setTab(upgradeGui, key)
	end,
})

-- first person: the cursor shows only while a window is open
local function syncMouse()
	UserInputService.MouseIconEnabled = upgradeGui.Enabled
	local crosshair = hud:FindFirstChild("Crosshair")
	if crosshair and crosshair:IsA("GuiObject") then
		crosshair.Visible = not upgradeGui.Enabled
	end
	-- the objective sits where the window's title is, so it steps aside while a window is open
	local topRegion = hud:FindFirstChild("Top")
	if topRegion and topRegion:IsA("GuiObject") then
		topRegion.Visible = not upgradeGui.Enabled
	end
end
upgradeGui:GetPropertyChangedSignal("Enabled"):Connect(syncMouse)
syncMouse()

local function openUpgrades(on: boolean)
	if on == upgradeGui.Enabled then
		return
	end
	refreshUpgrade()
	M.show(upgradeGui, on)
end

-- the kiosk prompt opens the window (the server ignores this action)
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who == player and prompt:GetAttribute("Action") == "OpenUpgrades" then
		openUpgrades(true)
	end
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.U then
		openUpgrades(not upgradeGui.Enabled)
	end
end)

-- coin "ching": loud when an upgrade is bought, lighter when tokens are paid out ------------------------
local chingSource = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Sounds"):WaitForChild("CoinChing") :: Sound
local lastTokens = attr(player, "Tokens")
local lastUpgradeCount = attr(player, "UpgradeCount")
local lastTokenChing = 0
local function playChing(volumeScale: number, speed: number)
	if chingSource.SoundId == "" then
		return
	end
	local s = chingSource:Clone()
	s.Volume = chingSource.Volume * volumeScale
	s.PlaybackSpeed = speed
	s.Parent = SoundService
	s:Play()
	game:GetService("Debris"):AddItem(s, 2)
end
local function onEconomyChanged(name: string)
	if name == "UpgradeCount" then
		local count = attr(player, "UpgradeCount")
		if count > lastUpgradeCount then
			playChing(1, 1)
		end
		lastUpgradeCount = count
	elseif name == "Tokens" then
		local tokens = attr(player, "Tokens")
		local now = os.clock()
		if tokens > lastTokens and now - lastTokenChing > 0.15 then
			lastTokenChing = now
			playChing(0.45, 1.08 + (math.random() - 0.5) * 0.06)
		end
		lastTokens = tokens
	end
end

-- end banner rays spin while it shows
local rays = completed:FindFirstChild("Rays")
RunService.RenderStepped:Connect(function()
	if completed.Visible and rays and rays:IsA("GuiObject") then
		rays.Rotation = (os.clock() * 22) % 360
	end
end)

state.AttributeChanged:Connect(refreshGoal)
player.AttributeChanged:Connect(function(name)
	if name == "NoticeId" then
		showNotice()
	else
		onEconomyChanged(name)
		refreshStats()
		if name == "BagLevel" or name:sub(1, 3) == "Up_" then
			refreshUpgrade()
		elseif name == "Tool" then
			refreshTool()
		end
	end
end)

refreshGoal()
refreshStats()
refreshUpgrade()
refreshTool()
