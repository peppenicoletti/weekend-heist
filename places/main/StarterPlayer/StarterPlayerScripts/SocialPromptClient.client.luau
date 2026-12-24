--!strict
-- SocialPromptClient (Agent A, 2026-11-29, record A-2026-11-29-favorite-community-prompts; vault note "Weekend Heist -
-- Social Prompts"): opens Roblox's own prompts when ServerScriptService/SocialPrompts asks (Remotes.SocialPrompt "Ask"),
-- at a calm moment, and reports what happened.
-- (A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; user: "applica tutto, fallo in modo non estremamente
-- disturbante, devono essere introdotte in modo scorrevole col gameplay, tramite pop up ben fatti", then "per aver messo il
-- gioco tra i preferiti dai buff temporanei e fallo anche sapere nel pop up") every ask except the win's now shows our own
-- small card first (Shared/NudgeCard: slides in at the right edge, 12 s, X to close); Roblox's prompt opens only from
-- the card's button (or F / the gamepad's View button). This replaces the 2026-11-29 "Roblox prompt directly".
--   * Magnet (the Band Magnet unlocked) and Tutorial (the first heist's tutorial just done) -> the HAVING FUN? card ->
--     favorite the game. Its gold line names the favorite buff while the account can still get it ("FAVORITE: +25% TOKENS
--     15 MIN", the server's numbers). A game that is a favorite already shows nothing (Already: the server gives the buff).
--     4 s after the ask, the first moment that stays calm for 2 s, within 180 s: in the heist; no tutorial step (TutStep >
--     0); no cutscene (Scriptable camera, InCutscene, EventCutscene); no event running (EventState Phase); not downed;
--     the match not over; 3 s after the last notice; Roblox's Esc menu closed; and no window open (WINDOWS, or a
--     WH_ResultsCover_ screen). The card leaves early if one of those (but the notice gap and the Esc menu) turns false,
--     and comes back once at the next calm moment.
--   * Tomorrow (back in the lobby after a heist, once a day) -> the COME BACK TOMORROW card with tomorrow's daily reward
--     (DailyConfig.Show of DailyDay); NOTIFY ME opens the RSVP of the soonest event this player has not answered nor
--     closed before, else Roblox's notifications opt-in. Nothing to open (no event, opt-in not allowed) or the daily is
--     claimable now: no card (Skipped, kind None: the server marks the day and may offer Invite instead).
--   * Invite (back in the lobby, from the 2nd heist, once a day) -> the BRING YOUR CREW card (+10% tokens per friend in
--     the crew) -> Roblox's invite prompt (only when CanSendGameInviteAsync says yes).
--     Lobby moments: 4 s after the ask, the first lobby moment calm for 2 s, within 240 s: the lobby HUD (WH_LobbyTop) on
--     for 6 s (after the loading screen; the daily window's auto-open and the banked toast first), no cutscene, not on a
--     heist pad, no window open, 3 s after the last notice, the Esc menu closed.
--   * Win (a heist won) -> notifications for the next update (user 2026-11-29), as before with no card: on the VICTORY
--     results screen (PlayerGui.WH_Ending.Results), 2.5 s after it shows, within 120 s: the RSVP prompt for the soonest
--     upcoming Experience Event not answered nor closed before; else Roblox's notifications opt-in.
-- Results: Accepted, Declined (also our card's X), Dismissed (RSVP closed without an answer, or our card ran out of
-- time), Shown (the opt-in closed; Roblox does not say whether it was accepted), Already (already a favorite) or Skipped
-- (no calm moment, nothing to ask, or the prompt failed: the server keeps the moment open). A newer ask replaces one
-- still waiting.
-- (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts; mockups approved 2026-12-14) two more parts, at the end of
-- this script: the Esc menu's side cards (COME BACK TOMORROW and BRING YOUR CREW beside Roblox's menu, clickable for a few
-- seconds after it closes) and the heist's rotating card (every 6 min of calm play: HAVING FUN? favorite, BRING YOUR CREW
-- invite, ENJOYING THE HEIST? Roblox's rating prompt; the server's "Rotation" ask, rotationAsk). No other card while the
-- side cards take clicks (escLive), nor while a Roblox prompt of ours is open. Studio: ReplicatedStorage attribute
-- DevSocialTest = true shows every rotating card and Esc side card with its button, and their buttons open no real prompt
-- (a press only prints; the older cards still open theirs); DevRotationEvery = s runs the rotation faster.
-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: "puoi aggiungere promemoria evento"; mockups approved
-- 2026-12-22) the rotation's first card is now Event: the soonest Roblox event this player has not answered (its name, its
-- emoji on the badge, STARTS IN N DAYS!), REMIND ME opens Roblox's RSVP prompt. No event to answer: the next kind. The
-- invite cards say the referral gems too. On phones a lobby ask with data.first has this visit's one card (attribute
-- LobbyAskFirst: LobbyGoalClient waits). Studio: DevHoloEvent (below) also fakes the event of this card.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AvatarEditorService = game:GetService("AvatarEditorService")
local SocialService = game:GetService("SocialService")
local ExperienceNotificationService = game:GetService("ExperienceNotificationService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local pg = player:WaitForChild("PlayerGui")
local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("SocialPrompt", math.huge) :: RemoteEvent
local Shared = ReplicatedStorage:WaitForChild("Shared")
local NudgeCard = require(Shared:WaitForChild("NudgeCard")) :: any
local Device = require(Shared:WaitForChild("Device")) :: any -- (review 2026-12-14) the Esc side cards: gamepad
local RetentionConfig = require(Shared:WaitForChild("RetentionConfig")) :: any
local DailyConfig = require(Shared:WaitForChild("DailyConfig")) :: any
local NextGift = require(Shared:WaitForChild("NextGift")) :: any -- (A, 2026-12-22) the line over the Esc menu
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; vault note "Weekend Heist - Prompt Pacing") every card here waits on
-- the shared gate at Ask priority (Shared/PromptGate: one automatic pop-up at a time, 8 s after any pop-up, 10 s after a
-- reward, a first session only after its first earnings after the tutorial); the heist shows at most HEIST_ASKS cards and
-- a rotating kind left to time out ROT_IGNORED times stays away for that heist; the win's prompt comes RESULTS_FOR s after
-- the results show and NATIVE_GAP s after any other Roblox prompt, even when this server showed a card before.
local Gate = require(Shared:WaitForChild("PromptGate")) :: any

