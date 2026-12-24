--!strict
-- MatchFlow (Agent A, 2026-11-25, record A-2026-11-25-match-flow; user: "la squadra quando entra in partita dalla lobby viene
-- trasportata in un server dedicato alla partita"; chosen: the same place, a reserved server per match).
-- Vault notes: TeleportService - Engine Reference Card, Teleporting and Multi-Place Games, Reserved and Private Servers in
-- Practice, Parties and Group Teleports, Session State Across Places, MemoryStore Service.
--   * Server kinds: "Public" (a lobby; the old single-server heist stays as its fallback), "Match" (a reserved server:
--     game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0), "Private" (a VIP server: runs like a public one).
--     Published as the ReplicatedStorage attribute ServerKind (PrivateServerId does not replicate to clients).
--   * Studio can't teleport: there the lobby keeps the single-server flow. Test switch (Studio only): the ReplicatedStorage
--     attribute DevMatchServer, set in Edit before Play, = a JSON teleport-data table ({"size":2,"map":"Casino",
--     "diff":"Hard","members":[]}, members [] = anyone), or "true" for the defaults: this server then acts as a match server.
--   * Reserved servers: TeleportOptions.ReservedServerId = a GUID made here (ReserveServerAsync access codes are deprecated).
--     The GUID never goes to a client.
--   * Records (MemoryStore hash map WH_Match_v1, short expirations; the truth, never the teleport data):
--       "m_<id>" = { v, members, size, map, diff, leader, created, state = "Open" | "Running" | "Finished" | "Closed",
--                    job, beat }: written by the lobby before the teleport; claimed and refreshed (beat) by the match server.
--       "u_<userId>" = { match, at }: a player who dropped out of a running match (expires after Economy.RejoinSeconds).
--     Teleport data carries hints only: WH_Match = { v, id, size, map, diff, members } (and WH_ToLobby / WH_Banked(By) back).
--   * Teleports: one helper. TeleportAsync in pcall with backoff; TeleportInitFailed re-sends with the event's own options
--     (the same destination) at most LATE_RETRIES times per player, then the OnGiveUp listeners decide (the lobby falls back
--     to the local heist). Player data is saved and its lock released before every hop (PlayerData.PrepareTeleport).
--   * (B, 2026-11-27, save data v2) Saves around a hop: PlayerData.PrepareTeleport (it waits for a save still loading,
--     then the final save with the lock released) for every player in parallel, at most SAVE_WAIT s. A save that is not
--     written travels anyway, as PlayerData's contract says: its retry goes on, and the next server waits for the lock
--     instead of reading an old save. A hop that did not happen (TeleportAsync failing; TeleportInitFailed) takes the
--     save back first (PlayerData.ResumeAfterFailedTeleport): before a late retry saves and releases it again, and before
--     the OnGiveUp listeners run. A player who left while the saves ran is left out of the call.
--   * (B, 2026-11-30, record B-2026-11-30-two-places; user: "separa la lobby dal heist in due server diversi") Two places
--     of one file (Shared/PlaceRole): a crew's match server and a rejoin go to PlaceRole.HeistPlace(), a return to
--     PlaceRole.LobbyPlace(). Until the heist place exists (PlaceRole.HEIST_PLACE 0) both are this place, as before.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local PlaceRole = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlaceRole")) -- (B, 2026-11-30, two places)
local SaveSlotConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SaveSlotConfig")) -- (A, 2026-11-30, heist save slots)

local IS_STUDIO = RunService:IsStudio()
local VERSION = 1
local MAP_NAME = "WH_Match_v1"
local MATCH_TTL = 600 -- s: a new match's record (the crew arrives long before)
local RUNNING_TTL = 900 -- s: refreshed by the match server every BEAT seconds
local FINISHED_TTL = 600 -- s: a finished or closed match stays known for a while (late teleports go back to the lobby)
local BEAT = 60 -- s between the match server's refreshes
local ALIVE = 150 -- s: a match whose last beat is older is gone
local CALL_TRIES = 3 -- TeleportAsync throwing
local BACKOFF = { 1, 2, 4 }
local LATE_RETRIES = 2 -- TeleportInitFailed after a call that worked
local SAVE_WAIT = 20 -- s at most for the saves before a hop (B, 2026-11-27, save data v2: was 8, as the design says)
local RESUME_WAIT = 20 -- s at most for taking the saves back after a hop that did not happen (B, 2026-11-27, save data v2)

export type Info = {
	Id: string, Size: number, Map: string, Diff: string, Members: { number }, Leader: number,
	Source: string, -- "record" | "hint" | "studio"
	Slot: number?, -- (A, 2026-11-30, heist save slots) the save slot its leader named at the pad (Systems/HeistSave), or nil
	-- (B, 2026-12-17, Christmas update XU-01, record B-2026-12-17-xmas-m1-foundations) the game mode (Shared/Christmas/
	-- ModeConfig): "Casino" | "Blitz" | "Challenge", "" = not named (an older server's match: the map's default). An optional
	-- field of the record and the hint (VERSION stays 1, so old and new servers read each other's hints).
	Mode: string,
}
type Pending = { Kind: string, Tries: number, Data: any? }

local MatchFlow = {}
MatchFlow.Beat = BEAT

-- ===== server kind =====
-- pure: the kind from the two DataModel values (unit-testable)
function MatchFlow.KindOf(privateServerId: string, ownerId: number): string
	if privateServerId == "" then
		return "Public"
	elseif ownerId == 0 then
		return "Match"
	end
	return "Private"
end

local function devMatch(): string?
	if not IS_STUDIO then
		return nil
	end
	local v = ReplicatedStorage:GetAttribute("DevMatchServer")
	return if typeof(v) == "string" and v ~= "" and v ~= "false" then v else nil
end

local kind = if devMatch() then "Match" else MatchFlow.KindOf(game.PrivateServerId, game.PrivateServerOwnerId)
if RunService:IsRunning() then
	ReplicatedStorage:SetAttribute("ServerKind", kind) -- (not when a tool requires this module in Edit)
end

function MatchFlow.Kind(): string
	return kind
end

function MatchFlow.IsMatchServer(): boolean
	return kind == "Match"
end

-- this server's match id (the reserved server's id; "studio" in the test switch)
function MatchFlow.MatchId(): string
	if devMatch() then
		return "studio"
	end
	return game.PrivateServerId
end

-- teleports only work on Roblox servers
function MatchFlow.CanTeleport(): boolean
	return not IS_STUDIO
end

-- (A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots) the leader's save slot named at the pad
-- (1..3) goes with the match: in its record and in the hints. Only a number: the match server reads the save itself from
-- the leader's own profile (Systems/HeistSave.Plan), so a made-up value can only name another of that player's own slots.
local function cleanSlot(v: any): number?
	return if typeof(v) == "number" and v == v and v % 1 == 0 and v >= 1 and v <= 3 then v else nil
end

-- (B, 2026-12-17) a mode name as it travels: a short string or nothing
local function cleanMode(v: any): string?
	return if typeof(v) == "string" and #v > 0 and #v <= 32 then v else nil
end

-- ===== teleport data (hints only; pure, unit-testable) =====
function MatchFlow.BuildTeleportData(id: string, size: number, map: string, diff: string, members: { number }, slot: number?, mode: string?): { [string]: any }
	local list = {}
	for _, uid in members do
		if typeof(uid) == "number" then
			table.insert(list, uid)
		end
	end
	return { WH_Match = { v = VERSION, id = id, size = size, map = map, diff = diff, members = list, slot = cleanSlot(slot), mode = cleanMode(mode) } }
end

-- the WH_Match table of some teleport data, cleaned; nil if it is not usable
function MatchFlow.ParseTeleportData(data: any): Info?
	local m = if typeof(data) == "table" then data.WH_Match else nil
	if typeof(m) ~= "table" or m.v ~= VERSION or typeof(m.id) ~= "string" or #m.id > 64 then
		return nil
	end
	local members: { number } = {}
	if typeof(m.members) == "table" then
		for i, uid in m.members do
			if i > Economy.MaxCrew then
				break
			end
			if typeof(uid) == "number" and uid == uid and uid % 1 == 0 then
				table.insert(members, uid)
			end
		end
	end
	local size = if typeof(m.size) == "number" and m.size == m.size then math.clamp(math.floor(m.size), 1, Economy.MaxCrew) else Economy.MaxCrew
	return {
		Id = m.id, Size = size,
		Map = if typeof(m.map) == "string" and #m.map <= 32 then m.map else "",
		Diff = if typeof(m.diff) == "string" and #m.diff <= 32 then m.diff else "",
		Members = members, Leader = members[1] or 0, Source = "hint", Slot = cleanSlot(m.slot),
		Mode = cleanMode(m.mode) or "", -- (B, 2026-12-17)
	}
end

-- ===== records =====
local store: MemoryStoreHashMap? = nil
pcall(function()
	store = MemoryStoreService:GetHashMap(MAP_NAME)
end)

local function call(what: string, fn: () -> any): (boolean, any)
	local s = store
	if not s then
		return false, "no memory store"
	end
	for try = 1, 3 do
		local ok, res = pcall(fn)
		if ok then
			return true, res
		end
		warn("[MatchFlow] " .. what .. " (try " .. try .. "): " .. tostring(res))
		task.wait(try + math.random())
	end
	return false, nil
end

function MatchFlow.ReadMatch(id: string): any?
	local ok, v = call("read m_" .. id, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):GetAsync("m_" .. id)
	end)
	return if ok and typeof(v) == "table" then v else nil
