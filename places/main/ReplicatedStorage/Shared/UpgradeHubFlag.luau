--!strict
-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework; vault "Upgrades Window v2") the UPGRADES window v2
-- (StarterPlayerScripts/HUD/UpgradeHub): the tool list on the left, the selected entry's upgrades on the right, every owned
-- tool's upgrades on sale in hand or not (Systems/UpgradeSystem.Buy), any tool's INSTANT Robux prompt, not only the next
-- one (Systems/MatchToolShop.BuyRefusal), the CASH BUCKET's INSTANT row (Shared/RobuxShopConfig).
-- LIVE = false: off on live servers. In Studio it is on while ReplicatedStorage has the attribute DevUpgradesV2 = true
-- (set it before Play). Turn LIVE on only on the user's OK.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LIVE = true -- (A, 2026-12-22) LIVE: the user's "puoi pubblicare tutto quello che e stato fatto?"

return {
	LIVE = LIVE,
	On = LIVE or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevUpgradesV2") == true),
}
