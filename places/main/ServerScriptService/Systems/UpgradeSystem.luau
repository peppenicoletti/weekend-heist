--!strict
-- Personal upgrades bought with personal tokens: general, the equipped tool's, and "Bag" (levels up the equipped bag;
-- bags themselves are bought and equipped at the BAG zone rack, BagService). The kiosk prompt has attribute
-- Action = "UpgradeBag".

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local LoopState = require(script.Parent.LoopState)

local UpgradeSystem = {}

function UpgradeSystem.UpgradeBag(player: Player)
	local data = LoopState.GetPlayer(player)
	if not data then
		return
	end
	local def, level = LoopState.GetBag(player)
	local capacity = def and def.Capacity[level + 1]
	if not capacity then
		LoopState.Notify(player, "This bag is already at max level")
		return
	end
	local cost = def.LevelCost[level]
	if not LoopState.TrySpendTokens(player, cost) then
		LoopState.Notify(player, string.format("Need %d tokens", cost))
		return
	end
	LoopState.SetBagLevel(player, level + 1)
	LoopState.Notify(player, string.format("%s upgraded: holds %d items", def.Name, capacity))
end

-- Any upgrade from LoopConfig.Upgrades (General, or the equipped tool's), or "Bag". Validated here:
-- known id, a tool upgrade only for the equipped tool, a next level exists, enough tokens.
function UpgradeSystem.Buy(player: Player, id: string)
	if id == "Bag" then
		UpgradeSystem.UpgradeBag(player)
		return
	end
	local def, tool = LoopState.FindUpgrade(id)
	if not def then
		return
	end
	if tool and tool ~= LoopState.GetTool(player) then
		LoopState.Notify(player, "Equip that tool first")
		return
	end
	local level = LoopState.GetUpgradeLevel(player, id)
	local nextLevel = def.Levels[level + 1]
	if not nextLevel then
		LoopState.Notify(player, def.Name .. " is already maxed")
		return
	end
	if not LoopState.TrySpendTokens(player, nextLevel.Cost) then
		LoopState.Notify(player, string.format("Need %d tokens", nextLevel.Cost))
		return
	end
	LoopState.SetUpgradeLevel(player, id, level + 1)
	if def.Stat == "WalkSpeed" then
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = nextLevel.Value
		end
	end
	LoopState.Notify(player, def.Name .. " upgraded!")
end

return UpgradeSystem
