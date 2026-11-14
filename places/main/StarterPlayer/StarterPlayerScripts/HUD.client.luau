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
	if not label or not label:IsA("TextLabel") or label.Text == str then
		return -- (unchanged: no text relayout)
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
	for _, name in { "Top", "Stats", "Currency", "ToolSlot", "Notice", "Completed" } do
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

local barWidth = -1
-- counted in items, not dollars (user 2026-11-13): a bundle, a gold bar and a diamond count one each
local function refreshGoal()
	local total = math.max(attr(state, "TotalItems"), 1)
	local burned = attr(state, "BurnedItems")
	local width = math.max(28, math.clamp(burned / total, 0, 1) * (bar:GetAttribute("BarWidth") or 560))
	if width ~= barWidth then
		barWidth = width
		TweenService:Create(barFill, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Size = UDim2.new(0, width, 1, 0) }):Play()
	end
	setText(bar:FindFirstChild("Value"), string.format("%s / %s", formatNumber(burned), formatNumber(total)))
	-- (the line under the bar, IN VAULT / CARRIED / IN MACHINES, was removed at the user's request on 2026-11-14: the bar
	-- shows what is left, the bag counter what is carried, and the count above each machine what it still has to burn)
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
-- Bag counter (bag spots used / capacity; the bag holds items, one spot each: bundle, gold bar, diamond (user 2026-11-13); no $).
-- During a grab session MountainGrab sets Stats.Stage attribute HoldBag: the number waits while the "+N" grows, then
-- counts up smoothly once the "+N" has merged into it (user 2026-11-12). Decreases (deposits) show at once.
local bagShown = attr(player, "BagSpace")
local bagCount = Instance.new("NumberValue")
local bagCountTween: Tween? = nil
local function drawBag(n: number)
	setText(statsStage:FindFirstChild("Bag"), string.format("%s/%s", formatNumber(n), formatNumber(attr(player, "BagCapacity"))))
