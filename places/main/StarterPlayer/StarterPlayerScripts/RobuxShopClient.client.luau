--!strict
-- RobuxShopClient (Agent A, 2026-11-20, record A-2026-11-20-game-rail-shop-button): binds the Robux shop window
-- (StarterGui/WH_LobbyRobux, built by FolkStudUI.robuxShop from Shared/RobuxShopConfig) once for the whole visit, so the
-- same window works in the lobby (its rail's ROBUX tile and the boutique's counter: MainMenu/LobbyHud) and in the heist
-- (the right block's SHOP tile: HUD). Moved here from LobbyHud (records B-2026-11-19-robux-shop-zone and
-- A-2026-11-19-robux-shop-layout), which listened only from the lobby on and so missed the server's "Prices", sent about
-- 2 s after joining.
--   * Buy: ("Buy", key) on Remotes.RobuxShop; ServerScriptService/RobuxShopService opens Roblox's prompt only for a
--     product on sale (Enabled and a real Id).
--   * The server's "Prices" (read from Roblox, never typed) show on the cards; an owned pass (player attribute
--     Pass_<Key>) reads OWNED; anything else reads COMING SOON.
--   * The featured place shows the first offer the player does not own (all owned: the last one, as OWNED).
--   * Packs (card attributes Ladder, Amount): "+N% MORE" compares a pack's amount per Robux with the cheapest priced pack
--     of its row; BEST VALUE goes to the pack that gives the most per Robux; both only when two or more packs of the row
--     have a price. Studio warns when a bigger pack gives less per Robux.
--   * Agent B, 2026-11-21 (records B-2026-11-21-robux-shop-prices-perks, B-2026-11-21-token-packs-fixed): token packs
--     (cards on the "Tokens" ladder) give a fixed number of tokens and read "IN THE HEIST" in the lobby, where they
--     cannot be bought (the server refuses them there too). A boost card's Active line shows the boost time left (player
--     attribute BoostLeft).
--   * (A, 2026-12-13, record A-2026-12-13-token-pass-levels; approved mockup) the TOKEN LEVELS card (item Levels) is drawn
--     over the built pass card: TOKEN LEVELS, what this player has, 5 level pips (owned gold, the next one lit) and BUY =
--     the next level at its live price (the Buy's Offer becomes that pass's key, read by FolkStudUI.live at the press);
--     all 5 owned: a gold MAX and ALL 5 LEVELS.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
-- (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card) the shop's items: a bundle (Includes) is skipped in
-- the featured place once every pass in it is owned, and its "SAVE N%" is computed from the live prices; the live prices
-- also go on the window as attributes Price_<Key>, read by StarterPlayerScripts/PassAdvisor (the pass card).
local ShopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxShopConfig")) :: any
local ShopPrice = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) :: any -- (A, 2026-12-13) TOKEN LEVELS
local FbCue = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) :: any -- (Agent A, 2026-11-22)
local lastPending = -math.huge
local player = Players.LocalPlayer
local robuxRemote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("RobuxShop", 30) :: RemoteEvent?

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- the prices come once, about 2 s after joining: listen before the window is there
local robuxPrices: { [string]: number } = {}
local refreshRobux: () -> () = function() end
-- (A, 2026-12-22, record A-2026-12-22-monetization) Shared/OfferFlags.LocalPrices: this client reads its own prices, so
-- the shop, the pass card, the display cases and REVIVE show what Roblox charges THIS player (regional prices, the
-- Roblox Plus discount). A read that errors is tried again (3 tries); no price: the card stays COMING SOON.
local LOCAL_PRICES = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("OfferFlags")) :: any).LocalPrices == true
if LOCAL_PRICES then
	local MPS = game:GetService("MarketplaceService")
	local queued = false
	local function queueRefresh()
		if queued then
			return
		end
		queued = true
		task.delay(0.2, function()
			queued = false
			refreshRobux()
		end)
	end
	for _, item in ShopConfig.Items do
		if ShopConfig.OnSale(item) then
			task.spawn(function()
				for try = 1, 3 do
					local ok, info = pcall(function()
						return MPS:GetProductInfoAsync(item.Id, if item.Kind == "Pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
					end)
					if ok then
						if typeof(info) == "table" and typeof((info :: any).PriceInRobux) == "number" then
							robuxPrices[item.Key] = (info :: any).PriceInRobux
							queueRefresh()
						end
						return
					end
					task.wait(try * 2)
				end
			end)
		end
	end
	-- Studio only, as on the server: the +1 CLASS SLOT's test price (off sale on Roblox until UPDATE 1)
	local slot = if RunService:IsStudio() then ReplicatedStorage:GetAttribute("DevSlotPassPrice") else nil
	if typeof(slot) == "number" and slot > 0 then
		robuxPrices.ClassSlot = slot
	end
end
if robuxRemote then
	robuxRemote.OnClientEvent:Connect(function(kind: unknown, data: unknown)
		-- (Agent A, 2026-11-22) a refused or pending purchase says so at the centre of the screen
		if kind == "Refused" and typeof(data) == "string" then
			FbCue.tag(string.upper(data), FbCue.Colors.Bad, "Refuse")
			return
		elseif kind == "Pending" then
			-- Roblox retries a receipt: say it at most every 15 s, and not over the main menu
			local cam = workspace.CurrentCamera
			if os.clock() - lastPending > 15 and cam and cam.CameraType == Enum.CameraType.Custom then
				lastPending = os.clock()
				FbCue.tag("PURCHASE PENDING: IT WILL ARRIVE SOON", FbCue.Colors.Gold, "Good")
			end
			return
		end
		if kind == "Prices" and typeof(data) == "table" and not LOCAL_PRICES then
			robuxPrices = {}
			for k, v in data :: { [any]: any } do
				if typeof(k) == "string" and typeof(v) == "number" then
					robuxPrices[k] = v
				end
			end
			refreshRobux()
		end
	end)
else
	warn("RobuxShopClient: Remotes.RobuxShop is missing: the Robux shop shows COMING SOON only")
end

local robuxGui = player:WaitForChild("PlayerGui"):WaitForChild("WH_LobbyRobux") :: ScreenGui
-- (A, 2026-12-22, record A-2026-12-22-monetization) Shared/OfferFlags.Shop: the short shop (four pages), made from this
-- player's own copy before it is bound. An error leaves the built window as it is.
if (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("OfferFlags")) :: any).Shop == true then
	local ok, err = pcall(function()
		(require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPages")) :: any).apply(robuxGui, Folk, ShopConfig)
	end)
	if not ok then
		warn("RobuxShopClient: the short shop was not built: " .. tostring(err))
	end
end
Folk.live(robuxGui, {
	buy = function(key: any)
		Folk.cue("Click") -- (Agent A, 2026-11-21: "buy" presses are silent in the kit; this one opens Roblox's prompt)
		local r = robuxRemote
		if r and typeof(key) == "string" then
			r:FireServer("Buy", key)
		end
	end,
})

-- a purchase the player closed without buying says so (Agent A, 2026-11-22)
local MarketplaceService = game:GetService("MarketplaceService")
MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, _productId: number, isPurchased: boolean)
	if userId == player.UserId and not isPurchased and robuxGui.Enabled then
		FbCue.tag("PURCHASE CANCELLED", FbCue.Colors.Grey, "Close")
	elseif userId == player.UserId and isPurchased and robuxGui.Enabled then
		FbCue.play("Purchase") -- (A, 2026-11-29 sound pass) purchase went through (shop open; revive buys are ReviveClient's)
	end
end)
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(who: Player, _passId: number, wasPurchased: boolean)
	if who == player and not wasPurchased and robuxGui.Enabled then
		FbCue.tag("PURCHASE CANCELLED", FbCue.Colors.Grey, "Close")
	elseif who == player and wasPurchased and robuxGui.Enabled then
		FbCue.play("Purchase") -- (A, 2026-11-29 sound pass) 
	end
end)
local robuxCards: { GuiObject } = {}
for _, o in (robuxGui :: any):GetDescendants() do
	if o:IsA("GuiObject") and typeof(o:GetAttribute("ProductKey")) == "string" then
		table.insert(robuxCards, o)
	end