end

-- transform(old) -> new value or nil (no change); returns the stored value or nil
function MatchFlow.UpdateMatch(id: string, ttl: number, transform: (any) -> any?): any?
	local ok, v = call("update m_" .. id, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):UpdateAsync("m_" .. id, function(old: any)
			return transform(old)
		end, ttl)
	end)
	return if ok then v else nil
end

function MatchFlow.WriteRejoin(userId: number, id: string)
	task.spawn(call, "write u_" .. userId, function()
		-- lihfolk-ignore: datastore-no-pcall, datastore-setasync-player (a MemoryStore match / rejoin record, not player data; run inside call(): pcall with retry)
		-- (A, 2026-11-30, heist save slots) the whole match with the save slots on (SaveSlotConfig.RejoinWindow), else Economy.RejoinSeconds
		return (store :: MemoryStoreHashMap):SetAsync("u_" .. userId, { match = id, at = os.time() }, SaveSlotConfig.RejoinWindow())
	end)
end

function MatchFlow.ReadRejoin(userId: number): any?
	local ok, v = call("read u_" .. userId, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):GetAsync("u_" .. userId)
	end)
	return if ok and typeof(v) == "table" and typeof(v.match) == "string" then v else nil
end

function MatchFlow.ClearRejoin(userId: number)
	task.spawn(call, "remove u_" .. userId, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):RemoveAsync("u_" .. userId)
	end)