end
bagCount.Changed:Connect(function(v)
	drawBag(math.floor(v + 0.5))
end)
local function refreshBag()
	local target = attr(player, "BagSpace")
	local held = statsStage:GetAttribute("HoldBag") == true
	if target < bagShown or (not held and target ~= bagShown) then
		if bagCountTween then
			bagCountTween:Cancel()
		end
		if target > bagShown then
			bagCount.Value = bagShown
			local tween = TweenService:Create(bagCount, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
			bagCountTween = tween
			tween:Play()
			local pop = statsStage:FindFirstChild("Pop")
			if pop and pop:IsA("UIScale") then
				pop.Scale = 1.1
				TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end
		else
			bagCount.Value = target
			drawBag(target)
		end
		bagShown = target
	elseif not (bagCountTween and bagCountTween.PlaybackState == Enum.PlaybackState.Playing) then
		drawBag(bagShown) -- (a running count-up draws itself and ends on bagShown)
	end
end
statsStage:GetAttributeChangedSignal("HoldBag"):Connect(refreshBag)

-- Upgrade purchases are predicted (user 2026-11-13: no delay in the upgrade UI). A click changes the row's level, value
-- and cost and the token counter at once and plays the ching; the server still validates and applies the purchase
-- (Remotes/BuyUpgrade, UpgradeSystem.Buy). Its attributes confirm it; one it refused (no answer within PENDING_TIMEOUT)
-- goes back to the server's values.
local PENDING_TIMEOUT = 4 -- s
local BUY_GAP = 0.35 -- s between two purchases (the server drops requests closer than 0.3 s)
type Pending = { Attr: string, Level: number, Cost: number, At: number }
local pending: { Pending } = {}
local predictedChings = 0 -- predicted purchases whose ching already played
local function serverLevel(attrName: string): number
	return math.max(1, attr(player, attrName))
end
-- drops the purchases the server confirmed (its level reached them) or never answered
local function prune()
	local now = os.clock()
	for i = #pending, 1, -1 do
		local p = pending[i]
		if serverLevel(p.Attr) >= p.Level then
			table.remove(pending, i)
		elseif now - p.At > PENDING_TIMEOUT then
			table.remove(pending, i)
			predictedChings = math.max(0, predictedChings - 1)
		end
	end
end
local function shownLevel(attrName: string): number
	local level = serverLevel(attrName)
	for _, p in pending do
		if p.Attr == attrName and p.Level > level then
			level = p.Level
		end
	end
	return level
end
local function shownTokens(): number
	local tokens = attr(player, "Tokens")
	for _, p in pending do
		tokens -= p.Cost
	end
	return tokens
end

-- Token counter counts up smoothly with a pop on every payout (user 2026-11-12); spending shows at once.
local tokensShown = attr(player, "Tokens")
local tokenCount = Instance.new("NumberValue")
tokenCount.Value = tokensShown
local tokenTween: Tween? = nil
tokenCount.Changed:Connect(function(v)
	setText(currencyStage:FindFirstChild("Tokens"), formatNumber(math.floor(v + 0.5)))
end)
local function refreshTokens()
	prune()
	local target = shownTokens() -- with the purchases still waiting for the server already spent
	if target == tokensShown then
		setText(currencyStage:FindFirstChild("Tokens"), formatNumber(target))
		return
	end
	if tokenTween then
		tokenTween:Cancel()
	end
	if target > tokensShown then
		tokenCount.Value = tokensShown
		local tween = TweenService:Create(tokenCount, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
		tokenTween = tween
		tween:Play()
		local pop = currencyStage:FindFirstChild("Pop")
		if pop and pop:IsA("UIScale") then
			pop.Scale = 1.08
			TweenService:Create(pop, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	else
		tokenCount.Value = target
	end
	tokensShown = target
end

local function refreshStats()
	refreshBag()
	refreshTokens()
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
-- bags (user 2026-11-14): definitions by id and the equipped one. Bags are bought and equipped at the BAG zone rack
-- (BagService, StarterPlayerScripts.BagRack); the Bag tab only levels up the equipped bag
local bagDefs: { [string]: any } = {}
for _, def in LoopConfig.Bags do
	bagDefs[def.Id] = def
end
local bagLevelRow = upgradeGui:WaitForChild("Root"):WaitForChild("Stage"):WaitForChild("SecBag"):WaitForChild("RowBag") :: Frame
local function equippedBag(): string
	local id = player:GetAttribute("BagId")
	return if typeof(id) == "string" and bagDefs[id] then id else LoopConfig.DefaultBag
end
local function fmt(def, value: number): string
	return string.format(def.Format or "%s", value)
end
local function refreshUpgrade()
	prune()
	local function setRow(def)
		local level = shownLevel("Up_" .. def.Id)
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
	-- Bag tab (user 2026-11-14): one row, the equipped bag's level (bags are bought and equipped at the BAG zone rack)
	local eqId = equippedBag()
	local eqDef = bagDefs[eqId]
	local level = shownLevel("BagLevel")
	local cur, nxt = eqDef.Capacity[level], eqDef.Capacity[level + 1]
	if cur then
		M.setUpgradeRow(upgradeGui, "Bag", {
			level = level, max = #eqDef.Capacity, maxed = nxt == nil, cost = if nxt then eqDef.LevelCost[level] else 0,
			valueText = if nxt then formatNumber(cur) .. " > " .. formatNumber(nxt) .. " items" else formatNumber(cur) .. " items",
		})
	end
	setText(bagLevelRow:FindFirstChild("Title"), eqDef.Name)
	setText(bagLevelRow:FindFirstChild("Desc"), "More room in this bag - new bags at the BAG zone")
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
local uiIcons = ReplicatedStorage:WaitForChild("UiIcons")
local function refreshTool()
	local tool = player:GetAttribute("Tool")
	tool = if typeof(tool) == "string" then tool else Upgrades.DefaultTool
	-- bottom-centre tool slot shows the equipped tool's icon
	local info = Upgrades.Tools[tool]
	local slotIcon = hud:FindFirstChild("ToolSlot") and hud.ToolSlot:FindFirstChild("Stage") and hud.ToolSlot.Stage:FindFirstChild("Icon")
	local iconId = if info then uiIcons:GetAttribute(info.Icon) else nil
	if slotIcon and slotIcon:IsA("ImageLabel") and typeof(iconId) == "string" then
		slotIcon.Image = iconId
	end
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

local predictBuy: ((string) -> ())? = nil -- set below, once the ching exists
local lastBuyAt = -math.huge
M.live(upgradeGui, {
	buy = function(id)
		if typeof(id) ~= "string" then
			return
		end
		local now = os.clock()
		if now - lastBuyAt < BUY_GAP then
			return -- the server would drop it, and the shown purchase would come back
		end
		lastBuyAt = now
		if predictBuy then
			predictBuy(id)
		end
		buyUpgrade:FireServer(id)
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
			-- purchases this client predicted played their ching at the click
			local fresh = count - lastUpgradeCount
			local skip = math.min(fresh, predictedChings)
			predictedChings -= skip
			if fresh > skip then
				playChing(1, 1)
			end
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

-- a purchase shown at the click: the same checks as the server's (UpgradeSystem.Buy), on the shown values
predictBuy = function(id: string)
	local levels, attrName, needTool = nil, nil, nil
	if id == "Bag" then
		-- the equipped bag's capacity levels
		local def = bagDefs[equippedBag()]
		levels = {}
		for i = 1, #def.Capacity do
			levels[i] = { Cost = if i == 1 then 0 else def.LevelCost[i - 1] }
		end
		attrName = "BagLevel"
	else
		for _, def in Upgrades.General do
			if def.Id == id then
				levels, attrName = def.Levels, "Up_" .. id
			end
		end
		for toolId, tool in Upgrades.Tools do
			for _, def in tool.Upgrades do
				if def.Id == id then
					levels, attrName, needTool = def.Levels, "Up_" .. id, toolId
				end
			end
		end
	end
	if not levels or not attrName then
		return
	end
	if needTool then
		local tool = player:GetAttribute("Tool")
		if (if typeof(tool) == "string" then tool else Upgrades.DefaultTool) ~= needTool then
			return -- the server asks to equip that tool first
		end
	end
	prune()
	local level = shownLevel(attrName)
	local nextLevel = levels[level + 1]
	if not nextLevel or shownTokens() < nextLevel.Cost then
		return -- maxed or too expensive: the server's notice says so
	end
	table.insert(pending, { Attr = attrName, Level = level + 1, Cost = nextLevel.Cost, At = os.clock() })
	predictedChings += 1
	playChing(1, 1)
	refreshUpgrade()
	refreshTokens()
	-- a purchase the server refused has nothing to confirm it: show the server's values again after the timeout
	task.delay(PENDING_TIMEOUT + 0.05, function()
		refreshUpgrade()
		refreshTokens()
	end)
end

-- end banner rays spin while it shows
local rays = completed:FindFirstChild("Rays")
RunService.RenderStepped:Connect(function()
	if completed.Visible and rays and rays:IsA("GuiObject") then
		rays.Rotation = (os.clock() * 22) % 360
	end
end)

-- A publish changes several attributes in the same server step (Vault, Carried, InMachines, Burned; or the bag
-- attributes; or every Up_ at join): each refresh runs once at the end of that step instead of once per attribute
-- (Agent A, 2026-11-13, performance audit; same frame, same result).
local queued: { [() -> ()]: boolean } = {}
local function queue(refresh: () -> ())
	if not queued[refresh] then
		queued[refresh] = true
		task.defer(function()
			queued[refresh] = nil
			refresh()
		end)
	end
end
state.AttributeChanged:Connect(function()
	queue(refreshGoal)
end)
player.AttributeChanged:Connect(function(name)
	if name == "NoticeId" then
		showNotice()
	else
		onEconomyChanged(name)
		queue(refreshStats)
		if name == "BagLevel" or name == "BagId" or name == "BagsOwned" or name:sub(1, 3) == "Up_" then
			queue(refreshUpgrade)
		elseif name == "Tool" then
			queue(refreshTool)
		end
	end
end)

refreshGoal()
refreshStats()
refreshUpgrade()
refreshTool()
