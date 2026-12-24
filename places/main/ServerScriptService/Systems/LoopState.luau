--!strict
-- Server-authoritative money accounting and per-player economy.
-- Invariant: Vault + Carried + InMachines + Burned == Total. Only Burned counts towards the goal.
-- The same split is also published in items (TotalItems, VaultItems, CarriedItems, ItemsInMachines, BurnedItems; a
-- bundle, a gold bar and a diamond count one each). The HUD shows those (user 2026-11-13: the vault in items, not $).
-- Shared state is mirrored to attributes on ReplicatedStorage.LoopState (created at runtime);
-- player state is mirrored to player attributes BagMoney, BagLevel, BagCapacity, Tokens; bags (user 2026-11-14): BagId (the
-- equipped bag), BagsOwned ("Id:level,..." in ladder order) and BagLevel (the equipped bag's level).
-- World events (Agent B, 2026-11-16): loose loot (stolen by guards / dropped on the floor) counts as Carried; see
-- StealFromBag, LootToBag, LootToVault and AddCurrency near the end.
-- Tutorial (Agent A, 2026-11-18, record A-2026-11-18-tutorial-missions): a player can have no bag (BagId "", BagsOwned "")
-- and then carries LoopConfig.Hands.Capacity spots in the hands; StartWithoutBag / GrantBag, and OnPlayerEvent tells the
-- tutorial about grabs, deposits, bag purchases and upgrades.
-- Christmas update (Agent B, 2026-12-17, XU-04, record B-2026-12-17-xmas-m1-foundations; vault Christmas Update 2026 -
-- Master Plan): in a Christmas mode the burned vault is not the win by itself. SetHoldWin(true) (Systems/XmasMatch) turns
-- the last burn into LootDone (stateFolder attribute LootDone, OnLootDone listeners) and the win comes from DeclareWin()
-- (the Blitz timer's end or the loot done, after the payout; Santa's defeat in M2): Completed, then the OnCompleted
-- listeners, exactly as the casino's last burn. Off (the default) nothing changes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local Economy = require(ReplicatedStorage.Shared.Economy)
local ShopPrice = require(ReplicatedStorage.Shared:WaitForChild("ShopPrice")) -- the VIP price (B, 2026-11-21)
local RejoinCache = require(script.Parent.RejoinCache)
local TestAccounts = require(script.Parent.TestAccounts) -- (A, 2026-12-12) new-player mode: no start tokens

-- Economy v5 (Agent A, 2026-11-16, user's deep rebalance): item kinds now include cash packs (Pack5 / Pack25 / Pack100,
-- Shared.Economy.Kinds: value, bag spots), published as BagPack5 / BagPack25 / BagPack100 next to BagCash / BagGold /
-- BagDiamond. The crew size is set at the first PLAY (SetCrew: ReplicatedStorage attributes CrewSize, PriceFactor,
-- VaultScale); prices follow it through Economy.Track. A leaving player's state waits RejoinSeconds in RejoinCache.

type PlayerData = {
	Bag: number, -- money carried ($), counted in the invariant
	Items: { [string]: number }, -- items in the bag by kind (Economy.Kinds: Cash, Pack5, Pack25, Pack100, Gold, Diamond)
	Space: number, -- bag spots used (the bag holds items, not money: user 2026-11-12)
	BagId: string, -- equipped bag (LoopConfig.Bags; user 2026-11-14)
	BagsOwned: { [string]: boolean },
	BagLevels: { [string]: number }, -- bag id -> capacity level (1 = base)
	Tokens: number,
	TokenCarry: number, -- fraction of a token not yet paid (token bonus)
	Gems: number, -- [Placeholder] second currency; no source yet (user 2026-11-12), shown on the HUD
	Tool: string, -- equipped tool (its upgrades are in LoopConfig.Upgrades.Tools[Tool])
	Levels: { [string]: number }, -- upgrade id -> level (1 = base)
	UpgradeCount: number, -- purchases so far (also bag), for effects such as the upgrade machine
}

-- upgrade id -> definition (and its tool name for tool upgrades)
local UPGRADE_DEFS: { [string]: any } = {}
local UPGRADE_TOOL: { [string]: string } = {}
for _, def in LoopConfig.Upgrades.General do
	UPGRADE_DEFS[def.Id] = def
end
for toolName, tool in LoopConfig.Upgrades.Tools do
	for _, def in tool.Upgrades do
		UPGRADE_DEFS[def.Id] = def
		UPGRADE_TOOL[def.Id] = toolName
	end
end

-- bags by id, in ladder order (user 2026-11-14)
local BAG_DEFS: { [string]: any } = {}
local BAG_ORDER: { string } = {}
for _, def in LoopConfig.Bags do
	BAG_DEFS[def.Id] = def
	table.insert(BAG_ORDER, def.Id)
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2: no
-- more bags. What a player carries is the equipped tool's CAPACITY upgrade value (Shared/Tools/ToolConfig, the Hand's in
-- LoopConfig: each the ladder of the bag it went with), with the same bonuses a bag had (BIG BAG x2, talent, class, gifts).
-- BagId stays as a marker: "" = the tutorial's empty hands (Hands), anything else = the tool's capacity. Bags can no longer
-- be bought (BuyOrEquipBag). Off (live today): nothing changes.
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
local CAP_UP: { [string]: any } = {} -- tool id -> its CAPACITY upgrade
for toolName, tool in LoopConfig.Upgrades.Tools do
	for _, def in tool.Upgrades do
		if def.Capacity then
			CAP_UP[toolName] = def
		end
	end
end

local LoopState = {}

