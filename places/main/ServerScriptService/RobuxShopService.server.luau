--!strict
-- RobuxShopService (Agent B, 2026-11-19): server side of the lobby's Robux shop (record B-2026-11-19-robux-shop-zone).
-- Ready for products, none on sale yet (ReplicatedStorage/Shared/RobuxShopConfig).
--   * Remotes.RobuxShop, client -> server: ("Buy", key). Only a product that is OnSale (Enabled and a real Id) opens
--     Roblox's purchase prompt; anything else is ignored. 1 request per second per player.
--   * Server -> client: ("Prices", { [key] = robux }) once per join for the products on sale (read from Roblox).
--   * Game passes: ownership comes from Roblox (UserOwnsGamePassAsync at join, PromptGamePassPurchaseFinished after a
--     buy) and is shown as the player attribute "Pass_<Key>" = true. The perks themselves are wired per pass later.
--   * Developer products and boosts: the receipt handler below is written but NOT bound to
--     MarketplaceService.ProcessReceipt until RobuxShopConfig.ReceiptsReady is true (it needs saved player data). Only
--     one script in the game may set ProcessReceipt.
--   * 2026-11-21 (B, record B-2026-11-21-robux-shop-prices-perks): the grant is Systems/ShopPerks.GrantProduct (PlayerData
--     .GrantPurchase: once per PurchaseId, saved before PurchaseGranted). Token packs (Grant.Tokens) are sold in the
--     heist only (player attribute InGame): refused at the prompt in the lobby. Studio test: ServerStorage BindableFunction
--     ShopTestGrant(player, key) gives a product with a fresh fake PurchaseId (Studio only).
--   * 2026-11-21 (B, record B-2026-11-21-robux-shop-create-on-roblox): everything is on sale now. A price read or a pass
--     check that errors is tried again (3 tries); once every price is read, "Prices" goes again to everyone present, so
--     a player who joined while the 18 reads were running gets them all.
--     In Studio the join check is skipped: there UserOwnsGamePassAsync answered true for every pass (Kristo_fermici, seen
--     2026-11-21), and the STARTER PACK gift then wrote real gems into the save. Test passes in Studio with the
--     ReplicatedStorage attribute DevPasses (Shared/ShopPrice) or a Studio test purchase.
--   * 2026-11-27 (B, save data v2; Vault "Save Data Design"): products and boosts are prompted only once the save is
--     loaded and this server's (PlayerData.CanSpend); a boost that would pass PlayerData.BoostCap is refused at the
--     prompt; the whole receipt goes to ShopPerks.GrantProduct (PurchaseLog entry in the same write as the PurchaseId);
--     a token pack whose receipt arrives with no heist on becomes token credit (ShopPerks); the unused
--     RobuxShopSetGrant bindable is removed.
--   * 2026-11-29 (A, record A-2026-11-29-robux-revive): the REVIVE ("Revive") is prompted only while the player is knocked
--     out and under the heist's limit (Systems/ReviveShop.BuyRefusal); the knock-out waits while Roblox's window is open.
--   * 2026-12-04 (A, record A-2026-12-03-eight-item-list, item 7): the MAX TOOL ("MaxTool") is prompted only in a running
--     heist, after the tutorial, to a player without the JACKPOT GAUNTLET, none running or saved (Systems/MaxToolShop).
--   * 2026-12-13 (A, record A-2026-12-13-token-pass-levels): TOKEN LEVELS. "Buy" with the card's key (TokenLevels) prompts
--	 the player's next level pass; a level pass that is not the next one is refused (Shared/ShopPrice.NextTokenKey).
--   * 2026-12-18 (B, record B-2026-12-18-rack-viewer; Shared/ReleaseFlags.RackV2 only, off: nothing here changes): the rack
--     viewer's Robux INSTANT ("MatchTool_<ToolId>", THIS MATCH ONLY) is prompted only when Systems/MatchToolShop.BuyRefusal
--     says nil (the next tool in order, a running heist, after the tutorial, the Black Market unlock); the window is marked
--     open (MatchToolShop.PromptOpening) so the token BUY of that tool waits. The receipt goes through ShopPerks.GrantProduct
--     like every product. A row whose Id is still 0 is never prompted and never matched by a receipt. Studio:
--     ShopTestGrant(player, "MatchTool_<ToolId>") and ShopTestReceipt(player, "MatchTool_<ToolId>") work by key.
--   * 2026-12-19 (B, same record; user: "aggiungi gli instant buy pure sulle armi"): the armory's weapons too,
--     "MatchTool_<WeaponId>", through the same branch and receipt (Grant.MatchTool = the weapon id; MatchToolShop tells a
--     tool from a weapon). The token BUY of that weapon waits too (WeaponSystem.BuyOrEquip). Id 0 until created on Roblox.
--   * 2026-12-20 (B, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q9): the CHRISTMAS CANE PACKS
--     ("CanePack1".."CanePack5", rows only with ReleaseFlags.Update1) are prompted only when Systems/XmasCrates.PackRefusal
--     says nil (the paid random items policy answered and allowed, the event "live"). A UX gate only: the receipt goes
--     through ShopPerks.GrantProduct like every product (Grant.Canes). Id 0 until the user creates them on Roblox.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxShopConfig"))
local ShopPrice = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopPrice")) -- (A, 2026-12-13) TOKEN LEVELS
local ShopPerks = require(script.Parent:WaitForChild("Systems"):WaitForChild("ShopPerks")) -- (B, 2026-11-21)
-- (B, 2026-11-27, save data v2) LifeSystem and LoopState left with the token-pack rule (now ShopPerks.TokenPackRefusal)
local PlayerData = require(script.Parent:WaitForChild("Systems"):WaitForChild("PlayerData")) -- (B, 2026-11-27, save data v2)
local ReviveShop = require(script.Parent:WaitForChild("Systems"):WaitForChild("ReviveShop")) -- (A, 2026-11-29)
local MaxToolShop = require(script.Parent:WaitForChild("Systems"):WaitForChild("MaxToolShop")) -- (A, 2026-12-04)
local PiggyPopShop = require(script.Parent:WaitForChild("Systems"):WaitForChild("PiggyPopShop")) -- (A, 2026-12-13) PIGGY POP
local TestAccounts = require(script.Parent:WaitForChild("Systems"):WaitForChild("TestAccounts")) -- (A, 2026-12-12) new-player mode
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2 only (see the header): MatchToolShop is not even required when off
local RACK_V2 = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any).RackV2 == true
local MatchToolShop: any = if RACK_V2 then require(script.Parent:WaitForChild("Systems"):WaitForChild("MatchToolShop")) else nil