end

-- (B, 2026-12-20, record B-2026-12-20-rejoin-match-popup; the user's OK to edit without waiting for A) for the REJOIN card
-- (ServerScriptService/RejoinOfferService): reads that tell a failed read (false) from no record, so the card asks again
-- instead of dropping the record or offering the saved copy in its place, and a removal that is waited for, so its X says
-- done only once the record is gone. The functions above are unchanged.
function MatchFlow.ReadRejoinChecked(userId: number): (any?, boolean)
	local ok, v = call("read u_" .. userId, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):GetAsync("u_" .. userId)
	end)
	return (if ok and typeof(v) == "table" and typeof(v.match) == "string" then v else nil), ok
end
function MatchFlow.ReadMatchChecked(id: string): (any?, boolean)
	local ok, v = call("read m_" .. id, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):GetAsync("m_" .. id)
	end)
	return (if ok and typeof(v) == "table" then v else nil), ok
end
function MatchFlow.ClearRejoinNow(userId: number): boolean
	local ok = call("remove u_" .. userId, function()
		-- lihfolk-ignore: datastore-no-pcall (MemoryStore, run inside call(): pcall with retry and backoff)
		return (store :: MemoryStoreHashMap):RemoveAsync("u_" .. userId)
	end)
	return ok
end

-- a running match's record that is still alive (its server beat recently)
function MatchFlow.IsAlive(rec: any): boolean
	return typeof(rec) == "table" and rec.state == "Running" and typeof(rec.beat) == "number" and os.time() - rec.beat <= ALIVE
