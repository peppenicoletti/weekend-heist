--!strict
-- RejoinOfferService (Agent B, 2026-12-20, record B-2026-12-20-rejoin-match-popup). User: "fai in modo che se un player
-- rientra nel gioco dopo aver quittato una partita, appare un pop up che chiede se rientrare in partita in corso oppure no";
-- then "nel pop devi mettere rientra e se preme una x non la fara mai piu rientrare nella stessa partita", solo heists too,
-- only after closing the game / a crash / a disconnect (the in-heist LOBBY button ends the heist for good), and no expiry:
-- the heist waits until REJOIN or X ("Sempre, finché non preme X"; saves "Solo per il popup").
-- The server side of the REJOIN card (client: StarterPlayerScripts/RejoinOfferClient), on a lobby server only, and only
-- while ReleaseFlags.RejoinPopup is on (off live; in Studio the ReplicatedStorage attribute DevRejoinPopup = true).
--   * Remotes.RejoinOffer, client -> server: "Ask" (the lobby is showing), "Yes" (REJOIN), "No" (the X). Nothing else is
--     read from the client: no match id, no slot. Each kind has its own small throttle.
--   * Server -> client: "Offer" { Kind = "live" | "save", Map, Diff, Mode?, Pct?, Mins?, Crew?, With? } (never an id),
--     "None", "Retry" (the profile is still loading), "Going" (the trip's cover is up), "Gone" (the heist ended), "Closed"
--     (the X is done), "Refused" (text; also shown as a notice).
--   * The offer, the crew's match first: the rejoin record u_<userId> (MatchService writes it when the player drops out of
--     a running match) whose match is still alive with them in its crew -> REJOIN = MatchFlow.Rejoin, back into that
--     server. Otherwise the player's saved copy of the heist (Systems/HeistSave, the save slots' engine; in popup mode one
--     automatic save) -> REJOIN = LobbyService's BindableFunction ContinueSave: the heist goes on from the save, alone. A
--     crew match that ended or died meanwhile falls back to the saved copy too.
--   * X: the rejoin record goes and the offered saved copy is emptied, its id marked done (HeistSave.Delete): never back
--     into that heist. Starting a new heist instead counts as X (LobbyService.depart, popup mode).
--   * Studio cannot teleport: the ServerStorage attribute DevRejoinLive = true fakes a live offer (REJOIN shows the trip's
--     cover, then "Studio can't teleport"); a saved heist goes on here as a local heist (a fresh Play only).
--   * Saved copies are offered only in popup mode (HeistSave.PopupOnly: the slot feature off). With A's slot feature on
--     (SaveSlotConfig.IsOn) a saved heist is the pad window's (CONTINUE / DELETE SAVE, PAUSE): the card offers only the
--     crew's running match there, and its X never empties a slot.
--   * (review 2026-12-20) A read that failed (MemoryStore) or a profile still loading never counts as "nothing there": the
--     card asks again, the X is refused ("try again") rather than said done with the heist still kept.
--   * (go-live audit 2026-12-20) the pad guard: a heist waiting that the player has not seen on the card keeps them off the
--     pads (LobbyService reads the player attribute RejoinWait: "check" while the join's look runs, "offer" while a heist
--     waits unseen, 20 s at most, then the pads are free again and the heist is kept). RejoinSeen = true once the card has
--     been on screen (the client's "Shown"): only then does a new heist count as X (LobbyService.depart drops a waiting heist
--     only for a player who saw the card, never in silence).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local ReleaseFlags = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any
local Systems = script.Parent:WaitForChild("Systems")
local MatchFlow = require(Systems:WaitForChild("MatchFlow"))

if not ReleaseFlags.RejoinPopup or MatchFlow.IsMatchServer() then
	return -- off (live today), or a crew's match server: nothing here, no remote
end

local LifeSystem = require(Systems:WaitForChild("LifeSystem"))
local LoopState = require(Systems:WaitForChild("LoopState"))
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local HeistSave = require(Systems:WaitForChild("HeistSave")) :: any

local IS_STUDIO = RunService:IsStudio()
local THROTTLE = { Ask = 1, Yes = 0.6, No = 0.6, Shown = 0.5 } -- s between two messages of one kind from one player

