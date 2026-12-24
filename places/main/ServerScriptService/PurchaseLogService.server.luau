--!strict
-- PurchaseLogService (Agent A, 2026-12-22, record A-2026-12-22-monetization): shows where a Robux purchase is lost, for
-- every selling point (before, only the pass card logged anything). It only listens: it never opens a purchase window,
-- grants or refuses anything (RobuxShopService and PassSpotService do), so an error here cannot touch a purchase.
--   * Custom events (Creator Dashboard > Analytics > Explore), each with the same three fields:
--       BuyAsk     the player pressed a buy button or a display case
--       BuyClosed  Roblox's window was closed without buying
--       BuyDone    Roblox reports the purchase went through
--     BuyAsk minus the other two = refused by the game, or the player left with the window open.
--   * CustomField01 = the item key (RobuxShopConfig; TOKEN LEVELS as the level asked for).
--     CustomField02 = where: cardLobby / cardHeist (the pass card), shopLobby / shopHeist (the shop window), stand (a
--     display case), slot (PIGGY POP, MAX TOOL), instant (a tool or weapon for this match), revive, wheel, crates, other.
--     CustomField03 = first (the tutorial ran on this server) or later.
--   * Off unless Shared/OfferFlags.Log. The owner's test accounts and test heists are left out by Systems/Analytics.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
if (require(Shared:WaitForChild("OfferFlags")) :: any).Log ~= true then
	return
end
local Config = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any
local Analytics = require(script.Parent:WaitForChild("Systems"):WaitForChild("Analytics")) :: any

local CARD_WAIT = 0.3 -- the card's own message comes with its Buy: wait this long before naming the place
local CARD_FRESH = 1.5 -- a card tap this recent is the one that asked
local MAX_ASKS = 20 -- asks logged per player and minute

type Ask = { key: string, id: number, where: string, t: number }
local asks: { [Player]: Ask } = {}
local taps: { [Player]: { key: string, t: number } } = {}
local lastAsk: { [Player]: number } = {}
local budget: { [Player]: { t: number, n: number } } = {}
local firstVisit: { [Player]: boolean } = {}

local passById: { [number]: any } = {}
local productById: { [number]: any } = {}
for _, item in Config.Items do
	if typeof(item.Id) == "number" and item.Id > 0 then
		if item.Kind == "Pass" then
			passById[item.Id] = item
		else
			productById[item.Id] = item
		end
	end
end

local SECTION_WHERE = { PiggyPop = "slot", MaxTool = "slot", MatchTool = "instant", Revive = "revive", Wheel = "wheel", CanePack = "crates" }
local function placeOf(player: Player, item: any): string
	return SECTION_WHERE[item.Section] or (if player:GetAttribute("InLobby") == true then "shopLobby" else "shopHeist")
end
local function log(player: Player, name: string, key: string, where: string)
	Analytics.Custom(player, name, { key, where, if firstVisit[player] then "first" else "later" })
end

local function asked(player: Player, item: any, where: string)
	local now = os.clock()
	if now - (lastAsk[player] or -math.huge) < 1 then
		return -- the shop ignores it too
	end
	lastAsk[player] = now
	local b = budget[player]
	if not b or now - b.t >= 60 then
		b = { t = now, n = 0 }
		budget[player] = b
	end
	b.n += 1
	if b.n > MAX_ASKS then
		return
	end
	local ask: Ask = { key = item.Key, id = item.Id, where = where, t = now }
	asks[player] = ask
	task.delay(CARD_WAIT, function()
		local tap = taps[player]
		if where ~= "stand" and tap and tap.key == ask.key and math.abs(tap.t - ask.t) <= CARD_FRESH then
			ask.where = if player:GetAttribute("InLobby") == true then "cardLobby" else "cardHeist"
		end
		if player.Parent then
			log(player, "BuyAsk", ask.key, ask.where)
		end
	end)
end

local function finished(player: Player, item: any, bought: boolean)
	if not item then
		return
	end
	local ask = asks[player]
	local where = if ask and ask.id == item.Id then ask.where else "other"
	asks[player] = nil
	log(player, if bought then "BuyDone" else "BuyClosed", item.Key, where)
end
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
	finished(player, passById[passId], bought)
end)
MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		finished(player, productById[productId], bought)
	end
end)

-- a card key that sells levels (TOKEN LEVELS) stands for the player's next level, as RobuxShopService reads it
local function resolve(player: Player, key: string): any?
	local item = Config.ByKey[key]
	if item and item.Levels then
		local nextKey = ShopPrice.NextTokenKey(player)
		return if nextKey then Config.ByKey[nextKey] else nil
	end
	return item
end

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
task.spawn(function()
	local shop = remotes:WaitForChild("RobuxShop", math.huge) :: RemoteEvent
	shop.OnServerEvent:Connect(function(player: Player, kind: unknown, key: unknown)
		if kind == "Buy" and typeof(key) == "string" then
			local item = resolve(player, key)
			if item then
				asked(player, item, placeOf(player, item))
			end
		end
	end)
end)
task.spawn(function()
	local card = remotes:WaitForChild("PassCard", math.huge) :: RemoteEvent
	card.OnServerEvent:Connect(function(player: Player, kind: unknown, key: unknown)
		if kind == "Tap" and typeof(key) == "string" and Config.ByKey[key] then
			taps[player] = { key = key, t = os.clock() }
		end
	end)
end)
-- a display case: PassSpotService opens the window; the "Featured" case is named by the pass Roblox reports at the end
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if prompt:GetAttribute("PassSpot") ~= true then
		return
	end
	local spot = prompt:FindFirstAncestorWhichIsA("Model")
	local key = spot and spot:GetAttribute("PassKey")
	if typeof(key) ~= "string" then
		return
	end
	if key == "Featured" then
		key = if player:GetAttribute("Pass_StarterPack") == true then "HighRoller" else "StarterPack"
	end
	local item = resolve(player, key :: string)
	if item then
		asked(player, item, "stand")
	end
end)

local function watch(player: Player)
	local function tut()
		local step = player:GetAttribute("TutStep")
		if typeof(step) == "number" and step > 0 then
			firstVisit[player] = true
		end
	end
	player:GetAttributeChangedSignal("TutStep"):Connect(tut)
	tut()
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	watch(p)
end
Players.PlayerRemoving:Connect(function(p)
	asks[p], taps[p], lastAsk[p], budget[p], firstVisit[p] = nil, nil, nil, nil, nil
end)