end

-- the match server's beat (every MatchFlow.Beat s): only while this server runs the match
function MatchFlow.Refresh()
	local id = game.PrivateServerId
	if id == "" then
		return
	end
	MatchFlow.UpdateMatch(id, RUNNING_TTL, function(old: any)
		if typeof(old) == "table" and old.state == "Running" and old.job == game.JobId then
			old.beat = os.time()
			return old
		end
		return nil
	end)
end

-- the match is over ("Finished") or its server is closing early ("Closed"): later teleports to it go back to the lobby
function MatchFlow.MarkState(state: string)
	local id = game.PrivateServerId
	if id == "" then
		return
	end
	MatchFlow.UpdateMatch(id, FINISHED_TTL, function(old: any)
		if typeof(old) == "table" and old.job == game.JobId and old.state ~= "Finished" then
			old.state = state
			old.beat = os.time()
			return old
		end
		return nil
	end)
end

-- ===== teleports =====
local pending: { [Player]: Pending } = {}
local onPurpose: { [number]: boolean } = {} -- userIds this server is sending away on purpose (no rejoin record for them)
local giveUpListeners: { (Player, string, any?) -> () } = {}

function MatchFlow.OnGiveUp(fn: (Player, string, any?) -> ())
	table.insert(giveUpListeners, fn)
end

function MatchFlow.LeftOnPurpose(player: Player): boolean
	return onPurpose[player.UserId] == true
end

-- (B, 2026-11-27, save data v2) fn(player) for every player of `list` in parallel, for at most `limit` s; returns the
-- players whose call did not return true (false, an error, or still running at the deadline)
local function together(list: { Player }, fn: (Player) -> boolean, limit: number): { Player }
	local done: { [Player]: boolean } = {}
	local left = 0
	for _, p in list do
		left += 1
		task.spawn(function()
			local ok, res = pcall(fn, p)
			if not ok then
				warn("[MatchFlow] " .. p.Name .. ": " .. tostring(res))
			end
			done[p] = ok and res == true
			left -= 1
		end)
	end
	local stop = os.clock() + limit
	while left > 0 and os.clock() < stop do
		task.wait(0.1)
	end
	local failed: { Player } = {}
	for _, p in list do
		if not done[p] then
			table.insert(failed, p)
		end
	end
	return failed
end

