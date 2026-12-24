--!strict
-- ReviveShop (Agent A, 2026-11-29, record A-2026-11-29-robux-revive; user: "puoi anche aggiungere un opzione a robux per
-- resuscitare se si muore?", then: 25 R$, at most 3 a heist, up on the spot with full health, the bag kept and a 5 s
-- shield, 10 s on screen, also while a teammate could revive; and "togli la vita extra": HARD / IMPOSSIBLE have none now).
-- The REVIVE developer product (Shared/RobuxShopConfig key "Revive", Shared/CrewConfig.RobuxRevive).
--   * Knock-out: Systems/LifeSystem holds a lethal hit as DOWNED (alive at 1 HP, flat, ignored by enemies, the bag kept).
--     A teammate up: their 30 s revive as before. Nobody up: held OfferSeconds (DownedSolo) only while this player can
--     still get back up here (a saved revive, or the product on sale with the save loaded), else out at once as before.
--   * Player attributes: ReviveCanBuy = the REVIVE may be bought now; ReviveLeft / ReviveMax = revives left in this heist;
--     RevivePaying = Roblox's purchase window is open. StarterPlayerScripts/ReviveClient draws the card.
--   * Buy: Remotes.RobuxShop ("Buy", "Revive") -> RobuxShopService asks BuyRefusal (prompt-time rules only), then
--     PromptOpening holds the knock-out (at most PayHold s past the first opening). PromptProductPurchaseFinished (never a
--     grant) gives the rest of the time back when cancelled, or waits ReceiptWait s for the receipt when bought.
--   * Receipt: ShopPerks.GrantProduct writes one ReviveCredit with the PurchaseId (PlayerData.GrantPurchase, one write),
--     then calls AfterGrant: still knocked out and under the limit -> the credit is used and the player gets back up;
--     otherwise it stays saved and gets them up at their next knock-out (any heist). A receipt is never refused.
--   * Saved revives are used CreditDelay s after a knock-out; they count toward MaxPerHeist.
--   * Remotes.Revive (client -> server): ("GiveUp") ends a knock-out nobody can revive (DownedSolo), never while Roblox's
--     window is open.
--   * Limit: MaxPerHeist per UserId on this server (a match server holds one heist; a rejoin keeps the count).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RR = require(Shared:WaitForChild("CrewConfig")).RobuxRevive
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig"))
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local LoopState = require(script.Parent:WaitForChild("LoopState"))

local ReviveShop = {}

type Pay = { Remaining: number, Deadline: number }
local used: { [number]: number } = {} -- UserId -> revives used in this heist (this server)
local paying: { [Player]: Pay } = {} -- Roblox's purchase window was opened during this knock-out
local creditWait: { [Player]: boolean } = {}
-- (Agent A, 2026-12-17, record A-2026-12-16-fix-free-revive; readiness S7, user-approved mockup) the first knock-down of a
-- player's first heist (career HeistsPlayed 0, counted at a heist's end) is a free revive: no Robux card (attribute
-- ReviveFree), up after FreeFirst.AutoSeconds or at once on GET UP (Remotes.Revive "FreeUp"). The PlayerData Seen flag
-- FreeFirst.Flag is marked at that knock-down, so a rejoin never gets it again. Not counted in MaxPerHeist.
local FREE = RR.FreeFirst

local function item(): any
	return ShopConfig.ByKey[RR.Key]
end

local function onSale(): boolean
	local it = item()
	return it ~= nil and ShopConfig.OnSale(it)
end

local function left(player: Player): number
	return math.max(0, RR.MaxPerHeist - (used[player.UserId] or 0))
end

local function heistOver(): boolean
	return LifeSystem.IsGameOver() or LoopState.IsCompleted()
end

-- (A, 2026-12-17) the free first revive is still this player's (first heist, flag not set, the save this server's)
local function freeEligible(player: Player): boolean
	if not RR.Enabled or not FREE or not FREE.Enabled or heistOver() or not PlayerData.CanSpend(player) then
		return false
	end
	return not PlayerData.IsSeen(player, FREE.Flag) and (PlayerData.GetStats(player).HeistsPlayed or 0) == 0