-- the ScreenGuis that are a window or a full-screen scene while Enabled (2026-11-29, measured in Play; WH_Revive added
-- 2026-12-12); a new window missing here only means the card could show over it
local WINDOWS = {
	FolkUpgrade = true, WH_FurnaceUpgrade = true, WH_GameSettings = true, WH_LobbySettings = true, WH_LobbyHeist = true,
	WH_LobbyTalents = true, WH_LobbyShop = true, WH_LobbyRobux = true, WH_Daily = true, WH_Wheel = true, WH_WheelPrize = true,
	WH_Intro = true, WH_Cutscene = true, WH_Ending = true, WH_TutorialSpot = true, WH_Revive = true,
}
local COVER_PREFIX = "WH_ResultsCover_"
local FIRST_WAIT = 4
local CALM_FOR = 2
local CALM_WITHIN = 180
local LOBBY_WITHIN = 240
local LOBBY_SETTLE = 6 -- s in the lobby before a card (the daily window's auto-open and the banked toast come first)
local RESULTS_FOR = 4 -- (A, 2026-12-15) s after the VICTORY results show: the count-up first (was 2.5)
local NATIVE_GAP = 60 -- (A, 2026-12-15) s after another Roblox prompt before the win's
local TUTORIAL_WITHIN = 600 -- (A, 2026-12-15) the tutorial's favorite waits for the first earnings after it
local HEIST_ASKS = 3 -- (A, 2026-12-15) cards in one heist at most: then the rotation stops
local ROT_IGNORED = 2 -- (A, 2026-12-15) a rotating kind that timed out this often stays away in this heist
local RESULTS_WITHIN = 120
local PROMPT_WAIT = 120
local FAVORITE_MOMENTS = { Magnet = true, Tutorial = true }
local LOBBY_MOMENTS = { Tomorrow = true, Invite = true }

local lastNotice = 0
-- (review 2026-12-12) a Roblox prompt of ours is open, or the VICTORY screen's INVITE FRIENDS prompt (ResultsPanel sets
-- InvitePromptOpen): the Win ask waits, so two system prompts never stack. (review 2026-12-14: moved up here; calm() and
-- lobbyCalm() wait for it too, the Esc side cards' prompts being new ways to open one)
local promptBusy = false
local busyEnd: (() -> ())? = nil
-- (A, 2026-12-15) the shared gate knows a Roblox prompt of ours is open (PromptGate.nativeBegin)
local function setBusy(on: boolean)
	promptBusy = on
	if on and not busyEnd then
		busyEnd = Gate.nativeBegin()
	elseif not on and busyEnd then
		local stop = busyEnd
		busyEnd = nil
		stop()
	end
end
local function systemPromptOpen(): boolean
	return promptBusy or Gate.nativeOpen() -- (InvitePromptOpen included)
end
local heistCards = 0 -- (A, 2026-12-15) cards shown in this heist (HEIST_ASKS)
local escLive = false -- (A, 2026-12-14) the Esc menu's side cards are up and take clicks: no other card meanwhile
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	lastNotice = os.clock()
end)
local lobbySince = os.clock()
player:GetAttributeChangedSignal("InLobby"):Connect(function()
	if player:GetAttribute("InLobby") == true then
		lobbySince = os.clock()
	end
end)

local function matchOver(): boolean
	local ls = ReplicatedStorage:FindFirstChild("LoopState")
	return ls ~= nil and ls:GetAttribute("Completed") == true
end

-- (A, 2026-12-15) the shared gate's list: WINDOWS above and WH_LobbyClasses, plus every kit window (PromptGate)
local function windowOpen(): boolean
	return Gate.windowOpen()
end

local function sceneOn(): boolean
	local cam = workspace.CurrentCamera
	return (cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable) or player:GetAttribute("InCutscene") == true
		or player:GetAttribute("EventCutscene") == true
end

-- in the heist, something that must not have a card over it (the card leaves)
local function heistBlocked(): boolean
	if player:GetAttribute("InGame") ~= true or player:GetAttribute("InLobby") == true then
		return true
	end
	local step = player:GetAttribute("TutStep")
	if typeof(step) == "number" and step > 0 then
		return true
	end
	if sceneOn() or player:GetAttribute("Downed") == true then
		return true
	end
	local es = ReplicatedStorage:FindFirstChild("EventState")
	local phase = es and es:GetAttribute("Phase")
	if phase ~= nil and phase ~= "Idle" then
		return true
	end
	return matchOver() or windowOpen()
end

-- (A, 2026-12-15) the notice gap is the shared gate's now (8 s after any pop-up, 10 s after a reward: PromptGate)
local function calm(): boolean
	return not heistBlocked() and not GuiService.MenuIsOpen and not escLive and not systemPromptOpen()
		and Gate.free(Gate.P.Ask)
end

-- in the lobby, the same idea
local hudOnAt: number? = nil -- when the lobby HUD last came on (the loading screen and the menu keep it off)
local function lobbyBlocked(): boolean
	if player:GetAttribute("InLobby") ~= true or sceneOn() then
		return true
	end
	local top = pg:FindFirstChild("WH_LobbyTop")
	if top and top:IsA("ScreenGui") and not top.Enabled then
		hudOnAt = nil
		return true -- the loading screen, the main menu or a scene has the lobby HUD off
	end
	hudOnAt = hudOnAt or os.clock()
	return player:GetAttribute("PadName") ~= nil or windowOpen()
end

local function lobbyCalm(): boolean
	return not lobbyBlocked() and os.clock() - lobbySince >= LOBBY_SETTLE and os.clock() - (hudOnAt or os.clock()) >= LOBBY_SETTLE
		and not GuiService.MenuIsOpen and not escLive and not systemPromptOpen() and Gate.free(Gate.P.Ask)
end

local function notLobby(): boolean
	return player:GetAttribute("InLobby") ~= true
end

-- (B, 2026-12-19, phone UI; user: the screen is too full on phones) a phone's lobby visit shows one automatic card
-- (Shared/PromptGate.lobbyCards: the daily window, the gem goal card, COME BACK TOMORROW or BRING YOUR CREW): one showed
-- already. The ask is then Skipped (kind Card): the server keeps it for a later lobby visit
local function lobbyTaken(): boolean
	return Device.compact() and Gate.lobbyCards() > 0
end

local function resultsUp(): boolean
	local g = pg:FindFirstChild("WH_Ending")
	local r = g and g:FindFirstChild("Results")
	return g ~= nil and g:IsA("ScreenGui") and g.Enabled and r ~= nil and r:IsA("GuiObject") and r.Visible
end

local current = 0 -- the ask being handled; a newer one replaces it

-- waits until test() has held for hold s (checked 4 times a second), within s; false when replaced or out of time
local function waitFor0(my: number, test: () -> boolean, hold: number, within: number, abort: (() -> boolean)?): boolean
	local stop = os.clock() + within
	local since: number? = nil
	while my == current and os.clock() < stop do
		if abort and abort() then
			return false
		end
		if test() then
			since = since or os.clock()
			if os.clock() - (since :: number) >= hold then
				return true
			end
		else
			since = nil
		end
		task.wait(0.25)
	end
	return false