local remote = Instance.new("RemoteEvent")
remote.Name = "RobuxShop"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local lastAsk: { [Player]: number } = {}

-- prices of the products on sale, read once from Roblox (an error is tried again; then everyone present gets them)
-- (A, 2026-12-22, record A-2026-12-22-monetization) Shared/OfferFlags.LocalPrices: a price read here is the same for
-- everyone, but with regional prices (or the Roblox Plus discount) each player pays their own. On: the list is not sent,
-- and every client reads its own prices from Roblox (RobuxShopClient; the slots, the rack and UPGRADES did already).
local LOCAL_PRICES = (require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("OfferFlags")) :: any).LocalPrices == true
local prices: { [string]: number } = {}
local pricesRead = false
task.spawn(function()
	for _, item in Config.Items do
		if Config.OnSale(item) then
			for try = 1, 3 do
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfoAsync(item.Id, if item.Kind == "Pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
				end)
				if ok and info and typeof(info.PriceInRobux) == "number" then
					prices[item.Key] = info.PriceInRobux
					break
				elseif ok then
					break -- read, but no price (not for sale): the card stays COMING SOON
				end
				task.wait(try * 2)
			end
		end
	end
	-- (B, 2026-12-16, record B-2026-12-15-classes; user: "fammi vedere già da Studio i gamepass nuovi") Studio only: the
	-- +1 CLASS SLOT is off sale on Roblox until the classes update is published, so it has no price; the ReplicatedStorage
	-- attribute DevSlotPassPrice shows its card at that price in a Studio test (the CLASSES window reads the same, through
	-- ClassSystem). Never on a live server.
	if game:GetService("RunService"):IsStudio() and prices.ClassSlot == nil then
		local v = ReplicatedStorage:GetAttribute("DevSlotPassPrice")
		if type(v) == "number" and v > 0 then
			prices.ClassSlot = v
		end
	end
	pricesRead = true
	if LOCAL_PRICES then
		return -- (A, 2026-12-22)
	end
	for _, p in Players:GetPlayers() do
		remote:FireClient(p, "Prices", prices)
	end
end)

