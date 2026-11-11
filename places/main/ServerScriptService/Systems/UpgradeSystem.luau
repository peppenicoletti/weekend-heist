--!strict
-- Personal upgrades bought with personal tokens. Prototype: bag capacity only.
-- The kiosk prompt has attribute Action = "UpgradeBag".

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local LoopState = require(script.Parent.LoopState)

local UpgradeSystem = {}

function UpgradeSystem.UpgradeBag(player: Player)
	local data = LoopState.GetPlayer(player)
	if not data then
		return
	end
	local nextLevel = data.BagLevel + 1
	local nextInfo = LoopConfig.BagLevels[nextLevel]
	if not nextInfo then
		LoopState.Notify(player, "Bag already at max level")
		return
	end
	if not LoopState.TrySpendTokens(player, nextInfo.Cost) then
		LoopState.Notify(player, string.format("Need %d tokens", nextInfo.Cost))
		return
	end
	LoopState.SetBagLevel(player, nextLevel)
	LoopState.Notify(player, string.format("Bag upgraded: holds %d", nextInfo.Capacity))
end

return UpgradeSystem