end
-- (A, 2026-12-15) while an ask waits, a lower priority (the Robux slots) waits for it (PromptGate.enter)
local function waitFor(my: number, test: () -> boolean, hold: number, within: number, abort: (() -> boolean)?): boolean
	local gid = Gate.enter(Gate.P.Ask)
	local ok = waitFor0(my, test, hold, within, abort)
	Gate.leave(gid)
	return ok
end

-- (B, 2026-11-30, record B-2026-11-30-two-places) the game's page is the lobby place's (the start place): in the heist
-- place game.PlaceId would be the heist place's
local GAME_PLACE = require(Shared:WaitForChild("PlaceRole")).LobbyPlace()

local function isFavorite(): boolean
	local okG, fav = pcall(function()
		return AvatarEditorService:GetFavoriteAsync(GAME_PLACE, Enum.AvatarItemType.Asset)
	end)
	return okG and fav == true
end

local function favorite(): string
	if isFavorite() then
		return "Already"
	end
	local result: Enum.AvatarPromptResult? = nil
	local conn = AvatarEditorService.PromptSetFavoriteCompleted:Connect(function(r: Enum.AvatarPromptResult)
		result = r
	end)
	setBusy(true)
	local okP = pcall(function()
		AvatarEditorService:PromptSetFavorite(GAME_PLACE, Enum.AvatarItemType.Asset, true)
	end)
	if not okP then
		setBusy(false)
		conn:Disconnect()
		return "Skipped"
	end
	local stop = os.clock() + PROMPT_WAIT
	while result == nil and os.clock() < stop do
		task.wait(0.2)
	end
	setBusy(false)
	conn:Disconnect()
	return if result == Enum.AvatarPromptResult.Success then "Accepted" else "Declined"
end

-- the soonest upcoming (or running) event to ask about: not answered and not closed before (force: any)
local function eventToAsk(dismissed: { [string]: boolean }, force: boolean): string?
	local ok, events = pcall(function()
		return SocialService:GetUpcomingExperienceEventsAsync()
	end)
	if not ok or type(events) ~= "table" then
		return nil
	end
	for _, e in events do -- soonest first
		if type(e) == "table" and e.HasEnded ~= true and e.Id ~= nil then
			local id = tostring(e.Id)
			if force or (e.UserRsvpStatus == Enum.RsvpStatus.None and not dismissed[id]) then
				return id
			end
		end
	end
	return nil
end

local function rsvp(id: string): string
	setBusy(true)
	local ok, status = pcall(function()
		return SocialService:PromptRsvpToEventAsync(id)
	end)
	setBusy(false)
	if not ok then
		return "Skipped"
	end
	if status == Enum.RsvpStatus.Going then
		return "Accepted"
	elseif status == Enum.RsvpStatus.NotGoing then
		return "Declined"
	end
	return "Dismissed"
end

local function canOptIn(): boolean
	local okC, can = pcall(function()
		return ExperienceNotificationService:CanPromptOptInAsync()
	end)
	return okC and can == true -- false: under 13, notifications already on, or asked in the last 30 days
end

local function optIn(): string
	if not canOptIn() then
		return "Skipped"
	end
	local closed = false
	local conn = ExperienceNotificationService.OptInPromptClosed:Connect(function()
		closed = true
	end)
	setBusy(true)
	local okP = pcall(function()
		ExperienceNotificationService:PromptOptIn()
	end)
	if not okP then
		setBusy(false)
		conn:Disconnect()
		return "Skipped"
	end
	local stop = os.clock() + PROMPT_WAIT
	while not closed and os.clock() < stop do
		task.wait(0.2)
	end
	setBusy(false)
	conn:Disconnect()
	return "Shown"
end

-- "Shown": Roblox no longer says who was invited (GameInvitePromptClosed's recipientIds is always empty: SocialService
-- reference; review 2026-12-12). Real invites are measured by ReferredByPlayerId arrivals (Analytics "Referral" Joined).
-- (A, 2026-12-22; user: "invito con il nome dell'amico", mockup approved) friend: the prompt is for that friend
local function invite(friend: any): string
	local closed = false
	local conn = SocialService.GameInvitePromptClosed:Connect(function(sender: Player)
		if sender == player then
			closed = true
		end
	end)
	setBusy(true)
	local okP = pcall(function()
		if friend then
			local options = Instance.new("ExperienceInviteOptions")
			options.InviteUser = friend.id
			SocialService:PromptGameInvite(player, options)
		else
			SocialService:PromptGameInvite(player)
		end
	end)
	if not okP then
		setBusy(false)
		conn:Disconnect()
		return "Skipped"
	end
	local stop = os.clock() + PROMPT_WAIT
	while not closed and os.clock() < stop do
		task.wait(0.2)
	end
	setBusy(false)
	conn:Disconnect()
	return "Shown"
end

local function dismissedOf(data: { [string]: any }): { [string]: boolean }
	local dismissed: { [string]: boolean } = {}
	if type(data.dismissed) == "table" then
		for _, id in data.dismissed do
			dismissed[tostring(id)] = true
		end
	end
	return dismissed
end

-- the win's ask: an event RSVP, else the notifications opt-in; returns result, kind, event id
local function notify(data: { [string]: any }): (string, string, string?)
	local id = eventToAsk(dismissedOf(data), data.force == true)
	if id then
		return rsvp(id), "Rsvp", id
	end
	if data.optIn == true then
		return optIn(), "OptIn", nil
	end
	return "Skipped", "None", nil
end

-- our card, once more at the next calm moment when something interrupted it; the card's answer
local function card(my: number, o: { [string]: any }, lobby: boolean): string
	o.Seconds = RetentionConfig.Card.Seconds
	o.Where = if lobby then "lobby" else "heist"
	o.Abort = function()
		return my ~= current or (if lobby then lobbyBlocked() else heistBlocked())
	end
	-- (review 2026-12-12) something that started during the web calls before the card (favorite, events, invites) holds
	-- it back without using a try: the card never flashes in and out
	local tries, waits = 0, 0
	local mine = false -- (B, 2026-12-19, phone UI) this ask's lobby card showed (coming back once is the same card)
	while tries < 2 and waits < 4 and my == current do
		if o.Abort() then
			waits += 1
		else
			if lobby and not mine then -- (B, 2026-12-19, phone UI) this lobby visit's automatic card (PromptGate)
				if lobbyTaken() then
					break
				end
				mine = true
				Gate.lobbyCardShown()
			end
			tries += 1
			local answer = NudgeCard.ask(o)
			if answer ~= "Abort" and not lobby then
				heistCards += 1 -- (A, 2026-12-15) HEIST_ASKS
			end
			if answer ~= "Abort" then
				return answer
			end
			if tries == 2 then
				break
			end
		end
		if my ~= current then
			break
		end
		local again = if lobby then waitFor(my, lobbyCalm, CALM_FOR, LOBBY_WITHIN, notLobby)
			else waitFor(my, calm, CALM_FOR, CALM_WITHIN, matchOver)
		if not again then
			break
		end
	end
	return "Abort"