local isStudio = game:GetService("RunService"):IsStudio()

-- (B, 2026-11-27, release review #5) token packs are sold only while this player's heist is on: started, not out
-- (eliminated / spectating), no GAME OVER, not won (LoopState Completed) and not in the lobby. The same rule shows on
-- the client (RobuxShopClient's pack cards, PassAdvisor). Checked here, at the prompt, only: a receipt Roblox has
-- already charged is never refused (processReceipt below). Returns the refusal text, nil = may buy.
-- (B, 2026-11-27, save data v2) the rule itself is now ShopPerks.TokenPackRefusal (same rule, same texts), so the
-- receipt uses the same test: a token pack whose receipt arrives with no heist on becomes credit for the next heist.
local function tokenPackRefusal(player: Player): string?
	return ShopPerks.TokenPackRefusal(player)
end

-- (B, 2026-11-27, save data v2) a boost that would take the saved 2x boost time past PlayerData.BoostCap (100 h): the
-- prompt is refused (paid boost time is never cut at load any more)
local function boostPastCap(player: Player, item: any): boolean
	local p = PlayerData.Get(player)
	local g = item.Grant
	local minutes = if type(g) == "table" and type(g.Minutes) == "number" then g.Minutes else 0
	return p ~= nil and (p.BoostSeconds or 0) + minutes * 60 > PlayerData.BoostCap
end

-- (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card) a bundle pass (Includes, e.g. HIGH ROLLER) shows as
-- owning each pass it includes, so every window and the pass card read OWNED from the same Pass_<Key> attributes.
-- Retired passes (OffSale) are still checked: their owners keep them.
-- (B, 2026-12-08, record B-2026-12-08-starter-pack-auto-grab) a pass's Gives too: the STARTER PACK sets Pass_AutoGrab, so
-- AUTO GRAB shows OWNED and is never prompted to its owners.
local function applyBundles(player: Player)
	for _, item in Config.Items do
		if player:GetAttribute("Pass_" .. item.Key) == true then
			for _, list in { item.Includes or {}, item.Gives or {} } do
				for _, key in list do
					if player:GetAttribute("Pass_" .. key) ~= true then
						player:SetAttribute("Pass_" .. key, true)
					end
				end
			end
		end
	end
end

-- (Agent A, 2026-11-25, user: "togli tutti i gamepass a kristo_fermici e pep_penicoletti in game"; record
-- A-2026-11-25-no-passes-test-accounts) the game reads no Roblox pass ownership for these accounts, live or in Studio:
-- as the game's owners they own every pass, and they test as a normal player. A purchase made in the session still
-- grants (PromptGamePassPurchaseFinished). Remove an id here to give that account its passes back.
-- (A, 2026-12-07, record A-2026-12-07-fix-list-2; user chose "Salvataggio vero": their passes count again) emptied; was
-- pep_penicoletti (3589758511) and Kristo_fermici (3589751967)
local NO_PASSES: { [number]: boolean } = {}

local function checkPasses(player: Player)
	-- (A, 2026-12-12, record A-2026-12-12-new-player-mode-kristo-dkezo) an account in new-player mode reads no owned passes
	-- (A, 2026-12-22) FirstTimeWait: once the /newplayer switch is read (Systems/TestAccounts)
	if NO_PASSES[player.UserId] or TestAccounts.FirstTimeWait(player.UserId) then
		return
	end
	if isStudio then
		return -- see the header: Studio says every pass is owned
	end
	for _, item in Config.Items do
		if Config.Owned(item) then -- (A, 2026-11-24) retired passes too
			-- an error is tried again and never read as "not owned" for good
			for try = 1, 3 do
				local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, item.Id)
				if ok then
					if owns and player.Parent then
						player:SetAttribute("Pass_" .. item.Key, true)
					end
					break
				end
				if not player.Parent then
					return
				end
				task.wait(try * 2)
			end
		end
	end
	applyBundles(player)
end

Players.PlayerAdded:Connect(function(player)
	task.spawn(checkPasses, player)
	task.delay(2, function()
		if player.Parent and pricesRead and not LOCAL_PRICES then -- (still reading: everyone gets them when the reads end)
			remote:FireClient(player, "Prices", prices)
		end
	end)
end)
for _, p in Players:GetPlayers() do
	task.spawn(checkPasses, p)
end
Players.PlayerRemoving:Connect(function(p)
	lastAsk[p] = nil
end)

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
	if not bought then
		return
	end
	for _, item in Config.Items do
		if item.Id == passId and Config.Owned(item) then
			player:SetAttribute("Pass_" .. item.Key, true)
		end
	end
	applyBundles(player)
end)

