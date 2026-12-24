--!strict
-- SocialPrompts (Agent A, 2026-11-29, record A-2026-11-29-favorite-community-prompts; user: "can you make it so in
-- strategic points during the gameplay you ask the player to favorite the game or join the group/community? for example
-- when you unlock a certain tool etc.."; vault note "Weekend Heist - Social Prompts"). Two moments, each opened with
-- Roblox's own prompt by StarterPlayerScripts/SocialPromptClient (no card of our own, no reward of any kind):
--   * Magnet: the Band Magnet is unlocked (ToolsOwned gains BandMagnet), the first time ever -> favorite the game
--     (AvatarEditorService:PromptSetFavorite). Seen flag AskFav_Magnet; FavDone once favorited (or already a favorite).
--   * Win: a heist is won (LoopState.OnCompleted), on the VICTORY results screen -> get notified about the next update
--     (user, 2026-11-29: no group for players, "make them activate notifications for next updates by making events"):
--     the RSVP prompt ("Notify me", SocialService:PromptRsvpToEventAsync) for the soonest upcoming Experience Event the
--     player has not answered, else Roblox's notifications opt-in (ExperienceNotificationService:PromptOptIn, 13+ only,
--     Roblox shows it at most once in 30 days). Events are made in the Creator Hub (Events); the client finds them.
--     Flags: Rsvp_<eventId> when an RSVP prompt was closed without an answer (Going / NotGoing are kept by Roblox),
--     AskOptIn_Win once the opt-in was shown.
-- Rules (the user's answers, 2026-11-29): once per account (per event for the RSVP); at most one prompt per server
-- session; a moment with no calm moment on the client stays open for later. Rewarding favourites is not allowed (vault
-- "Community Building"); notifications are never required to play (vault "Experience Notifications and Return Prompts").
-- The client picks the calm moment and reports back (Remotes.SocialPrompt, made here, "Result"); only a report for the
-- ask this script sent is trusted, and it can only set this player's own flags.
-- Saved flags need saved data: no ask while the save is Loading, ReadOnly, Error or Lost (it could repeat).
-- Studio test: this script's attribute DevOffer = "Magnet" or "Win" offers that moment to everyone now; DevIgnoreFlags =
-- true also skips the saved flags, the session cap and (on the client) the RSVP answers already given.
-- (A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; user: "applica tutto, fallo in modo non estremamente
-- disturbante ... tramite pop up ben fatti", then "per aver messo il gioco tra i preferiti dai buff temporanei e fallo anche
-- sapere nel pop up") the asks now come on our own small card first (Shared/NudgeCard; Roblox's prompt opens from its
-- button), and three more moments:
--   * Tutorial: the first heist's tutorial is done (the saved Tutorial reaches TutorialConfig.Version in this server) ->
--     the favorite card, in the heist. Seen flag AskFav_Tutorial. Magnet stays as the later favorite moment.
--     Favoriting (or a game already a favorite) gives the favorite buff once per account (Systems/Retention
--     GrantFavorite: +25% tokens for 15 min of heist time; the card says so). This replaces the 2026-11-29 rule "no
--     reward of any kind" for favorites (the user's call; likes stay without any reward).
--   * Tomorrow: back in the lobby after at least Lobby.TomorrowFromHeists finished heists, once per UTC day -> the COME BACK
--     TOMORROW card (tomorrow's daily reward); its NOTIFY ME opens the RSVP of the next event, else the opt-in.
--   * Invite: back in the lobby after at least Lobby.InviteFromHeists heists, once per UTC day, when Tomorrow is not due ->
--     the BRING YOUR CREW card; INVITE opens Roblox's invite prompt.
--   The lobby moments are offered when the player reaches the lobby (InLobby turns true, the save loaded); the client
--   waits for a calm lobby moment. One ask per server session as before (the lobby and each heist are separate servers).
--   Daily bookkeeping (asked today) is Systems/Retention's store, not Seen flags (64 at most).
--   DevOffer also takes "Tutorial", "Tomorrow" and "Invite".
-- (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts; user: "la maggior parte di queste cose dovrebbero essere
-- disponibili durante la partita ... show them in rotation every tot time, Favorites, Invite friends, Rate the game";
-- mockups approved 2026-12-14) one more moment, Rotation: the heist's rotating card. The client counts calm heist time
-- and asks (Want, Rotation, { kinds }) every RetentionConfig.Rotation.Every s; wantRotation picks the first kind this
-- player can have now (Favorite: not FavDone; Invite; Rate: not asked today in Systems/Retention's store) and offers it
-- like any ask (one open ask at a time; the server session's one-ask budget does not apply and is not used). Its result
-- uses the kind the server picked: Favorite as the other favorite moments (FavDone, the buff once per account), Rate
-- "Shown" marks the UTC day, Invite only logs. A win replaces an open rotating card like a favorite one.
--   Remotes.SocialPrompt "Esc" kind result: the Esc menu's side cards (client only) log what was pressed.
--   Studio: ReplicatedStorage attribute DevRotationEvery = s shortens the gap between rotating cards; DevSocialTest = true
--   skips the FavDone and rated-today checks (the client then opens no real prompt).
-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: "puoi aggiungere promemoria evento"; mockups approved
-- 2026-12-22) Rotation's first kind is Event: the reminder of the soonest Roblox event (once per UTC day, Retention's
-- "Event"; never an event whose RSVP prompt this player closed, Rsvp_<id>). Shown in this heist: the win opens no prompt
-- of its own. Logged as Event (the card) or Rsvp (Roblox's prompt opened). The lobby asks carry first: true every other
-- finished heist (on a phone the visit's one card is then the ask's, else the gem goal card's: LobbyGoalClient).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Systems = script.Parent:WaitForChild("Systems")
local PlayerData = require(Systems:WaitForChild("PlayerData")) :: any
local LoopState = require(Systems:WaitForChild("LoopState")) :: any
local Analytics = require(Systems:WaitForChild("Analytics")) :: any
local Retention = require(Systems:WaitForChild("Retention")) :: any -- (A, 2026-12-12)
local RetentionConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RetentionConfig")) :: any
local TutorialConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TutorialConfig")) :: any

local remote = Instance.new("RemoteEvent")
remote.Name = "SocialPrompt"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local MAGNET_TOOL = "BandMagnet"
local FLAG_FAV_MAGNET = "AskFav_Magnet"
local FLAG_FAV_DONE = "FavDone" -- favorited (or already a favorite): no favorite ask ever again
local FLAG_OPT_IN = "AskOptIn_Win" -- the notifications opt-in was shown once
local RSVP_PREFIX = "Rsvp_" -- + event id: its RSVP prompt was closed without an answer
local FLAG_FAV_TUTORIAL = "AskFav_Tutorial" -- (A, 2026-12-12) the favorite card after the tutorial was shown
local RESULTS = { Accepted = true, Declined = true, Dismissed = true, Shown = true, Already = true, Skipped = true }
-- (A, 2026-12-12) the moments and the kind of ask each one makes
local FAVORITE_MOMENTS = { Magnet = true, Tutorial = true }
local LOBBY_MOMENTS = { Tomorrow = true, Invite = true }
-- (A, 2026-12-14) the heist's rotating card's kinds, and the Esc side cards' log entries
local ROTATION_KINDS = { Event = true, Favorite = true, Invite = true, Rate = true }
local ESC_KINDS = { Tomorrow = true, Crew = true, Sides = true }
-- s an ask stays open here. The client's longest path (review 2026-12-12): 4 s, up to 240 s for a calm moment, a 12 s card
-- (its hover pause is capped at +20 s), one more wait and card after an Abort, then up to 120 s for Roblox's prompt
local PENDING_FOR = 900
local JOIN_GRACE = 10 -- s after joining: ToolsOwned being filled in (a rejoin) is not an unlock
local IS_STUDIO = RunService:IsStudio()

local shown: { [number]: boolean } = {} -- a prompt was shown to this UserId in this server session
local pending: { [number]: { moment: string, at: number, kind: string? } } = {} -- kind: a Rotation ask's
-- (review 2026-12-12) a favorite ask a win replaced: its Roblox prompt may already be open, so its answer still counts
local replaced: { [number]: { moment: string, at: number, kind: string? } } = {}
local eventShown: { [number]: boolean } = {} -- (A, 2026-12-22) the event reminder card showed in this server
local hadMagnet: { [Player]: boolean } = {}
local joinedAt: { [Player]: number } = {}

local function hasMagnet(player: Player): boolean
	local list = player:GetAttribute("ToolsOwned")
	if typeof(list) ~= "string" then
		return false
	end
	for _, entry in list:split(",") do
		if (entry:split(":")[1] or ""):match("^%s*(.-)%s*$") == MAGNET_TOOL then -- "BandMagnet" or "BandMagnet:2"
			return true
		end
	end
	return false
end

local function openAsk(uid: number): string?
	local p = pending[uid]
	if p and os.clock() - p.at < PENDING_FOR then
		return p.moment
	end
	return nil
end

-- the events whose RSVP prompt this player closed without answering (read from the save's Seen flags)
local function dismissedEvents(player: Player): { string }
	local list = {}
	local profile = PlayerData.Get(player)
	local seen = profile and profile.Seen
	if type(seen) == "table" then
		for id, on in seen do
			if on == true and type(id) == "string" and id:sub(1, #RSVP_PREFIX) == RSVP_PREFIX then
				table.insert(list, id:sub(#RSVP_PREFIX + 1))
			end
		end
	end
	return list
end

-- (A, 2026-12-22) an event's id from the client: digits only
local function eventFlag(id: any): string?
	return if type(id) == "string" and #id <= 24 and id:match("^%d+$") then RSVP_PREFIX .. id else nil
end

-- (A, 2026-12-22) phones: the social card or the gem goal card first, every other finished heist
local function askFirst(player: Player): boolean
	local stats = PlayerData.GetStats(player)
	local played = if type(stats) == "table" then tonumber(stats.HeistsPlayed) or 0 else 0
	return played == 0 or played % 2 == 1 -- 0: a heist left early
end

local function offer(player: Player, moment: string, force: boolean?, kind: string?)
	local uid = player.UserId
	if moment == "Win" and not force and eventShown[uid] then
		return -- (A, 2026-12-22) the reminder card asked already in this heist
	end
	local open = openAsk(uid)
	-- one ask at a time; a win replaces a Band Magnet ask still waiting for its calm moment (the match is over)
	local function blockedByOpen(): boolean
		return open ~= nil and not (moment == "Win" and (FAVORITE_MOMENTS[open] or open == "Rotation"))
	end
	-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; user approved: the win's prompt always) a card shown earlier on this
	-- server (the tutorial's favorite, a rotating card) no longer drops the win's RSVP / opt-in: Roblox limits those itself
	if not force then
		if (shown[uid] and moment ~= "Rotation" and moment ~= "Win") or blockedByOpen() then
			return
		end
		local mode = PlayerData.WaitForLoad(player, 15)
		if mode ~= "Cloud" and mode ~= "Memory" then
			return
		end
		if moment == "Magnet" and (PlayerData.IsSeen(player, FLAG_FAV_MAGNET) or PlayerData.IsSeen(player, FLAG_FAV_DONE)) then
			return
		end
		-- (A, 2026-12-12) the new moments' own rules
		if moment == "Tutorial" and (PlayerData.IsSeen(player, FLAG_FAV_TUTORIAL) or PlayerData.IsSeen(player, FLAG_FAV_DONE)) then
			return
		end
		if LOBBY_MOMENTS[moment] then
			if not Retention.WaitLoaded(player, 15) or Retention.AskedToday(player, moment) then
				return
			end
		end
		open = openAsk(uid) -- again after the wait
		if (shown[uid] and moment ~= "Rotation" and moment ~= "Win") or blockedByOpen() then
			return
		end
	end
	if not player.Parent then
		return
	end
	local prev = openAsk(uid)
	local prevKind = if prev then pending[uid].kind else nil
	if prev and moment == "Win" and (FAVORITE_MOMENTS[prev] or prev == "Rotation") then
		replaced[uid] = { moment = prev, at = os.clock(), kind = prevKind }
	end
	pending[uid] = { moment = moment, at = os.clock(), kind = kind }
	-- (A, 2026-12-14) the heist's rotating card: the kind the server picked, and what its card says
	if moment == "Rotation" then
		remote:FireClient(player, "Ask", moment, kind, {
			kind = kind,
			force = force == true,
			buff = if PlayerData.IsSeen(player, "FavBuff") then nil else RetentionConfig.Favorite.TokenBonus,
			buffMinutes = math.floor(RetentionConfig.Favorite.Seconds / 60 + 0.5),
			perFriend = RetentionConfig.FriendBonus.PerFriend,
		})
	elseif FAVORITE_MOMENTS[moment] then
		-- (A, 2026-12-12) the card tells the buff only while it is still to be had
		remote:FireClient(player, "Ask", moment, "Favorite", {
			force = force == true,
			buff = if PlayerData.IsSeen(player, "FavBuff") then nil else RetentionConfig.Favorite.TokenBonus,
			buffMinutes = math.floor(RetentionConfig.Favorite.Seconds / 60 + 0.5),
		})
	elseif moment == "Tomorrow" then
		remote:FireClient(player, "Ask", moment, "Tomorrow", {
			force = force == true,
			optIn = force == true or not PlayerData.IsSeen(player, FLAG_OPT_IN),
			dismissed = dismissedEvents(player),
			first = askFirst(player),
		})
	elseif moment == "Invite" then
		remote:FireClient(player, "Ask", moment, "Invite", {
			force = force == true,
			first = askFirst(player),
			perFriend = RetentionConfig.FriendBonus.PerFriend,
		})
	else
		remote:FireClient(player, "Ask", moment, "Notify", {
			force = force == true,
			optIn = force == true or not PlayerData.IsSeen(player, FLAG_OPT_IN),
			dismissed = dismissedEvents(player),
		})
	end
end

-- (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts) the heist's rotating card: the client asks for the next
-- one (Want, Rotation, { kinds in its order that it can show }); the first one this player can have now becomes the ask.
-- At most one per RetentionConfig.Rotation.Every - 30 s per player, in a heist only, never while another ask is open.
local lastRotation: { [number]: number } = {}
local function devTest(): boolean
	return IS_STUDIO and ReplicatedStorage:GetAttribute("DevSocialTest") == true
end
local function rotationGap(): number
	local dev = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevRotationEvery") else nil
	if typeof(dev) == "number" and dev > 0 then
		return dev * 0.8
	end
	return RetentionConfig.Rotation.Every - 30
end
local function wantRotation(player: Player, kinds: any, eventId: any)
	if type(kinds) ~= "table" or #kinds < 1 or #kinds > 4 then
		return
	end
	if player:GetAttribute("InGame") ~= true or player:GetAttribute("InLobby") == true then
		return
	end
	local step = player:GetAttribute("TutStep") -- (review 2026-12-14) never during the tutorial
	if typeof(step) == "number" and step > 0 then
		return
	end
	local uid = player.UserId
	local last = lastRotation[uid]
	local gap = rotationGap()
	-- (A, 2026-12-22; user approved) the like card after the heist's first tool: its own shorter gap, and an ask it cannot
	-- have today must not use up the rotation's turn
	if eventId == "tool" and #kinds == 1 and kinds[1] == "Rate" then
		local owned = player:GetAttribute("ToolsOwned")
		if type(owned) ~= "string" or not owned:find(",", 1, true) then
			return
		end
		if not devTest() and (not Retention.WaitLoaded(player, 10) or Retention.AskedToday(player, "Rate")) then
			return
		end
		gap = math.min(gap * 0.6, RetentionConfig.Rotation.AfterTool.Gap - 15)
		last = lastRotation[uid] -- again after the wait
	end
	if (last and os.clock() - last < gap) or openAsk(uid) then
		return
	end
	lastRotation[uid] = os.clock() -- before the waits: one want at a time
	local mode = PlayerData.WaitForLoad(player, 10)
	if (mode ~= "Cloud" and mode ~= "Memory") or not player.Parent then
		return
	end
	local dev = devTest()
	for _, k in kinds do
		if type(k) == "string" and ROTATION_KINDS[k] then
			local ok = true
			if k == "Favorite" then
				ok = dev or not PlayerData.IsSeen(player, FLAG_FAV_DONE)
			elseif k == "Rate" then
				ok = dev or (Retention.WaitLoaded(player, 10) and not Retention.AskedToday(player, "Rate"))
			elseif k == "Event" then -- (A, 2026-12-22)
				local flag = eventFlag(eventId)
				ok = dev or (Retention.WaitLoaded(player, 10) and not Retention.AskedToday(player, "Event")
					and not (flag ~= nil and PlayerData.IsSeen(player, flag)))
			end
			if ok then
				offer(player, "Rotation", false, k)
				return
			end
		end
	end
end

-- (A, 2026-12-14) the Esc menu's side cards (client only): what was pressed, for the funnel; one log per 2 s at most
local escLogAt: { [number]: number } = {}
-- (A, 2026-12-22) the event reminder card's result: its day is done, the win asks no more in this server; Roblox's prompt
-- closed with no answer: never again for that event. Returns the kind to log
local function eventResult(player: Player, result: string, eventId: any): string
	local flag = eventFlag(eventId)
	if result ~= "Skipped" then
		eventShown[player.UserId] = true
		Retention.MarkAsked(player, "Event")
		if flag and result == "Dismissed" then
			PlayerData.MarkSeen(player, flag)
		end
	end
	return if flag then "Rsvp" else "Event"
end
local function logEsc(player: Player, kind: any, result: any)
	if type(kind) ~= "string" or not ESC_KINDS[kind] or type(result) ~= "string" or not RESULTS[result] then
		return
	end
	local uid = player.UserId
	if os.clock() - (escLogAt[uid] or -math.huge) < 2 then
		return
	end
	escLogAt[uid] = os.clock()
	Analytics.Custom(player, "SocialPrompt", { "Esc", kind, result })
end

remote.OnServerEvent:Connect(function(player: Player, what: any, moment: any, result: any, kind: any, eventId: any)
	if what == "Want" then -- (A, 2026-12-14)
		if moment == "Rotation" then
			task.spawn(wantRotation, player, result, kind)
		end
		return
	elseif what == "Esc" then
		logEsc(player, moment, result)
		return
	end
	if what ~= "Result" or type(moment) ~= "string" or type(result) ~= "string" or not RESULTS[result] then
		return
	end
	local uid = player.UserId
	if openAsk(uid) ~= moment then
		-- a favorite ask a win replaced while its Roblox prompt was open: the favorite answer still counts
		local r = replaced[uid]
		if r and r.moment == moment and os.clock() - r.at < PENDING_FOR and result ~= "Skipped" then
			replaced[uid] = nil
			-- (review 2026-12-14) a replaced rotating card that was not a favorite one: only a late rating prompt counts
			if moment == "Rotation" and r.kind ~= "Favorite" then
				local logged = if r.kind == "Event" then eventResult(player, result, eventId) else tostring(r.kind)
				Analytics.Custom(player, "SocialPrompt", { "Rotation", logged, result })
				if r.kind == "Rate" then -- (A, 2026-12-22) any answer counts for the day
					Retention.MarkAsked(player, "Rate")
				end
				return
			end
			Analytics.Custom(player, "SocialPrompt", { moment, "Favorite", result })
			if moment ~= "Rotation" then -- (A, 2026-12-14) a rotating favorite card has no Seen flag of its own
				PlayerData.MarkSeen(player, if moment == "Tutorial" then FLAG_FAV_TUTORIAL else FLAG_FAV_MAGNET)
			end
			if result == "Accepted" or result == "Already" then
				PlayerData.MarkSeen(player, FLAG_FAV_DONE)
				Retention.GrantFavorite(player)
			end
		end
		return -- not the ask we sent
	end
	local rotKind = pending[uid] and pending[uid].kind -- (A, 2026-12-14) the kind the server picked, not the client's word
	pending[uid] = nil
	-- (A, 2026-12-14) the heist's rotating card: no session budget, no Seen flag but FavDone; Rate counts for its UTC day
	if moment == "Rotation" then
		local logged = if rotKind == "Event" then eventResult(player, result, eventId)
			elseif rotKind == "Invite" and eventId == "friend" then "InviteFriend" -- (A, 2026-12-22) the card with a friend's name
			else rotKind or "None"
		Analytics.Custom(player, "SocialPrompt", { "Rotation", logged, result })
		if rotKind == "Favorite" and (result == "Accepted" or result == "Already") then
			PlayerData.MarkSeen(player, FLAG_FAV_DONE)
			Retention.GrantFavorite(player)
		elseif rotKind == "Rate" and result ~= "Skipped" then -- (A, 2026-12-22; user approved) once per UTC day whatever the answer:
			-- closed or left alone it came back at the next heist's first tool and took that heist's invites
			Retention.MarkAsked(player, "Rate")
		end
		return
	end
	if FAVORITE_MOMENTS[moment] then
		kind = "Favorite"
	elseif moment == "Invite" then
		kind = if kind == "None" then "None" elseif eventId == "friend" then "InviteFriend" else "Invite"
	elseif kind ~= "Rsvp" and kind ~= "OptIn" and kind ~= "Card" then
		kind = "None"
	end
	Analytics.Custom(player, "SocialPrompt", { moment, kind, result })
	if result == "Skipped" then
		-- (A, 2026-12-12) a lobby card with nothing to open today (kind None: no event and no opt-in, the daily claimable
		-- now, or invites not allowed): its day is done, and Tomorrow hands over to Invite
		if LOBBY_MOMENTS[moment] and kind == "None" then
			Retention.MarkAsked(player, moment)
			if moment == "Tomorrow" then
				task.spawn(function()
					local stats = PlayerData.GetStats(player)
					local played = if type(stats) == "table" then tonumber(stats.HeistsPlayed) or 0 else 0
					if played >= RetentionConfig.Lobby.InviteFromHeists and not Retention.AskedToday(player, "Invite") then
						offer(player, "Invite")
					end
				end)
			end
		end
		return -- no calm moment, nothing to ask, or the prompt failed: this moment stays open for a later time
	end
	if result ~= "Already" then
		shown[uid] = true
	end
	-- (A, 2026-12-12) a lobby card counts for its UTC day, whatever the answer
	if LOBBY_MOMENTS[moment] then
		Retention.MarkAsked(player, moment)
	end
	if kind == "Favorite" then
		PlayerData.MarkSeen(player, if moment == "Tutorial" then FLAG_FAV_TUTORIAL else FLAG_FAV_MAGNET)
		if result == "Accepted" or result == "Already" then
			PlayerData.MarkSeen(player, FLAG_FAV_DONE)
			Retention.GrantFavorite(player) -- (A, 2026-12-12) once per account
		end
	elseif kind == "OptIn" then
		PlayerData.MarkSeen(player, FLAG_OPT_IN)
	elseif kind == "Rsvp" and result == "Dismissed" and type(eventId) == "string" and eventId:match("^%d+$") and #eventId <= 24 then
		PlayerData.MarkSeen(player, RSVP_PREFIX .. eventId)
	end
end)

-- (A, 2026-12-12) Tutorial: the saved tutorial finished while in this server (a first heist)
local function watchTutorial(player: Player)
	local mode = PlayerData.WaitForLoad(player, 30)
	if mode ~= "Cloud" and mode ~= "Memory" then
		return
	end
	local function done(): boolean
		local p = PlayerData.Get(player)
		return p ~= nil and (tonumber(p.Tutorial) or 0) >= (tonumber(TutorialConfig.Version) or 1)
	end
	task.wait(5) -- TutorialSystem's Studio reset (STUDIO_ALWAYS_TUTORIAL / DevResetTutorial) comes right after the load
	if done() then
		return -- finished before: not this server's moment
	end
	while player.Parent and not done() do
		task.wait(1)
	end
	if player.Parent and player:GetAttribute("InGame") == true then
		offer(player, "Tutorial")
	end
end

-- (A, 2026-12-12) Tomorrow / Invite: reaching the lobby after finished heists
local lobbyOffered: { [Player]: boolean } = {}
local function lobbyMoment(player: Player)
	if lobbyOffered[player] or player:GetAttribute("InLobby") ~= true then
		return
	end
	lobbyOffered[player] = true
	local mode = PlayerData.WaitForLoad(player, 20)
	if (mode ~= "Cloud" and mode ~= "Memory") or not player.Parent then
		return
	end
	local stats = PlayerData.GetStats(player)
	local played = if type(stats) == "table" then tonumber(stats.HeistsPlayed) or 0 else 0
	if not Retention.WaitLoaded(player, 15) then
		return
	end
	-- (A, 2026-12-22; user approved) or a heist left early after 5 active minutes today
	local early = (tonumber(player:GetAttribute("GiftPlay")) or 0) >= RetentionConfig.Lobby.TomorrowAfterPlay
	if (played >= RetentionConfig.Lobby.TomorrowFromHeists or early) and not Retention.AskedToday(player, "Tomorrow") then
		offer(player, "Tomorrow")
	elseif played >= RetentionConfig.Lobby.InviteFromHeists and not Retention.AskedToday(player, "Invite") then
		offer(player, "Invite")
	end
end

local function watch(player: Player)
	joinedAt[player] = os.clock()
	hadMagnet[player] = hasMagnet(player)
	task.spawn(watchTutorial, player)
	player:GetAttributeChangedSignal("InLobby"):Connect(function()
		if player:GetAttribute("InLobby") == true then
			task.spawn(lobbyMoment, player)
		end
	end)
	if player:GetAttribute("InLobby") == true then
		task.spawn(lobbyMoment, player)
	end
	player:GetAttributeChangedSignal("ToolsOwned"):Connect(function()
		local has = hasMagnet(player)
		if has and not hadMagnet[player] and os.clock() - (joinedAt[player] or 0) > JOIN_GRACE then
			task.spawn(offer, player, "Magnet")
		end
		hadMagnet[player] = has
	end)
end
Players.PlayerAdded:Connect(watch)
for _, p in Players:GetPlayers() do
	watch(p)
end
Players.PlayerRemoving:Connect(function(p)
	hadMagnet[p] = nil
	joinedAt[p] = nil
	lobbyOffered[p] = nil
	pending[p.UserId] = nil
	replaced[p.UserId] = nil
	eventShown[p.UserId] = nil
	lastRotation[p.UserId] = nil
	escLogAt[p.UserId] = nil
end)

LoopState.OnCompleted(function()
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("InGame") == true and p:GetAttribute("InLobby") ~= true then
			task.spawn(offer, p, "Win")
		end
	end
end)

-- (A, 2026-12-22, record A-2026-12-22-social-popups) the player attribute HeistKept: this heist is kept when the player closes the
-- game now (Systems/HeistSave, as its collect decides; the REJOIN card goes on from it). Read by the line over the Esc menu
task.spawn(function()
	local HeistSave: any = nil
	while true do
		task.wait(2)
		for _, p in Players:GetPlayers() do
			local kept = false
			if p:GetAttribute("InGame") == true and p:GetAttribute("InLobby") ~= true then
				HeistSave = HeistSave or require(Systems:WaitForChild("HeistSave"))
				local step = p:GetAttribute("TutStep")
				kept = HeistSave.EngineOn() and HeistSave.Running(p) ~= nil and not (type(step) == "number" and step > 0)
					and p:GetAttribute("OutAt") == nil and p:GetAttribute("Eliminated") ~= true
					and not LoopState.IsCompleted()
			end
			if p.Parent and (p:GetAttribute("HeistKept") == true) ~= kept then
				p:SetAttribute("HeistKept", if kept then true else nil)
			end
		end
	end
end)

if IS_STUDIO then
	script:GetAttributeChangedSignal("DevOffer"):Connect(function()
		local m = script:GetAttribute("DevOffer")
		if m ~= "Magnet" and m ~= "Win" and m ~= "Tutorial" and m ~= "Tomorrow" and m ~= "Invite" then
			return
		end
		script:SetAttribute("DevOffer", nil)
		local force = script:GetAttribute("DevIgnoreFlags") == true
		for _, p in Players:GetPlayers() do
			task.spawn(offer, p, m :: string, force)
		end
	end)
end