end

-- the card's answer as a result (the button's own result comes from Roblox's prompt)
local function cardResult(answer: string): string
	if answer == "Close" then
		return "Declined"
	elseif answer == "Timeout" then
		return "Dismissed"
	end
	return "Skipped"
end

-- the favorite card (A, 2026-12-14: also the rotating card's)
local function favoriteSpec(data: { [string]: any }): { [string]: any }
	local buff = tonumber(data.buff)
	local sub = if buff and buff > 0
		then string.format("FAVORITE: +%d%% TOKENS %d MIN", math.floor(buff * 100 + 0.5), tonumber(data.buffMinutes) or 15)
		else "ADD THE HEIST TO FAVORITES"
	return { Icon = "heart", Badge = "pink", Title = "HAVING FUN?", Sub = sub, Button = "FAVORITE" }
end

-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: "invito con il nome dell'amico", mockup approved) one online Roblox
-- friend to name on the invite card, or nil: not in this server, Roblox lets this player invite them, not named before on this
-- server. { id, name, new = never played this game }. Looked for at most every FRIEND_KEEP s; yields. Studio: the
-- ReplicatedStorage attribute DevFriendOnline = "userId|NAME" fakes one.
local FRIEND_KEEP = 45
local askedFriends: { [number]: boolean } = {}
local friendNow: any = nil
local friendAt = -math.huge
local function onlineFriend(): any
	local dev = if game:GetService("RunService"):IsStudio() then ReplicatedStorage:GetAttribute("DevFriendOnline") else nil
	if type(dev) == "string" then
		local id, name = string.match(dev, "^(%d+)|(.+)$")
		if id and not askedFriends[tonumber(id) :: number] then
			return { id = tonumber(id), name = name, new = true }
		end
	end
	if os.clock() - friendAt < FRIEND_KEEP and not (friendNow and askedFriends[friendNow.id]) then
		return friendNow
	end
	friendAt, friendNow = os.clock(), nil
	local ok, list = pcall(function()
		return player:GetFriendsOnlineAsync(50)
	end)
	if not ok or type(list) ~= "table" then
		return nil
	end
	local pool = {}
	for _, f in list do
		local id = tonumber(f.VisitorId)
		if id and f.IsOnline ~= false and not askedFriends[id] and Players:GetPlayerByUserId(id) == nil then
			table.insert(pool, { id = id, name = tostring(f.DisplayName or f.UserName or "") })
		end
	end
	local rng = Random.new()
	for _ = 1, math.min(#pool, 3) do
		local f: any = table.remove(pool, rng:NextInteger(1, #pool))
		local okC, can = pcall(function()
			return SocialService:CanSendGameInviteAsync(player, f.id)
		end)
		if okC and can == true and f.name ~= "" then
			local okP, played = pcall(function()
				return player:GetFriendsWhoPlayedAsync()
			end)
			f.new = not (okP and type(played) == "table" and table.find(played, f.id) ~= nil)
			friendNow = f
			return f
		end
	end
	return nil
end

-- (A, 2026-12-22) the invite card (the lobby's and the rotating one): the referral gems, then the crew bonus; with an online
-- friend their name and picture, the crew bonus, and the gems only for a friend who has not played yet
local function inviteSpec(data: { [string]: any }, friend: any): { [string]: any }
	local per = tonumber(data.perFriend) or RetentionConfig.FriendBonus.PerFriend
	if friend then
		return {
			Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", friend.id), Badge = "blue",
			Title = string.upper(friend.name) .. " IS ONLINE!", Sub = string.format("PLAY TOGETHER: +%d%% TOKENS", math.floor(per * 100 + 0.5)),
			Button = "INVITE", Width = 184, AsideWhite = true,
			Aside = if friend.new then string.format("+%d GEMS\nIF NEW HERE", tonumber(RetentionConfig.Referral.InviterGems) or 100) else nil,
		}
	end
	return {
		Icon = "friends", Badge = "blue", Title = "BRING YOUR CREW",
		Sub = string.format("+%d GEMS PER NEW FRIEND", tonumber(RetentionConfig.Referral.InviterGems) or 100),
		Button = "INVITE", Width = 184,
		Aside = string.format("+%d%% TOKENS\nTOGETHER", math.floor(per * 100 + 0.5)), AsideWhite = true,
	}
end

local rotIgnored: { [string]: number } = {} -- (A, 2026-12-15) the rotating kinds that timed out in this heist
local rotClosed: { [string]: boolean } = {} -- (A, 2026-12-14) the rotating card's kinds closed with the X in this heist

local function favoriteAsk(my: number, data: { [string]: any }): string
	if isFavorite() then
		return "Already"
	end
	local answer = card(my, favoriteSpec(data), false)
	local result = if answer == "Action" then favorite() else cardResult(answer)
	if result == "Declined" then
		rotClosed.Favorite = true -- (review 2026-12-14) and the rotating favorite card stays away in this heist
	end
	return result
end

local function tomorrowAsk(my: number, data: { [string]: any }): (string, string, string?)
	if player:GetAttribute("DailyReady") == true then
		return "Skipped", "None", nil -- the daily reward is waiting now: nothing to come back for
	end
	local id = eventToAsk(dismissedOf(data), data.force == true)
	local opt = id == nil and data.optIn == true and canOptIn()
	if not id and not opt then
		return "Skipped", "None", nil
	end
	local day = tonumber(player:GetAttribute("DailyDay")) or 1
	local show = DailyConfig.Show and DailyConfig.Show[day]
	local sub = "A NEW DAILY GIFT"
	if type(show) == "table" then
		local full = string.upper(string.format("DAY %d GIFT: %s %s", day, tostring(show.Text), tostring(show.Sub)))
		sub = if #full <= 28 then full else string.upper(string.format("DAY %d: %s", day, tostring(show.Text)))
	end
	local answer = card(my, {
		Icon = "gift", Badge = "gold", Title = "COME BACK TOMORROW", Sub = sub, Button = "NOTIFY ME",
	}, true)
	if answer == "Action" then
		if id then
			return rsvp(id), "Rsvp", id
		end
		return optIn(), "OptIn", nil
	end
	return cardResult(answer), "Card", nil
end

local function inviteAsk(my: number, data: { [string]: any }): (string, string, string?)
	local ok, can = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	if not ok or can ~= true then
		return "Skipped", "None", nil
	end
	local friend = onlineFriend() -- (A, 2026-12-22)
	local answer = card(my, inviteSpec(data, friend), true)
	if friend and answer ~= "Abort" then
		askedFriends[friend.id] = true
	end
	local which = if friend then "friend" else nil
	if answer == "Action" then
		return invite(friend), "Invite", which
	end
	return cardResult(answer), "Invite", which
end

-- ===== (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts) the heist's rotating card =====
local STUDIO_TEST = game:GetService("RunService"):IsStudio()
local function devTest(): boolean
	return STUDIO_TEST and ReplicatedStorage:GetAttribute("DevSocialTest") == true
end

-- (A, 2026-12-22) an event's start, unix s (0 = unknown); was in the hologram's part below
local function startOf(e: any): number
	local st = e.StartTime
	if typeof(st) == "DateTime" then
		return st.UnixTimestamp
	elseif type(st) ~= "table" or type(st.Year) ~= "number" then
		return 0
	end
	local ok, dt = pcall(function()
		return DateTime.fromUniversalTime(st.Year, st.Month, st.Day, st.Hour or 0, st.Minute or 0, st.Second or 0)
	end)
	return if ok then dt.UnixTimestamp else 0
end

-- (A, 2026-12-22) the event reminder card: the soonest event that has not started and this player has not answered:
-- { id, name, start } or nil (Roblox's RSVP prompt fails for an event that has started)
local function eventToRemind(): any
	local raw = if STUDIO_TEST then ReplicatedStorage:GetAttribute("DevHoloEvent") else nil
	if type(raw) == "string" and raw ~= "" then
		local name, start, going = string.match(raw, "^([^|]*)|(%d+)|(%d)")
		if name then
			return if going == "1" then nil else { id = "dev", name = name, start = tonumber(start) or 0 }
		end
	end
	local ok, events = pcall(function()
		return SocialService:GetUpcomingExperienceEventsAsync()
	end)
	if not ok or type(events) ~= "table" then
		return nil
	end
	for _, e in events do -- soonest first
		if type(e) == "table" and e.Id ~= nil and e.HasEnded ~= true and e.HasStarted ~= true
			and e.UserRsvpStatus == Enum.RsvpStatus.None then
			local start = startOf(e)
			if start == 0 or start > workspace:GetServerTimeNow() then
				local name = e.DisplayTitle or e.Title
				return { id = tostring(e.Id), name = if type(name) == "string" then name else "", start = start }
			end
		end
	end
	return nil
end

-- the event's name without its emoji (the card's title), and its first emoji (the badge's picture; none: the gift)
local function splitName(name: string): (string, string?)
	local words: { string } = {}
	local pic: string? = nil
	for _, c in utf8.codes(name) do
		if (c >= 0x2600 and c <= 0x27BF) or (c >= 0x2B00 and c <= 0x2BFF) or (c >= 0x1F000 and c <= 0x1FAFF) then
			pic = pic or utf8.char(c)
		elseif c ~= 0x200D and c ~= 0xFE0F then
			table.insert(words, utf8.char(c))
		end
	end
	local title = string.gsub(table.concat(words), "%s+", " ")
	return string.upper(string.match(title, "^%s*(.-)%s*$") or ""), pic
end

local function startsIn(start: number): string
	local left = start - workspace:GetServerTimeNow()
	if start <= 0 then
		return "COMING SOON!"
	elseif left >= 36 * 3600 then
		return string.format("STARTS IN %d DAYS!", math.floor(left / 86400 + 0.5))
	elseif left >= 5400 then
		return string.format("STARTS IN %d HOURS!", math.floor(left / 3600 + 0.5))
	end
	return "STARTS SOON!"
end

local function eventSpec(e: any): { [string]: any }
	local okN, title, pic = pcall(splitName, e.name)
	return {
		Icon = "gift", Emoji = if okN then pic else nil, Badge = "gold",
		Title = if okN and title ~= "" then title else "NEXT UPDATE", Sub = startsIn(e.start), Button = "REMIND ME", Width = 230,
	}
end

local function canInvite(): boolean
	if devTest() then
		return true
	end
	local ok, can = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	return ok and can == true
end

-- Roblox's rating prompt (thumbs up or down and a comment; Roblox docs: not in Studio, not for the owner, once a day, and
-- Roblox itself tells a player who cannot rate now): "Shown" once it was asked to open
local function rate(): string
	setBusy(true)
	local ok = pcall(function()
		SocialService:PromptFeedbackSubmissionAsync()
	end)
	setBusy(false)
	return if ok then "Shown" else "Skipped"
end

local RATE_SPEC = {
	Emoji = "\u{1F44D}", Badge = "lime", Title = "ENJOYING THE HEIST?", Sub = "RATE THE GAME ON ROBLOX", Button = "RATE", Width = 160,
}

-- the rotating card the server picked (data.kind) and its result; no reward of any kind but the favorite buff (server);
-- (A, 2026-12-22) and the event's id once its Roblox prompt opened
local function rotationAsk(my: number, data: { [string]: any }): (string, string?)
	local k = data.kind
	local dev = devTest()
	local spec: { [string]: any }
	local event: any = nil
	local friend: any = nil
	local eventId: string? = nil
	if k == "Event" then
		event = eventToRemind()
		if not event then
			return "Skipped"
		end
		spec = eventSpec(event)
	elseif k == "Favorite" then
		if not dev and isFavorite() then
			return "Already"
		end
		spec = favoriteSpec(data)
	elseif k == "Invite" then
		if not canInvite() then
			return "Skipped"
		end
		friend = onlineFriend() -- (A, 2026-12-22)
		spec = inviteSpec(data, friend)
	elseif k == "Rate" then
		spec = table.clone(RATE_SPEC)
	else
		return "Skipped"
	end
	local answer = card(my, spec, false)
	if friend and answer ~= "Abort" then
		askedFriends[friend.id] = true
		eventId = "friend" -- the server logs the named card apart
	end
	local result: string
	if answer ~= "Action" then
		result = cardResult(answer)
	elseif dev then
		print("[SocialPromptClient] DevSocialTest: the rotating card's", k, "button (no real prompt)")
		result = "Skipped"
	elseif k == "Event" then
		eventId = event.id
		result = rsvp(event.id)
	elseif k == "Favorite" then
		result = favorite()
	elseif k == "Invite" then
		result = invite(friend)
	else
		result = rate()
	end
	if result == "Declined" or (k == "Invite" and result == "Shown") or (k == "Event" and eventId ~= nil) then
		rotClosed[k] = true
	end
	if result == "Dismissed" then -- (A, 2026-12-15) left to time out ROT_IGNORED times: away for this heist
		rotIgnored[k] = (rotIgnored[k] or 0) + 1
		if rotIgnored[k] >= ROT_IGNORED then
			rotClosed[k] = true
		end
	end
	return result, eventId
end

remote.OnClientEvent:Connect(function(what: any, moment: any, _kind: any, data: any)
	if what ~= "Ask" or not (moment == "Win" or FAVORITE_MOMENTS[moment] or LOBBY_MOMENTS[moment] or moment == "Rotation") then
		return
	end
	local info: { [string]: any } = if type(data) == "table" then data else {}
	current += 1
	local my = current
	-- (A, 2026-12-22) a phone's lobby visit shows one automatic card: this ask's (LobbyGoalClient waits), every other
	-- finished heist (the server's data.first)
	player:SetAttribute("LobbyAskFirst", if LOBBY_MOMENTS[moment] and info.first == true and Device.compact() then true else nil)
	task.spawn(function()
		local ready
		if moment == "Win" then
			ready = waitFor(my, function()
				return resultsUp() and Gate.resultsFor() >= RESULTS_FOR and not systemPromptOpen()
					and Gate.sinceNative() >= NATIVE_GAP
			end, 0.5, RESULTS_WITHIN)
		elseif LOBBY_MOMENTS[moment] then
			task.wait(FIRST_WAIT)
			ready = my == current and waitFor(my, lobbyCalm, CALM_FOR, LOBBY_WITHIN, function()
				return notLobby() or lobbyTaken() -- (B, 2026-12-19, phone UI) another card had this lobby visit (a phone)
			end)
		elseif moment == "Rotation" then -- (A, 2026-12-14) asked for at a calm moment: a short check
			task.wait(0.5)
			ready = my == current and waitFor(my, calm, 1, 60, matchOver)
		else
			task.wait(FIRST_WAIT)
			ready = my == current
				and waitFor(my, calm, CALM_FOR, if moment == "Tutorial" then TUTORIAL_WITHIN else CALM_WITHIN, matchOver)
		end
		if my ~= current then
			return -- replaced: the server has dropped this ask already
		end
		local result: string, kind: string, eventId: string? = "Skipped", "Card", nil
		if moment == "Win" then
			kind = "None"
		elseif FAVORITE_MOMENTS[moment] then
			kind = "Favorite"
		elseif moment == "Rotation" then
			kind = tostring(info.kind)
		end
		if ready then
			if moment == "Win" then
				result, kind, eventId = notify(info)
			elseif moment == "Tomorrow" then
				result, kind, eventId = tomorrowAsk(my, info)
			elseif moment == "Invite" then
				result, kind, eventId = inviteAsk(my, info)
			elseif moment == "Rotation" then
				result, eventId = rotationAsk(my, info)
			else
				result = favoriteAsk(my, info)
			end
		end
		if my == current then
			player:SetAttribute("LobbyAskFirst", nil) -- (A, 2026-12-22)
		end
		if my ~= current and result == "Skipped" then
			return
		end
		remote:FireServer("Result", moment, result, kind, eventId)
	end)
end)

-- ===== The lobby hologram's prompts (Agent A, 2026-12-13, record A-2026-12-13-lobby-hologram-longer-hall) =====
-- User: "metti un ologramma in lobby con prompt ui di mettere like al gioco e attivare promemoria prossimo evento (se non
-- ce ancora un prossimo evento allora solo il like)". Workspace.Lobby.Hologram has two ProximityPrompts carrying the
-- attribute SocialAction ("Like" / "Remind"). The player walks up and presses the key, so it is their own ask: it uses
-- none of the server's ask budget, sends no remote and gives no reward (a like is never rewarded).
--   Like: Roblox's own rating prompt, SocialService:PromptFeedbackSubmissionAsync (thumbs up / down and an optional
--     comment; it does not open in Studio; Roblox itself tells a player who cannot rate now, e.g. more than once a day).
--   Remind: the RSVP prompt (rsvp above) for the soonest event that has not started. The event panel and its prompt
--     are on only while such an event exists: LobbyHologram (the looks) reads the player attributes set here.
-- Studio only: ReplicatedStorage attribute DevHoloEvent = "NAME|unix start|going 0/1" fakes an event to see the panel.
do
	local ProximityPromptService = game:GetService("ProximityPromptService")
	local STUDIO = game:GetService("RunService"):IsStudio()
	local HOLO_REFRESH = 180 -- s between looks for an event while in the lobby
	local holoBusy = false
	local hintN = 0
	local devGoing = false
	local goingNow: { [string]: boolean } = {} -- answered at the hologram this session (the events list can lag)

	local function hint(which: string, text: string)
		hintN += 1
		player:SetAttribute("HoloHint", `{which}|{text}|{hintN}`)
	end

	-- { id, name, start (unix s, 0 = unknown), going } of the soonest event that has not started, or nil
	local function nextEvent(): any
		local raw = if STUDIO then ReplicatedStorage:GetAttribute("DevHoloEvent") else nil
		if type(raw) == "string" and raw ~= "" then
			local name, start, going = string.match(raw, "^([^|]*)|(%d+)|(%d)")
			if name then
				return { id = "dev", name = name, start = tonumber(start) or 0, going = going == "1" or devGoing }
			end
		end
		local ok, events = pcall(function()
			return SocialService:GetUpcomingExperienceEventsAsync()
		end)
		if not ok or type(events) ~= "table" then
			return nil
		end
		for _, e in events do -- soonest first
			if type(e) == "table" and e.Id ~= nil and e.HasEnded ~= true and e.HasStarted ~= true then
				local id = tostring(e.Id)
				local name = e.DisplayTitle or e.Title
				return {
					id = id,
					name = if type(name) == "string" then name else "",
					start = startOf(e),
					going = if goingNow[id] ~= nil then goingNow[id] else e.UserRsvpStatus == Enum.RsvpStatus.Going,
				}
			end
		end
		return nil
	end

	local function refresh()
		local e = nextEvent()
		player:SetAttribute("HoloEventName", e and e.name)
		player:SetAttribute("HoloEventStart", e and e.start)
		player:SetAttribute("HoloEventGoing", e and e.going)
		player:SetAttribute("HoloEventId", e and e.id)
	end

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
		local action = prompt:GetAttribute("SocialAction")
		if who ~= player or (action ~= "Like" and action ~= "Remind") then
			return
		end
		if holoBusy or systemPromptOpen() or windowOpen() or GuiService.MenuIsOpen then
			return
		end
		holoBusy = true
		if action == "Like" then
			if STUDIO then
				hint("Like", "ONLY IN THE LIVE GAME")
			else
				setBusy(true)
				local ok = pcall(function()
					SocialService:PromptFeedbackSubmissionAsync()
				end)
				setBusy(false)
				if not ok then
					hint("Like", "TRY AGAIN LATER")
				end
			end
		else
			local e = nextEvent()
			if e and e.id == "dev" then
				devGoing = true
			elseif e then
				local result = rsvp(e.id)
				if result == "Accepted" then
					goingNow[e.id] = true
				elseif result == "Declined" then
					goingNow[e.id] = false
				elseif result == "Skipped" then
					hint("Remind", "TRY AGAIN LATER")
				end
			end
			refresh()
		end
		task.wait(0.5)
		holoBusy = false
	end)

	if STUDIO then
		ReplicatedStorage:GetAttributeChangedSignal("DevHoloEvent"):Connect(function()
			devGoing = false
			refresh()
		end)
	end
	task.spawn(function()
		while true do
			if player:GetAttribute("InLobby") == true then
				refresh()
				task.wait(HOLO_REFRESH)
			else
				task.wait(5)
			end
		end
	end)
end

-- ===== The heist's rotating card: the clock (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts) =====
-- User 2026-12-14: "these shouldnt be shown only one time for game, maybe itd be a good idea to show them in rotation every
-- tot time, Favorites, Invite friends, Rate the game" (every 6 min, chosen with the mockups). The clock runs only while the
-- heist is calm (calm(): no tutorial step, cutscene, event, downed, open window, fresh notice, Esc menu or side cards); at
-- RetentionConfig.Rotation.First s and then every Every s it asks the server for the next card in Order (Remotes.SocialPrompt
-- "Want" "Rotation" { kinds }); the server picks the first one this player can have and sends it as an "Ask" (rotationAsk).
-- Left out here: a kind closed with its X in this heist, Favorite when the game is a favorite already, Invite when Roblox
-- says this player cannot invite. A new heist starts the clock and the closed kinds over. Studio: ReplicatedStorage
-- attribute DevRotationEvery = s runs it faster (the first card after half that).
do
	local R = RetentionConfig.Rotation
	local function devEvery(): number?
		local dev = if STUDIO_TEST then ReplicatedStorage:GetAttribute("DevRotationEvery") else nil
		return if typeof(dev) == "number" and dev > 0 then dev else nil
	end
	local remindId: string? = nil -- (A, 2026-12-22) the event the Event kind is about (the server knows a closed prompt)
	local function eligible(k: string): boolean
		if rotClosed[k] then
			return false
		elseif k == "Event" then
			local e = eventToRemind()
			remindId = if e then e.id else nil
			return e ~= nil
		elseif k == "Favorite" then
			return devTest() or not isFavorite()
		elseif k == "Invite" then
			return canInvite()
		end
		return k == "Rate"
	end
	local playing = false
	local clock, nextAt, nextIdx = 0, 0, 1
	-- (A, 2026-12-22; user approved) the like card after the heist's first tool (RetentionConfig.Rotation.AfterTool)
	local T = R.AfterTool
	local toolCount = 0
	local playingSince = os.clock()
	local rateWant, rateDone = false, false
	local lastCardAt = -math.huge -- the clock at the last rotating card
	local first = true -- the heist's first slot: an online friend's invite goes before the event (user approved 2026-12-22)
	local function countTools(): number
		local raw = player:GetAttribute("ToolsOwned")
		return if type(raw) == "string" and raw ~= "" then #string.split(raw, ",") else 0
	end
	toolCount = countTools()
	player:GetAttributeChangedSignal("ToolsOwned"):Connect(function()
		local count = countTools()
		local more = count > toolCount
		toolCount = count
		local step = player:GetAttribute("TutStep")
		-- not the tutorial's bucket, nor the tools a rejoined heist gives back
		if more and count > 1 and playing and not rateDone and os.clock() - playingSince > 10
			and not (typeof(step) == "number" and step > 0) then
			rateWant = true
		end
	end)
	remote.OnClientEvent:Connect(function(what: any, moment: any, _k: any, data: any)
		if what == "Ask" and moment == "Rotation" and type(data) == "table" then
			lastCardAt = clock
			if data.kind == "Rate" then
				rateWant, rateDone = false, true
				rotClosed.Invite = true
				nextAt = clock + (devEvery() or R.Every)
			end
			for i, k in R.Order do
				if k == data.kind then
					nextIdx = i % #R.Order + 1 -- the next round starts after the kind the server picked
				end
			end
		end
	end)
	task.spawn(function()
		while true do
			local dt = task.wait(1)
			local now = player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true
			if now and not playing then
				local dev = devEvery()
				clock, nextAt = 0, if dev then dev / 2 else R.First
				table.clear(rotClosed)
				table.clear(rotIgnored)
				heistCards = 0
				playingSince, rateWant, rateDone, lastCardAt = os.clock(), false, false, -math.huge
				first = true
			end
			playing = now
			if now and calm() then
				clock += dt
				if clock >= nextAt then
					nextAt = clock + (devEvery() or R.Every)
					local kinds = {}
					if first and eligible("Invite") and onlineFriend() then -- (A, 2026-12-22)
						table.insert(kinds, "Invite")
					end
					first = false
					for i = 0, #R.Order - 1 do
						local k = R.Order[(nextIdx - 1 + i) % #R.Order + 1]
						if rateWant and k == "Invite" and not table.find(kinds, "Invite") and eligible("Rate") then -- (A, 2026-12-22) a tool was bought: like first
							table.insert(kinds, "Rate")
						end
						if eligible(k) and not table.find(kinds, k) then
							table.insert(kinds, k)
						end
					end
					if #kinds > 0 and heistCards < HEIST_ASKS then
						remote:FireServer("Want", "Rotation", kinds, remindId)
					end
				elseif rateWant and eligible("Rate") and heistCards < HEIST_ASKS then -- (A, 2026-12-22)
					local dev = devEvery()
					if clock >= (if dev then dev / 2 else T.From) and clock - lastCardAt >= (if dev then dev * 0.5 else T.Gap) then
						rateWant = false -- one try: the server says no when it was asked today (the rotation goes on as before)
						remote:FireServer("Want", "Rotation", { "Rate" }, "tool")
					end
				end
			end
		end
	end)
end

-- ===== The Esc menu's side cards (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts) =====
-- User 2026-12-14: "la comeback tomorrow e bring your crew secondo me dovrebbero apparire anche quando premi esc in modo che
-- si veda in una buona maniera nello sfondo" (mockups approved 2026-12-14). When Roblox's Esc menu opens while playing (the
-- heist with no tutorial step, or the lobby with its HUD on and no scene), NudgeCard.sides puts COME BACK TOMORROW (left:
-- the next daily gift and the time to it, or DAILY GIFT READY; NOTIFY ME = the soonest event's RSVP, else the
-- notifications opt-in) and BRING YOUR CREW (right: the friend crew bonus and the referral gems; INVITE = Roblox's invite
-- prompt) beside the menu, behind it. When the menu closes (it was open RetentionConfig.EscCards.MinOpen s or more, and
-- nothing keeps cards away: heistBlocked / lobbyBlocked, a Roblox prompt) they stay Linger s and take clicks or taps (in
-- the heist's first person the mouse is locked: V frees it), then leave. A button shows only for what Roblox allows now
-- (asked in the background, at most once a minute). It uses none of the server's ask budget and gives nothing;
-- Remotes.SocialPrompt "Esc" logs what was pressed.
do
	local E = RetentionConfig.EscCards
	local cache = { at = -math.huge, eventId = nil :: string?, optIn = false, invite = false, busy = false }
	local function refresh()
		if cache.busy or os.clock() - cache.at < 60 then
			return
		end
		cache.busy = true
		local id = eventToAsk({}, false)
		cache.eventId = id
		cache.optIn = id == nil and canOptIn()
		cache.invite = canInvite()
		cache.at = os.clock()
		cache.busy = false
	end

	local function playingNow(): boolean
		if player:GetAttribute("InLobby") == true then
			local top = pg:FindFirstChild("WH_LobbyTop")
			return not (top and top:IsA("ScreenGui") and not top.Enabled) and not sceneOn()
		end
		local step = player:GetAttribute("TutStep")
		return player:GetAttribute("InGame") == true and not (typeof(step) == "number" and step > 0)
	end

	local function blocked(): boolean
		return (if player:GetAttribute("InLobby") == true then lobbyBlocked() else heistBlocked()) or systemPromptOpen()
	end

	local function untilText(secs: number): string
		secs = math.max(0, math.floor(secs))
		local h, m = secs // 3600, (secs % 3600) // 60
		if h > 0 then
			return string.format("NEW GIFT IN %dH %02dM", h, m)
		end
		return string.format("NEW GIFT IN %dM %02dS", m, secs % 60)
	end

	local function tomorrowSpec(): { [string]: any }
		local day = tonumber(player:GetAttribute("DailyDay"))
		local ready = player:GetAttribute("DailyReady") == true
		local show = if day and DailyConfig.Show then DailyConfig.Show[day] else nil
		local sub = "A NEW DAILY GIFT"
		if type(show) == "table" then
			local prize = string.upper(string.format("%s %s", tostring(show.Text), tostring(show.Sub)))
			if #prize > 18 then
				prize = string.upper(tostring(show.Text))
			end
			sub = string.format("DAY %d GIFT\n%s", day :: number, prize)
		end
		local now = workspace:GetServerTimeNow() -- (review 2026-12-14) the server's clock, like DailyClient
		local reset = tonumber(player:GetAttribute("DailyReset")) or (now // 86400 + 1) * 86400
		local meta = if not ready then untilText(reset - now)
			elseif player:GetAttribute("InLobby") == true then "CLAIM IT NOW"
			else "CLAIM IT IN THE LOBBY"
		return {
			Icon = "gift", Badge = "gold", Title = if ready then "DAILY GIFT READY" else "COME BACK TOMORROW", Sub = sub,
			Meta = meta, Button = if cache.eventId or cache.optIn or devTest() then "NOTIFY ME" else nil,
		}
	end

	-- (A, 2026-12-22; user: "torna domani metti anche nella scritta quando premi esc ... in alto insieme a your progress saves";
	-- mockup approved) the line over the menu: closing the game keeps the heist (HeistKept, server SocialPrompts: the save the
	-- REJOIN card goes on from) and the lobby has nothing to lose; else only the gems are kept. Not on touch (no room there)
	local function topLine(): { string }?
		if Device.input() == "touch" or Device.compact() then
			return nil
		end
		local kept = player:GetAttribute("InLobby") == true or player:GetAttribute("HeistKept") == true
		return { if kept then "YOUR PROGRESS IS SAVED" else "YOUR GEMS ARE SAVED", NextGift.line(player) }
	end

	local function crewSpec(): { [string]: any }
		local per = math.floor((tonumber(RetentionConfig.FriendBonus.PerFriend) or 0.1) * 100 + 0.5)
		return {
			Icon = "friends", Badge = "blue", Title = "BRING YOUR CREW", Sub = string.format("+%d%% TOKENS\nPER FRIEND", per),
			Meta = string.format("+%d GEMS EACH NEW FRIEND", tonumber(RetentionConfig.Referral.InviterGems) or 100), MetaLime = true,
			Button = if cache.invite or devTest() then "INVITE" else nil,
		}
	end

	local handle: any = nil
	local gen = 0
	local liveN = 0
	local openedAt = 0

	local function act(side: string)
		local which = if side == "Left" then "Tomorrow" else "Crew"
		if devTest() then
			print("[SocialPromptClient] DevSocialTest: the Esc card", which, "button (no real prompt)")
			return
		end
		local result: string
		if side == "Right" then
			result = invite()
		elseif cache.eventId then
			result = rsvp(cache.eventId :: string)
		elseif cache.optIn then
			result = optIn()
		else
			result = "Skipped"
		end
		cache.at = -math.huge -- the answer may change what Roblox allows: look again next time
		remote:FireServer("Esc", which, result)
	end

	GuiService.MenuOpened:Connect(function()
		openedAt = os.clock()
		local h = handle
		if h and not h.closed() then
			h.menu(true) -- still up from the last time (taking clicks): back behind the menu
			return
		end
		if not playingNow() or blocked() or NudgeCard.isUp() then
			return -- (review 2026-12-14) not over a screen that is not play, nor beside a nudge card
		end
		gen += 1
		local my = gen
		task.spawn(refresh)
		h = NudgeCard.sides({ Left = tomorrowSpec(), Right = crewSpec(), MenuWidth = E.MenuWidth, Top = topLine() })
		handle = h
		task.spawn(function() -- the countdown, and the buttons once refresh has answered: once a second
			while my == gen and not h.closed() do
				h.set("Left", tomorrowSpec())
				h.set("Right", crewSpec())
				task.wait(1)
			end
		end)
	end)

	GuiService.MenuClosed:Connect(function()
		local h = handle
		if not h or h.closed() then
			return
		end
		local function drop()
			h.close()
			if handle == h then
				handle = nil
			end
		end
		if os.clock() - openedAt < E.MinOpen or blocked() or Device.input() == "gamepad" or Device.input() == "touch" then
			drop() -- (review 2026-12-14) a gamepad cannot press the side cards: they leave with the menu; (A, 2026-12-17,
			-- readiness S1) on touch too: they stayed live over FIRE, jump and the thumbstick
			return
		end
		h.menu(false)
		local my = gen
		liveN += 1
		local mine = liveN
		escLive = true
		Gate.setEsc(true)
		task.spawn(function()
			local why = h.live(E.Linger, function()
				return my ~= gen or blocked()
			end)
			if liveN == mine then
				escLive = false
				Gate.setEsc(false)
			end
			if why == "Menu" then
				return -- the menu opened again: the cards wait behind it
			end
			drop()
			if why == "Left" or why == "Right" then
				act(why)
			elseif why == "Close" then
				remote:FireServer("Esc", "Sides", "Declined")
			end
		end)
	end)
end