remote.OnServerEvent:Connect(function(player: Player, kind: unknown, key: unknown)
	if kind ~= "Buy" or typeof(key) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAsk[player] or -math.huge) < 1 then
		return
	end
	lastAsk[player] = now
	local item = Config.ByKey[key]
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS: the card's key buys this player's next level; a
	-- level pass is prompted only when it is the next one (the levels go in order in the game)
	if item and item.Levels then
		local nextKey = ShopPrice.NextTokenKey(player)
		if not nextKey then
			remote:FireClient(player, "Refused", "You have every level")
			return
		end
		item = Config.ByKey[nextKey]
	elseif item and item.Family and player:GetAttribute("Pass_" .. item.Key) ~= true and ShopPrice.NextTokenKey(player) ~= item.Key then
		remote:FireClient(player, "Refused", "Buy the levels in order")
		return
	end
	-- every refusal is told to the player (Agent A, 2026-11-22: they were silent); no purchase logic changed
	if not item or not Config.OnSale(item) then
		remote:FireClient(player, "Refused", "Not for sale yet")
		return -- not for sale yet: the window shows COMING SOON
	end
	if item.Kind == "Pass" then
		if player:GetAttribute("Pass_" .. item.Key) == true then
			remote:FireClient(player, "Refused", "You already own it")
			return
		end
		-- (A, 2026-11-24) a bundle whose every pass is already owned would give nothing
		if item.Includes then
			local missing = false
			for _, key in item.Includes do
				if player:GetAttribute("Pass_" .. key) ~= true then
					missing = true
				end
			end
			if not missing then
				remote:FireClient(player, "Refused", "You own every pass in it")
				return
			end
		end
		MarketplaceService:PromptGamePassPurchase(player, item.Id)
	elseif not PlayerData.CanSpend(player) then
		-- (B, 2026-11-27, save data v2) products and boosts only once the save is loaded and this server's (Cloud, or
		-- Studio Memory): the receipt of a save that is loading, failed or moved could not be written
		remote:FireClient(player, "Refused", if PlayerData.Mode(player) == "Loading" then "Your progress is still loading" else "Purchases wait until your progress is saved")
		return
	elseif item.Grant and item.Grant.Tokens and item.Kind == "Product" and tokenPackRefusal(player) ~= nil then
		-- (B, 2026-11-27, release review #5) was only InGame ~= true; now the whole active-heist rule
		remote:FireClient(player, "Refused", tokenPackRefusal(player))
		return -- token packs: in the heist only (B, 2026-11-21)
	elseif item.Kind == "Boost" and boostPastCap(player, item) then
		remote:FireClient(player, "Refused", "You have the most 2x boost time already") -- (B, 2026-11-27, save data v2)
		return
	elseif item.Grant and item.Grant.Spins and player:GetAttribute("WheelPaid") ~= true then
		-- (B, 2026-11-28, spin wheel) paid random items only where PolicyService allows them (WheelService sets
		-- WheelPaid at join; not set yet or failed = not allowed)
		remote:FireClient(player, "Refused", "Spins can't be bought on this account")
		return
	elseif item.Grant and item.Grant.Revive then
		-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive) the REVIVE: only while knocked out and under the heist's
		-- limit; the knock-out waits while Roblox's window is open (Systems/ReviveShop)
		local why = ReviveShop.BuyRefusal(player)
		if why then
			remote:FireClient(player, "Refused", why)
			return
		end
		ReviveShop.PromptOpening(player)
		-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) a window that cannot open must not leave the knock-out on
		-- hold (PromptOpening holds it for up to PayHold s)
		local opened, why2 = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, item.Id)
		if not opened then
			warn("[RobuxShop] the REVIVE window did not open: " .. tostring(why2))
			ReviveShop.PromptFailed(player)
			remote:FireClient(player, "Refused", "The purchase window could not open")
		end
	elseif item.Grant and item.Grant.MaxTool then
		-- (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) the MAX TOOL: refused at prompt time only
		local why = MaxToolShop.BuyRefusal(player)
		if why then
			remote:FireClient(player, "Refused", why)
			return
		end
		local opened, why2 = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, item.Id)
		if not opened then
			warn("[RobuxShop] the MAX TOOL window did not open: " .. tostring(why2))
			remote:FireClient(player, "Refused", "The purchase window could not open")
		end
	elseif item.Grant and item.Grant.Piggy then
		-- (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot) the PIGGY POP: refused at prompt time only (in a running
		-- heist, after the tutorial, none saved: Systems/PiggyPopShop)
		local why = PiggyPopShop.BuyRefusal(player)
		if why then
			remote:FireClient(player, "Refused", why)
			return
		end
		local opened, why2 = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, item.Id)
		if not opened then
			warn("[RobuxShop] the PIGGY POP window did not open: " .. tostring(why2))
			remote:FireClient(player, "Refused", "The purchase window could not open")
		end
	elseif RACK_V2 and MatchToolShop and item.Grant and item.Grant.MatchTool then
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) the INSTANT (THIS MATCH ONLY): refused at prompt time only; the
		-- window is marked open first, so the token BUY of that tool waits while it is up (MatchToolShop.IsPromptOpen)
		local toolId = item.Grant.MatchTool
		local why = MatchToolShop.BuyRefusal(player, toolId)
		if why then
			remote:FireClient(player, "Refused", why)
			return
		end
		MatchToolShop.PromptOpening(player, toolId)
		local opened, why2 = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, item.Id)
		if not opened then
			warn("[RobuxShop] the INSTANT window did not open: " .. tostring(why2))
			MatchToolShop.PromptFailed(player, toolId)
			remote:FireClient(player, "Refused", "The purchase window could not open")
		end
	elseif item.Grant and type(item.Grant.Canes) == "number" then
		-- (B, 2026-12-20, record B-2026-12-20-xmas-build) a CHRISTMAS CANE PACK: refused at prompt time only (XmasCrates,
		-- required here and protected: missing or broken, never prompted)
		local m = script.Parent:WaitForChild("Systems"):FindFirstChild("XmasCrates")
		local okReq, Crates = false, nil
		if m then
			okReq, Crates = pcall(require, m)
		end
		local why = if okReq and type(Crates) == "table" then Crates.PackRefusal(player) else "Not available yet"
		if why then
			remote:FireClient(player, "Refused", why)
			return
		end
		local opened, why2 = pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, item.Id)
		if not opened then
			warn("[RobuxShop] the CANE PACK window did not open: " .. tostring(why2))
			remote:FireClient(player, "Refused", "The purchase window could not open")
		end
	elseif Config.ReceiptsReady then
		MarketplaceService:PromptProductPurchase(player, item.Id)
	else
		remote:FireClient(player, "Refused", "Not available yet")
	end