local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local lobbyRemote = remotes:WaitForChild("Lobby", math.huge) :: RemoteEvent
local remote = Instance.new("RemoteEvent")
remote.Name = "RejoinOffer"
remote.Parent = remotes

type Offer = { Kind: string, Match: string?, SaveId: string?, Slot: number? }
local offers: { [Player]: Offer } = {} -- the offer on this player's card (server-side only)
local busy: { [Player]: boolean } = {} -- a REJOIN or an X is being handled
local asking: { [Player]: boolean } = {}
local lastAt: { [Player]: { [string]: number } } = {}

-- (go-live audit 2026-12-20) the pad guard's player attribute RejoinWait (see the header)
local OFFER_BLOCK = 20 -- s a heist waiting unseen keeps the player off the pads (then the pads are free; the heist stays)
local blockToken: { [Player]: number } = {}
local deferred: { [Player]: boolean } = {} -- (fix review) an Ask that came too soon, answered after the throttle
local function setWait(p: Player, v: string?)
	if p.Parent and p:GetAttribute("RejoinWait") ~= v then
		p:SetAttribute("RejoinWait", v)
	end
	if v == "offer" then
		local token = (blockToken[p] or 0) + 1
		blockToken[p] = token
		task.delay(OFFER_BLOCK, function()
			if blockToken[p] == token and p.Parent and p:GetAttribute("RejoinWait") == "offer" then
				p:SetAttribute("RejoinWait", nil) -- the card never came up: the pads are free, the heist is kept
			end
		end)
	end
end
-- an offer was made: the pads wait for the card, unless it has been on screen already this visit
local function offered(p: Player)
	setWait(p, if p:GetAttribute("RejoinSeen") == true then nil else "offer")
end

-- popup mode: the save engine without the slot UI (one automatic save, always the heist the player played last)
local function popupOnly(): boolean
	local f = HeistSave.PopupOnly
	return type(f) == "function" and f() == true
end

-- came back from a match on purpose (the LOBBY button, the end of a heist): never sent back into it
local function cameOnPurpose(p: Player): boolean
	local okJ, join = pcall(function()
		return p:GetJoinData()
	end)
	local td = if okJ and typeof(join) == "table" then join.TeleportData else nil
	return typeof(td) == "table" and td.WH_ToLobby == true
end

-- the crew's match this player dropped out of, still alive and with them in its crew: its id, its record, and "ok" |
-- "failed" (a MemoryStore read failed: nothing is known, nothing is dropped)
local function liveMatch(p: Player): (string?, any?, string)
	if not MatchFlow.CanTeleport() then
		if IS_STUDIO and ServerStorage:GetAttribute("DevRejoinLive") == true then
			return "studio", { map = "Casino", diff = "Normal", members = { p.UserId } }, "ok"
		end
		return nil, nil, "ok"
	end
	local r, okR = MatchFlow.ReadRejoinChecked(p.UserId)
	if not okR then
		return nil, nil, "failed"
	end
	if not r then
		return nil, nil, "ok"
	end
	local rec, okM = MatchFlow.ReadMatchChecked(r.match)
	if not okM then
		return nil, nil, "failed"
	end
	local member = typeof(rec) == "table" and typeof(rec.members) == "table" and table.find(rec.members, p.UserId) ~= nil
	if not (member and MatchFlow.IsAlive(rec)) then
		MatchFlow.ClearRejoin(p.UserId) -- read fine: that match is over (or they are not in it)
		return nil, nil, "ok"
	end
	return r.match, rec, "ok"
end

