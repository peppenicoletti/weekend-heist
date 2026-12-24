--!strict
-- ShopPerks (Agent B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks): what the Robux shop's passes and products do.
-- User 2026-11-21 (prices on the Creator Dashboard; the shop reads them live):
--   STARTER PACK 79 (once: 100 gems, 1 h of 2x tokens, STARTER tag) - VIP 299 (20% off every tool, bag and weapon:
--   Shared/ShopPrice; a VIP badge (removed 2026-12-08); one skill-tree branch maxed free: TalentSystem; every heist starts with the Lucky Die,
--   and since 2026-12-07 the Gym Duffel equipped: VipBags, LoopState.GrantBags)
--   - 2x TOKENS 199 - 2x MONEY 199 (they stack, and with a boost: x8, no cap) - INSTANT BURN 89 - AUTO SELL 89 -
--   AUTO GRAB 59 - BIG BAG 89 (every bag x2). Products: token packs 25,000 / 100,000 / 350,000 tokens (in the heist only;
--   they were minutes of the heist's income until the user's "togli le robe dei minuti e alza i token", 2026-11-21), gem
--   packs 60 / 200 / 600 / 1,300, 2x boosts 15 / 30 / 60 minutes of heist time.
-- Pass ownership: Shared/ShopPrice.HasPass (player attribute Pass_<Key> from RobuxShopService; Studio test flag
-- ReplicatedStorage DevPasses = "VIP,DoubleTokens").
-- Hooks set from here: LoopState.SetTokenMultiplier (TOKEN LEVELS, boost), MachineSystem.SetPerkHooks (2x MONEY, INSTANT
-- BURN); TalentService composes BIG BAG with the Bigger Bag talent (BagMultiplier).
-- Products: GrantProduct(player, item, purchaseId) gives it through PlayerData.GrantPurchase (once per PurchaseId, saved
-- before RobuxShopService answers PurchaseGranted).
-- Player attribute: BoostLeft (s).
-- (B, 2026-11-27, save data v2; Vault "Save Data Design") GrantProduct waits for a save still loading (a receipt Roblox
-- re-sends at join) and writes a PurchaseLog entry with the PurchaseId. A token pack whose receipt arrives with no heist on
-- for the player (lobby, out, game over, won) becomes TokenCredit in that same write, paid into the next heist they play
-- (payCredit, once a second). The STARTER PACK gift goes through GrantPurchase too (id "pass:StarterPack"):
-- StarterGiven, StarterGivenAt, the gift and a PurchaseLog entry in one SaveNow, the notice after it.
-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive) REVIVE (Grant.Revive): one ReviveCredit written with the
-- PurchaseId, then ReviveShop.AfterGrant gets the player up (knocked out now) or keeps it for their next knock-out.
-- (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) MAX TOOL (Grant.MaxTool): one MaxToolCredit written
-- with the PurchaseId, then MaxToolShop.AfterGrant starts it (the heist is on) or keeps it for the slot's USE.
-- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit; user: "nello starter pack aggiungi che SOLO PER UNA PARTITA, sara
-- disponibile startare con lucky dice e con gym duffel, SOLO PER LA PARTITA SUCCESSIVAMENTE STARTATA ALL'ACQUISTO") the
-- STARTER PACK gift also saves one start kit (PlayerData StarterKit, in the gift's write, with StarterKitAt = the
-- purchase's os.time()). The next heist started after the purchase begins with the Lucky Die and the Gym Duffel (the VIP's
-- tools and bags), then the kit is used up (starterKit). "Started" is this server's heist clock (CrewStats.Elapsed: a
-- rejoin into the same match or a continued saved heist keeps the first start), so a heist already running when the pack
-- was bought never counts. After the first heist's tutorial, as the VIP's; not once the heist is won.
-- Notices from the gifts go one after another (notifySoon): a banner shown in the same frame replaced the one before.
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool Capacity - Design)
-- RACK V2 (Shared/ReleaseFlags.RackV2; off: everything below runs as before, bags included):
--   * the bags are gone, so the VIP and the STARTER PACK start kit give the Lucky Die with its CAPACITY at max
--     (LoopState.GrantUpgradeLevel, VipCapacity) where they gave the Gym Duffel: same timing, same conditions;
--   * INSTANT (Grant.MatchTool, the rack viewer's Robux buy, THIS MATCH ONLY): one MatchToolCredit[toolId] written with
--     the PurchaseId, then MatchToolShop.AfterGrant gives the tool (the heist is on) or keeps it; a credit kept is paid into
--     the player's next heist by MatchToolShop.PayCredit, right after the token credit (gifts).
--     (B, 2026-12-19, record B-2026-12-18-rack-viewer) a weapon's INSTANT the same way: MatchToolCredit[weaponId] (tool and
--     weapon ids never collide), given by MatchToolShop through WeaponSystem.GrantInstant.
--   BIG BAG keeps its perk (BagMultiplier: x2 on the capacity, now every tool's).
-- (Agent A, 2026-12-22, record A-2026-12-22-monetization; user: "Costruiscilo") FOREVER RAKE (pass RakePass, HIGH ROLLER
-- gives it too): every heist starts with the BILL RAKE at max CAPACITY, with the VIP's timing and conditions.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopPrice = require(Shared:WaitForChild("ShopPrice"))
local Economy = require(Shared:WaitForChild("Economy"))
local TutorialConfig = require(Shared:WaitForChild("TutorialConfig"))
local LoopState = require(script.Parent.LoopState)
local MachineSystem = require(script.Parent.MachineSystem)
local VaultSystem = require(script.Parent.VaultSystem)
local PickupFx = require(script.Parent.PickupFx)
local PlayerData = require(script.Parent.PlayerData)
local ToolSystem = require(script.Parent.ToolSystem)
local TalentSystem = require(script.Parent.TalentSystem)
local LifeSystem = require(script.Parent.LifeSystem)
local RobuxShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) -- (B, 2026-11-27, save data v2) the STARTER PACK's amounts
local ReviveShop = require(script.Parent.ReviveShop) -- (A, 2026-11-29, record A-2026-11-29-robux-revive) the REVIVE
local CrewStats = require(script.Parent.CrewStats) -- (B, 2026-12-07) the heist's clock, for the STARTER PACK start kit
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true -- (B, 2026-12-18) RACK V2, see the header

