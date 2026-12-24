--!strict
-- OfferFlags (Agent A, 2026-12-22, record A-2026-12-22-monetization; user: "fai pure tutto, solo che nel primo punto tutti
-- i gamepass devono essere gia visibili dalla prima partita"): the switches of the monetization work. Play-tested
-- and ON since 2026-12-22 (user: "Accendi tutto"): the next publish ships them. false here puts the old behaviour back.
--   * Log:         ServerScriptService/PurchaseLogService (analytics only, nothing visible).
--   * LocalPrices: every client reads its own prices from Roblox (regional prices, the Roblox Plus discount) instead of
--                  the one list RobuxShopService reads on the server. Must be live BEFORE Managed Pricing is turned on.
--   * Card:        the pass card shows every pass from the first heist, and the next tool's INSTANT while saving for it.
--   * Shop:        the short Robux shop, four pages (Shared/ShopPages; user, 2026-12-22: "Costruiscilo").
--   * RakePass:    the FOREVER RAKE pass (user, 2026-12-22: "Costruiscilo"). Its card is only in the short shop, so it needs
--                  Shop too. Its card reads COMING SOON until the pass is put on sale on Roblox.
-- Studio: the ReplicatedStorage attribute DevOffers = true, set in Edit BEFORE Play, turns them all on.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LOG_LIVE = true
local LOCAL_PRICES_LIVE = true
local CARD_LIVE = true
local SHOP_LIVE = true
local RAKE_LIVE = true

local dev = RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevOffers") == true

return table.freeze({
	Log = LOG_LIVE or dev,
	LocalPrices = LOCAL_PRICES_LIVE or dev,
	Card = CARD_LIVE or dev,
	Shop = SHOP_LIVE or dev,
	RakePass = (RAKE_LIVE and SHOP_LIVE) or dev,
})
