--!strict
-- PromptGate (Agent A, 2026-12-15, record A-2026-12-15-popup-pacing; vault note "Weekend Heist - Prompt Pacing"). User:
-- "puoi fare anche una sessione per bilanciare tutte le cose come notifiche richieste pop up etc.. per il nuovo pacing che
-- ha il gioco dopo tutte le aggiunte che abbiamo fatto?" and "ogni cosa implementata deve essere ottimizzata al meglio per
-- ciò che deve essere"; plan approved 2026-12-15 ("ok approvo tutto, procedi"). Vault: Core Loops and Session Design
-- ("Pop-up discipline"), Ethical Design and Player Trust (6), Onboarding and FTUE.
-- One client-side gate for everything the game shows on its own. What a player opens is never held.
--   Priorities (Gate.P): State 0 (the tutorial, events, REVIVE, refusals, results: never held), Reward 1 (notices of earned
--   things, playtime gifts, the banked toast, the daily, quest done), Guide 2 (the lobby goal card, the free-spin notice),
--   Ask 3 (favorite, come back tomorrow, invite, rate), Robux 4 (the pass card's pulse, the PIGGY / MAX slots appearing).
--   Rules (Gate.why): one automatic card or window at a time (a NudgeCard, a claimed window, the Esc side cards, a window,
--   a Roblox prompt); GAP s after any pop-up before a Guide / Ask / Robux; REWARD_GAP s after a reward before an Ask /
--   Robux; a waiting higher priority goes first (for up to HOLD_MAX s). Quiet windows (Gate.quiet):
--     "total" (rewards wait too): a scene (scripted camera, cutscene), the lobby pad (PLAY pressed and the walk, on a pad,
--       the countdown), the tutorial's end banners (Gate.quietFor), knocked out, the loading cover or the main menu;
--     "settle" (no Guide / Ask / Robux): LOBBY_QUIET s after the lobby HUD comes on, HEIST_QUIET s after control in the
--       heist, the tutorial's missions, an event (Warning / Active), the match over.
--   First session (TutStep > 0 seen on this server): no Ask / Robux until REWARD_GAP s after the first tokens earned after
--   the tutorial (Gate.payoutReady); until then the pass card's strong pulse (Gate.robuxOk) and the PIGGY / MAX slots wait
--   (Gate.slotsOk). Robux (Gate.robuxOk): not still, ROBUX_EVERY s since the last Robux attention (Gate.robuxStamp),
--   AFTER_BUY s after a purchase, free at Robux priority.
--   Native prompts: Gate.nativeBegin() returns its end function (and Gate.purchaseBegin(): ended by Roblox's purchase
--   closes); Gate.nativeOpen() also reads the InvitePromptOpen attribute (ResultsPanel).
--   (B, 2026-12-19, phone UI) Lobby visit: Gate.lobbyCards() counts the automatic cards and windows shown since InLobby
--   last turned true (Gate.lobbyCardShown(); the daily's Gate.claim counts too); a phone shows one per visit
--   (LobbyGoalClient, SocialPromptClient read it on Device.compact()).
--   (B, 2026-12-19, phone UI; user: "One R$ slot, after 60 s") A phone's R$ slot: Gate.phoneSlotsOk() is Gate.slotsOk()
--   plus PHONE_AFTER_EARN s since the first tokens earned in this heist (closed again each time a heist begins, so never at
--   a heist's start). MaxToolClient / PiggyPopClient use it instead of Gate.slotsOk() on a phone (touch + compact screen);
--   their saved or running items still show at once there, as on PC. Studio only: the ReplicatedStorage attribute
--   DevPhoneSlotAfter (a number of seconds) replaces PHONE_AFTER_EARN for a test.
--   (B, 2026-12-19, phone UI) On a phone (touch + compact screen, Shared/Device) the R$ slot's turn comes through the gate:
--   once PHONE_AFTER_EARN s have gone it waits until Gate.why(Robux) is nil (no window, NudgeCard, Esc side card, native
--   prompt, scene, event, tutorial, match over, pop-up gap, reward gap or queue); after PHONE_SOFT_MAX s more only the gap,
--   reward-gap and queue reasons give way (a window, card, event or scene still holds it). Its showing stamps the Robux pacing
--   (Gate.robuxStamp) on a phone only; elsewhere nobody shows it, so phoneSlotsOk opens on time as before, with no stamp.
--   Studio: the ReplicatedStorage attribute DevGateLog = true prints each automatic item's wait reason (Gate.log).
--   (B, 2026-12-19, phone UI; user: the game is unplayable on phones, two pop-ups at once: a NudgeCard beside the open
--   PLAYTIME GIFTS window's X) a window can register itself: a ScreenGui whose owner sets the attribute GateWindow = true
--   counts as a window while Enabled (GiftClient's WH_GiftWindow, which nothing here knew). Shared/NudgeCard reads
--   Gate.windowOpen() too: no card while a window is open, and a card up leaves at once when one opens (every device:
--   the rule above, one automatic card or window at a time).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local MarketplaceService = game:GetService("MarketplaceService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Gate = {}
Gate.P = table.freeze({ State = 0, Reward = 1, Guide = 2, Ask = 3, Robux = 4 })
local P = Gate.P

local GAP = 8 -- s after any pop-up before a Guide / Ask / Robux
local REWARD_GAP = 10 -- s after a reward before an Ask / Robux
local LOBBY_QUIET = 4 -- s after the lobby HUD comes on
local HEIST_QUIET = 8 -- s after control in the heist
local HOLD_MAX = 20 -- s a waiting higher priority holds the lower ones
local ROBUX_EVERY = 120 -- s between two Robux attentions
local AFTER_BUY = 60 -- s after a purchase with no Robux attention
local NATIVE_MAX = 120 -- s a native prompt counts as open when no close is heard
local BUY_MAX = 30 -- the same for a purchase prompt
local WALK_MAX = 20 -- s after PLAY while walking to the pad
local TUT_UNKNOWN = 15 -- s of heist control with no TutStep before it counts as done (no tutorial ran)
local PHONE_AFTER_EARN = 60 -- (B, 2026-12-19, phone UI) s after the first earnings in this heist before a phone's R$ slot
local PHONE_SOFT_MAX = 30 -- (B, 2026-12-19, phone UI) s a phone's due R$ slot waits on a pop-up gap / reward gap / queue
local PHONE_SOFT: { [string]: boolean } = { gap = true, reward = true, queue = true } -- (B, 2026-12-19, phone UI) those reasons
local phoneWhy: string? = nil -- (B, 2026-12-19, phone UI) the due R$ slot's last wait reason (Gate.log)
Gate.GAP, Gate.REWARD_GAP = GAP, REWARD_GAP

-- the ScreenGuis that are a window or a full-screen scene while Enabled (SocialPromptClient's and LobbyGoalClient's lists,
-- with WH_LobbyClasses); also every FolkStud "lobby" / "upgrade" window whose Root shows (the kit's windows: NoticeText)
local WINDOWS = {
	FolkUpgrade = true, WH_FurnaceUpgrade = true, WH_GameSettings = true, WH_LobbySettings = true, WH_LobbyHeist = true,
	WH_LobbyTalents = true, WH_LobbyShop = true, WH_LobbyRobux = true, WH_Daily = true, WH_Wheel = true, WH_WheelPrize = true,
	WH_Intro = true, WH_Cutscene = true, WH_Ending = true, WH_TutorialSpot = true, WH_Revive = true, WH_LobbyClasses = true,
}
local COVER_PREFIX = "WH_ResultsCover_"
local OWN_WINDOW = "GateWindow" -- (B, 2026-12-19, phone UI) a ScreenGui with this attribute true is a window while Enabled
-- the keys and buttons that answer something on screen (a notice right after one is the game's answer: never held)
local ACTION_KEYS = {
	[Enum.KeyCode.E] = true, [Enum.KeyCode.F] = true, [Enum.KeyCode.R] = true, [Enum.KeyCode.Return] = true,
	[Enum.KeyCode.One] = true, [Enum.KeyCode.Two] = true, [Enum.KeyCode.Three] = true, [Enum.KeyCode.Four] = true,
	[Enum.KeyCode.Five] = true, [Enum.KeyCode.ButtonA] = true, [Enum.KeyCode.ButtonX] = true, [Enum.KeyCode.ButtonY] = true,
	[Enum.KeyCode.ButtonR1] = true, [Enum.KeyCode.ButtonR2] = true, [Enum.KeyCode.ButtonL1] = true,
}

local changed = Instance.new("BindableEvent")
Gate.Changed = changed.Event -- ("slots"): the PIGGY / MAX slots may show now

local player = Players.LocalPlayer
local pg: Instance? = nil
local IS_STUDIO = RunService:IsStudio()

local s = {
	lastPop = -math.huge, lastReward = -math.huge, lastNotice = -math.huge, lastRobux = -math.huge,
	purchaseAt = -math.huge, lastNative = -math.huge, lastInput = -math.huge, quietUntil = -math.huge,
	walkUntil = -math.huge, hudOnAt = nil :: number?, controlAt = nil :: number?, resultsAt = nil :: number?,
	card = false, esc = false, holder = nil :: string?,
	firstSession = false, tutorialDoneAt = nil :: number?, firstPayoutAt = nil :: number?, tokens = nil :: number?,
	slots = false,
	-- (B, 2026-12-19, phone UI) this heist: in one (as last seen), the tokens to beat (the lowest since it began), the
	-- first earnings in it, a phone's R$ slot open
	heistOn = false, heistTokens = nil :: number?, heistEarnAt = nil :: number?, phoneSlots = false,
	tutAssumed = false, -- TutStep never came: after TUT_UNKNOWN s of heist control it counts as done
}
local natives: { [number]: number } = {} -- id -> os.clock() it stops counting
local buys: { () -> () } = {}
local waiters: { [number]: { prio: number, since: number } } = {}
local seq = 0

local function now(): number
	return os.clock()
end
local function attr(name: string): any
	return if player then player:GetAttribute(name) else nil
end
local function num(name: string): number
	local v = attr(name)
	return if typeof(v) == "number" then v else 0
end
local function screen(name: string): ScreenGui?
	local g = pg and (pg :: Instance):FindFirstChild(name)
	return if g and g:IsA("ScreenGui") then g else nil
end
local function inLobby(): boolean
	return attr("InLobby") == true
end
local function inHeist(): boolean
	return attr("InGame") == true and attr("InLobby") ~= true
end
local function eventOn(): boolean
	local es = ReplicatedStorage:FindFirstChild("EventState")
	local phase = es and es:GetAttribute("Phase")
	return phase ~= nil and phase ~= "Idle"
end
local function matchOver(): boolean
	local ls = ReplicatedStorage:FindFirstChild("LoopState")
	return ls ~= nil and ls:GetAttribute("Completed") == true
end

function Gate.log(...: any)
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevGateLog") == true then
		print("[PromptGate]", ...)
	end
end

----------------------------------------------------------------------------------------------------
-- What is on screen
----------------------------------------------------------------------------------------------------
local function isWindow(g: Instance): boolean
	if not (g:IsA("ScreenGui") and g.Enabled) then
		return false
	end
	if WINDOWS[g.Name] or string.sub(g.Name, 1, #COVER_PREFIX) == COVER_PREFIX then
		return true
	end
	if g:GetAttribute(OWN_WINDOW) == true then -- (B, 2026-12-19, phone UI) registered by its owner (GiftClient's WH_GiftWindow)
		return true
	end
	local kind = g:GetAttribute("FolkStud")
	if kind == "lobby" or kind == "upgrade" then
		local root = g:FindFirstChild("Root")
		return not (root and root:IsA("GuiObject") and not root.Visible)
	end
	return false
end
local winAt, winOpen = -math.huge, false
function Gate.windowOpen(): boolean
	local t = now()
	if t - winAt < 0.1 then
		return winOpen
	end
	winAt = t
	winOpen = false
	local g0 = pg
	if g0 then
		for _, g in g0:GetChildren() do
			if isWindow(g) then
				winOpen = true
				break
			end
		end
	end
	return winOpen
end

function Gate.sceneOn(): boolean
	local cam = workspace.CurrentCamera
	return (cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable) or attr("InCutscene") == true
		or attr("EventCutscene") == true
end

local function padBusy(): boolean
	local hold = attr("PadHold")
	return attr("PadName") ~= nil or (hold ~= nil and hold ~= false and hold ~= 0) or now() < s.walkUntil
end

-- "total", "settle" or nil (see the top)
function Gate.quiet(): string?
	local t = now()
	if Gate.sceneOn() or attr("Downed") == true or t < s.quietUntil then
		return "total"
	end
	if inLobby() then
		local at = s.hudOnAt
		if padBusy() or not at then
			return "total" -- the pad, the loading cover, the main menu
		end
		return if t - at < LOBBY_QUIET then "settle" else nil
	elseif inHeist() then
		local at = s.controlAt
		if not at then
			return "total"
		end
		if t - at < HEIST_QUIET or num("TutStep") > 0 or eventOn() or matchOver() then
			return "settle"
		end
		return nil
	end
	return "total"
end

----------------------------------------------------------------------------------------------------
-- Native prompts
----------------------------------------------------------------------------------------------------
local function begin(max: number): () -> ()
	seq += 1
	local id = seq
	natives[id] = now() + max
	s.lastNative = now()
	local ended = false
	return function()
		if not ended then
			ended = true
			natives[id] = nil
			s.lastNative = now()
		end
	end
end
function Gate.nativeBegin(): () -> ()
	return begin(NATIVE_MAX)
end
function Gate.purchaseBegin()
	table.insert(buys, begin(BUY_MAX))
end
function Gate.markPurchase()
	s.purchaseAt = now()
end
local function purchaseClosed(bought: any)
	for _, stop in buys do
		stop()
	end
	table.clear(buys)
	if bought == true then
		s.purchaseAt = now()
	end
end
function Gate.nativeOpen(): boolean
	local t = now()
	for id, untilAt in natives do
		if t < untilAt then
			return true
		end
		natives[id] = nil
	end
	return attr("InvitePromptOpen") == true
end
function Gate.sinceNative(): number
	return if Gate.nativeOpen() then 0 else now() - s.lastNative
end

----------------------------------------------------------------------------------------------------
-- What showed
----------------------------------------------------------------------------------------------------
function Gate.stamp(reward: boolean?)
	local t = now()
	s.lastPop = t
	if reward then
		s.lastReward = t
	end
end
-- a notice banner showed (NoticeText): good / gems are rewards; alerts (red events) are not
function Gate.noticeShown(kind: string?, alert: boolean?)
	local t = now()
	s.lastPop = t
	s.lastNotice = t
	if not alert and (kind == "good" or kind == "gems") then
		s.lastReward = t
	end
end
function Gate.sinceNotice(): number
	return now() - s.lastNotice
end
function Gate.quietFor(seconds: number)
	s.quietUntil = math.max(s.quietUntil, now() + seconds)
end
function Gate.setCard(on: boolean)
	s.card = on
	s.lastPop = now()
end
function Gate.cardUp(): boolean
	return s.card
end
function Gate.setEsc(on: boolean)
	s.esc = on
	if not on then
		s.lastPop = now()
	end
end
-- (B, 2026-12-19, phone UI; user: the screen is too full on phones) the automatic cards and windows shown in this lobby
-- visit (reset when InLobby turns true): the daily window (Gate.claim), the gem goal card (LobbyGoalClient), COME BACK
-- TOMORROW / BRING YOUR CREW (SocialPromptClient). The callers read it on a compact screen only (one card per visit); a
-- card cut short that comes back is the same card (each caller knows its own)
local lobbyVisitCards = 0 -- (B, 2026-12-19, phone UI)
-- (B, 2026-12-19, phone UI; review) InLobby as last seen here: whoever reads the count first after a new visit begins
-- resets it. The deferred InLobby handlers run newest first, so LobbyGoalClient's (connected after this module's) read the
-- last visit's count before the watcher below had reset it, and a phone back in the same server lost the gem goal card
local lobbyWas = false -- (B, 2026-12-19, phone UI; review)
local function lobbyVisit() -- (B, 2026-12-19, phone UI; review)
	local on = inLobby()
	if on and not lobbyWas then
		lobbyVisitCards = 0
	end
	lobbyWas = on
end
function Gate.lobbyCards(): number -- (B, 2026-12-19, phone UI)
	lobbyVisit() -- (B, 2026-12-19, phone UI; review)
	return lobbyVisitCards
end
function Gate.lobbyCardShown() -- (B, 2026-12-19, phone UI) an automatic card or window showed in the lobby
	lobbyVisit() -- (B, 2026-12-19, phone UI; review)
	if inLobby() then
		lobbyVisitCards += 1
	end
end
-- an automatic window took the screen (the daily): its end function stamps the gap from when it closes
function Gate.claim(kind: string): () -> ()
	s.holder = kind
	s.lastPop = now()
	Gate.lobbyCardShown() -- (B, 2026-12-19, phone UI) the daily window is this lobby visit's automatic card
	local done = false
	return function()
		if not done then
			done = true
			if s.holder == kind then
				s.holder = nil
			end
			s.lastPop = now()
		end
	end
end
-- (B, 2026-12-20, rejoin popup) the automatic window holding the gate now (its kind), or nil
function Gate.held(): string?
	return s.holder
end
function Gate.recentInput(within: number): boolean
	return now() - s.lastInput <= within
end
function Gate.resultsFor(): number
	local at = s.resultsAt
	return if at then now() - at else -1
end
function Gate.firstSession(): boolean
	return s.firstSession
end
function Gate.payoutReady(): boolean
	local at = s.firstPayoutAt
	return not s.firstSession or (at ~= nil and now() >= at + REWARD_GAP)
end

----------------------------------------------------------------------------------------------------
-- The gate
----------------------------------------------------------------------------------------------------
-- why an automatic item of priority prio cannot show now (nil: it can); blocking: a Reward that takes the screen (the
-- daily window); self: the caller's waiter id (Gate.enter), so it does not wait for itself
function Gate.why(prio: number, blocking: boolean?, self: number?): string?
	if not player or prio <= P.State then
		return nil
	end
	local q = Gate.quiet()
	if q == "total" then
		return "quiet"
	end
	if prio == P.Reward and not blocking then
		return nil
	end
	if q == "settle" then
		return "settle"
	end
	if s.card or s.holder or s.esc or GuiService.MenuIsOpen or Gate.nativeOpen() or Gate.windowOpen() then
		return "busy"
	end
	local t = now()
	if t - s.lastPop < GAP then
		return "gap"
	end
	if prio >= P.Ask then
		if t - s.lastReward < REWARD_GAP then
			return "reward"
		end
		if not Gate.payoutReady() then
			return "first"
		end
	end
	for id, w in waiters do
		if id ~= self and w.prio < prio and t - w.since < HOLD_MAX then
			return "queue"
		end
	end
	return nil
end
function Gate.free(prio: number, blocking: boolean?, self: number?): boolean
	return Gate.why(prio, blocking, self) == nil
end
-- a waiter: while entered, a lower priority waits for it (up to HOLD_MAX s)
function Gate.enter(prio: number): number
	seq += 1
	waiters[seq] = { prio = prio, since = now() }
	return seq
end
function Gate.leave(id: number?)
	if id then
		waiters[id] = nil
	end
end
-- yields until free(prio) has held o.hold s (and o.test() too); false after o.within s or when o.abort() says so
function Gate.wait(prio: number, o: { [string]: any }?): boolean
	local opts = o or {}
	local id = Gate.enter(prio)
	local stop = now() + (tonumber(opts.within) or 120)
	local hold = tonumber(opts.hold) or 0
	local since: number? = nil
	local ok = false
	local said: string? = nil
	while now() < stop do
		local abort = opts.abort
		if abort and abort() then
			break
		end
		local why = Gate.why(prio, opts.blocking, id)
		if why == nil and opts.test and not opts.test() then
			why = "test"
		end
		if why ~= said then
			said = why
			Gate.log(opts.name or prio, why or "free")
		end
		if why == nil then
			since = since or now()
			if now() - (since :: number) >= hold then
				ok = true
				break
			end
		else
			since = nil
		end
		task.wait(0.25)
	end
	Gate.leave(id)
	return ok
end

----------------------------------------------------------------------------------------------------
-- Robux
----------------------------------------------------------------------------------------------------
-- no strong pulse or tick on the pass card (robuxOk): the tutorial, a first session before its first earnings, and before
-- the save loaded (TutStep unknown). Its idle motion no longer waits for this (A, 2026-12-24, user: "anche durante il tutorial")
function Gate.robuxStill(): boolean
	local step = attr("TutStep")
	if typeof(step) ~= "number" then
		return not s.tutAssumed
	end
	if step > 0 then
		return true
	end
	return not Gate.payoutReady()
end
function Gate.robuxOk(): boolean
	if Gate.robuxStill() then
		return false
	end
	local t = now()
	if t - s.lastRobux < ROBUX_EVERY or t - s.purchaseAt < AFTER_BUY then
		return false
	end
	return Gate.free(P.Robux)
end
function Gate.robuxStamp()
	s.lastRobux = now()
	s.lastPop = now()
end
function Gate.slotsOk(): boolean
	return s.slots
end
-- (B, 2026-12-19, phone UI) a phone's R$ slot may show: the slots are open and PHONE_AFTER_EARN s have gone since the first
-- tokens earned in this heist (B, 2026-12-19, phone UI: and, on a phone, the screen was free; see the top)
function Gate.phoneSlotsOk(): boolean
	return s.phoneSlots
end
-- (B, 2026-12-19, phone UI) a phone as the R$ slot's clients see one (touch + compact screen). Shared/Device is loaded on
-- the first ask (it requires nothing; only the client asks)
local deviceMod: any = nil -- (B, 2026-12-19, phone UI)
local function phoneNow(): boolean -- (B, 2026-12-19, phone UI)
	if not deviceMod then
		local parent = script.Parent
		local m = if parent then parent:FindFirstChild("Device") else nil
		if m and m:IsA("ModuleScript") then
			local ok, d = pcall(require, m)
			if ok then
				deviceMod = d
			end
		end
		if not deviceMod then
			return false
		end
	end
	local ok, on = pcall(function()
		return deviceMod.input() == "touch" and deviceMod.compact()
	end)
	return ok and on == true
end

----------------------------------------------------------------------------------------------------
-- Watching (client only)
----------------------------------------------------------------------------------------------------
if player and RunService:IsClient() then
	task.spawn(function()
		pg = player:WaitForChild("PlayerGui")
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch or ACTION_KEYS[input.KeyCode] then
			s.lastInput = now()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(_prompt: ProximityPrompt, who: Player)
		if who == player then
			s.lastInput = now()
		end
	end)
	player:GetAttributeChangedSignal("LobbyPlayPulse"):Connect(function()
		s.walkUntil = now() + WALK_MAX -- PLAY pressed: the walk to the pad (LobbyPlayClient)
	end)
	player:GetAttributeChangedSignal("PadName"):Connect(function()
		s.walkUntil = -math.huge -- on the pad (PadName), or off it again
	end)
	-- (B, 2026-12-19, phone UI) a new lobby visit: its automatic card is still to come (review: lobbyVisit also notes the
	-- leaving, so the next arrival resets the count whoever looks first)
	player:GetAttributeChangedSignal("InLobby"):Connect(lobbyVisit)
	local function tut()
		local step = attr("TutStep")
		if typeof(step) ~= "number" then
			return
		end
		if step > 0 then
			s.firstSession = true
			s.tutorialDoneAt = nil
			s.firstPayoutAt = nil
		elseif s.firstSession and not s.tutorialDoneAt then
			s.tutorialDoneAt = now()
			s.tokens = num("Tokens")
		end
	end
	tut()
	player:GetAttributeChangedSignal("TutStep"):Connect(tut)
	player:GetAttributeChangedSignal("Tokens"):Connect(function()
		local v = num("Tokens")
		local was = s.tokens
		if s.tutorialDoneAt and not s.firstPayoutAt and inHeist() and was and v > was then
			s.firstPayoutAt = now() -- the first tokens earned after the tutorial
			Gate.log("first earnings")
		end
		-- (B, 2026-12-19, phone UI) the first earnings in this heist (the base follows any spending before them)
		if s.heistOn and inHeist() and not s.heistEarnAt then
			local base = s.heistTokens
			if base == nil or v < base then
				s.heistTokens = v
			elseif v > base then
				s.heistEarnAt = now()
				Gate.log("heist earnings")
			end
		end
		s.tokens = v
	end)
	for _, ev in { "PromptGamePassPurchaseFinished", "PromptPurchaseFinished" } do
		pcall(function()
			(MarketplaceService :: any)[ev]:Connect(function(who: any, _id: any, bought: any)
				if who == player then
					purchaseClosed(bought)
				end
			end)
		end)
	end
	pcall(function()
		MarketplaceService.PromptProductPurchaseFinished:Connect(function(uid: number, _id: number, bought: boolean)
			if uid == player.UserId then
				purchaseClosed(bought)
			end
		end)
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < 0.2 then
			return
		end
		acc = 0
		local t = now()
		local top = screen("WH_LobbyTop")
		if inLobby() and top and top.Enabled then
			s.hudOnAt = s.hudOnAt or t
		else
			s.hudOnAt = nil
		end
		local hud = screen("HeistHud")
		if inHeist() and hud and hud.Enabled and not Gate.sceneOn() then
			s.controlAt = s.controlAt or t
		else
			s.controlAt = nil
		end
		local ending = screen("WH_Ending")
		local results = ending and ending:FindFirstChild("Results")
		if ending and ending.Enabled and results and results:IsA("GuiObject") and results.Visible then
			s.resultsAt = s.resultsAt or t
		else
			s.resultsAt = nil
		end
		-- the PIGGY / MAX slots: at once for a returning player, after the first earnings (and a calm moment) in a first
		-- session; once open they stay
		local ctl = s.controlAt
		if not s.tutAssumed and ctl and t - ctl >= TUT_UNKNOWN and typeof(attr("TutStep")) ~= "number" then
			s.tutAssumed = true
			Gate.log("no TutStep: counts as done")
		end
		if not s.slots and inHeist() and s.controlAt and (typeof(attr("TutStep")) == "number" or s.tutAssumed) then
			if not s.firstSession then
				s.slots = true
				changed:Fire("slots")
			elseif Gate.payoutReady() and t - s.lastRobux >= ROBUX_EVERY and Gate.free(P.Robux) then
				s.slots = true
				Gate.robuxStamp()
				Gate.log("slots open")
				changed:Fire("slots")
			end
		end
		-- (B, 2026-12-19, phone UI) a phone's R$ slot: closed when a heist begins (and after it), open PHONE_AFTER_EARN s after
		-- the first earnings in it once the slots are open (a first session keeps its own rules on top)
		local heist = inHeist()
		if heist ~= s.heistOn then
			s.heistOn = heist
			s.heistEarnAt = nil
			s.heistTokens = if heist and typeof(attr("Tokens")) == "number" then num("Tokens") else nil
			if s.phoneSlots then
				s.phoneSlots = false
				changed:Fire("slots")
			end
		end
		local earned = s.heistEarnAt
		local after = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevPhoneSlotAfter") else nil
		after = if typeof(after) == "number" then after else PHONE_AFTER_EARN
		if heist and not s.phoneSlots and s.slots and earned and t - earned >= after then
			-- (B, 2026-12-19, phone UI) a phone: the slot's turn waits for a free screen (Gate.why at Robux priority) and
			-- stamps the Robux pacing; after PHONE_SOFT_MAX s more only a pop-up gap, reward gap or queue gives way (a window,
			-- card, event, scene, the tutorial or the match over still hold it). Elsewhere nobody shows it: open, no stamp
			local onPhone = phoneNow()
			local why = if onPhone then Gate.why(P.Robux) else nil
			if why and PHONE_SOFT[why] and t - earned - after >= PHONE_SOFT_MAX and Gate.payoutReady() then
				why = nil
			end
			if why ~= phoneWhy then
				phoneWhy = why
				if why then
					Gate.log("phone slots wait", why)
				end
			end
			if why == nil then
				s.phoneSlots = true
				if onPhone then
					Gate.robuxStamp()
				end
				Gate.log("phone slots open", if onPhone then "(Robux stamped)" else "(not a phone: no stamp)")
				changed:Fire("slots")
			end
		end
	end)
end

return Gate