local ShopPerks = {}

ShopPerks.Boost = 2 -- the 2x boost
ShopPerks.StarterGems = 100
ShopPerks.StarterBoostMinutes = 60
ShopPerks.VipTools = { "CashBucket", "LuckyDie" } -- (A, 2026-11-24) the Croupier Paddle left the game
-- (B, 2026-12-07, record B-2026-12-07-vip-gym-duffel; user: "per chi compra il vip, oltre a iniziare la partita con il lucky
-- dice, deve iniziare anche con la gym duffel, ovvero la terza bag") the Gym Duffel, equipped, and the bags before it (the
-- rack sells bags in order)
ShopPerks.VipBags = { "PocketPouch", "CashSatchel", "GymDuffel" }
ShopPerks.VipBag = "GymDuffel"
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user 2026-12-18: the Gym Duffel "becomes the Lucky Die with its CAPACITY
-- at max level") RACK V2 only: the upgrade raised in place of the bags above
ShopPerks.VipCapacity = { Id = "LuckyDieCapacity", Level = 3 }
-- FOREVER RAKE (A, 2026-12-22): the rake, the tools before it (order rule), its capacity (needs RACK V2)
ShopPerks.RakeTools = { "CashBucket", "LuckyDie", "BillRake" }
ShopPerks.RakeCapacity = { Id = "BillRakeCapacity", Level = 3 }
-- was { "CroupierPaddle", "CashBucket", "LuckyDie" } -- the Lucky Die and the tools before it (order rule)
ShopPerks.AutoGrab = { Every = 0.55, Radius = 10, Items = 6 } -- taller mountain (A 2026-11-22): 10.9 items a second, was 8 (0.5 s, 4 items); 8 items a second from the pile around the player (mountain x2, Agent A 2026-11-21: was 2 / 4 a second)
ShopPerks.AutoSell = { Every = 0.4, Gap = 1.5, FullShare = 0.02 } -- sells when the bag's free room is under 2%
-- (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card) the lineup after the genre research: AUTO BURN (key
-- AutoSell) also burns at once (it took in INSTANT BURN, now off sale); 2x GEMS doubles the gems earned in play
-- (LoopState.SetGemMultiplier; bought gems pass bought = true); FAST LEGS: TalentSystem.WalkSpeed (+30%); HIGH ROLLER
-- (every pass): Shared/ShopPrice.HasPass and RobuxShopService (Pass_<Key> of what it includes). 2x MONEY is off sale and
-- still pays its owners.
ShopPerks.Gems = 2

local IS_STUDIO = RunService:IsStudio()

-- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit) the gifts' notices one after another: a second LoopState.Notify
-- in the same frame replaced the first on the HUD (the banner has no queue; it holds 1.6 s plus its fades)
local NOTICE_GAP = 2.4
local noticeFreeAt: { [Player]: number } = {}
local function notifySoon(player: Player, text: string, kind: string?)
	local now = os.clock()
	local at = math.max(now, noticeFreeAt[player] or 0)
	noticeFreeAt[player] = at + NOTICE_GAP
	if at <= now then
		LoopState.Notify(player, text, kind)
	else
		task.delay(at - now, function()
			if player.Parent then
				LoopState.Notify(player, text, kind)
			end
		end)
	end
end

function ShopPerks.Has(player: Player, key: string): boolean
	return ShopPrice.HasPass(player, key)
end

local function inHeist(player: Player): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true and LifeSystem.IsActive(player)
end