end
local warnedLadder = false
local function showPart(card: Instance, name: string, on: boolean, str: string?)
	local o = card:FindFirstChild(name)
	if o and o:IsA("GuiObject") then
		o.Visible = on
		-- (2026-11-22) a tag frame carries its words in a child label "Text"
		local label = if o:IsA("TextLabel") then o else o:FindFirstChild("Text")
		if str and label and label:IsA("TextLabel") then
			label.Text = str
		end
	end
end
local function ownsAll(keys: { string }): boolean
	for _, k in keys do
		if player:GetAttribute("Pass_" .. k) ~= true then
			return false
		end
	end
	return true
end
-- (B, 2026-11-27, release review #5) token packs only during an active heist, the same rule as RobuxShopService's Buy:
-- started, not out (Eliminated), no GAME OVER (EventState), not won (LoopState Completed), not in the lobby. Returns the
-- pack card's short reason, nil = on sale.
local function tokenPackReason(): string?
	local ev = ReplicatedStorage:FindFirstChild("EventState")
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	if player:GetAttribute("InLobby") == true or player:GetAttribute("InGame") ~= true then
		return "HEIST ONLY"
	elseif player:GetAttribute("Eliminated") == true then
		return "YOU ARE OUT"
	elseif (ev ~= nil and ev:GetAttribute("GameOver") == true) or (loop ~= nil and loop:GetAttribute("Completed") == true) then
		return "HEIST OVER"
	end
	return nil
end
-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) the TOKEN LEVELS card (see the header)
local LADDER_GOLD = ColorSequence.new(Color3.fromRGB(255, 233, 138), Color3.fromRGB(255, 194, 26))
local MAX_GOLD = ColorSequence.new(Color3.fromRGB(255, 233, 138), Color3.fromRGB(255, 176, 26))
local function ladderLabel(parent: Instance, name: string, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
	l.TextSize = size
	l.TextColor3 = Color3.new(1, 1, 1)
	l.RichText = true
	l.AutomaticSize = Enum.AutomaticSize.X
	l.Size = UDim2.fromOffset(0, size + 6)
	l.AnchorPoint = Vector2.new(0, 0.5)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.ZIndex = 7
	local s = Instance.new("UIStroke")
	s.Thickness = 2
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = l
	l.Parent = parent
	return l
end
local function paintLadder(card: GuiObject, fam: any)
	local compact = card.Size.X.Offset > 700 -- the phone list's wide card
	local levels = fam.Levels :: { string }
	local lv = ShopPrice.TokenLevel(player)
	local nextKey = ShopPrice.NextTokenKey(player)
	local price = if nextKey then robuxPrices[nextKey] else nil
	local max = nextKey == nil
	local sub = card:FindFirstChild("Text")
	local pips = card:FindFirstChild("Pips")
	local side = card:FindFirstChild("Side")
	local small = card:GetAttribute("Small") == true -- (A, 2026-12-22) the short shop's card: no pips, the level in its line
	if not pips and not small then
		-- first paint: the built card's name and line move up to make room for the pips
		for i, n in { "Name", "NameDrop" } do
			local l = card:FindFirstChild(n)
			if l and l:IsA("TextLabel") then
				l.Text = string.upper(fam.Name)
				l.TextSize = if compact then 40 else 34
				l.Position = UDim2.fromOffset(l.Position.X.Offset, (if compact then 36 else 30) + (if n == "NameDrop" then 4 else 0))
			end
		end
		if sub and sub:IsA("TextLabel") then
			sub.Position = if compact then UDim2.fromOffset(162, 72) else UDim2.fromOffset(168, 58)
			sub.Size = if compact then UDim2.fromOffset(550, 24) else UDim2.fromOffset(300, 17)
		end
		local row = Instance.new("Frame")
		row.Name = "Pips"
		row.BackgroundTransparency = 1
		row.Position = if compact then UDim2.fromOffset(160, 92) else UDim2.fromOffset(166, 72)
		row.Size = UDim2.fromOffset(400, 40)
		row.ZIndex = 6
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.Padding = UDim.new(0, if compact then 8 else 6)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Parent = row
		for i = 1, #levels do
			local pip = Instance.new("Frame")
			pip.Name = "Pip" .. i
			pip.LayoutOrder = i
			pip.Size = if compact then UDim2.fromOffset(64, 32) else UDim2.fromOffset(52, 28)
			pip.BackgroundColor3 = Color3.new(1, 1, 1)
			pip.BorderSizePixel = 0
			pip.ZIndex = 6
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 9)
			c.Parent = pip
			local s = Instance.new("UIStroke")
			s.Name = "Rim"
			s.Thickness = 3
			s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			s.Parent = pip
			local g = Instance.new("UIGradient")
			g.Rotation = 90
			g.Parent = pip
			local t = ladderLabel(pip, "Mult", if compact then 18 else 15)
			t.AutomaticSize = Enum.AutomaticSize.None
			t.AnchorPoint = Vector2.new(0.5, 0.5)
			t.Position = UDim2.fromScale(0.5, 0.5)
			t.Size = UDim2.fromScale(1, 1)
			t.TextXAlignment = Enum.TextXAlignment.Center
			t.Text = ShopPrice.TokenText(i)
			pip.Parent = row
		end
		row.Parent = card
		pips = row
		side = ladderLabel(card, "Side", if compact then 24 else 17)
		side.Position = if compact then UDim2.fromOffset(540, 108) else UDim2.fromOffset(356, 137)
	end
	if small and sub and sub:IsA("TextLabel") then
		sub.Text = if max then "2X TOKENS FOREVER"
			elseif lv == 0 then "LEVEL 1: " .. ShopPrice.TokenText(1) .. " FOREVER. 5 LEVELS, UP TO 2X"
			else "YOU HAVE " .. ShopPrice.TokenText(lv) .. ". LEVEL " .. (lv + 1) .. ": " .. ShopPrice.TokenText(lv + 1) .. " FOREVER"
	elseif sub and sub:IsA("TextLabel") then
		sub.Text = if lv == 0 then "UP TO 2X TOKENS FOREVER" elseif max then "2X TOKENS FOREVER" else "YOU HAVE " .. ShopPrice.TokenText(lv) .. " TOKENS FOREVER"
	end
	for i = 1, #levels do
		local pip = pips and pips:FindFirstChild("Pip" .. i)
		if pip and pip:IsA("Frame") then
			local s = pip:FindFirstChild("Rim") :: UIStroke?
			local g = pip:FindFirstChildOfClass("UIGradient")
			local t = pip:FindFirstChild("Mult") :: TextLabel?
			local ts = t and t:FindFirstChildOfClass("UIStroke")
			local owned, nextOne = i <= lv, i == lv + 1
			pip.BackgroundTransparency = if owned then 0 elseif nextOne then 0.78 else 0.62
			if g then
				g.Color = if owned then LADDER_GOLD elseif nextOne then ColorSequence.new(Color3.new(1, 1, 1)) else ColorSequence.new(Color3.fromRGB(10, 4, 24))
			end
			if s then
				s.Color = if nextOne then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
			end
			if t then
				t.TextColor3 = if owned then Color3.fromRGB(58, 35, 0) elseif nextOne then Color3.new(1, 1, 1) else Color3.fromRGB(233, 255, 224)
			end
			if ts then
				ts.Enabled = not owned
			end
		end
	end
	local buy, soon = card:FindFirstChild("Buy"), card:FindFirstChild("Soon")
	if buy and buy:IsA("GuiObject") then
		buy.Visible = price ~= nil
		if nextKey then
			buy:SetAttribute("Offer", nextKey)
		end
		for _, n in { "Price", "PriceDrop" } do
			local p = buy:FindFirstChild(n)
			if p and p:IsA("TextLabel") and price then
				p.Text = formatNumber(price)
			end
		end
	end
	if soon and soon:IsA("GuiObject") then
		soon.Visible = price == nil
		local l = soon:FindFirstChild("Label")
		if l and l:IsA("TextLabel") then
			l.Text = if max then "MAX" else "COMING SOON"
		end
		local face = soon:FindFirstChild("Face")
		local g = face and face:FindFirstChildOfClass("UIGradient")
		if g then
			local built = g:GetAttribute("BuiltColor")
			if typeof(built) ~= "ColorSequence" then
				built = g.Color
				g:SetAttribute("BuiltColor", built)
			end
			g.Color = if max then MAX_GOLD else built
		end
	end
	if side and side:IsA("TextLabel") then
		side.Text = if max then '<font color="#FFE600">ALL 5 LEVELS</font>'
			else "LEVEL " .. (lv + 1) .. ': <font color="#FFE600">' .. ShopPrice.TokenText(lv + 1) .. "</font>"
		side.Visible = max or price ~= nil
	end
