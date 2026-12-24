--!strict
-- ShopPrice (Agent B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks): who owns a Robux pass, and the price a player
-- pays for equipment. Shared by the server (the purchases) and the clients (the labels and prompts), so both show and take
-- the same number.
--   * HasPass(player, key): the player attribute Pass_<Key> (set by ServerScriptService/RobuxShopService from Roblox's
--     ownership); in Studio also the ReplicatedStorage attribute DevPasses = "VIP,DoubleTokens" (test flag).
--   * (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card) HIGH ROLLER (RobuxShopConfig item HighRoller,
--     Includes) counts as owning every pass it includes; AUTO BURN (key AutoSell) includes the old INSTANT BURN.
--   * (B, 2026-12-08, record B-2026-12-08-starter-pack-auto-grab) the same for a pass's Gives: the STARTER PACK counts
--     as owning AUTO GRAB.
--   * For(player, cost): the VIP pass takes 20% off every tool, bag and weapon (user 2026-11-21: "20% di sconti su TUTTI
--     gli equipment comprese le armi"); upgrades keep their price.
--   * (Agent A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades; user: "discount che arriva -30%", on everything
--     bought with tokens) the General upgrade DISCOUNT: player attribute Discount, in percent (0 .. 30; LoopState
--     publishes it like every upgrade's Stat). It comes off every token price: tools, bags and weapons in For (after
--     VIP's 20%) and every upgrade and bag level in Upgrade. Whole tokens, never below 1.
--   * (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS: TokenLevel(player) = the level passes TokenLv1-5
--	 owned (2x TOKENS and HIGH ROLLER give all 5), so a level bought out of order on the game's page still counts;
--	 TokenMultiplier(level) = 1 + 0.2 per level (x2 at 5, the old 2x TOKENS); NextTokenKey(player) = the first level not
--	 owned, the only one the game prompts (nil: all 5); TokenText(level) = "1.4X" / "2X" for the labels.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ShopPrice = {}

ShopPrice.VipDiscount = 0.20

local includedBy: { [string]: { string } }? = nil
local function bundles(): { [string]: { string } }
	if includedBy then
		return includedBy :: { [string]: { string } }
	end
	local map: { [string]: { string } } = {}
	local ok, cfg = pcall(require, ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RobuxShopConfig"))
	if ok and type(cfg) == "table" then
		for _, item in (cfg :: any).Items do
			for _, k in (item.Includes or {}) do
				map[k] = map[k] or {}
				table.insert(map[k], item.Key)
			end
			for _, k in (item.Gives or {}) do -- (B, 2026-12-08) STARTER PACK -> AUTO GRAB
				map[k] = map[k] or {}
				table.insert(map[k], item.Key)
			end
		end
	end
	includedBy = map
	return map
end

local function owns(player: Player, key: string): boolean
	if player:GetAttribute("Pass_" .. key) == true then
		return true
	end
	if RunService:IsStudio() then
		local dev = ReplicatedStorage:GetAttribute("DevPasses")
		if typeof(dev) == "string" then
			for k in dev:gmatch("[^,%s]+") do
				if k == key then
					return true
				end
			end
		end
	end
	return false
end

function ShopPrice.HasPass(player: Player, key: string): boolean
	if owns(player, key) then
		return true
	end
	for _, bundle in bundles()[key] or {} do
		if owns(player, bundle) then
			return true
		end
	end
	return false
end

function ShopPrice.DiscountOf(player: Player): number
	local d = player:GetAttribute("Discount")
	return if typeof(d) == "number" then math.clamp(d, 0, 90) / 100 else 0
end

function ShopPrice.Upgrade(player: Player, cost: number): number
	local d = ShopPrice.DiscountOf(player)
	if cost > 0 and d > 0 then
		return math.max(1, math.floor(cost * (1 - d) + 0.5))
	end
	return cost
end

function ShopPrice.For(player: Player, cost: number): number
	if cost > 0 and ShopPrice.HasPass(player, "VIP") then
		cost = math.max(1, math.floor(cost * (1 - ShopPrice.VipDiscount) + 0.5))
	end
	return ShopPrice.Upgrade(player, cost)
end

-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS (see the header)
ShopPrice.TokenLevelKeys = { "TokenLv1", "TokenLv2", "TokenLv3", "TokenLv4", "TokenLv5" }
ShopPrice.TokenStep = 0.2

function ShopPrice.TokenLevel(player: Player): number
	local n = 0
	for _, key in ShopPrice.TokenLevelKeys do
		if ShopPrice.HasPass(player, key) then
			n += 1
		end
	end
	return n
end

function ShopPrice.TokenMultiplier(level: number): number
	return 1 + ShopPrice.TokenStep * math.clamp(level, 0, #ShopPrice.TokenLevelKeys)
end

function ShopPrice.TokenText(level: number): string
	local s = string.format("%.1f", ShopPrice.TokenMultiplier(level))
	return (string.gsub(s, "%.0$", "")) .. "X"
end

function ShopPrice.NextTokenKey(player: Player): string?
	for _, key in ShopPrice.TokenLevelKeys do
		if not ShopPrice.HasPass(player, key) then
			return key
		end
	end
	return nil
end

return ShopPrice