-- (B, 2026-11-27, save data v2) this player's heist is on: started on the match, not out (eliminated / spectating), no
-- GAME OVER, not won (LoopState Completed), not in the lobby. It was RobuxShopService's tokenPackRefusal (release review
-- #5, same texts), moved here so the prompt and the receipt use one rule. Returns the refusal text; nil = the heist is on.
function ShopPerks.TokenPackRefusal(player: Player): string?
	if player:GetAttribute("InLobby") == true or player:GetAttribute("InGame") ~= true or not LifeSystem.IsStarted(player) then
		return "Token packs are sold in the heist"
	elseif LifeSystem.IsOut(player) then
		return "You are out: token packs are for the heist"
	elseif LifeSystem.IsGameOver() or LoopState.IsCompleted() then
		return "The heist is over"
	end
	return nil
end

local function heistOn(player: Player): boolean
	return ShopPerks.TokenPackRefusal(player) == nil
end

-- (B, 2026-11-27, release review #24b; user: "Sì, pausa") the paid 2x boost counts down only while the heist is really
-- being played: not once it is won (LoopState Completed), not during the victory scene (ReplicatedStorage.EndingScene),
-- not during an event cutscene. InCutscene is a player attribute the CLIENT sets, so the server never sees it: it reads
-- the event cutscene's own clock instead (EventState CutAt / CutLen, as MatchService does). The burn machine's short
-- upgrade cutscene is client-only and still counts.
local function cutsceneNow(): boolean
	local st = ReplicatedStorage:FindFirstChild("EventState")
	if not st then
		return false
	end
	local at, len = st:GetAttribute("CutAt"), st:GetAttribute("CutLen")
	if typeof(at) ~= "number" or at <= 0 or typeof(len) ~= "number" then
		return false
	end
	local t = workspace:GetServerTimeNow()
	return t >= at and t <= at + len
end

local function boostRuns(player: Player): boolean
	return inHeist(player) and not LoopState.IsCompleted() and ReplicatedStorage:FindFirstChild("EndingScene") == nil
		and player:GetAttribute("InCutscene") ~= true and not cutsceneNow()
end

-- ===== multipliers =====
function ShopPerks.BoostLeft(player: Player): number
	local p = PlayerData.Get(player)
	return if p then p.BoostSeconds or 0 else 0
end

function ShopPerks.TokenMultiplier(player: Player): number
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS: 1 + 0.2 per level pass owned (was x2 for 2x
	-- TOKENS, whose owners have all 5 levels: still x2); the paid boost doubles on top, as before
	local m = ShopPrice.TokenMultiplier(ShopPrice.TokenLevel(player))
	if ShopPerks.BoostLeft(player) > 0 then
		m *= ShopPerks.Boost
	end
	return m
end

-- 2x MONEY: the depositor is paid their own deposit once more (x their own multipliers, LoopState.GiveTokensTo)
function ShopPerks.ExtraPay(player: Player): number
	return if ShopPerks.Has(player, "DoubleMoney") then 1 else 0
end

function ShopPerks.Instant(player: Player): boolean
	return ShopPerks.Has(player, "InstantBurn") or ShopPerks.Has(player, "AutoSell") -- AUTO BURN (A, 2026-11-24)
end

-- 2x GEMS: gems earned in play (A, 2026-11-24)
-- (A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts) times ShopPerks.ExtraGemMultiplier when another
-- system sets it: Systems/Retention's WEEKEND RUSH (x2 on Saturday and Sunday UTC). Bought gems never pass here.
ShopPerks.ExtraGemMultiplier = nil :: ((Player) -> number)?
function ShopPerks.GemMultiplier(player: Player): number
	local m = if ShopPerks.Has(player, "DoubleGems") then ShopPerks.Gems else 1
	local extra = ShopPerks.ExtraGemMultiplier
	if extra then
		local ok, x = pcall(extra, player)
		if ok and typeof(x) == "number" and x == x and x > 0 and x < 100 then
			m *= x
		end
	end
	return m
end

-- BIG BAG: every bag x2 (TalentService multiplies it with the Bigger Bag talent)
function ShopPerks.BagMultiplier(player: Player): number
	return if ShopPerks.Has(player, "BigBag") then 2 else 1
end

-- ===== products (RobuxShopService's receipts) =====
-- (B, 2026-11-27, save data v2) where a purchase was made, for the PurchaseLog: "Outside" when the receipt says it was
-- not bought in the experience (ProductPurchaseChannel: the experience page, an ad reward...), else this server's kind
-- (ReplicatedStorage ServerKind, set by MatchFlow): "Match" or "Lobby"
local function purchasePlace(receipt: { [string]: any }?): string
	local ch = if receipt then receipt.ProductPurchaseChannel else nil
	if typeof(ch) == "EnumItem" and ch ~= Enum.ProductPurchaseChannel.InExperience then
		return "Outside"
	end
	return if ReplicatedStorage:GetAttribute("ServerKind") == "Match" then "Match" else "Lobby"
end

-- true = given and saved with its PurchaseId; false = Roblox tries again later
-- (B, 2026-11-27, save data v2) receipt (optional) = the Roblox receipt: the PurchaseLog entry (Key, ProductId, Robux =
-- CurrencySpent, Where, Grant) goes into the same write as the PurchaseId (PlayerData.GrantPurchase).
function ShopPerks.GrantProduct(player: Player, item: any, purchaseId: string, receipt: { [string]: any }?): boolean
	-- (B, 2026-11-27, save data v2) Roblox re-sends a pending receipt at join, while the save is still loading: wait for
	-- the load (PlayerData.WaitForLoad, up to 60 s) instead of answering "not yet" at once. Was: refused unless loaded.
	if PlayerData.Mode(player) == "Loading" then
		PlayerData.WaitForLoad(player)
	end
	if not player.Parent or not PlayerData.CanSpend(player) then
		return false -- gone, or the save is not loaded / not ours (Error, Lost, ReadOnly, Released): Roblox sends it again
	end
	local g = item.Grant or {}
	if item.Kind ~= "Boost" and g.Gems and not LoopState.GetPlayer(player) then
		return false -- gems go through LoopState (its HUD copy and the profile follow each other)
	end
	local note = ""
	local revive = false -- (A, 2026-11-29) a REVIVE: ReviveShop uses it after the write
	local maxTool = false -- (A, 2026-12-04) a MAX TOOL: MaxToolShop starts it after the write
	local piggy = false -- (A, 2026-12-13, record A-2026-12-13-throwable-slot) a PIGGY POP: PiggyPopShop tells the player after the write
	local matchTool: string? = nil -- (B, 2026-12-18) RACK V2 INSTANT: the tool MatchToolShop gives after the write
	local logEntry: { [string]: any } = {
		Key = item.Key, ProductId = if receipt then receipt.ProductId else item.Id,
		Robux = if receipt then receipt.CurrencySpent else nil, Where = purchasePlace(receipt), Grant = {},
	}
	local ok = PlayerData.GrantPurchase(player, purchaseId, function(p)
		if item.Kind == "Boost" then
			p.BoostSeconds = (p.BoostSeconds or 0) + (g.Minutes or 0) * 60
			note = string.format("2x TOKENS for %d more minutes!", g.Minutes or 0)
		elseif g.Gems then
			-- the profile's gems follow (LoopState.OnGemsChanged); bought: never doubled
			if LoopState.AddCurrency(player, 0, g.Gems, true) <= 0 then
				error("no gems were added") -- (B, 2026-11-27, save data v2) nothing given: the receipt stays pending
			end
			note = string.format("+%d gems!", g.Gems)
		elseif g.Tokens then
			if heistOn(player) and LoopState.GetPlayer(player) then
				LoopState.AddCurrency(player, g.Tokens, 0) -- a fixed amount, into the heist that is on (as before)
				logEntry.Grant = { Tokens = g.Tokens }
				note = string.format("+%s tokens!", Economy.Format(g.Tokens))
			elseif PlayerData.AddTokenCredit(p, g.Tokens) then
				-- (B, 2026-11-27, save data v2) no heist on (lobby, out, game over, won): kept as credit, written with the
				-- PurchaseId (the log's Grant.Credit is measured by PlayerData), paid into the next heist (payCredit).
				-- Was: given to a LoopState that is thrown away.
				note = string.format("+%s tokens saved for your next heist!", Economy.Format(g.Tokens))
			else
				error("the token credit was refused") -- nothing given: the receipt stays pending
			end
		elseif g.Revive then
			-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive) REVIVE: one saved revive, written with the PurchaseId;
			-- ReviveShop.AfterGrant uses it after this write (at once while knocked out, else at the next knock-out)
			if not PlayerData.AddReviveCredit(p, g.Revive) then
				error("the revive was refused") -- nothing given: the receipt stays pending
			end
			logEntry.Grant = { Revive = g.Revive }
			revive = true
		elseif g.MaxTool then
			-- (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) MAX TOOL: one saved MAX TOOL, written with the
			-- PurchaseId; MaxToolShop.AfterGrant starts it after this write (the heist is on), else the slot offers USE
			if not PlayerData.AddMaxToolCredit(p, g.MaxTool) then
				error("the max tool was refused") -- nothing given: the receipt stays pending
			end
			logEntry.Grant = { MaxTool = g.MaxTool }
			maxTool = true
		elseif g.Piggy then
			-- (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot) PIGGY POP: saved throws, written with the PurchaseId;
			-- PiggyPopShop.AfterGrant tells the player after this write (the slot then reads READY)
			if not PlayerData.AddPiggyCredit(p, g.Piggy) then
				error("the piggy pop was refused") -- nothing given: the receipt stays pending
			end
			logEntry.Grant = { Piggy = g.Piggy }
			piggy = true
		elseif g.Spins then
			-- (B, 2026-11-28, record B-2026-11-28-spin-wheel) LUCKY WHEEL spins, saved with the PurchaseId
			if not PlayerData.AddWheelSpins(p, g.Spins) then
				error("the wheel spins were refused") -- nothing given: the receipt stays pending
			end
			logEntry.Grant = { Spins = g.Spins }
			note = if g.Spins == 1 then "+1 PRIZE WHEEL SPIN!" else string.format("+%d PRIZE WHEEL SPINS!", g.Spins)
		elseif RACK_V2 and type(g.MatchTool) == "string" then
			-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) INSTANT (THIS MATCH ONLY): one saved credit of that tool, written
			-- with the PurchaseId; MatchToolShop.AfterGrant gives it after this write (the heist is on), else it waits for the
			-- next heist (PayCredit)
			if not PlayerData.AddMatchToolCredit(p, g.MatchTool, 1) then
				error("the instant tool was refused") -- nothing given: the receipt stays pending
			end
			logEntry.Grant = { MatchTool = 1, Note = g.MatchTool }
			matchTool = g.MatchTool
		elseif type(g.Canes) == "number" then
			-- (B, 2026-12-20, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q9) CHRISTMAS CANE PACK: paid
			-- canes, written with the PurchaseId. Not gated here (a LocalScript can prompt a product directly); PlayerData
			-- refuses them without UPDATE 1, and then nothing is written and the receipt stays pending (NotProcessedYet)
			if not PlayerData.AddPaidCanes(p, g.Canes) then
				error("the candy canes were refused") -- nothing given: the receipt stays pending
			end
			logEntry.Grant = { Canes = g.Canes }
			note = string.format("+%d CANDY CANES!", g.Canes)
		else
			-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; found by the Christmas session's review) a product whose grant
			-- this build does not know (a new key, or an INSTANT row while RackV2 is off) was marked granted with nothing
			-- given: now nothing is written and the receipt stays pending (NotProcessedYet), so a later build can give it
			error("no grant for " .. tostring(item.Key))
		end
	end, logEntry)
	if ok and note ~= "" then
		LoopState.Notify(player, note)
		ShopPerks.Publish(player)
	end
	if ok and revive then
		task.spawn(ReviveShop.AfterGrant, player) -- (A, 2026-11-29) only after the write
	end
	if ok and maxTool then
		-- (A, 2026-12-04) only after the write; required here (MaxToolShop needs ToolSystem / WeaponSystem, not ShopPerks)
		local MaxToolShop = require(script.Parent.MaxToolShop) :: any
		task.spawn(MaxToolShop.AfterGrant, player)
	end
	if ok and piggy then
		-- (A, 2026-12-13) only after the write; required here (PiggyPopShop needs VaultSystem, not ShopPerks)
		local PiggyPopShop = require(script.Parent.PiggyPopShop) :: any
		task.spawn(PiggyPopShop.AfterGrant, player)
	end
	if ok and RACK_V2 and matchTool then
		-- (B, 2026-12-18) only after the write; required here (MatchToolShop needs ToolSystem, not ShopPerks)
		local MatchToolShop = require(script.Parent.MatchToolShop) :: any
		task.spawn(MatchToolShop.AfterGrant, player, matchTool)
	end
	return ok
end

-- ===== attributes, tags =====
-- (B, 2026-12-08, record B-2026-12-08-starter-pack-auto-grab; user: "rimuovi dallo starter pack il nametag e anche il
-- VIP") no name tag over the head any more: neither STARTER (STARTER PACK) nor VIP. This only takes away a tag already on
-- a head. Was: a BillboardGui WH_ShopTag on the Head, "VIP" gold or "STARTER" lime, hidden from its owner.
local function tag(player: Player)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local old = head and head:FindFirstChild("WH_ShopTag")
	if old then
		old:Destroy()
	end
end

function ShopPerks.Publish(player: Player)
	local left = math.floor(ShopPerks.BoostLeft(player))
	if player:GetAttribute("BoostLeft") ~= left then
		player:SetAttribute("BoostLeft", left)
	end
end

-- a pass bought or (Studio) flagged: capacity, skill tree and tag follow at once
local function passesChanged(player: Player)
	LoopState.Republish(player)
	TalentSystem.Publish(player)
	TalentSystem.ApplyWalkSpeed(player) -- FAST LEGS (A, 2026-11-24)
	tag(player)
end

-- ===== the once-only and per-heist gifts =====
local function tutorialDone(player: Player): boolean
	local p = PlayerData.Get(player)
	return p ~= nil and (p.Tutorial or 0) >= TutorialConfig.Version
end

-- (B, 2026-11-27, save data v2) the STARTER PACK gift, once per account (StarterGiven, as before), now through
-- PlayerData.GrantPurchase with the fixed id STARTER_ID: StarterGiven, StarterGivenAt, the gift and a PurchaseLog entry
-- go into one write (SaveNow; was SaveSoon, so a crash before it gave the gift again), the gems count as bought, and the
-- notice shows after that write. The amounts come from RobuxShopConfig's StarterPack Grant (Gems, BoostMinutes).
local STARTER_ID = "pass:StarterPack"
local starterNext: { [Player]: number } = {} -- os.clock() of the next try; math.huge = running, or done this session
local function giveStarter(player: Player)
	if IS_STUDIO and not PlayerData.UsingStudioStore then
		return -- (B, 2026-11-27) Studio pass flags (DevPasses) never give the gift into the live save
	end
	local item: any = RobuxShopConfig.ByKey.StarterPack
	local sg: any = if item and type(item.Grant) == "table" then item.Grant else {}
	local gems: number = if type(sg.Gems) == "number" then sg.Gems else ShopPerks.StarterGems
	local minutes: number = if type(sg.BoostMinutes) == "number" then sg.BoostMinutes else ShopPerks.StarterBoostMinutes
	local given = false
	local saved = PlayerData.GrantPurchase(player, STARTER_ID, function(p)
		if p.StarterGiven then
			return -- given already (another server, a v1 save)
		end
		if not LoopState.GetPlayer(player) then
			error("no LoopState for the gems") -- before any change: nothing given
		end
		LoopState.AddCurrency(player, 0, gems, true) -- bought (A, 2026-11-24): never doubled
		p.BoostSeconds = (p.BoostSeconds or 0) + minutes * 60
		-- (B, 2026-12-07) the one-heist start kit, written with the gift (after the gems: an error above changes nothing
		-- here); only a heist started after now counts. It cannot be refused inside apply; never an error after the gems.
		if not PlayerData.AddStarterKit(p, os.time()) then
			warn("[ShopPerks] STARTER PACK: the start kit was refused for " .. player.Name)
		end
		p.StarterGiven = true
		p.StarterGivenAt = os.time()
		given = true
	end, { Key = "StarterPack", ProductId = if item then item.Id else nil, Where = purchasePlace(nil), Grant = { Note = "game pass gift", StarterKit = 1 } })
	if not player.Parent then
		return
	end
	if given then
		notifySoon(player, string.format("STARTER PACK: +%d gems and %d minutes of 2x tokens!", gems, minutes))
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: the kit's Gym Duffel is the Lucky Die's max CAPACITY now
		notifySoon(player, if RACK_V2 then "STARTER PACK: your next heist starts with the LUCKY DIE at MAX CAPACITY!"
			else "STARTER PACK: your next heist starts with the LUCKY DIE and the GYM DUFFEL!", "good")
		ShopPerks.Publish(player)
	end
	-- given (written now, or by the next save) or recorded before: never again this session; else try again in 30 s
	starterNext[player] = if given or saved then math.huge else os.clock() + 30
end

-- (B, 2026-11-27, save data v2) token credit (a token pack whose receipt came with no heist on) goes into the heist that
-- is on, once this player is in it with the save loaded (Cloud) and the tutorial done (as the VIP Lucky Die; the Studio
-- forced tutorial sets the tokens to 0 at its start). TakeTokenCredit sets the credit to 0 and the tokens go in with no
-- yield between, then the 0 is written at once (SaveNow, not the 3 s SaveSoon). Only if that write never lands (the
-- server dies, or the save moved to another server) is the credit still in the save, and the next heist pays it again.
local creditSaving: { [Player]: boolean } = {}
local function payCredit(player: Player)
	if creditSaving[player] or PlayerData.GetTokenCredit(player) <= 0 or not PlayerData.CanSpend(player) then
		return
	end
	if not heistOn(player) or not tutorialDone(player) or not LoopState.GetPlayer(player) then
		return
	end
	local n = PlayerData.TakeTokenCredit(player)
	if n <= 0 then
		return
	end
	LoopState.AddCurrency(player, n, 0) -- a fixed amount, as a pack bought in the heist
	notifySoon(player, string.format("TOKEN CREDIT: +%s tokens from your token pack!", Economy.Format(n)), "good")
	creditSaving[player] = true
	task.spawn(function()
		PlayerData.SaveNow(player)
		creditSaving[player] = nil
	end)
end

-- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit) the STARTER PACK start kit: in the next heist started after the
-- purchase (after the first heist's tutorial, not once it is won), the Lucky Die and the Gym Duffel as the VIP gets them,
-- once. "Started after": this server's heist clock began after StarterKitAt (CrewStats.Elapsed; a rejoin into the same
-- match or a continued saved heist keeps the first start), so the heist running when the pack was bought never counts.
-- The kit is used up only when it gave something (a VIP already has both: it waits), taken and written at once (SaveNow).
local kitSaving: { [Player]: boolean } = {}
local function starterKit(player: Player)
	if kitSaving[player] then
		return
	end
	local n, boughtAt = PlayerData.GetStarterKit(player)
	if n <= 0 or not heistOn(player) or not inHeist(player) or not tutorialDone(player) then
		return
	end
	local elapsed = CrewStats.Elapsed()
	if elapsed <= 0 or os.time() - elapsed <= boughtAt then
		return -- the heist clock has not started yet, or this heist started before the purchase
	end
	local tool = ToolSystem.Grant(player, ShopPerks.VipTools, "LuckyDie")
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: the Lucky Die's CAPACITY at max, after the die (no more bags)
	local bag = if RACK_V2 then LoopState.GrantUpgradeLevel(player, ShopPerks.VipCapacity.Id, ShopPerks.VipCapacity.Level)
		else LoopState.GrantBags(player, ShopPerks.VipBags, ShopPerks.VipBag)
	if not (tool or bag) or not PlayerData.TakeStarterKit(player) then
		return
	end
	notifySoon(player, if RACK_V2 then "STARTER PACK: this heist you start with the LUCKY DIE at MAX CAPACITY!"
		else "STARTER PACK: this heist you start with the LUCKY DIE and the GYM DUFFEL!", "good")
	kitSaving[player] = true
	task.spawn(function()
		PlayerData.SaveNow(player)
		kitSaving[player] = nil
	end)
end

local function gifts(player: Player)
	local p = PlayerData.Get(player)
	if not p or not PlayerData.CanSpend(player) or not LoopState.GetPlayer(player) then
		return
	end
	-- STARTER PACK: once per account
	if ShopPerks.Has(player, "StarterPack") and not p.StarterGiven and os.clock() >= (starterNext[player] or 0) then
		starterNext[player] = math.huge -- (B, 2026-11-27, save data v2) one try at a time (giveStarter yields)
		task.spawn(giveStarter, player)
	end
	-- (B, 2026-11-27, save data v2) a token credit goes into the heist that is on
	payCredit(player)
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: a Robux INSTANT tool kept for later goes into the heist that
	-- is on (MatchToolShop checks the heist, the tutorial and the tools)
	if RACK_V2 and tutorialDone(player) then
		(require(script.Parent.MatchToolShop) :: any).PayCredit(player)
	end
	-- VIP: every heist starts with the Lucky Die and (B, 2026-12-07) the Gym Duffel (after the first heist's tutorial)
	if ShopPerks.Has(player, "VIP") and inHeist(player) and tutorialDone(player) then
		local tool = ToolSystem.Grant(player, ShopPerks.VipTools, "LuckyDie")
		-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: the Gym Duffel became the Lucky Die's CAPACITY at max
		local bag = if RACK_V2 then LoopState.GrantUpgradeLevel(player, ShopPerks.VipCapacity.Id, ShopPerks.VipCapacity.Level)
			else LoopState.GrantBags(player, ShopPerks.VipBags, ShopPerks.VipBag)
		if RACK_V2 then
			if tool or bag then
				notifySoon(player, "VIP: you start with the LUCKY DIE at MAX CAPACITY!")
			end
		elseif tool and bag then
			notifySoon(player, "VIP: you start with the LUCKY DIE and the GYM DUFFEL!")
		elseif tool then
			notifySoon(player, "VIP: you start with the LUCKY DIE!")
		elseif bag then
			notifySoon(player, "VIP: you start with the GYM DUFFEL!")
		end
	end
	-- FOREVER RAKE (A, 2026-12-22): every heist starts with the BILL RAKE at max CAPACITY. It goes in hand only in place of
	-- a tool before it (the pass bought in a heist played with a better one: that one stays in hand)
	if ShopPerks.Has(player, "RakePass") and inHeist(player) and tutorialDone(player) then
		local inHand = LoopState.GetTool(player)
		local better = inHand ~= "Hand" and not table.find(ShopPerks.RakeTools, inHand)
		local tool = ToolSystem.Grant(player, ShopPerks.RakeTools, if better then nil else "BillRake")
		local cap = RACK_V2 and LoopState.GrantUpgradeLevel(player, ShopPerks.RakeCapacity.Id, ShopPerks.RakeCapacity.Level)
		if tool or cap then
			notifySoon(player, if RACK_V2 then "FOREVER RAKE: you start with the BILL RAKE at MAX CAPACITY!" else "FOREVER RAKE: you start with the BILL RAKE!")
		end
	end
	-- (B, 2026-12-07) STARTER PACK: the one-heist start kit (a VIP already has both: the kit waits, unused)
	starterKit(player)
end

-- ===== AUTO SELL: a full bag goes into the least busy burn machine, wherever the player is =====
local nextSell: { [Player]: number } = {}
local depositFx: RemoteEvent? = nil
local function autoSell(player: Player, now: number)
	if now < (nextSell[player] or 0) or not inHeist(player) then
		return
	end
	local data = LoopState.GetPlayer(player)
	local cap = LoopState.GetBagCapacity(player)
	if not data or data.Bag <= 0 or cap <= 0 or LoopState.GetBagFree(player) > cap * ShopPerks.AutoSell.FullShare then
		return
	end
	local folder = workspace:FindFirstChild("Casino") and workspace.Casino:FindFirstChild("BurnMachines")
	local best: Model? = nil
	local bestLoad = math.huge
	for _, m in (if folder then folder:GetChildren() else {}) do
		if m:IsA("Model") then
			local load = (m:GetAttribute("ItemsLeft") :: number?) or 0
			if load < bestLoad then
				best, bestLoad = m, load
			end
		end
	end
	if not best then
		return
	end
	local moved, items = MachineSystem.DepositInto(player, best, true)
	if moved > 0 and items then
		nextSell[player] = now + ShopPerks.AutoSell.Gap
		local counts = {}
		for kind in Economy.Kinds do
			counts[kind] = items[kind] or 0
		end
		local fx = depositFx or (ReplicatedStorage:FindFirstChild("Remotes") and ReplicatedStorage.Remotes:FindFirstChild("DepositFx")) :: RemoteEvent?
		depositFx = fx
		if fx then
			fx:FireAllClients(player, best, counts)
		end
	end
end

-- ===== AUTO GRAB: the pile's pieces around the player fly into the bag =====
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
local function autoGrab(player: Player)
	if not inHeist(player) or LoopState.GetBagFree(player) <= 0 then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	if #overlap.FilterDescendantsInstances == 0 then -- (B, 2026-12-17) the mountain was not built yet at Init
		local mf = VaultSystem.GetMountainFolder()
		if not mf then
			return
		end
		overlap.FilterDescendantsInstances = { mf }
	end
	local lift = Economy.ToolLift(LoopState.GetTool(player))
	local ids: { number } = {}
	local dist: { [number]: number } = {}
	for _, part in workspace:GetPartBoundsInRadius(root.Position, ShopPerks.AutoGrab.Radius, overlap) do
		local slot = part:GetAttribute("Slot")
		if part:GetAttribute("Grabbable") == true and typeof(slot) == "number" and Economy.LiftOfPart(part) <= lift then
			table.insert(ids, slot)
			dist[slot] = (part.Position - root.Position).Magnitude
		end
	end
	if #ids == 0 then
		return
	end
	table.sort(ids, function(a, b)
		return dist[a] < dist[b]
	end)
	local taken, kinds = VaultSystem.TakeSlots(player, ids, ShopPerks.AutoGrab.Items)
	if #taken > 0 then
		PickupFx.Send(player, taken, kinds)
	end
end

-- ===== the loop =====
local started = false
function ShopPerks.Init()
	if started then
		return
	end
	started = true
	LoopState.SetTokenMultiplier(ShopPerks.TokenMultiplier)
	MachineSystem.SetPerkHooks(ShopPerks.ExtraPay, ShopPerks.Instant)
	LoopState.SetGemMultiplier(ShopPerks.GemMultiplier) -- 2x GEMS (A, 2026-11-24)
	-- (B, 2026-12-17, Christmas update XU-02) the mountain's folder is built once the map is mounted (MapBoot): the filter
	-- is set when the folder exists, here or at the first AutoGrab sweep
	local mf = VaultSystem.GetMountainFolder()
	if mf then
		overlap.FilterDescendantsInstances = { mf }
	end
	local function watch(player: Player)
		player.AttributeChanged:Connect(function(name)
			if name:sub(1, 5) == "Pass_" then
				passesChanged(player)
			end
		end)
		player.CharacterAdded:Connect(function(char)
			char:WaitForChild("Head", 10)
			tag(player)
		end)
		if player.Character then
			task.spawn(tag, player)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		nextSell[p] = nil
		starterNext[p] = nil -- (B, 2026-11-27, save data v2)
		creditSaving[p] = nil
		kitSaving[p] = nil -- (B, 2026-12-07)
		noticeFreeAt[p] = nil
	end)
	if IS_STUDIO then
		ReplicatedStorage:GetAttributeChangedSignal("DevPasses"):Connect(function()
			for _, p in Players:GetPlayers() do
				passesChanged(p)
			end
		end)
	end
	-- once a second: boost time, gifts; AUTO SELL and AUTO GRAB faster
	task.spawn(function()
		local tick, grabAt = 0, 0
		while true do
			local dt = task.wait(0.1)
			local now = os.clock()
			tick += dt
			local second = tick >= 1
			if second then
				tick -= 1
			end
			local grab = now >= grabAt
			if grab then
				grabAt = now + ShopPerks.AutoGrab.Every
			end
			for _, player in Players:GetPlayers() do
				if ShopPerks.Has(player, "AutoSell") then
					autoSell(player, now)
				end
				if grab and ShopPerks.Has(player, "AutoGrab") then
					autoGrab(player)
				end
				if second then
					local p = PlayerData.Get(player)
					-- the boost runs only while the player is in the heist (not in the lobby or out)
					-- (B, 2026-11-27, #24b) and paused once the heist is won, in the victory scene and in event cutscenes
					if p and (p.BoostSeconds or 0) > 0 and boostRuns(player) then
						p.BoostSeconds = math.max(0, p.BoostSeconds - 1)
						PlayerData.Touch(player)
					end
					ShopPerks.Publish(player)
					gifts(player)
				end
			end
		end
	end)
end

return ShopPerks
