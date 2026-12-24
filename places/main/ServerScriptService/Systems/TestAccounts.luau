--!strict
-- TestAccounts (Agent A, 2026-11-28, record A-2026-11-28-first-time-test-accounts; user: "fai in modo che in partita normale
-- pep_penicoletti e kristo_fermici siano come se fosse la prima volta che entrano nel gioco"; vault note "Weekend Heist -
-- Analytics"): the owner's test accounts, in one list.
--   * FirstTime(userId): on live servers these accounts play as first-time players. Systems/PlayerData keeps their account
--     in its own store (Store), emptied at every real entry (not on the game's own teleports between lobby and match), so
--     each visit starts from zero and carries on between lobby and match. Their real save in WH_Player_v1 is never read or
--     written meanwhile: remove an id here to give an account its save back.
--   * NoAnalytics(userId): on live servers nothing is logged for them (Systems/Analytics, PassAdvisorService).
--   * Passes: RobuxShopService's checkPasses reads no pass ownership while FirstTime is true (A, 2026-12-12; before that
--     NO_PASSES did it, emptied 2026-12-07). Active means: Studio, the DevFirstTime switch; live, LiveNewPlayer is not empty
--     (only PlayerData reads it, to open the first-time store). Products bought in the mode live in the first-time store, so
--     what they gave is gone at the next real entry (the Robux records stay, so a receipt is never granted twice).
--   * Studio: on too since 2026-11-28 (user: "togli tutto ti ho detto come se entrasse per la prima volta"), with the
--     Studio-only store WH_Player_v1_FirstTime_Studio: every Studio Play is a first entry. ServerStorage attribute
--     DevFirstTime = false (set in Edit before Play) turns it off in Studio; DevFirstTimeArrival = "teleport" makes the join
--     count as one of the game's teleports (no reset), to try a visit's second server. LoopState's dev boosts for these
--     accounts were taken out the same day.
--   * OFF since 2026-12-07 (A, record A-2026-12-07-fix-list-2; user: "assicurati che il player quando rientra e uguale a
--     come e uscito", asked, chose "Salvataggio vero"): FirstTime is false on live servers, so both accounts load their
--     real WH_Player_v1 save again and keep their progress like any player. In Studio it is opt-in: ServerStorage
--     attribute DevFirstTime = true (set in Edit before Play). Ids stay for NoAnalytics and the test heist's testers.
--   * LIVE AGAIN for two accounts since 2026-12-12 (A, record A-2026-12-12-new-player-mode-kristo-dkezo; user: "toggla il
--     new player mode anche per kristo_fermici/Dkezo", chose Kristo_fermici and dkezo; Dkezo's start tokens suspended,
--     owned passes ignored): on live servers the accounts in LiveNewPlayer play as first-time players (the 2026-11-28
--     mode above), get no LoopState start tokens and no pass ownership (RobuxShopService), and are left out of analytics.
--     pep_penicoletti keeps the real save. Remove an id from LiveNewPlayer to give that account all of it back.
--   * THE SWITCH since 2026-12-22 (A, record A-2026-12-22-newplayer-switch; user: "puoi mettermi che in partita pubblica sono
--     un player normale che inizia da zero? e puoi anche aggiungere un comando che posso usare per switchare on e off"):
--     pep_penicoletti is in LiveNewPlayer too, and the accounts that are in Ids as well (Switchable) turn their own mode
--     with "/newplayer on" / "/newplayer off" in the chat (Systems/TestHeist). DataStore WH_NewPlayerMode, u_<UserId> =
--     { On = what they asked for, Now = the mode of the visit being played }. A real entry copies On into Now, and the
--     game's own teleports read Now: the mode never changes in the middle of a visit, and turning it on always starts
--     from zero. No record, or no answer from the DataStore: on. dkezo has no switch (always on, no DataStore read).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local IS_STUDIO = RunService:IsStudio()

local TestAccounts = {}

TestAccounts.Ids = {
	[3589758511] = "pep_penicoletti",
	[3589751967] = "Kristo_fermici",
} :: { [number]: string }

-- (A, 2026-12-12) live new-player mode (see the header): these accounts start from zero at every real entry on live servers
TestAccounts.LiveNewPlayer = {
	[3589758511] = "pep_penicoletti", -- (A, 2026-12-22) with the /newplayer switch
	[3589751967] = "Kristo_fermici",
	[529768893] = "dkezo",
} :: { [number]: string }

-- (A, 2026-12-12) live: on while LiveNewPlayer lists anyone (PlayerData opens the first-time store only when Active).
-- Was (2026-12-07): IS_STUDIO and DevFirstTime == true; before that: not IS_STUDIO or ~= false
TestAccounts.Active = if IS_STUDIO
	then ServerStorage:GetAttribute("DevFirstTime") == true
	else next(TestAccounts.LiveNewPlayer) ~= nil
TestAccounts.Store = if IS_STUDIO then "WH_Player_v1_FirstTime_Studio" else "WH_Player_v1_FirstTime"

-- (A, 2026-12-22) the switch (see the header)
local SWITCH_STORE = if IS_STUDIO then "WH_NewPlayerMode_Studio" else "WH_NewPlayerMode"
local SWITCH_TRIES = 3
local SWITCH_WAIT = 20 -- s: the longest FirstTimeWait waits for Resolve
local visit: { [number]: boolean } = {} -- the mode of the visit being played, once Resolve has it

local function switchCall(what: string, fn: (DataStore) -> any): (boolean, any)
	local err: any = nil
	for try = 1, SWITCH_TRIES do
		local ok, res = pcall(function()
			return fn(DataStoreService:GetDataStore(SWITCH_STORE))
		end)
		if ok then
			return true, res
		end
		err = res
		if try < SWITCH_TRIES then
			task.wait(try)
		end
	end
	warn("[TestAccounts] " .. what .. ": " .. tostring(err))
	return false, nil
end

function TestAccounts.Switchable(userId: number): boolean
	return TestAccounts.Active and TestAccounts.Ids[userId] ~= nil and (IS_STUDIO or TestAccounts.LiveNewPlayer[userId] ~= nil)
end

-- PlayerData asks once per join, before it claims the save (yields): the mode of this visit. real = a real entry
function TestAccounts.Resolve(userId: number, real: boolean): boolean
	local ok, rec = switchCall("reading the new-player switch", function(ds)
		if real then
			return (ds:UpdateAsync("u_" .. userId, function(old: any)
				local on = not (type(old) == "table" and old.On == false)
				return { On = on, Now = on, At = os.time() }, { userId }
			end))
		end
		local opts = Instance.new("DataStoreGetOptions")
		opts.UseCache = false
		return (ds:GetAsync("u_" .. userId, opts))
	end)
	local on = not (ok and type(rec) == "table" and rec.Now == false)
	if Players:GetPlayerByUserId(userId) then
		visit[userId] = on
	end
	return on
end
Players.PlayerRemoving:Connect(function(p)
	visit[p.UserId] = nil
end)

-- "/newplayer on" / "/newplayer off": from the next real entry; true = saved
function TestAccounts.SetSwitch(userId: number, on: boolean): boolean
	return (switchCall("saving the new-player switch", function(ds)
		return (ds:UpdateAsync("u_" .. userId, function(old: any)
			local now = not (type(old) == "table" and old.Now == false)
			return { On = on, Now = now, At = os.time() }, { userId }
		end))
	end))
end

function TestAccounts.FirstTime(userId: number): boolean
	if not TestAccounts.Active then
		return false
	end
	if visit[userId] == false then
		return false -- (A, 2026-12-22) switched off by its owner
	end
	if IS_STUDIO then
		return TestAccounts.Ids[userId] ~= nil -- the Studio switch DevFirstTime
	end
	return TestAccounts.LiveNewPlayer[userId] ~= nil -- (A, 2026-12-12) was: Ids
end

-- FirstTime for code that runs at the join, maybe before Resolve has the switch (yields, switchable accounts only)
function TestAccounts.FirstTimeWait(userId: number): boolean
	local stop = os.clock() + SWITCH_WAIT
	while TestAccounts.Switchable(userId) and visit[userId] == nil and os.clock() < stop and Players:GetPlayerByUserId(userId) do
		task.wait(0.1)
	end
	return TestAccounts.FirstTime(userId)
end

function TestAccounts.NoAnalytics(userId: number): boolean
	return not IS_STUDIO and (TestAccounts.Ids[userId] ~= nil or TestAccounts.LiveNewPlayer[userId] ~= nil) -- (A, 2026-12-12) + LiveNewPlayer
end

function TestAccounts.ArrivedByTeleport(): boolean
	return IS_STUDIO and ServerStorage:GetAttribute("DevFirstTimeArrival") == "teleport"
end

return TestAccounts
