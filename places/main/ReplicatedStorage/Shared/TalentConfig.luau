--!strict
-- TalentConfig (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): the gem skill tree.
-- User (2026-11-18): a free centre node and three branches of three nodes (initial, advanced, final), bought with gems only,
-- saved with the gems (Systems/PlayerData). Approved numbers: every branch costs 60 / 100 / 140 + 120 / 180 / 250 + 350 =
-- 1,200 gems (3,600 for the tree); light effects (about +5-10%); an advanced node needs the initial one at L1, a final needs
-- the advanced one at its top level; one final equipped at a time, changed only in the lobby.
-- 2026-11-19 (user: "traduci lo skill tree in inglese e rendi i perk piu comprensibili"; record
-- B-2026-11-19-black-market-skill-tree): English names that say what they do, one plain sentence per perk (Desc) and its
-- values per level (Rows: a label and one value per level; finals: Facts, three key numbers). The ids are the saved keys
-- (PlayerData) and never change: only the names shown changed (La banda -> The Crew, Raccolta fortunata -> Lucky Grab, ...).
-- Shared by the server (TalentSystem: checks and effects) and the client (the Black Market's SKILL TREE tab). Rules kept by
-- the effects (TalentSystem): extra items always come from the vault and need bag space; extra items never count for a
-- talent (no recursion); chances and counters count collected items, not actions.

export type Row = { Label: string, Values: { string } }
export type Fact = { Value: string, Label: string }
export type Node = {
	Id: string,
	Name: string,
	Branch: string?, -- nil = the centre node
	Tier: number, -- 0 centre, 1 initial, 2 advanced, 3 final
	Max: number,
	Costs: { number }, -- gems for level 1, 2, 3
	Needs: { Id: string, Level: number }?,
	Final: boolean?,
	Free: boolean?,
	Icon: string, -- ReplicatedStorage.UiIcons attribute (or "star")
	Short: string, -- a few words (what it gives)
	Desc: string, -- one plain sentence: what it does
	Rows: { Row }?, -- a levelled perk: its values per level
	Facts: { Fact }?, -- a final: its three key numbers
	Note: string?,
	[string]: any, -- the effect's numbers
}

local TalentConfig = {}

TalentConfig.Version = 1
TalentConfig.SpeedCap = 0.15 -- the talents' walk-speed bonus never goes past +15% of the SPEEDY FEET speed

TalentConfig.Branches = {
	{ Id = "ColpoGrosso", Name = "Loot", Color = "FFC800", Nodes = { "Raccolta", "Domino", "ManiDoro" } },
	{ Id = "Contrabbando", Name = "Bag", Color = "2BE000", Nodes = { "DoppioFondo", "Fodera", "Fornace" } },
	{ Id = "SangueFreddo", Name = "Survival", Color = "FF1F2A", Nodes = { "SecondoFiato", "UltimaChance", "Adrenalina" } },
}

-- value texts from the numbers, so the window always shows what the server uses
local function each(t: { number }, fmt: (number) -> string): { string }
	local out = {}
	for i, v in t do
		out[i] = fmt(v)
	end
	return out
end
local function pct(sign: string): (number) -> string
	return function(v: number): string
		return sign .. tostring(math.floor(v * 100 + 0.5)) .. "%"
	end
end
local function num(v: number): string
	return (string.format("%.1f", v):gsub("%.0$", ""))
end

local N: { [string]: Node } = {}
TalentConfig.Nodes = N

N.Banda = {
	Id = "Banda", Name = "The Crew", Tier = 0, Max = 1, Costs = {}, Free = true, Icon = "star",
	Short = "Free: opens the branches",
	Desc = "Free for everyone. Every crew starts here: it opens the three branches.",
}

-- LOOT (id ColpoGrosso) -------------------------------------------------------------------------------
N.Raccolta = {
	Id = "Raccolta", Name = "Lucky Grab", Branch = "ColpoGrosso", Tier = 1, Max = 3, Costs = { 60, 100, 140 }, Icon = "cash",
	Short = "Chance of a free extra item",
	Chance = { 0.03, 0.05, 0.07 }, -- per collected item: one more nearby item from the vault
	Desc = "Every item you collect has a chance to pull one more item from the vault, for free.",
}
N.Raccolta.Rows = { { Label = "Chance per item", Values = each(N.Raccolta.Chance, pct("")) } }

N.Domino = {
	Id = "Domino", Name = "Chain Grab", Branch = "ColpoGrosso", Tier = 2, Max = 3, Costs = { 120, 180, 250 }, Icon = "cash2",
	Needs = { Id = "Raccolta", Level = 1 },
	Short = "Bonus chain of 6 items",
	Every = { 133, 107, 80 }, -- taller mountain (A 2026-11-22): x1.33, was 100 / 80 / 60; collected items between two mini chains (mountain x2, Agent A 2026-11-21: was 50 / 40 / 30)
	Chain = 8, -- (2026-11-22, was 6) items of a mini chain (was 3)
	OffWith = "DominoChip", -- off while this tool is equipped
	Desc = "After every few items you collect, a bonus chain grabs 8 more items from the vault.",
	Note = "Off while you hold the Domino Chip.",
}
N.Domino.Rows = { { Label = "Items for each chain", Values = each(N.Domino.Every, num) } }

N.ManiDoro = {
	Id = "ManiDoro", Name = "Gold Rush", Branch = "ColpoGrosso", Tier = 3, Max = 1, Costs = { 350 }, Final = true, Icon = "hand",
	Needs = { Id = "Domino", Level = 3 },
	Short = "10 s of +30% per grab",
	Charge = 550, -- (2026-11-22, x1.37, was 400) collected items to charge it (mountain x2: was 200)
	Window = 10, -- seconds of bonus
	Bonus = 0.30, -- extra items per take, from the vault
	MinGap = 90, -- seconds at least between two windows
	Desc = "Collect 550 items to charge it. Then, for 10 seconds, every grab takes 30% more items. It charges again after 90 s at least.",
}
N.ManiDoro.Facts = {
	{ Value = tostring(N.ManiDoro.Charge), Label = "ITEMS TO CHARGE" },
	{ Value = tostring(N.ManiDoro.Window) .. " s", Label = "BONUS TIME" },
	{ Value = pct("+")(N.ManiDoro.Bonus), Label = "ITEMS PER GRAB" },
}

-- BAG (id Contrabbando) -------------------------------------------------------------------------------
N.DoppioFondo = {
	Id = "DoppioFondo", Name = "Bigger Bag", Branch = "Contrabbando", Tier = 1, Max = 3, Costs = { 60, 100, 140 }, Icon = "bag",
	Short = "More bag space",
	Capacity = { 0.04, 0.07, 0.10 }, -- of the equipped bag's capacity at its level
	Desc = "Your equipped bag holds more loot, whatever bag and level you use.",
}
N.DoppioFondo.Rows = { { Label = "Extra bag space", Values = each(N.DoppioFondo.Capacity, pct("+")) } }

N.Fodera = {
	Id = "Fodera", Name = "Theft Guard", Branch = "Contrabbando", Tier = 2, Max = 3, Costs = { 120, 180, 250 }, Icon = "bagUpgrade",
	Needs = { Id = "DoppioFondo", Level = 1 },
	Short = "Guards steal less",
	Less = { 0.20, 0.35, 0.50 }, -- of each guard steal
	Desc = "When a guard robs your bag, they take less of your loot.",
}
N.Fodera.Rows = { { Label = "Less loot stolen", Values = each(N.Fodera.Less, pct("-")) } }

N.Fornace = {
	Id = "Fornace", Name = "Turbo Burn", Branch = "Contrabbando", Tier = 3, Max = 1, Costs = { 350 }, Final = true, Icon = "fire",
	Needs = { Id = "Fodera", Level = 3 },
	Short = "Every 3rd deposit burns faster",
	Every = 3, -- the player's own deposits
	MinItems = 27, -- (2026-11-22, x1.37, was 20) a deposit counts with at least this many items (mountain x2: was 10)
	Mult = 1.4, -- on the deposit's HOT MACHINES rate
	Cap = 14, -- that batch's rate cap (HOT MACHINES alone stops at x12). (A, 2026-11-25, furnace rework, user OK: was 3.5 with the old x3 top; the same +17% over the top)
	Desc = "Every 3rd deposit you make (27 items or more) burns 40% faster. For that batch the machine's top speed goes from x12 to x14.",
}
N.Fornace.Facts = {
	{ Value = "3rd", Label = "DEPOSIT" },
	{ Value = pct("+")(N.Fornace.Mult - 1), Label = "BURN SPEED" },
	{ Value = "x" .. num(N.Fornace.Cap), Label = "TOP SPEED" },
}

-- SURVIVAL (id SangueFreddo) ----------------------------------------------------------------------------
N.SecondoFiato = {
	Id = "SecondoFiato", Name = "Quick Heal", Branch = "SangueFreddo", Tier = 1, Max = 3, Costs = { 60, 100, 140 }, Icon = "clock",
	Short = "Heal sooner and faster",
	Delay = { 5.5, 5, 4.5 }, -- s without hits before regeneration (base 6)
	Rate = { 5.5, 6, 6.5 }, -- HP/s (base 5)
	Desc = "After a hit you start healing sooner, and you heal faster. Normally: after 6 s, 5 HP a second.",
}
N.SecondoFiato.Rows = {
	{ Label = "Starts healing after", Values = each(N.SecondoFiato.Delay, function(v) return num(v) .. " s" end) },
	{ Label = "HP healed per second", Values = each(N.SecondoFiato.Rate, num) },
}

N.UltimaChance = {
	Id = "UltimaChance", Name = "Last Stand", Branch = "SangueFreddo", Tier = 2, Max = 3, Costs = { 120, 180, 250 }, Icon = "upgrade",
	Needs = { Id = "SecondoFiato", Level = 1 },
	Short = "Survive one knockout hit",
	Health = { 15, 25, 35 }, -- HP left after the saved hit
	Immune = 1.5, -- s without damage after it
	Desc = "Once per match, a hit that would knock you out leaves you standing instead, with 1.5 s of safety.",
}
N.UltimaChance.Rows = { { Label = "Health left", Values = each(N.UltimaChance.Health, function(v) return num(v) .. " HP" end) } }

N.Adrenalina = {
	Id = "Adrenalina", Name = "Adrenaline Rush", Branch = "SangueFreddo", Tier = 3, Max = 1, Costs = { 350 }, Final = true, Icon = "shoe",
	Needs = { Id = "UltimaChance", Level = 3 },
	Short = "Won raid: heal and rush",
	Duration = 20, -- s
	Speed = 0.12, -- walk speed
	Bonus = 0.12, -- extra items per take, from the vault
	Desc = "When a raid is won (or the Juggernaut goes down) and you fought in it: a full heal, then 20 s of extra speed and extra items per grab.",
}
N.Adrenalina.Facts = {
	{ Value = "FULL", Label = "HEAL" },
	{ Value = pct("+")(N.Adrenalina.Speed), Label = "SPEED" },
	{ Value = pct("+")(N.Adrenalina.Bonus), Label = "ITEMS PER GRAB" },
}

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2:
-- no more bags, so no bag words: the branch and Doppio fondo speak of the tool's CAPACITY (the effect already follows it:
-- LoopState's capacity is the held tool's). The lobby window's static labels: ServerScriptService/RackV2Labels. Off: as above.
if (require(script.Parent:WaitForChild("ReleaseFlags")) :: any).RackV2 == true then
	for _, br in TalentConfig.Branches do
		if br.Id == "Contrabbando" then
			br.Name = "Haul"
		end
	end
	N.DoppioFondo.Name = "Bigger Pockets"
	N.DoppioFondo.Short = "More tool capacity"
	N.DoppioFondo.Desc = "Your tool carries more loot, whatever tool and CAPACITY level you use."
	N.DoppioFondo.Rows = { { Label = "Extra tool capacity", Values = each(N.DoppioFondo.Capacity, pct("+")) } }
	N.Fodera.Desc = "When a guard robs you, they take less of your loot."
end

-- every node in UI order (centre, then branch by branch)
TalentConfig.Order = { "Banda", "Raccolta", "Domino", "ManiDoro", "DoppioFondo", "Fodera", "Fornace", "SecondoFiato", "UltimaChance", "Adrenalina" }

-- the gems a node's next level costs (nil = at its top level or free)
function TalentConfig.NextCost(id: string, level: number): number?
	local n = N[id]
	if not n or n.Free or level >= n.Max then
		return nil
	end
	return n.Costs[level + 1]
end

-- why the next level can't be bought yet (nil = it can), from the levels { [id] = level }
function TalentConfig.Blocked(id: string, levels: { [string]: number }): string?
	local n = N[id]
	if not n then
		return "Unknown skill"
	end
	if n.Free then
		return "Already yours"
	end
	if (levels[id] or 0) >= n.Max then
		return "Max level"
	end
	local need = n.Needs
	if need and (levels[need.Id] or 0) < need.Level then
		local other = N[need.Id]
		return string.format("Needs %s level %d", if other then other.Name else need.Id, need.Level)
	end
	return nil
end

return TalentConfig