local total = 0 -- set by Init from the vault mountain
local vault = 0
local inMachines = 0
local burned = 0
local completed = false
-- (B, 2026-12-17) CHRISTMAS: see the header
local holdWin = false
local lootDone = false
local lootDoneListeners: { () -> () } = {}
local totalItems = 0 -- items in the full mountain (Init)
local vaultItems = 0 -- items still on the mountain (VaultSystem pushes it)
local machineItems = 0 -- items still inside the machines, as their own counters show them (MachineSystem pushes it)
-- (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag; user: "sincare looted e burned (della quest) contali nella
-- stessa maniera del looted") the burned share in bag spots, like LOOTED (TotalSpots / VaultSpots). The machines' spots are
-- added on every deposit and scaled down as their item count falls (exact once they are empty); machinePending = items
-- moved in since MachineSystem's last count. Published as BurnedSpots.
local machineSpots = 0
local machinePending = 0
local KIND_SPOTS: { [string]: number } = {}
local MAX_ITEM_SPOTS = 1
for kind, def in Economy.Kinds do
	KIND_SPOTS[kind] = def.Spots
	MAX_ITEM_SPOTS = math.max(MAX_ITEM_SPOTS, def.Spots)
end
-- (A, 2026-11-28, same record; user: "la burn machine deve essere globale, se un player la upgrada lo e anche dal lato di
-- un altro player", the buyer pays today's price) crew-wide upgrades: HOT MACHINES has one level for the whole crew. See
-- LoopState.SetCrewUpgrade; AddPlayer gives the crew's level to whoever joins later.
local CREW_UPGRADES: { [string]: boolean } = { BurnSpeed = true }
local crewLevels: { [string]: number } = {}
-- (A, 2026-11-28, record A-2026-11-28-test-heist) the test heist (Systems/TestHeist): a bag with no real limit for its
-- players (SetTestBag), its tools at the top (MaxToolUpgrades), the money dug at its start counted as burned (PreBurn) and
-- the whole heist's money back to a fresh mountain for its RESET button (TestRestore)
local TEST_BAG = 1000000 -- bag spots: more than the biggest mountain holds
local testBag: { [Player]: boolean } = {}
-- the mountain in bag spots (user 2026-11-17: the vault bar counts like the bag): what is left and the full mountain
local vaultSpots = 0
local totalSpots = 0

local playerData: { [Player]: PlayerData } = {}
local stateFolder: Folder? = nil
local dirty = true
local sinceLastPublish = 0
local noticeCounter = 0

local completedListeners: { () -> () } = {}
-- (player, kind, a, b): "Take" (spots), "Deposit" (spots, money), "Bag" (id bought), "Upgrade" (id, level). Tutorial, 2026-11-18
local playerListeners: { (Player, string, any, any) -> () } = {}
local function emit(player: Player, kind: string, a: any, b: any)
	for _, fn in playerListeners do
		task.spawn(fn, player, kind, a, b)
	end
end

-- Loose loot (Agent B, 2026-11-16, world events, record B-2026-11-16-world-events): money out of every bag but not back in
-- the vault yet: carried by a guard after a theft, or lying on the floor (a KO'd guard's sack, the bag of a player who is
-- out of the game). It counts as Carried, so Vault + Carried + InMachines + Burned == Total still holds.
local looseMoney = 0
local looseItems: { [string]: number } = Economy.EmptyItems()

local function carried(): number
	local sum = looseMoney
	for _, data in playerData do
		sum += data.Bag
	end
	return sum
end

local function carriedItems(): number
	local sum = 0
	for _, n in looseItems do
		sum += n
	end
	for _, data in playerData do
		for _, n in data.Items do
			sum += n
		end
	end
	return sum
end

-- Economy v5 (user 2026-11-16): the Studio dev overrides for pep_penicoletti are OFF (bag, stats and start tokens below);
-- set DEV_OVERRIDES to true to bring them back. Live servers never had them.
local DEV_OVERRIDES = false
-- Developer override (user 2026-11-12): a bigger bag for the owner's account, for testing. Studio only, so live players
-- are never affected. UserId -> bag capacity in item spots.
local DEV_BAG_CAPACITY: { [number]: number } = {
	-- (A, 2026-11-28, record A-2026-11-28-first-time-test-accounts; user: "togli tutto ... come se entrasse per la prima volta") pep_penicoletti's and Kristo_fermici's entries are taken out: they play as first-time players (Systems/TestAccounts)
}
-- Stat overrides for testing (user 2026-11-12), same rules: owner's account, Studio only. UserId -> { Stat = value }.
local DEV_STATS: { [number]: { [string]: number } } = {
	-- (A, 2026-11-28) pep_penicoletti's entry taken out (first-time player)
}
-- Starting tokens (user 2026-11-13): owner's account ONLY, in Studio AND on live servers (user to Agent B: "permanently,
-- only my account"). Every other player starts at 0. Tokens are not saved yet, so this is the amount at every join.
-- UserId -> tokens.
local DEV_START_TOKENS: { [number]: number } = {
	[529768893] = 2_000_000, -- Dkezo (the user's own account, user 2026-11-13: "my account is Dkezo, not pep_penicoletti"; 2M since 2026-11-17: "givvami 2m di token permanentemente", was 50k)
	-- (Agent A, 2026-11-28, record A-2026-11-28-first-time-test-accounts; user: the two test accounts still had "10m in
	-- partita normale") the 10M playtest entries of pep_penicoletti and Kristo_fermici (2026-11-25, Studio and live) are
	-- taken out: they play as first-time players now (Systems/TestAccounts).
}
-- Studio playtests run as the account logged into Studio, Kristo_fermici (user 2026-11-13: tokens in Studio playtests too).
-- Studio only: on live servers this account starts at 0 like everyone else.
local STUDIO_START_TOKENS: { [number]: number } = {
	-- (A, 2026-11-28) Kristo_fermici's 2M taken out at the user's request (first-time player, Systems/TestAccounts)
}
-- Studio only, independent of DEV_OVERRIDES (user 2026-11-16: "mettimi nel balance solo per roblox studio i soldi totali
-- in tutta la montagna di soldi"): these accounts start with as many tokens as the money in the whole vault mountain (the
-- vault's total; topped up if the crew's lock builds a bigger mountain). Live servers never use it.
local STUDIO_VAULT_TOKENS: { [number]: boolean } = {
	-- [3589758511] = true, -- pep_penicoletti (off 2026-11-22, user: "reset my tokens and everything in playtest"; remove the -- to start with the mountain's money again)
}
-- with DEV_OVERRIDES only (off since economy v5)
local DEV_STUDIO_TOKENS: { [number]: number } = {
	-- (A, 2026-11-28) pep_penicoletti's entry taken out (first-time player)
}
-- Studio playtests only (user 2026-11-23: "can you give me every test in playtesting for ever 5k gems?"): these accounts
-- start every playtest with at least this many gems (the save's gems are topped up at load, SetGems). Live servers never
-- use it. The save keeps what the playtest ends with (Studio saves to the same data), so they grow but never drop below.
local STUDIO_START_GEMS: { [number]: number } = {
	-- (A, 2026-11-28) pep_penicoletti's 5,000 taken out at the user's request (first-time player, Systems/TestAccounts)
}
local IS_STUDIO = game:GetService("RunService"):IsStudio()
local function devStats(player: Player): { [string]: number }?
	return if IS_STUDIO and DEV_OVERRIDES then DEV_STATS[player.UserId] else nil
end
local function startTokens(player: Player): number
	local uid = player.UserId
	if IS_STUDIO and STUDIO_VAULT_TOKENS[uid] then
		return total -- the money in the whole vault mountain
	end
	local studio = if IS_STUDIO then (STUDIO_START_TOKENS[uid] or (if DEV_OVERRIDES then DEV_STUDIO_TOKENS[uid] else nil)) else nil
	-- (A, 2026-12-12, record A-2026-12-12-new-player-mode-kristo-dkezo) an account in new-player mode (Systems/TestAccounts)
	-- starts at 0 like a new player: Dkezo's DEV_START_TOKENS are suspended while the mode is on (user's choice)
	if TestAccounts.FirstTime(uid) then
		return 0
	end
	return DEV_START_TOKENS[uid] or studio or 0
end
-- a bag's capacity at its level for this player (the equipped one by default)
local HANDS = LoopConfig.Hands.Capacity -- no bag (tutorial, user 2026-11-18): what the hands hold
local function capacityOf(data: PlayerData, id: string): number
	if id == "" then
		return HANDS
	end
	if RACK_V2 then -- (B, 2026-12-18) the equipped tool's CAPACITY at its level
		local up = CAP_UP[data.Tool] or CAP_UP.Hand
		if up then
			local level = up.Levels[data.Levels[up.Id] or 1] or up.Levels[1]
			return level.Value
		end
	end
	local def = BAG_DEFS[id] or BAG_DEFS[LoopConfig.DefaultBag]
	return def.Capacity[data.BagLevels[id] or 1] or def.Capacity[1]
end
-- Talents (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): Doppio fondo adds a share of the equipped bag's
-- capacity at its level. TalentSystem sets the hook (LoopState.SetCapacityBonus); nil = no bonus.
local capacityBonus: ((Player) -> number)? = nil
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys; Bug Hunt CORE-3) a bag's capacity for this player: its capacity at
-- its level with the bonus (BIG BAG x2 and the talent, TalentService's hook). The bag rules below (buying, equipping, the
-- VIP's free bags) compared what is carried with the bare capacity, so a bigger bag could stay off ("empty your bag")
-- and the notices named less than it holds.
-- (A, 2026-12-15, record A-2026-12-15-two-best-buys; asked by A-2026-12-15-playtime-gifts) more capacity shares next to
-- the talent's (SetCapacityBonus): each returns a share (0.25 = +25%), summed with the talent's; never on the hands
local extraCapacity: { (Player) -> number } = {}
local function capacityFor(player: Player, data: PlayerData, id: string): number
	local capacity = capacityOf(data, id)
	local bonusFn = capacityBonus
	local bonus = if bonusFn and id ~= "" then bonusFn(player) else 0 -- no talent bonus on the hands
	if id ~= "" then
		for _, fn in extraCapacity do
			local ok, v = pcall(fn, player)
			if ok and typeof(v) == "number" and v > 0 then
				bonus += v
			end
		end
	end
	if bonus > 0 then
		capacity = math.floor(capacity * (1 + bonus) + 0.5)
	end
	return capacity
end
local function bagCapacity(player: Player, data: PlayerData): number
	local capacity = capacityFor(player, data, data.BagId)
	local dev = if IS_STUDIO and DEV_OVERRIDES then DEV_BAG_CAPACITY[player.UserId] else nil
	if testBag[player] then -- (A, 2026-11-28) the test heist's bag (see TEST_BAG)
		return TEST_BAG
	end
	return if dev then math.max(capacity, dev) else capacity
end
local function ownedText(data: PlayerData): string
	local list = {}
	for _, id in BAG_ORDER do
		if data.BagsOwned[id] then
			table.insert(list, id .. ":" .. (data.BagLevels[id] or 1))
		end
	end
	return table.concat(list, ",")
end

-- Values last written per player (Agent A, 2026-11-13, performance audit): a publish (every grab, deposit, payout...)
-- writes only the attributes that changed instead of all of them (about 50), and a dev override is applied before the
-- write, so a stat no longer flips to its base value and back on every publish. Only publishPlayer writes these names.
local published: { [Player]: { [string]: any } } = {}
local UP_NAME: { [string]: string } = {}
for id in UPGRADE_DEFS do
	UP_NAME[id] = "Up_" .. id
end
local BAG_ATTR: { [string]: string } = {} -- kind -> "Bag<kind>" (BagCash, BagGold, BagDiamond, BagPack5, ...)
for kind in Economy.Kinds do
	BAG_ATTR[kind] = "Bag" .. kind
end
local function set(player: Player, cache: { [string]: any }, name: string, value: any)
	if cache[name] ~= value then
		cache[name] = value
		player:SetAttribute(name, value)
	end
end

local function publishPlayer(player: Player, data: PlayerData)
	local cache = published[player]
	if not cache then
		cache = {}
		published[player] = cache
	end
	set(player, cache, "BagMoney", data.Bag)
	set(player, cache, "BagSpace", data.Space)
	for kind, name in BAG_ATTR do
		set(player, cache, name, data.Items[kind] or 0)
	end
	set(player, cache, "BagId", data.BagId)
	set(player, cache, "BagsOwned", ownedText(data))
	set(player, cache, "BagLevel", data.BagLevels[data.BagId] or 1)
	set(player, cache, "BagCapacity", bagCapacity(player, data))
	set(player, cache, "Tokens", data.Tokens)
	set(player, cache, "Gems", data.Gems)
	set(player, cache, "Tool", data.Tool)
	set(player, cache, "UpgradeCount", data.UpgradeCount)
	-- every upgrade: its level (Up_<Id>) and, for general upgrades and the equipped tool's, its stat value
	local dev = devStats(player)
	for id, def in UPGRADE_DEFS do
		local lv = data.Levels[id] or 1
		set(player, cache, UP_NAME[id], lv)
		local tool = UPGRADE_TOOL[id]
		if not tool or tool == data.Tool then
			local value = def.Levels[lv].Value
			if dev and dev[def.Stat] ~= nil then
				value = dev[def.Stat]
			end
			set(player, cache, def.Stat, value)
		end
	end
	if dev then
		for stat, value in dev do
			set(player, cache, stat, value)
		end
	end
end

local function publishShared()
	local folder = stateFolder
	if not folder then
		return
	end
	folder:SetAttribute("Total", total)
	folder:SetAttribute("Vault", vault)
	folder:SetAttribute("Carried", carried())
	folder:SetAttribute("InMachines", inMachines)
	folder:SetAttribute("Burned", burned)
	folder:SetAttribute("Completed", completed)
	-- in items; burned items are what is left over, so the four always add up to the total
	local carriedNow = carriedItems()
	folder:SetAttribute("TotalItems", totalItems)
	folder:SetAttribute("VaultItems", vaultItems)
	folder:SetAttribute("CarriedItems", carriedNow)
	folder:SetAttribute("ItemsInMachines", machineItems)
	folder:SetAttribute("BurnedItems", math.max(0, totalItems - vaultItems - carriedNow - machineItems))
	folder:SetAttribute("VaultSpots", vaultSpots)
	folder:SetAttribute("TotalSpots", totalSpots)
	-- (A, 2026-11-28) burned, in bag spots (see machineSpots): neither on the mountain, nor carried, nor in a machine
	local spotsOut = 0
	for kind, n in looseItems do
		spotsOut += n * (KIND_SPOTS[kind] or 1)
	end
	for _, data in playerData do
		for kind, n in data.Items do
			spotsOut += n * (KIND_SPOTS[kind] or 1)
		end
	end
	folder:SetAttribute("BurnedSpots", math.max(0, totalSpots - vaultSpots - spotsOut - math.floor(machineSpots + 0.5)))
end

-- totalMoney and totalItems: what VaultSystem.Init built (its two return values)
function LoopState.Init(totalMoney: number, totalItemCount: number?)
	total = totalMoney
	vault = totalMoney
	totalItems = totalItemCount or 0
	vaultItems = totalItems
	local folder = Instance.new("Folder")
	folder.Name = "LoopState"
	stateFolder = folder
	publishShared()
	folder.Parent = ReplicatedStorage
end

-- nothing has left the vault yet (the mountain may still be rebuilt for the crew)
function LoopState.IsVaultUntouched(): boolean
	return vault == total and burned == 0 and inMachines == 0 and carried() == 0
end

-- A mountain rebuilt for the crew (Economy v5): its money and items, while nothing has left the vault yet.
function LoopState.ResetVault(totalMoney: number, totalItemCount: number): boolean
	if not LoopState.IsVaultUntouched() then
		return false
	end
	-- Studio: the accounts that start with the whole mountain get the bigger mountain's money too (STUDIO_VAULT_TOKENS)
	local delta = totalMoney - total
	if IS_STUDIO and delta ~= 0 then
		for p, d in playerData do
			if STUDIO_VAULT_TOKENS[p.UserId] then
				d.Tokens = math.max(0, d.Tokens + delta)
				publishPlayer(p, d)
			end
		end
	end
	total = totalMoney
	vault = totalMoney
	totalItems = totalItemCount
	vaultItems = totalItemCount
	dirty = true
	publishShared()
	return true
end

-- The crew at the first PLAY (Economy v5, user 2026-11-16: the players in the game at the very start set the vault and
-- the prices for the whole match). Publishes CrewSize, PriceFactor (every tracked price follows it, here and on every
-- client) and VaultScale. Once only; returns the crew's row of Economy.Crew, or nil if it was set already.
local crewSize = 0
function LoopState.SetCrew(players: number): { Price: number, Vault: number, Height: number }?
	if crewSize > 0 then
		return nil
	end
	crewSize = math.clamp(math.floor(players), 1, Economy.MaxCrew)
	local crew = Economy.CrewFor(crewSize)
	ReplicatedStorage:SetAttribute("VaultScale", crew.Vault)
	ReplicatedStorage:SetAttribute("CrewSize", crewSize)
	ReplicatedStorage:SetAttribute("PriceFactor", crew.Price)
	return crew
end

function LoopState.GetCrew(): number
	return crewSize
end

-- Called from Heartbeat: pushes shared numbers at most every PublishInterval.
function LoopState.Flush(dt: number)
	sinceLastPublish += dt
	if dirty and sinceLastPublish >= LoopConfig.PublishInterval then
		dirty = false
		sinceLastPublish = 0
		publishShared()
	end
end

function LoopState.AddPlayer(player: Player)
	if playerData[player] then
		return
	end
	local data: PlayerData = { Bag = 0, Items = Economy.EmptyItems(), Space = 0, BagId = LoopConfig.DefaultBag, BagsOwned = { [LoopConfig.DefaultBag] = true }, BagLevels = {}, Tokens = startTokens(player), TokenCarry = 0, Gems = 0, Tool = LoopConfig.Upgrades.DefaultTool, Levels = {}, UpgradeCount = 0 }
	-- back within Economy.RejoinSeconds: the state it left with (the bag's items went back to the vault)
	local saved = RejoinCache.Take(player.UserId, "LoopState")
	if typeof(saved) == "table" then
		data.Tokens = saved.Tokens
		data.TokenCarry = saved.TokenCarry
		data.Gems = saved.Gems
		data.BagId = saved.BagId
		data.BagsOwned = saved.BagsOwned
		data.BagLevels = saved.BagLevels
		data.Tool = saved.Tool
		data.Levels = saved.Levels
		data.UpgradeCount = saved.UpgradeCount
		LoopState.Notify(player, "Welcome back: your tokens, tools and upgrades are as you left them", "good")
	end
	for id, lv in crewLevels do -- (A, 2026-11-28) the crew's HOT MACHINES level (see SetCrewUpgrade)
		if (data.Levels[id] or 1) < lv then
			data.Levels[id] = lv
		end
	end
	playerData[player] = data
	publishPlayer(player, data)
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots) called with a leaving player's last state (ExportPlayer), before it is dropped
local leaveHook: ((Player, { [string]: any }?) -> ())? = nil
-- Money still in a leaving player's bag goes back to the vault, so it is never lost unburned.
-- Returns the amount returned and the bag's items by kind (the caller puts those items back on the mountain).
function LoopState.RemovePlayer(player: Player): (number, { [string]: number })
	local data = playerData[player]
	if not data then
		return 0, {}
	end
	local returned = data.Bag
	local returnedItems = table.clone(data.Items)
	local hook = leaveHook -- (A, 2026-11-30) Systems/HeistSave keeps this for the leave save
	if hook then
		pcall(hook, player, LoopState.ExportPlayer(player))
	end
	-- kept for Economy.RejoinSeconds (user 2026-11-16); the bag's items go back to the vault as before
	RejoinCache.Put(player.UserId, "LoopState", {
		Tokens = data.Tokens, TokenCarry = data.TokenCarry, Gems = data.Gems, BagId = data.BagId,
		BagsOwned = table.clone(data.BagsOwned), BagLevels = table.clone(data.BagLevels), Tool = LoopState.KeptTool(player, data.Tool),
		Levels = table.clone(data.Levels), UpgradeCount = data.UpgradeCount,
	})
	vault += returned
	playerData[player] = nil
	published[player] = nil
	testBag[player] = nil -- (A, 2026-11-28) the test heist's bag
	dirty = true
	return returned, returnedItems
end

function LoopState.GetPlayer(player: Player): PlayerData?
	return playerData[player]
end

-- bag items: value and spots per kind
local ITEM_VALUE: { [string]: number } = {}
local ITEM_SPOTS: { [string]: number } = {}
for kind, def in Economy.Kinds do
	ITEM_VALUE[kind] = def.Value
	ITEM_SPOTS[kind] = def.Spots
end
local ITEM_ORDER = Economy.KindOrder -- most valuable first

function LoopState.ItemSpots(kind: string): number
	return ITEM_SPOTS[kind] or 1
end

-- (A, 2026-12-11, record A-2026-12-11-maxtool-unlimited-bag-funnels; user: "quando uno compra il guanto ha spazio infinito
-- nello zaino e ... c'e scritto nell inventario il numero di banconote prese/inv tot. anche se e maggiore del totale")
-- while the MAX TOOL runs the bag has no limit: Systems/MaxToolShop sets this hook (LoopState cannot require it). Only the
-- free space changes; the capacity (BagCapacity) stays the bag's, so the counter reads "taken / capacity", also above it,
-- and after the lend every grab is refused until a deposit brings the bag under its capacity.
local bagUnlimited: ((Player) -> boolean)? = nil
function LoopState.SetBagUnlimited(fn: ((Player) -> boolean)?)
	bagUnlimited = fn
end
function LoopState.IsBagUnlimited(player: Player): boolean
	local fn = bagUnlimited
	return fn ~= nil and fn(player) == true
end

-- free bag spots
function LoopState.GetBagFree(player: Player): number
	local data = playerData[player]
	if not data then
		return 0
	end
	if LoopState.IsBagUnlimited(player) then
		return TEST_BAG -- (a large finite number, as the test heist's bag: it goes through budget sums and floor(free / spots))
	end
	return LoopState.GetBagCapacity(player) - data.Space
end

-- bag capacity in item spots
function LoopState.GetBagCapacity(player: Player): number
	local data = playerData[player]
	if not data then
		return 0
	end
	return bagCapacity(player, data)
end

function LoopState.GetVault(): number
	return vault
end

function LoopState.GetTotal(): number
	return total
end

-- item counts pushed by the systems that own them (Agent A, 2026-11-13: the vault bar counts items)
function LoopState.SetVaultItems(n: number)
	if n ~= vaultItems then
		vaultItems = n
		dirty = true
	end
end

-- the mountain in bag spots (VaultSystem pushes it); `full` is given when the mountain is (re)built
function LoopState.SetVaultSpots(n: number, full: number?)
	if full then
		totalSpots = full
		dirty = true
	end
	if n ~= vaultSpots then
		vaultSpots = n
		dirty = true
	end
end

function LoopState.SetItemsInMachines(n: number)
	-- (A, 2026-11-28) the machines' spots follow their item count down (see machineSpots)
	local expected = machineItems + machinePending
	machinePending = 0
	if n <= 0 then
		machineSpots = 0
	elseif expected > 0 and n < expected then
		machineSpots *= n / expected
	end
	machineSpots = math.clamp(machineSpots, math.max(0, n), math.max(0, n) * MAX_ITEM_SPOTS)
	if n ~= machineItems or expected ~= n then
		machineItems = n
		dirty = true
	end
end

function LoopState.IsCompleted(): boolean
	return completed
end

-- (B, 2026-12-17) CHRISTMAS: the match is won now (once; false if it already was). Takes and deposits stop at once
-- (IsCompleted), then the OnCompleted listeners run (EndingService, MatchService, ...).
function LoopState.DeclareWin(): boolean
	if completed then
		return false
	end
	completed = true
	publishShared()
	for _, listener in completedListeners do
		task.spawn(listener)
	end
	return true
end

-- (B, 2026-12-17) CHRISTMAS: true = the last burn is LootDone, not the win (Systems/XmasMatch, before the heist starts)
function LoopState.SetHoldWin(on: boolean)
	holdWin = on == true
end

function LoopState.IsLootDone(): boolean
	return lootDone
end

function LoopState.OnLootDone(listener: () -> ())
	table.insert(lootDoneListeners, listener)
end

-- Vault -> player's bag. Returns the amount actually moved.
-- overCapacity (A, 2026-12-13, record A-2026-12-13-throwable-slot): the PIGGY POP's burst (VaultSystem.TakeBurst) is taken
-- whatever the bag's free room; the bag may then hold more than its capacity (grabs wait for a deposit, as after a MAX TOOL)
function LoopState.TakeFromVault(player: Player, items: { [string]: number } | number, overCapacity: boolean?): number
	-- items: count per kind ({ Cash = n, Gold = n, Diamond = n }); a number means that much money in bundles (tests)
	local data = playerData[player]
	if not data then
		return 0
	end
	if type(items) == "number" then
		items = { Cash = math.floor(items / LoopConfig.BundleValue) }
	end
	local money, spots = 0, 0
	for kind, n in items do
		money += (ITEM_VALUE[kind] or 0) * n
		spots += (ITEM_SPOTS[kind] or 1) * n
	end
	if money <= 0 or money > vault or (overCapacity ~= true and spots > LoopState.GetBagFree(player)) then
		return 0
	end
	vault -= money
	data.Bag += money
	data.Space += spots
	for kind, n in items do
		data.Items[kind] = (data.Items[kind] or 0) + n
	end
	publishPlayer(player, data)
	dirty = true
	emit(player, "Take", spots)
	return money
end

-- Player's bag -> a machine's queue, at most maxItems items: the machine's free room, counted in items (a gold bar or a
-- diamond is one item like a bundle, user 2026-11-13). Everything if it fits; otherwise a share of every kind in
-- proportion to the bag (the leftover places go to the largest remainders), so the furnace takes a natural mix instead
-- of only the most valuable items. Returns the money moved and the items moved by kind.
function LoopState.MoveBagToMachine(player: Player, maxItems: number): (number, { [string]: number })
	local data = playerData[player]
	local movedItems = Economy.EmptyItems()
	if not data or maxItems < 1 or data.Bag <= 0 then
		return 0, movedItems
	end
	local count = 0
	for _, n in data.Items do
		count += n
	end
	local amount = 0
	local spotsBefore = data.Space
	if count <= maxItems then
		amount = data.Bag
		for kind, n in data.Items do movedItems[kind] = n end
		data.Items = Economy.EmptyItems()
		data.Space = 0
	else
		local take = math.floor(maxItems)
		local rest: { [string]: number } = {}
		local used = 0
		for _, kind in ITEM_ORDER do
			local exact = (data.Items[kind] or 0) * take / count
			local n = math.floor(exact)
			movedItems[kind] = n
			rest[kind] = exact - n
			used += n
		end
		local byRest = table.clone(ITEM_ORDER)
		table.sort(byRest, function(a, b)
			return rest[a] > rest[b]
		end)
		for _, kind in byRest do
			if used >= take then
				break
			end
			if rest[kind] > 0 then
				movedItems[kind] += 1
				used += 1
			end
		end
		for kind, n in movedItems do
			if n > 0 then
				data.Items[kind] -= n
				data.Space -= n * ITEM_SPOTS[kind]
				amount += n * ITEM_VALUE[kind]
			end
		end
		if amount <= 0 then
			return 0, movedItems
		end
	end
	for kind, n in movedItems do -- (A, 2026-11-28) spots into the machines (see machineSpots)
		machineSpots += n * (KIND_SPOTS[kind] or 1)
		machinePending += n
	end
	data.Bag -= amount
	inMachines += amount
	publishPlayer(player, data)
	dirty = true
	emit(player, "Deposit", spotsBefore - data.Space, amount) -- spots, money
	return amount, movedItems
end

-- Machine queue -> burned. Integer amounts only, so Burned can reach Total exactly.
function LoopState.Burn(amount: number)
	if amount <= 0 then
		return
	end
	amount = math.min(amount, inMachines)
	inMachines -= amount
	burned += amount
	dirty = true
	if not completed and burned >= total then
		if holdWin then -- (B, 2026-12-17) CHRISTMAS: the loot is done, the win waits (see the header)
			if not lootDone then
				lootDone = true
				if stateFolder then
					stateFolder:SetAttribute("LootDone", true)
				end
				for _, listener in lootDoneListeners do
					task.spawn(listener)
				end
			end
		else
			LoopState.DeclareWin()
		end
	end
end

-- Loose groups sold at once (Agent A, 2026-11-23, VaultSystem takeCutOff): vault money -> burned without a machine, so the
-- vault still ends. Returns the amount; the caller pays the tokens (GiveTokensToAll, like the furnace).
function LoopState.SellFromVault(amount: number): number
	amount = math.floor(math.min(amount, vault) + 1e-9)
	if amount <= 0 then
		return 0
	end
	vault -= amount
	inMachines += amount
	LoopState.Burn(amount)
	return amount
end

-- Robux passes and boosts (Agent B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks): a per-player multiplier on
-- the burns' tokens (2x TOKENS, the 2x boost), set by Systems/ShopPerks; nil = x1.
local tokenMultiplier: ((Player) -> number)? = nil
function LoopState.SetTokenMultiplier(fn: (Player) -> number)
	tokenMultiplier = fn
end

local function payTokens(player: Player, data: PlayerData, amount: number)
	local fn = tokenMultiplier
	local total = amount * LoopState.GetStat(player, "TokenBonus", 1) * (if fn then fn(player) else 1) + data.TokenCarry
	local whole = math.floor(total + 1e-9)
	data.TokenCarry = total - whole
	data.Tokens += whole
	publishPlayer(player, data)
end

-- Every player currently in the server receives the same base amount, times their own TokenBonus.
-- Fractions are kept per player and paid out once they add up to a whole token.
function LoopState.GiveTokensToAll(amount: number)
	if amount <= 0 then
		return
	end
	for player, data in playerData do
		payTokens(player, data, amount)
	end
end

-- One player only, the same way (B, 2026-11-21: 2x MONEY pays the depositor their own deposits again)
function LoopState.GiveTokensTo(player: Player, amount: number)
	local data = playerData[player]
	if data and amount > 0 then
		payTokens(player, data, amount)
	end
end

-- Upgrade definitions and levels ------------------------------------------------------------------
function LoopState.FindUpgrade(id: string): (any?, string?)
	return UPGRADE_DEFS[id], UPGRADE_TOOL[id]
end

function LoopState.GetUpgradeLevel(player: Player, id: string): number
	local data = playerData[player]
	return if data then data.Levels[id] or 1 else 1
end

function LoopState.SetUpgradeLevel(player: Player, id: string, level: number)
	local data = playerData[player]
	if not data then
		return
	end
	data.Levels[id] = level
	data.UpgradeCount += 1
	publishPlayer(player, data)
	emit(player, "Upgrade", id, level)
end

-- (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag) a crew-wide upgrade (HOT MACHINES) bought by `buyer`:
-- everybody else gets the level too, with no UpgradeCount and no "Upgrade" event (they did not buy it). The LoopState
-- folder's CrewUpBy_<id> (the buyer's UserId) and CrewUp_<id> are set first, so each client knows whose evolution shot it is.
-- UpgradeSystem.Buy calls it before the buyer's own SetUpgradeLevel.
function LoopState.IsCrewUpgrade(id: string): boolean
	return CREW_UPGRADES[id] == true
end
function LoopState.SetCrewUpgrade(buyer: Player, id: string, level: number)
	if not CREW_UPGRADES[id] then
		return
	end
	crewLevels[id] = math.max(crewLevels[id] or 1, level)
	if stateFolder then
		stateFolder:SetAttribute("CrewUpBy_" .. id, buyer.UserId)
		stateFolder:SetAttribute("CrewUp_" .. id, crewLevels[id])
	end
	for p, data in playerData do
		if p ~= buyer and (data.Levels[id] or 1) < crewLevels[id] then
			data.Levels[id] = crewLevels[id]
			publishPlayer(p, data)
		end
	end
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) an upgrade raised to `level` for free (never lowered): no UpgradeCount
-- and no "Upgrade" event (nobody bought it). RackV2: the VIP / STARTER PACK's Lucky Die CAPACITY at max (was the GYM
-- DUFFEL, Systems/ShopPerks). True if it went up.
function LoopState.GrantUpgradeLevel(player: Player, id: string, level: number): boolean
	local data = playerData[player]
	local def = UPGRADE_DEFS[id]
	if not data or not def then
		return false
	end
	local target = math.clamp(math.floor(level), 1, #def.Levels)
	if (data.Levels[id] or 1) >= target then
		return false
	end
	data.Levels[id] = target
	publishPlayer(player, data)
	return true
end

-- (A, 2026-11-28, record A-2026-11-28-test-heist) Systems/TestHeist only ------------------------------------------------
-- the test heist's bag: TEST_BAG spots while on
function LoopState.SetTestBag(player: Player, on: boolean)
	testBag[player] = if on then true else nil
	local data = playerData[player]
	if data then
		publishPlayer(player, data)
	end
end
-- every upgrade of `tool` at its top level, with no UpgradeCount and no "Upgrade" event (nobody bought them)
function LoopState.MaxToolUpgrades(player: Player, tool: string)
	local data = playerData[player]
	if not data then
		return
	end
	for id, def in UPGRADE_DEFS do
		if UPGRADE_TOOL[id] == tool then
			data.Levels[id] = #def.Levels
		end
	end
	publishPlayer(player, data)
end
-- (A, 2026-11-28, record A-2026-11-28-dev-button) the Studio DEV button: every upgrade, general and every tool's, at its top
-- level, with no UpgradeCount and no "Upgrade" event
function LoopState.MaxAllUpgrades(player: Player)
	local data = playerData[player]
	if not data then
		return
	end
	for id, def in UPGRADE_DEFS do
		data.Levels[id] = #def.Levels
	end
	publishPlayer(player, data)
end
-- money dug off the mountain before the heist counts as burned (no tokens)
function LoopState.PreBurn(money: number)
	money = math.floor(math.min(money, vault) + 1e-9)
	if money <= 0 then
		return
	end
	vault -= money
	burned += money
	dirty = true
	publishShared()
end
-- the heist's money back to a fresh mountain of `totalMoney` (the caller has just rebuilt it and emptied the machines):
-- every bag, the loose loot and the machines emptied, nothing burned. The vault's item and spot counts are VaultSystem's
-- (it pushed them while it built). Not once the vault is done.
function LoopState.TestRestore(totalMoney: number, totalItemCount: number): boolean
	if completed then
		return false
	end
	total = totalMoney
	vault = totalMoney
	burned = 0
	inMachines = 0
	looseMoney = 0
	for kind in looseItems do
		looseItems[kind] = 0
	end
	totalItems = totalItemCount
	machineItems = 0
	machineSpots = 0
	machinePending = 0
	for p, data in playerData do
		data.Bag = 0
		data.Items = Economy.EmptyItems()
		data.Space = 0
		publishPlayer(p, data)
	end
	dirty = true
	publishShared()
	return true
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only -----
function LoopState.SetLeaveHook(fn: ((Player, { [string]: any }?) -> ())?)
	leaveHook = fn
end
-- the share of the mountain's bag spots that left it (carried, in the machines or burned), 0..1
function LoopState.LootedShare(): number
	if totalSpots <= 0 then
		return 0
	end
	return math.clamp((totalSpots - vaultSpots) / totalSpots, 0, 1)
end
-- what a base token amount pays this player (their token bonus and multiplier), without paying it
function LoopState.TokensFor(player: Player, baseTokens: number): number
	local fn = tokenMultiplier
	return baseTokens * LoopState.GetStat(player, "TokenBonus", 1) * (if fn then fn(player) else 1)
end
-- (A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) the tool to keep for this player: the one in hand, or
-- during a MAX TOOL (Systems/MaxToolShop: player attributes LentTool / OwnTool) their own, never the lent one
local function keptTool(player: Player, tool: string): string
	local lent = player:GetAttribute("LentTool")
	if typeof(lent) == "string" and lent == tool then
		local own = player:GetAttribute("OwnTool")
		return if typeof(own) == "string" and own ~= "" then own else LoopConfig.Upgrades.DefaultTool
	end
	return tool
end
LoopState.KeptTool = keptTool

-- this player's own heist state as plain data (nil: none here): tokens, the bag and what is in it, the bags owned and
-- their levels, the tool in hand, every upgrade level above 1. Never the gems: the saved profile owns them.
function LoopState.ExportPlayer(player: Player): { [string]: any }?
	local data = playerData[player]
	if not data then
		return nil
	end
	local lv: { [string]: number } = {}
	for id, n in data.Levels do
		if n > 1 then
			lv[id] = n
		end
	end
	local bags: { string } = {}
	for id, owned in data.BagsOwned do
		if owned then
			table.insert(bags, id)
		end
	end
	table.sort(bags)
	local bagLv: { [string]: number } = {}
	for id, n in data.BagLevels do
		if n > 1 then
			bagLv[id] = n
		end
	end
	local items: { [string]: number } = {}
	for kind, n in data.Items do
		if n > 0 then
			items[kind] = n
		end
	end
	return { Tok = data.Tokens, Carry = data.TokenCarry, Tool = keptTool(player, data.Tool), BagId = data.BagId, Bags = bags, BagLv = bagLv,
		Items = items, Space = data.Space, Lv = lv, UpN = data.UpgradeCount }
end
-- that state put back on a player of a continued heist, after the mountain was rebuilt at the saved share and every bag
-- emptied (TestRestore + PreBurn): what the bag held moves from burned back to carried. Ids this version does not know
-- are left out; the tool in hand is ToolSystem's to equip. No "Upgrade" event, no notice. False: no state here.
function LoopState.RestorePlayer(player: Player, s: any): boolean
	local data = playerData[player]
	if not data or type(s) ~= "table" then
		return false
	end
	local function whole(v: any, lo: number, hi: number, default: number): number
		return if type(v) == "number" and v == v then math.clamp(math.floor(v), lo, hi) else default
	end
	data.Tokens = whole(s.Tok, 0, 1e15, data.Tokens)
	data.TokenCarry = if type(s.Carry) == "number" and s.Carry >= 0 and s.Carry < 1 then s.Carry else 0
	local owned: { [string]: boolean } = {}
	if type(s.Bags) == "table" then
		for _, id in s.Bags do
			if type(id) == "string" and BAG_DEFS[id] then
				owned[id] = true
			end
		end
	end
	if type(s.BagId) == "string" and (s.BagId == "" or owned[s.BagId]) then
		data.BagsOwned = owned
		data.BagId = s.BagId
	else -- the saved bag is not one of this version's: the starting bag stays, with the known ones
		for id in owned do
			data.BagsOwned[id] = true
		end
	end
	data.BagLevels = {}
	if type(s.BagLv) == "table" then
		for id, lvl in s.BagLv do
			local def = BAG_DEFS[id]
			if def and data.BagsOwned[id] then
				data.BagLevels[id] = whole(lvl, 1, #def.Capacity, 1)
			end
		end
	end
	data.Levels = {}
	if type(s.Lv) == "table" then
		for id, lvl in s.Lv do
			local def = UPGRADE_DEFS[id]
			if def then
				data.Levels[id] = whole(lvl, 1, #def.Levels, 1)
			end
		end
	end
	for id, lvl in crewLevels do -- the crew's level, as AddPlayer does
		if (data.Levels[id] or 1) < lvl then
			data.Levels[id] = lvl
		end
	end
	data.UpgradeCount = whole(s.UpN, 0, 1e6, 0)
	local money, spots = 0, 0
	local items = Economy.EmptyItems()
	if type(s.Items) == "table" then
		-- (A, 2026-12-11, user: "Tieni tutto") the whole saved bag, also above its capacity (a MAX TOOL's haul); it was
		-- trimmed to the capacity before. It is trimmed only to the money dug (burned), most valuable first: the rest stays
		-- burned (before, a bag worth more than that was dropped whole, which a big haul or a crewmate's restore could cause)
		for _, kind in ITEM_ORDER do
			local value, each = ITEM_VALUE[kind], ITEM_SPOTS[kind]
			if value and each and value > 0 then
				local fit = math.min(whole(s.Items[kind], 0, 1e7, 0), math.floor((burned - money) / value))
				if fit > 0 then
					items[kind] = fit
					spots += fit * each
					money += fit * value
				end
			end
		end
	end
	if money > 0 and money <= burned then
		data.Items = items
		data.Space = spots
		data.Bag = money
		burned -= money
	else -- nothing carried (or more than was dug: it stays burned)
		data.Items = Economy.EmptyItems()
		data.Space = 0
		data.Bag = 0
	end
	dirty = true
	publishPlayer(player, data)
	publishShared()
	return true
end

function LoopState.GetTool(player: Player): string
	local data = playerData[player]
	return if data then data.Tool else LoopConfig.Upgrades.DefaultTool
end

-- Equips a tool (Agent B, 2026-11-12): the Hand or one of ReplicatedStorage.Shared.Tools.ToolConfig's tools.
-- Ownership is checked by the caller (ToolSystem). Publishes Tool and the equipped tool's upgrade stats.
function LoopState.SetTool(player: Player, tool: string)
	local data = playerData[player]
	if not data or data.Tool == tool then
		return
	end
	data.Tool = tool
	publishPlayer(player, data)
end

-- A stat's current value for this player: general upgrades, or the equipped tool's upgrades.
-- quest boosts (Agent A, 2026-11-22, record A-2026-11-22-quests): a per-player multiplier on a stat, set by
-- Systems/QuestSystem (WalkSpeed, BurnSpeed, TokenBonus; 1 for every other stat); nil = x1
local statBonus: ((Player, string) -> number)? = nil
function LoopState.SetStatBonus(fn: (Player, string) -> number)
	statBonus = fn
end
-- (A, 2026-12-03, record A-2026-12-03-eight-item-list) more multipliers from other systems (EventBuffService: a won raid's
-- / juggernaut's WalkSpeed and GrabCooldown); each one multiplies, after QuestSystem's
local moreBonuses: { (Player, string) -> number } = {}
function LoopState.AddStatBonus(fn: (Player, string) -> number)
	table.insert(moreBonuses, fn)
end

local function baseStat(player: Player, stat: string, fallback: number?): number
	local dev = devStats(player)
	if dev and dev[stat] then
		return dev[stat]
	end
	local data = playerData[player]
	if data then
		for id, def in UPGRADE_DEFS do
			if def.Stat == stat then
				local tool = UPGRADE_TOOL[id]
				if not tool or tool == data.Tool then
					return def.Levels[data.Levels[id] or 1].Value
				end
			end
		end
	end
	return fallback or 0
end

function LoopState.GetStat(player: Player, stat: string, fallback: number?): number
	local v = baseStat(player, stat, fallback)
	local fn = statBonus
	if fn then
		local ok, m = pcall(fn, player, stat)
		if ok and typeof(m) == "number" then
			v *= m
		end
	end
	for _, more in moreBonuses do
		local ok, m = pcall(more, player, stat)
		if ok and typeof(m) == "number" and m == m and m > 0 then
			v *= m
		end
	end
	return v
end

-- A check before every token purchase (Agent A, 2026-11-22, user: "force the player to buy the items and upgrades that
-- it requires you to buy"): TutorialSystem sets the gate, so a player in the tutorial buys only what its step asks for.
-- what: "Bag" | "BagLevel" | "Upgrade" | "Tool" | "Weapon"; the gate returns the refusal text, or nil. PurchaseRefused
-- shows that text and returns true when the purchase must not happen (BuyOrEquipBag, UpgradeSystem, ToolSystem, WeaponSystem).
local purchaseGate: ((Player, string, string) -> string?)? = nil
function LoopState.SetPurchaseGate(fn: (Player, string, string) -> string?)
	purchaseGate = fn
end
function LoopState.PurchaseRefused(player: Player, what: string, id: string): boolean
	local gate = purchaseGate
	local why = if gate then gate(player, what, id) else nil
	if why then
		LoopState.Notify(player, why, "bad:locked")
		return true
	end
	return false
end

function LoopState.TrySpendTokens(player: Player, cost: number): boolean
	local data = playerData[player]
	if not data or data.Tokens < cost then
		return false
	end
	data.Tokens -= cost
	publishPlayer(player, data)
	return true
end

-- the equipped bag's capacity level
function LoopState.SetBagLevel(player: Player, level: number)
	local data = playerData[player]
	if not data or data.BagId == "" then
		return
	end
	data.BagLevels[data.BagId] = level
	data.UpgradeCount += 1
	publishPlayer(player, data)
end

-- the equipped bag: its definition (LoopConfig.Bags) and level
function LoopState.GetBag(player: Player): (any, number)
	local data = playerData[player]
	local id = if data then data.BagId else LoopConfig.DefaultBag
	return BAG_DEFS[id], if data then data.BagLevels[id] or 1 else 1
end

-- BAG window (user 2026-11-14 at the rack; since 2026-11-17 through RackShopService): buys a bag (tokens) and equips it,
-- or equips one already owned. A bag
-- that cannot hold what is carried now is not equipped (bought, it waits on the rack).
function LoopState.BuyOrEquipBag(player: Player, id: string)
	local data = playerData[player]
	local def = BAG_DEFS[id]
	if not data or not def then
		return
	end
	if RACK_V2 then -- (B, 2026-12-18) no more bags: see RACK_V2 above
		LoopState.Notify(player, "No more bags: upgrade your tool's CAPACITY", "bad")
		return
	end
	if not data.BagsOwned[id] then
		-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): first unlocked with gems in the lobby
		if (def :: any).BlackMarket and not (require(script.Parent.GearSystem) :: any).Owns(player, id) then
			LoopState.Notify(player, string.format("Locked: unlock the %s in the lobby's Black Market first", def.Name), "bad:locked")
			return
		end
		-- bags are bought in order (user 2026-11-17: no skipping): the bag before this one must be owned
		for i, bag in LoopConfig.Bags do
			if bag.Id == id then
				local before = LoopConfig.Bags[i - 1]
				if before and not data.BagsOwned[before.Id] then
					LoopState.Notify(player, string.format("Locked: buy the %s first", before.Name), "bad:locked")
					return
				end
				break
			end
		end
		if LoopState.PurchaseRefused(player, "Bag", id) then -- the tutorial (A, 2026-11-22)
			return
		end
		-- the VIP pass takes 20% off (B, 2026-11-21, Shared/ShopPrice)
		local cost = ShopPrice.For(player, def.Cost)
		if data.Tokens < cost then
			LoopState.Notify(player, string.format("Need %d tokens for the %s", cost, def.Name), "bad:tokens")
			return
		end
		data.Tokens -= cost
		data.BagsOwned[id] = true
		data.UpgradeCount += 1
		if data.Space <= capacityFor(player, data, id) then
			data.BagId = id
		end
		publishPlayer(player, data)
		emit(player, "Bag", id)
		if data.BagId == id then
			LoopState.Notify(player, string.format("%s bought: holds %d items", def.Name, capacityFor(player, data, id)), "good")
		else
			LoopState.Notify(player, string.format("%s bought: empty your bag, then equip it at the rack", def.Name), "good")
		end
		return
	end
	if data.BagId == id then
		LoopState.Notify(player, def.Name .. " is already equipped", "info") -- (Agent A, 2026-11-22: it was silent)
		return
	end
	if data.Space > capacityFor(player, data, id) then
		LoopState.Notify(player, string.format("Empty your bag first: the %s holds %d items", def.Name, capacityFor(player, data, id)), "bad:bag")
		return
	end
	data.BagId = id
	publishPlayer(player, data)
	LoopState.Notify(player, def.Name .. " equipped", "good")
end

-- ===== Tutorial (Agent A, 2026-11-18, record A-2026-11-18-tutorial-missions) =====

function LoopState.OnPlayerEvent(listener: (Player, string, any, any) -> ())
	table.insert(playerListeners, listener)
end

-- A new player starts without a bag and buys the first one (user 2026-11-18). Only while the start is untouched: the
-- starter bag alone, nothing carried, nothing bought. True when the bag was taken away.
function LoopState.StartWithoutBag(player: Player): boolean
	local data = playerData[player]
	if not data or data.BagId ~= LoopConfig.DefaultBag or data.Space > 0 or data.UpgradeCount > 0 then
		return false
	end
	for id in data.BagsOwned do
		if id ~= LoopConfig.DefaultBag then
			return false
		end
	end
	data.BagId = ""
	data.BagsOwned = {}
	data.BagLevels = {}
	publishPlayer(player, data)
	return true
end

-- The tutorial's SKIP: the bag for free, equipped if what is carried fits (nothing happens if it is owned already)
function LoopState.GrantBag(player: Player, id: string)
	local data = playerData[player]
	if not data or not BAG_DEFS[id] or data.BagsOwned[id] then
		return
	end
	data.BagsOwned[id] = true
	if data.BagId == "" and data.Space <= capacityFor(player, data, id) then
		data.BagId = id
	end
	publishPlayer(player, data)
end

-- (B, 2026-12-07, record B-2026-12-07-vip-gym-duffel; user: "per chi compra il vip, oltre a iniziare la partita con il lucky
-- dice, deve iniziare anche con la gym duffel, ovvero la terza bag") bags given for free (Systems/ShopPerks, the VIP pass),
-- like ToolSystem.Grant for tools: every id becomes owned (the caller lists the bags before too, so the in-order rule
-- holds). When something was new, `equip` is put on if what is carried fits and the bag in use holds less (never a step
-- down). Not a purchase: no "Bag" event, no UpgradeCount. True if anything was new.
function LoopState.GrantBags(player: Player, ids: { string }, equip: string?): boolean
	local data = playerData[player]
	if not data then
		return false
	end
	local new = false
	for _, id in ids do
		if BAG_DEFS[id] and not data.BagsOwned[id] then
			data.BagsOwned[id] = true
			new = true
		end
	end
	if not new then
		return false
	end
	if equip and data.BagsOwned[equip] and data.BagId ~= equip then
		local cap = capacityFor(player, data, equip)
		if cap > capacityFor(player, data, data.BagId) and data.Space <= cap then
			data.BagId = equip
		end
	end
	publishPlayer(player, data)
	return true
end

-- Studio only (the tutorial's DevTutorial test): start from a set number of tokens
function LoopState.DevSetTokens(player: Player, tokens: number)
	local data = playerData[player]
	if not IS_STUDIO or not data then
		return
	end
	data.Tokens = math.max(0, math.floor(tokens))
	data.TokenCarry = 0
	publishPlayer(player, data)
end

-- ===== World events (Agent B, 2026-11-16, record B-2026-11-16-world-events): loose loot and event rewards =====

-- A player's bag -> loose loot: `share` of its items (1 = everything; at least one item when the bag is not empty), a
-- share of every kind in proportion (largest remainders, like MoveBagToMachine). Returns the money and items taken.
function LoopState.StealFromBag(player: Player, share: number): (number, { [string]: number })
	local data = playerData[player]
	local taken = Economy.EmptyItems()
	if not data or data.Bag <= 0 then
		return 0, taken
	end
	local count = 0
	for _, n in data.Items do
		count += n
	end
	if count <= 0 then
		return 0, taken
	end
	local want = math.clamp(math.ceil(count * share), 1, count)
	local rest: { [string]: number } = {}
	local used = 0
	for _, kind in ITEM_ORDER do
		local exact = (data.Items[kind] or 0) * want / count
		local n = math.floor(exact)
		taken[kind] = n
		rest[kind] = exact - n
		used += n
	end
	local byRest = table.clone(ITEM_ORDER)
	table.sort(byRest, function(a, b)
		return rest[a] > rest[b]
	end)
	for _, kind in byRest do
		if used >= want then
			break
		end
		if rest[kind] > 0 and (data.Items[kind] or 0) > taken[kind] then
			taken[kind] += 1
			used += 1
		end
	end
	local money = 0
	for kind, n in taken do
		if n > 0 then
			data.Items[kind] -= n
			data.Space -= n * ITEM_SPOTS[kind]
			money += n * ITEM_VALUE[kind]
			looseItems[kind] += n
		end
	end
	data.Bag -= money
	looseMoney += money
	publishPlayer(player, data)
	dirty = true
	return money, taken
end

-- Loose loot -> a player's bag: as much of `items` (counts by kind) as fits, the most valuable first. Returns the money and
-- the items moved (the caller keeps the rest on the floor).
function LoopState.LootToBag(player: Player, items: { [string]: number }): (number, { [string]: number })
	local data = playerData[player]
	local moved = Economy.EmptyItems()
	if not data then
		return 0, moved
	end
	local free = LoopState.GetBagFree(player)
	local money = 0
	for _, kind in ITEM_ORDER do
		local spots = ITEM_SPOTS[kind] or 1
		local n = math.min(items[kind] or 0, looseItems[kind] or 0, math.floor(free / spots))
		if n > 0 then
			moved[kind] = n
			free -= n * spots
			data.Items[kind] = (data.Items[kind] or 0) + n
			data.Space += n * spots
			looseItems[kind] -= n
			money += n * ITEM_VALUE[kind]
		end
	end
	if money > 0 then
		data.Bag += money
		looseMoney -= money
		publishPlayer(player, data)
		dirty = true
	end
	return money, moved
end

-- Loose loot -> the vault (nobody took it back). Returns the money; the caller puts the same items back on the mountain
-- with VaultSystem.Restore(money, items).
function LoopState.LootToVault(items: { [string]: number }): number
	local money = 0
	for kind, n in items do
		local m = math.min(n, looseItems[kind] or 0)
		if m > 0 then
			looseItems[kind] -= m
			money += m * (ITEM_VALUE[kind] or 0)
		end
	end
	looseMoney -= money
	vault += money
	dirty = true
	return money
end

-- ===== Saved gems and talents (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree) =====
-- Gems are saved now (Systems/PlayerData): the saved count becomes this match's count at join (SetGems), every change goes
-- to the OnGemsChanged listeners (PlayerData keeps the profile in step), and the TALENTI window spends them (TrySpendGems:
-- checked and taken in one step, no yield).
-- (B, 2026-11-27, save data v2) the listeners also get the change (delta) and whether Robux paid for it (bought): the
-- profile (Systems/PlayerData) owns the saved gems and applies the change, so gems earned while the save is still
-- loading are kept and added once it loads. delta nil = a sync to the saved count (SetGems).
local gemListeners: { (Player, number, number?, boolean?) -> () } = {}
local function gemsChanged(player: Player, data: PlayerData, delta: number?, bought: boolean?)
	for _, cb in gemListeners do
		cb(player, data.Gems, delta, bought)
	end
end

function LoopState.OnGemsChanged(listener: (Player, number, number?, boolean?) -> ())
	table.insert(gemListeners, listener)
end

function LoopState.GetGems(player: Player): number
	local data = playerData[player]
	return if data then data.Gems else 0
end

function LoopState.SetGems(player: Player, gems: number)
	local data = playerData[player]
	if not data then
		return
	end
	-- (2026-11-23) Studio test gems; (B, 2026-11-27) not when Studio plays on the live save (DevLiveData)
	local SS = game:GetService("ServerStorage")
	local liveSave = SS:GetAttribute("DevLiveData") == true or SS:GetAttribute("StudioUsesLiveSave") == true
	local floor = if IS_STUDIO and not liveSave then STUDIO_START_GEMS[player.UserId] else nil
	if floor then
		gems = math.max(gems, floor)
	end
	data.Gems = math.max(0, math.floor(gems))
	publishPlayer(player, data)
	gemsChanged(player, data)
end

function LoopState.TrySpendGems(player: Player, cost: number): boolean
	local data = playerData[player]
	if not data or cost <= 0 or cost ~= cost or data.Gems < cost then
		return false
	end
	data.Gems -= cost
	publishPlayer(player, data)
	gemsChanged(player, data, -cost) -- (B, 2026-11-27, save data v2) the spend
	return true
end

function LoopState.SetCapacityBonus(fn: (Player) -> number)
	capacityBonus = fn
end

-- (A, 2026-12-15) one more capacity share (PlaytimeGifts' BAG gifts), summed with the talent's; call Republish after it changes
function LoopState.AddCapacityBonus(fn: (Player) -> number)
	table.insert(extraCapacity, fn)
end

-- publishes the player's attributes again (a talent changed the bag capacity)
function LoopState.Republish(player: Player)
	local data = playerData[player]
	if data then
		publishPlayer(player, data)
	end
end

-- Event rewards (rains, guard KO, juggernaut): flat amounts, no Token Bonus.
-- (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card) bought = true for gems paid with Robux (packs, the
-- starter pack): only gems earned in play go through the gem multiplier (the 2x GEMS pass, Systems/ShopPerks).
local gemMultiplier: ((Player) -> number)? = nil
function LoopState.SetGemMultiplier(fn: (Player) -> number)
	gemMultiplier = fn
end
-- (B, 2026-11-27, release review #24a) returns the gems actually added (after 2x GEMS), 0 when nothing was added, so the
-- texts that announce a gem reward (victory bonus, daily, awards, quests) show what the player really got
function LoopState.AddCurrency(player: Player, tokens: number, gems: number, bought: boolean?): number
	local data = playerData[player]
	if not data then
		return 0
	end
	data.Tokens += math.max(0, math.floor(tokens))
	local gm = gemMultiplier
	if gm and bought ~= true and gems > 0 then
		gems *= gm(player)
	end
	local addGems = math.max(0, math.floor(gems))
	data.Gems += addGems
	publishPlayer(player, data)
	if addGems > 0 then
		gemsChanged(player, data, addGems, bought == true) -- saved gems (Agent B, 2026-11-18; delta + bought: B, 2026-11-27, save data v2)
	end
	return addGems -- (B, 2026-11-27, #24a)
end

-- Short feedback text for one player's HUD (no remotes needed).
-- kind (Agent A, 2026-11-21): "good" | "bad" | "info" (default), optionally with a reason after a colon ("bad:tokens",
-- "bad:bag", "bad:locked", "bad:maxed", "bad:machine", "bad:empty", "bad:emptypad" = the same without a sound, A 2026-11-22):
-- the HUD colours the band, plays the matching sound
-- and nudges the counter the reason is about, so a refusal reads with the sound off.
function LoopState.Notify(player: Player, text: string, kind: string?)
	noticeCounter += 1
	player:SetAttribute("Notice", text)
	player:SetAttribute("NoticeKind", kind or "info")
	player:SetAttribute("NoticeId", noticeCounter)
end

function LoopState.OnCompleted(listener: () -> ())
	table.insert(completedListeners, listener)
end

-- Debug/test helper: checks the money invariant.
function LoopState.CheckInvariant(): (boolean, { [string]: number })
	local snapshot = {
		Total = total,
		Vault = vault,
		Carried = carried(),
		InMachines = inMachines,
		Burned = burned,
	}
	local ok = snapshot.Vault + snapshot.Carried + snapshot.InMachines + snapshot.Burned == total
	return ok, snapshot
end

return LoopState
