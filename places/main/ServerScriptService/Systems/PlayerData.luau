--!strict
-- PlayerData (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): the player's SAVED account data. Tokens, tools,
-- bags, upgrades and weapons stay per heist; the account keeps gems, talents, Black Market gear, difficulty unlocks, the
-- tutorial, the daily win, 2x boost time, the STARTER PACK flag and the Robux receipts.
-- (B, 2026-11-27, save data v2) Version 2, built to the approved design (vault 00 Projects/Weekend Heist/Save Data Design;
-- 04 Data and Persistence: Session Locking and Profile Libraries, Saving Correctly - Autosave and BindToClose, Data Schema
-- Design and Migrations, Data Loss Prevention and Recovery, Purchase Data and Receipts). v1 is kept in
-- ServerStorage.Backups.SaveDataV2_2026-11-27.PlayerData_before.
--   * Store: live servers use the DataStore "WH_Player_v1"; Studio uses "WH_Player_v1_Studio" (test saves) unless the
--     ServerStorage attribute DevLiveData == true is set in Edit before Play (read only in Studio, logged at start). Key
--     "u_<UserId>", one table per account, UpdateAsync only, userIds { UserId } on every write. Studio without API
--     access: Memory mode (this server only). Studio fault switch: ServerStorage attribute DevSaveFail = n makes the next
--     n store calls fail.
--   * Schema: Version 2. A v1 save loads with nothing lost. The profile in memory holds the fields this code knows; every
--     write MERGES them over the stored value, so top-level fields this code does not know, and unknown ids inside
--     Talents / Gear / Cleared, stay in the save. The duplicate Purchases map is no longer stored (rebuilt from
--     PurchaseOrder at load). A save with a newer Version, or one that is not a table, is never written (ReadOnly).
--   * Session lock: Lock = { Server, Job, Session, At, Studio? } inside the value, claimed and checked in the same
--     UpdateAsync. A write needs the stored Lock.Session to be this session's: nil or another session means Lost, and
--     nothing is written again from this server. Every write renews it (the autosave writes each player every AUTOSAVE
--     s); a lock not renewed for LOCK_EXPIRE s is stale. A join that finds a fresh lock of another session waits
--     (GetAsync without cache, 4 -> 8 s) for that server's release and never forces it; a stale lock is taken. Studio
--     locks (Studio = true) can be taken by another Studio Play, only in the Studio store.
--   * Modes (Mode(), player attribute TalState; SaveNotice = a text for the UI; SaveWait = true while waiting for
--     another server): Loading -> Cloud (saved) | Memory | Error (the load failed: retried after 30 s, then every 60 s,
--     while the player is here) | ReadOnly | Lost (another session owns the save) | Released (the final save let go of
--     the lock: leaving or travelling). Spends, talent / gear buys, Robux grants and the token credit need Cloud or
--     Memory (CanSpend).
--   * While Loading / Error / Released, changes stay in memory AND in a pending list (gems as a delta, stats, unlocks,
--     seen flags, settings, the last pad) that is merged into the save when it becomes ours (a late load after Error,
--     or ResumeAfterFailedTeleport after another server wrote it).
--   * Saves: the autosave (staggered, also the lock refresh); SaveSoon = one save SOON_DELAY s later (calls in between
--     share it); Save / SaveNow; leaving writes once, with the lock released; BindToClose saves everyone in parallel
--     within its budget. A final save that fails is retried (5, 15, 30, 60 s) while the server lives: the session fence
--     keeps it from ever writing over a newer owner.
--   * Travel: PrepareTeleport(player) (also Save(player, true)) = final save + release, then no more writes here;
--     ResumeAfterFailedTeleport(player) claims the save again (done by itself AUTO_RESUME s after the release when the
--     player is still here).
--   * Robux: GrantPurchase(player, purchaseId, apply, logEntry?) = the grant, the PurchaseId (newest MAX_PURCHASES) and
--     a PurchaseLog entry (newest MAX_LOG) in ONE write; true only once that write worked (then PurchaseGranted).
--   * Before every write: Gems finite, whole and 0..MAX_GEMS (else nothing is written); a gem drop with no recorded
--     spend is refused (Audit entry); the value's size is bounded.
--   * Older notes, still true: Tutorial (Agent A, 2026-11-18) = the tutorial version finished (0 = never); Gear (B,
--     2026-11-20) = Black Market unlocks; Cleared (B, 2026-11-20) = difficulties cleared per map; BoostSeconds /
--     StarterGiven / VipBranch (B, 2026-11-21); DailyWin (A, 2026-11-22) = the UTC day of the last daily bonus;
--     BoughtGems (A, 2026-11-22) = gems Robux gave this player in this server, left out of the gems earned (CrewStats).
--   * (A, 2026-11-28, record A-2026-11-28-first-time-test-accounts; user: the two test accounts "come se fosse la prima
--     volta che entrano nel gioco") Systems/TestAccounts lists the owner's test accounts. On live servers their account
--     lives in the store WH_Player_v1_FirstTime (a Studio test: WH_Player_v1_FirstTime_Studio, ServerStorage DevFirstTime),
--     with the same lock and write rules. At a real entry (realJoin: not the game's own teleports) the claim starts it
--     over (claimStep), keeping PurchaseOrder / PurchaseLog / Audit. Their real save in WH_Player_v1 is not touched.
--   * (A, 2026-11-29, record A-2026-11-29-robux-revive) ReviveCredit = REVIVE purchases not used yet: AddReviveCredit only
--     inside GrantPurchase's apply (written with the receipt), TakeReviveCredit / GetReviveCredit for Systems/ReviveShop.
--   * (A, 2026-12-04, record A-2026-12-03-eight-item-list) MaxToolCredit = MAX TOOL purchases not started yet, the same
--     way: AddMaxToolCredit only inside GrantPurchase's apply, TakeMaxToolCredit / GetMaxToolCredit for Systems/MaxToolShop.
--   * (A, 2026-12-13, record A-2026-12-13-throwable-slot) PiggyCredit = PIGGY POP purchases not thrown yet, the same way:
--     AddPiggyCredit only inside GrantPurchase's apply, TakePiggyCredit / GetPiggyCredit for Systems/PiggyPopShop.
--   * (B, 2026-12-07, record B-2026-12-07-starter-pack-kit) StarterKit = STARTER PACK start kits not used yet (the Lucky
--     Die and the Gym Duffel for one heist), StarterKitAt = the os.time() of the purchase (only a heist started after it
--     counts; 0 = any): AddStarterKit only inside GrantPurchase's apply, Get / TakeStarterKit for Systems/ShopPerks.
--   * (B, 2026-12-15, record B-2026-12-15-classes; vault 00 Projects/Weekend Heist/Classes - Design section 7) the lobby
--     CLASSES: ClassSlots = { slot 1 id, slot 2 id } ("" = empty; slot 2 is kept without the +1 SLOT pass), ClassSlot =
--     the selected slot (1 | 2, kept as saved when the pass is missing), ClassPity = { Mythic, Secret } (the guarantee
--     counters of Shared/Classes/ClassConfig), ClassFree = { FirstUsed, Banked, LastDay } (free spins), ClassStats =
--     { Spins, Gems, Free, Bought }, ClassSeen = { [id] = times got }, ClassLog = the newest MAX_CLASS_LOG
--     { At, Id, Slot, Cost, Src }. Additive: Version stays 2. clean() keeps class ids it does not know (any short
--     ^[%w_]+$ id: no perks at runtime, never dropped). Changed only through ApplyClass (Systems/ClassSystem), in the same
--     non-yielding step as the gem spend; the caller saves.
--   * (B, 2026-12-17, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/Weekend Heist/Christmas Update 2026 -
--     Master Plan, XU-07) CHRISTMAS: Xmas = { Season, Coins (the crate currency: earned only, never sold), Earned, Spent,
--     TicketDay / TicketMatch (Santa's Challenge daily ticket, UTC day number), Paid (the newest MAX_XMAS_PAID payout
--     keys), Pity = { [key] = n }, Opened }, Skins = { [id] = true }, SkinOn = { [slot] = id }. Additive: Version stays 2,
--     all three top-level (an old server keeps them as stored). Coins come only through AddXmasCoins (one payout per key;
--     kept pending while the save is not ours, the key checked again at the load). A coin drop with no recorded spend
--     (XmasSpentSinceWrite) is refused at the write like a gem drop. clean() never resets a season. Player attribute
--     XmasCoins (only with ReleaseFlags.Update1).
--   * (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool Capacity -
--     Design) RACK V2, only with ReleaseFlags.RackV2 (off: these fields are neither read nor written, a stored copy stays
--     as it is): MatchToolCredit = { [toolId] = n }, paid Robux INSTANT tools not given yet (AddMatchToolCredit only
--     inside GrantPurchase's apply; Take / GetMatchToolCredit, MatchToolCredits for Systems/MatchToolShop);
--     RoyalVaultRefund = true once the ROYAL VAULT's gems were given back (RefundRoyalVault: the gems and the flag in one
--     step, so in one write). Additive: Version stays 2.
--   * (B, 2026-12-20, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q2 / Q3 / Q9) CHRISTMAS CRATES,
--     only with ReleaseFlags.Update1 (off: not written, like the other UPDATE 1 fields): CanesPaid = canes bought with
--     Robux (top-level: merge() replaces Xmas wholesale; never expire, never converted; AddPaidCanes only inside
--     GrantPurchase's apply). A CanesPaid drop with no recorded spend (PaidSpentSinceWrite) is refused at the write like a
--     gem drop. Xmas.Log = the newest MAX_XMAS_LOG crate opens / fixed buys / drops / conversions. Crate pity lives in
--     Xmas.Pity. ApplyXmas(player, fn) = the one writer of a crate open, a fixed buy and a ticket change: fn edits a draft
--     (Xmas, CanesPaid, Skins, SkinOn, GemsAdd); after the commit the drop counters rise by each bucket's net drop and the
--     gems are given like RefundRoyalVault's (not earned, not bought, never doubled). ConvertXmas = the 13 Jan step (Season
--     XMAS_SEASON_DONE). Player attribute XmasCanesPaid (only with ReleaseFlags.Update1). Additive: Version stays 2.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local TalentConfig = require(ReplicatedStorage.Shared.TalentConfig)
local GearConfig = require(ReplicatedStorage.Shared.GearConfig)
local DifficultyConfig = require(ReplicatedStorage.Shared.DifficultyConfig)
local TestAccounts = require(game:GetService("ServerScriptService"):WaitForChild("Systems"):WaitForChild("TestAccounts")) -- (A, 2026-11-28)
local ReleaseFlags = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("ReleaseFlags")) -- (B, 2026-12-17) CHRISTMAS
local RACK_V2 = (ReleaseFlags :: any).RackV2 == true -- (B, 2026-12-18, record B-2026-12-18-rack-viewer) see the header

local IS_STUDIO = RunService:IsStudio()
-- (B, 2026-11-27, save data v2) Studio isolation: Studio tests write their own store
local LIVE_STORE = "WH_Player_v1"
local STUDIO_STORE = "WH_Player_v1_Studio"
local DEV_LIVE = IS_STUDIO
	and (ServerStorage:GetAttribute("DevLiveData") == true or ServerStorage:GetAttribute("StudioUsesLiveSave") == true)
local STORE_NAME = if IS_STUDIO and not DEV_LIVE then STUDIO_STORE else LIVE_STORE
local USING_STUDIO_STORE = STORE_NAME == STUDIO_STORE
local SCHEMA = 2 -- the Version written now
local AUTOSAVE = 60 -- s between a Cloud player's writes (each one also renews the lock)
local LOCK_EXPIRE = 150 -- s: a lock not renewed for this long belongs to a server that is gone
local AUTO_RESUME = 60 -- s after a travel release: a player still here takes the save back
local SOON_DELAY = 3 -- s: SaveSoon calls within this share one write
local RETRIES = 4 -- tries per store call (waits 1, 2, 4 s)
local LOCK_POLL = { 4, 6, 8 } -- s between looks at a lock another server holds
local POLL_ERRORS = 5 -- failed looks in a row before the load counts as failed
local ERROR_RETRY = { 30, 60 } -- s between the background loads after a failed load (then 60 s each)
local FINAL_RETRY = { 5, 15, 30, 60 } -- s between the tries of a final save that failed (then 60 s each)
local FINAL_TRIES = 20
local CLOSE_BUDGET = if IS_STUDIO and USING_STUDIO_STORE then 6 else 25 -- s BindToClose waits for the saves (live store: 25)
local LOAD_WAIT = 20 -- s PrepareTeleport / ResumeAfterFailedTeleport wait for a claim
local PURCHASE_WAIT = 60 -- s GrantPurchase waits for a save still loading (Roblox re-sends a receipt only at join)
local MAX_PURCHASES = 300 -- receipts remembered (Roblox retries only recent ones)
local MAX_LOG = 100 -- PurchaseLog entries kept
local MAX_AUDIT = 50 -- Audit entries kept
local MAX_SEEN = 64 -- Seen flags kept (and ClassSeen ids, B 2026-12-15)
local MAX_CLASS_LOG = 20 -- (B, 2026-12-15) ClassLog entries kept
-- (B, 2026-12-17) CHRISTMAS
local XMAS_SEASON = "Xmas2026"
local XMAS_MAX_COINS = 1e9
local XMAS_MAX_AWARD = 1e6 -- coins in one payout (a sanity bound, far above any real one)
local MAX_XMAS_PAID = 100 -- payout keys remembered (a few per match)
local MAX_SKINS = 128
local MAX_SKIN_SLOTS = 16
local XMAS_SEASON_DONE = "Xmas2026c" -- (B, 2026-12-20) CHRISTMAS CRATES: the season after the 13 Jan conversion (ConvertXmas)
local MAX_XMAS_LOG = 20 -- (B, 2026-12-20) Xmas.Log entries kept
local MAX_CREW = 4
local MAX_GEMS = 1e12
local BOOST_MAX = 1e7 -- s: a sanity bound only; paid boost time is never cut at load (the shop's prompt cap: BOOST_CAP)
local BOOST_CAP = 100 * 3600
local MAX_BYTES = 3_900_000 -- a DataStore value holds 4 MB
local DEVICE_CLASSES = { "Phone", "PC", "Console" }
local VOLUME_KEYS = { "MasterVolume", "MusicVolume", "EffectsVolume" }
local BOOL_SETTINGS = { "ReduceEffects", "SkipIntro" }
local COUNTERS = { "HeistsPlayed", "HeistsWon", "TotalTokensBurned", "GemsEarned", "Eliminations", "Revives" }
local GRANT_KEYS = { "Gems", "BoostSeconds", "Tokens", "Credit", "Spins", "Revive", "MaxTool", "StarterKit", "Canes" } -- Canes: (B, 2026-12-20) CHRISTMAS cane packs; Spins: (B, 2026-11-28) LUCKY WHEEL spins; Revive: (A, 2026-11-29) REVIVE; MaxTool: (A, 2026-12-04) MAX TOOL
-- the stored top-level fields this code writes; every other field of the stored value is kept as it is
local KNOWN_FIELDS = {
	"Version", "Gems", "Talents", "Equipped", "Tutorial", "Gear", "Cleared", "PurchaseOrder", "BoostSeconds",
	"StarterGiven", "StarterGivenAt", "VipBranch", "DailyWin", "TokenCredit", "ReviveCredit", "MaxToolCredit", "PiggyCredit", "PurchaseLog", "Audit", "Settings",
	"StarterKit", "StarterKitAt", -- (B, 2026-12-07)
	"ClassSlots", "ClassSlot", "ClassPity", "ClassFree", "ClassStats", "ClassSeen", "ClassLog", -- (B, 2026-12-15) CLASSES
	"Xmas", "Skins", "SkinOn", "CanesPaid", -- (B, 2026-12-17) CHRISTMAS; CanesPaid: (B, 2026-12-20) CHRISTMAS CRATES
	"Stats", "Seen", "LastPad", "FirstJoin", "LastJoin", "Joins", "PlaySeconds", "Wheel", "DailyReward", "Saves", "WriteId",
}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2 only: its two fields are written, and a PurchaseLog entry keeps
-- how many INSTANT tools a receipt gave (Grant.MatchTool; the tool id in its Note)
if RACK_V2 then
	table.insert(KNOWN_FIELDS, "MatchToolCredit")
	table.insert(KNOWN_FIELDS, "RoyalVaultRefund")
	table.insert(GRANT_KEYS, "MatchTool")
end
-- (B, 2026-12-19, pre-publish: no Update 1 on live) without UPDATE 1 (ReleaseFlags.Update1 off: live servers until its
-- publish, Studio with DevUpdate1Off) the CLASSES and CHRISTMAS fields are not written, like RACK V2's above: merge()
-- leaves them out (a stored copy stays as it is) and a new save is made without them (claimStep). They stay in the
-- profile in memory (defaults / clean()), so the code that reads them never finds nil.
local UPDATE1 = (ReleaseFlags :: any).Update1 == true -- (B, 2026-12-19, pre-publish: no Update 1 on live)
local UPDATE1_FIELDS = { "ClassSlots", "ClassSlot", "ClassPity", "ClassFree", "ClassStats", "ClassSeen", "ClassLog", "Xmas", "Skins", "SkinOn", "CanesPaid" } -- (B, 2026-12-19, pre-publish: no Update 1 on live; CanesPaid: B, 2026-12-20)
if not UPDATE1 then -- (B, 2026-12-19, pre-publish: no Update 1 on live)
	for i = #KNOWN_FIELDS, 1, -1 do
		if table.find(UPDATE1_FIELDS, KNOWN_FIELDS[i]) then
			table.remove(KNOWN_FIELDS, i)
		end
	end
end

export type Settings = {
	MasterVolume: number, MusicVolume: number, EffectsVolume: number, ReduceEffects: boolean, SkipIntro: boolean,
	Graphics: { [string]: number }, -- { Phone, PC, Console } = 1 LOW .. 3 HIGH
}
export type Stats = {
	HeistsPlayed: number, HeistsWon: number, TotalTokensBurned: number, GemsEarned: number, Eliminations: number,
	Revives: number, WinsByDifficulty: { [string]: number }, BestTimeByDifficulty: { [string]: number },
}
export type LogEntry = {
	Id: string, Key: string?, ProductId: number?, Robux: number?, At: number, Where: string?, Grant: { [string]: any },
}
export type AuditEntry = { At: number, What: string, Why: string }
export type Pad = { Map: string, Difficulty: string, Size: number }
-- (B, 2026-11-28, record B-2026-11-28-spin-wheel) the lobby's LUCKY WHEEL: bought spins left (Spins), free spins won on
-- the wheel or in Daily rewards (Free; record B-2026-11-28-wheel-compliance: kept apart, bought ones need PolicyService),
-- os.time() of the next hourly free spin, spins made
export type Wheel = { Spins: number, Free: number, NextFree: number, Total: number }
-- (B, 2026-11-28, record B-2026-11-28-daily-rewards) the 7-day daily reward: the last day of the cycle claimed (0..7),
-- the UTC day number (os.time() // 86400) of that claim, claims made
export type DailyReward = { Streak: number, LastDay: number, Total: number }
-- (B, 2026-12-15, record B-2026-12-15-classes) the CLASSES fields (see the header); ClassData = the 7 of them (ApplyClass)
export type ClassPity = { Mythic: number, Secret: number }
export type ClassFree = { FirstUsed: boolean, Banked: number, LastDay: number }
export type ClassStats = { Spins: number, Gems: number, Free: number, Bought: number }
export type ClassLogEntry = { At: number, Id: string, Slot: number, Cost: number, Src: string }
export type ClassData = {
	ClassSlots: { string }, ClassSlot: number, ClassPity: ClassPity, ClassFree: ClassFree, ClassStats: ClassStats,
	ClassSeen: { [string]: number }, ClassLog: { ClassLogEntry },
}
-- (B, 2026-12-20) CHRISTMAS CRATES: one crate open ("open"), fixed buy ("fixed"), Challenge drop ("drop") or conversion
-- ("conv"): the item key, the crate id ("" = none), paid (P) and earned (F) canes spent, canes refunded (R; "conv": gems)
export type XmasLogEntry = { At: number, K: string, Id: string, C: string, P: number, F: number, R: number }
-- (B, 2026-12-17) CHRISTMAS (see the header)
export type XmasData = {
	Season: string, Coins: number, Earned: number, Spent: number, TicketDay: number, TicketMatch: string,
	Paid: { string }, Pity: { [string]: number }, Opened: number,
	Log: { XmasLogEntry }, -- (B, 2026-12-20) CHRISTMAS CRATES
}
export type Profile = {
	Version: number, Gems: number, Talents: { [string]: number }, Equipped: string?, Tutorial: number, Gear: { [string]: boolean },
	Cleared: { [string]: number }, Purchases: { [string]: boolean }, PurchaseOrder: { string }, BoostSeconds: number,
	StarterGiven: boolean, StarterGivenAt: number, VipBranch: string?, DailyWin: number,
	TokenCredit: number, ReviveCredit: number, MaxToolCredit: number, PiggyCredit: number, PurchaseLog: { LogEntry }, Audit: { AuditEntry }, Settings: Settings, Stats: Stats,
	StarterKit: number, StarterKitAt: number, -- (B, 2026-12-07)
	Seen: { [string]: boolean }, LastPad: Pad?, FirstJoin: number, LastJoin: number, Joins: number, PlaySeconds: number,
	Wheel: Wheel, DailyReward: DailyReward,
	ClassSlots: { string }, ClassSlot: number, ClassPity: ClassPity, ClassFree: ClassFree, ClassStats: ClassStats, -- (B, 2026-12-15)
	ClassSeen: { [string]: number }, ClassLog: { ClassLogEntry },
	Saves: { [string]: any }?, -- (A, 2026-11-30) heist save slots, see cleanSaves
	Xmas: XmasData, Skins: { [string]: boolean }, SkinOn: { [string]: string }, -- (B, 2026-12-17) CHRISTMAS
	CanesPaid: number, -- (B, 2026-12-20) CHRISTMAS CRATES
	MatchToolCredit: { [string]: number }?, RoyalVaultRefund: boolean?, -- (B, 2026-12-18) RACK V2 only (nil when off)
}
-- changes made while the save is not ours (Loading / Error / Released), merged when it is
type Pending = {
	Gems: number, Spent: number, Stats: { [string]: number }, Best: { [string]: { V: number, Lower: boolean } },
	Cleared: { [string]: number }, Seen: { [string]: boolean }, Settings: { [string]: any }?, Pad: Pad?,
	Xmas: { [string]: number }, -- (B, 2026-12-17) CHRISTMAS payouts by key, merged at the load unless the key was paid
}
type Entry = {
	Player: Player, UserId: number, Key: string, EntryId: string, Session: string, Mode: string,
	Profile: Profile, Pending: Pending, Dirty: boolean, Saving: boolean, Claiming: boolean, LastSave: number,
	NextSave: number, Writes: number, LastWriteId: string?, SpentSinceWrite: number, Earned: number, PlayMark: number,
	StarterAtLoad: boolean, RealJoin: boolean, JoinCounted: boolean, KeepMemory: boolean, Closed: boolean,
	SoonQueued: boolean, ReleasedAt: number, AutoResumed: boolean, FinalPending: boolean, FinalGen: number,
	Retrying: boolean, LoadedOwed: boolean?,
	XmasSpentSinceWrite: number, -- (B, 2026-12-17) CHRISTMAS coins spent since the last write (the drop check)
	PaidSpentSinceWrite: number, -- (B, 2026-12-20) CHRISTMAS CRATES paid canes spent since the last write (the drop check)
	Releasing: boolean?, -- (B, 2026-12-20, review fix) finalSave's release write is in flight: ApplyXmas refuses
	FirstTime: boolean?, Fresh: boolean?, -- (A, 2026-11-28) a test account (TestAccounts); its store still to start over
}

local PlayerData = {}

local SERVER_ID = HttpService:GenerateGUID(false)
local COUNTER_SET: { [string]: boolean } = {}
for _, k in COUNTERS do
	COUNTER_SET[k] = true
end
local entries: { [Player]: Entry } = {}
local memory: { [number]: Profile } = {} -- Memory mode (Studio without API access): kept for this server only
local loadedListeners: { (Player, Profile, string) -> () } = {}
local boughtGems: { [Player]: number } = {} -- gems Robux products gave in this server (A, 2026-11-22)
local granting: { [Player]: boolean } = {} -- inside GrantPurchase's apply
local inPurchase: { [any]: boolean } = {} -- the profiles inside GrantPurchase's apply (AddTokenCredit)
local finals: { [Entry]: boolean } = {} -- final saves being retried
local closingUsers: { [number]: number } = {} -- leave saves in flight per UserId (a quick rejoin waits for them)
local active = 0 -- leave saves in flight (BindToClose waits for them)
local store: DataStore? = nil
local studioBlocked = false -- Studio has no access to API services: Memory mode for everyone
local shuttingDown = false
local started = false

do
	local ok, res = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = res
	else
		studioBlocked = IS_STUDIO
		warn("[PlayerData] no DataStore:", res)
	end
end
print(string.format("[PlayerData] save store \"%s\"%s", STORE_NAME, if not IS_STUDIO then ""
	elseif DEV_LIVE then " (Studio on the LIVE saves: ServerStorage DevLiveData = true)"
	else " (Studio test saves; the ServerStorage attribute DevLiveData = true uses the live store)"))

-- (A, 2026-11-28, record A-2026-11-28-first-time-test-accounts) the owner's test accounts play as first-time players: their
-- account lives in its own store, started over at every real entry (claimStep). Systems/TestAccounts.
local firstTimeStore: DataStore? = nil
if TestAccounts.Active then
	local ok, res = pcall(function()
		return DataStoreService:GetDataStore(TestAccounts.Store)
	end)
	if ok then
		firstTimeStore = res
		print("[PlayerData] test accounts play as first-time players, store \"" .. TestAccounts.Store .. "\"")
	else
		warn("[PlayerData] no first-time store:", res)
	end
end
local function storeOf(e: Entry): DataStore?
	return if e.FirstTime then firstTimeStore else store
end

-- ===== small helpers =====
local function finite(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function int(v: any, lo: number, hi: number, default: number): number
	if finite(v) then
		return math.clamp(math.floor(v), lo, hi)
	end
	return default
end

local function text(v: any, maxLen: number): string?
	if type(v) == "string" and #v > 0 and #v <= maxLen then
		return v
	end
	return nil
end

local function deepCopy(v: any, depth: number?): any
	if type(v) ~= "table" then
		return v
	end
	local d = (depth or 0) + 1
	if d > 50 then
		return nil
	end
	local t = {}
	for k, x in v do
		t[k] = deepCopy(x, d)
	end
	return t
end

-- new over old, key by key (nested tables too): keys only old has are kept
local function overlay(old: any, new: any): any
	if type(new) ~= "table" then
		return new
	end
	local t = if type(old) == "table" then deepCopy(old) else {}
	for k, v in new do
		if type(v) == "table" and type(t[k]) == "table" then
			t[k] = overlay(t[k], v)
		else
			t[k] = deepCopy(v)
		end
	end
	return t
end

-- ===== defaults =====
local function defaultSettings(): Settings
	-- the keys and defaults of Shared/Menu/MenuSettings (volumes 10, HIGH graphics), the graphics per device class
	return {
		MasterVolume = 10, MusicVolume = 10, EffectsVolume = 10, ReduceEffects = false, SkipIntro = false,
		Graphics = { Phone = 3, PC = 3, Console = 3 },
	}
end

local function defaultStats(): Stats
	local wins: { [string]: number } = {}
	for _, d in DifficultyConfig.Difficulties do
		wins[d.Id] = 0
	end
	return {
		HeistsPlayed = 0, HeistsWon = 0, TotalTokensBurned = 0, GemsEarned = 0, Eliminations = 0, Revives = 0,
		WinsByDifficulty = wins, BestTimeByDifficulty = {},
	}
end

local function defaults(): Profile
	local p: Profile = {
		Version = SCHEMA, Gems = 0, Talents = {}, Equipped = nil, Tutorial = 0, Gear = {}, Cleared = {},
		Purchases = {}, PurchaseOrder = {}, BoostSeconds = 0, StarterGiven = false, StarterGivenAt = 0, VipBranch = nil,
		DailyWin = 0, TokenCredit = 0, ReviveCredit = 0, MaxToolCredit = 0, PiggyCredit = 0, PurchaseLog = {}, Audit = {}, Settings = defaultSettings(), Stats = defaultStats(),
		StarterKit = 0, StarterKitAt = 0, -- (B, 2026-12-07)
		Seen = {}, LastPad = nil, FirstJoin = 0, LastJoin = 0, Joins = 0, PlaySeconds = 0,
		Wheel = { Spins = 0, Free = 0, NextFree = 0, Total = 0 },
		DailyReward = { Streak = 0, LastDay = 0, Total = 0 },
		ClassSlots = { "", "" }, ClassSlot = 1, ClassPity = { Mythic = 0, Secret = 0 }, -- (B, 2026-12-15) CLASSES
		ClassFree = { FirstUsed = false, Banked = 0, LastDay = 0 }, ClassStats = { Spins = 0, Gems = 0, Free = 0, Bought = 0 },
		ClassSeen = {}, ClassLog = {},
		Xmas = { -- (B, 2026-12-17) CHRISTMAS
			Season = XMAS_SEASON, Coins = 0, Earned = 0, Spent = 0, TicketDay = 0, TicketMatch = "", Paid = {}, Pity = {}, Opened = 0,
			Log = {}, -- (B, 2026-12-20) CHRISTMAS CRATES
		},
		Skins = {}, SkinOn = {},
		CanesPaid = 0, -- (B, 2026-12-20) CHRISTMAS CRATES
	}
	if RACK_V2 then -- (B, 2026-12-18, record B-2026-12-18-rack-viewer)
		p.MatchToolCredit = {}
		p.RoyalVaultRefund = false
	end
	return p
end

-- ===== ids this code knows =====
local function knownTalent(id: any): boolean
	local node = if type(id) == "string" then TalentConfig.Nodes[id] else nil
	return node ~= nil and not node.Free
end

local function knownGear(id: any): boolean
	return type(id) == "string" and GearConfig.ById[id] ~= nil
end

local function knownMap(id: any): boolean
	return type(id) == "string" and DifficultyConfig.MapById[id] ~= nil
end

-- a best-time key: a difficulty id ("Hard") or map_difficulty ("Casino_Hard")
local function bestKeyOk(k: any): boolean
	if type(k) ~= "string" or #k > 40 then
		return false
	end
	if DifficultyConfig.ById[k] then
		return true
	end
	local map, diff = string.match(k, "^(.+)_([^_]+)$")
	-- (B, 2026-11-29, hall of fame) "Solo_<difficulty>" / "Crew_<difficulty>": the best time per crew type
	if (map == "Solo" or map == "Crew") and diff ~= nil and DifficultyConfig.ById[diff] ~= nil then
		return true
	end
	return map ~= nil and diff ~= nil and knownMap(map) and DifficultyConfig.ById[diff] ~= nil
end

local function seenIdOk(id: any): boolean
	return type(id) == "string" and #id > 0 and #id <= 32 and string.find(id, "^[%w_%-%.]+$") ~= nil
end

-- (B, 2026-12-15) a class id as saved: any short ^[%w_]+$ string, known to Shared/Classes/ClassConfig or not (an id this
-- build does not know gives no perks and is kept, never dropped)
local function classIdOk(id: any): boolean
	return type(id) == "string" and #id > 0 and #id <= 32 and string.find(id, "^[%w_]+$") ~= nil
end

-- ===== cleaning (any stored shape -> a v2 profile; also each snapshot before a write) =====
local function cleanSettings(raw: any): Settings
	local s = defaultSettings()
	if type(raw) ~= "table" then
		return s
	end
	local st = s :: any
	for _, k in VOLUME_KEYS do
		st[k] = int(raw[k], 0, 10, 10)
	end
	for _, k in BOOL_SETTINGS do
		st[k] = raw[k] == true
	end
	local g = raw.Graphics
	if type(g) == "table" then
		for _, c in DEVICE_CLASSES do
			s.Graphics[c] = int(g[c], 1, 3, 3)
		end
	elseif finite(g) then
		for _, c in DEVICE_CLASSES do
			s.Graphics[c] = int(g, 1, 3, 3)
		end
	end
	return s
end

local function cleanStats(raw: any): Stats
	local s = defaultStats()
	if type(raw) ~= "table" then
		return s
	end
	local st = s :: any
	for _, k in COUNTERS do
		st[k] = int(raw[k], 0, 1e15, 0)
	end
	if type(raw.WinsByDifficulty) == "table" then
		for _, d in DifficultyConfig.Difficulties do
			s.WinsByDifficulty[d.Id] = int(raw.WinsByDifficulty[d.Id], 0, 1e15, 0)
		end
	end
	if type(raw.BestTimeByDifficulty) == "table" then
		for k, v in raw.BestTimeByDifficulty do
			if bestKeyOk(k) and finite(v) and v > 0 then
				s.BestTimeByDifficulty[k] = math.floor(math.min(v, 1e7) * 100 + 0.5) / 100
			end
		end
	end
	return s
end

local function cleanSeen(raw: any): { [string]: boolean }
	local t: { [string]: boolean } = {}
	local n = 0
	if type(raw) == "table" then
		for id, on in raw do
			if n >= MAX_SEEN then
				break
			end
			if on == true and seenIdOk(id) then
				t[id] = true
				n += 1
			end
		end
	end
	return t
end

local function cleanPad(raw: any): Pad?
	if type(raw) ~= "table" or not knownMap(raw.Map) then
		return nil
	end
	if type(raw.Difficulty) ~= "string" or not DifficultyConfig.ById[raw.Difficulty] then
		return nil
	end
	return { Map = raw.Map, Difficulty = raw.Difficulty, Size = int(raw.Size, 1, MAX_CREW, 1) }
end

local function cleanGrant(raw: any): { [string]: any }
	local g: { [string]: any } = {}
	if type(raw) == "table" then
		for _, k in GRANT_KEYS do
			if finite(raw[k]) and raw[k] ~= 0 then
				g[k] = int(raw[k], -1e12, 1e12, 0)
			end
		end
		local note = text(raw.Note, 48)
		if note then
			g.Note = note
		end
	elseif type(raw) == "string" and #raw > 0 then
		g.Note = string.sub(raw, 1, 48)
	end
	return g
end

local function cleanLogEntry(raw: any): LogEntry?
	if type(raw) ~= "table" then
		return nil
	end
	local id = text(raw.Id, 64)
	if not id then
		return nil
	end
	return {
		Id = id, Key = text(raw.Key, 32), ProductId = if finite(raw.ProductId) then math.floor(raw.ProductId) else nil,
		Robux = if finite(raw.Robux) then int(raw.Robux, 0, 1e9, 0) else nil, At = int(raw.At, 0, 1e10, 0),
		Where = text(raw.Where, 12), Grant = cleanGrant(raw.Grant),
	}
end

local function cleanAudit(raw: any): AuditEntry?
	if type(raw) ~= "table" or type(raw.What) ~= "string" then
		return nil
	end
	local why = if type(raw.Why) == "string" then raw.Why else ""
	return { At = int(raw.At, 0, 1e10, 0), What = string.sub(raw.What, 1, 24), Why = string.sub(why, 1, 120) }
end

-- an array, each item cleaned (nil items dropped), the newest `max` kept
local function cleanList(raw: any, max: number, fn: (any) -> any?): { any }
	local out = {}
	if type(raw) == "table" then
		for i = 1, #raw do
			local v = fn(raw[i])
			if v ~= nil then
				table.insert(out, v)
			end
		end
	end
	while #out > max do
		table.remove(out, 1)
	end
	return out
end

-- ===== (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) heist save slots =====
-- Saves = { V = 1, Slots = { ["1"] = save, ["2"] = save, ["3"] = save }, Done = { heist ids } }: the heists in progress a
-- player can continue from a lobby pad (user: 3 slots in all), and the ids of the heists they finished (won, lost or
-- abandoned; the newest MAX_DONE), so a copy of a finished crew heist is never finished twice. A save is plain data
-- written by Systems/HeistSave through the collector (snapshot) or PutSave; here it is only bounded and copied (its
-- ids are checked against the configs when it is applied).
local SAVE_SLOTS = 3
local MAX_DONE = 30
local SAVE_MAX_NODES = 600 -- values in one save, tables included (a v1 save has about 120)

local function plainCopy(v: any, depth: number, budget: { n: number }): any
	budget.n -= 1
	if budget.n < 0 then
		return nil
	end
	local t = type(v)
	if t == "number" then
		return if finite(v) then v else nil
	elseif t == "boolean" then
		return v
	elseif t == "string" then
		return if #v <= 200 then v else nil
	elseif t ~= "table" or depth > 6 then
		return nil
	end
	local out = {}
	local n = #v
	if n > 0 then -- an array: its numbered part only, cut at the first value that cannot be kept
		for i = 1, math.min(n, 64) do
			local c = plainCopy(v[i], depth + 1, budget)
			if c == nil then
				break
			end
			out[i] = c
		end
	else
		for k, x in v do
			if type(k) == "string" and #k <= 40 then
				out[k] = plainCopy(x, depth + 1, budget)
			end
		end
	end
	return out
end

local function cleanSave(raw: any): any
	if type(raw) ~= "table" then
		return nil
	end
	if finite(raw.V) and raw.V > 1 then
		return deepCopy(raw) -- a save of a newer game version: kept as it is (this version never applies it)
	end
	local s = plainCopy(raw, 1, { n = SAVE_MAX_NODES })
	if type(s) ~= "table" or s.V ~= 1 or text(s.Id, 64) == nil or text(s.Map, 40) == nil or text(s.Diff, 40) == nil
		or type(s.Me) ~= "table"
	then
		return nil
	end
	s.Crew = int(s.Crew, 1, MAX_CREW, 1)
	s.Share = if finite(s.Share) then math.clamp(s.Share, 0, 1) else 0
	s.Play = int(s.Play, 0, 1e8, 0)
	s.At = int(s.At, 0, 1e10, 0)
	return s
end

local function cleanSaves(raw: any): any
	if type(raw) ~= "table" then
		return nil
	end
	local out: any = { V = 1, Slots = {}, Done = {} }
	local some = false
	if type(raw.Slots) == "table" then
		for i = 1, SAVE_SLOTS do
			local k = tostring(i)
			local s = cleanSave(raw.Slots[k])
			if s then
				out.Slots[k] = s
				some = true
			end
		end
	end
	if type(raw.Done) == "table" then
		for i = math.max(1, #raw.Done - MAX_DONE + 1), #raw.Done do
			local id = text(raw.Done[i], 64)
			if id then
				table.insert(out.Done, id)
				some = true
			end
		end
	end
	return if some then out else nil
end

-- ===== (B, 2026-12-15, record B-2026-12-15-classes) the CLASSES fields, cleaned from raw (a stored value, a profile or
-- an ApplyClass draft) into p =====
local function cleanClass(raw: any, p: Profile)
	local slots = if type(raw.ClassSlots) == "table" then raw.ClassSlots else {}
	p.ClassSlots = {}
	for i = 1, 2 do
		local id = slots[i]
		p.ClassSlots[i] = if classIdOk(id) then id else ""
	end
	p.ClassSlot = int(raw.ClassSlot, 1, 2, 1)
	local pity = if type(raw.ClassPity) == "table" then raw.ClassPity else {}
	p.ClassPity = { Mythic = int(pity.Mythic, 0, 1e6, 0), Secret = int(pity.Secret, 0, 1e6, 0) }
	local free = if type(raw.ClassFree) == "table" then raw.ClassFree else {}
	p.ClassFree = { FirstUsed = free.FirstUsed == true, Banked = int(free.Banked, 0, 10, 0), LastDay = int(free.LastDay, 0, 1e7, 0) }
	local st = if type(raw.ClassStats) == "table" then raw.ClassStats else {}
	p.ClassStats = {
		Spins = int(st.Spins, 0, 1e12, 0), Gems = int(st.Gems, 0, 1e15, 0), Free = int(st.Free, 0, 1e12, 0),
		Bought = int(st.Bought, 0, 1e12, 0),
	}
	p.ClassSeen = {}
	local n = 0
	if type(raw.ClassSeen) == "table" then
		for id, c in raw.ClassSeen do
			if n >= MAX_SEEN then
				break
			end
			if classIdOk(id) and finite(c) and c >= 1 then
				p.ClassSeen[id] = int(c, 1, 1e9, 1)
				n += 1
			end
		end
	end
	p.ClassLog = cleanList(raw.ClassLog, MAX_CLASS_LOG, function(e: any): any
		if type(e) ~= "table" or not classIdOk(e.Id) then
			return nil
		end
		return {
			At = int(e.At, 0, 1e10, 0), Id = e.Id, Slot = int(e.Slot, 1, 2, 1), Cost = int(e.Cost, 0, 1e7, 0),
			Src = text(e.Src, 8) or "",
		}
	end)
end

-- ===== (B, 2026-12-17, record B-2026-12-17-xmas-m1-foundations) CHRISTMAS: the fields cleaned from raw into p. Lossless
-- for valid values (it also runs on every snapshot): ids are checked by their shape only, never against a config, and no
-- season is reset here. =====
local function skinIdOk(id: any): boolean
	return type(id) == "string" and #id > 0 and #id <= 32 and string.find(id, "^[%w_]+$") ~= nil
end

local function cleanXmas(raw: any, p: Profile)
	local x = if type(raw.Xmas) == "table" then raw.Xmas else {}
	local paid: { string } = {}
	if type(x.Paid) == "table" then
		local seen: { [string]: boolean } = {}
		for i = 1, #x.Paid do
			local k = x.Paid[i]
			if type(k) == "string" and #k > 0 and #k <= 64 and not seen[k] then
				seen[k] = true
				table.insert(paid, k)
			end
		end
		while #paid > MAX_XMAS_PAID do
			table.remove(paid, 1) -- the oldest first
		end
	end
	local pity: { [string]: number } = {}
	local n = 0
	if type(x.Pity) == "table" then
		for k, v in x.Pity do
			if n >= MAX_SKIN_SLOTS then
				break
			end
			if skinIdOk(k) and finite(v) and v >= 0 then
				pity[k] = int(v, 0, 1e6, 0)
				n += 1
			end
		end
	end
	-- (B, 2026-12-20) CHRISTMAS CRATES: the newest MAX_XMAS_LOG entries
	local log = cleanList(x.Log, MAX_XMAS_LOG, function(r: any): XmasLogEntry?
		if type(r) ~= "table" then
			return nil
		end
		return {
			At = int(r.At, 0, 1e10, 0), K = text(r.K, 8) or "?", Id = text(r.Id, 32) or "", C = text(r.C, 32) or "",
			P = int(r.P, 0, 1e9, 0), F = int(r.F, 0, 1e9, 0), R = int(r.R, 0, 1e9, 0),
		}
	end)
	p.Xmas = {
		Season = text(x.Season, 16) or XMAS_SEASON,
		Coins = int(x.Coins, 0, XMAS_MAX_COINS, 0),
		Earned = int(x.Earned, 0, 1e15, 0),
		Spent = int(x.Spent, 0, 1e15, 0),
		TicketDay = int(x.TicketDay, 0, 1e7, 0),
		TicketMatch = text(x.TicketMatch, 64) or "",
		Paid = paid,
		Pity = pity,
		Opened = int(x.Opened, 0, 1e9, 0),
		Log = log, -- (B, 2026-12-20)
	}
	p.Skins = {}
	n = 0
	if type(raw.Skins) == "table" then
		for id, on in raw.Skins do
			if n >= MAX_SKINS then
				break
			end
			if on == true and skinIdOk(id) then
				p.Skins[id] = true
				n += 1
			end
		end
	end
	p.SkinOn = {}
	n = 0
	if type(raw.SkinOn) == "table" then
		for slot, id in raw.SkinOn do
			if n >= MAX_SKIN_SLOTS then
				break
			end
			if skinIdOk(slot) and skinIdOk(id) and p.Skins[id] then
				p.SkinOn[slot] = id
				n += 1
			end
		end
	end
	p.CanesPaid = int(raw.CanesPaid, 0, XMAS_MAX_COINS, 0) -- (B, 2026-12-20) CHRISTMAS CRATES (top-level: merge() replaces Xmas wholesale)
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: the INSTANT credits as saved: tool ids (any short ^[%w_]+$ id,
-- known or not: a paid credit is never dropped), whole counts 1..1000, 32 ids at most
local function cleanMatchCredit(raw: any): { [string]: number }
	local t: { [string]: number } = {}
	local n = 0
	if type(raw) == "table" then
		for id, v in raw do
			if n >= 32 then
				break
			end
			if classIdOk(id) and finite(v) and v >= 1 then
				t[id] = math.min(math.floor(v), 1000)
				n += 1
			end
		end
	end
	return t
end

local function clean(raw: any): Profile
	local p = defaults()
	if type(raw) ~= "table" then
		return p
	end
	if finite(raw.Gems) and raw.Gems < MAX_GEMS then
		p.Gems = math.max(0, math.floor(raw.Gems))
	end
	if type(raw.Talents) == "table" then
		for id, lv in raw.Talents do
			if knownTalent(id) and finite(lv) then
				local n = math.clamp(math.floor(lv), 0, TalentConfig.Nodes[id].Max)
				if n > 0 then
					p.Talents[id] = n
				end
			end
		end
	end
	p.Tutorial = int(raw.Tutorial, 0, 1000, 0)
	if type(raw.Gear) == "table" then
		for id, on in raw.Gear do
			if knownGear(id) and on == true then
				p.Gear[id] = true
			end
		end
	end
	if type(raw.Cleared) == "table" then
		for id, n in raw.Cleared do
			if knownMap(id) and finite(n) then
				local v = math.clamp(math.floor(n), 0, #DifficultyConfig.Difficulties)
				if v > 0 then
					p.Cleared[id] = v
				end
			end
		end
	end
	-- the receipts (B, 2026-11-21): PurchaseOrder, oldest first; the Purchases map is rebuilt from it. An id that v1 has
	-- only in its Purchases map is kept too (as the oldest), so idempotency never depends on the order list alone.
	local order = if type(raw.PurchaseOrder) == "table" then raw.PurchaseOrder else {}
	local inOrder: { [any]: boolean } = {}
	for i = 1, #order do
		if type(order[i]) == "string" then
			inOrder[order[i]] = true
		end
	end
	local function addId(id: any)
		if type(id) == "string" and #id > 0 and #id <= 64 and not p.Purchases[id] then
			p.Purchases[id] = true
			table.insert(p.PurchaseOrder, id)
		end
	end
	if type(raw.Purchases) == "table" then
		for id, on in raw.Purchases do
			if on == true and not inOrder[id] then
				addId(id)
			end
		end
	end
	for i = 1, #order do
		addId(order[i])
	end
	while #p.PurchaseOrder > MAX_PURCHASES do
		p.Purchases[table.remove(p.PurchaseOrder, 1) :: string] = nil
	end
	p.BoostSeconds = int(raw.BoostSeconds, 0, BOOST_MAX, 0)
	p.StarterGiven = raw.StarterGiven == true
	p.StarterGivenAt = int(raw.StarterGivenAt, 0, 1e10, 0)
	if type(raw.VipBranch) == "string" then
		for _, br in TalentConfig.Branches do
			if br.Id == raw.VipBranch then
				p.VipBranch = br.Id
			end
		end
	end
	-- the daily first win (A, 2026-11-22): the UTC day number of the last bonus
	p.DailyWin = int(raw.DailyWin, 0, 10000000, 0)
	if type(raw.Equipped) == "string" then
		local node = TalentConfig.Nodes[raw.Equipped]
		-- (B, 2026-11-27, save data v2) an owned final, or the final of the saved VIP branch (its free levels are never in
		-- Talents: v1 dropped a VIP's free final at every load). TalentSystem.Equipped still checks the VIP pass.
		if node and node.Final and ((p.Talents[raw.Equipped] or 0) >= 1 or (p.VipBranch ~= nil and node.Branch == p.VipBranch)) then
			p.Equipped = raw.Equipped
		end
	end
	-- (B, 2026-11-27, save data v2) the new fields
	p.TokenCredit = int(raw.TokenCredit, 0, MAX_GEMS, 0)
	p.ReviveCredit = int(raw.ReviveCredit, 0, 1000, 0) -- (A, 2026-11-29, record A-2026-11-29-robux-revive) paid revives not used yet
	p.MaxToolCredit = int(raw.MaxToolCredit, 0, 1000, 0) -- (A, 2026-12-04, record A-2026-12-03-eight-item-list) paid MAX TOOLs not started yet
	p.PiggyCredit = int(raw.PiggyCredit, 0, 1000, 0) -- (A, 2026-12-13, record A-2026-12-13-throwable-slot) paid PIGGY POPs not thrown yet
	p.StarterKit = int(raw.StarterKit, 0, 10, 0) -- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit) start kits not used yet
	p.StarterKitAt = int(raw.StarterKitAt, 0, 4e9, 0)
	p.PurchaseLog = cleanList(raw.PurchaseLog, MAX_LOG, cleanLogEntry)
	p.Audit = cleanList(raw.Audit, MAX_AUDIT, cleanAudit)
	p.Settings = cleanSettings(raw.Settings)
	p.Stats = cleanStats(raw.Stats)
	p.Seen = cleanSeen(raw.Seen)
	p.LastPad = cleanPad(raw.LastPad)
	p.FirstJoin = int(raw.FirstJoin, 0, 1e10, 0)
	p.LastJoin = int(raw.LastJoin, 0, 1e10, 0)
	p.Joins = int(raw.Joins, 0, 1e9, 0)
	p.PlaySeconds = int(raw.PlaySeconds, 0, 1e10, 0)
	-- (B, 2026-11-28, spin wheel) bought spins, the next free spin's os.time(), spins made
	local w = if type(raw.Wheel) == "table" then raw.Wheel else {}
	p.Wheel = { Spins = int(w.Spins, 0, 1e6, 0), Free = int(w.Free, 0, 1e6, 0), NextFree = int(w.NextFree, 0, 1e10, 0), Total = int(w.Total, 0, 1e9, 0) }
	-- (B, 2026-11-28, daily rewards) the streak's position, the UTC day of the last claim, claims made
	local dr = if type(raw.DailyReward) == "table" then raw.DailyReward else {}
	p.DailyReward = { Streak = int(dr.Streak, 0, 30, 0), LastDay = int(dr.LastDay, 0, 1e7, 0), Total = int(dr.Total, 0, 1e7, 0) }
	p.Saves = cleanSaves(raw.Saves) -- (A, 2026-11-30) heist save slots
	cleanClass(raw, p) -- (B, 2026-12-15) CLASSES
	cleanXmas(raw, p) -- (B, 2026-12-17) CHRISTMAS
	if RACK_V2 then -- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2
		p.MatchToolCredit = cleanMatchCredit(raw.MatchToolCredit)
		p.RoyalVaultRefund = raw.RoyalVaultRefund == true
	end
	return p
end

-- the stored form of a profile: its known fields, cleaned (the Purchases map stays in memory only)
local function toStored(p: Profile): { [string]: any }
	local c = clean(p) :: any
	c.Purchases = nil
	c.Version = SCHEMA
	return c
end

-- the value to write: the stored value with this code's fields put over it. Top-level fields this code does not know stay,
-- and so do ids it does not know inside Talents / Gear / Cleared (ignored at runtime, never deleted)
-- (B, 2026-12-15) + ClassSeen: an id clean() would not keep is kept as stored
local KEEP_UNKNOWN_IDS: { [string]: (any) -> boolean } = { Talents = knownTalent, Gear = knownGear, Cleared = knownMap, ClassSeen = classIdOk }
local OVERLAY_FIELDS: { [string]: boolean } = { Settings = true, Stats = true, Seen = true }
local function merge(old: any, snap: any): any
	local value = if type(old) == "table" then deepCopy(old) else {}
	value.Purchases = nil -- v2 keeps only PurchaseOrder
	for _, f in KNOWN_FIELDS do
		local new = snap[f]
		local known = KEEP_UNKNOWN_IDS[f]
		local before = if type(old) == "table" then old[f] else nil
		if known then
			local t = {}
			if type(before) == "table" then
				for id, v in before do
					if not known(id) then
						t[id] = deepCopy(v)
					end
				end
			end
			if type(new) == "table" then
				for id, v in new do
					t[id] = v
				end
			end
			value[f] = t
		elseif OVERLAY_FIELDS[f] and type(before) == "table" then
			value[f] = overlay(before, new)
		else
			value[f] = deepCopy(new)
		end
	end
	return value
end

-- before a write (vault Data Loss Prevention, Guards 3-4): nil = fine; "invalid" = write nothing; "drop" + the gems to
-- write instead (a drop with no recorded spend is refused)
-- (B, 2026-12-17) CHRISTMAS: the crate coins the same way (xspent = coins spent since the last write; a 3rd value = the
-- coins to write instead, nil = fine). Only within one season (a season change is an explicit rollover, never a drop).
-- (B, 2026-12-20) CHRISTMAS CRATES: the paid canes too (pspent = paid canes spent since the last write; a 4th value = the
-- paid canes to write instead). They never expire, so there is no season rule.
local function checkWrite(value: any, old: any, spent: number, xspent: number?, pspent: number?): (string?, number?, number?, number?)
	local g = value.Gems
	if not finite(g) or g < 0 or g >= MAX_GEMS or g ~= math.floor(g) then
		return "invalid", nil, nil
	end
	local x = value.Xmas
	if x ~= nil and UPDATE1 then -- (B, 2026-12-19, pre-publish: no Update 1 on live) without UPDATE 1 x is the stored copy merge() kept: not this code's, never a reason to refuse the write
		local c = if type(x) == "table" then x.Coins else nil
		if not finite(c) or c < 0 or c > XMAS_MAX_COINS or c ~= math.floor(c) then
			return "invalid", nil, nil
		end
	end
	local cp = value.CanesPaid -- (B, 2026-12-20) CHRISTMAS CRATES: as the coins (UPDATE 1 only: off, cp is the stored copy)
	if cp ~= nil and UPDATE1 and (not finite(cp) or cp < 0 or cp > XMAS_MAX_COINS or cp ~= math.floor(cp)) then
		return "invalid", nil, nil
	end
	local ok, json = pcall(function()
		return HttpService:JSONEncode(value)
	end)
	if not ok or type(json) ~= "string" or #json > MAX_BYTES then
		return "invalid", nil, nil
	end
	local gfix: number? = nil
	if type(old) == "table" and finite(old.Gems) and old.Gems < MAX_GEMS then
		local floor = math.floor(old.Gems) - math.max(0, spent)
		if g < floor then
			gfix = floor
		end
	end
	local xfix: number? = nil
	local ox = if type(old) == "table" then old.Xmas else nil
	if type(x) == "table" and type(ox) == "table" and finite(ox.Coins) and ox.Coins >= 0 and ox.Coins <= XMAS_MAX_COINS
		and ox.Season == x.Season then
		local floor = math.floor(ox.Coins) - math.max(0, xspent or 0)
		if x.Coins < floor then
			xfix = floor
		end
	end
	local pfix: number? = nil -- (B, 2026-12-20) CHRISTMAS CRATES
	local op = if type(old) == "table" then old.CanesPaid else nil
	if UPDATE1 and finite(cp) and finite(op) and op >= 0 and op <= XMAS_MAX_COINS then
		local floor = math.floor(op) - math.max(0, pspent or 0)
		if cp < floor then
			pfix = floor
		end
	end
	if gfix or xfix or pfix then
		return "drop", gfix, xfix, pfix
	end
	return nil, nil, nil, nil
end

-- ===== the session lock (pure: unit-testable) =====
local function lockFor(e: Entry, now: number): { [string]: any }
	return { Server = SERVER_ID, Job = game.JobId, Session = e.Session, At = now, Studio = if IS_STUDIO then true else nil }
end

-- "free" (none) | "mine" | "stale" (not renewed for LOCK_EXPIRE s) | "studio" (a Studio test lock another Studio Play
-- may take, Studio store only) | "held" (another session's, fresh)
local function lockState(lock: any, e: Entry, now: number): string
	if type(lock) ~= "table" then
		return "free"
	end
	if lock.Session ~= nil and lock.Session == e.Session then
		return "mine"
	end
	if not finite(lock.At) or now - lock.At >= LOCK_EXPIRE then
		return "stale"
	end
	if IS_STUDIO and USING_STUDIO_STORE and lock.Studio == true then
		return "studio"
	end
	return "held"
end

-- a WriteId written by this entry (each write stores "<EntryId>:<n>")
local function ownWrite(e: Entry, writeId: any): boolean
	return type(writeId) == "string" and string.sub(writeId, 1, #e.EntryId + 1) == e.EntryId .. ":"
end

-- the claim's transform: the value to write (nil = nothing), "ok" | "locked" | "newer" | "corrupt", the lock found.
-- The stored value is written back unchanged but for Lock, Updated and, on a real join, LastJoin / Joins.
local function claimStep(e: Entry, old: any, now: number): (any, string, string)
	if old ~= nil and type(old) ~= "table" then
		return nil, "corrupt", ""
	end
	if type(old) == "table" and finite(old.Version) and old.Version > SCHEMA then
		return nil, "newer", ""
	end
	local value: any
	local st = "free"
	if type(old) == "table" then
		st = lockState(old.Lock, e, now)
		if st == "held" then
			return nil, "locked", st
		end
	end
	if type(old) == "table" and not e.Fresh then
		value = deepCopy(old)
		if not finite(value.FirstJoin) or value.FirstJoin <= 0 then
			value.FirstJoin = now -- (B, 2026-11-27) a v1 save: the first join this code saw
		end
	else
		value = toStored(defaults()) -- a new account
		if not UPDATE1 then -- (B, 2026-12-19, pre-publish: no Update 1 on live) made without the CLASSES / CHRISTMAS fields (see KNOWN_FIELDS)
			for _, f in UPDATE1_FIELDS do
				value[f] = nil
			end
		end
		value.FirstJoin = now
		-- (A, 2026-11-28, record A-2026-11-28-first-time-test-accounts) a test account's real entry (TestAccounts): its
		-- first-time store starts over, under the lock rules above. The Robux records stay, so a receipt Roblox sends again
		-- is never granted twice.
		if type(old) == "table" then
			if type(old.PurchaseOrder) == "table" then
				value.PurchaseOrder = deepCopy(old.PurchaseOrder)
			end
			if type(old.PurchaseLog) == "table" then
				value.PurchaseLog = deepCopy(old.PurchaseLog)
			end
			if type(old.Audit) == "table" then
				value.Audit = deepCopy(old.Audit)
			end
		end
	end
	value.Lock = lockFor(e, now)
	value.Updated = now
	if e.RealJoin and not e.JoinCounted and st ~= "mine" then
		value.LastJoin = now
		value.Joins = int(value.Joins, 0, 1e9, 0) + 1
	end
	return value, "ok", st
end

-- a save's transform: the value to write (nil = nothing) and "ok" | "done" (this exact write is stored already) | "lost"
-- | "invalid" | "drop" (written with the gems corrected: the third value)
-- (B, 2026-12-17) CHRISTMAS: xspent (last, optional) = the coins spent since the last write; a 4th value = the coins written
-- instead after a refused coin drop
local function writeStep(e: Entry, old: any, snap: any, release: boolean, spent: number, now: number, xspent: number?, pspent: number?): (any, string, number?, number?, number?)
	if type(old) ~= "table" then
		return nil, "lost", nil -- the key is gone (support, a data request): never written back from here
	end
	if old.WriteId ~= nil and old.WriteId == snap.WriteId then
		return nil, "done", nil -- a try of this same write that failed after the commit
	end
	if finite(old.Version) and old.Version > SCHEMA then
		return nil, "lost", nil
	end
	local st = lockState(old.Lock, e, now)
	-- nil or another session's lock: not ours. Only a final save may land on a free lock, and only over this entry's
	-- own last write (its release landed although the call reported an error).
	if st ~= "mine" and not (release and st == "free" and ownWrite(e, old.WriteId)) then
		return nil, "lost", nil
	end
	local value = merge(old, snap)
	local problem, gems, xcoins, pcanes = checkWrite(value, old, spent, xspent, pspent) -- pcanes: (B, 2026-12-20)
	if problem == "invalid" then
		return nil, "invalid", nil
	end
	if gems then
		value.Gems = gems
	end
	if xcoins and type(value.Xmas) == "table" then
		value.Xmas.Coins = xcoins -- (B, 2026-12-17) CHRISTMAS
	end
	if pcanes then
		value.CanesPaid = pcanes -- (B, 2026-12-20) CHRISTMAS CRATES
	end
	value.Lock = if release then nil else lockFor(e, now)
	value.Updated = now
	return value, if gems or xcoins or pcanes then "drop" else "ok", gems, xcoins, pcanes
end

-- ===== profile changes (pure) =====
local function addAudit(p: Profile, what: string, why: string)
	table.insert(p.Audit, { At = os.time(), What = string.sub(what, 1, 24), Why = string.sub(why, 1, 120) })
	while #p.Audit > MAX_AUDIT do
		table.remove(p.Audit, 1)
	end
end

-- "HeistsWon", "WinsByDifficulty.Hard", "BestTimeByDifficulty.Hard" / ".Casino_Hard": the table and key of a stat
local function statSlot(p: Profile, key: string): (any, string)
	if COUNTER_SET[key] then
		return p.Stats, key
	end
	local group, sub = string.match(key, "^(%a+)%.(.+)$")
	if group == "WinsByDifficulty" and sub and DifficultyConfig.ById[sub] then
		return p.Stats.WinsByDifficulty, sub
	elseif group == "BestTimeByDifficulty" and sub and bestKeyOk(sub) then
		return p.Stats.BestTimeByDifficulty, sub
	end
	return nil, ""
end

local function statAdd(p: Profile, key: string, n: number): boolean
	if string.find(key, "^BestTime") then
		return false -- a best is set (SetBest), not added
	end
	local t, k = statSlot(p, key)
	if not t then
		return false
	end
	t[k] = math.min((t[k] or 0) + n, 1e15)
	return true
end

local function statBest(p: Profile, key: string, v: number, lower: boolean): boolean
	if not string.find(key, "^BestTime") then
		return false
	end
	local t, k = statSlot(p, key)
	if not t then
		return false
	end
	local cur = t[k]
	if cur == nil or (lower and v < cur) or (not lower and v > cur) then
		t[k] = v
		return true
	end
	return false
end

local function seenMark(p: Profile, id: string): boolean
	if p.Seen[id] then
		return true
	end
	local n = 0
	for _ in p.Seen do
		n += 1
	end
	if n >= MAX_SEEN then
		return false
	end
	p.Seen[id] = true
	return true
end

-- the valid keys of a settings change, cleaned (unknown keys and wrong types are left out); nil when none is valid
local function settingsCleanPartial(partial: any): { [string]: any }?
	if type(partial) ~= "table" then
		return nil
	end
	local out: { [string]: any } = {}
	local any = false
	for _, k in VOLUME_KEYS do
		if finite(partial[k]) then
			out[k] = math.clamp(math.floor(partial[k] + 0.5), 0, 10)
			any = true
		end
	end
	for _, k in BOOL_SETTINGS do
		if type(partial[k]) == "boolean" then
			out[k] = partial[k]
			any = true
		end
	end
	if type(partial.Graphics) == "table" then
		local g: { [string]: number } = {}
		local some = false
		for _, c in DEVICE_CLASSES do
			if finite(partial.Graphics[c]) then
				g[c] = math.clamp(math.floor(partial.Graphics[c] + 0.5), 1, 3)
				some = true
			end
		end
		if some then
			out.Graphics = g
			any = true
		end
	end
	return if any then out else nil
end

local function settingsApply(s: Settings, c: { [string]: any }): boolean
	local st = s :: any
	local changed = false
	for k, v in c do
		if k == "Graphics" and type(v) == "table" then
			for cls, n in v do
				if s.Graphics[cls] ~= n then
					s.Graphics[cls] = n
					changed = true
				end
			end
		elseif st[k] ~= v then
			st[k] = v
			changed = true
		end
	end
	return changed
end

local function padOf(map: any, difficulty: any, size: any): Pad?
	if not finite(size) then
		return nil
	end
	return cleanPad({ Map = map, Difficulty = difficulty, Size = size })
end

-- ===== pending changes =====
local function newPending(): Pending
	return { Gems = 0, Spent = 0, Stats = {}, Best = {}, Cleared = {}, Seen = {}, Settings = nil, Pad = nil, Xmas = {} }
end

local function pendingAny(pend: Pending): boolean
	return pend.Gems ~= 0 or next(pend.Stats) ~= nil or next(pend.Best) ~= nil or next(pend.Cleared) ~= nil
		or next(pend.Seen) ~= nil or pend.Settings ~= nil or pend.Pad ~= nil or next(pend.Xmas) ~= nil
end

-- the pending changes, applied to a loaded profile
local function replay(pend: Pending, p: Profile)
	if pend.Gems ~= 0 then
		p.Gems = math.clamp(p.Gems + pend.Gems, 0, MAX_GEMS - 1)
	end
	for key, n in pend.Stats do
		statAdd(p, key, n)
	end
	for key, b in pend.Best do
		statBest(p, key, b.V, b.Lower)
	end
	for map, n in pend.Cleared do
		if n > (p.Cleared[map] or 0) then
			p.Cleared[map] = n
		end
	end
	for id in pend.Seen do
		seenMark(p, id)
	end
	if pend.Settings then
		settingsApply(p.Settings, pend.Settings)
	end
	if pend.Pad then
		p.LastPad = table.clone(pend.Pad)
	end
	-- (B, 2026-12-17) CHRISTMAS: a payout made while the save was not ours, unless the loaded save has its key already
	local x = p.Xmas
	for key, n in pend.Xmas do
		if not table.find(x.Paid, key) then
			x.Coins = math.min(XMAS_MAX_COINS, x.Coins + n)
			x.Earned = math.min(1e15, x.Earned + n)
			table.insert(x.Paid, key)
		end
	end
	while #x.Paid > MAX_XMAS_PAID do
		table.remove(x.Paid, 1)
	end
end

-- ===== modes =====
local NOTICE: { [string]: string } = {
	Error = "Your progress could not load: the game keeps trying. Shop and skill purchases wait until it loads.",
	Lost = "Your progress is now saved by another server: rejoin to keep saving.",
	ReadOnly = "The game was updated: rejoin to save your progress.",
}

local function writable(mode: string): boolean
	return mode == "Cloud" or mode == "Memory"
end

local function pendingMode(mode: string): boolean
	return mode == "Loading" or mode == "Error" or mode == "Released"
end

-- (B, 2026-12-17) CHRISTMAS: player attribute XmasCoins = the save's crate coins (nil while it loads or failed to load)
local function publishXmas(e: Entry)
	local p = e.Player
	if not ReleaseFlags.Update1 or not p.Parent then
		return
	end
	local m = e.Mode
	local hide = m == "Loading" or m == "Error"
	local v = if hide then nil else e.Profile.Xmas.Coins
	if p:GetAttribute("XmasCoins") ~= v then
		p:SetAttribute("XmasCoins", v)
	end
	local c = if hide then nil else e.Profile.CanesPaid -- (B, 2026-12-20) CHRISTMAS CRATES: XmasCanesPaid, the same way
	if p:GetAttribute("XmasCanesPaid") ~= c then
		p:SetAttribute("XmasCanesPaid", c)
	end
end

local function setMode(e: Entry, mode: string)
	e.Mode = mode
	local p = e.Player
	if p.Parent then
		p:SetAttribute("TalState", mode)
		p:SetAttribute("SaveNotice", NOTICE[mode] or "")
	end
	publishXmas(e) -- (B, 2026-12-17) CHRISTMAS
end

local function setLost(e: Entry)
	if e.Mode ~= "Lost" then
		warn("[PlayerData] the save " .. e.Key .. " belongs to another session now: nothing more is written from this server")
	end
	e.FinalPending = false
	finals[e] = nil
	setMode(e, "Lost")
end

-- ===== the store =====
local function keyOf(userId: number): string
	return "u_" .. tostring(userId)
end

-- Studio refuses DataStore calls when "Enable Studio Access to API Services" is off
local function isStudioRefusal(err: any): boolean
	if not IS_STUDIO then
		return false
	end
	local s = tostring(err)
	return s:find("403") ~= nil or s:find("Studio") ~= nil or s:find("API Services") ~= nil or s:find("access") ~= nil
end

-- Studio test switch: ServerStorage attribute DevSaveFail = n makes the next n store calls fail
local function devFail()
	if IS_STUDIO then
		local n = ServerStorage:GetAttribute("DevSaveFail")
		if type(n) == "number" and n >= 1 then
			ServerStorage:SetAttribute("DevSaveFail", n - 1)
			error("simulated store failure (DevSaveFail)")
		end
	end
end

local function withRetry(what: string, fn: () -> any): (boolean, any)
	local lastErr: any = nil
	for attempt = 1, RETRIES do
		local ok, res = pcall(function()
			devFail()
			return fn()
		end)
		if ok then
			return true, res
		end
		lastErr = res
		if isStudioRefusal(res) then
			studioBlocked = true
			return false, res
		end
		if attempt < RETRIES then
			task.wait(2 ^ (attempt - 1))
		end
	end
	warn(string.format("[PlayerData] %s failed after %d tries: %s", what, RETRIES, tostring(lastErr)))
	return false, lastErr
end

-- LoopState shows the gems the save kept (after a refused drop); required late: LoopState does not require this module
local function syncGems(e: Entry)
	task.spawn(function()
		local mod = (script.Parent :: Instance):FindFirstChild("LoopState")
		if mod and mod:IsA("ModuleScript") then
			local ok, LoopState = pcall(require, mod)
			if ok and type(LoopState) == "table" and type(LoopState.SetGems) == "function" then
				LoopState.SetGems(e.Player, e.Profile.Gems)
			end
		end
	end)
end

-- (Agent A, 2026-11-30, heist save slots) Systems/HeistSave gives the heist in progress here. The collector is called
-- inside snapshot(e), so a save always goes out in the same write as the gems it was earned with (a resume can then never
-- pay a milestone twice). It must not yield. It returns nothing (the stored saves stay as they are: a lobby, no heist),
-- or slot, save (the heist in progress), or slot, CLEAR_SAVE, id (the heist is over: the slot empties, the id is done).
local CLEAR_SAVE = table.freeze({ Clear = true })
local heistCollector: ((Player) -> (number?, any, string?))? = nil

local function putSave(p: Profile, slot: any, save: any, doneId: any): boolean
	if type(slot) ~= "number" or slot ~= math.floor(slot) or slot < 1 or slot > SAVE_SLOTS then
		return false
	end
	local saves: any = p.Saves
	if type(saves) ~= "table" then
		saves = { V = 1, Slots = {}, Done = {} }
	end
	if type(saves.Slots) ~= "table" then
		saves.Slots = {}
	end
	if type(saves.Done) ~= "table" then
		saves.Done = {}
	end
	if save == CLEAR_SAVE then
		saves.Slots[tostring(slot)] = nil
	else
		local s = cleanSave(save)
		if not s then
			return false
		end
		saves.Slots[tostring(slot)] = s
	end
	local id = text(doneId, 64)
	if id and not table.find(saves.Done, id) then
		table.insert(saves.Done, id)
		while #saves.Done > MAX_DONE do
			table.remove(saves.Done, 1)
		end
	end
	p.Saves = saves
	return true
end

-- the profile as it is written now (a new WriteId; PlaySeconds and StarterGivenAt brought up to date)
local function snapshot(e: Entry): any
	local p = e.Profile
	local secs = math.floor(os.clock() - e.PlayMark)
	if secs > 0 then
		p.PlaySeconds = math.min((p.PlaySeconds or 0) + secs, 1e10)
		e.PlayMark += secs
	end
	if p.StarterGiven and not e.StarterAtLoad and (p.StarterGivenAt or 0) == 0 then
		p.StarterGivenAt = os.time() -- the STARTER PACK gift was given in this session (ShopPerks sets StarterGiven)
	end
	local collect = heistCollector
	if collect then -- (A, 2026-11-30) the heist in progress, in this same write
		local ok, slot, save, doneId = pcall(collect, e.Player)
		if not ok then
			warn("[PlayerData] the heist collector stopped: " .. tostring(slot))
		elseif slot ~= nil then
			putSave(p, slot, save, doneId)
		end
	end
	local snap = toStored(p)
	e.Writes += 1
	snap.WriteId = e.EntryId .. ":" .. e.Writes
	return snap
end

-- one write of the profile (the caller holds e.Saving); release lets go of the lock. "ok" | "lost" | "error" | "invalid"
local function write(e: Entry, release: boolean): string
	local s = storeOf(e)
	if not s then
		return "error"
	end
	local snap = snapshot(e)
	local spent = e.SpentSinceWrite
	local xspent = e.XmasSpentSinceWrite -- (B, 2026-12-17) CHRISTMAS
	local pspent = e.PaidSpentSinceWrite -- (B, 2026-12-20) CHRISTMAS CRATES
	local outcome = "error"
	local fixed: number? = nil
	local xfixed: number? = nil
	local pfixed: number? = nil -- (B, 2026-12-20)
	local ok = withRetry("save " .. e.Key, function()
		return s:UpdateAsync(e.Key, function(old: any)
			local value, res, gems, xcoins, pcanes = writeStep(e, old, snap, release, spent, os.time(), xspent, pspent)
			outcome, fixed, xfixed, pfixed = res, gems, xcoins, pcanes
			if value == nil then
				return nil
			end
			return value, { e.UserId }
		end)
	end)
	if not ok then
		return "error"
	end
	if outcome == "ok" or outcome == "done" or outcome == "drop" then
		e.SpentSinceWrite = math.max(0, e.SpentSinceWrite - spent)
		e.XmasSpentSinceWrite = math.max(0, e.XmasSpentSinceWrite - xspent) -- (B, 2026-12-17)
		e.PaidSpentSinceWrite = math.max(0, e.PaidSpentSinceWrite - pspent) -- (B, 2026-12-20)
		e.LastWriteId = snap.WriteId
		e.LastSave = os.clock()
		e.NextSave = e.LastSave + AUTOSAVE
		if outcome == "drop" and fixed then
			local kept = fixed - snap.Gems
			e.Profile.Gems = math.clamp(e.Profile.Gems + kept, 0, MAX_GEMS - 1)
			addAudit(e.Profile, "refused", string.format("gem drop to %d with no recorded spend: kept %d", snap.Gems, fixed))
			e.Dirty = true
			warn(string.format("[PlayerData] %s: a gem drop to %d with no recorded spend was refused (kept %d)", e.Key, snap.Gems, fixed))
			syncGems(e)
		end
		-- (B, 2026-12-17) CHRISTMAS: the same for the crate coins
		if outcome == "drop" and xfixed and type(snap.Xmas) == "table" then
			local keptX = xfixed - snap.Xmas.Coins
			local xp = e.Profile.Xmas
			xp.Coins = math.clamp(xp.Coins + keptX, 0, XMAS_MAX_COINS)
			addAudit(e.Profile, "refused", string.format("coin drop to %d with no recorded spend: kept %d", snap.Xmas.Coins, xfixed))
			e.Dirty = true
			warn(string.format("[PlayerData] %s: a coin drop to %d with no recorded spend was refused (kept %d)", e.Key, snap.Xmas.Coins, xfixed))
			publishXmas(e)
		end
		-- (B, 2026-12-20) CHRISTMAS CRATES: the same for the paid canes
		if outcome == "drop" and pfixed and finite(snap.CanesPaid) then
			local keptP = pfixed - snap.CanesPaid
			e.Profile.CanesPaid = math.clamp(e.Profile.CanesPaid + keptP, 0, XMAS_MAX_COINS)
			addAudit(e.Profile, "refused", string.format("paid cane drop to %d with no recorded spend: kept %d", snap.CanesPaid, pfixed))
			e.Dirty = true
			warn(string.format("[PlayerData] %s: a paid cane drop to %d with no recorded spend was refused (kept %d)", e.Key, snap.CanesPaid, pfixed))
			publishXmas(e)
		end
		return "ok"
	elseif outcome == "lost" then
		setLost(e)
		return "lost"
	elseif outcome == "invalid" then
		warn("[PlayerData] the save " .. e.Key .. " failed its checks before the write: not written")
		return "invalid"
	end
	return "error"
end

-- a normal write (not a release) of a Cloud entry; true when it worked
local function writeNow(e: Entry): boolean
	e.Saving = true
	e.Dirty = false
	local r = write(e, false)
	if r ~= "ok" and e.Mode == "Cloud" then
		e.Dirty = true -- the autosave tries again
	end
	e.Saving = false
	return r == "ok"
end

-- ===== claiming the save =====
-- one claim (UpdateAsync, with retries): "ok" | "locked" | "newer" | "corrupt" | "error", and the stored value
local function claimOnce(e: Entry): (string, any)
	local s = storeOf(e)
	if not s then
		return "error", nil
	end
	local outcome, prev = "error", ""
	local raw: any = nil
	local ok, err = withRetry("load " .. e.Key, function()
		return s:UpdateAsync(e.Key, function(old: any)
			local value, res, st = claimStep(e, old, os.time())
			outcome, prev = res, st
			raw = if value ~= nil then value else old
			if value == nil then
				return nil
			end
			return value, { e.UserId }
		end)
	end)
	if not ok then
		return "error", err
	end
	if outcome == "ok" then
		e.JoinCounted = true
		e.Fresh = false -- (A, 2026-11-28) started over once per join (TestAccounts)
		if prev == "stale" or prev == "studio" then
			print("[PlayerData] " .. e.Key .. ": took over a " .. prev .. " lock")
		end
	end
	return outcome, deepCopy(raw)
end

-- claims the save; a fresh lock of another session is waited for (its server lets go after its final save), watched
-- with GetAsync (no cache), never forced. "ok" | "newer" | "corrupt" | "error" | "left", and the stored value
local function acquire(e: Entry): (string, any)
	local opts = Instance.new("DataStoreGetOptions")
	opts.UseCache = false
	local looks = 0
	while true do
		if e.Closed or not e.Player.Parent or shuttingDown then
			return "left", nil
		end
		local res, raw = claimOnce(e)
		if res ~= "locked" then
			return res, raw
		end
		e.Player:SetAttribute("SaveWait", true) -- the UI may say "finishing your last save on another server"
		local fails = 0
		while true do
			looks += 1
			task.wait(LOCK_POLL[math.min(looks, #LOCK_POLL)])
			if e.Closed or not e.Player.Parent or shuttingDown then
				e.Player:SetAttribute("SaveWait", nil)
				return "left", nil
			end
			local s = storeOf(e) :: DataStore
			local ok, v = pcall(function()
				return s:GetAsync(e.Key, opts)
			end)
			if ok then
				fails = 0
				if type(v) ~= "table" or lockState(v.Lock, e, os.time()) ~= "held" then
					break -- it looks free: claim it (the claim checks again)
				end
			else
				fails += 1
				if fails >= POLL_ERRORS then
					e.Player:SetAttribute("SaveWait", nil)
					return "error", nil
				end
			end
		end
		e.Player:SetAttribute("SaveWait", nil)
	end
end

local function fireLoaded(e: Entry)
	for _, cb in loadedListeners do
		task.spawn(cb, e.Player, e.Profile, e.Mode)
	end
end

-- the save is ours: this server's copy stays when nobody else wrote since this entry's own last write (a failed
-- teleport), otherwise the stored profile is used, with the pending changes merged. True when the copy stayed.
local function adopt(e: Entry, raw: any): boolean
	-- (B, 2026-11-27, review fix) also kept when the stored WriteId is still the one this entry last saw (nobody wrote
	-- since, even before this entry's first write landed); nil == nil = a key nobody has written yet
	local keep = e.KeepMemory and type(raw) == "table"
		and (ownWrite(e, raw.WriteId) or raw.WriteId == e.LastWriteId)
	if keep then
		e.Dirty = true
	else
		local p = clean(raw)
		replay(e.Pending, p)
		e.Profile = p
		e.SpentSinceWrite = e.Pending.Spent
		e.XmasSpentSinceWrite = 0 -- (B, 2026-12-17) CHRISTMAS (no spend is ever pending)
		e.PaidSpentSinceWrite = 0 -- (B, 2026-12-20) CHRISTMAS CRATES (no spend is ever pending)
		e.StarterAtLoad = p.StarterGiven
		e.LastWriteId = if type(raw) == "table" and type(raw.WriteId) == "string" then raw.WriteId else nil
		e.Dirty = pendingAny(e.Pending) or type(raw) ~= "table" or raw.Version ~= SCHEMA -- v1: written as v2 soon
	end
	e.Pending = newPending()
	e.KeepMemory = false
	e.LastSave = os.clock()
	e.NextSave = os.clock() + (if e.Writes == 0 then math.random(15, AUTOSAVE) else AUTOSAVE)
	setMode(e, "Cloud")
	return keep
end

-- ===== final saves =====
local function startFinalRetry(e: Entry)
	e.FinalPending = true
	e.FinalGen += 1
	local gen = e.FinalGen
	finals[e] = true
	task.spawn(function()
		for i = 1, FINAL_TRIES do
			task.wait(FINAL_RETRY[math.min(i, #FINAL_RETRY)])
			if not e.FinalPending or e.FinalGen ~= gen or shuttingDown then
				return
			end
			while e.Saving do
				task.wait(0.1)
			end
			if not e.FinalPending or e.FinalGen ~= gen then
				return
			end
			e.Saving = true
			local r = write(e, true)
			e.Saving = false
			if r == "ok" or r == "lost" then
				e.FinalPending = false
				finals[e] = nil
				return
			end
		end
		if e.FinalGen == gen then
			e.FinalPending = false
			finals[e] = nil
			warn("[PlayerData] gave up the final save of " .. e.Key .. " (its lock expires by itself)")
		end
	end)
end

-- the last write of a Cloud entry, with the lock released, once; then the entry is Released (no more writes). A write
-- that failed is retried in the background. True when it is written.
local function finalSave(e: Entry): boolean
	while e.Saving do
		task.wait(0.1)
	end
	if e.Mode ~= "Cloud" then
		return e.Mode == "Released" and not e.FinalPending
	end
	e.Saving = true
	e.Releasing = true -- (B, 2026-12-20, review fix) a crate open now would be shown and then lost with the hop: refused
	local r = write(e, true)
	e.Saving = false
	e.Releasing = nil
	if r == "lost" then
		return false
	end
	setMode(e, "Released")
	e.ReleasedAt = os.clock()
	e.AutoResumed = false
	if r == "ok" then
		e.Dirty = false
		return true
	end
	startFinalRetry(e) -- not written: the lock is still this session's, so a retry can land
	return false
end

-- an Error entry leaving or travelling: one more claim (no waiting for another server); when it works, what was earned
-- meanwhile is merged and written with the lock released
local function lastChance(e: Entry): boolean
	while e.Claiming do
		task.wait(0.1)
	end
	if e.Mode == "Error" and storeOf(e) and not studioBlocked then
		e.Claiming = true
		local res, raw = claimOnce(e)
		e.Claiming = false
		if res == "ok" and e.Mode == "Error" then
			adopt(e, raw)
			e.LoadedOwed = true -- (B, 2026-11-27, review fix) OnLoaded runs if the hop fails and the save is resumed
		end
	end
	if e.Mode == "Cloud" then
		return finalSave(e)
	end
	return false
end

-- Error: the load is tried again after 30 s, then every 60 s, while the player is here
local function startRetry(e: Entry)
	if e.Retrying then
		return
	end
	e.Retrying = true
	task.spawn(function()
		local i = 0
		while e.Mode == "Error" and not e.Closed and e.Player.Parent and not shuttingDown do
			i += 1
			task.wait(ERROR_RETRY[math.min(i, #ERROR_RETRY)])
			if e.Mode ~= "Error" or e.Closed or not e.Player.Parent or shuttingDown then
				break
			end
			if storeOf(e) and not studioBlocked and not e.Claiming then
				e.Claiming = true
				local res, raw = acquire(e)
				e.Claiming = false
				if e.Mode == "Error" then
					if res == "ok" then
						local kept = adopt(e, raw)
						print("[PlayerData] " .. e.Key .. ": the save loaded after a retry")
						if not kept and not e.Closed and e.Player.Parent then
							fireLoaded(e) -- talents, gear, tutorial, gems (with what was earned meanwhile)
						end
					elseif res == "newer" or res == "corrupt" then
						e.Profile = clean(raw)
						e.Pending = newPending()
						setMode(e, "ReadOnly")
						fireLoaded(e)
					end
				end
			end
		end
		e.Retrying = false
	end)
end

-- a player leaving: Cloud writes once with the lock released, Memory keeps its copy, Error gets one more claim
local function closeEntry(e: Entry)
	local uid = e.UserId
	closingUsers[uid] = (closingUsers[uid] or 0) + 1
	active += 1
	local ok, err = pcall(function()
		if e.Mode == "Cloud" then
			finalSave(e)
		elseif e.Mode == "Memory" then
			memory[uid] = deepCopy(e.Profile)
		elseif e.Mode == "Error" then
			lastChance(e)
		end
	end)
	if not ok then
		warn("[PlayerData] the leave save of " .. e.Key .. " stopped: " .. tostring(err))
	end
	active -= 1
	local n = (closingUsers[uid] or 1) - 1
	closingUsers[uid] = if n > 0 then n else nil
	if entries[e.Player] == e then
		entries[e.Player] = nil
	end
end

-- after a claim: the entry's mode and profile, then the OnLoaded listeners
local function settle(e: Entry, res: string, raw: any)
	local player = e.Player
	if res == "left" then
		if entries[player] == e then
			entries[player] = nil -- left (or the server closes) before anything was claimed
		end
		return
	end
	local kept = false
	if res == "ok" then
		kept = adopt(e, raw)
	elseif res == "newer" or res == "corrupt" then
		e.Profile = clean(raw) -- played with the fields this code knows, never written
		e.Pending = newPending()
		setMode(e, "ReadOnly")
		warn("[PlayerData] the save " .. e.Key .. (if res == "newer" then " is from a newer version of the game" else " is not a table") .. ": played without saving")
	elseif studioBlocked or (IS_STUDIO and not storeOf(e)) then
		local m = memory[e.UserId]
		local p = if m then deepCopy(m) else defaults()
		replay(e.Pending, p)
		e.Profile = p
		e.Pending = newPending()
		setMode(e, "Memory")
	else
		warn("[PlayerData] could not load " .. e.Key .. ": playing on, the load is retried in the background")
		setMode(e, "Error")
		startRetry(e)
	end
	if e.Closed or not player.Parent then
		closeEntry(e) -- left meanwhile: a claim just taken is let go at once, with what was earned meanwhile
		return
	end
	if not kept or e.LoadedOwed then
		e.LoadedOwed = nil
		fireLoaded(e)
	end
end

-- a change to the profile: applied and saved (autosave) when the save is ours; kept in memory and in the pending list
-- while it loads, failed or travels (pend nil: refused then); refused when another session or a newer game owns it
local function change(e: Entry, apply: (Profile) -> boolean, pend: ((Pending) -> ())?): boolean
	local m = e.Mode
	if m == "Lost" or m == "ReadOnly" or (not writable(m) and pend == nil) then
		return false
	end
	if not apply(e.Profile) then
		return false
	end
	if writable(m) then
		e.Dirty = true
	elseif pend and pendingMode(m) then
		pend(e.Pending)
	end
	return true
end

-- ===== saving =====
-- Saves now if something changed or the lock needs renewing (waits for a save in flight first). True = saved or nothing
-- to save. release = PrepareTeleport (kept for MatchFlow.SaveForTravel).
function PlayerData.Save(player: Player, release: boolean?): boolean
	if release then
		return PlayerData.PrepareTeleport(player)
	end
	local e = entries[player]
	if not e then
		return false
	end
	if e.Mode == "Memory" then
		memory[e.UserId] = deepCopy(e.Profile)
		e.Dirty = false
		return true
	end
	if e.Mode ~= "Cloud" then
		return false
	end
	while e.Saving do
		task.wait(0.1)
	end
	if e.Mode ~= "Cloud" then
		return false
	end
	if not e.Dirty and os.clock() < e.NextSave then
		return true -- the save that was in flight already wrote this
	end
	return writeNow(e)
end

-- one save a few seconds from now; calls in between share it
function PlayerData.SaveSoon(player: Player)
	local e = entries[player]
	if not e or e.SoonQueued then
		return
	end
	e.SoonQueued = true
	task.delay(SOON_DELAY, function()
		e.SoonQueued = false
		if entries[player] == e then
			PlayerData.Save(player)
		end
	end)
end

-- Saves now and says whether it worked (B, 2026-11-21: a purchase is granted only once its save is written). Memory mode
-- (Studio without API access) counts as saved.
function PlayerData.SaveNow(player: Player): boolean
	local e = entries[player]
	if not e then
		return false
	end
	if e.Mode == "Memory" then
		memory[e.UserId] = deepCopy(e.Profile)
		e.Dirty = false
		return true
	end
	if e.Mode ~= "Cloud" then
		return false
	end
	while e.Saving do
		task.wait(0.1)
	end
	if e.Mode ~= "Cloud" then
		return false
	end
	return writeNow(e)
end

-- (B, 2026-11-27, save data v2) before a teleport: the final save with the lock released, then no more writes from this
-- server (Released). Waits up to LOAD_WAIT s for a save still loading. True = written (or nothing of ours to write:
-- Lost / ReadOnly / no entry); false = not written (a background retry keeps trying; travel anyway).
function PlayerData.PrepareTeleport(player: Player): boolean
	local e = entries[player]
	if not e then
		return true
	end
	local t0 = os.clock()
	while entries[player] == e and e.Mode == "Loading" and os.clock() - t0 < LOAD_WAIT do
		task.wait(0.2)
	end
	local m = e.Mode
	if m == "Memory" then
		memory[e.UserId] = deepCopy(e.Profile)
		e.Dirty = false
		return true
	elseif m == "Cloud" then
		return finalSave(e)
	elseif m == "Released" then
		return not e.FinalPending
	elseif m == "Error" then
		return lastChance(e)
	end
	return m == "Lost" or m == "ReadOnly"
end

-- (B, 2026-11-27, save data v2) the teleport failed and the player stays: the save is claimed again (a release still
-- being retried is cancelled). This server's copy is kept when nobody wrote the save since; otherwise the stored one is
-- loaded with the pending changes merged and the OnLoaded listeners run again. Yields up to LOAD_WAIT s; true = Cloud
-- again (false: still claiming in the background, or not possible).
function PlayerData.ResumeAfterFailedTeleport(player: Player): boolean
	local e = entries[player]
	if not e or e.Closed or not player.Parent then
		return false
	end
	if writable(e.Mode) then
		return true
	end
	if e.Mode ~= "Released" then
		return false
	end
	e.FinalPending = false
	e.FinalGen += 1
	finals[e] = nil
	while e.Saving or e.Claiming do
		task.wait(0.1)
	end
	if e.Mode ~= "Released" then
		return writable(e.Mode)
	end
	e.KeepMemory = true
	e.Claiming = true
	setMode(e, "Loading")
	local done = false
	task.spawn(function()
		local res, raw = acquire(e)
		e.Claiming = false
		settle(e, res, raw)
		done = true
	end)
	local t1 = os.clock()
	while not done and os.clock() - t1 < LOAD_WAIT do
		task.wait(0.1)
	end
	return writable(e.Mode)
end

-- ===== state =====
-- the profile in memory (defaults while Loading / Error, never saved then); nil for an unknown player
function PlayerData.Get(player: Player): Profile?
	local e = entries[player]
	return if e then e.Profile else nil
end

-- Loading | Cloud | Memory | Error | ReadOnly | Lost | Released
function PlayerData.Mode(player: Player): string
	local e = entries[player]
	return if e then e.Mode else "Loading"
end

-- purchases need data that is saved (Cloud) or a Studio test (Memory)
function PlayerData.CanSpend(player: Player): boolean
	return writable(PlayerData.Mode(player))
end
PlayerData.IsLoaded = PlayerData.CanSpend

-- waits while the save is loading (at most timeout s, default PURCHASE_WAIT); returns the mode
function PlayerData.WaitForLoad(player: Player, timeout: number?): string
	local stop = os.clock() + (timeout or PURCHASE_WAIT)
	while player.Parent and os.clock() < stop do
		local e = entries[player]
		if e and e.Mode ~= "Loading" then
			return e.Mode
		end
		task.wait(0.25)
	end
	return PlayerData.Mode(player)
end

function PlayerData.MarkDirty(player: Player)
	local e = entries[player]
	if e then
		e.Dirty = true
	end
end

-- boost time and the other shop fields are written by Systems/ShopPerks; it marks the profile dirty
function PlayerData.Touch(player: Player)
	local e = entries[player]
	if e and writable(e.Mode) then
		e.Dirty = true
	end
end

-- called with every loaded profile: once the load ends (Cloud, Memory, Error, ReadOnly) and again when a later load
-- replaces it (Error -> Cloud, a resumed teleport that found newer data)
function PlayerData.OnLoaded(listener: (Player, Profile, string) -> ())
	table.insert(loadedListeners, listener)
	for player, e in entries do
		if e.Mode ~= "Loading" then
			task.spawn(listener, player, e.Profile, e.Mode)
		end
	end
end

-- ===== gems =====
-- LoopState.OnGemsChanged's listener (TalentService). delta (B, 2026-11-27, save data v2): the change, applied to the
-- profile (the owner of the saved gems); while the save is not ours it is kept as a pending delta and added when it
-- loads. bought = paid with Robux. delta nil: LoopState.SetGems synced to the profile's count (a different count is
-- ignored; only Studio's test-gems floor may raise it, in the Studio store).
function PlayerData.SetGems(player: Player, gems: number, delta: number?, bought: boolean?)
	local e = entries[player]
	if not e then
		return
	end
	local p = e.Profile
	if delta ~= nil then
		if not finite(delta) then
			return
		end
		local d = math.floor(delta)
		if d == 0 then
			return
		end
		local m = e.Mode
		local pend = pendingMode(m)
		if p.Gems + d < 0 and writable(m) then
			-- (B, 2026-11-27, review fix) a spend bigger than the saved gems: noted, and LoopState shows the save's count
			addAudit(p, "refused", string.format("spend of %d with %d saved gems", -d, p.Gems))
			syncGems(e)
		end
		p.Gems = math.clamp(p.Gems + d, 0, MAX_GEMS - 1)
		if d < 0 then
			e.SpentSinceWrite += -d
			if pend then
				e.Pending.Spent += -d
			end
		elseif bought == true then
			if not granting[player] then
				boughtGems[player] = (boughtGems[player] or 0) + d -- a gift paid with Robux (the STARTER PACK)
			end
		elseif not granting[player] then
			e.Earned += d
			statAdd(p, "GemsEarned", d)
			if pend then
				e.Pending.Stats.GemsEarned = (e.Pending.Stats.GemsEarned or 0) + d
			end
		end
		if writable(m) then
			e.Dirty = true
		elseif pend then
			e.Pending.Gems += d
		end
		return
	end
	if not writable(e.Mode) or not finite(gems) then
		return
	end
	local g = math.clamp(math.floor(gems), 0, MAX_GEMS - 1)
	if g == p.Gems then
		return
	end
	if IS_STUDIO and g > p.Gems and (USING_STUDIO_STORE or e.Mode == "Memory") then
		p.Gems = g -- LoopState's STUDIO_START_GEMS floor: Studio test saves only
		e.Dirty = true
		return
	end
	warn(string.format("[PlayerData] %s: a gem count of %d from LoopState was ignored (the save has %d)", player.Name, g, p.Gems))
end

-- gems Robux products gave this player in this server (Agent A, 2026-11-22): CrewStats leaves them out of the earned gems
function PlayerData.BoughtGems(player: Player): number
	return boughtGems[player] or 0
end

-- (B, 2026-11-27, save data v2) gems earned in play in this server since the join (not bought, after multipliers)
function PlayerData.EarnedGems(player: Player): number
	local e = entries[player]
	return if e then e.Earned else 0
end

-- ===== Robux =====
-- A Robux product (B, 2026-11-21): apply(profile) once per PurchaseId, recorded with it and saved at once, in ONE write.
-- True = granted and saved (PurchaseGranted); false = try again later (NotProcessedYet). A receipt seen before is only
-- saved again. (B, 2026-11-27, save data v2) waits up to PURCHASE_WAIT s while the save is loading; logEntry (optional,
-- the receipt itself works too) = { Key, ProductId, Robux (or CurrencySpent), Where, Grant = { Tokens = n, ... } }: the
-- PurchaseLog entry, written in the same write; Gems, BoostSeconds and Credit given are measured by themselves.
-- Inside apply, PlayerData.AddTokenCredit(profile, n) keeps paid tokens for the next heist.
function PlayerData.GrantPurchase(player: Player, purchaseId: string, apply: (Profile) -> (), logEntry: { [string]: any }?): boolean
	local e = entries[player]
	if e and e.Mode == "Loading" then
		PlayerData.WaitForLoad(player, PURCHASE_WAIT)
		e = entries[player]
	end
	if not e or not writable(e.Mode) then
		return false
	end
	if type(purchaseId) ~= "string" or #purchaseId == 0 or #purchaseId > 64 then
		warn("[PlayerData] GrantPurchase: a PurchaseId that cannot be stored: " .. tostring(purchaseId))
		return false
	end
	local p = e.Profile
	if not p.Purchases[purchaseId] then
		local gems0, boost0, credit0 = p.Gems, p.BoostSeconds, p.TokenCredit
		local canes0 = p.CanesPaid -- (B, 2026-12-20) CHRISTMAS CRATES
		inPurchase[p] = true
		granting[player] = true
		local ok, err = pcall(apply, p)
		inPurchase[p] = nil
		granting[player] = nil
		if not ok then
			warn("[PlayerData] the grant of " .. purchaseId .. " stopped: " .. tostring(err))
			addAudit(p, "refused", "grant error " .. purchaseId)
			e.Dirty = true
			return false
		end
		local got = p.Gems - gems0
		if got > 0 then
			boughtGems[player] = (boughtGems[player] or 0) + got -- (A, 2026-11-22) not "earned" for CrewStats
		end
		p.Purchases[purchaseId] = true
		table.insert(p.PurchaseOrder, purchaseId)
		while #p.PurchaseOrder > MAX_PURCHASES do
			p.Purchases[table.remove(p.PurchaseOrder, 1) :: string] = nil
		end
		-- (B, 2026-11-27, save data v2) the PurchaseLog entry: what was bought, when, for how much, what it gave
		local le: { [string]: any } = if type(logEntry) == "table" then logEntry else {}
		local grant = cleanGrant(le.Grant)
		if got ~= 0 and grant.Gems == nil then
			grant.Gems = got
		end
		if p.BoostSeconds ~= boost0 and grant.BoostSeconds == nil then
			grant.BoostSeconds = p.BoostSeconds - boost0
		end
		if p.TokenCredit ~= credit0 and grant.Credit == nil then
			grant.Credit = p.TokenCredit - credit0
		end
		if p.CanesPaid ~= canes0 and grant.Canes == nil then
			grant.Canes = p.CanesPaid - canes0 -- (B, 2026-12-20)
		end
		local entry = cleanLogEntry({
			Id = purchaseId, Key = le.Key, ProductId = le.ProductId, Robux = le.Robux or le.CurrencySpent, At = os.time(),
			Where = le.Where, Grant = grant,
		})
		if entry then
			table.insert(p.PurchaseLog, entry)
			while #p.PurchaseLog > MAX_LOG do
				table.remove(p.PurchaseLog, 1)
			end
		end
		e.Dirty = true
		if p.CanesPaid ~= canes0 then
			publishXmas(e) -- (B, 2026-12-20) CHRISTMAS CRATES: XmasCanesPaid
		end
	end
	return PlayerData.SaveNow(player)
end

-- (B, 2026-11-27, save data v2) paid tokens kept for the next heist: only inside GrantPurchase's apply (the credit is
-- written with the receipt). False when refused.
function PlayerData.AddTokenCredit(p: Profile, n: number): boolean
	if type(p) ~= "table" or not inPurchase[p] or not finite(n) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 1e10 then
		return false
	end
	p.TokenCredit = math.min((p.TokenCredit or 0) + k, MAX_GEMS - 1)
	return true
end

-- the token credit, taken (set to 0, saved soon) to pay it into the heist that starts; 0 when none or not loaded
function PlayerData.TakeTokenCredit(player: Player): number
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return 0
	end
	local n = e.Profile.TokenCredit or 0
	if n <= 0 then
		return 0
	end
	e.Profile.TokenCredit = 0
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return n
end

function PlayerData.GetTokenCredit(player: Player): number
	local e = entries[player]
	return if e and not (e.Mode == "Loading" and not e.KeepMemory) then e.Profile.TokenCredit or 0 else 0
end

-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive) paid REVIVEs not used yet: added only inside GrantPurchase's
-- apply, so a revive is written with its receipt. False when refused.
function PlayerData.AddReviveCredit(p: Profile, n: number): boolean
	if type(p) ~= "table" or not inPurchase[p] or not finite(n) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 100 then
		return false
	end
	p.ReviveCredit = math.min((p.ReviveCredit or 0) + k, 1000)
	return true
end

-- one saved revive taken (saved soon) as it gets the player up; false when none or the save is not this server's
function PlayerData.TakeReviveCredit(player: Player): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or (e.Profile.ReviveCredit or 0) <= 0 then
		return false
	end
	e.Profile.ReviveCredit -= 1
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- saved revives this player can use now (0 while the save is not this server's)
function PlayerData.GetReviveCredit(player: Player): number
	local e = entries[player]
	return if e and writable(e.Mode) then e.Profile.ReviveCredit or 0 else 0
end

-- (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) paid MAX TOOLs not started yet: added only inside
-- GrantPurchase's apply, so a MAX TOOL is written with its receipt. False when refused.
function PlayerData.AddMaxToolCredit(p: Profile, n: number): boolean
	if type(p) ~= "table" or not inPurchase[p] or not finite(n) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 100 then
		return false
	end
	p.MaxToolCredit = math.min((p.MaxToolCredit or 0) + k, 1000)
	return true
end

-- one saved MAX TOOL taken (saved soon) as it starts; false when none or the save is not this server's
function PlayerData.TakeMaxToolCredit(player: Player): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or (e.Profile.MaxToolCredit or 0) <= 0 then
		return false
	end
	e.Profile.MaxToolCredit -= 1
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- saved MAX TOOLs this player can start now (0 while the save is not this server's)
function PlayerData.GetMaxToolCredit(player: Player): number
	local e = entries[player]
	return if e and writable(e.Mode) then e.Profile.MaxToolCredit or 0 else 0
end

-- (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot) paid PIGGY POPs not thrown yet: added only inside
-- GrantPurchase's apply, so a PIGGY POP is written with its receipt. False when refused.
function PlayerData.AddPiggyCredit(p: Profile, n: number): boolean
	if type(p) ~= "table" or not inPurchase[p] or not finite(n) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 100 then
		return false
	end
	p.PiggyCredit = math.min((p.PiggyCredit or 0) + k, 1000)
	return true
end

-- one saved PIGGY POP spent (saved soon) as its burst takes; false when none or the save is not this server's
function PlayerData.TakePiggyCredit(player: Player): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or (e.Profile.PiggyCredit or 0) <= 0 then
		return false
	end
	e.Profile.PiggyCredit -= 1
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- saved PIGGY POPs this player can throw now (0 while the save is not this server's)
function PlayerData.GetPiggyCredit(player: Player): number
	local e = entries[player]
	return if e and writable(e.Mode) then e.Profile.PiggyCredit or 0 else 0
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user 2026-12-18: Robux INSTANT buys at the rack, "this match only")
-- RACK V2: paid INSTANT tools not given yet, per tool id: added only inside GrantPurchase's apply, so a credit is written
-- with its receipt. False when refused (or RackV2 off).
function PlayerData.AddMatchToolCredit(p: Profile, toolId: string, n: number): boolean
	if not RACK_V2 or type(p) ~= "table" or not inPurchase[p] or not finite(n) or not classIdOk(toolId) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 100 then
		return false
	end
	local t = p.MatchToolCredit or {}
	t[toolId] = math.min((t[toolId] or 0) + k, 1000)
	p.MatchToolCredit = t
	return true
end

-- one INSTANT credit of this tool taken (saved soon; Systems/MatchToolShop saves at once) as the tool is given; false when
-- none or the save is not this server's
function PlayerData.TakeMatchToolCredit(player: Player, toolId: string): boolean
	local e = entries[player]
	local t = if e and RACK_V2 then e.Profile.MatchToolCredit else nil
	if not e or not t or not writable(e.Mode) or (t[toolId] or 0) <= 0 then
		return false
	end
	local left = (t[toolId] or 0) - 1
	t[toolId] = if left > 0 then left else nil
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- INSTANT credits of this tool (0 while the save is not this server's, or RackV2 off)
function PlayerData.GetMatchToolCredit(player: Player, toolId: string): number
	local e = entries[player]
	local t = if e and RACK_V2 and writable(e.Mode) then e.Profile.MatchToolCredit else nil
	return if t then t[toolId] or 0 else 0
end

-- the tool ids with an INSTANT credit, sorted (empty while the save is not this server's, or RackV2 off)
function PlayerData.MatchToolCredits(player: Player): { string }
	local e = entries[player]
	local t = if e and RACK_V2 and writable(e.Mode) then e.Profile.MatchToolCredit else nil
	local ids: { string } = {}
	for id, n in t or {} do
		if n > 0 then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

-- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit; user: "nello starter pack aggiungi che SOLO PER UNA PARTITA, sara
-- disponibile startare con lucky dice e con gym duffel") the STARTER PACK's one-heist start kit: added only inside
-- GrantPurchase's apply (written with the gift); at = the os.time() of the purchase (only a heist started after it
-- counts). False when refused.
function PlayerData.AddStarterKit(p: Profile, at: number): boolean
	if type(p) ~= "table" or not inPurchase[p] or not finite(at) then
		return false
	end
	p.StarterKit = math.min((p.StarterKit or 0) + 1, 10)
	p.StarterKitAt = math.clamp(math.floor(at), 0, 4e9)
	return true
end

-- start kits waiting and the os.time() of the purchase; 0, 0 while the save is not this server's
function PlayerData.GetStarterKit(player: Player): (number, number)
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return 0, 0
	end
	return e.Profile.StarterKit or 0, e.Profile.StarterKitAt or 0
end

-- one start kit taken as the heist starts (the caller saves at once); false when none or the save is not this server's
function PlayerData.TakeStarterKit(player: Player): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or (e.Profile.StarterKit or 0) <= 0 then
		return false
	end
	e.Profile.StarterKit -= 1
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- ===== (B, 2026-11-28, record B-2026-11-28-spin-wheel) the lobby's LUCKY WHEEL =====
-- bought spins: only inside GrantPurchase's apply, so they are written with the receipt. False when refused.
function PlayerData.AddWheelSpins(p: Profile, n: number): boolean
	if type(p) ~= "table" or not inPurchase[p] or not finite(n) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 1000 then
		return false
	end
	p.Wheel.Spins = math.min(p.Wheel.Spins + k, 1e6)
	return true
end

-- bought spins left, the os.time() of the next hourly free spin, free spins left; nil while the save is not this server's
function PlayerData.WheelState(player: Player): (number?, number?, number?)
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return nil, nil, nil
	end
	local w = e.Profile.Wheel
	return w.Spins, w.NextFree, w.Free
end

-- one spin: the hourly free one when it is due (the next one is due freeEvery s later), else a free spin won earlier,
-- else a bought one, only when allowPaid (PolicyService lets this player use paid random items). The reward's
-- saved part (TokenCredit, BoostSeconds, an extra spin, a gear item) is applied in the same change, so the used spin and
-- what it gave are always written together; gems go through LoopState (the caller, right after).
-- reward = { Kind = "Gems" | "Tokens" | "Boost" (Amount in seconds) | "Spin" | "Gear", Amount = number, Gear = id? }.
-- Returns "Free" | "Extra" | "Bought", or nil (no spin due, not loaded, or a reward it cannot give).
function PlayerData.WheelSpin(player: Player, freeEvery: number, reward: { [string]: any }, allowPaid: boolean?): string?
	local e = entries[player]
	if not e or not writable(e.Mode) or type(reward) ~= "table" or not finite(freeEvery) then
		return nil
	end
	local p = e.Profile
	local w = p.Wheel
	local now = os.time()
	local source: string? = if now >= w.NextFree then "Free" elseif w.Free > 0 then "Extra" elseif allowPaid == true and w.Spins > 0 then "Bought" else nil
	if not source then
		return nil
	end
	local n = if finite(reward.Amount) then math.floor(reward.Amount) else 0
	if reward.Kind == "Tokens" then
		if n <= 0 then
			return nil
		end
		p.TokenCredit = math.min((p.TokenCredit or 0) + n, MAX_GEMS - 1) -- paid into the next heist (ShopPerks)
	elseif reward.Kind == "Boost" then
		if n <= 0 then
			return nil
		end
		p.BoostSeconds = math.min((p.BoostSeconds or 0) + n, PlayerData.BoostCap)
	elseif reward.Kind == "Spin" then
		w.Free = math.min(w.Free + math.max(n, 1), 1e6) -- a won spin is a free spin, never a bought one
	elseif reward.Kind == "Gear" then
		if type(reward.Gear) ~= "string" or not knownGear(reward.Gear) then
			return nil
		end
		p.Gear[reward.Gear] = true
	elseif reward.Kind ~= "Gems" then
		return nil
	end
	if source == "Free" then
		w.NextFree = now + math.max(60, math.floor(freeEvery))
	elseif source == "Extra" then
		w.Free -= 1
	else
		w.Spins -= 1
	end
	w.Total = math.min(w.Total + 1, 1e9)
	e.Dirty = true
	return source
end

-- ===== (B, 2026-11-28, record B-2026-11-28-daily-rewards) the 7-day daily reward =====
-- the day the next claim gives (1..days) and whether it can be claimed today (UTC days). One missed day is forgiven;
-- two or more start the streak again at Day 1; after the last day it starts again at Day 1.
local function dailyNext(d: DailyReward, today: number, days: number): (number, boolean)
	if d.LastDay == today then
		return d.Streak % days + 1, false
	end
	if d.LastDay > 0 and d.Streak > 0 and today - d.LastDay <= 2 then
		return d.Streak % days + 1, true
	end
	return 1, true
end

-- (next day 1..days, claimable now); nil while the save is not this server's
function PlayerData.DailyState(player: Player, days: number): (number?, boolean?)
	local e = entries[player]
	if not e or not writable(e.Mode) or not finite(days) or days < 1 then
		return nil, nil
	end
	return dailyNext(e.Profile.DailyReward, os.time() // 86400, math.floor(days))
end

-- claims today's reward. rewards[day] = { Gems?, Tokens?, BoostMinutes?, Spins? }: the saved part (TokenCredit, 2x
-- BoostSeconds, Lucky Wheel spins) is applied in the same change as the claim; gems go through LoopState (the caller,
-- right after). Returns the day claimed and its reward, or nil (already claimed today, or not loaded).
function PlayerData.ClaimDaily(player: Player, rewards: { { [string]: number } }): (number?, { [string]: number }?)
	local e = entries[player]
	if not e or not writable(e.Mode) or type(rewards) ~= "table" or #rewards == 0 then
		return nil, nil
	end
	local p = e.Profile
	local d = p.DailyReward
	local today = os.time() // 86400
	local day, ready = dailyNext(d, today, #rewards)
	local r = rewards[day]
	if not ready or type(r) ~= "table" then
		return nil, nil
	end
	if finite(r.Tokens) and r.Tokens > 0 then
		p.TokenCredit = math.min((p.TokenCredit or 0) + math.floor(r.Tokens), MAX_GEMS - 1) -- paid into the next heist
	end
	if finite(r.BoostMinutes) and r.BoostMinutes > 0 then
		p.BoostSeconds = math.min((p.BoostSeconds or 0) + math.floor(r.BoostMinutes) * 60, PlayerData.BoostCap)
	end
	if finite(r.Spins) and r.Spins > 0 then
		p.Wheel.Free = math.min(p.Wheel.Free + math.floor(r.Spins), 1e6) -- daily spins are free spins
	end
	d.Streak = day
	d.LastDay = today
	d.Total = math.min(d.Total + 1, 1e7)
	e.Dirty = true
	return day, r
end

-- a copy of the purchase log (support)
function PlayerData.GetPurchaseLog(player: Player): { LogEntry }
	local e = entries[player]
	return if e then deepCopy(e.Profile.PurchaseLog) else {}
end

-- ===== progress =====
-- the tutorial version this account finished (Agent A, 2026-11-18): kept and saved soon
function PlayerData.SetTutorial(player: Player, version: number): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or not finite(version) then
		return false
	end
	local v = math.clamp(math.floor(version), 0, 1000)
	if e.Profile.Tutorial == v then
		return false
	end
	e.Profile.Tutorial = v
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- the daily first-win bonus (Agent A, 2026-11-22): the UTC day number of the last one (0 = never; -1 = not known yet:
-- loading, or a save that is not ours to write)
function PlayerData.DailyWinDay(player: Player): number
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return -1
	end
	return e.Profile.DailyWin or 0
end

-- kept and saved soon
function PlayerData.SetDailyWin(player: Player, day: number): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or not finite(day) then
		return false
	end
	e.Profile.DailyWin = math.clamp(math.floor(day), 0, 10000000)
	e.Dirty = true
	PlayerData.SaveSoon(player)
	return true
end

-- a Black Market item unlocked for good (Agent B, 2026-11-20): kept here; the caller (GearSystem) saves at once
function PlayerData.AddGear(player: Player, id: string): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or not knownGear(id) then
		return false
	end
	e.Profile.Gear[id] = true
	e.Dirty = true
	return true
end

function PlayerData.HasGear(player: Player, id: string): boolean
	local e = entries[player]
	return e ~= nil and not (e.Mode == "Loading" and not e.KeepMemory) and e.Profile.Gear[id] == true
end

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; user 2026-12-18: "ROYAL VAULT owners get the 1,250 gems back") RACK V2:
-- the ROYAL VAULT left the Black Market (no more bags; Shared/GearConfig.Retired). An owner gets `gems` back ONCE: the
-- gems and the flag RoyalVaultRefund change together in this step (no yield), so they go out in the same write (the
-- caller saves at once). The gems are granted: not earned (no GemsEarned, no CrewStats), not bought (no BoughtGems, no
-- PurchaseLog), never doubled; an Audit entry says why. Gear keeps RoyalVault. Returns the gems given (0: RackV2 off, not
-- an owner, refunded already, or the save is not this server's).
function PlayerData.RefundRoyalVault(player: Player, gems: number): number
	local e = entries[player]
	if not RACK_V2 or not e or not writable(e.Mode) or not finite(gems) then
		return 0
	end
	local p = e.Profile
	if p.RoyalVaultRefund == true or p.Gear.RoyalVault ~= true then
		return 0
	end
	local g = math.clamp(math.floor(gems), 0, 1e6)
	if g <= 0 then
		return 0
	end
	p.Gems = math.clamp(p.Gems + g, 0, MAX_GEMS - 1)
	p.RoyalVaultRefund = true
	addAudit(p, "refund", string.format("the Royal Vault left the Black Market: +%d gems", g))
	e.Dirty = true
	syncGems(e) -- LoopState shows the new count (a sync: its listeners get no delta, so nothing counts it earned or bought)
	return g
end

-- difficulties cleared on a map (Agent B, 2026-11-20): 0 while loading or unknown (a resume after a failed teleport
-- keeps this server's copy, so it is read then: review fix 2026-11-27)
function PlayerData.GetCleared(player: Player, mapId: string): number
	local e = entries[player]
	return if e and not (e.Mode == "Loading" and not e.KeepMemory) then e.Profile.Cleared[mapId] or 0 else 0
end

-- kept here; the caller (DifficultySystem) saves soon. (B, 2026-11-27, save data v2) while the save is not ours, kept as
-- pending and merged (the higher count) when it loads
function PlayerData.SetCleared(player: Player, mapId: string, n: number): boolean
	local e = entries[player]
	if not e or not knownMap(mapId) or not finite(n) then
		return false
	end
	local v = math.clamp(math.floor(n), 0, #DifficultyConfig.Difficulties)
	if v <= (e.Profile.Cleared[mapId] or 0) then
		return false -- (B, 2026-11-27, review fix) an unlock is never lowered
	end
	return change(e, function(p)
		p.Cleared[mapId] = math.max(p.Cleared[mapId] or 0, v)
		return true
	end, function(pend)
		pend.Cleared[mapId] = math.max(pend.Cleared[mapId] or 0, v)
	end)
end

-- ===== settings, stats, seen flags, the last pad, audit (B, 2026-11-27, save data v2) =====
PlayerData.DeviceClasses = DEVICE_CLASSES

function PlayerData.SettingsDefaults(): Settings
	return defaultSettings()
end

-- a copy of the saved settings (the defaults until loaded)
function PlayerData.GetSettings(player: Player): Settings
	local e = entries[player]
	return if e then deepCopy(e.Profile.Settings) else defaultSettings()
end

-- partial = any of MasterVolume / MusicVolume / EffectsVolume (0..10), ReduceEffects / SkipIntro (booleans), Graphics =
-- { Phone?, PC?, Console? } (1..3); wrong keys or types are left out. Marks the profile dirty (the autosave writes it).
-- Refused while Loading (a change sent before the saved settings reached the client would overwrite them).
function PlayerData.SetSettings(player: Player, partial: { [string]: any }): boolean
	local e = entries[player]
	if not e or e.Mode == "Loading" then
		return false
	end
	local c = settingsCleanPartial(partial)
	if not c then
		return false
	end
	return change(e, function(p)
		settingsApply(p.Settings, c)
		return true
	end, function(pend)
		pend.Settings = overlay(pend.Settings, c)
	end)
end

-- key: HeistsPlayed | HeistsWon | TotalTokensBurned | Eliminations | Revives | "WinsByDifficulty.<difficulty id>";
-- n: a whole number 1..1e12. GemsEarned is counted here by itself (every gem earned in play), so it is refused.
function PlayerData.AddStat(player: Player, key: string, n: number): boolean
	local e = entries[player]
	if not e or type(key) ~= "string" or key == "GemsEarned" or not finite(n) then
		return false
	end
	local k = math.floor(n)
	if k <= 0 or k > 1e12 then
		return false
	end
	return change(e, function(p)
		return statAdd(p, key, k)
	end, function(pend)
		pend.Stats[key] = (pend.Stats[key] or 0) + k
	end)
end

-- key: "BestTimeByDifficulty.<difficulty id>" or "BestTimeByDifficulty.<map>_<difficulty>"; value: seconds (0..1e7,
-- kept to 0.01 s); lowerIsBetter defaults to true. True when it is the new best.
function PlayerData.SetBest(player: Player, key: string, value: number, lowerIsBetter: boolean?): boolean
	local e = entries[player]
	if not e or type(key) ~= "string" or not finite(value) or value <= 0 or value > 1e7 then
		return false
	end
	local v = math.floor(value * 100 + 0.5) / 100
	local lower = lowerIsBetter ~= false
	return change(e, function(p)
		return statBest(p, key, v, lower)
	end, function(pend)
		local b = pend.Best[key]
		if not b or (lower and v < b.V) or (not lower and v > b.V) then
			pend.Best[key] = { V = v, Lower = lower }
		end
	end)
end

-- a copy of the career stats
function PlayerData.GetStats(player: Player): Stats
	local e = entries[player]
	return if e then deepCopy(e.Profile.Stats) else defaultStats()
end

-- one-time hints and popups already shown (flag ids: letters, digits, _ - ., up to 32 characters; at most MAX_SEEN)
function PlayerData.IsSeen(player: Player, flag: string): boolean
	local e = entries[player]
	return e ~= nil and type(flag) == "string" and e.Profile.Seen[flag] == true
end

function PlayerData.MarkSeen(player: Player, flag: string): boolean
	local e = entries[player]
	if not e or not seenIdOk(flag) then
		return false
	end
	if e.Profile.Seen[flag] then
		return true
	end
	return change(e, function(p)
		return seenMark(p, flag)
	end, function(pend)
		pend.Seen[flag] = true
	end)
end

-- the last PLAN THE HEIST choice; the difficulty never past what the player has unlocked on that map now (the same rule
-- as DifficultySystem.Allowed). nil when none or still loading.
function PlayerData.GetLastPad(player: Player): Pad?
	local e = entries[player]
	if not e or (e.Mode == "Loading" and not e.KeepMemory) then
		return nil
	end
	local pad = e.Profile.LastPad
	if not pad then
		return nil
	end
	local d = DifficultyConfig.ById[pad.Difficulty]
	local top = DifficultyConfig.TopUnlocked(e.Profile.Cleared[pad.Map] or 0)
	local index = math.clamp(math.min(if d then d.Index else 1, if finite(top) then top else 1), 1, #DifficultyConfig.Difficulties)
	return { Map = pad.Map, Difficulty = DifficultyConfig.Difficulties[index].Id, Size = pad.Size }
end

-- map: a DifficultyConfig map id; difficulty: a DifficultyConfig difficulty id ("Hard"); size: the crew size 1..4
function PlayerData.SetLastPad(player: Player, map: string, difficulty: string, size: number): boolean
	local e = entries[player]
	local pad = padOf(map, difficulty, size)
	if not e or not pad then
		return false
	end
	local set = pad :: Pad
	return change(e, function(p)
		p.LastPad = table.clone(set)
		return true
	end, function(pend)
		pend.Pad = table.clone(set)
	end)
end

-- an Audit entry (migrations, refunds, support): what (<= 24 characters), why (<= 120); only when the save is ours
function PlayerData.AddAudit(player: Player, what: string, why: string): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or type(what) ~= "string" or #what == 0 then
		return false
	end
	addAudit(e.Profile, what, if type(why) == "string" then why else "")
	e.Dirty = true
	return true
end

-- ===== (B, 2026-12-15, record B-2026-12-15-classes) the CLASSES =====
-- Read the class fields with PlayerData.Get (never change them there). ApplyClass(player, fn) is the one way to change
-- them: fn gets a copy of the 7 fields (ClassData) and returns true when it changed it; only then the copy, cleaned like a
-- save (cleanClass), replaces the profile's fields, so an error inside fn changes nothing. It runs in the caller's step
-- (right after the gem spend, as TalentSystem buys a talent): fn must not yield, and nothing here yields. Only while the
-- save is this server's (Cloud / Memory: CanSpend); it marks the profile dirty and the caller saves (SaveNow, or
-- Systems/ClassSystem's coalesced saves). False = refused, fn failed, or nothing changed.
function PlayerData.ApplyClass(player: Player, fn: (ClassData) -> boolean): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) or type(fn) ~= "function" then
		return false
	end
	local p = e.Profile
	local draft: ClassData = {
		ClassSlots = table.clone(p.ClassSlots), ClassSlot = p.ClassSlot, ClassPity = table.clone(p.ClassPity),
		ClassFree = table.clone(p.ClassFree), ClassStats = table.clone(p.ClassStats), ClassSeen = table.clone(p.ClassSeen),
		ClassLog = deepCopy(p.ClassLog),
	}
	local ok, changed = pcall(fn, draft)
	if not ok then
		warn("[PlayerData] ApplyClass stopped, nothing changed: " .. tostring(changed))
		return false
	end
	if changed ~= true then
		return false
	end
	cleanClass(draft, p)
	e.Dirty = true
	return true
end

-- ===== (B, 2026-12-17, record B-2026-12-17-xmas-m1-foundations, XU-07 / XU-08) CHRISTMAS =====
-- pays n crate coins once per key (key = "<match>:<userId>:<kind>", Systems/XmasRewards). Returns "ok" | "dup" (this key
-- was paid already) | "pending" (the save is loading, failed or travelling: kept, merged when it is ours, unless the loaded
-- save holds the key) | "notloaded" (no entry, or another session or a newer game owns the save) | "bad". Never yields; the
-- caller saves (SaveNow / SaveSoon).
function PlayerData.AddXmasCoins(player: Player, n: number, key: string): string
	local e = entries[player]
	if not e then
		return "notloaded"
	end
	if not finite(n) or n ~= math.floor(n) or n < 1 or n > XMAS_MAX_AWARD or type(key) ~= "string" or #key == 0 or #key > 64 then
		return "bad"
	end
	local m = e.Mode
	local function apply()
		local x = e.Profile.Xmas
		x.Coins = math.min(XMAS_MAX_COINS, x.Coins + n)
		x.Earned = math.min(1e15, x.Earned + n)
		table.insert(x.Paid, key)
		while #x.Paid > MAX_XMAS_PAID do
			table.remove(x.Paid, 1)
		end
	end
	if writable(m) then
		if table.find(e.Profile.Xmas.Paid, key) then
			return "dup"
		end
		apply()
		e.Dirty = true
		publishXmas(e)
		return "ok"
	elseif pendingMode(m) then
		if e.Pending.Xmas[key] ~= nil or table.find(e.Profile.Xmas.Paid, key) then
			return "dup"
		end
		-- in memory too (like change() and the gem deltas): a resume that keeps memory (adopt's keep branch) or a release
		-- write retried in the background then still holds it; a load of the stored save replays the pending entry
		-- instead, unless that save has the key already (replay)
		apply()
		e.Pending.Xmas[key] = n
		publishXmas(e)
		return "pending"
	end
	return "notloaded"
end

-- a copy of the Christmas data, or nil while the save is not this server's to write (read-only for the caller)
function PlayerData.GetXmas(player: Player): XmasData?
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return nil
	end
	return deepCopy(e.Profile.Xmas)
end

-- ===== (B, 2026-12-20, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q2 / Q3 / Q9) CHRISTMAS CRATES =====
-- copies of the Christmas data and the owned skins, and the paid canes; nil, 0, nil while the save is not this server's to
-- write (read-only for the caller)
function PlayerData.GetCrates(player: Player): (XmasData?, number, { [string]: boolean }?)
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return nil, 0, nil
	end
	local p = e.Profile
	return deepCopy(p.Xmas), p.CanesPaid, table.clone(p.Skins)
end

-- paid canes from a Robux cane pack: only inside GrantPurchase's apply (written with the receipt), whole numbers
-- 1..XMAS_MAX_AWARD. False when refused: outside a grant, a bad count, past the cap, or UPDATE 1 off (CanesPaid is then
-- not written, so the receipt must stay NotProcessedYet: Systems/ShopPerks errors on false).
function PlayerData.AddPaidCanes(p: Profile, n: number): boolean
	if not UPDATE1 or type(p) ~= "table" or not inPurchase[p] or not finite(n) or n ~= math.floor(n) or n < 1 or n > XMAS_MAX_AWARD then
		return false
	end
	local cur = if finite(p.CanesPaid) then p.CanesPaid else 0
	if cur + n > XMAS_MAX_COINS then
		return false
	end
	p.CanesPaid = cur + n
	return true
end

export type XmasDraft = {
	Xmas: XmasData, CanesPaid: number, Skins: { [string]: boolean }, SkinOn: { [string]: string }, GemsAdd: number,
}
-- The one writer of the crate canes, pity, skins and daily ticket (Systems/XmasCrates, Systems/XmasTicket): fn edits a
-- draft (copies); returning true commits it, cleaned as at a load. An error inside fn, a count that cannot be saved or a
-- season change commits nothing. It runs in the caller's step: fn must not yield, and nothing here yields. Only while the
-- save is this server's (CanSpend) and with UPDATE 1. After the commit the drop counters rise by each bucket's net drop
-- (XmasSpentSinceWrite for Xmas.Coins, PaidSpentSinceWrite for CanesPaid), so the write keeps the spend, and
-- draft.GemsAdd (0..1e6) is given like RefundRoyalVault's (not earned, not bought, never doubled). The caller saves.
-- False = refused, fn failed, or nothing changed.
function PlayerData.ApplyXmas(player: Player, fn: (XmasDraft) -> boolean): boolean
	local e = entries[player]
	if not UPDATE1 or not e or not writable(e.Mode) or e.Releasing or type(fn) ~= "function" then
		return false -- (review fix) also while finalSave's release write is in flight (a teleport or a leave)
	end
	local p = e.Profile
	local x0 = p.Xmas
	local draft: XmasDraft = {
		Xmas = deepCopy(x0), CanesPaid = p.CanesPaid, Skins = table.clone(p.Skins), SkinOn = table.clone(p.SkinOn), GemsAdd = 0,
	}
	local ok, changed = pcall(fn, draft)
	if not ok then
		warn("[PlayerData] ApplyXmas stopped, nothing changed: " .. tostring(changed))
		return false
	end
	if changed ~= true then
		return false
	end
	local function whole(v: any, hi: number): boolean
		return finite(v) and v >= 0 and v <= hi and v == math.floor(v)
	end
	local dx: any = draft.Xmas
	if type(dx) ~= "table" or dx.Season ~= x0.Season or not whole(dx.Coins, XMAS_MAX_COINS)
		or not whole(draft.CanesPaid, XMAS_MAX_COINS) or not whole(draft.GemsAdd, 1e6) then
		warn("[PlayerData] ApplyXmas: a draft that cannot be saved, nothing changed")
		return false
	end
	local coins0, paid0 = x0.Coins, p.CanesPaid
	cleanXmas(draft, p) -- replaces p.Xmas, p.Skins, p.SkinOn and p.CanesPaid with the draft's, cleaned
	e.XmasSpentSinceWrite += math.max(0, coins0 - p.Xmas.Coins)
	e.PaidSpentSinceWrite += math.max(0, paid0 - p.CanesPaid)
	if draft.GemsAdd > 0 then
		p.Gems = math.clamp(p.Gems + draft.GemsAdd, 0, MAX_GEMS - 1)
		syncGems(e) -- LoopState shows the new count (a sync: nothing counts it earned or bought)
	end
	e.Dirty = true
	publishXmas(e)
	return true
end

-- The 13 Jan step (contracts Q9; the caller passes XmasEconomy.Dates.CratesEnd and EarnedToGems.CanesPerGem): once the
-- crates closed, the earned canes become gems, floor(Coins / canesPerGem) (the remainder is dropped), and Season becomes
-- XMAS_SEASON_DONE: the marker, so the drop check skips that first change. Coins that come later (a payout kept pending)
-- go the same way at a later call. CanesPaid is never touched. Run after the load (pending payouts merged). Never yields.
-- Returns the gems given (0: nothing to do, too early, UPDATE 1 off, or the save is not this server's). The caller saves.
function PlayerData.ConvertXmas(player: Player, now: number, closesAt: number, canesPerGem: number): number
	local e = entries[player]
	if not UPDATE1 or not e or not writable(e.Mode) or not finite(now) or not finite(closesAt) or not finite(canesPerGem)
		or canesPerGem < 1 or now < closesAt then
		return 0
	end
	local p = e.Profile
	local x = p.Xmas
	if x.Season ~= XMAS_SEASON and x.Season ~= XMAS_SEASON_DONE then
		return 0 -- a season this code does not know: never touched
	end
	local coins = x.Coins
	if x.Season == XMAS_SEASON_DONE and coins <= 0 then
		return 0
	end
	local g = math.clamp(math.floor(coins / math.floor(canesPerGem)), 0, 1e7)
	e.XmasSpentSinceWrite += coins -- a later conversion stays in the same season: the write must keep that drop
	x.Season = XMAS_SEASON_DONE
	x.Coins = 0
	if coins > 0 then
		if g > 0 then
			p.Gems = math.clamp(p.Gems + g, 0, MAX_GEMS - 1)
			syncGems(e)
		end
		table.insert(x.Log, { At = os.time(), K = "conv", Id = "gems", C = "", P = 0, F = coins, R = g })
		while #x.Log > MAX_XMAS_LOG do
			table.remove(x.Log, 1)
		end
		addAudit(p, "xmas", string.format("the crates closed: %d canes became %d gems", coins, g))
	end
	e.Dirty = true
	publishXmas(e)
	return g
end

PlayerData.StoreName = STORE_NAME
PlayerData.UsingStudioStore = USING_STUDIO_STORE -- (B, 2026-11-27) Studio test shortcuts write only when true
PlayerData.Schema = SCHEMA
PlayerData.BoostCap = BOOST_CAP -- s: the shop refuses a boost prompt that would pass it

-- ===== (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) heist save slots =====
PlayerData.CLEAR_SAVE = CLEAR_SAVE
PlayerData.SaveSlots = SAVE_SLOTS

-- set once by Systems/HeistSave; see the comment above snapshot(e): the collector must not yield
function PlayerData.SetHeistCollector(fn: ((Player) -> (number?, any, string?))?)
	heistCollector = fn
end

-- the saves as loaded (read only: do not change the table); nil while the save is not this server's
function PlayerData.GetSaves(player: Player): any
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return nil
	end
	return e.Profile.Saves or { V = 1, Slots = {}, Done = {} }
end

-- a slot written now (save = a save table, or PlayerData.CLEAR_SAVE to empty it; doneId = a heist id that is over).
-- False when the save is not this server's or the save is not valid. Saved by the next write: call SaveNow / SaveSoon.
function PlayerData.PutSave(player: Player, slot: number, save: any, doneId: string?): boolean
	local e = entries[player]
	if not e or not writable(e.Mode) then
		return false
	end
	if not putSave(e.Profile, slot, save, doneId) then
		return false
	end
	e.Dirty = true
	return true
end

-- has this player finished (won, lost or abandoned) the heist with this id?
function PlayerData.IsHeistDone(player: Player, id: string): boolean
	local e = entries[player]
	local saves: any = if e then e.Profile.Saves else nil
	return type(saves) == "table" and type(saves.Done) == "table" and table.find(saves.Done, id) ~= nil
end

-- ===== joining and leaving =====
-- a join from the Roblox app, not a hop of the match flow (teleport data WH_Match / WH_ToLobby / WH_Rejoin)
local function realJoin(player: Player): boolean
	local ok, jd = pcall(function()
		return player:GetJoinData()
	end)
	local td = if ok and type(jd) == "table" then jd.TeleportData else nil
	if type(td) == "table" and (td.WH_Match ~= nil or td.WH_ToLobby ~= nil or td.WH_Rejoin ~= nil) then
		return false
	end
	return true
end

local function newEntry(player: Player): Entry
	local now = os.clock()
	local real = realJoin(player)
	local firstTime = TestAccounts.FirstTime(player.UserId) -- (A, 2026-11-28)
	return {
		Player = player, UserId = player.UserId, Key = keyOf(player.UserId), EntryId = HttpService:GenerateGUID(false),
		Session = HttpService:GenerateGUID(false), Mode = "Loading", Profile = defaults(), Pending = newPending(),
		Dirty = false, Saving = false, Claiming = false, LastSave = now, NextSave = math.huge, Writes = 0, LastWriteId = nil,
		SpentSinceWrite = 0, Earned = 0, PlayMark = now, StarterAtLoad = false, RealJoin = real,
		JoinCounted = false, KeepMemory = false, Closed = false, SoonQueued = false, ReleasedAt = 0, AutoResumed = false,
		FinalPending = false, FinalGen = 0, Retrying = false,
		XmasSpentSinceWrite = 0, -- (B, 2026-12-17) CHRISTMAS
		PaidSpentSinceWrite = 0, -- (B, 2026-12-20) CHRISTMAS CRATES
		FirstTime = firstTime, Fresh = firstTime and real and not TestAccounts.ArrivedByTeleport(),
	}
end

local function added(player: Player)
	if entries[player] then
		return
	end
	local e = newEntry(player)
	entries[player] = e
	setMode(e, "Loading")
	-- (A, 2026-12-22, record A-2026-12-22-newplayer-switch) an owner's account with the /newplayer switch: its answer comes
	-- before the claim (this yields; "Loading" touches no store), and only a real entry can change the mode
	if TestAccounts.Switchable(player.UserId) then
		local real = e.RealJoin and not TestAccounts.ArrivedByTeleport()
		e.FirstTime = TestAccounts.Resolve(player.UserId, real)
		e.Fresh = e.FirstTime and real
	end
	-- a quick rejoin to this same server: the previous entry's leave save (it lets go of the lock) lands first
	local t0 = os.clock()
	while (closingUsers[e.UserId] or 0) > 0 and player.Parent and os.clock() - t0 < 15 do
		task.wait(0.2)
	end
	local res: string, raw: any = "error", nil
	if storeOf(e) and not studioBlocked then
		e.Claiming = true
		res, raw = acquire(e)
		e.Claiming = false
	end
	settle(e, res, raw)
end

local function removing(player: Player)
	local e = entries[player]
	if not e then
		return
	end
	e.Closed = true
	if e.Mode == "Loading" then
		return -- the loader settles it (a claim it took is let go at once)
	end
	closeEntry(e)
end

local function onClose()
	shuttingDown = true
	local left = 0
	local list: { Entry } = {}
	for _, e in entries do
		table.insert(list, e)
	end
	for _, e in list do
		if e.Mode == "Cloud" then
			left += 1
			task.spawn(function()
				pcall(finalSave, e)
				left -= 1
			end)
		elseif e.Mode == "Memory" then
			memory[e.UserId] = deepCopy(e.Profile)
		elseif e.Mode == "Error" then
			-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety) a player whose load failed: one more claim and,
			-- when it works, what was earned meanwhile is written, as closeEntry does for one leaving player. Before, a
			-- server that closed before PlayerRemoving ran dropped it.
			left += 1
			task.spawn(function()
				pcall(lastChance, e)
				left -= 1
			end)
		end
	end
	local pending: { Entry } = {}
	for e in finals do
		table.insert(pending, e)
	end
	for _, e in pending do
		left += 1
		task.spawn(function()
			pcall(function()
				while e.Saving do
					task.wait(0.1)
				end
				if e.FinalPending then
					e.Saving = true
					local r = write(e, true)
					e.Saving = false
					if r == "ok" or r == "lost" then
						e.FinalPending = false
						finals[e] = nil
					end
				end
			end)
			left -= 1
		end)
	end
	local stop = os.clock() + CLOSE_BUDGET
	while (left > 0 or active > 0) and os.clock() < stop do
		task.wait(0.1)
	end
end

local function autosaveLoop()
	while not shuttingDown do
		task.wait(5)
		local now = os.clock()
		local due: { Entry } = {}
		local back: { Player } = {}
		for player, e in entries do
			if e.Mode == "Cloud" and not e.Saving and now >= e.NextSave then
				e.NextSave = now + AUTOSAVE
				table.insert(due, e)
			elseif e.Mode == "Released" and not e.Closed and not e.AutoResumed and player.Parent
				and now - e.ReleasedAt >= AUTO_RESUME
			then
				e.AutoResumed = true
				table.insert(back, player)
			end
		end
		for _, e in due do
			task.spawn(function()
				if e.Mode == "Cloud" and not e.Saving then
					writeNow(e) -- also the lock refresh
				end
			end)
		end
		for _, p in back do
			warn("[PlayerData] " .. p.Name .. " is still here " .. AUTO_RESUME .. " s after the travel save: the save is taken back")
			task.spawn(PlayerData.ResumeAfterFailedTeleport, p)
		end
	end
end

function PlayerData.Start()
	if started then
		return
	end
	started = true
	Players.PlayerAdded:Connect(added)
	for _, p in Players:GetPlayers() do
		task.spawn(added, p)
	end
	Players.PlayerRemoving:Connect(removing)
	game:BindToClose(onClose)
	task.spawn(autosaveLoop)
end

Players.PlayerRemoving:Connect(function(p)
	boughtGems[p] = nil -- (A, 2026-11-22)
	granting[p] = nil
end)

-- unit tests only (execute_luau loads this source with loadstring; nothing here calls a store)
PlayerData._Test = {
	clean = clean, toStored = toStored, merge = merge, checkWrite = checkWrite, claimStep = claimStep, writeStep = writeStep,
	lockState = lockState, defaults = defaults, settingsCleanPartial = settingsCleanPartial, statAdd = statAdd,
	statBest = statBest, seenMark = seenMark, padOf = padOf, replay = replay, adopt = adopt, newPending = newPending,
	snapshot = snapshot, Store = STORE_NAME, LockExpire = LOCK_EXPIRE,
	cleanSaves = cleanSaves, cleanSave = cleanSave, putSave = putSave, -- (A, 2026-11-30)
	cleanClass = cleanClass, classIdOk = classIdOk, -- (B, 2026-12-15) CLASSES
	cleanXmas = cleanXmas, skinIdOk = skinIdOk, -- (B, 2026-12-17) CHRISTMAS
	entry = function(fake: any, mode: string): any
		local e = newEntry(fake)
		e.Mode = mode
		entries[fake] = e
		return e
	end,
	forget = function(fake: any)
		entries[fake] = nil
	end,
}

return PlayerData
