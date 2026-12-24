--!strict
-- QuestSystem (Agent A, 2026-11-22, records A-2026-11-22-quests and A-2026-11-22-quests-v2; vault note "Weekend Heist -
-- Crew and Rewards", Quests): one quest at a time per player, in the heist, after the tutorial (Shared/QuestConfig).
--   * Until the player owns Config.GrindAfter: "next purchase" (QuestKind "Buy"): the purchase Shared/Advisor recommends
--     now; buying it completes it (buying something else just moves the target on).
--   * Then grind quests (QuestKind "Grind", QuestSub Earn / Fill / Burn / Collect, QuestCount / QuestNeed), sized when they
--     start to Config.Grind.Minutes of play with the player's tool; and "Buy the X" (QuestKind "Buy", QuestSub "Tool") once
--     the match reaches a Config.ToolQuests minute, after the quest in progress: skipped if that tool is owned, else the
--     next tool in order (a player who is behind is asked for the one he can buy now). Since 2026-12-08 (A): the next
--     tool in order once the tokens reach Config.ToolQuestAt of its price, over a grind quest too (see dueToolQuest).
--   * Vault milestones (QuestKind "Vault", the crew's share of the vault burned) take over from MilestoneLead before their
--     share and complete at it; the quest they interrupt comes back with its progress.
--   * Progress counts only while the quest shows: Earn = token gains (not quest rewards), Fill = the bag turning full,
--     Burn = the money of the player's deposits / BundleValue, Collect = gold bars and diamonds picked up.
--   * Rewards: tokens back, gems (x the difficulty, ScaleGems), boosts for the rest of the match (LoopState's stat bonus
--     hook: WalkSpeed, BurnSpeed, TokenBonus), capped. A completion: Remotes/Quests ("Done", rewardText).
--   Player attributes for QuestClient: QuestKind, QuestSub, QuestName, QuestCost, QuestShare, QuestCount, QuestNeed,
--   QuestReward (the preview), QuestNo, QuestBoosts. Started by ServerScriptService/CrewService. Match only (not saved).
--   * (B, 2026-11-27, save data v2) The quest state is kept by UserId for the whole match (one match per server): a player
--     who leaves and rejoins goes on where he was, so the vault milestones and quests already paid are never paid again.
--   * (B, 2026-12-05, record B-2026-12-05-five-item-list; user: "sistemare next buy e quest che non dia quest diverse e si
--     accorga dopo di cambiare quest ad un certo punto"; chose "one fixed target") every purchase quest is the BEST BUY:
--     Advisor.KeepPick, run on every look in the heist, keeps the pick fixed (player attributes BestBuy / BestBuyAt) until
--     it is bought or something else is bought, and the racks' and Upgrade window's BEST BUY read the same pick. The tool
--     quests' minutes still bring a purchase quest, but it asks for the BEST BUY (was: the next tool in order).
--   * (A, 2026-12-07, record A-2026-12-07-fix-list; user: "il sistema di prima era gia meglio di questo, il cambio della
--     task ultimo momento a volte va bene ma solo per cose necessarie come comprare tool o bags") the tool quests ask for
--     the next tool in order again, and while one shows its tool is the BEST BUY (Advisor.SetPick). Otherwise the pick
--     stays until it is bought; it moves early only to a new tool or bag the tokens already pay (Advisor.KeepPick).
--   * (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest; user: after the tutorial a "buy the next
--     tool/bag" quest up to a certain tool and bag, every heist) once GrindAfter is owned, the ladder (Config.Ladder,
--     ladderNext) comes before everything but the vault milestones: "Buy the X" for the next bag once the tool it goes
--     with is owned, else the next tool, until the Band Magnet and the Money Sack; then the grind and tool quests as
--     before. The ladder's item is the BEST BUY while the tokens pay it. Every "Buy" quest of a tool or bag publishes
--     QuestItem ("Tool:Id" / "Bag:Id", "" otherwise): QuestClient outlines that item in gold once it can be bought.
--     (A, 2026-12-13, record A-2026-12-13-furnace-best-buy) "Upgrade:BurnSpeed" for a HOT MACHINES step: no rack item to
--     outline, but the strip breathes once the tokens pay it.
--   * (A, 2026-12-13, record A-2026-12-13-varied-quests-timed-boosts) BONUS QUESTS (QuestConfig.Special): MAX YOUR TOOL
--     (QuestKind "Max", after each new tool: its upgrades; the BEST BUY is that tool's next upgrade, QuestMaxTool tells
--     Advisor) and timed challenges (QuestKind "Challenge": bags / gold in QuestLeft seconds, every Every-th grind quest).
--     Their rewards are short timed boosts (2x / 1.5x tokens, grab or walk speed) on the same stat hook and VaultSystem's
--     collect hook: QBoost_<Kind> / QBoostLeft_<Kind> for PerkBadges; QuestBonus, QuestBoostKind, QuestBoostMult,
--     QuestLeft, QuestLine for QuestClient; Remotes/Quests "Done" (text, kind, mult) and "Fail" (text).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("QuestConfig")) :: any
local Advisor = require(Shared:WaitForChild("Advisor")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any -- (A, 2026-11-26) the tool quest's price as the rack takes it
local Economy = require(Shared:WaitForChild("Economy")) :: any
local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
local LoopState = require(script.Parent:WaitForChild("LoopState")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local DifficultySystem = require(script.Parent:WaitForChild("DifficultySystem")) :: any
local TalentSystem = require(script.Parent:WaitForChild("TalentSystem")) :: any
local ShopPerks = require(script.Parent:WaitForChild("ShopPerks")) :: any -- (B, 2026-11-27, release review #24a) 2x GEMS
local LootedDisplay = require(Shared:WaitForChild("LootedDisplay")) :: any -- (B, 2026-12-07) the vault quest counts LOOTED
local FreeBuffs = require(script.Parent:WaitForChild("FreeBuffs")) :: any -- (A, 2026-12-17) free token boosts: one at a time
local ToolConfig = require(Shared:WaitForChild("Tools"):WaitForChild("ToolConfig")) :: any -- (A, 2026-12-12) the ladder's tool order
local VaultSystem = require(script.Parent:WaitForChild("VaultSystem")) :: any -- (A, 2026-12-13) the GRAB boost's extra items
local PickupFx = require(script.Parent:WaitForChild("PickupFx")) :: any
local SP = Config.Special or {} -- (A, 2026-12-13) the bonus quests
local TB = Config.TimedBoosts or {}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2: no
-- more bags (Advisor offers none). The ladder's bag step becomes the held ladder tool's CAPACITY step (ladderNext: its level
-- 2, QuestSub "Capacity", QuestItem "Upgrade:<id>" so the strip breathes once the tokens pay it, the BEST UPGRADE while
-- they do); MAX YOUR TOOL waits for it as it waited for the bag (dueMax). Fill quests count the carried loot reaching the
-- tool's CAPACITY (LoopState's bag capacity is that now). Off: as before.
local RACK_V2 = Config.RackV2 == true
local capTool: { [string]: string } = {} -- a CAPACITY upgrade's id -> its tool (empty with RackV2 off: no such upgrades)
for toolId, info in LoopConfig.Upgrades.Tools do
	for _, def in info.Upgrades do
		if def.Capacity then
			capTool[def.Id] = toolId
		end
	end
end

local QuestSystem = {}

-- Prev / PrevUntil: the "next purchase" target just replaced, still rewarded for a moment if its purchase lands late
-- (B, 2026-11-27, save data v2) by UserId, kept for the whole match (a rejoin is a new Player object): leaving used to drop
-- the state, and the next tick paid every vault milestone already passed again (the rejoin gem farm)
local states: { [number]: any } = {}
local firstInGame: { [number]: number } = {} -- the match clock of the tool quests starts here (before the tutorial)
local remote: RemoteEvent? = nil
local started = false

local function stateOf(player: Player): any
	local st = states[player.UserId]
	if not st then
		st = { Buys = 0, NextMilestone = 1, Target = nil, Prev = nil, PrevUntil = 0, Boost = {}, No = 1, GrindIndex = 1,
			Grind = nil, ToolQuest = nil, ToolDone = {}, Showing = "", SkipTokens = 0,
			Timed = {}, MaxDone = {}, Max = nil, Challenge = nil, SinceSpecial = 0, MaxRot = 0, ChalRot = 0, ChalIndex = 0, GrabCarry = 0 }
		states[player.UserId] = st
	end
	return st
end

-- (A, 2026-12-13) a bonus quest's timed boost on now: its multiplier, else 1
local function timedMult(st: any, kind: string): number
	local t = st.Timed and st.Timed[kind]
	return if t and t.Left > 0 then t.Mult else 1
end
-- the WALK boost: with the raid's WALK SPEED (EventBuffService, BuffWalk) at most SP.WalkCap in all
local function walkMult(player: Player, st: any): number
	local m = timedMult(st, "Walk")
	if m <= 1 then
		return 1
	end
	local raid = player:GetAttribute("BuffWalk")
	local r = 1 + (if typeof(raid) == "number" then math.max(0, raid) else 0)
	return math.max(1, math.min(m, (SP.WalkCap or 1.6) / r))
end

-- LoopState's stat hook: 1 + this player's quest boost on that stat
local function statBonus(player: Player, stat: string): number
	local st = states[player.UserId]
	if not st then
		return 1
	end
	local m = 1
	for kind, b in Config.Boosts do
		if b.Stat == stat then
			m = 1 + (st.Boost[kind] or 0)
			break
		end
	end
	-- (A, 2026-12-13) a bonus quest's timed boost multiplies on top
	if stat == "TokenBonus" then
		-- (A, 2026-12-17, record A-2026-12-17-rebalance-length) only while it is the free token boost that runs (FreeBuffs)
		if FreeBuffs.Runs(player, "Token", "QuestToken") then
			m *= timedMult(st, "Token")
		end
	elseif stat == "WalkSpeed" then
		m *= walkMult(player, st)
	end
	return m
end
-- (A, 2026-12-17) the bonus quests' TOKENS boost is a free one: with the gift's 2x or FAVORITE it waits its turn
FreeBuffs.Register("Token", "QuestToken", function(player: Player): number
	local st = states[player.UserId]
	return if st then timedMult(st, "Token") else 1
end)

-- (B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar; user: "in certi punti del game le quest con la percentuale di
-- burn del vault e la percentuale del looted non sono syncate ... synca la percentuale di burn bruciato delle quest con
-- quello del looted") the vault milestones count the very number the HUD's LOOTED shows: Shared/LootedDisplay of the share
-- of the vault's bag spots gone (1 - VaultSpots / TotalSpots), the highest this heist, 99 while anything is left; a new
-- TotalSpots, a full vault or a big drop starts over (HUD refreshMountain's rules). Was BurnedSpots / TotalSpots, raw:
-- the two numbers differed. Returns the shown % / 100 (QuestConfig.Milestones are on that scale since this change).
local lootBest, lootReal, lootTotal = 0, 0, -1
local function burnedShare(): number
	local loop = ReplicatedStorage:FindFirstChild("LoopState")
	local total = if loop then loop:GetAttribute("TotalSpots") else nil
	local left = if loop then loop:GetAttribute("VaultSpots") else nil
	if typeof(total) ~= "number" or typeof(left) ~= "number" or total <= 0 then
		return 0
	end
	left = math.clamp(left, 0, total)
	local real = 1 - left / total
	if total ~= lootTotal or left >= total or real < lootReal - 0.2 then
		lootTotal, lootBest = total, 0
	end
	lootReal = real
	local shown = math.max(lootBest, LootedDisplay.Percent(real))
	if shown >= 100 and left > 0 then
		shown = 99
	end
	lootBest = shown
	return shown / 100
end

local function pct(x: number): number
	return math.floor(x * 100 + 0.5)
end

-- two significant figures: 1,234 -> 1,200; 56 -> 56
local function nice(n: number): number
	if n < 10 then
		return math.max(1, math.floor(n + 0.5))
	end
	local mag = 10 ^ (math.floor(math.log10(n)) - 1)
	return math.floor(n / mag + 0.5) * mag
end

local function publishBoosts(player: Player, st: any)
	local parts: { string } = {}
	for _, kind in { "Walk", "Burn", "Token" } do
		local v = st.Boost[kind] or 0
		if v > 0 then
			table.insert(parts, string.format("%s +%d%%", Config.Boosts[kind].Name, pct(v)))
		end
	end
	player:SetAttribute("QuestBoosts", table.concat(parts, "  "))
end

-- the reward row of the n-th quest that is not a milestone
local function buyRow(n: number): { [string]: any }
	local rows = Config.BuyRewards
	if n <= #rows then
		return rows[n]
	end
	local span = #rows - Config.Repeat + 1
	return rows[Config.Repeat + ((n - Config.Repeat) % span)]
end

local function boostRoom(st: any, kind: string): number
	local b = Config.Boosts[kind]
	return math.max(0, b.Cap - (st.Boost[kind] or 0))
end

-- what a reward row gives, as text (preview = true) or given (preview = false). cost: a purchase's price, or what a
-- grind quest's minutes earn (Refund is a share of it)
local function reward(player: Player, st: any, row: { [string]: any }, cost: number?, preview: boolean): string
	local parts: { string } = {}
	if row.Refund and cost then
		local n = math.floor(cost * row.Refund + 0.5)
		if n > 0 then
			if not preview then
				st.SkipTokens += n -- (not a gain for an "earn tokens" quest)
				LoopState.AddCurrency(player, n, 0)
			end
			table.insert(parts, string.format("%d TOKENS", n))
		end
	end
	local gems = row.Gems or 0
	if row.Boost then
		local kind = row.Boost :: string
		local room = boostRoom(st, kind)
		if room > 1e-6 then
			local add = math.min(Config.Boosts[kind].Step, room)
			if not preview then
				st.Boost[kind] = (st.Boost[kind] or 0) + add
				if kind == "Walk" then
					pcall(TalentSystem.ApplyWalkSpeed, player)
				end
				publishBoosts(player, st)
			end
			table.insert(parts, string.format("+%d%% %s", pct(add), Config.Boosts[kind].Name))
		else
			gems += Config.FallbackGems -- that boost is at its cap
		end
	end
	if gems > 0 then
		-- (B, 2026-11-27, release review #24a) the text shows the gems really given: AddCurrency's result (2x GEMS doubles
		-- them); the preview applies the same pass multiplier (ShopPerks.GemMultiplier)
		local shown = if preview then math.floor(gems * DifficultySystem.Current().Gems + 0.5) * ShopPerks.GemMultiplier(player) else DifficultySystem.ScaleGems(player, gems)
		if not preview and shown > 0 then
			shown = LoopState.AddCurrency(player, 0, shown)
		end
		table.insert(parts, string.format("+%d GEMS", shown))
	end
	return table.concat(parts, "  ")
end

-- (A, 2026-12-13) a bonus quest's boost: its kind and multiplier, for the client's reward chip
local function done(player: Player, text: string, boostKind: string?, mult: number?)
	local r = remote
	if r then
		r:FireClient(player, "Done", text, boostKind, mult)
	end
end
-- (A, 2026-12-13) a timed challenge out of time: "TIME'S UP!"
local function fail(player: Player, text: string)
	local r = remote
	if r then
		r:FireClient(player, "Fail", text)
	end
end

local function clear(player: Player, st: any?)
	if st then
		st.Showing = ""
	end
	if player:GetAttribute("QuestKind") ~= "" then
		player:SetAttribute("QuestKind", "")
	end
	if player:GetAttribute("QuestItem") ~= "" then -- (A, 2026-12-12)
		player:SetAttribute("QuestItem", "")
	end
	if (player:GetAttribute("QuestMaxTool") or "") ~= "" then -- (A, 2026-12-13) Advisor's MAX YOUR TOOL lines
		player:SetAttribute("QuestMaxTool", "")
	end
end

local function eligible(player: Player): boolean
	local tut = player:GetAttribute("TutStep")
	return Config.Enabled and player:GetAttribute("InGame") == true and player:GetAttribute("Eliminated") ~= true
		and not (typeof(tut) == "number" and tut > 0) and PlayerData.Mode(player) ~= "Loading"
end

-- item (A, 2026-12-12): a "Buy" quest's tool or bag, published as QuestItem for its gold outline (QuestClient)
local function set(player: Player, kind: string, sub: string, name: string, cost: number, share: number, count: number, need: number, rewardText: string, no: number, item: any?, extra: any?)
	local itemKey = if item and (item.Kind == "Tool" or item.Kind == "Bag" or Advisor.Where(item) == "Furnace" or item.Sub == "Capacity")
		then item.Kind .. ":" .. item.Id else "" -- (A, 2026-12-13) a HOT MACHINES step too; (B, 2026-12-18) a CAPACITY step (RackV2)
	if player:GetAttribute("QuestItem") ~= itemKey then
		player:SetAttribute("QuestItem", itemKey)
	end
	-- (A, 2026-12-13) a bonus quest's parts for QuestClient: the BONUS tab, its boost (kind, multiplier), a challenge's
	-- seconds left (QuestLeft; -1: no timer), a MAX quest's line name
	local ex = extra or {}
	local fields = { QuestBonus = ex.Bonus == true, QuestBoostKind = ex.BoostKind or "", QuestBoostMult = ex.BoostMult or 0,
		QuestLeft = ex.Left or -1, QuestLine = ex.Line or "" }
	for k, v in fields do
		if player:GetAttribute(k) ~= v then
			player:SetAttribute(k, v)
		end
	end
	player:SetAttribute("QuestSub", sub)
	player:SetAttribute("QuestName", name)
	player:SetAttribute("QuestCost", cost)
	player:SetAttribute("QuestShare", share)
	player:SetAttribute("QuestCount", count)
	player:SetAttribute("QuestNeed", need)
	player:SetAttribute("QuestReward", rewardText)
	player:SetAttribute("QuestNo", no)
	player:SetAttribute("QuestKind", kind) -- (last: the client paints on it)
end

-- a grind quest, sized now: Config.Grind.Minutes of play with the player's tool (the x1.37 simulation's money per second)
local function newGrind(player: Player, st: any): any
	local G = Config.Grind
	local kind = G.Order[(st.GrindIndex - 1) % #G.Order + 1]
	st.GrindIndex += 1
	local def = Economy.Tools[LoopState.GetTool(player)] or Economy.Tools[Config.GrindAfter]
	local t = math.clamp(((def.Number or 2) - 2) / 6, 0, 1) -- tools 2..8 (A, 2026-11-24: 2..10 before the Paddle and Bill Vacuum left)
	local seconds = (G.Minutes[1] + (G.Minutes[2] - G.Minutes[1]) * t) * 60
	local money = (def.Cash or 10) * seconds
	local tokens = money / (LoopConfig.MoneyPerToken or 1) * LoopState.GetStat(player, "TokenBonus", 1) / timedMult(st, "Token") -- (A, 2026-12-13: not a timed boost)
	local need: number
	if kind == "Earn" then
		need = nice(tokens)
	elseif kind == "Burn" then
		need = nice(money / (LoopConfig.BundleValue or 2))
	elseif kind == "Fill" then
		local bagMoney = math.max(1, LoopState.GetBagCapacity(player)) * (G.SpotValue[def.Lift or 1] or 2)
		need = math.clamp(math.floor(money / bagMoney + 0.5), G.Fill[1], G.Fill[2])
	else
		need = math.clamp(math.floor(money * G.GoldShare / G.GoldValue + 0.5), G.Collect[1], G.Collect[2])
	end
	return { Kind = kind, Need = need, Count = 0, Worth = tokens }
end

-- (A, 2026-12-08, record A-2026-12-08-vip-best-buy; user: "la quest del prossimo acquisto ... ci dovrebbe essere sempre
-- quando si approccia il prezzo", "solo per i tool buy, gli upgrade best next buy rimangono nella ui degli upgrade") the
-- next tool in order gets its "Buy the X" quest as soon as the tokens reach Config.ToolQuestAt of its price (each tool
-- once), for every player. Was: only the tools in Config.ToolQuests, at a match minute, so a VIP (who starts with the
-- Bucket and the Die, past GrindAfter) had no purchase quest for a long time. nil: none due.
local function dueToolQuest(player: Player, st: any): any?
	local tokens = player:GetAttribute("Tokens")
	if typeof(tokens) ~= "number" then
		return nil
	end
	for _, o in Advisor.Options(player) do
		if o.Kind == "Tool" then
			if not st.ToolDone[o.Id] and tokens >= (Config.ToolQuestAt or 0.8) * o.Cost then
				st.ToolDone[o.Id] = true
				return o
			end
			return nil
		end
	end
	return nil
end

-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest) the ladder's next item: the next bag (Advisor's
-- next in LoopConfig.Bags) once the tool it goes with is owned, else the next tool; nil once both are past Config.Ladder
local ladderBag: { [string]: number } = {}
for i, b in LoopConfig.Bags do
	ladderBag[b.Id] = i
end
local ladderTool: { [string]: number } = {}
for n, def in ToolConfig.ByNumber do
	ladderTool[def.Id] = n
end
local function ladderNext(player: Player): any?
	local L = Config.Ladder
	if not L then
		return nil
	end
	local tool, bag = nil, nil
	local opts = Advisor.Options(player)
	for _, o in opts do
		if o.Kind == "Tool" and not tool then
			tool = o
		elseif o.Kind == "Bag" and not bag then
			bag = o
		end
	end
	local bi = if bag then ladderBag[bag.Id] else nil
	if bag and bi and bi <= (ladderBag[L.Bag] or 0) then
		local pair = LoopConfig.Bags[bi].Tool
		if pair == nil or pair == "Hand" or Advisor.Done(player, { Kind = "Tool", Id = pair }) then
			return bag
		end
	end
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RackV2: no bag options, so the step above never comes. The held
	-- ladder tool's CAPACITY level 2 (the bag that went with it) is the step instead, before HOT MACHINES and the next tool;
	-- named after the tool ("Raise your Lucky Die's CAPACITY"). Not the Hand's (the ladder starts past it).
	if RACK_V2 then
		for _, o in opts do
			local owner = if o.Kind == "Upgrade" then capTool[o.Id] else nil
			local number = if owner and owner ~= "Hand" then ladderTool[owner] else nil
			if owner and number and o.Level == 2 and number <= (ladderTool[L.Tool] or 0) then
				local tdef = ToolConfig.ById and ToolConfig.ById[owner]
				return { Kind = "Upgrade", Id = o.Id, Name = if tdef and tdef.Name then tdef.Name else owner, Cost = o.Cost,
					Prio = o.Prio, Level = 2, Sub = "Capacity" }
			end
		end
	end
	-- (A, 2026-12-13, record A-2026-12-13-furnace-best-buy; user: "aggiungila nel best buy consigli") a due HOT MACHINES
	-- level (Advisor.FurnaceDue: the tool's bag bought, <= half the next tool) comes before the next tool, in every tool gap
	-- (past Config.Ladder too): "Upgrade HOT MACHINES at the BURN MACHINE". A MAX YOUR TOOL quest still goes first (dueMax).
	local hm = Advisor.FurnaceDue(player, opts)
	if hm then
		return hm
	end
	local tn = if tool then ladderTool[tool.Id] else nil
	if tool and tn and tn <= (ladderTool[L.Tool] or 0) then
		return tool
	end
	return nil
end

-- ===== (A, 2026-12-13, record A-2026-12-13-varied-quests-timed-boosts) BONUS QUESTS =====
-- The timed boosts: st.Timed[kind] = { Mult, Left } (seconds of play left). They count down only while this player's heist
-- runs (ShopPerks' 2x boost rule: in the heist, not out, not won, no ending, no cutscene). Token and Walk go through the
-- stat hook above, Grab through VaultSystem's collect hook (QuestSystem.Start).
local BOOST_KINDS = { "Token", "Grab", "Walk" }
local function boostSeconds(): number
	return math.clamp(SP.Seconds or 120, 1, 180)
end
local function publishTimed(player: Player, st: any)
	for _, kind in BOOST_KINDS do
		local t = st.Timed[kind]
		local on = t ~= nil and t.Left > 0
		local m = if on then t.Mult else nil
		local left = if on then math.ceil(t.Left) else nil
		if player:GetAttribute("QBoost_" .. kind) ~= m then
			player:SetAttribute("QBoost_" .. kind, m)
		end
		if player:GetAttribute("QBoostLeft_" .. kind) ~= left then
			player:SetAttribute("QBoostLeft_" .. kind, left)
		end
	end
end
-- the same kind won again: its time adds up, at the bigger multiplier (A, 2026-12-17, record
-- A-2026-12-17-rebalance-length; user: a repeated free buff stacks its time, not its effect. Was: the clock started over)
local function grantTimed(player: Player, st: any, kind: string, mult: number)
	local t = st.Timed[kind]
	if t and t.Left > 0 then
		t.Mult = math.max(t.Mult, mult)
		t.Left += boostSeconds()
	else
		st.Timed[kind] = { Mult = mult, Left = boostSeconds() }
	end
	publishTimed(player, st)
	if kind == "Walk" then
		pcall(TalentSystem.ApplyWalkSpeed, player)
	end
end
-- "2x TOKENS FOR 2 MIN"
local function timedText(kind: string, mult: number): string
	local b = TB[kind]
	local s = boostSeconds()
	local x = if mult == math.floor(mult) then string.format("%dx", mult) else string.format("%.1fx", mult)
	return string.format("%s %s FOR %s", x, if b then b.Name else string.upper(kind),
		if s % 60 == 0 then string.format("%d MIN", s // 60) else string.format("%d SEC", s))
end
local function cutsceneNow(): boolean
	local es = ReplicatedStorage:FindFirstChild("EventState")
	local at = if es then es:GetAttribute("CutAt") else nil
	local len = if es then es:GetAttribute("CutLen") else nil
	if typeof(at) ~= "number" or at <= 0 or typeof(len) ~= "number" then
		return false
	end
	local t = workspace:GetServerTimeNow()
	return t >= at and t <= at + len
end
local function boostRuns(player: Player): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true and player:GetAttribute("Eliminated") ~= true
		and not LoopState.IsCompleted() and ReplicatedStorage:FindFirstChild("EndingScene") == nil
		and player:GetAttribute("InCutscene") ~= true and not cutsceneNow()
end

-- the player's own pace, for the timed challenges: seconds of heist played, gold bars and diamonds picked up, when the
-- bag last turned full (by UserId, for the match)
local pace: { [number]: any } = {}
local function fillCycle(uid: number): number?
	local f = pace[uid] and pace[uid].Fulls
	if not f or #f < 3 then
		return nil
	end
	local gaps: { number } = {}
	for i = 2, #f do
		local d = f[i] - f[i - 1]
		if d > 5 and d < 400 then -- (not a break in the lobby)
			table.insert(gaps, d)
		end
	end
	if #gaps < 2 then
		return nil
	end
	table.sort(gaps)
	return gaps[(#gaps + 1) // 2]
end
-- the next timed challenge (FillTimed / GoldTimed in turn), sized from that pace; nil: none fits (no gold picked up)
local function newChallenge(player: Player, st: any): any?
	local list = SP.Challenges
	local rows = SP.ChallengeRewards
	if not list or #list == 0 or not rows or #rows == 0 then
		return nil
	end
	local p = pace[player.UserId]
	for _ = 1, #list do
		st.ChalIndex = st.ChalIndex % #list + 1
		local c = list[st.ChalIndex]
		local need: number? = nil
		if c.Kind == "FillTimed" then
			local cycle = fillCycle(player.UserId) or c.Default
			need = math.clamp(math.floor(c.Seconds * c.Pace / math.max(5, cycle)), c.Min, c.Max)
		elseif c.Kind == "GoldTimed" then
			local play = if p then p.Play else 0
			local gold = if p then p.Gold else 0
			if not (play >= 120 and gold <= 0) then
				local rate = if play >= 60 then gold / play else c.Default
				need = math.clamp(math.floor(rate * c.Seconds * c.Pace + 0.5), c.Min, c.Max)
			end
		end
		if need then
			st.ChalRot += 1
			local r = rows[(st.ChalRot - 1) % #rows + 1]
			return { Kind = c.Kind, Need = need, Count = 0, Left = c.Seconds, Seconds = c.Seconds, Tries = 1, BoostKind = r.Kind, Mult = r.Mult }
		end
	end
	return nil
end

-- MAX YOUR TOOL: the newest tool owned, its upgrade lines (LoopConfig.Upgrades; levels in player attributes Up_<line>)
local TOP_TOOL = 0
for n in ToolConfig.ByNumber do
	TOP_TOOL = math.max(TOP_TOOL, n)
end
local function newestTool(player: Player): string?
	for n = TOP_TOOL, 2, -1 do
		local def = ToolConfig.ByNumber[n]
		if def and Advisor.Done(player, { Kind = "Tool", Id = def.Id }) then
			return def.Id
		end
	end
	return nil
end
local function toolLines(id: string): { any }
	local U = LoopConfig.Upgrades
	local info = if U and U.Tools then U.Tools[id] else nil
	return if info and info.Upgrades then info.Upgrades else {}
end
local function lineLevel(player: Player, def: any): number
	local v = player:GetAttribute("Up_" .. def.Id)
	return if typeof(v) == "number" then v else 1
end
-- levels bought / levels to buy on the quest's lines
local function maxProgress(player: Player, mq: any): (number, number)
	local have, need = 0, 0
	for _, def in toolLines(mq.Tool) do
		if mq.Line == nil or def.Id == mq.Line then
			local top = #def.Levels
			need += top - 1
			have += math.clamp(lineLevel(player, def) - 1, 0, top - 1)
		end
	end
	return have, need
end
-- the quest's best next upgrade among Advisor's options (nil while another tool is equipped)
local function maxPick(player: Player, mq: any): any?
	local mine: { [string]: boolean } = {}
	for _, def in toolLines(mq.Tool) do
		if mq.Line == nil or def.Id == mq.Line then
			mine[def.Id] = true
		end
	end
	local ok, options = pcall(Advisor.Options, player)
	if not ok or type(options) ~= "table" then
		return nil
	end
	local best, bestV = nil, -math.huge
	for _, o in options do
		if o.Kind == "Upgrade" and mine[o.Id] then
			local okV, v = pcall(Advisor.Value, player, o)
			local val = if okV and typeof(v) == "number" then v else 0
			if val > bestV then
				best, bestV = o, val
			end
		end
	end
	return best
end
-- a late tool's line: the one whose next level is worth most now
local function bestLine(player: Player, id: string): any?
	local best, bestV = nil, -math.huge
	for _, def in toolLines(id) do
		local level = lineLevel(player, def)
		local nxt = def.Levels[level + 1]
		if nxt then
			local o = { Kind = "Upgrade", Id = def.Id, Name = def.Name or def.Id, Cost = if typeof(nxt.Cost) == "number" then nxt.Cost else 1, Prio = 2, Level = level + 1 }
			local okV, v = pcall(Advisor.Value, player, o)
			local val = if okV and typeof(v) == "number" then v else 0
			if val > bestV then
				best, bestV = def, val
			end
		end
	end
	return best
end
-- the MAX quest due now, or nil: the newest tool, not maxed yet, once the ladder's bag that goes with it is bought
local function dueMax(player: Player, st: any, lo: any?): any?
	if not SP.Enabled then
		return nil
	end
	local id = newestTool(player)
	if not id or st.MaxDone[id] then
		return nil
	end
	for n = 2, (ladderTool[id] or 2) - 1 do -- (older tools are never asked for)
		local d = ToolConfig.ByNumber[n]
		if d then
			st.MaxDone[d.Id] = true
		end
	end
	-- (A, 2026-12-13, independent review) it waits while the ladder still has a bag or an older tool to buy, so it never
	-- hides a ladder step that is still to come (that step's reward would be paid unseen)
	-- (B, 2026-12-18) RackV2: or its CAPACITY step (ladderNext), the old bag step
	if lo and (lo.Kind == "Bag" or lo.Sub == "Capacity" or (lo.Kind == "Tool" and (ladderTool[lo.Id] or 99) < (ladderTool[id] or 0))) then
		return nil
	end
	local rows = SP.MaxRewards
	if not rows or #rows == 0 then
		return nil
	end
	local line = if SP.MaxFull and SP.MaxFull[id] then nil else bestLine(player, id)
	local mq: any = { Tool = id, Line = if line then line.Id else nil, LineName = if line then (line.Name or line.Id) else "" }
	local have, need = maxProgress(player, mq)
	if need <= 0 or have >= need then
		st.MaxDone[id] = true -- (nothing left to buy)
		return nil
	end
	st.MaxRot += 1
	local r = rows[(st.MaxRot - 1) % #rows + 1]
	local def = ToolConfig.ByNumber[ladderTool[id] or 0]
	mq.Name = if def and def.Name then def.Name else id
	mq.BoostKind, mq.Mult = r.Kind, r.Mult
	return mq
end

-- (A, 2026-12-13, user: "Tool se già pagabile") while a MAX quest runs, the next tool goes first once the tokens pay it:
-- the strip asks for it and it is the BEST BUY; the MAX waits (it ends with no reward if that tool is bought)
local function maxYield(player: Player, mq: any): any?
	local tk = player:GetAttribute("Tokens")
	if typeof(tk) ~= "number" then
		return nil
	end
	for _, o in Advisor.Options(player) do
		if o.Kind == "Tool" and (ladderTool[o.Id] or 0) > (ladderTool[mq.Tool] or 0) and tk >= o.Cost then
			return o
		end
	end
	return nil
end

-- every second: the timed boosts' clocks, the challenge's clock while it shows, the player's heist time
local function timeTick(player: Player, dt: number)
	local st = states[player.UserId]
	if not st or not boostRuns(player) then
		return
	end
	local pc = pace[player.UserId]
	if pc then
		pc.Play += dt
	end
	local changed, walkEnded = false, false
	for kind, t in st.Timed do
		-- (A, 2026-12-17) the TOKENS boost waits while another free token boost runs (FreeBuffs)
		if t.Left > 0 and (kind ~= "Token" or FreeBuffs.Runs(player, "Token", "QuestToken")) then
			t.Left = math.max(0, t.Left - dt)
			changed = true
			if t.Left <= 0 then
				st.Timed[kind] = nil
				walkEnded = walkEnded or kind == "Walk"
				if kind == "Grab" then
					st.GrabCarry = 0
				end
			end
		end
	end
	if changed then
		publishTimed(player, st)
	end
	if walkEnded then
		pcall(TalentSystem.ApplyWalkSpeed, player)
	end
	local ch = st.Challenge
	if ch and st.Showing == "Challenge" and ch.Left > 0 and ch.Count < ch.Need then
		ch.Left = math.max(0, ch.Left - dt)
		player:SetAttribute("QuestLeft", math.ceil(ch.Left))
	end
end

local gone: { [Player]: boolean } = {} -- (leaving: a tick already queued must not make a new state)

local function tick(player: Player)
	if not player.Parent or gone[player] then
		return
	end
	-- (B, 2026-12-05) the BEST BUY kept fixed, for the quest and every BEST BUY mark (also in the tutorial)
	if player:GetAttribute("InGame") == true then
		-- (A, 2026-12-07, fix list) while a tool quest shows, its tool is the pick
		local cur = states[player.UserId]
		local tq = if cur then cur.ToolQuest else nil
		-- (A, 2026-12-12) the ladder's item, once the tokens pay it, is the pick
		local lq = if cur then cur.Ladder else nil
		local tokens = player:GetAttribute("Tokens")
		-- (A, 2026-12-13) MAX YOUR TOOL: that tool's best next upgrade is the pick
		local my = if cur and cur.Max and eligible(player) then maxYield(player, cur.Max) else nil -- (the next tool, paid: first)
		local mp = if cur and cur.Max and not my and eligible(player) then maxPick(player, cur.Max) else nil
		-- (A, 2026-12-15, record A-2026-12-15-two-best-buys) two picks: the BEST BUY (racks) and the BEST UPGRADE
		-- (Advisor.PickAttr). A quest's item is the pick of its kind; the other pick is kept as usual.
		local forced = if my then my
			elseif mp then mp
			elseif lq and not Advisor.Done(player, lq) and typeof(tokens) == "number" and tokens >= lq.Cost then lq
			elseif tq and not Advisor.Done(player, tq) then tq
			else nil
		if forced then
			if player:GetAttribute(Advisor.PickAttr(forced)) ~= Advisor.Key(forced) then
				pcall(Advisor.SetPick, player, forced)
			end
			pcall(if Advisor.IsPurchase(forced) then Advisor.KeepUpgrade else Advisor.KeepBuy, player)
		else
			pcall(Advisor.KeepPick, player)
		end
	end
	if not eligible(player) then
		local old = states[player.UserId]
		if old then
			old.Target, old.Prev = nil, nil -- (no reward later for a purchase made while ineligible, e.g. in the tutorial)
			old.Ladder = nil
		end
		clear(player, old)
		return
	end
	local st = stateOf(player)
	for _ = 1, 8 do -- (a passed milestone, a finished quest and the next one in one go)
		-- the "next purchase" target was bought: done (or the one just replaced, if its purchase landed late)
		local target = st.Target
		if not (target and Advisor.Done(player, target)) and st.Prev and os.clock() < st.PrevUntil and Advisor.Done(player, st.Prev) then
			target = st.Prev
		end
		if target and Advisor.Done(player, target) then
			st.Target, st.Prev = nil, nil
			st.Buys += 1
			st.SinceSpecial += 1 -- (A, 2026-12-13) quests since the last bonus quest
			local text = reward(player, st, buyRow(st.Buys), target.Cost, false)
			st.No += 1
			done(player, text)
			continue
		end
		-- a vault milestone: done at its share, shown from MilestoneLead before it
		local m = Config.Milestones[st.NextMilestone]
		local share = burnedShare()
		if m and share >= m.Share then
			st.NextMilestone += 1
			local text = reward(player, st, { Gems = m.Gems, Boost = m.Boost }, nil, false)
			st.No += 1
			done(player, text)
			continue
		end
		if m and share >= m.Share - Config.MilestoneLead then
			st.Showing = "Vault"
			set(player, "Vault", "Vault", "", 0, pct(m.Share), 0, 0, reward(player, st, { Gems = m.Gems, Boost = m.Boost }, nil, true), st.No)
			return
		end
		-- until the tool after the Hand: the purchase the Advisor recommends, kept fixed (B, 2026-12-05: the BEST BUY)
		if not Advisor.Done(player, { Kind = "Tool", Id = Config.GrindAfter }) then
			local o = Advisor.KeepPick(player)
			if not o then
				st.Target = nil
				clear(player, st)
				return
			end
			local old = st.Target
			if old and Advisor.Key(old) ~= Advisor.Key(o) then
				st.Prev, st.PrevUntil = old, os.clock() + 2
			end
			st.Target = o
			st.Showing = "Buy"
			set(player, "Buy", o.Kind, o.Name, o.Cost, 0, 0, 0, reward(player, st, buyRow(st.Buys + 1), o.Cost, true), st.No, o)
			return
		end
		-- (A, 2026-12-12) the ladder: the next tool or bag in turn up to Config.Ladder, as a "next purchase" target (done
		-- above once bought, the one just replaced too if its purchase lands late)
		local lo = ladderNext(player)
		-- (A, 2026-12-13, independent review) a tool quest bought is paid at once, also when a MAX quest takes the strip now
		local tqd = st.ToolQuest
		if tqd and Advisor.Done(player, tqd) then
			st.ToolQuest = nil
			st.Buys += 1
			st.SinceSpecial += 1
			local text = reward(player, st, buyRow(st.Buys), tqd.Cost, false)
			st.No += 1
			done(player, text)
			continue
		end
		-- (A, 2026-12-13) MAX YOUR TOOL, after each new tool (before the ladder's next step): its upgrades, the BEST BUY
		-- meanwhile; a newer tool bought first drops it (no reward)
		local mq = st.Max
		if mq and newestTool(player) ~= mq.Tool then
			st.Max, mq = nil, nil
		end
		if not mq then
			mq = dueMax(player, st, lo)
			st.Max = mq
		end
		if mq then
			local have, need = maxProgress(player, mq)
			if have >= need then
				st.Max = nil
				st.MaxDone[mq.Tool] = true
				st.SinceSpecial = 0
				player:SetAttribute("QuestMaxTool", "")
				grantTimed(player, st, mq.BoostKind, mq.Mult)
				st.No += 1
				done(player, timedText(mq.BoostKind, mq.Mult), mq.BoostKind, mq.Mult)
				continue
			end
			-- (A, 2026-12-13, user: "Tool se già pagabile") the next tool, once the tokens pay it, goes first: a "Buy" quest
			-- for it (a next-purchase target, paid once bought) while the MAX waits; spent below its price, the MAX is back
			local my = maxYield(player, mq)
			if my then
				if player:GetAttribute(Advisor.PickAttr(my)) ~= Advisor.Key(my) then
					pcall(Advisor.SetPick, player, my)
				end
				local old = st.Target
				if old and Advisor.Key(old) ~= Advisor.Key(my) then
					st.Prev, st.PrevUntil = old, os.clock() + 2
				end
				st.Target = my
				st.Ladder = nil
				st.Showing = "Buy"
				set(player, "Buy", "Tool", my.Name, my.Cost, 0, 0, 0, reward(player, st, buyRow(st.Buys + 1), my.Cost, true), st.No, my)
				return
			end
			local key = mq.Tool .. (if mq.Line then ":" .. mq.Line else "")
			if player:GetAttribute("QuestMaxTool") ~= key then
				player:SetAttribute("QuestMaxTool", key)
			end
			st.Ladder = nil
			local pick = maxPick(player, mq)
			if pick and player:GetAttribute(Advisor.PickAttr(pick)) ~= Advisor.Key(pick) then
				pcall(Advisor.SetPick, player, pick)
			end
			st.Showing = "Max"
			set(player, "Max", if mq.Line then "MaxLine" else "MaxTool", mq.Name, if pick then pick.Cost else 0, 0, have, need,
				timedText(mq.BoostKind, mq.Mult), st.No, nil, { Bonus = true, BoostKind = mq.BoostKind, BoostMult = mq.Mult, Line = mq.LineName })
			return
		end
		if (player:GetAttribute("QuestMaxTool") or "") ~= "" then
			player:SetAttribute("QuestMaxTool", "")
		end
		st.Ladder = lo
		if lo then
			-- (A, 2026-12-12, independent review) the pick moves with the step at once: the pick block above read the step
			-- before this purchase, so KeepPick could show another pick for up to a second
			local tk = player:GetAttribute("Tokens")
			if typeof(tk) == "number" and tk >= lo.Cost and player:GetAttribute(Advisor.PickAttr(lo)) ~= Advisor.Key(lo) then
				pcall(Advisor.SetPick, player, lo)
			end
			local old = st.Target
			if old and Advisor.Key(old) ~= Advisor.Key(lo) then
				st.Prev, st.PrevUntil = old, os.clock() + 2
			end
			st.Target = lo
			st.Showing = "Buy"
			-- (B, 2026-12-18) RackV2: a CAPACITY step shows as QuestSub "Capacity" (QuestConfig.Text.Capacity)
			set(player, "Buy", lo.Sub or lo.Kind, lo.Name, lo.Cost, 0, 0, 0, reward(player, st, buyRow(st.Buys + 1), lo.Cost, true), st.No, lo)
			return
		end
		st.Target, st.Prev = nil, nil
		-- a tool quest in progress
		local tq = st.ToolQuest
		if tq then
			if Advisor.Done(player, tq) then
				st.ToolQuest = nil
				st.Buys += 1
				st.SinceSpecial += 1
				local text = reward(player, st, buyRow(st.Buys), tq.Cost, false)
				st.No += 1
				done(player, text)
				continue
			end
			-- (A, 2026-12-07, fix list) the tool asked for stays until it is bought (B, 2026-12-05: it followed the BEST BUY).
			-- The price is Advisor's live one for that tool, already through ShopPrice.For (A, 2026-12-03, record
			-- A-2026-12-03-eight-item-list: as the rack takes it; a DISCOUNT bought meanwhile shows too).
			st.Showing = "Buy"
			local liveCost = tq.Cost
			for _, o in Advisor.Options(player) do
				if o.Kind == "Tool" and o.Id == tq.Id then
					liveCost = o.Cost
					break
				end
			end
			set(player, "Buy", "Tool", tq.Name, liveCost, 0, 0, 0, reward(player, st, buyRow(st.Buys + 1), tq.Cost, true), st.No, tq)
			return
		end
		-- (A, 2026-12-13) a timed challenge under way (QuestKind "Challenge"): done, or out of time (one more try, then the
		-- next quest); its clock runs only while it shows (timeTick)
		local ch = st.Challenge
		if ch then
			if ch.Count >= ch.Need then
				st.Challenge = nil
				st.SinceSpecial = 0
				grantTimed(player, st, ch.BoostKind, ch.Mult)
				st.No += 1
				done(player, timedText(ch.BoostKind, ch.Mult), ch.BoostKind, ch.Mult)
				continue
			end
			if ch.Left <= 0 then
				if ch.Tries < (SP.Tries or 2) then
					ch.Tries += 1
					ch.Count, ch.Left = 0, ch.Seconds
					fail(player, Config.Text.TimeUp)
				else
					st.Challenge = nil
					st.SinceSpecial = 0
					st.No += 1
					fail(player, Config.Text.TimeUpSkip)
					continue
				end
			end
			st.Showing = "Challenge"
			set(player, "Challenge", ch.Kind, "", 0, 0, ch.Count, ch.Need, timedText(ch.BoostKind, ch.Mult), st.No, nil,
				{ Bonus = true, BoostKind = ch.BoostKind, BoostMult = ch.Mult, Left = math.ceil(ch.Left) })
			return
		end
		-- the grind quest in progress: done?
		local g = st.Grind
		if g and g.Count >= g.Need then
			st.Grind = nil
			st.Buys += 1
			st.SinceSpecial += 1
			local text = reward(player, st, buyRow(st.Buys), g.Worth, false)
			st.No += 1
			done(player, text)
			continue
		end
		-- the next tool's quest once the tokens near its price (A, 2026-12-08: over a grind quest too, which waits with its
		-- progress and comes back after the purchase; was only between two grind quests, at a match minute)
		local due = dueToolQuest(player, st)
		if due then
			st.ToolQuest = due
			pcall(Advisor.SetPick, player, due) -- (A, 2026-12-07) the BEST BUY marks name the same tool
			continue
		end
		-- else the grind quest in progress, or the next one
		if not g then
			-- (A, 2026-12-13) every SP.Every-th quest of the grind: a timed challenge in its place
			if SP.Enabled and st.SinceSpecial >= (SP.Every or 3) - 1 then
				local c = newChallenge(player, st)
				if c then
					st.Challenge = c
					continue
				end
			end
			g = newGrind(player, st)
			st.Grind = g
		end
		st.Showing = "Grind"
		set(player, "Grind", g.Kind, "", 0, 0, g.Count, g.Need, reward(player, st, buyRow(st.Buys + 1), g.Worth, true), st.No)
		return
	end
end

-- several attributes change in one server step (a purchase sets the tokens and what is owned): one look, after them
local queued: { [Player]: boolean } = {}
local function queue(player: Player)
	if queued[player] then
		return
	end
	queued[player] = true
	task.defer(function()
		queued[player] = nil
		tick(player)
	end)
end

-- progress of the grind quest on show
local function addProgress(player: Player, kind: string, n: number)
	local st = states[player.UserId]
	if not st or n <= 0 then
		return
	end
	-- (A, 2026-12-13) the timed challenge on show: bags filled / gold picked up, while its clock runs
	local ch = st.Challenge
	if ch and st.Showing == "Challenge" then
		if ch.Left > 0 and ch.Count < ch.Need and ((kind == "Fill" and ch.Kind == "FillTimed") or (kind == "Collect" and ch.Kind == "GoldTimed")) then
			ch.Count = math.min(ch.Need, ch.Count + n)
			player:SetAttribute("QuestCount", ch.Count)
			if ch.Count >= ch.Need then
				queue(player)
			end
		end
		return
	end
	if st.Showing ~= "Grind" then
		return
	end
	local g = st.Grind
	if g and g.Kind == kind and g.Count < g.Need then
		g.Count = math.min(g.Need, g.Count + n)
		player:SetAttribute("QuestCount", g.Count)
		if g.Count >= g.Need then
			queue(player)
		end
	end
end

local WATCH = { Tokens = true, ToolsOwned = true, BagsOwned = true, BagId = true, BagLevel = true, WeaponsOwned = true, Tool = true,
	Gear = true, InGame = true, Eliminated = true, TutStep = true }

function QuestSystem.Start()
	if started then
		return
	end
	started = true
	LoopState.SetStatBonus(statBonus)
	-- (A, 2026-12-13) the GRAB boost: after every take, (x - 1) times as many items again (the raid's GRAB AMOUNT on top:
	-- the two multiply), fractions carried over; taken and shown as EventBuffService and the talents do
	VaultSystem.AddCollectHook(function(player: Player, n: number, lastId: number)
		local st = states[player.UserId]
		if not st or typeof(n) ~= "number" or n <= 0 then
			return
		end
		local m = timedMult(st, "Grab")
		if m <= 1 then
			return
		end
		local raid = player:GetAttribute("BuffGrabAmount")
		local owed = (st.GrabCarry or 0) + n * (m - 1) * (1 + (if typeof(raid) == "number" then math.max(0, raid) else 0))
		local whole = math.floor(owed)
		st.GrabCarry = owed - whole
		if whole > 0 then
			task.defer(function() -- (after this take's own pickup message)
				if not player.Parent then
					return
				end
				local ok, taken, kinds = pcall(VaultSystem.TakeBonus, player, lastId, whole)
				if ok and type(taken) == "table" and #taken > 0 then
					PickupFx.Send(player, taken, kinds)
				end
			end)
		end
	end)
	local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	local r = Instance.new("RemoteEvent")
	r.Name = "Quests"
	r.Parent = remotes
	remote = r
	-- burned bundles: the money of the player's own deposits
	LoopState.OnPlayerEvent(function(p: Player, kind: string, _items: any, money: any)
		if kind == "Deposit" and typeof(money) == "number" then
			addProgress(p, "Burn", math.floor(money / (LoopConfig.BundleValue or 2)))
		end
	end)
	local function watch(p: Player)
		local uid = p.UserId
		-- (B, 2026-11-27, save data v2) back in this match (a rejoin): the user's quest state goes on; what belonged to the
		-- old Player object starts over (the strip on show, the quest tokens not to count) and the boosts are shown again
		local back = states[uid]
		if back then
			back.Showing = ""
			back.SkipTokens = 0
			publishBoosts(p, back)
			publishTimed(p, back) -- (A, 2026-12-13)
		end
		pace[uid] = pace[uid] or { Play = 0, Gold = 0, Fulls = {} }
		local last: { [string]: number } = {}
		local function num(name: string): number
			local v = p:GetAttribute(name)
			return if typeof(v) == "number" then v else 0
		end
		for _, name in { "Tokens", "BagGold", "BagDiamond" } do
			last[name] = num(name)
		end
		-- (B, 2026-11-27, save data v2) Tokens not published yet: its first value is where the count starts, not a gain (a
		-- rejoin's restored tokens never complete an "earn tokens" quest)
		local hasTokens = p:GetAttribute("Tokens") ~= nil
		local wasFull = false
		p.AttributeChanged:Connect(function(name: string)
			if name == "InGame" and p:GetAttribute("InGame") == true and not firstInGame[uid] then
				firstInGame[uid] = os.clock()
			end
			if name == "Tokens" then
				local v = num("Tokens")
				local gain = if hasTokens then v - last.Tokens else 0
				hasTokens = true
				last.Tokens = v
				if gain > 0 then
					local st = states[uid]
					if st and st.SkipTokens > 0 then
						local skip = math.min(st.SkipTokens, gain)
						st.SkipTokens -= skip
						gain -= skip
					end
					addProgress(p, "Earn", gain)
				end
			elseif name == "BagGold" or name == "BagDiamond" then
				local v = num(name)
				local gain = v - last[name]
				last[name] = v
				if gain > 0 and pace[uid] then
					pace[uid].Gold += gain -- (A, 2026-12-13) the player's pace
				end
				addProgress(p, "Collect", gain)
			elseif name == "BagSpace" or name == "BagCapacity" then
				local cap = num("BagCapacity")
				local full = cap > 0 and num("BagSpace") >= cap
				if full and not wasFull then
					local pc = pace[uid]
					if pc then -- (A, 2026-12-13) the player's own pace sizes the timed challenges
						table.insert(pc.Fulls, os.clock())
						if #pc.Fulls > 6 then
							table.remove(pc.Fulls, 1)
						end
					end
					addProgress(p, "Fill", 1)
				end
				wasFull = full
			end
			if WATCH[name] or name:sub(1, 3) == "Up_" then
				queue(p)
			end
		end)
		if p:GetAttribute("InGame") == true and not firstInGame[uid] then
			firstInGame[uid] = os.clock()
		end
		queue(p)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		task.spawn(watch, p)
	end
	Players.PlayerRemoving:Connect(function(p)
		gone[p] = true
		-- (B, 2026-11-27, save data v2) states and firstInGame stay (by UserId) for the rest of the match: a rejoin goes on
		queued[p] = nil
		task.delay(5, function()
			gone[p] = nil
		end)
	end)
	-- the vault's progress, the tool quests' minutes and anything missed: a light look every second
	task.spawn(function()
		local lastAt = os.clock()
		while true do
			task.wait(1)
			local now = os.clock()
			local dt = math.clamp(now - lastAt, 0, 3)
			lastAt = now
			for _, p in Players:GetPlayers() do
				local ok, err = pcall(timeTick, p, dt) -- (A, 2026-12-13) the timed boosts and challenges
				if not ok then
					warn("[QuestSystem]", err)
				end
				queue(p)
			end
		end
	end)
end

function QuestSystem.Boost(player: Player, stat: string): number
	return statBonus(player, stat)
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only. What must go on in a continued heist so that nothing is paid
-- twice: the purchases counted, the NEXT vault milestone (a milestone already paid is never paid again), the quest
-- numbers, the tool quests already past, the boosts earned, the quest clock. The grind quest under way starts over.
function QuestSystem.Export(userId: number): { [string]: any }?
	local st = states[userId]
	if not st then
		return nil
	end
	local toolDone: { string } = {}
	for id, done in st.ToolDone do
		if done then
			table.insert(toolDone, id)
		end
	end
	table.sort(toolDone)
	local boost: { [string]: number } = {}
	for kind, v in st.Boost do
		if type(v) == "number" and v > 0 then
			boost[kind] = v
		end
	end
	local first = firstInGame[userId]
	-- (A, 2026-12-13) the tools already maxed and the bonus quests' turns (a quest under way starts over)
	local maxDone: { string } = {}
	for id, d in st.MaxDone or {} do
		if d then
			table.insert(maxDone, id)
		end
	end
	table.sort(maxDone)
	return { Buys = st.Buys, Ms = st.NextMilestone, No = st.No, Gi = st.GrindIndex, TD = toolDone, B = boost,
		MD = maxDone, SS = st.SinceSpecial or 0, MR = st.MaxRot or 0, CR = st.ChalRot or 0, CI = st.ChalIndex or 0,
		Min = if first then math.floor(os.clock() - first) else 0 }
end
function QuestSystem.Seed(player: Player, q: any)
	if type(q) ~= "table" then
		return
	end
	local function whole(v: any, lo: number, hi: number, default: number): number
		return if type(v) == "number" and v == v then math.clamp(math.floor(v), lo, hi) else default
	end
	local st = stateOf(player)
	st.Buys = whole(q.Buys, 0, 1e6, 0)
	st.NextMilestone = whole(q.Ms, 1, 1000, 1)
	st.No = whole(q.No, 1, 1e6, 1)
	st.GrindIndex = whole(q.Gi, 1, 1e6, 1)
	st.Grind = nil
	st.ToolQuest = nil
	st.Target = nil
	st.Prev = nil
	st.PrevUntil = 0
	st.Showing = ""
	st.SkipTokens = 0
	st.ToolDone = {}
	if type(q.TD) == "table" then
		for _, id in q.TD do
			if type(id) == "string" then
				st.ToolDone[id] = true
			end
		end
	end
	st.Boost = {}
	if type(q.B) == "table" then
		for kind, v in q.B do
			if Config.Boosts[kind] and type(v) == "number" and v == v and v > 0 then
				st.Boost[kind] = math.min(v, 1)
			end
		end
	end
	firstInGame[player.UserId] = os.clock() - whole(q.Min, 0, 1e7, 0)
	-- (A, 2026-12-13) the bonus quests: the tools already maxed and the turns go on; the timed boosts do not
	st.MaxDone = {}
	if type(q.MD) == "table" then
		for _, id in q.MD do
			if type(id) == "string" then
				st.MaxDone[id] = true
			end
		end
	end
	st.SinceSpecial = whole(q.SS, 0, 1e6, 0)
	st.MaxRot = whole(q.MR, 0, 1e6, 0)
	st.ChalRot = whole(q.CR, 0, 1e6, 0)
	st.ChalIndex = whole(q.CI, 0, 1e6, 0)
	st.Max, st.Challenge, st.Timed, st.GrabCarry = nil, nil, {}, 0
	publishTimed(player, st)
	pcall(TalentSystem.ApplyWalkSpeed, player) -- (a WALK boost just dropped)
	publishBoosts(player, st)
end

return QuestSystem
