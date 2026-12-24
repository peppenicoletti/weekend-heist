--!strict
-- SkinConfig (Agent B, 2026-12-20, Christmas update XU-09, record B-2026-12-20-xmas-build; contracts
-- B-2026-12-18-xmas-contracts Q4 / Q5 / Q9): the CHRISTMAS CRATE's items. Client-readable and numbers-free: the weights,
-- refunds and prices are Shared/Christmas/XmasEconomy's (A's); Shared/Christmas/CrateOdds reads both.
--   * PLACEHOLDERS: the names and pool sizes are A's mock lists (Shared/XmasUI/XmasUiMock), with the same keys, until the
--     user approves the item list (U7; A2). While Placeholder is true a live server refuses every crate open and fixed buy
--     (Systems/XmasCrates: BADCRATE / BADITEM), so nothing placeholder is ever sold; Studio opens them for tests.
--   * An item: Key (^[%w_]+$, 1-32 characters: PlayerData's skin id rule; owned = Profile.Skins[Key] == true), Name, Pool
--     (an XmasEconomy pool id), Kind ("toolSkin" | "weaponSkin" | "class" | "tool"), Target (the tool or weapon id it
--     dresses; "" = not decided yet).
--   * The gems pool has no items here (CrateOdds makes its one row). A key is never reused for another item.

export type Item = { Key: string, Name: string, Pool: string, Kind: string, Target: string }

local SkinConfig = {}

SkinConfig.Placeholder = true -- (B, 2026-12-20) U7 open: see the header

local KIND: { [string]: string } = {
	toolCommon = "toolSkin", toolRare = "toolSkin", exclusiveEpic = "toolSkin", weaponSkin = "weaponSkin", class = "class",
	tool = "tool",
}

-- pool id -> names, in order: the keys are "<pool>_<n>" (A's mock), the Christmas tool's is "tool"
local NAMES: { [string]: { string } } = {
	toolCommon = { "Frost Die", "Mint Rake", "Holly Magnet", "Snowflake Vacuum", "Candy Chip", "Ginger Die", "Tinsel Rake", "Jingle Magnet" },
	weaponSkin = { "Peppermint Bat", "Icicle Pistol", "Snowball SMG", "Cocoa Shotgun", "Elf Revolver", "Frosty Rifle", "Mistletoe Bat", "Gingerbread Pistol" },
	toolRare = { "Aurora Vacuum", "Gold Foil Die", "Crystal Rake", "Starlight Magnet", "Ice Chip", "Sleigh Vacuum" },
	exclusiveEpic = { "Northern Lights Gauntlet", "Frozen Jackpot", "Santa's Gold Vacuum", "Yule Magnet" },
	class = { "Elf Runner", "Snow Bandit" },
}
local POOL_ORDER = { "toolCommon", "weaponSkin", "toolRare", "exclusiveEpic", "class" }

local items: { [string]: Item } = {}
local byPool: { [string]: { string } } = {}
for _, pool in POOL_ORDER do
	local keys = {}
	for i, name in NAMES[pool] do
		local key = pool .. "_" .. tostring(i)
		items[key] = table.freeze({ Key = key, Name = name, Pool = pool, Kind = KIND[pool], Target = "" })
		table.insert(keys, key)
	end
	byPool[pool] = table.freeze(keys)
end
items.tool = table.freeze({ Key = "tool", Name = "Candy Cane Crook", Pool = "tool", Kind = KIND.tool, Target = "" })
byPool.tool = table.freeze({ "tool" })

SkinConfig.Items = table.freeze(items) :: { [string]: Item }
SkinConfig.ByPool = table.freeze(byPool) :: { [string]: { string } }

-- the item, or nil
function SkinConfig.Get(key: any): Item?
	return if type(key) == "string" then SkinConfig.Items[key] else nil
end

return table.freeze(SkinConfig)
