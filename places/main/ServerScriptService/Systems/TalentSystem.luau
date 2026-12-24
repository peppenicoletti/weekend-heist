--!strict
-- TalentSystem (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): "Talenti della banda", the gem skill tree.
-- Numbers and texts: ReplicatedStorage.Shared.TalentConfig. Saved levels and gems: Systems/PlayerData.
--   * Purchases (Request): only in the lobby (InLobby), only with loaded data, one request at a time and a few a second;
--     the node, its prerequisite, its top level and the gems are checked here; the gems are taken and the level raised in
--     the same step (nothing yields in between), then the profile is saved. Equip: a final the player owns, in the lobby.
--   * Effects (hooks set by ServerScriptService/TalentService):
--     Raccolta fortunata, Effetto domino, Mani d'oro, Adrenalina: OnCollected (VaultSystem, every take) asks for extra
--       items next to the last one taken (VaultSystem.TakeBonus: from the vault, bag space and the tool's lift checked).
--       Chances and counters count collected items, so every tool gets the same share; extra items never come back here.
--     Doppio fondo: CapacityBonus (LoopState's bag capacity). Fodera blindata: StealShare (EnemySystem's guard steal).
--     Fornace turbo: DepositRate (MachineSystem: the deposit's HOT MACHINES rate). Secondo fiato: Regen; Ultima
--       possibilita: Lethal (LifeSystem). Adrenalina: EventEnded (a won raid) for who fought (NoteFight) and is in the game.
--     Walk speed: WalkSpeed / ApplyWalkSpeed (Main, UpgradeSystem): SPEEDY FEET's speed times the talent bonus (cap).
--   * Player attributes: Tal_<Id> (levels), TalEquipped, TalState (PlayerData), and for the in-game badge TalCharge
--     (0..1), TalUntil (server time a bonus window ends), TalLastChance (used this match).
--   * VIP (Agent B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks; user: "hai la possibilità di maxare un ramo dello
--     skill tree gratis"): a VIP picks one branch (Request "VipBranch", branch id, in the lobby; saved as the profile's
--     VipBranch, attribute VipBranch). Its three nodes count at their top level while the VIP pass is owned (Level), so
--     its final can be equipped; buying levels there is refused (they are free). The pick can be changed in the lobby.
--   * Classes (Agent B, 2026-12-15, record B-2026-12-15-classes; vault "Classes - Design" section 2): the active class's
--     perks (Systems/ClassSystem.PerkValue, the selected slot only) go through the same hooks, set once by TalentService:
--     bag (ClassCapacity: never lifts a bag past LoopConfig.MachineCapacity), items per take (ClassCollected, a collect
--     hook with a steady fraction), walk speed (in the talent bonus, under SpeedCap), guard steal (StealShare: GETAWAY
--     RUNNER and the crew's BODYGUARD, never below 40% of the base), burn and tokens (ClassStatBonus, a LoopState stat
--     bonus; the burn never pushed past Fornace's x14 cap). Crew perks: one copy counts, only on a match server.
--     (B, 2026-12-17, record B-2026-12-17-classes-stronger) stronger classes: the class bag works on every bag (the 55,000
--     MachineCapacity clamp is gone: bags are 120k-200k now and deposits already go in parts), the class walk is its own
--     factor outside SpeedCap (ClassWalk), the steal floor is 25% (was 40%: Theft Guard ate the class perks), ENFORCER hits
--     harder (ClassPerk "Damage", read by EnemySystem.Damage), and the bonus items a class gives are counted for the
--     in-heist ClassBadge (player attribute ClassBonus, written at most every 0.5 s).
--     Phase 2, the class SIGNATURES (counters and timers, never chances; timings in ClassConfig.Signature):
--       PICKPOCKET STICKY FINGERS (every 10th take adds the cycle's average take once more, so a big 10th take is
--       never doubled; ClassCollected), RUNNER GETAWAY (a 5 s sprint when the bag fills up, ClassBagChanged, or a deposit
--       empties a bag filled to a quarter or more since it was last empty, ClassDeposit; a dropped bag never counts),
--       SMUGGLER HOT DROP (every 4th deposit of a quarter of the bag's spots or more, or of a quarter of a machine's items,
--       pays 50% more tokens, ClassDeposit: added to 2x MONEY's extra-pay hook by TalentService; the review of
--       2026-12-17 found the first build compared items with spots, so packs never counted), SAFECRACKER SAFE CRACKED (60 s of heist time charge the safe; the next take opens 10 s of +40%
--       cash), ENFORCER RAID BREAKER (EventBuffService reads CrewPerk "RaidTime"), MASTERMIND THE PLAN (every 120 s of
--       heist time the crew, the holder included, gets +50% cash for 15 s; one Mastermind counts). Timed cash windows
--       never stack with each other or with the Gold Rush talent: the strongest counts. ClassTick (TalentService, every
--       0.25 s) runs the timers. For the ClassBadge: ClassCharge / ClassChargeText (a counter), ClassUntil / ClassSpan (a
--       class window), PlanAt / PlanPeriod / PlanUntil (THE PLAN, every crewmate), ClassCrew ("mastermind" for a crewmate
--       with no class of their own), ClassPing ("<key>|<n>", a moment under the crosshair). Studio only: the
--       ReplicatedStorage attribute DevClassFast = true runs the safe charge and THE PLAN's clock 10x faster.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TalentConfig = require(ReplicatedStorage.Shared.TalentConfig)
local LoopState = require(script.Parent.LoopState)
local VaultSystem = require(script.Parent.VaultSystem)
local PickupFx = require(script.Parent.PickupFx)
local LifeSystem = require(script.Parent.LifeSystem)
local PlayerData = require(script.Parent.PlayerData)
local ShopPrice = require(ReplicatedStorage.Shared:WaitForChild("ShopPrice")) -- the VIP pass (B, 2026-11-21)
local ClassConfig = require(ReplicatedStorage.Shared.Classes.ClassConfig) -- the signatures' timings (B, 2026-12-17)
local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig) -- MachineCapacity, for HOT DROP's quarter-bag rule (B, 2026-12-17)
local IS_STUDIO = game:GetService("RunService"):IsStudio()

local N = TalentConfig.Nodes

local TalentSystem = {}

-- this match's talent state of a player (the server is one match: PLAY AGAIN goes to a new one)
type Run = {
	Domino: number, -- collected items towards the next mini chain
	Acc: number, -- part of an extra item not given yet (Mani d'oro, Adrenalina)
	GoldCharge: number,
	GoldStart: number,
	GoldUntil: number,
	Deposits: number, -- Fornace turbo: counted deposits
	BoostUntil: number, -- Adrenalina
	LastFight: number, -- last enemy hit given or taken (os.clock)
	ChargeShown: number,
	ClassAcc: number, -- (B, 2026-12-15) part of a class's extra item not given yet (ClassCollected)
	ClassBonus: number, -- (B, 2026-12-17) bonus items the class gave this heist (attribute ClassBonus, for the ClassBadge)
	ClassBonusAt: number, -- os.clock of the last ClassBonus write
	ClassBonusSoon: boolean, -- a ClassBonus write is scheduled
	-- (B, 2026-12-17) the class signatures
	Sticky: number, -- takes towards STICKY FINGERS' double one
	StickySum: number, -- items taken in this STICKY FINGERS cycle
	StickyCarry: number, -- part of a STICKY FINGERS item not given yet
	StickyShownAt: number, -- os.clock of the last counter write (at most every 0.25 s)
	StickySoon: boolean,
	StickyPingAt: number,
	GetawayUntil: number, -- os.clock the RUNNER's sprint ends
	GetawayAt: number, -- os.clock the last sprint started
	LastSpace: number, -- BagSpace last seen (GETAWAY's full check)
	PeakSpace: number, -- the most BagSpace since the bag was last empty (GETAWAY's emptied check)
	Drops: number, -- HOT DROP's counted deposits
	SafeCharge: number, -- s of heist time charged
	SafeReady: boolean,
	SafeUntil: number, -- os.clock the SAFE CRACKED window ends
	ChargeFrac: number, -- the ClassCharge / ClassChargeText last written
	ChargeText: string,
	PingN: number,
	StealPingAt: number,
}
local runs: { [Player]: Run } = {}
local lastChanceUsed: { [number]: boolean } = {} -- by UserId: once a match, a rejoin does not reset it
local raidStart: { [string]: number } = {}
local busy: { [Player]: boolean } = {}
local lastAsk: { [Player]: number } = {}
local rng = Random.new()
local remote: RemoteEvent? = nil

local function runOf(player: Player): Run
	local r = runs[player]
	if not r then
		r = { Domino = 0, Acc = 0, GoldCharge = 0, GoldStart = -math.huge, GoldUntil = 0, Deposits = 0, BoostUntil = 0, LastFight = -math.huge, ChargeShown = -1, ClassAcc = 0,
			ClassBonus = 0, ClassBonusAt = -math.huge, ClassBonusSoon = false, Sticky = 0, StickySum = 0, StickyCarry = 0, StickyShownAt = -math.huge,
			StickySoon = false, StickyPingAt = -math.huge, GetawayUntil = 0, GetawayAt = -math.huge, LastSpace = 0, PeakSpace = 0, Drops = 0, SafeCharge = 0, SafeReady = false, SafeUntil = 0, ChargeFrac = -1,
			ChargeText = "", PingN = 0, StealPingAt = -math.huge }
		runs[player] = r
	end
	return r
end

function TalentSystem.Level(player: Player, id: string): number
	local node = N[id]
	if not node then
		return 0
	end
	if node.Free then
		return 1
	end
	local p = PlayerData.Get(player)
	if not p then
		return 0
	end
	-- the VIP's free branch counts at its top level (B, 2026-11-21)
	if node.Branch and p.VipBranch == node.Branch and ShopPrice.HasPass(player, "VIP") then
		return node.Max
	end
	return math.clamp(p.Talents[id] or 0, 0, node.Max)
end

-- the levels the player has now, the VIP's free branch included (for TalentConfig.Blocked)
local function levelsOf(player: Player): { [string]: number }
	local out: { [string]: number } = {}
	for _, id in TalentConfig.Order do
		out[id] = TalentSystem.Level(player, id)
	end
	return out
end

function TalentSystem.Equipped(player: Player): string?
	local p = PlayerData.Get(player)
	local id = if p then p.Equipped else nil
	if p and id and N[id] and N[id].Final and TalentSystem.Level(player, id) >= 1 then
		return id
	end
	return nil
end

-- the badge's charge, in steps of 5% (few attribute writes)
local function setCharge(player: Player, r: Run, frac: number)
	local f = math.clamp(math.floor(frac * 20 + 0.5) / 20, 0, 1)
	if r.ChargeShown ~= f then
		r.ChargeShown = f
		player:SetAttribute("TalCharge", f)
	end
end

function TalentSystem.Publish(player: Player)
	for _, id in TalentConfig.Order do
		player:SetAttribute("Tal_" .. id, TalentSystem.Level(player, id))
	end
	player:SetAttribute("TalEquipped", TalentSystem.Equipped(player) or "")
	player:SetAttribute("TalState", PlayerData.Mode(player))
	local p = PlayerData.Get(player)
	player:SetAttribute("VipBranch", if p and p.VipBranch then p.VipBranch else "")
end

-- Classes (Agent B, 2026-12-15, record B-2026-12-15-classes) -----------------------------------------------------
-- Only the active class counts (Systems/ClassSystem: the selected slot; "" while the save loads or failed; locked
-- outside the lobby). Every hook reads it when it runs, so a second PlayerData.OnLoaded adds nothing. Crew perks
-- (BODYGUARD, THE PLAN): the crew is everyone on a match server (Systems/MatchFlow; in Studio the DevMatchServer
-- switch); anywhere else a player's crew is only that player. The strongest copy counts, never a sum.
local STEAL_FLOOR = 0.25 -- through the classes a guard's steal never drops below 25% of its base share (was 40%, B 2026-12-17)
local classMod: any = nil -- Systems/ClassSystem, required on first use (ClassService wires it)
local classTried = false
local matchServer: boolean? = nil
local burnCheck: { [Player]: boolean } = {} -- ClassStatBonus reading the burn rate without the class
-- (B, 2026-12-17) the signatures
local SIG = ClassConfig.Signature
local planClock = 0 -- s of heist time towards THE PLAN's next window (one clock: one Mastermind counts)
local planUntil = 0 -- os.clock THE PLAN's window ends
local planValue = 0 -- the window's cash per grab (the strongest Mastermind's)
local planIn: { [Player]: boolean } = {} -- who the running window reaches
local planWarned = false -- the 5 s warning of the next window was given
local planShown: { [Player]: boolean } = {} -- who has the PlanAt countdown

-- ClassCharge / ClassChargeText for the ClassBadge, written only when they change
local function setClassCharge(player: Player, r: Run, frac: number, text: string)
	if r.ChargeFrac ~= frac then
		r.ChargeFrac = frac
		player:SetAttribute("ClassCharge", frac)
	end
	if r.ChargeText ~= text then
		r.ChargeText = text
		player:SetAttribute("ClassChargeText", text)
	end
end

-- Studio only: DevClassFast runs the safe charge and THE PLAN's clock 10x faster (tests)
local function fast(): number
	return if IS_STUDIO and ReplicatedStorage:GetAttribute("DevClassFast") == true then 10 else 1
end

local function classSystem(): any
	if not classTried then
		classTried = true
		local ok, mod = pcall(function(): any
			return require(script.Parent:FindFirstChild("ClassSystem") :: ModuleScript)
		end)
		if ok and type(mod) == "table" and type(mod.PerkValue) == "function" then
			classMod = mod
		else
			warn("[TalentSystem] class perks are off: " .. tostring(mod))
		end
	end
	return classMod
end

-- the active class's value of a perk stat (ClassConfig: BagCapacity, ItemsPerTake, WalkSpeed, StealShareSelf,
-- BurnSpeed, TokenBonus, CrewStealShare, CrewItemsPerTake); 0 = none
function TalentSystem.ClassPerk(player: Player, stat: string): number
	local m = classSystem()
	if not m then
		return 0
	end
	local ok, v = pcall(m.PerkValue, player, stat)
	return if ok and type(v) == "number" and v == v then v else 0
end

local function isMatchServer(): boolean
	if matchServer == nil then
		local ok, res = pcall(function(): boolean
			return require(script.Parent:FindFirstChild("MatchFlow") :: ModuleScript).IsMatchServer() == true
		end)
		matchServer = ok and res == true
	end
	return matchServer == true
end

-- a player's crew for the crew perks: everyone on a match server, else only the player
function TalentSystem.CrewOf(player: Player): { Player }
	return if isMatchServer() then Players:GetPlayers() else { player }
end

-- the crew perk reaching `player`: the strongest one in the crew (one copy counts); othersOnly leaves the player's own out
function TalentSystem.CrewPerk(player: Player, stat: string, othersOnly: boolean): number
	local best = 0
	for _, p in TalentSystem.CrewOf(player) do
		if p ~= player or not othersOnly then
			local v = TalentSystem.ClassPerk(p, stat)
			if math.abs(v) > math.abs(best) then
				best = v
			end
		end
	end
	return best
end

-- Walk speed ------------------------------------------------------------------------------------------
function TalentSystem.WalkSpeed(player: Player, base: number): number
	local bonus = 0
	local r = runs[player]
	if r and os.clock() < r.BoostUntil then
		bonus += N.Adrenalina.Speed
	end
	-- (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card) the FAST LEGS pass: +30% on top (user's choice)
	local pass = if ShopPrice.HasPass(player, "FastLegs") then TalentSystem.FastLegs else 1
	-- (B, 2026-12-17, classes-stronger) the class walk is its own factor, outside the talents' cap (was inside it)
	return base * (1 + math.min(bonus, TalentConfig.SpeedCap)) * TalentSystem.ClassWalk(player) * pass
end
TalentSystem.FastLegs = 1.3

-- (B, 2026-12-17) the class's walk factor (GETAWAY RUNNER: 1.12, 1.25 during its GETAWAY sprint); 1 = none
function TalentSystem.ClassWalk(player: Player): number
	local walk = math.clamp(TalentSystem.ClassPerk(player, "WalkSpeed"), 0, 0.5)
	local r = runs[player]
	if r and os.clock() < r.GetawayUntil then
		walk = math.max(walk, math.clamp(TalentSystem.ClassPerk(player, "Getaway"), 0, 0.5))
	end
	return 1 + walk
end

function TalentSystem.ApplyWalkSpeed(player: Player)
	local c = player.Character
	local h = if c then c:FindFirstChildOfClass("Humanoid") else nil
	if h then
		h.WalkSpeed = TalentSystem.WalkSpeed(player, LoopState.GetStat(player, "WalkSpeed", 16))
	end
end

-- Collection: Raccolta fortunata, Effetto domino, Mani d'oro, Adrenalina ------------------------------
function TalentSystem.OnCollected(player: Player, n: number, lastId: number)
	local r = runOf(player)
	local now = os.clock()
	local extra = 0
	local lv = TalentSystem.Level(player, "Raccolta")
	if lv > 0 then
		local chance = N.Raccolta.Chance[lv]
		for _ = 1, n do
			if rng:NextNumber() < chance then
				extra += 1
			end
		end
	end
	lv = TalentSystem.Level(player, "Domino")
	if lv > 0 and LoopState.GetTool(player) ~= N.Domino.OffWith then
		r.Domino += n
		local every = N.Domino.Every[lv]
		while r.Domino >= every do
			r.Domino -= every
			extra += N.Domino.Chain
		end
	end
	if TalentSystem.Equipped(player) == "ManiDoro" then
		local M = N.ManiDoro
		if now < r.GoldUntil then
			r.Acc += n * M.Bonus
		else
			r.GoldCharge = math.min(M.Charge, r.GoldCharge + n)
			if r.GoldCharge >= M.Charge and now - r.GoldStart >= M.MinGap then
				r.GoldCharge = 0
				r.GoldStart = now
				r.GoldUntil = now + M.Window
				player:SetAttribute("TalUntil", workspace:GetServerTimeNow() + M.Window)
				LoopState.Notify(player, "GOLD RUSH! +30% items per grab for 10 s")
			end
			setCharge(player, r, r.GoldCharge / M.Charge)
		end
	end
	if now < r.BoostUntil then
		r.Acc += n * N.Adrenalina.Bonus
	end
	if r.Acc >= 1 then
		local whole = math.floor(r.Acc)
		r.Acc -= whole
		extra += whole
	end
	if extra > 0 then
		-- after this take's own pickup message
		task.defer(function()
			if not player.Parent then
				return
			end
			local taken, kinds = VaultSystem.TakeBonus(player, lastId, extra)
			if #taken > 0 then
				PickupFx.Send(player, taken, kinds)
			end
		end)
	end
end

-- (B, 2026-12-15, classes) extra items per take: the class's own ItemsPerTake (PICKPOCKET, SAFECRACKER, MASTERMIND)
-- plus THE PLAN of a MASTERMIND crewmate (one counts; a MASTERMIND never gets it on top of its own)
function TalentSystem.ClassItems(player: Player): number
	local items = math.max(0, TalentSystem.ClassPerk(player, "ItemsPerTake"))
	if TalentSystem.ClassPerk(player, "CrewItemsPerTake") <= 0 then
		items += math.max(0, TalentSystem.CrewPerk(player, "CrewItemsPerTake", true))
	end
	return items + TalentSystem.ClassWindow(player)
end

-- (B, 2026-12-17) the timed cash windows reaching `player` now: SAFE CRACKED (own) and THE PLAN (crew). The strongest
-- counts, never a sum, and never on top of the Gold Rush talent's window (only what is above it)
function TalentSystem.ClassWindow(player: Player): number
	local now = os.clock()
	local r = runs[player]
	local w = 0
	if r and now < r.SafeUntil then
		w = math.max(w, TalentSystem.ClassPerk(player, "SafeCrack"))
	end
	if now < planUntil and planIn[player] then
		w = math.max(w, planValue)
	end
	if w > 0 and r and now < r.GoldUntil and TalentSystem.Equipped(player) == "ManiDoro" then
		w = math.max(0, w - N.ManiDoro.Bonus)
	end
	return math.clamp(w, 0, 1)
end

-- (B, 2026-12-17) STICKY FINGERS' counter on the badge, written at most every 0.25 s (tools take many times a second)
local function stickyShow(player: Player, r: Run, every: number)
	local function write()
		r.StickyShownAt = os.clock()
		setClassCharge(player, r, r.Sticky / every, string.format("x2 IN %d", every - r.Sticky))
	end
	if r.StickySoon then
		return
	end
	local wait = 0.25 - (os.clock() - r.StickyShownAt)
	if wait <= 0 then
		write()
		return
	end
	r.StickySoon = true
	task.delay(wait, function()
		r.StickySoon = false
		if player.Parent and runs[player] == r then
			write()
		end
	end)
end

-- (B, 2026-12-17) GETAWAY: the RUNNER's 5 s sprint (at most one start every GetawayGap s)
local function startGetaway(player: Player, r: Run)
	local now = os.clock()
	if now - r.GetawayAt < SIG.GetawayGap then
		return
	end
	r.GetawayAt = now
	r.GetawayUntil = now + SIG.GetawaySeconds
	player:SetAttribute("ClassSpan", SIG.GetawaySeconds)
	player:SetAttribute("ClassUntil", workspace:GetServerTimeNow() + SIG.GetawaySeconds)
	TalentSystem.ClassPing(player, "getaway")
	TalentSystem.ApplyWalkSpeed(player)
	task.delay(SIG.GetawaySeconds + 0.05, function()
		if player.Parent then
			TalentSystem.ApplyWalkSpeed(player)
		end
	end)
end

-- VaultSystem.AddCollectHook (set once by TalentService): ClassItems of every take as a steady fraction carried over
-- (never a dice roll); the whole items come from the vault next to the last one (VaultSystem.TakeBonus checks the
-- vault, the bag space and the tool's lift) and never come back here
function TalentSystem.ClassCollected(player: Player, n: number, lastId: number)
	if n <= 0 then
		return
	end
	local r = runOf(player)
	local now = os.clock()
	local whole = 0
	-- (B, 2026-12-17) SAFE CRACKED: a charged safe opens on this take; its window counts from here
	if r.SafeReady and TalentSystem.ClassPerk(player, "SafeCrack") > 0 then
		r.SafeReady = false
		r.SafeCharge = 0
		r.SafeUntil = now + SIG.SafeWindow
		player:SetAttribute("ClassSpan", SIG.SafeWindow)
		player:SetAttribute("ClassUntil", workspace:GetServerTimeNow() + SIG.SafeWindow)
		setClassCharge(player, r, 0, "SAFE 0%")
		TalentSystem.ClassPing(player, "safe")
	end
	-- (B, 2026-12-17) STICKY FINGERS: every Nth take adds the cycle's average take once more (a counter, never a chance;
	-- not the Nth take's own size, which a player could steer onto a jackpot), the fraction carried over
	local every = math.floor(TalentSystem.ClassPerk(player, "DoubleEvery"))
	if every >= 2 then
		r.Sticky += 1
		r.StickySum += n
		if r.Sticky >= every then
			local give = r.StickySum / every + r.StickyCarry
			local g = math.floor(give + 1e-9)
			r.StickyCarry = math.max(0, give - g)
			r.Sticky, r.StickySum = 0, 0
			whole += g
			if g > 0 and now - r.StickyPingAt >= SIG.StickyPingGap then
				r.StickyPingAt = now
				TalentSystem.ClassPing(player, "sticky")
			end
		end
		stickyShow(player, r, every)
	end
	local per = TalentSystem.ClassItems(player)
	if per > 0 then
		r.ClassAcc += n * per
		local w = math.floor(r.ClassAcc + 1e-9)
		if w >= 1 then
			r.ClassAcc = math.max(0, r.ClassAcc - w)
			whole += w
		end
	end
	if whole < 1 then
		return
	end
	task.defer(function() -- after this take's own pickup message
		if not player.Parent then
			return
		end
		local taken, kinds = VaultSystem.TakeBonus(player, lastId, whole)
		if #taken > 0 then
			PickupFx.Send(player, taken, kinds)
			TalentSystem.NoteClassBonus(player, #taken)
		end
	end)
end

-- (B, 2026-12-17) a moment under the crosshair for the ClassBadge (player attribute ClassPing "<key>|<n>")
function TalentSystem.ClassPing(player: Player, key: string)
	local r = runOf(player)
	r.PingN += 1
	player:SetAttribute("ClassPing", key .. "|" .. tostring(r.PingN))
end

-- (B, 2026-12-17) the class changed (or was first set): the signatures start over
function TalentSystem.ClassReset(player: Player)
	local r = runOf(player)
	r.Sticky, r.Drops, r.SafeCharge, r.SafeReady, r.SafeUntil, r.GetawayUntil = 0, 0, 0, false, 0, 0
	r.StickySum, r.StickyCarry = 0, 0
	r.ChargeFrac, r.ChargeText = -1, ""
	player:SetAttribute("ClassUntil", nil)
	player:SetAttribute("ClassSpan", nil)
	local every = math.floor(TalentSystem.ClassPerk(player, "DoubleEvery"))
	if every >= 2 then
		setClassCharge(player, r, 0, string.format("x2 IN %d", every))
	elseif TalentSystem.ClassPerk(player, "HotDrop") > 0 then
		setClassCharge(player, r, 0, string.format("HOT DROP 0/%d", SIG.HotDropEvery))
	elseif TalentSystem.ClassPerk(player, "SafeCrack") > 0 then
		setClassCharge(player, r, 0, "SAFE 0%")
	else
		player:SetAttribute("ClassCharge", nil)
		player:SetAttribute("ClassChargeText", nil)
	end
	TalentSystem.ApplyWalkSpeed(player)
end

-- (B, 2026-12-17) BagSpace changed (TalentService). GETAWAY: a bag that just filled up (AUTO BURN sells with under 2%
-- room left, so that counts as full; never under the MAX TOOL, whose bag has no top) starts the RUNNER's sprint. The
-- most the bag held since it was last empty is kept for ClassDeposit's emptied check (a bag that goes into a busy
-- machine empties in many small steps)
function TalentSystem.ClassBagChanged(player: Player)
	local r = runOf(player)
	local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
	if typeof(space) ~= "number" or typeof(cap) ~= "number" or cap <= 0 then
		return
	end
	local old = r.LastSpace
	r.LastSpace = space
	local room = math.max(1, math.floor(cap * 0.02))
	if space > r.PeakSpace then
		r.PeakSpace = space
	end
	if space <= room then
		-- an empty bag starts a new trip: after this frame, so the deposit that emptied it (ClassDeposit, inside
		-- MachineSystem.DepositInto) still reads the peak whichever runs first; a dropped or stolen bag just resets it
		task.defer(function()
			local now = player:GetAttribute("BagSpace")
			if typeof(now) == "number" and now <= room then
				r.PeakSpace = now
			end
		end)
	end
	if TalentSystem.ClassPerk(player, "Getaway") <= 0 or player:GetAttribute("InGame") ~= true then
		return
	end
	if player:GetAttribute("BagUnlimited") == true or LoopState.IsBagUnlimited(player) then
		return
	end
	if space >= cap - room and old < cap - room then
		startGetaway(player, r)
	end
end

-- (B, 2026-12-17) a deposit (MachineSystem's extra-pay hook, through TalentService; `count` items taking `spots` bag
-- spots). GETAWAY: it emptied a bag filled to a quarter or more since it was last empty. HOT DROP: the extra pay (a
-- share of this deposit's own money, paid in tokens to the depositor, as 2x MONEY) of every 4th deposit of a quarter of
-- the bag's spots or more (or of a quarter of a machine's items: a deposit the machine's room cut short)
function TalentSystem.ClassDeposit(player: Player, count: number, spots: number?): number
	local r = runOf(player)
	if TalentSystem.ClassPerk(player, "Getaway") > 0 then
		local data = LoopState.GetPlayer(player)
		local bagCap = LoopState.GetBagCapacity(player)
		if data and bagCap > 0 and data.Space <= math.max(1, math.floor(bagCap * 0.02)) and r.PeakSpace >= bagCap * 0.25 then
			r.PeakSpace = data.Space
			startGetaway(player, r)
		end
	end
	local extra = TalentSystem.ClassPerk(player, "HotDrop")
	if extra <= 0 or typeof(count) ~= "number" then
		return 0
	end
	local cap = LoopState.GetBagCapacity(player)
	local quarter = (typeof(spots) == "number" and cap > 0 and spots >= SIG.HotDropMin * cap)
		or count >= SIG.HotDropMin * LoopConfig.MachineCapacity
	if not quarter then
		return 0
	end
	local every = SIG.HotDropEvery
	r.Drops += 1
	if r.Drops >= every then
		r.Drops = 0
		setClassCharge(player, r, 0, string.format("HOT DROP 0/%d", every))
		TalentSystem.ClassPing(player, "hotdrop")
		return math.min(extra, 1)
	end
	setClassCharge(player, r, r.Drops / every, string.format("HOT DROP %d/%d", r.Drops, every))
	return 0
end

-- (B, 2026-12-17) the signatures' timers, every 0.25 s (TalentService): SAFE CRACKED's charge and THE PLAN
function TalentSystem.ClassTick(dt: number)
	local k = fast()
	local now = os.clock()
	local serverNow = workspace:GetServerTimeNow()
	local holders: { Player } = {}
	local best = 0
	for _, player in Players:GetPlayers() do
		local inGame = player:GetAttribute("InGame") == true
		if inGame and TalentSystem.ClassPerk(player, "SafeCrack") > 0 then
			local r = runOf(player)
			if not r.SafeReady and now >= r.SafeUntil then
				r.SafeCharge += dt * k
				if r.SafeCharge >= SIG.SafeCharge then
					r.SafeReady = true
					setClassCharge(player, r, 1, "READY: GRAB!")
					TalentSystem.ClassPing(player, "safeready")
				else
					local f = math.floor(r.SafeCharge / SIG.SafeCharge * 20) / 20
					setClassCharge(player, r, f, string.format("SAFE %d%%", math.floor(f * 100 + 0.5)))
				end
			end
		end
		local plan = TalentSystem.ClassPerk(player, "Plan")
		if inGame and plan > 0 then
			table.insert(holders, player)
			best = math.max(best, plan)
		end
	end
	-- THE PLAN: the crew is everyone in the heist on a match server, else only the Mastermind
	local crew: { Player } = {}
	if #holders > 0 then
		if isMatchServer() then
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("InGame") == true then
					table.insert(crew, p)
				end
			end
		else
			crew = holders
		end
		planClock += dt * k
		if not planWarned and (SIG.PlanPeriod - planClock) / k <= SIG.PlanWarn then
			planWarned = true
			for _, p in crew do
				TalentSystem.ClassPing(p, "plansoon")
			end
		end
		if planClock >= SIG.PlanPeriod then
			planClock -= SIG.PlanPeriod
			planWarned = false
			planUntil = now + SIG.PlanWindow
			planValue = math.min(best, 1)
			table.clear(planIn)
			for _, p in crew do
				planIn[p] = true
				p:SetAttribute("PlanUntil", serverNow + SIG.PlanWindow)
				TalentSystem.ClassPing(p, "plan")
			end
		end
	else
		planClock = 0
		planWarned = false
	end
	-- the countdown for the crew: written when it moves by more than 1 s (a new period, a new crewmate)
	local at = serverNow + (SIG.PlanPeriod - planClock) / k
	local seen: { [Player]: boolean } = {}
	for _, p in crew do
		seen[p] = true
		planShown[p] = true
		local old = p:GetAttribute("PlanAt")
		if typeof(old) ~= "number" or math.abs(old - at) > 1 then
			p:SetAttribute("PlanAt", at)
			p:SetAttribute("PlanPeriod", SIG.PlanPeriod / k)
		end
		local mine = p:GetAttribute("Class")
		local want = if typeof(mine) == "string" and mine ~= "" then nil else "mastermind"
		if p:GetAttribute("ClassCrew") ~= want then
			p:SetAttribute("ClassCrew", want)
		end
	end
	for p in planShown do
		if not seen[p] then
			planShown[p] = nil
			if p.Parent then
				p:SetAttribute("PlanAt", nil)
				p:SetAttribute("PlanPeriod", nil)
				p:SetAttribute("ClassCrew", nil)
			end
		end
	end
end

-- (B, 2026-12-17) counts the bonus items a class gave this heist; the player attribute ClassBonus (the ClassBadge's
-- "+N") is written at most every 0.5 s
function TalentSystem.NoteClassBonus(player: Player, n: number)
	local r = runOf(player)
	r.ClassBonus += n
	if r.ClassBonusSoon then
		return
	end
	local wait = 0.5 - (os.clock() - r.ClassBonusAt)
	if wait <= 0 then
		r.ClassBonusAt = os.clock()
		player:SetAttribute("ClassBonus", r.ClassBonus)
		return
	end
	r.ClassBonusSoon = true
	task.delay(wait, function()
		r.ClassBonusSoon = false
		r.ClassBonusAt = os.clock()
		if player.Parent then
			player:SetAttribute("ClassBonus", r.ClassBonus)
		end
	end)
end

-- Contrabbando ---------------------------------------------------------------------------------------
function TalentSystem.CapacityBonus(player: Player): number
	local lv = TalentSystem.Level(player, "DoppioFondo")
	return if lv > 0 then N.DoppioFondo.Capacity[lv] else 0
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2:
-- no more bags. LoopState's capacity starts from the held tool's CAPACITY at its level (capacityOf: the Hand's when the
-- tool has none), so the class perk below takes that as its base, not the marker bag's (GetBag). The perk still counts
-- once: ClassCapacity returns the whole share (bonus with the class on top), LoopState applies it once (capacityFor).
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
local function toolCapacityBase(player: Player): number?
	local tools = (LoopConfig :: any).Upgrades.Tools
	local info = tools[LoopState.GetTool(player)] or tools.Hand
	local fallback = tools.Hand
	for _, set in { info, fallback } do
		for _, def in (if set then set.Upgrades else {}) :: { any } do
			if def.Capacity then
				local level = def.Levels[LoopState.GetUpgradeLevel(player, def.Id)] or def.Levels[1]
				return if level and typeof(level.Value) == "number" then level.Value else nil
			end
		end
	end
	return nil
end

-- (B, 2026-12-15, classes) the class's bag perk (BAGMAN +25%, SAFECRACKER +15%) on top of `bonus` (BIG BAG and Doppio
-- fondo; TalentService's LoopState.SetCapacityBonus): the bag holds that much more. (B, 2026-12-17) on every bag: the
-- old clamp at LoopConfig.MachineCapacity (55,000) gave 0 on the 120k-200k bags; big deposits already go in parts.
function TalentSystem.ClassCapacity(player: Player, bonus: number): number
	local add = TalentSystem.ClassPerk(player, "BagCapacity")
	if add <= 0 then
		return bonus
	end
	local def, level = LoopState.GetBag(player)
	local caps = if type(def) == "table" then def.Capacity else nil
	local base = if type(caps) == "table" then (caps[level] or caps[1]) else nil
	if RACK_V2 then
		base = toolCapacityBase(player) -- (B, 2026-12-18) see toolCapacityBase
	end
	return TalentSystem.CapWithClass(bonus, add, base, math.huge)
end

-- pure: the capacity bonus that makes a `base` bag hold (1 + add) times what it holds with `bonus`, at most `cap` items
-- (LoopState keeps floor(base * (1 + bonus) + 0.5))
function TalentSystem.CapWithClass(bonus: number, add: number, base: number?, cap: number): number
	if add <= 0 or type(base) ~= "number" or base <= 0 then
		return bonus
	end
	local before = math.floor(base * (1 + bonus) + 0.5)
	if before >= cap then
		return bonus
	end
	local after = math.min(math.floor(base * (1 + bonus) * (1 + add) + 0.5), cap)
	return after / base - 1
end

function TalentSystem.StealShare(player: Player, share: number): number
	local lv = TalentSystem.Level(player, "Fodera")
	local s = if lv > 0 then share * (1 - N.Fodera.Less[lv]) else share
	-- (B, 2026-12-15, classes) GETAWAY RUNNER (its own bag) and BODYGUARD (an ENFORCER in the crew, the player
	-- included; one counts) multiply on top, never below STEAL_FLOOR of the base through the classes
	return TalentSystem.StealWithClass(share, s, TalentSystem.ClassStealFactor(player))
end

-- (B, 2026-12-17) a guard stole from `player`'s bag (EnemySystem, only when money was taken): the class that cut the
-- steal shows it worked (at most every 20 s)
function TalentSystem.NoteClassSteal(player: Player)
	if TalentSystem.ClassStealFactor(player) >= 1 then
		return
	end
	local r = runOf(player)
	local now = os.clock()
	if now - r.StealPingAt >= 20 then
		r.StealPingAt = now
		TalentSystem.ClassPing(player, if TalentSystem.ClassPerk(player, "StealShareSelf") < 0 then "runner" else "guard")
	end
end

-- the classes' factor on a guard's steal from `player` (1 = none)
function TalentSystem.ClassStealFactor(player: Player): number
	local own = math.clamp(TalentSystem.ClassPerk(player, "StealShareSelf"), -1, 0)
	local crew = math.clamp(TalentSystem.CrewPerk(player, "CrewStealShare", false), -1, 0)
	return (1 + own) * (1 + crew)
end

-- pure: `s` (the share after the talents) times the classes' factor `f`, never below STEAL_FLOOR of the base `share`
-- (a share the talents alone already put lower stays as it is)
function TalentSystem.StealWithClass(share: number, s: number, f: number): number
	if f >= 1 then
		return s
	end
	return math.max(s * f, math.min(s, share * STEAL_FLOOR))
end

-- the HOT MACHINES rate of one deposit of `items` items
function TalentSystem.DepositRate(player: Player, rate: number, items: number): number
	if TalentSystem.Equipped(player) ~= "Fornace" then
		return rate
	end
	local F = N.Fornace
	if items < F.MinItems then
		return rate
	end
	local r = runOf(player)
	r.Deposits += 1
	if r.Deposits < F.Every then
		setCharge(player, r, r.Deposits / F.Every)
		return rate
	end
	r.Deposits = 0
	setCharge(player, r, 0)
	local turbo = math.min(rate * F.Mult, F.Cap)
	if turbo <= rate then
		return rate
	end
	player:SetAttribute("TalUntil", workspace:GetServerTimeNow() + 3)
	LoopState.Notify(player, string.format("TURBO BURN! This batch burns at x%.1f", turbo))
	return turbo
end

-- (B, 2026-12-15, classes) LoopState.AddStatBonus (set once by TalentService): the class's TokenBonus (SMUGGLER +5%,
-- ENFORCER +10%, MASTERMIND +4%; every token payout reads it, LoopState.payTokens) and BurnSpeed (SMUGGLER +15%, read
-- per depositor by MachineSystem.DepositInto before DepositRate, whose Turbo Burn cap comes after it). The class never
-- pushes a deposit's rate past Fornace's cap (x14): the rate without the class is read once more with this bonus at 1.
function TalentSystem.ClassStatBonus(player: Player, stat: string): number
	if stat == "TokenBonus" then
		return 1 + math.max(0, TalentSystem.ClassPerk(player, "TokenBonus"))
	elseif stat == "BurnSpeed" then
		if burnCheck[player] then
			return 1
		end
		local f = 1 + math.max(0, TalentSystem.ClassPerk(player, "BurnSpeed"))
		if f <= 1 then
			return 1
		end
		burnCheck[player] = true
		local ok, without = pcall(LoopState.GetStat, player, "BurnSpeed", 1)
		burnCheck[player] = nil
		return TalentSystem.BurnWithClass(f, if ok then without else nil, N.Fornace.Cap)
	end
	return 1
end

-- pure: the class's burn factor `f` on a rate of `without`, so the result never passes `cap` (a rate already at or past
-- it gets x1)
function TalentSystem.BurnWithClass(f: number, without: number?, cap: number): number
	if type(without) ~= "number" or without ~= without or without <= 0 or without >= cap then
		return 1
	end
	return math.max(1, math.min(f, cap / without))
end

-- Sangue freddo --------------------------------------------------------------------------------------
function TalentSystem.Regen(player: Player): (number?, number?)
	local lv = TalentSystem.Level(player, "SecondoFiato")
	if lv > 0 then
		return N.SecondoFiato.Delay[lv], N.SecondoFiato.Rate[lv]
	end
	return nil, nil
end

-- a hit that would knock the player out: the HP to leave and the immune seconds, or nil
function TalentSystem.Lethal(player: Player, _amount: number, _health: number): (number?, number?)
	local lv = TalentSystem.Level(player, "UltimaChance")
	if lv <= 0 or lastChanceUsed[player.UserId] then
		return nil, nil
	end
	lastChanceUsed[player.UserId] = true
	player:SetAttribute("TalLastChance", true)
	LoopState.Notify(player, "LAST STAND! You are still standing")
	return N.UltimaChance.Health[lv], N.UltimaChance.Immune
end

function TalentSystem.NoteFight(player: Player)
	if typeof(player) == "Instance" and player:IsA("Player") then
		runOf(player).LastFight = os.clock()
	end
end

local function isRaid(id: string): boolean
	return id == "GuardRaid" or id == "Juggernaut"
end

function TalentSystem.EventStarted(id: string)
	if isRaid(id) then
		raidStart[id] = os.clock()
	end
end

-- Adrenalina: a raid won; every player still in the game who fought in it
function TalentSystem.EventEnded(id: string, result: string?)
	if not isRaid(id) or result ~= "won" then
		return
	end
	local from = raidStart[id] or math.huge
	local A = N.Adrenalina
	for _, player in Players:GetPlayers() do
		local r = runs[player]
		if r and r.LastFight >= from and TalentSystem.Equipped(player) == "Adrenalina" and LifeSystem.IsActive(player) then
			local c = player.Character
			local h = if c then c:FindFirstChildOfClass("Humanoid") else nil
			if h then
				h.Health = h.MaxHealth
			end
			r.BoostUntil = os.clock() + A.Duration
			player:SetAttribute("TalUntil", workspace:GetServerTimeNow() + A.Duration)
			TalentSystem.ApplyWalkSpeed(player)
			task.delay(A.Duration + 0.05, function()
				if player.Parent then
					TalentSystem.ApplyWalkSpeed(player)
				end
			end)
			LoopState.Notify(player, "ADRENALINE RUSH! Full heal, +12% speed and items for 20 s")
		end
	end
end

-- Purchases -----------------------------------------------------------------------------------------
local function reply(player: Player, ok: boolean, text: string, id: string?)
	local r = remote
	if r and player.Parent then
		r:FireClient(player, "Result", ok, text, id)
	end
end

-- a client asks ("Buy" | "Equip", node id): everything is checked here
function TalentSystem.Request(player: Player, action: unknown, id: unknown)
	if typeof(action) ~= "string" or typeof(id) ~= "string" or #id > 32 then
		return
	end
	local now = os.clock()
	if busy[player] or now - (lastAsk[player] or 0) < 0.3 then
		reply(player, false, "One moment...", id)
		return
	end
	lastAsk[player] = now
	local node = N[id]
	local branch: any = nil
	if action == "VipBranch" then
		for _, br in TalentConfig.Branches do
			if br.Id == id then
				branch = br
			end
		end
		if not branch then
			reply(player, false, "Unknown branch", id)
			return
		end
	elseif not node or (action ~= "Buy" and action ~= "Equip") then
		reply(player, false, "Unknown skill", id)
		return
	end
	if player:GetAttribute("InLobby") ~= true then
		reply(player, false, "Skills can only be changed in the lobby", id)
		return
	end
	local mode = PlayerData.Mode(player)
	if mode == "Loading" then
		reply(player, false, "Your data is still loading", id)
		return
	elseif not PlayerData.CanSpend(player) then
		reply(player, false, "Saving is not available: try again later", id)
		return
	end
	local p = PlayerData.Get(player)
	if not p then
		return
	end
	if action == "VipBranch" then
		-- the VIP's free branch (B, 2026-11-21): picked or changed here, in the lobby
		if not ShopPrice.HasPass(player, "VIP") then
			reply(player, false, "Only for VIP: get the VIP pass in the shop", id)
			return
		end
		if p.VipBranch == id then
			reply(player, true, string.upper(branch.Name) .. " is already your free branch", id)
			return
		end
		p.VipBranch = id
		if not TalentSystem.Equipped(player) then
			p.Equipped = branch.Nodes[#branch.Nodes] -- its final, so the free branch works at once
		end
		PlayerData.MarkDirty(player)
		TalentSystem.Publish(player)
		LoopState.Republish(player)
		reply(player, true, "VIP: " .. string.upper(branch.Name) .. " branch maxed for free", id)
		PlayerData.SaveSoon(player)
		return
	end
	if action == "Buy" then
		if node.Branch and p.VipBranch == node.Branch and ShopPrice.HasPass(player, "VIP") then
			reply(player, false, "Free with your VIP branch", id)
			return
		end
		local blocked = TalentConfig.Blocked(id, levelsOf(player))
		if blocked then
			reply(player, false, blocked, id)
			return
		end
		local level = p.Talents[id] or 0
		local cost = TalentConfig.NextCost(id, level)
		if not cost then
			reply(player, false, "Max level", id)
			return
		end
		-- the gems and the level change in the same step: nothing yields between the checks and these writes
		if not LoopState.TrySpendGems(player, cost) then
			reply(player, false, string.format("You need %d gems", cost), id)
			return
		end
		p.Talents[id] = level + 1
		if node.Final and not TalentSystem.Equipped(player) then
			p.Equipped = id -- the first final is equipped at once
		end
		PlayerData.MarkDirty(player)
		TalentSystem.Publish(player)
		LoopState.Republish(player) -- Doppio fondo: the bag capacity
		reply(player, true, if node.Max > 1 then string.format("%s: level %d", node.Name, level + 1) else node.Name .. " unlocked", id)
		-- one request at a time until it is saved
		busy[player] = true
		task.spawn(function()
			PlayerData.Save(player)
			busy[player] = nil
		end)
	else
		if not node.Final then
			reply(player, false, "Only final skills can be equipped", id)
			return
		end
		if TalentSystem.Level(player, id) < 1 then
			reply(player, false, "Unlock it first", id)
			return
		end
		if p.Equipped == id then
			reply(player, true, node.Name .. " is already equipped", id)
			return
		end
		p.Equipped = id
		PlayerData.MarkDirty(player)
		TalentSystem.Publish(player)
		reply(player, true, node.Name .. " equipped", id)
		PlayerData.SaveSoon(player)
	end
end

-- Loading and leaving ---------------------------------------------------------------------------------
-- the save is loaded: its gems become this match's gems, the talents are published and applied
function TalentSystem.Loaded(player: Player, profile: PlayerData.Profile, mode: string)
	local t0 = os.clock()
	while player.Parent and not LoopState.GetPlayer(player) and os.clock() - t0 < 10 do
		task.wait(0.1)
	end
	if not player.Parent then
		return
	end
	if mode == "Cloud" or mode == "Memory" then
		LoopState.SetGems(player, profile.Gems)
	elseif mode == "Error" then
		LoopState.Notify(player, "Saving is not available on this server: gems and skills will not be saved")
	end
	TalentSystem.Publish(player)
	LoopState.Republish(player)
	TalentSystem.ApplyWalkSpeed(player)
end

function TalentSystem.Forget(player: Player)
	runs[player] = nil
	planIn[player] = nil
	planShown[player] = nil
	busy[player] = nil
	lastAsk[player] = nil
end

function TalentSystem.Init(r: RemoteEvent)
	remote = r
end

return TalentSystem