-- this player's saved copy of a heist that can go on: { Slot, Save } or nil, and "ok" | "off" | "loading" | "none"
local function waitingSave(p: Player): (any?, string)
	if not popupOnly() then
		return nil, "off" -- (review 2026-12-20) with A's slot feature on, saved heists are the pad window's
	end
	local saves = PlayerData.GetSaves(p)
	if type(saves) ~= "table" then
		-- (review 2026-12-20) "loading" only while it can still come (Loading, Error's retries, Released): a save that can
		-- never be written this session (ReadOnly, Lost) is not waited for, nor refused for ever
		local m = PlayerData.Mode(p)
		return nil, if m == "Loading" or m == "Error" or m == "Released" then "loading" else "none"
	end
	local okL, slot = pcall(HeistSave.Latest, p) -- usable and not done
	if not okL or type(slot) ~= "number" then
		return nil, "none"
	end
	local s = if type(saves.Slots) == "table" then saves.Slots[tostring(slot)] else nil
	if type(s) ~= "table" or type(s.Id) ~= "string" then
		return nil, "none"
	end
	return { Slot = slot, Save = s }, "ok"
end

local function names(list: any): { string }
	local out: { string } = {}
	if type(list) == "table" then
		for _, n in list do
			if type(n) == "string" and #out < 3 then
				table.insert(out, string.sub(n, 1, 20))
			end
		end
	end
	return out
end

-- what the card shows (never an id)
local function card(kind: string, rec: any?, w: any?): { [string]: any }
	local c: { [string]: any } = { Kind = kind }
	if kind == "live" and typeof(rec) == "table" then
		c.Map = if type(rec.map) == "string" then rec.map else nil
		c.Diff = if type(rec.diff) == "string" then rec.diff else nil
		c.Mode = if type(rec.mode) == "string" then rec.mode else nil
		c.Crew = if type(rec.members) == "table" then #rec.members else nil
	end
	if w then
		local s = w.Save
		if kind == "save" then
			c.Map = if type(s.Map) == "string" then s.Map else nil
			c.Diff = if type(s.Diff) == "string" then s.Diff else nil
			c.Crew = tonumber(s.Crew)
			c.With = names(s.With)
		end
		c.Pct = math.clamp(math.floor((tonumber(s.Share) or 0) * 100 + 0.5), 0, 100)
		c.Mins = math.max(0, math.floor((tonumber(s.Play) or 0) / 60))
		c.Down = if type(s.Me) == "table" and s.Me.Down == true then true else nil
	end
	return c
end

local function inLobby(p: Player): boolean
	return p.Parent ~= nil and p:GetAttribute("InLobby") == true and not LifeSystem.IsStarted(p)
end

local function refuse(p: Player, text: string)
	busy[p] = nil
	if p.Parent then
		LoopState.Notify(p, text, "bad")
		remote:FireClient(p, "Refused", text)
	end
end

local function gone(p: Player)
	offers[p] = nil
	busy[p] = nil
	setWait(p, nil) -- (verify 2) nothing left to wait for
	if p.Parent then
		LoopState.Notify(p, "Your heist has already ended", "bad")
		remote:FireClient(p, "Gone")
	end
end

local function ask(p: Player)
	if asking[p] or busy[p] then
		return
	end
	asking[p] = true
	local okRun, err = pcall(function()
		PlayerData.WaitForLoad(p, 30)
		if not inLobby(p) then
			return
		end
		local id: string?, rec: any, liveSt: string = nil, nil, "ok"
		if not cameOnPurpose(p) then
			id, rec, liveSt = liveMatch(p)
		end
		local w, st = waitingSave(p)
		if not p.Parent then
			return
		end
		if liveSt == "failed" then
			-- (review 2026-12-20) the crew's match could not be read: never the saved copy in its place (the crew may still play it)
			offers[p] = nil
			remote:FireClient(p, "Retry")
		elseif id then
			offers[p] = { Kind = "live", Match = id }
			offered(p)
			-- in popup mode the saved copy is this same heist (a new heist drops the old one): its share on the card
			remote:FireClient(p, "Offer", card("live", rec, if popupOnly() then w else nil))
		elseif w then
			offers[p] = { Kind = "save", SaveId = w.Save.Id, Slot = w.Slot }
			offered(p)
			remote:FireClient(p, "Offer", card("save", nil, w))
		elseif st == "loading" then
			offers[p] = nil
			remote:FireClient(p, "Retry")
		else
			offers[p] = nil
			setWait(p, nil)
			remote:FireClient(p, "None")
		end
	end)
	if not okRun then
		warn("[RejoinOffer] ask: " .. tostring(err))
	end
	if p.Parent and p:GetAttribute("RejoinWait") == "check" then
		-- nothing known: the pads never wait on an outage (a failed read, Error); (fix review) a profile still Loading or
		-- Released keeps "check" (onJoin asks again the moment it lands; depart held those players anyway)
		local mode = PlayerData.Mode(p)
		if mode ~= "Loading" and mode ~= "Released" then
			setWait(p, nil)
		end
	end
	asking[p] = nil
end

-- LobbyService's ContinueSave (a BindableFunction under it): the saved heist goes on, as the pad would start it
local function continueFn(): BindableFunction?
	local ls = script.Parent:FindFirstChild("LobbyService")
	local f = ls and ls:FindFirstChild("ContinueSave")
	return if f and f:IsA("BindableFunction") then f else nil
end

local function continueSave(p: Player)
	local fn = continueFn()
	if not fn then
		refuse(p, "Can't reopen your heist right now: try again")
		return
	end
	local okI, ok, why = pcall(function()
		return (fn :: BindableFunction):Invoke(p)
	end)
	if okI and ok == true then
		offers[p] = nil
		busy[p] = nil
		remote:FireClient(p, "Going") -- depart put the trip's cover up
		return
	end
	if okI and why == "gone" then
		gone(p)
	else
		if not okI then
			warn("[RejoinOffer] ContinueSave: " .. tostring(ok))
		end
		refuse(p, if okI and type(why) == "string" then why else "Can't reopen your heist right now: try again")
	end
end

local function yes(p: Player)
	local o = offers[p]
	if not o or busy[p] or not inLobby(p) then
		return
	end
	if p:GetAttribute("PadName") ~= nil or p:GetAttribute("PadHold") ~= nil then
		refuse(p, "Step off the pad first")
		return
	end
	busy[p] = true
	-- (fix review) a REJOIN that comes back (a failed trip, a refusal) shows the card again before a new heist may drop it
	p:SetAttribute("RejoinSeen", nil)
	if o.Kind ~= "live" then
		continueSave(p)
		return
	end
	if o.Match == "studio" then -- the Studio fake: the cover, then the way back of a teleport that failed
		offers[p] = nil
		lobbyRemote:FireClient(p, "RejoinTeleport")
		remote:FireClient(p, "Going")
		task.delay(3, function()
			busy[p] = nil
			if p.Parent then
				LoopState.Notify(p, "Studio can't teleport: on Roblox servers this takes you back to your crew", "bad")
				lobbyRemote:FireClient(p, "DepartCancel")
			end
		end)
		return
	end
	-- read again: the card can be minutes old
	local id, _, liveSt = liveMatch(p)
	if liveSt == "failed" then
		refuse(p, "Couldn't reach your heist: try again") -- the offer stays
		return
	end
	if id ~= o.Match then
		-- the crew's match ended or died meanwhile: the saved copy goes on, if there is one
		local w, st = waitingSave(p)
		if w then
			LoopState.Notify(p, "Your crew's heist has ended: your saved copy goes on, solo", "info")
			continueSave(p)
		elseif st == "loading" then
			refuse(p, "Your progress is still loading: try again in a moment")
		else
			gone(p)
		end
		return
	end
	offers[p] = nil
	-- MainMenu's trip cover (movement off until it lands or comes back), with a longer late fallback than a pad's
	-- ("RejoinTeleport": 150 s, as MatchFlow.Rejoin's late retries can pass a minute)
	lobbyRemote:FireClient(p, "RejoinTeleport")
	remote:FireClient(p, "Going")
	LoopState.Notify(p, "Taking you back to your heist...", "info")
	local ok = MatchFlow.Rejoin(p, id :: string) -- yields: the travel save, the teleport and its retries
	busy[p] = nil
	if not ok and p.Parent then
		LoopState.Notify(p, "Couldn't reach your heist: try again", "bad")
		lobbyRemote:FireClient(p, "DepartCancel") -- the lobby comes back and the card asks again
	end
end

local function no(p: Player)
	local o = offers[p]
	if not o or busy[p] then
		return
	end
	busy[p] = true
	local w, st = waitingSave(p)
	if st == "loading" and (o.Kind == "save" or popupOnly()) then
		-- (review 2026-12-20) the saved copy cannot be marked done yet: not "closed" with the heist still kept (the card asks again)
		refuse(p, "Your progress is still loading: try again in a moment")
		return
	end
	if MatchFlow.CanTeleport() and not MatchFlow.ClearRejoinNow(p.UserId) then
		refuse(p, "Couldn't close it: try again") -- the rejoin record is still there
		return
	end
	local ok = true
	-- the offered save (or, in popup mode, the saved copy of the crew's match the card offered): emptied, its id marked done
	if w and ((o.Kind == "save" and w.Save.Id == o.SaveId) or (o.Kind == "live" and popupOnly())) then
		local okD, done = pcall(HeistSave.Delete, p, w.Slot)
		ok = okD and done == true
	end
	busy[p] = nil
	if ok then
		offers[p] = nil
		setWait(p, nil) -- (verify 2) the X is done: the pads are free at once
		remote:FireClient(p, "Closed")
	else
		refuse(p, "Couldn't close it: try again")
	end
end

remote.OnServerEvent:Connect(function(p: Player, kind: unknown)
	if typeof(kind) ~= "string" or THROTTLE[kind] == nil then
		return
	end
	if kind == "Shown" then
		-- (go-live audit 2026-12-20) the card is on screen: the pads are free, and a new heist now counts as X. (verify 2)
		-- never throttled (it only sets two attributes), and not while a REJOIN is being handled (yes() cleared it)
		if offers[p] and not busy[p] then
			p:SetAttribute("RejoinSeen", true)
			setWait(p, nil)
		end
		return
	end
	local now = os.clock()
	local t = lastAt[p]
	if not t then
		t = {}
		lastAt[p] = t
	end
	if now - ((t :: any)[kind] or -math.huge) < THROTTLE[kind] then
		if kind == "Ask" and not deferred[p] then
			-- (fix review) an Ask too soon is answered a moment later, not dropped (the card must not be lost to the throttle)
			deferred[p] = true
			task.delay(THROTTLE.Ask, function()
				deferred[p] = nil
				if p.Parent then
					ask(p)
				end
			end)
		end
		return
	end
	(t :: any)[kind] = now
	if kind == "Ask" then
		task.spawn(ask, p)
	elseif kind == "Yes" then
		task.spawn(yes, p)
	else
		task.spawn(no, p)
	end
end)

-- (go-live audit 2026-12-20) the join's look: the pads wait ("check") until it is known whether a heist waits, so a
-- player who taps PLAY at once never drops an unseen heist
local function onJoin(p: Player)
	setWait(p, "check")
	local t0 = os.clock()
	while p.Parent and not inLobby(p) and os.clock() - t0 < 60 do
		task.wait(0.5)
	end
	if p.Parent then
		ask(p)
	end
	-- (fix review) a profile still loading (another server's lock after a crash, up to LOCK_EXPIRE): the look again the
	-- moment it lands, so the card and the pad guard come before any new heist
	local waited = false
	local t1 = os.clock()
	while p.Parent and os.clock() - t1 < 200 do
		local mode = PlayerData.Mode(p)
		if mode ~= "Loading" and mode ~= "Released" then
			break
		end
		waited = true
		task.wait(1)
	end
	if waited and p.Parent then
		local t2 = os.clock()
		while asking[p] and os.clock() - t2 < 40 do
			task.wait(0.25)
		end
		ask(p)
	end
	if p.Parent and not asking[p] and p:GetAttribute("RejoinWait") == "check" then
		setWait(p, nil)
	end
end
Players.PlayerAdded:Connect(function(p)
	task.spawn(onJoin, p)
end)
for _, p in Players:GetPlayers() do
	task.spawn(onJoin, p)
end

-- a REJOIN teleport that kept failing late (after its retries): the lobby comes back, and the card asks again
MatchFlow.OnGiveUp(function(p: Player, kind: string)
	if kind == "rejoin" and p.Parent then
		busy[p] = nil
		lobbyRemote:FireClient(p, "DepartCancel")
	end
end)

Players.PlayerRemoving:Connect(function(p)
	offers[p] = nil
	busy[p] = nil
	asking[p] = nil
	lastAt[p] = nil
	blockToken[p] = nil
	deferred[p] = nil
end)
