--!strict
-- MatchToolShop (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool
-- Capacity - Design; user 2026-12-18: "aggiungere anche la possibilità di comprare istant degli item utilizzando i robux";
-- decided: only the next item in order, this match only, the Bucket not sold, Black Market items need the lobby unlock).
-- The rack viewer's Robux INSTANT: a tool bought with Robux for THIS MATCH ONLY. It is owned for the heist being played,
-- as a tool bought with tokens is (ToolsOwned, the heist's own state); it is never saved as owned.
-- Only with Shared/ReleaseFlags.RackV2. Off: nothing requires this module (RobuxShopService, ShopPerks, ToolSystem and
-- WeaponSystem reach it only with RackV2), and if something did, every function refuses or does nothing and nothing is connected.
--   * Products: Shared/RobuxShopConfig "MatchTool_<ToolId>" (Grant.MatchTool = the tool id), LUCKY DIE to JACKPOT GAUNTLET.
--     A row whose Id is still 0 is never prompted ("Not for sale yet"). (B, 2026-12-18) The JACKPOT GAUNTLET's INSTANT is
--     refused while a MAX TOOL lend runs (Systems/MaxToolShop.Lend): "Wait for your MAX TOOL to end".
--   * (B, 2026-12-19, record B-2026-12-18-rack-viewer; user 2026-12-19: "aggiungi gli instant buy pure sulle armi") the
--     armory's weapons too: "MatchTool_<WeaponId>" (Grant.MatchTool = the weapon id), BASEBALL BAT to ROYAL FLUSH, same
--     rules (the weapon before it owned, the ROYAL FLUSH only after its Black Market unlock). WeaponSystem.BuyOrEquip
--     waits for an open window too; WeaponSystem.GrantInstant gives the weapon and the ones before it, in hand, owned
--     for this heist like a token buy. Tool and weapon ids never collide: "tool" / toolId below means either.
--   * Buy: Remotes.RobuxShop ("Buy", "MatchTool_<ToolId>") -> RobuxShopService asks BuyRefusal (prompt-time rules only), then
--     PromptOpening. While Roblox's window is open IsPromptOpen is true and ToolSystem.BuyOrEquip refuses the token BUY of
--     that tool, so one tool is never paid twice. PromptProductPurchaseFinished (never a grant) closes it, or keeps it
--     RECEIPT_WAIT s more when bought; an open window with no answer counts HOLD s at most. Player attribute MatchToolPaying = the tool id while it is open.
--   * Receipt: ShopPerks.GrantProduct writes one MatchToolCredit[toolId] with the PurchaseId (PlayerData, one write), then
--     AfterGrant gives it now when it can (a running heist, the tool not owned): the credit is taken, ToolSystem.Grant gives
--     the tool and the ones before it (the order rule), in hand, and the save is written at once. Otherwise the credit stays
--     saved and PayCredit (ShopPerks' once-a-second gifts, after the token credit) gives it in the player's next heist. A
--     receipt Roblox has charged is never refused.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any
local WeaponConfig = require(Shared:WaitForChild("Weapons"):WaitForChild("WeaponConfig")) :: any -- (B, 2026-12-19) weapons' INSTANT
local HAND = (require(Shared:WaitForChild("LoopConfig")) :: any).Upgrades.DefaultTool -- tool 1, not in ToolConfig, always owned
local LifeSystem = require(script.Parent:WaitForChild("LifeSystem")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local LoopState = require(script.Parent:WaitForChild("LoopState")) :: any
local ToolSystem = require(script.Parent:WaitForChild("ToolSystem")) :: any
local GearSystem = require(script.Parent:WaitForChild("GearSystem")) :: any

local MatchToolShop = {}
MatchToolShop.Enabled = RACK_V2
MatchToolShop.HOLD = 90 -- s: the most a window counts as open (a lost "finished" signal never blocks the token BUY for long)
MatchToolShop.RECEIPT_WAIT = 30 -- s: after "bought", until the receipt's grant (AfterGrant) closes it

type Open = { Tool: string, ProductId: number, Until: number }
local opening: { [Player]: Open } = {}
local saving: { [Player]: boolean } = {}

-- the product of this tool or (B, 2026-12-19) weapon (nil: not sold, e.g. the Hand or the Cash Bucket)
local function itemFor(toolId: any): any?
	if typeof(toolId) ~= "string" then
		return nil
	end
	local it = ShopConfig.ByKey[(ShopConfig.MatchToolPrefix or "MatchTool_") .. toolId]
	return if it and type(it.Grant) == "table" and it.Grant.MatchTool == toolId then it else nil
end

-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) an INSTANT item: its def and kind, "Tool" (ToolConfig) or "Weapon"
-- (WeaponConfig); nil when it is neither (the Hand: owns below asks ToolSystem)
local function lookup(id: any): (any?, string?)
	if typeof(id) ~= "string" then
		return nil, nil
	elseif ToolConfig.ById[id] then
		return ToolConfig.ById[id], "Tool"
	elseif WeaponConfig.ById[id] then
		return WeaponConfig.ById[id], "Weapon"
	end
	return nil, nil
end

-- (B, 2026-12-19) the item before this one on its own rack (the order rule; the Hand, tool 1, is not in ToolConfig)
local function previous(def: any, kind: string?): any?
	return if kind == "Weapon" then WeaponConfig.Weapons[def.Number - 1] else ToolConfig.ByNumber[def.Number - 1]
end

-- (B, 2026-12-19) Systems/WeaponSystem, required at call time like MaxToolShop (maxToolLent below): WeaponSystem requires
-- ToolSystem, and both reach this module. nil: it cannot load.
local function weaponSystem(): any?
	local ok, WeaponSystem = pcall(require, script.Parent:FindFirstChild("WeaponSystem") :: any)
	return if ok and type(WeaponSystem) == "table" then WeaponSystem else nil
end

-- (B, 2026-12-19) WeaponSystem.Owns as it answers; nil: no state for the player on this server (or no WeaponSystem)
local function weaponOwns(player: Player, id: string): boolean?
	local WS = weaponSystem()
	if not WS then
		return nil
	end
	local ok, v = pcall(WS.Owns, player, id)
	return if ok and type(v) == "boolean" then v else nil
end

local function owns(player: Player, id: string): boolean
	local _, kind = lookup(id)
	if kind == "Weapon" then
		return weaponOwns(player, id) == true -- (B, 2026-12-19)
	end
	local ok, v = pcall(ToolSystem.Owns, player, id)
	return ok and v == true
end

-- the heist is on for this player (ShopPerks.TokenPackRefusal's rule, without requiring ShopPerks) and the tutorial done
local function heistRefusal(player: Player): string?
	if player:GetAttribute("InLobby") == true or player:GetAttribute("InGame") ~= true or not LifeSystem.IsStarted(player) then
		return "INSTANT is for the heist"
	elseif LifeSystem.IsOut(player) then
		return "You are out: INSTANT is for the heist"
	elseif LifeSystem.IsGameOver() or LoopState.IsCompleted() then
		return "The heist is over"
	end
	local tut = player:GetAttribute("TutStep")
	if typeof(tut) == "number" and tut > 0 then
		return "Finish the tutorial first"
	end
	return nil
end

local function close(player: Player)
	opening[player] = nil
	if player.Parent and player:GetAttribute("MatchToolPaying") ~= nil then
		player:SetAttribute("MatchToolPaying", nil)
	end
end

-- the open window, nil once it is over (HOLD, or RECEIPT_WAIT after "bought")
local function openFor(player: Player): Open?
	local o = opening[player]
	if o and os.clock() >= o.Until then
		close(player)
		return nil
	end
	return o
end

local function expireLater(player: Player, o: Open)
	task.delay(math.max(0.1, o.Until - os.clock() + 0.05), function()
		if opening[player] == o then
			openFor(player)
		end
	end)
end

-- (B, 2026-12-18, RackV2) a MAX TOOL lend of this tool running (Systems/MaxToolShop: the JACKPOT GAUNTLET lent for 60 s,
-- never owned). Required here, at call time: MaxToolShop requires ToolSystem, which reaches this module.
local function maxToolLent(player: Player, toolId: string): boolean
	local ok, MaxToolShop = pcall(require, script.Parent:FindFirstChild("MaxToolShop") :: any)
	return ok and type(MaxToolShop) == "table" and toolId == MaxToolShop.TOOL and MaxToolShop.Lend(player) ~= nil
end

-- the prompt-time rule (RobuxShopService "Buy"); nil = Roblox's window may open
function MatchToolShop.BuyRefusal(player: Player, toolId: any): string?
	if not RACK_V2 then
		return "Not for sale yet"
	end
	local def, kind = lookup(toolId) -- (B, 2026-12-19) a tool or a weapon
	local it = itemFor(toolId)
	if not def or not it then
		return "Not for sale"
	elseif not ShopConfig.OnSale(it) then
		return "Not for sale yet"
	end
	local why = heistRefusal(player)
	if why then
		return why
	elseif owns(player, def.Id) then
		return string.format("You own the %s already", def.Name)
	end
	local before = previous(def, kind) -- (B, 2026-12-19) on its own rack
	-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) Shared/UpgradeHubFlag.On: any tool's INSTANT,
	-- not only the next one (the UPGRADES window v2 offers every tool not owned; giveNow gives the tools before it too).
	-- Weapons keep their order.
	if kind == "Tool" and (require(Shared:WaitForChild("UpgradeHubFlag")) :: any).On == true then
		before = nil
	end
	if before and not owns(player, before.Id) then
		return string.format("Buy the %s first", before.Name) -- the next tool in order only (the Hand counts as owned)
	elseif def.BlackMarket and not GearSystem.Owns(player, def.Id) then
		return string.format("Unlock the %s in the lobby's Black Market first", def.Name)
	elseif kind == "Tool" and maxToolLent(player, def.Id) then
		return "Wait for your MAX TOOL to end" -- (B, 2026-12-18, RackV2) the lent JACKPOT GAUNTLET is in hand: no INSTANT of it meanwhile
	elseif openFor(player) then
		return "Finish the Robux purchase first"
	elseif PlayerData.GetMatchToolCredit(player, def.Id) > 0 then
		return string.format("Your %s is on its way", def.Name)
	elseif not PlayerData.CanSpend(player) then
		return if PlayerData.Mode(player) == "Loading" then "Your progress is still loading" else "Purchases wait until your progress is saved"
	end
	return nil
end

-- Roblox's window for this tool is open (ToolSystem.BuyOrEquip refuses its token BUY meanwhile; (B, 2026-12-19) for a
-- weapon, WeaponSystem.BuyOrEquip)
function MatchToolShop.IsPromptOpen(player: Player, toolId: any): boolean
	if not RACK_V2 then
		return false
	end
	local o = openFor(player)
	return o ~= nil and o.Tool == toolId
end

-- RobuxShopService opens Roblox's window for this tool (after BuyRefusal said nil)
function MatchToolShop.PromptOpening(player: Player, toolId: any)
	local it = itemFor(toolId)
	if not RACK_V2 or not it then
		return
	end
	local o: Open = { Tool = toolId :: string, ProductId = it.Id, Until = os.clock() + MatchToolShop.HOLD }
	opening[player] = o
	player:SetAttribute("MatchToolPaying", toolId)
	expireLater(player, o)
end

-- the window could not open (PromptProductPurchase threw)
function MatchToolShop.PromptFailed(player: Player, _toolId: any)
	if RACK_V2 then
		close(player)
	end
end

-- the tool given now, if it can be: a running heist, the tool not owned, a saved credit. No yield between the checks, the
-- take and the grant, so a credit is never spent without the tool.
local function giveNow(player: Player, toolId: string): boolean
	local def, kind = lookup(toolId) -- (B, 2026-12-19) a tool or a weapon
	local WS: any = if kind == "Weapon" then weaponSystem() else nil -- (B, 2026-12-19) required before the checks
	if not def or heistRefusal(player) ~= nil or not LoopState.GetPlayer(player) then
		return false
	end
	-- owns(Hand) is true only once this server has the player's tools (the Hand is always owned), so Grant cannot miss;
	-- (B, 2026-12-19) a weapon: WeaponSystem.Owns is false (not nil) only once this server has the player's weapons
	if kind == "Weapon" then
		if not WS or weaponOwns(player, def.Id) ~= false or PlayerData.GetMatchToolCredit(player, def.Id) <= 0 then
			return false
		end
	elseif not owns(player, HAND) or owns(player, def.Id) or PlayerData.GetMatchToolCredit(player, def.Id) <= 0 then
		return false
	end
	local ids: { string } = {}
	for n = 1, def.Number do -- the tool and the ones before it (the order rule; the Hand, tool 1, is not in ToolConfig)
		local d = if kind == "Weapon" then WeaponConfig.Weapons[n] else ToolConfig.ByNumber[n] -- (B, 2026-12-19) or weapons
		if d then
			table.insert(ids, d.Id)
		end
	end
	if not PlayerData.TakeMatchToolCredit(player, def.Id) then
		return false
	end
	if kind == "Weapon" then
		-- (B, 2026-12-19) owned for this heist and in hand (WeaponSystem). GrantInstant marks the weapons owned first, so an
		-- error later (the held model) still leaves them given, and never stops ShopPerks' once-a-second loop
		local okG, why = pcall(WS.GrantInstant, player, ids, def.Id)
		if not okG then
			warn("[MatchToolShop] INSTANT " .. def.Id .. ": " .. tostring(why))
		end
	else
		ToolSystem.Grant(player, ids, def.Id)
	end
	LoopState.Notify(player, string.format("INSTANT: THE %s IS YOURS FOR THIS MATCH!", string.upper(def.Name)), "good")
	saving[player] = true
	task.spawn(function()
		PlayerData.SaveNow(player) -- the credit's take, written at once
		saving[player] = nil
	end)
	return true
end

-- after ShopPerks.GrantProduct saved an INSTANT credit with its PurchaseId (never before that write)
function MatchToolShop.AfterGrant(player: Player, toolId: any)
	if not RACK_V2 or not player.Parent or typeof(toolId) ~= "string" then
		return
	end
	local o = opening[player]
	if o and o.Tool == toolId then
		close(player)
	end
	if not giveNow(player, toolId) then
		-- (B, 2026-12-19, record B-2026-12-18-rack-viewer) review: the credit is in memory before the receipt's save, so
		-- ShopPerks' PayCredit may have given it while that save yielded: no SAVED notice for an item given already
		if owns(player, toolId) and PlayerData.GetMatchToolCredit(player, toolId) <= 0 then
			return
		end
		local def = lookup(toolId) -- (B, 2026-12-19) a tool or a weapon
		local name = if def then string.upper(def.Name) else "ITEM"
		LoopState.Notify(player, string.format("INSTANT %s SAVED: YOU GET IT IN YOUR NEXT HEIST", name), "good")
	end
end

-- (B, 2026-12-19) the order PayCredit tries the credits in: the tools, then the weapons, the highest of each first;
-- an unknown id last (never given)
local function creditRank(id: string): number
	local def, kind = lookup(id)
	return if def then (if kind == "Tool" then 1000 else 0) + def.Number else -1
end

-- ShopPerks' gifts, once a second: a saved INSTANT credit goes into the heist that is on (the highest tool first: it brings
-- the ones before it; one a second). (B, 2026-12-19) Weapons too, after the tools (creditRank).
function MatchToolShop.PayCredit(player: Player)
	if not RACK_V2 or saving[player] then
		return
	end
	local ids = PlayerData.MatchToolCredits(player)
	if #ids == 0 or heistRefusal(player) ~= nil then
		return
	end
	table.sort(ids, function(a: string, b: string): boolean
		return creditRank(a) > creditRank(b)
	end)
	for _, id in ids do
		if lookup(id) ~= nil and giveNow(player, id) then
			return
		end
	end
end

if RACK_V2 then
	-- (only the window's bookkeeping: a purchase is granted by its receipt alone)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
		local player = Players:GetPlayerByUserId(userId)
		local o = if player then opening[player] else nil
		if not player or not o or o.ProductId ~= productId then
			return
		end
		if bought then
			o.Until = os.clock() + MatchToolShop.RECEIPT_WAIT -- the receipt is on its way
			expireLater(player, o)
		else
			close(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(p: Player)
		opening[p] = nil
		saving[p] = nil
	end)
end

return MatchToolShop
