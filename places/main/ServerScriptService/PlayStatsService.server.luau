--!strict
-- PlayStatsService (Agent A, 2026-12-13, record A-2026-12-13-play-stats-ideal-match; user: "sistema che riesce a
-- raccogliere dati su quante volte ogni player fa determinate azioni nel raggio del loro gameplay, cosi possiamo
-- assicurarci che i player giochino la 'partita ideale'", then "aggiungi anche alcuni tag per upgrade di tool, bags e
-- fornace"; vault notes "Weekend Heist - Analytics" (## Play stats and the ideal match), "Analytics and Funnels"): how
-- often each player does the key actions of a heist, sent as Creator Hub custom events through Systems/Analytics (nothing
-- for the test accounts on live or in a test heist; Studio sends nothing, DevAnalyticsLog prints). Observer only: no game
-- system calls it and it changes nothing in the game.
--   * Counted per player and heist, from the player's first InGame (by UserId: a rejoin goes on with the same counts once
--     back InGame, the checkpoints missed while away skipped; one heist per server):
--       Grabs (items taken: LoopState "Take"), Burns (deposits into the machines: "Deposit"), BagFull (the bag turning
--       full: BagSpace >= BagCapacity), Tokens (every token gain: the Tokens attribute going up,
--       Robux token packs included), Buys (token purchases:
--       Tokens going down), Tool / Bag / Weapons (ladder tools, bags and weapons owned), UpgTool / UpgBag / UpgFurnace /
--       UpgGeneral (levels bought: a tool's upgrades, a bag's capacity levels (BagsOwned "Id:level"), HOT MACHINES (the
--       crew upgrade BurnSpeed), the other General upgrades), Quests (QuestNo going up: one per quest finished, a timed one
--       that ran out included), Revives
--       (teammates revived), Downs (knock-outs), IdleMin (minutes of gaps with no grab, burn or purchase, past their first
--       IdealMatch.IdleCount s; not while downed, out or during a raid), Vault (% of the vault the crew burned).
--   * Snapshots: at each IdealMatch.Checkpoints minute of the player's heist, then once at its end, one custom event per
--     count: Play_<Name>, value = the count so far. Fields: 1 the moment ("02m" ... "45m", or how it ended: Won, GameOver,
--     Lobby, Left), 2 the player (New: the tutorial ran in this heist; Returning), 3 the match (Normal Solo, Normal Duo,
--     Normal 3-4, Hard, Impossible).
--   * Play_Pace at each checkpoint, value 1: the verdict against Systems/IdealMatch (Ahead, OnTrack, Behind, Idle, Tutorial,
--     Out). Fields: the moment, the verdict, the player and crew ("New Solo", "Returning 3-4", "Hard", ...).
--   * Play_Milestone, once per player and heist, value = minutes into the heist. Fields: the milestone (FirstGrab,
--     FirstBurn, FirstBuy, FirstBagFull, FirstQuest, FirstUpgTool, FirstUpgBag, FirstUpgFurnace, FirstUpgGeneral,
--     FirstWeapon, TutorialDone, each ladder tool and bag bought), the player, the match. Tools owned in the first AT_START s
--     (a rejoin, the VIP gift) are not milestones.
--   * Play_Upgrade, every upgrade level bought, value = minutes into the heist. Fields: the kind (Tool, Bag, Furnace,
--     General), the item (the upgrade id, or the bag id for its levels), the level ("Lv2").
--   * Play_MatchEnd, once, value = minutes in the heist. Fields: how it ended, the player, the match. "Lobby" = left within
--     LOBBY_WINDOW s of the LOBBY / ABANDON request (Remotes/EventAction), or InLobby again (Studio); "Left" = any other
--     leave. A player who leaves and rejoins goes on counting and gets a second end (rare; read Left with that in mind).
--   * Load: SNAPSHOT (18) events per player at a checkpoint and 18 at the end (Play_MatchEnd first). A checkpoint waits
--     while Analytics.Room() has no space for all 18 (never half a snapshot); an end uses the budget's priority room.
--     Systems/Analytics caps the valued events per minute so the funnels always get through.
--   * Review fixes (A, 2026-12-13, independent review): the end is sent from PlayerRemoving even with the Player already
--     unparented (opts.leaving); a rejoin reopens the counts only back InGame; a knock-out is one Down (downOpen flag); the
--     clock's work per player runs in pcall.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local Analytics = require(Systems:WaitForChild("Analytics")) :: any
local IdealMatch = require(Systems:WaitForChild("IdealMatch")) :: any
local LoopState = require(Systems:WaitForChild("LoopState")) :: any
local LifeSystem = require(Systems:WaitForChild("LifeSystem")) :: any
local EventSystem = require(Systems:WaitForChild("EventSystem")) :: any
local DifficultySystem = require(Systems:WaitForChild("DifficultySystem")) :: any
local Shared = ReplicatedStorage:WaitForChild("Shared")
local EventConfig = require(Shared:WaitForChild("Events"):WaitForChild("EventConfig")) :: any
local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
local ModeConfig = require(Shared:WaitForChild("Christmas"):WaitForChild("ModeConfig")) :: any -- (B, 2026-12-17)

