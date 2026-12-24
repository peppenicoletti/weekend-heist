--!strict
-- GearConfig (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the Black Market's EQUIPMENT, end-game gear
-- bought once with gems and kept for good (Systems/PlayerData "Gear"). User (2026-11-20): a tool, a bag and a weapon;
-- once unlocked, each is the last rung of its rack in every match, bought there with tokens after the item before it
-- ("jackpot gauntlet puo essere comprato solo dopo il gettone del dominio"); about one item every 3-4 solo games of gems;
-- "piu forti ma in modo bilanciato, niente di troppo rotto".
-- The in-match numbers live where their kind lives: the gauntlet in Tools/ToolConfig + Economy.Tools, the Royal Vault in
-- LoopConfig.Bags + Economy.Bags, the Royal Flush in Weapons/WeaponConfig + Economy.Weapons. This module only says what the
-- Black Market sells and what each card shows.
--   Gems: price in gems (1,250 each, any order: ~365 gems per solo game -> about 3.4 / 6.8 / 10.3 games).
--   After: the item a player must own in the match before buying this one (its rack's order rule).
--   Lines: the card's short facts (the token price is added from the live config).

export type Gear = {
	Id: string,
	Kind: string, -- "Tool" | "Bag" | "Weapon"
	Name: string,
	Gems: number,
	After: string,
	AfterName: string,
	Desc: string,
	Lines: { string },
	Icon: string, -- ReplicatedStorage.UiIcons key for the card's badge
	Color: Color3,
}

local GearConfig = {}

GearConfig.Version = 1

GearConfig.Items = {
	{
		Id = "JackpotGauntlet", Kind = "Tool", Name = "JACKPOT GAUNTLET", Gems = 1250,
		After = "DominoChip", AfterName = "DOMINO CHIP", Icon = "hand", Color = Color3.fromRGB(25, 255, 115),
		Desc = "A golden gauntlet: it grabs a cluster where you aim, and every 10th grab hits the 777 JACKPOT.",
		Lines = { "About +25% over the Domino Chip", "777 JACKPOT every 10 grabs: x5" },
	},
	{
		Id = "RoyalVault", Kind = "Bag", Name = "ROYAL VAULT", Gems = 1250,
		After = "VaultTrunk", AfterName = "VAULT TRUNK", Icon = "bag", Color = Color3.fromRGB(162, 60, 255),
		Desc = "A royal safe on your back: as big as a maxed Vault Trunk, up to 30% more with its levels; it compresses the loot when it fills up.",
		Lines = { "As big as a maxed Vault Trunk", "Up to +30% with its levels" },
	},
	{
		Id = "RoyalFlush", Kind = "Weapon", Name = "ROYAL FLUSH", Gems = 1250,
		After = "CasinoPistol", AfterName = "CASINO PISTOL", Icon = "token", Color = Color3.fromRGB(255, 40, 70),
		Desc = "A card gun: every card goes through guards, and every 5th shot fans out a five-card flush.",
		Lines = { "Cards pierce up to 2 more guards", "Every 5th shot: FIVE-CARD FLUSH" },
	},
} :: { Gear }

GearConfig.ById = {} :: { [string]: Gear }
for _, g in GearConfig.Items do
	GearConfig.ById[g.Id] = g
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool Capacity - Design;
-- user 2026-12-18: the bags are removed and folded into the tools, "ROYAL VAULT owners get the 1,250 gems back")
-- ReleaseFlags.RackV2: the ROYAL VAULT is a bag, so it leaves the Black Market: Retired, never offered or unlocked
-- (Systems/GearSystem, MainMenu/LobbyHud's card and NEXT line, LobbyGoalClient). It stays in Items and ById, so the saves
-- keep it (PlayerData's known gear) and its owners get its gems back once (GearSystem.RefundRetired). Off (live today):
-- Retired is empty and nothing changes.
GearConfig.Retired = {} :: { [string]: boolean }
do
	local flags = require(script.Parent:WaitForChild("ReleaseFlags")) :: any
	if flags.RackV2 then
		GearConfig.Retired.RoyalVault = true
	end
end
function GearConfig.IsRetired(id: any): boolean
	return typeof(id) == "string" and GearConfig.Retired[id] == true
end

-- the set of a "Gear" player attribute ("JackpotGauntlet,RoyalFlush")
function GearConfig.Parse(text: any): { [string]: boolean }
	local t = {}
	if typeof(text) == "string" then
		for id in text:gmatch("[^,]+") do
			if GearConfig.ById[id] then
				t[id] = true
			end
		end
	end
	return t
end

return GearConfig