-- (B, 2026-11-27, save data v2) saves every player's data and lets go of its lock (PlayerData.PrepareTeleport), in
-- parallel, for at most SAVE_WAIT s. Returns the players whose save is not written (yet): they travel anyway
-- (PlayerData's contract: its retry goes on, and the session fence keeps the next server from reading an old save).
function MatchFlow.SaveForTravel(list: { Player }): { Player }
	local failed = together(list, PlayerData.PrepareTeleport, SAVE_WAIT)
	for _, p in failed do
		warn("[MatchFlow] " .. p.Name .. ": the travel save is not written (" .. PlayerData.Mode(p) .. "): travelling anyway")
	end
	return failed
end

-- (B, 2026-11-27, save data v2) a hop that did not happen: every player of `list` still here takes the save back
-- (PlayerData.ResumeAfterFailedTeleport: claimed again; this server's copy stays when nobody wrote the save since), in
-- parallel, for at most RESUME_WAIT s. (PlayerData also does it by itself 60 s after a release.)
local function resume(list: { Player })
	local here: { Player } = {}
	for _, p in list do
		if p.Parent == Players then
			table.insert(here, p)
		end
	end
	if #here == 0 then
		return
	end
	for _, p in together(here, PlayerData.ResumeAfterFailedTeleport, RESUME_WAIT) do
		warn("[MatchFlow] " .. p.Name .. ": the save is not back yet after the failed hop (" .. PlayerData.Mode(p) .. ")")
	end
end

local function send(list: { Player }, options: TeleportOptions, placeId: number): boolean
	for try = 1, CALL_TRIES do
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(placeId, list, options)
		end)
		if ok then
			return true
		end
		warn("[MatchFlow] TeleportAsync try " .. try .. ": " .. tostring(err))
		if try < CALL_TRIES then
			task.wait(BACKOFF[try] or 4)
		end
	end
	return false
end

-- kind: "match" (lobby -> a crew's server), "rejoin" (lobby -> a running match), "lobby" (-> a public server)
local function go(list: { Player }, options: TeleportOptions, what: string, data: any?, placeId: number): boolean
	local here: { Player } = {}
	for _, p in list do
		if p.Parent == Players then
			table.insert(here, p)
		end
	end
	if #here == 0 or not MatchFlow.CanTeleport() then
		return false
	end
	for _, p in here do
		pending[p] = { Kind = what, Tries = 0, Data = data }
		if what == "lobby" then
			onPurpose[p.UserId] = true
		end
	end
	MatchFlow.SaveForTravel(here)
	-- (B, 2026-11-27, save data v2) a player who left while the saves ran (up to SAVE_WAIT s) is left out of the call
	local still: { Player } = {}
	for _, p in here do
		if p.Parent == Players then
			table.insert(still, p)
		end
	end
	local ok = #still > 0 and send(still, options, placeId)
	if not ok then
		for _, p in here do
			pending[p] = nil
			if what == "lobby" then
				onPurpose[p.UserId] = nil
			end
		end
		resume(still) -- (B, 2026-11-27, save data v2) nobody went: the saves come back before the caller's fallback
	end
	return ok
end

-- a new match for a pad's crew: the record first (the truth for the match server), then the teleport. Yields.
-- Returns true when the teleport call worked (late failures come through OnGiveUp).
-- (B, 2026-12-17, Christmas update) mode: the game mode (optional, last): into the record, the hints and the fallback's data
function MatchFlow.StartMatch(list: { Player }, size: number, map: string, diff: string, slot: number?, mode: string?): boolean
	if not MatchFlow.CanTeleport() then
		return false
	end
	local id = HttpService:GenerateGUID(false)
	local members: { number } = {}
	for _, p in list do
		table.insert(members, p.UserId)
	end
	local now = os.time()
	-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: the delay after the pad's countdown) written alongside the
	-- saves instead of before them: a failed or late write was never fatal (the match server reads the hints)
	task.spawn(call, "create m_" .. id, function()
		-- lihfolk-ignore: datastore-no-pcall, datastore-setasync-player (a MemoryStore match / rejoin record, not player data; run inside call(): pcall with retry)
		return (store :: MemoryStoreHashMap):SetAsync("m_" .. id, {
			v = VERSION, members = members, size = size, map = map, diff = diff, leader = members[1] or 0, slot = cleanSlot(slot),
			created = now, state = "Open", job = "", beat = now, mode = cleanMode(mode),
		}, MATCH_TTL)
	end) -- a failed write is not fatal: the match server then reads the hints
	local options = Instance.new("TeleportOptions")
	options.ReservedServerId = id
	options:SetTeleportData(MatchFlow.BuildTeleportData(id, size, map, diff, members, slot, mode))
	return go(list, options, "match", { Map = map, Diff = diff, Size = size, Mode = cleanMode(mode) }, PlaceRole.HeistPlace())
end

-- back to a running match (lobby side; the record was checked by the caller). Yields.
function MatchFlow.Rejoin(player: Player, id: string): boolean
	local options = Instance.new("TeleportOptions")
	options.ReservedServerId = id
	options:SetTeleportData({ WH_Rejoin = true, WH_Match = { v = VERSION, id = id } })
	return go({ player }, options, "rejoin", nil, PlaceRole.HeistPlace())
end

-- everyone in `list` together to a public server, straight into its lobby (teleport data WH_ToLobby, read by MainMenu).
-- banked(player) -> the gems this player earned in the match, for the lobby's "YOU BANKED" toast. Yields.
function MatchFlow.SendToLobby(list: { Player }, banked: ((Player) -> number)?): boolean
	local data: { [string]: any } = { WH_ToLobby = true }
	if banked then
		local by: { [string]: number } = {}
		for _, p in list do
			local ok, n = pcall(banked, p)
			by[tostring(p.UserId)] = if ok and typeof(n) == "number" then math.floor(n) else 0
		end
		data.WH_BankedBy = by
		if #list == 1 then
			data.WH_Banked = by[tostring(list[1].UserId)] -- (the single-player form CrewClient always read)
		end
	end
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData(data)
	return go(list, options, "lobby", nil, PlaceRole.LobbyPlace())
end

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult, message: string, placeId: number, options: TeleportOptions?)
	local ctx = pending[player]
	if not ctx or result == Enum.TeleportResult.IsTeleporting then
		return
	end
	warn("[MatchFlow] " .. player.Name .. " teleport failed late: " .. result.Name .. " " .. tostring(message))
	local retry = result == Enum.TeleportResult.Failure or result == Enum.TeleportResult.Flooded
	if retry and ctx.Tries < LATE_RETRIES and options then
		ctx.Tries += 1
		task.wait(if result == Enum.TeleportResult.Flooded then 10 else 2)
		if player.Parent == Players and pending[player] == ctx then
			-- (B, 2026-11-27, save data v2) the save was released for the hop that failed: it is taken back, then saved and
			-- released again just before the new try (what changed meanwhile goes with it)
			resume({ player })
			if player.Parent == Players and pending[player] == ctx then
				MatchFlow.SaveForTravel({ player })
				-- the event's options already target the same destination (the reserved server's id included); the place is
				-- the event's own (B, 2026-11-30, two places)
				if player.Parent == Players and pending[player] == ctx and send({ player }, options, placeId) then
					return
				end
			end
		end
	end
	if pending[player] == ctx then
		pending[player] = nil
		if ctx.Kind == "lobby" then
			onPurpose[player.UserId] = nil
		end
		resume({ player }) -- (B, 2026-11-27, save data v2) the player stays here: the save comes back before the listeners
		for _, fn in giveUpListeners do
			task.spawn(fn, player, ctx.Kind, ctx.Data)
		end
	end