end

refreshRobux = function()
	for k, v in robuxPrices do
		if robuxGui:GetAttribute("Price_" .. k) ~= v then
			robuxGui:SetAttribute("Price_" .. k, v)
		end
	end
	local offers: { GuiObject } = {}
	for _, card in robuxCards do
		if typeof(card:GetAttribute("FeaturedOrder")) == "number" then
			table.insert(offers, card)
		end
	end
	table.sort(offers, function(a, b)
		return (a:GetAttribute("FeaturedOrder") :: number) < (b:GetAttribute("FeaturedOrder") :: number)
	end)
	-- (2026-11-22) one banner per list: the PC list and the phone list (Content / ContentCompact) each show theirs
	local groups: { [Instance]: { GuiObject } } = {}
	for _, card in offers do
		local parentKey = card.Parent :: Instance
		local g = groups[parentKey] or {}
		groups[parentKey] = g
		table.insert(g, card)
	end
	for _, list in groups do
		local shown = list[#list]
		for _, card in list do
			local key = card:GetAttribute("ProductKey") :: string
			local item = ShopConfig.ByKey[key]
			local bundleDone = item ~= nil and item.Includes ~= nil and ownsAll(item.Includes)
			if player:GetAttribute("Pass_" .. key) ~= true and not bundleDone then
				shown = card
				break
			end
			-- the bundle's saving, from the live prices only (A, 2026-11-24)
		end
		for _, card in list do
			local key = card:GetAttribute("ProductKey") :: string
			local item = ShopConfig.ByKey[key]
			local save = card:FindFirstChild("Save")
			if item and item.Includes and save and save:IsA("GuiObject") then
				local sum, all = 0, robuxPrices[key] ~= nil
				for _, k in item.Includes do
					local p = robuxPrices[k]
					if p then sum += p else all = false end
				end
				local pct = if all and sum > 0 then math.floor((1 - robuxPrices[key] / sum) * 100) else 0
				save.Visible = pct >= 5
				local l = save:FindFirstChild("Text")
				if l and l:IsA("TextLabel") then
					l.Text = "SAVE " .. pct .. "%"
				end
			end
		end
		for _, card in list do
			card.Visible = card == shown
			local sh = card.Parent and card.Parent:FindFirstChild(card.Name .. "Shadow")
			if sh and sh:IsA("GuiObject") then
				sh.Visible = card == shown
			end
		end
	end
	local rows: { [string]: { { card: GuiObject, rate: number, price: number } } } = {}
	local packReason = tokenPackReason() -- (B, 2026-11-27, #5) was: InGame only
	for _, card in robuxCards do
		local key = card:GetAttribute("ProductKey") :: string
		local owned = player:GetAttribute("Pass_" .. key) == true
		local bundle = ShopConfig.ByKey[key]
		if not owned and card:GetAttribute("Small") == true and bundle and bundle.Includes and ownsAll(bundle.Includes) then
			owned = true -- (A, 2026-12-22) the short shop's HIGH ROLLER: every pass in it is owned already
		end
		local price = robuxPrices[key]
		local heistOnly = card:GetAttribute("Ladder") == "Tokens" and packReason ~= nil -- (B) token packs: in the heist only
		local buy, soon = card:FindFirstChild("Buy"), card:FindFirstChild("Soon")
		if buy and buy:IsA("GuiObject") then
			buy.Visible = price ~= nil and not owned and not heistOnly
			local p = buy:FindFirstChild("Price")
			if p and p:IsA("TextLabel") and price then
				p.Text = formatNumber(price)
			end
		end
		if soon and soon:IsA("GuiObject") then
			soon.Visible = price == nil or owned or heistOnly
			local l = soon:FindFirstChild("Label")
			if l and l:IsA("TextLabel") then
				l.Text = if owned then "OWNED" elseif price == nil then "COMING SOON" else (packReason or "HEIST ONLY") -- (B, 2026-11-27, #5)
			end
		end
		local fam = ShopConfig.ByKey[key]
		if fam and fam.Levels then
			paintLadder(card, fam) -- (A, 2026-12-13) TOKEN LEVELS
		end
		showPart(card, "More", false)
		showPart(card, "Best", false)
		local ladder, amount = card:GetAttribute("Ladder"), card:GetAttribute("Amount")
		if typeof(ladder) == "string" and typeof(amount) == "number" and amount > 0 and price and price > 0 then
			local row = rows[ladder] or {}
			rows[ladder] = row
			table.insert(row, { card = card, rate = amount / price, price = price })
		end
	end
	for name, row in rows do
		if #row >= 2 then
			table.sort(row, function(a, b)
				return a.price < b.price
			end)
			local base, best = row[1].rate, row[1]
			for i, r in row do
				if r.rate > best.rate then
					best = r
				end
				local more = math.floor((r.rate / base - 1) * 100 + 0.5)
				if i > 1 and more >= 5 then
					showPart(r.card, "More", true, "+" .. more .. "%")
				end
				if i > 1 and r.rate < row[i - 1].rate and not warnedLadder and RunService:IsStudio() then
					warnedLadder = true
					warn(`RobuxShop: in {name}, {r.card.Name} gives less per Robux than the cheaper pack before it (RobuxShopConfig Grant)`)
				end
			end
			if best ~= row[1] then
				showPart(best.card, "Best", true)
			end
		end
	end
end
refreshRobux()

-- (B, 2026-11-21) the live line: a boost's time left
local function refreshLive()
	local left = player:GetAttribute("BoostLeft")
	local secs = if typeof(left) == "number" then left else 0
	for _, card in robuxCards do
		local active = card:FindFirstChild("Active")
		if active and active:IsA("TextLabel") then
			active.Visible = secs > 0
			active.Text = string.format("ACTIVE %d:%02d", math.floor(secs / 60), secs % 60)
		end
	end
end
refreshLive()
player.AttributeChanged:Connect(function(name)
	if name:sub(1, 5) == "Pass_" or name == "InGame" or name == "InLobby" or name == "Eliminated" then -- (B, 2026-11-27, #5)
		refreshRobux()
		refreshLive()
	elseif name == "BoostLeft" then
		refreshLive()
	end
end)
-- (B, 2026-11-27, release review #5) the pack cards also follow GAME OVER (EventState) and the win (LoopState Completed);
-- both folders are made by the server, maybe after this script starts
local function watchState(folderName: string, attrName: string)
	local function hook(f: Instance)
		f:GetAttributeChangedSignal(attrName):Connect(refreshRobux)
		refreshRobux()
	end
	local f = ReplicatedStorage:FindFirstChild(folderName)
	if f then
		hook(f)
	end
	ReplicatedStorage.ChildAdded:Connect(function(c)
		if c.Name == folderName then
			hook(c)
		end
	end)
end
watchState("EventState", "GameOver")
watchState("LoopState", "Completed")