end)

-- ===== developer products and boosts (bound only when saved data exists) =====
-- The grant must be saved together with the PurchaseId before PurchaseGranted is returned, so a receipt that Roblox sends
-- again (it retries until granted) is never paid out twice: Systems/ShopPerks.GrantProduct (PlayerData.GrantPurchase).
-- A receipt Roblox has charged is never refused: what cannot be given and saved now answers NotProcessedYet, and Roblox
-- sends it again (at the next join or purchase).
-- (B, 2026-12-18) forced (Studio's ShopTestReceipt by key, RACK V2 only): the item to grant; Roblox never passes it
local function processReceipt(receipt: { [string]: any }, forced: any?): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- Roblox tries again when they come back
	end
	local item = if RACK_V2 then forced else nil
	for _, it in Config.Items do
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: a row not created on Roblox yet (Id 0, the INSTANT rows
		-- until the user's OK) never matches a receipt
		if RACK_V2 and (forced ~= nil or it.Id <= 0) then
			continue
		end
		if it.Kind ~= "Pass" and it.Id == receipt.ProductId then
			item = it
		end
	end
	if not item then
		-- (A, 2026-11-30) said in the log: a product that exists on Roblox but not in RobuxShopConfig is never granted
		warn("[RobuxShop] a receipt for a product id that is not in RobuxShopConfig: " .. tostring(receipt.ProductId) .. " (" .. tostring(receipt.PurchaseId) .. ")")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- (B, 2026-11-27, save data v2) the whole receipt goes along: its PurchaseLog entry (Key, ProductId, Robux =
	-- CurrencySpent, Where) is written with the PurchaseId. GrantProduct may wait for a save still loading (up to 60 s).
	local ok, saved = pcall(ShopPerks.GrantProduct, player, item, tostring(receipt.PurchaseId), receipt)
	if ok and saved then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	if not ok then
		warn("[RobuxShop] the grant of " .. tostring(receipt.PurchaseId) .. " stopped: " .. tostring(saved))
	end
	if player.Parent then -- (save data v2: it may have waited; the player may have left)
		remote:FireClient(player, "Pending") -- (Agent A, 2026-11-22) Roblox retries; the player is told it is on its way
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

if Config.ReceiptsReady then
	MarketplaceService.ProcessReceipt = processReceipt
end

-- (B, 2026-11-27, save data v2) the RobuxShopSetGrant bindable is gone (approved save design): nothing called it, and
-- any server script could have swapped the grant; the grant is always ShopPerks.GrantProduct

-- Studio test (B, 2026-11-21): give a product by key, as a receipt would, with a fresh fake PurchaseId
if game:GetService("RunService"):IsStudio() then
	local test = Instance.new("BindableFunction")
	test.Name = "ShopTestGrant"
	local n = 0
	test.OnInvoke = function(player: Player, key: string, purchaseId: string?)
		if not PlayerData.UsingStudioStore then
			return "live store: refused" -- (B, 2026-11-27) fake grants never reach WH_Player_v1
		end
		local item = Config.ByKey[key]
		if not item or item.Kind == "Pass" then
			return "not a product"
		end
		n += 1
		local id = purchaseId or ("STUDIO-" .. tostring(os.time()) .. "-" .. n)
		return ShopPerks.GrantProduct(player, item, id), id
	end
	test.Parent = game:GetService("ServerStorage")
	-- (B, 2026-11-21, record B-2026-11-21-robux-shop-bundle-test) the whole receipt path with a real product id, as Roblox
	-- would call it: returns the decision's name (PurchaseGranted / NotProcessedYet) and the PurchaseId used
	local receiptTest = Instance.new("BindableFunction")
	receiptTest.Name = "ShopTestReceipt"
	receiptTest.OnInvoke = function(player: Player, productId: number, purchaseId: string?)
		if not PlayerData.UsingStudioStore then
			return "live store: refused" -- (B, 2026-11-27) fake receipts never reach WH_Player_v1
		end
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: an INSTANT key ("MatchTool_LuckyDie") instead of a product
		-- id, for the rows not created on Roblox yet (Id 0); the rest of the path is the receipt's
		local forced: any = nil
		if RACK_V2 and typeof(productId) == "string" then
			forced = Config.ByKey[productId :: any]
			if not forced or forced.Kind == "Pass" or not (forced.Grant and forced.Grant.MatchTool) then
				return "not an INSTANT key"
			end
		end
		n += 1
		local id = purchaseId or ("STUDIO-R-" .. tostring(os.time()) .. "-" .. n)
		local decision = processReceipt({ PlayerId = player.UserId, ProductId = if forced then forced.Id else productId, PurchaseId = id, CurrencySpent = 0 }, forced)
		return decision.Name, id
	end
	receiptTest.Parent = game:GetService("ServerStorage")
end
