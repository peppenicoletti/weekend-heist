--!strict
-- RackV2Labels (Agent B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design"; user:
-- no more bags, the carry capacity comes from the tool in hand): with Shared/ReleaseFlags.RackV2 on, this rewrites the
-- static labels that still name the bag in StarterGui windows built by hand, at server start, before anyone joins (as
-- Update1Gate does), and on the copies of a player already here (Studio):
--   * WH_LobbyTalents (the SKILLS window): the BAG branch is "HAUL", BIGGER BAG is "BIGGER POCKETS" (Shared/TalentConfig
--     renames them the same way for the detail panel).
--   * (B, 2026-12-18) WH_LobbyRobux (the Robux shop, PC grid and phone list): BIG BAG's line "2X BAG SIZE" is
--     "2X CAPACITY" (the title stays: the pass keeps its name until the user's OK), AUTO BURN's "SELLS + BURNS YOUR FULL
--     BAG" is "... FULL LOAD". The gem pack "BAG" is a size name and stays. The Black Market's ROYAL VAULT card
--     (WH_LobbyShop Slot2) is hidden with RackV2 (GearConfig.IsRetired, MainMenu/LobbyHud): not relabelled.
-- The upgrade window (FolkUpgrade: no BAG tab, the CAPACITY rows) is done by StarterPlayerScripts/HUD on the player's copy,
-- the HOT MACHINES window's note (WH_FurnaceUpgrade, written by FolkStudUI at every paint) by StarterPlayerScripts/FurnaceUpgrade.
-- With RackV2 off (live today) this does nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local ReleaseFlags = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any
if ReleaseFlags.RackV2 ~= true then
	return
end

-- gui name, path under it, the label's text with RackV2
local LABELS: { { string } } = {
	{ "WH_LobbyTalents", "Root/Stage/BranchContrabbando", "HAUL" },
	{ "WH_LobbyTalents", "Root/Stage/NodeDoppioFondo/Caption", "BIGGER POCKETS" },
	-- (B, 2026-12-18, RackV2) the Robux shop cards (see the header)
	{ "WH_LobbyRobux", "Root/Stage/Scroll/Content/CardBigBag/Text", "2X CAPACITY" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/ContentCompact/CardBigBag/Text", "2X CAPACITY" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/Content/CardAutoSell/Text", "SELLS + BURNS YOUR FULL LOAD" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/ContentCompact/CardAutoSell/Text", "SELLS + BURNS YOUR FULL LOAD" },
	-- (B, 2026-12-20, pre-publish audit) STARTER PACK and VIP no longer give the GYM DUFFEL with RackV2: the Lucky Die at
	-- max capacity instead (RobuxShopConfig RackV2 Lines, ShopPerks)
	{ "WH_LobbyRobux", "Root/Stage/Scroll/Content/OfferStarterPack/Line4/Text", "START WITH: LUCKY DIE MAX CAPACITY FOR 1 GAME" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/ContentCompact/OfferStarterPack/Line4/Text", "START WITH: LUCKY DIE MAX CAPACITY FOR 1 GAME" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/Content/OfferVIP/Line3/Text", "START WITH LUCKY DIE (MAX CAPACITY)" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/ContentCompact/OfferVIP/Line3/Text", "START WITH LUCKY DIE (MAX CAPACITY)" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/Content/CardVIP/Text", "20% OFF GEAR + FREE SKILL BRANCH\nLUCKY DIE MAX CAPACITY" },
	{ "WH_LobbyRobux", "Root/Stage/Scroll/ContentCompact/CardVIP/Text", "20% OFF GEAR + FREE SKILL BRANCH + LUCKY DIE MAX CAPACITY" },
}

local function relabel(container: Instance)
	for _, entry in LABELS do
		local node: Instance? = container:FindFirstChild(entry[1])
		for _, part in string.split(entry[2], "/") do
			node = if node then node:FindFirstChild(part) else nil
		end
		if node and (node:IsA("TextLabel") or node:IsA("TextButton")) and node.Text ~= entry[3] then
			node.Text = entry[3]
		end
	end
end

relabel(StarterGui)
-- a player already here (never on a live server: this runs at its start) gets the same on their copies
for _, p in Players:GetPlayers() do
	local pg = p:FindFirstChildOfClass("PlayerGui")
	if pg then
		relabel(pg)
	end
end