end)

Players.PlayerRemoving:Connect(function(p)
	pending[p] = nil
	task.delay(5, function()
		onPurpose[p.UserId] = nil
	end)
end)

-- ===== the match server's own match =====
local info: Info? = nil
local resolving = false
local resolved = Instance.new("BindableEvent")

-- the members of a hint: its list plus the engine's group (GetJoinData().Members)
local function fromHint(player: Player): Info?
	local ok, join = pcall(function()
		return player:GetJoinData()
	end)
	if not ok or typeof(join) ~= "table" then
		return nil
	end
	-- (B, 2026-11-30, two places) a crew comes from the lobby place, or from this one
	if join.SourcePlaceId ~= nil and join.SourcePlaceId ~= game.PlaceId and join.SourcePlaceId ~= PlaceRole.LOBBY_PLACE then
		return nil
	end
	local i = MatchFlow.ParseTeleportData(join.TeleportData)
	if not i or i.Id ~= game.PrivateServerId then
		return nil
	end
	if typeof(join.Members) == "table" then
		for _, uid in join.Members do
			if typeof(uid) == "number" and not table.find(i.Members, uid) and #i.Members < Economy.MaxCrew then
				table.insert(i.Members, uid)
			end
		end
	end
	return i
end
-- (B, 2026-12-17, Christmas update XU-02) ServerScriptService/MapBoot reads the first arrival's hints when the record is
-- gone (read-only: no claim, nothing changes)
MatchFlow.HintOf = fromHint