end

-- the prompt-time rule (RobuxShopService "Buy"): knocked out now, under the heist's limit, on sale, the save this server's
function ReviveShop.BuyRefusal(player: Player): string?
	if not RR.Enabled or not onSale() then
		return "Not for sale yet"
	elseif not LifeSystem.IsDowned(player) or heistOver() then
		return "A revive is for when you are knocked out"
	elseif player:GetAttribute("ReviveFree") == true or freeEligible(player) then
		return "Your free revive is getting you up" -- (A, 2026-12-17) no Robux card on the free first revive
	elseif left(player) <= 0 then
		return string.format("No revives left in this heist (%d max)", RR.MaxPerHeist)
	elseif PlayerData.GetReviveCredit(player) > 0 then
		-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) a saved revive gets the player up CreditDelay s after
		-- the knock-out (OnDowned below): no purchase is offered meanwhile (the card showed for that second)
		return "Your saved revive is getting you up"
	elseif not PlayerData.CanSpend(player) then
		return "Purchases wait until your progress is saved"
	end
	return nil
end

-- LifeSystem's offer hook (before and during a knock-out with nobody up): can this player still get back up here?
local function eligible(player: Player): boolean
	if freeEligible(player) then
		return true -- (A, 2026-12-17) the free first revive holds the knock-out too
	end
	if not RR.Enabled or heistOver() or left(player) <= 0 then
		return false
	end
	return PlayerData.GetReviveCredit(player) > 0 or (onSale() and PlayerData.CanSpend(player))
end

local function publish(player: Player)
	if not player.Parent then
		return
	end
	local n = left(player)
	if player:GetAttribute("ReviveLeft") ~= n then
		player:SetAttribute("ReviveLeft", n)
	end
	if player:GetAttribute("ReviveMax") ~= RR.MaxPerHeist then
		player:SetAttribute("ReviveMax", RR.MaxPerHeist)
	end
	local can = LifeSystem.IsDowned(player) and ReviveShop.BuyRefusal(player) == nil
	if (player:GetAttribute("ReviveCanBuy") == true) ~= can then
		player:SetAttribute("ReviveCanBuy", if can then true else nil)
	end
end

-- one saved revive used now: knocked out, under the limit, the heist on. No yield between the checks, the revive and the
-- take, so a saved revive is never spent without getting the player up.
local function useCredit(player: Player): boolean
	if not RR.Enabled or not LifeSystem.IsDowned(player) or heistOver() or left(player) <= 0 then
		return false
	end
	if PlayerData.GetReviveCredit(player) <= 0 then
		return false
	end
	if not LifeSystem.SelfRevive(player, RR.Shield) then
		return false
	end
	if not PlayerData.TakeReviveCredit(player) then
		warn("[ReviveShop] a revive was used but its credit could not be taken: " .. player.Name)
	end
	used[player.UserId] = (used[player.UserId] or 0) + 1
	paying[player] = nil
	player:SetAttribute("RevivePaying", nil)
	publish(player)
	return true
end

-- (A, 2026-12-17) the free first revive: up where they lie, like a bought one (no Robux, not counted in MaxPerHeist)
local function useFree(player: Player): boolean
	if player:GetAttribute("ReviveFree") ~= true or not LifeSystem.IsDowned(player) or heistOver() then
		return false
	end
	if not LifeSystem.SelfRevive(player, RR.Shield) then
		return false
	end
	player:SetAttribute("ReviveFree", nil)
	publish(player)
	return true
end

-- after ShopPerks.GrantProduct saved a REVIVE with its PurchaseId (never before that write)
function ReviveShop.AfterGrant(player: Player)
	paying[player] = nil
	if not player.Parent then
		return
	end
	player:SetAttribute("RevivePaying", nil)
	if not useCredit(player) then
		-- no longer knocked out, the heist is over or the limit is reached: it waits for the next knock-out
		LoopState.Notify(player, "REVIVE SAVED: IT GETS YOU UP AT YOUR NEXT KNOCK-OUT", "good")
		publish(player)
	end
end

