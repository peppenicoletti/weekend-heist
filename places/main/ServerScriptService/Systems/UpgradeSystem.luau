--!strict
-- Personal upgrades bought with personal tokens: general, the equipped tool's, and "Bag" (levels up the equipped bag;
-- bags themselves are bought and equipped at the BAG zone rack, BagService). The kiosk prompt has attribute
-- Action = "UpgradeBag".

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local LoopState = require(script.Parent.LoopState)
local ShopPrice = require(ReplicatedStorage.Shared.ShopPrice) -- (A, 2026-11-26) the General upgrade DISCOUNT

local UpgradeSystem = {}

function UpgradeSystem.UpgradeBag(player: Player)
	local data = LoopState.GetPlayer(player)
	if not data then
		return
	end
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) ReleaseFlags.RackV2: no more bags (the tool's CAPACITY upgrade instead)
	if (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 then
		LoopState.Notify(player, "No more bags: upgrade your tool's CAPACITY", "bad")
		return
	end
	local def, level = LoopState.GetBag(player)
	if not def then -- no bag yet (tutorial, 2026-11-18)
		LoopState.Notify(player, "Buy a bag at the BAGS rack first", "bad")
		return
	end
	local capacity = def.Capacity[level + 1]
	if not capacity then
		LoopState.Notify(player, "This bag is already at max level", "bad:maxed")
		return
	end
	local cost = ShopPrice.Upgrade(player, def.LevelCost[level])
	if LoopState.PurchaseRefused(player, "BagLevel", def.Id) then -- the tutorial (A, 2026-11-22)
		return
	end
	if not LoopState.TrySpendTokens(player, cost) then
		LoopState.Notify(player, string.format("Need %d tokens", cost), "bad:tokens")
		return
	end
	LoopState.SetBagLevel(player, level + 1)
	LoopState.Notify(player, string.format("%s upgraded: holds %d items", def.Name, capacity), "good")
end

-- (A, 2026-11-25, record A-2026-11-25-furnace-rework) an upgrade with BuyAt (HOT MACHINES: "Furnace") is bought only at
-- its spot: a part tagged BuyAtSpot with the same BuyAt attribute (Workspace.Casino.Map.MoneyBurn.HotMachinesPrompt). Its
-- window (StarterPlayerScripts/FurnaceUpgrade) closes 14 studs away; the extra studs absorb latency.
local CollectionService = game:GetService("CollectionService")
local BUY_AT_RANGE = 18
local function nearBuyAt(player: Player, place: string): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false
	end
	for _, spot in CollectionService:GetTagged("BuyAtSpot") do
		if spot:IsA("BasePart") and spot:GetAttribute("BuyAt") == place and spot:IsDescendantOf(workspace)
			and (root.Position - spot.Position).Magnitude <= BUY_AT_RANGE then
			return true
		end
	end
	return false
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
	-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) during a MAX TOOL (Systems/MaxToolShop) the lent tool's
	-- upgrades are not sold, and the player's own tool (OwnTool) keeps its upgrades on sale
	local equipped = LoopState.GetTool(player)
	local lent = player:GetAttribute("LentTool")
	if typeof(lent) == "string" and lent ~= "" then
		if tool == lent then
			LoopState.Notify(player, "The MAX TOOL is lent: its upgrades come with buying it", "bad")
			return
		end
		local own = player:GetAttribute("OwnTool")
		if typeof(own) == "string" and own ~= "" then
			equipped = own
		end
	end
	if tool and tool ~= equipped then
		-- (A, 2026-12-20, record A-2026-12-20-upgrades-window-rework) Shared/UpgradeHubFlag.On: an owned tool's
		-- upgrades are on sale in hand or not (the UPGRADES window v2 lists every tool); a tool not owned (a lent one too) is not
		local hubOn = (require(ReplicatedStorage.Shared:WaitForChild("UpgradeHubFlag")) :: any).On == true
		local owned = false
		if hubOn then
			local okTS, TS = pcall(require, script.Parent:WaitForChild("ToolSystem"))
			if okTS and type(TS) == "table" and type((TS :: any).Owns) == "function" then
				local okOwn, v = pcall((TS :: any).Owns, player, tool)
				owned = okOwn and v == true
			end
		end
		if not owned then
			LoopState.Notify(player, if hubOn then "Buy that tool first" else "Equip that tool first", "bad")
			return
		end
	end
	if typeof(def.BuyAt) == "string" and not nearBuyAt(player, def.BuyAt) then
		LoopState.Notify(player, string.upper(def.Name) .. ": UPGRADE IT AT THE BURN MACHINE", "bad")
		return
	end
	local level = LoopState.GetUpgradeLevel(player, id)
	local nextLevel = def.Levels[level + 1]
	if not nextLevel then
		LoopState.Notify(player, def.Name .. " is already maxed", "bad:maxed")
		return
	end
	if LoopState.PurchaseRefused(player, "Upgrade", id) then -- the tutorial (A, 2026-11-22)
		return
	end
	local cost = ShopPrice.Upgrade(player, nextLevel.Cost) -- (A, 2026-11-26) the General upgrade DISCOUNT
	if not LoopState.TrySpendTokens(player, cost) then
		LoopState.Notify(player, string.format("Need %d tokens", cost), "bad:tokens")
		return
	end
	if LoopState.IsCrewUpgrade(id) then
		-- (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag; user: the burn machine is global, the buyer pays
		-- today's price) HOT MACHINES is one level for the whole crew: everybody else gets it first, then the buyer
		LoopState.SetCrewUpgrade(player, id, level + 1)
		for _, other in game:GetService("Players"):GetPlayers() do
			if other ~= player and LoopState.GetPlayer(other) then
				LoopState.Notify(other, string.format("%s upgraded %s!", player.DisplayName, def.Name), "good")
			end
		end
	end
	LoopState.SetUpgradeLevel(player, id, level + 1)
	if def.Stat == "WalkSpeed" then
		-- talent bonus (Agent B, 2026-11-18); through ApplyWalkSpeed (Agent A, 2026-11-22, record A-2026-11-22-quests: it reads
		-- LoopState.GetStat, so the quests' walk boost stays; the level was just set above)
		require(script.Parent.TalentSystem).ApplyWalkSpeed(player)
	end
	LoopState.Notify(player, def.Name .. " upgraded!", "good")
end

return UpgradeSystem
