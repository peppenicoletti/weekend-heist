--!strict
-- PassAdvisorService (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card; vault note "Weekend Heist - Pass
-- Card"): the server side of the heist's pass card (StarterPlayerScripts/PassAdvisor). It only measures: the card is
-- passive, a tap goes through RobuxShopService's "Buy" like the shop (the server opens Roblox's prompt; passes are owned
-- through Roblox, products granted in ProcessReceipt). User 2026-11-24: "Sì, tracciamento" (no A/B test).
--   * Remotes.PassCard, client -> server: ("Shown", key, trigger) when the card shows a new recommendation, ("Tap", key,
--     trigger) when the player taps it / presses H. Keys must be a RobuxShopConfig item, triggers one of TRIGGERS; at most
--     4 messages a second per player.
--   * AnalyticsService custom events (Creator Dashboard > Analytics > Custom): PassCardShown, PassCardTap, PassCardBuy,
--     each with CustomField01 = the item key and CustomField02 = the trigger. PassCardBuy is logged when Roblox reports a
--     finished purchase of the item the player tapped on the card in the last 120 s.

local AnalyticsService = game:GetService("AnalyticsService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxShopConfig"))
-- (A, 2026-11-28, record A-2026-11-28-first-time-test-accounts) nothing is logged for the owner's test accounts on live
local TestAccounts = require(script.Parent:WaitForChild("Systems"):WaitForChild("TestAccounts"))

local TRIGGERS = {
	start = true, bagFull = true, slowFill = true, furnaceWait = true, longWalk = true, savingGap = true,
	tokenRain = true, gemRain = true, lobby = true, owned = true,
}
local F1 = Enum.AnalyticsCustomFieldKeys.CustomField01.Name
local F2 = Enum.AnalyticsCustomFieldKeys.CustomField02.Name

local remote = Instance.new("RemoteEvent")
remote.Name = "PassCard"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local budget: { [Player]: { t: number, n: number } } = {}
local lastTap: { [Player]: { key: string, trigger: string, t: number } } = {}

local function log(player: Player, name: string, key: string, trigger: string)
	if TestAccounts.NoAnalytics(player.UserId) then
		return
	end
	pcall(function()
		AnalyticsService:LogCustomEvent(player, name, 1, { [F1] = key, [F2] = trigger })
	end)
end

remote.OnServerEvent:Connect(function(player: Player, kind: unknown, key: unknown, trigger: unknown)
	if typeof(kind) ~= "string" or typeof(key) ~= "string" or typeof(trigger) ~= "string" then
		return
	end
	if not Config.ByKey[key] or not TRIGGERS[trigger] then
		return
	end
	local now = os.clock()
	local b = budget[player]
	if not b or now - b.t >= 1 then
		b = { t = now, n = 0 }
		budget[player] = b
	end
	b.n += 1
	if b.n > 4 then
		return
	end
	if kind == "Shown" then
		log(player, "PassCardShown", key, trigger)
	elseif kind == "Tap" then
		lastTap[player] = { key = key, trigger = trigger, t = now }
		log(player, "PassCardTap", key, trigger)
	end
end)

local function finished(player: Player, id: number, bought: boolean)
	local tap = lastTap[player]
	if not bought or not tap or os.clock() - tap.t > 120 then
		return
	end
	local item = Config.ByKey[tap.key]
	if item and item.Id == id then
		lastTap[player] = nil
		log(player, "PassCardBuy", tap.key, tap.trigger)
	end
end
MarketplaceService.PromptGamePassPurchaseFinished:Connect(finished)
MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		finished(player, productId, bought)
	end
end)

Players.PlayerRemoving:Connect(function(p)
	budget[p] = nil
	lastTap[p] = nil
end)