local AT_START = 10 -- s after the heist start: owned by then = not bought in this heist (as FunnelService's Tools_v1)
local LOBBY_WINDOW = 60 -- s: a leave this soon after the LOBBY / ABANDON request is a return to the lobby

local TOOLS = { "CashBucket", "LuckyDie", "BillRake", "BandMagnet", "IndustrialVacuum", "DominoChip", "JackpotGauntlet" }
local IS_TOOL: { [string]: boolean } = {}
for _, id in TOOLS do
	IS_TOOL[id] = true
end
local IS_BAG: { [string]: boolean } = {} -- every bag (its levels); the bag milestones leave out the starter one
for _, def in LoopConfig.Bags do
	if typeof(def) == "table" and typeof(def.Id) == "string" then
		IS_BAG[def.Id] = true
	end
end
local COUNTS = {
	"Grabs", "Burns", "BagFull", "Tokens", "Buys", "Tool", "Bag", "Weapons",
	"UpgTool", "UpgBag", "UpgFurnace", "UpgGeneral", "Quests", "Revives", "Downs", "IdleMin", "Vault",
}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2: no
-- more bags. No Play_Bag (nothing to own: the tutorial's Pouch is only a marker) and Play_UpgCap in place of Play_UpgBag
-- (a tool's CAPACITY levels bought: Play_Upgrade kind "Cap", milestone FirstUpgCap); the bag-level and bag milestones are
-- off. BagFull / FirstBagFull keep their names (the carried loot reaching the tool's CAPACITY). Off: as before.
local RACK_V2 = (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
if RACK_V2 then
	table.remove(COUNTS, table.find(COUNTS, "Bag") :: number)
	COUNTS[table.find(COUNTS, "UpgBag") :: number] = "UpgCap"
end
local SNAPSHOT = #COUNTS + 1 -- events in one checkpoint or end (the counts, plus Pace or MatchEnd)

type Stat = {
	start: number, -- os.clock of the first InGame
	n: { [string]: number }, -- the event counts (Grabs, Burns, BagFull, Tokens, Buys, Upg*, Quests, Revives, Downs)
	idle: number, -- s
	lastAction: number,
	downOpen: boolean, -- a DOWNED heard, not yet ended by a revive, an extra-life respawn or an out
	tutSeen: boolean,
	tutSince: number?,
	tutTime: number, -- s in the tutorial since the heist start
	cps: { [number]: boolean },
	marks: { [string]: boolean },
	ended: boolean,
	endReason: string?,
}
type Watch = {
	conns: { RBXScriptConnection },
	tokens: number?,
	quest: number?,
	tools: { [string]: boolean }?,
	weapons: number?,
	bags: { [string]: number }?,
	full: boolean,
	lobbyAt: number,
}

local stats: { [number]: Stat } = {}
local watches: { [Player]: Watch } = {}
local badEvents: { [string]: boolean } = {} -- raids running now (idle is not counted then)
local matchOver = false -- won or game over: nothing more is counted

-- ===== helpers =====
local function now(): number
	return os.clock()
end

local function minutes(st: Stat): number
	return math.floor((now() - st.start) / 6 + 0.5) / 10 -- one decimal
end

local function list(v: any): { string }
	local out = {}
	if typeof(v) == "string" then
		for _, entry in v:split(",") do
			local s = entry:match("^%s*(.-)%s*$")
			if s and s ~= "" then
				table.insert(out, s)
			end
		end
	end
	return out
end

local function toolSet(p: Player): { [string]: boolean }
	local set = {}
	for _, entry in list(p:GetAttribute("ToolsOwned")) do
		local id = entry:split(":")[1]
		if IS_TOOL[id] then
			set[id] = true
		end
	end
	return set
end

local function bagLevels(p: Player): { [string]: number }
	local out = {}
	for _, entry in list(p:GetAttribute("BagsOwned")) do
		local parts = entry:split(":")
		local id = parts[1]
		if IS_BAG[id] then
			out[id] = tonumber(parts[2]) or 1
		end
	end
	return out
end

local function crew(): number
	local n = LoopState.GetCrew()
	if typeof(n) ~= "number" or n <= 0 then
		n = 0
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("InGame") == true then
				n += 1
			end
		end
	end
	return math.clamp(math.floor(n), 1, 4)
end

local function difficulty(): string
	local ok, cur = pcall(DifficultySystem.Current)
	local id = if ok and typeof(cur) == "table" then cur.Id else nil
	return if id == "Hard" or id == "Impossible" then id else "Normal"
end

local function matchKind(): string
	local d = difficulty()
	if d ~= "Normal" then
		return d
	end
	local c = crew()
	return if c == 1 then "Normal Solo" elseif c == 2 then "Normal Duo" else "Normal 3-4"
end

local function playerKind(st: Stat): string
	return if st.tutSeen then "New" else "Returning"
end

local function paceGroup(st: Stat): string
	local d = difficulty()
	if d ~= "Normal" then
		return d
	end
	local c = crew()
	return playerKind(st) .. " " .. (if c == 1 then "Solo" elseif c == 2 then "Duo" else "3-4")
end

local function vaultPct(): number
	local folder = ReplicatedStorage:FindFirstChild("LoopState")
	local total = folder and folder:GetAttribute("Total")
	local burned = folder and folder:GetAttribute("Burned")
	if typeof(total) ~= "number" or typeof(burned) ~= "number" or total <= 0 then
		return 0
	end
	return math.floor(math.clamp(burned / total * 100, 0, 100) * 10 + 0.5) / 10
end

local function tutSeconds(st: Stat): number
	local t = st.tutTime
	if st.tutSince then
		t += now() - math.max(st.tutSince :: number, st.start)
	end
	return t
end

local function add(st: Stat, key: string, v: number)
	st.n[key] = (st.n[key] or 0) + v
end

local function action(st: Stat)
	st.lastAction = now()
end

local function getStat(p: Player): Stat?
	local st = stats[p.UserId]
	if st and not st.ended then
		return st
	end
	return nil
end

-- ===== events =====
local function milestone(p: Player, st: Stat, name: string)
	if st.marks[name] then
		return
	end
	st.marks[name] = true
	Analytics.Value(p, "Play_Milestone", minutes(st), { name, playerKind(st), matchKind() })
end

local function upgrade(p: Player, st: Stat, kind: string, item: string, level: number)
	add(st, "Upg" .. kind, 1)
	action(st)
	milestone(p, st, "FirstUpg" .. kind)
	Analytics.Value(p, "Play_Upgrade", minutes(st), { kind, item, "Lv" .. tostring(math.floor(level)) })
end

local function value(p: Player, st: Stat, key: string): number
	if key == "Tool" then
		local n = 0
		for _ in toolSet(p) do
			n += 1
		end
		return n
	elseif key == "Bag" then
		local n = 0
		for _ in list(p:GetAttribute("BagsOwned")) do
			n += 1
		end
		return n
	elseif key == "Weapons" then
		return #list(p:GetAttribute("WeaponsOwned"))
	elseif key == "IdleMin" then
		return math.floor(st.idle / 6 + 0.5) / 10
	elseif key == "Vault" then
		return vaultPct()
	end
	return math.floor(st.n[key] or 0)
end

local function snapshot(p: Player, st: Stat, moment: string, opts: any?)
	local fields = { moment, playerKind(st), matchKind() }
	for _, key in COUNTS do
		Analytics.Value(p, "Play_" .. key, value(p, st, key), fields, opts)
	end
end

local function verdict(p: Player, st: Stat): string
	local step = p:GetAttribute("TutStep")
	if typeof(step) == "number" and step > 0 then
		return "Tutorial"
	end
	if LifeSystem.IsOut(p) then
		return "Out"
	end
	if now() - st.lastAction >= IdealMatch.IdleSeconds then
		return "Idle"
	end
	local played = (now() - st.start - tutSeconds(st)) / 60
	local ideal = IdealMatch.ToolMinutes[crew()] or IdealMatch.ToolMinutes[1]
	local have = toolSet(p)
	local owned, expected, floor = 0, 0, 0
	for _, id in IdealMatch.Order do
		if have[id] then
			owned += 1
		end
		local m = ideal[id]
		if m and m <= played then
			expected += 1
		end
		if m and m * IdealMatch.Behind <= played then
			floor += 1
		end
	end
	if owned > expected then
		return "Ahead"
	elseif owned >= floor then
		return "OnTrack"
	end
	return "Behind"
end

local function checkpoint(p: Player, st: Stat, cp: number)
	local moment = string.format("%02dm", cp)
	snapshot(p, st, moment)
	Analytics.Value(p, "Play_Pace", 1, { moment, verdict(p, st), paceGroup(st) })
end

local function finish(p: Player, st: Stat, reason: string, leaving: boolean?)
	if st.ended then
		return
	end
	if st.tutSince then
		st.tutTime = tutSeconds(st)
		st.tutSince = nil
	end
	st.ended = true
	st.endReason = reason
	-- the end first (it matters most), then the counts; an end may use the budget's priority room
	local opts = { leaving = leaving == true, priority = true }
	Analytics.Value(p, "Play_MatchEnd", minutes(st), { reason, playerKind(st), matchKind() }, opts)
	snapshot(p, st, reason, opts)
end

local function finishAll(reason: string)
	matchOver = true
	for userId, st in stats do
		if not st.ended then
			local p = Players:GetPlayerByUserId(userId)
			if p then
				finish(p, st, reason)
			else
				st.ended = true -- left already (its end was sent then)
			end
		end
	end
end

-- ===== the player's attributes =====
local function onTokens(p: Player, w: Watch, st: Stat)
	local v = p:GetAttribute("Tokens")
	if typeof(v) ~= "number" then
		return
	end
	local was = w.tokens
	w.tokens = v
	if was == nil then
		return -- the baseline (the heist start, or what a rejoin brought back)
	end
	if v > was then
		add(st, "Tokens", v - was)
	elseif v < was then
		add(st, "Buys", 1)
		action(st)
		milestone(p, st, "FirstBuy")
	end
end

local function onQuest(p: Player, w: Watch, st: Stat)
	local v = p:GetAttribute("QuestNo")
	if typeof(v) ~= "number" then
		return
	end
	local was = w.quest
	w.quest = v
	if was ~= nil and v > was then
		add(st, "Quests", v - was)
		milestone(p, st, "FirstQuest")
	end
end

local function onTools(p: Player, w: Watch, st: Stat)
	local have = toolSet(p)
	local was = w.tools
	w.tools = have
	if was == nil then
		return
	end
	local early = now() - st.start <= AT_START
	for _, id in TOOLS do
		if have[id] and not was[id] and not early then
			milestone(p, st, id)
		end
	end
end

local function onWeapons(p: Player, w: Watch, st: Stat)
	local n = #list(p:GetAttribute("WeaponsOwned"))
	local was = w.weapons
	w.weapons = n
	if was ~= nil and n > was and now() - st.start > AT_START then
		milestone(p, st, "FirstWeapon")
	end
end

local function onBags(p: Player, w: Watch, st: Stat)
	if RACK_V2 then
		return -- (B, 2026-12-18) no bag levels to buy (the CAPACITY levels come as "Upgrade" events)
	end
	local levels = bagLevels(p)
	local was = w.bags
	w.bags = levels
	if was == nil then
		return
	end
	for id, lv in levels do
		local before = was[id]
		if before ~= nil and lv > before then -- a level bought (a new bag comes with its first level: the "Bag" event)
			for level = before + 1, lv do
				upgrade(p, st, "Bag", id, level)
			end
		end
	end
end

local function onBagSpace(p: Player, w: Watch, st: Stat)
	local space = p:GetAttribute("BagSpace")
	local cap = p:GetAttribute("BagCapacity")
	local full = typeof(space) == "number" and typeof(cap) == "number" and cap > 0 and space >= cap
	if full and not w.full then
		add(st, "BagFull", 1)
		milestone(p, st, "FirstBagFull")
	end
	w.full = full
end

local function onTutStep(p: Player, st: Stat)
	local s = p:GetAttribute("TutStep")
	if typeof(s) == "number" and s > 0 then
		st.tutSeen = true
		if not st.tutSince then
			st.tutSince = now()
		end
	elseif st.tutSince then
		st.tutTime = tutSeconds(st)
		st.tutSince = nil
		milestone(p, st, "TutorialDone")
	end
end

-- lazy (a rejoin): what is not published yet stays nil, so the first value that comes (the restore) is the baseline
local function baselines(p: Player, w: Watch, lazy: boolean)
	local t = p:GetAttribute("Tokens")
	w.tokens = if typeof(t) == "number" then t else nil
	local q = p:GetAttribute("QuestNo")
	w.quest = if typeof(q) == "number" then q else nil
	local tools = toolSet(p)
	w.tools = if lazy and next(tools) == nil then nil else tools
	local weapons = #list(p:GetAttribute("WeaponsOwned"))
	w.weapons = if lazy and weapons == 0 then nil else weapons
	local bags = bagLevels(p)
	w.bags = if lazy and next(bags) == nil then nil else bags
	local space, cap = p:GetAttribute("BagSpace"), p:GetAttribute("BagCapacity")
	w.full = typeof(space) == "number" and typeof(cap) == "number" and cap > 0 and space >= cap
end

local function begin(p: Player, w: Watch)
	if stats[p.UserId] or matchOver then
		return
	end
	local t = now()
	local st: Stat = {
		start = t,
		n = {},
		idle = 0,
		lastAction = t,
		downOpen = false,
		tutSeen = false,
		tutSince = nil,
		tutTime = 0,
		cps = {},
		marks = {},
		ended = false,
	}
	stats[p.UserId] = st
	baselines(p, w, false)
	local s = p:GetAttribute("TutStep") -- the tutorial may have started before the heist (Studio's lobby)
	if typeof(s) == "number" and s > 0 then
		st.tutSeen = true
		st.tutSince = t
	end
end

local function watch(p: Player)
	local w: Watch = { conns = {}, tokens = nil, quest = nil, tools = nil, weapons = nil, bags = nil, full = false, lobbyAt = -math.huge }
	watches[p] = w
	local function on(attr: string, fn: (Stat) -> ())
		table.insert(w.conns, p:GetAttributeChangedSignal(attr):Connect(function()
			local st = getStat(p)
			if st then
				fn(st)
			end
		end))
	end
	on("Tokens", function(st)
		onTokens(p, w, st)
	end)
	on("QuestNo", function(st)
		onQuest(p, w, st)
	end)
	on("ToolsOwned", function(st)
		onTools(p, w, st)
	end)
	on("WeaponsOwned", function(st)
		onWeapons(p, w, st)
	end)
	on("BagsOwned", function(st)
		onBags(p, w, st)
	end)
	on("BagSpace", function(st)
		onBagSpace(p, w, st)
	end)
	on("BagCapacity", function(st)
		onBagSpace(p, w, st)
	end)
	on("TutStep", function(st)
		onTutStep(p, st)
	end)
	on("InLobby", function(st)
		if p:GetAttribute("InLobby") == true then
			finish(p, st, "Lobby") -- this server's own heist left for its lobby (Studio, the fallback heist)
		end
	end)
	local function inGame()
		if p:GetAttribute("InGame") ~= true or p:GetAttribute("InLobby") == true then
			return
		end
		local st = stats[p.UserId]
		if not st then
			begin(p, w)
		elseif st.ended and st.endReason == "Left" and not matchOver then
			-- a rejoin, back in the heist: the counts go on (a second end will come), the restored values are the new
			-- baselines, the checkpoints missed while away are skipped and the idle clock restarts
			st.ended = false
			st.endReason = nil
			st.lastAction = now()
			st.downOpen = false
			local played = (now() - st.start) / 60
			for _, cp in IdealMatch.Checkpoints do
				if cp <= played then
					st.cps[cp] = true
				end
			end
			baselines(p, w, true)
		end
	end
	table.insert(w.conns, p:GetAttributeChangedSignal("InGame"):Connect(inGame))
	inGame()
end

-- ===== the game's own signals =====
LoopState.OnPlayerEvent(function(p: Player, kind: string, a: any, b: any)
	local st = getStat(p)
	if not st then
		return
	end
	if kind == "Take" then
		if typeof(a) == "number" and a > 0 then
			add(st, "Grabs", a)
			action(st)
			milestone(p, st, "FirstGrab")
		end
	elseif kind == "Deposit" then
		if typeof(a) == "number" and a > 0 then
			add(st, "Burns", 1)
			action(st)
			milestone(p, st, "FirstBurn")
		end
	elseif kind == "Upgrade" then
		if typeof(a) ~= "string" or typeof(b) ~= "number" then
			return
		end
		local def, tool = LoopState.FindUpgrade(a)
		if not def then
			return
		end
		-- (B, 2026-12-18) RackV2: a tool's CAPACITY level is its own kind, "Cap" (it was the bag's level, "Bag")
		local upKind = if a == "BurnSpeed" or LoopState.IsCrewUpgrade(a) then "Furnace" elseif RACK_V2 and def.Capacity then "Cap" elseif tool then "Tool" else "General"
		upgrade(p, st, upKind, a, b)
	elseif kind == "Bag" then
		action(st)
		if not RACK_V2 and typeof(a) == "string" and IS_BAG[a] and a ~= LoopConfig.DefaultBag then -- (B, 2026-12-18: RackV2, no bags)
			milestone(p, st, a)
		end
	end
end)

LifeSystem.OnDowned(function(p: Player)
	local st = getStat(p)
	if st then
		add(st, "Downs", 1)
		st.downOpen = true
	end
end)
local function knocked(p: Player) -- an extra-life respawn or an out: the end of a DOWNED, or a knock-out without one
	local st = getStat(p)
	if st then
		if st.downOpen then
			st.downOpen = false
		else
			add(st, "Downs", 1)
		end
	end
end
LifeSystem.OnRevive(function(p: Player)
	knocked(p)
end)
LifeSystem.OnOut(function(p: Player)
	knocked(p)
end)
LifeSystem.OnRevived(function(downed: Player, by: Player)
	local stDown = if typeof(downed) == "Instance" and downed:IsA("Player") then getStat(downed) else nil
	if stDown then
		stDown.downOpen = false
	end
	local st = if typeof(by) == "Instance" and by:IsA("Player") then getStat(by) else nil
	if st then
		add(st, "Revives", 1)
		action(st)
	end
end)

EventSystem.OnEventStart(function(id: string)
	local def = EventConfig.Events[id]
	if def and not def.Good then
		badEvents[id] = true
	end
end)
EventSystem.OnEventEnd(function(id: string)
	badEvents[id] = nil
end)

LoopState.OnCompleted(function()
	finishAll(if ModeConfig.IsXmas() then "XmasEnd" else "Won") -- (B, 2026-12-17) a Christmas end is no casino win
end)
LifeSystem.OnGameOver(function()
	finishAll("GameOver")
end)

-- the LOBBY / ABANDON request (EventService checks it and calls LifeSystem.ToLobby): a leave right after it is "Lobby"
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	local remote = remotes:WaitForChild("EventAction", math.huge)
	if remote:IsA("RemoteEvent") then
		remote.OnServerEvent:Connect(function(p: Player, kind: unknown)
			if typeof(kind) ~= "string" or (kind ~= "Lobby" and kind ~= "Abandon") then
				return -- only notes the time; EventService checks and acts on the request itself
			end
			local w = watches[p]
			if w then
				w.lobbyAt = now()
			end
		end)
	end
end)

-- ===== the clock: idle time and checkpoints =====
local tickWarned = false
local function tick(p: Player, st: Stat, t: number, dt: number, raid: boolean)
	if not raid and t - st.lastAction > IdealMatch.IdleCount and not LifeSystem.IsDowned(p) and not LifeSystem.IsOut(p) then
		st.idle += dt
	end
	local played = (t - st.start) / 60
	for _, cp in IdealMatch.Checkpoints do
		if not st.cps[cp] and played >= cp then
			if Analytics.Room() >= SNAPSHOT then -- a whole snapshot or none: else try again next second
				st.cps[cp] = true
				checkpoint(p, st, cp)
			end
			break -- one checkpoint a second at most
		end
	end
end
task.spawn(function()
	local last = now()
	while true do
		task.wait(1)
		local t = now()
		local dt = math.min(t - last, 5)
		last = t
		local raid = next(badEvents) ~= nil
		for userId, st in stats do
			if not st.ended then
				local p = Players:GetPlayerByUserId(userId)
				if p and watches[p] then
					local ok, err = pcall(tick, p, st, t, dt, raid) -- one player's error never stops the others' clock
					if not ok and not tickWarned then
						tickWarned = true
						warn("[PlayStats] " .. tostring(err))
					end
				end
			end
		end
	end
end)

Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	task.spawn(watch, p)
end
Players.PlayerRemoving:Connect(function(p: Player)
	local w = watches[p]
	local st = getStat(p)
	if st then
		finish(p, st, if w and now() - w.lobbyAt < LOBBY_WINDOW then "Lobby" else "Left", true)
	end
	if w then
		for _, c in w.conns do
			c:Disconnect()
		end
	end
	watches[p] = nil
end)