local stale = false

-- Resolves this match server's match once (yields): the record if there is one, else the first arrival's hints.
-- Returns nil when this server must not run a match (finished, closed, or a new instance of a match whose server ended:
-- vault, Reserved and Private Servers in Practice, pattern A); the caller then sends arrivals back to the lobby.
function MatchFlow.Resolve(firstArrival: Player?): Info?
	if info or stale then
		return info
	end
	if resolving then
		resolved.Event:Wait()
		return info
	end
	resolving = true
	local dev = devMatch()
	if dev then
		local raw: any = nil
		pcall(function()
			raw = HttpService:JSONDecode(dev)
		end)
		local t = if typeof(raw) == "table" then raw else {}
		local members: { number } = {}
		if typeof(t.members) == "table" then
			for _, uid in t.members do
				if typeof(uid) == "number" then
					table.insert(members, uid)
				end
			end
		end
		info = {
			Id = "studio", Size = if typeof(t.size) == "number" then math.clamp(math.floor(t.size), 1, Economy.MaxCrew) else 1,
			Map = if typeof(t.map) == "string" then t.map else "", Diff = if typeof(t.diff) == "string" then t.diff else "",
			Members = members, Leader = members[1] or 0, Source = "studio", Slot = cleanSlot(t.slot),
			Mode = cleanMode(t.mode) or "", -- (B, 2026-12-17)
		}
	else
		local id = game.PrivateServerId
		local job = game.JobId
		local claimed = MatchFlow.UpdateMatch(id, RUNNING_TTL, function(old: any)
			if typeof(old) ~= "table" then
				return nil
			end
			if old.state == "Open" or (old.state == "Running" and old.job == job) then
				old.state = "Running"
				old.job = job
				old.beat = os.time()
				return old
			end
			return nil
		end)
		local function fromRecord(rec: any): Info
			local members: { number } = {}
			for _, uid in (if typeof(rec.members) == "table" then rec.members else {}) do
				if typeof(uid) == "number" then
					table.insert(members, uid)
				end
			end
			return {
				Id = id, Size = if typeof(rec.size) == "number" then math.clamp(math.floor(rec.size), 1, Economy.MaxCrew) else Economy.MaxCrew,
				Map = if typeof(rec.map) == "string" then rec.map else "", Diff = if typeof(rec.diff) == "string" then rec.diff else "",
				Members = members, Leader = members[1] or 0, Source = "record", Slot = cleanSlot(rec.slot),
				Mode = cleanMode(rec.mode) or "", -- (B, 2026-12-17)
			}
		end
		if typeof(claimed) == "table" then
			info = fromRecord(claimed)
		else
			local rec = MatchFlow.ReadMatch(id)
			if typeof(rec) == "table" and rec.state == "Open" then
				info = fromRecord(rec) -- the claim failed (memory store trouble): the record still holds, unclaimed
			elseif rec == nil and firstArrival then
				-- no record (expired, or the memory store failed): the first arrival's hints, if they name this server
				info = fromHint(firstArrival)
			end
			stale = info == nil
			if stale then
				warn("[MatchFlow] this match server has no open match (state " .. tostring(rec and rec.state) .. "): arrivals go back to the lobby")
			end
		end
	end
	resolving = false
	resolved:Fire()
	return info
end

function MatchFlow.Info(): Info?
	return info
end

function MatchFlow.IsStale(): boolean
	return stale
end

return MatchFlow