-- RobuxShopService opens Roblox's purchase window: the knock-out waits (at most PayHold s past the first opening)
function ReviveShop.PromptOpening(player: Player)
	local untilAt = LifeSystem.DownedInfo(player)
	if not untilAt then
		return
	end
	local now = workspace:GetServerTimeNow()
	local p = paying[player]
	if not p then
		local remaining = math.max(3, untilAt - now)
		p = { Remaining = remaining, Deadline = now + RR.PayHold + remaining }
		paying[player] = p
	end
	LifeSystem.SetDownedUntil(player, math.min(now + RR.PayHold, p.Deadline))
	player:SetAttribute("RevivePaying", true)
end

-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) RobuxShopService could not open Roblox's window (the call
-- threw): the knock-out gets its remaining time back, as when the player closes the window without buying
function ReviveShop.PromptFailed(player: Player)
	local p = paying[player]
	player:SetAttribute("RevivePaying", nil)
	if not p or not LifeSystem.IsDowned(player) then
		return
	end
	local now = workspace:GetServerTimeNow()
	LifeSystem.SetDownedUntil(player, math.min(now + p.Remaining, p.Deadline))
end

-- (only the timer: a purchase is granted by its receipt alone)
MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
	local it = item()
	if not it or productId ~= it.Id then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local p = if player then paying[player] else nil
	if not player or not p or not LifeSystem.IsDowned(player) then
		return
	end
	local now = workspace:GetServerTimeNow()
	if bought then
		LifeSystem.SetDownedUntil(player, now + RR.ReceiptWait) -- the receipt is on its way
	else
		player:SetAttribute("RevivePaying", nil)
		LifeSystem.SetDownedUntil(player, math.min(now + p.Remaining, p.Deadline))
	end
end)

LifeSystem.SetOfferHook(eligible)
LifeSystem.OnDowned(function(player: Player)
	publish(player)
	if freeEligible(player) then
		-- (A, 2026-12-17) the free first revive: the flag is saved now, at the knock-down
		PlayerData.MarkSeen(player, FREE.Flag)
		PlayerData.SaveSoon(player)
		player:SetAttribute("ReviveFree", true)
		publish(player)
		task.delay(FREE.AutoSeconds, function()
			if player.Parent then
				useFree(player)
			end
		end)
		return
	end
	if creditWait[player] or PlayerData.GetReviveCredit(player) <= 0 or left(player) <= 0 then
		return
	end
	creditWait[player] = true
	task.delay(RR.CreditDelay, function()
		creditWait[player] = nil
		if player.Parent and useCredit(player) then
			LoopState.Notify(player, "SAVED REVIVE USED!", "good")
		end
	end)
end)

local function watch(player: Player)
	publish(player)
	player:GetAttributeChangedSignal("Downed"):Connect(function()
		if player:GetAttribute("Downed") ~= true then
			paying[player] = nil
			player:SetAttribute("RevivePaying", nil)
			player:SetAttribute("ReviveFree", nil) -- (A, 2026-12-17)
		end
		publish(player)
	end)
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	task.spawn(watch, p)
end
Players.PlayerRemoving:Connect(function(p)
	paying[p] = nil
	creditWait[p] = nil
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	local r = remotes:FindFirstChild("Revive")
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = "Revive"
		r.Parent = remotes
	end
	(r :: RemoteEvent).OnServerEvent:Connect(function(player: Player, kind: unknown)
		if kind == "FreeUp" then
			useFree(player) -- (A, 2026-12-17) GET UP on the free first revive
			return
		end
		if kind ~= "GiveUp" or player:GetAttribute("RevivePaying") == true then
			return
		end
		local _, solo = LifeSystem.DownedInfo(player)
		if solo then
			LifeSystem.GiveUp(player)
		end
	end)
end)

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only: the revives used in this heist, kept in a continued one
function ReviveShop.Used(userId: number): number
	return used[userId] or 0
end
function ReviveShop.SeedUsed(player: Player, n: any)
	if type(n) == "number" and n == n and n > 0 then
		used[player.UserId] = math.min(math.floor(n), RR.MaxPerHeist)
	end
	publish(player)
end

return ReviveShop
