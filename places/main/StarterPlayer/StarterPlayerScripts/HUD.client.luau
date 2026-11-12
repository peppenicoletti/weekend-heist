--!strict
-- Weekend Heist HUD client (Folk Stud UI style). Binds the screens built in StarterGui from ReplicatedStorage.FolkStudUI:
--   HeistHud    objective + burn bar, bag and token stats, crosshair, combo counter (driven by MountainGrab), notice, end banner
--   FolkHud     left rail with the Upgrade tile (also key U)
--   FolkUpgrade upgrade window: opens from the rail, the U key or the kiosk prompt (Action "OpenUpgrades")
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
local rail = playerGui:WaitForChild("FolkHud") :: ScreenGui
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
	for _, name in { "Top", "Stats", "Notice", "Completed" } do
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
local statsStage = hud:WaitForChild("Stats"):WaitForChild("Stage")
local function refreshStats()
	setText(statsStage:FindFirstChild("Bag"), string.format("$%s/$%s", formatNumber(attr(player, "BagMoney")), formatNumber(attr(player, "BagCapacity"))))
	setText(statsStage:FindFirstChild("Tokens"), formatNumber(attr(player, "Tokens")))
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
local function refreshUpgrade()
	local levels = LoopConfig.BagLevels
	local level = math.max(1, attr(player, "BagLevel"))
	local current = levels[level]
	local nextLevel = levels[level + 1]
	if not current then
		return
	end
	if nextLevel then
		M.setUpgrade(upgradeGui, {
			from = "Lv " .. level, to = "Lv " .. (level + 1),
			valueFrom = "$" .. formatNumber(current.Capacity), valueTo = "$" .. formatNumber(nextLevel.Capacity),
			have = attr(player, "Tokens"), cost = nextLevel.Cost, maxed = false,
		})
	else
		M.setUpgrade(upgradeGui, {
			from = "Lv " .. level, to = "MAX",
			valueFrom = "$" .. formatNumber(current.Capacity), valueTo = "$" .. formatNumber(current.Capacity),
			have = 0, cost = 1, maxed = true,
		})
	end
end

M.live(upgradeGui, {
	upgrade = function(id)
		buyUpgrade:FireServer(id or "Bag")
	end,
})
M.hudLive(rail, { FolkUpgrade = upgradeGui })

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
local lastBagLevel = attr(player, "BagLevel")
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
	if name == "BagLevel" then
		local level = attr(player, "BagLevel")
		if level > lastBagLevel then
			playChing(1, 1)
		end
		lastBagLevel = level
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
		if name == "BagLevel" or name == "Tokens" then
			refreshUpgrade()
		end
	end
end)

refreshGoal()
refreshStats()
refreshUpgrade()
