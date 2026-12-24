--!strict
-- PassAdvisor (Agent A, 2026-11-24, record A-2026-11-24-pass-recommendation-card; vault note "Weekend Heist - Pass Card"):
-- the heist's pass card (StarterGui/WH_PassCard, built by FolkStudUI.passCard). User 2026-11-24: a card always on screen
-- that recommends the game pass that fits what the player just did, with a highlight around it; when the recommendation
-- changes it pulses harder for a moment, then goes back to its idle highlight. Decided with the user (20 answers and the
-- approved mockups): a standing card in the right column between the quest strip and the token / gem counters on every
-- device (the counters move down when the card needs the room), fully transparent, a big breathing gold glow and rays
-- behind the icon; tap / click / H opens Roblox's prompt for that pass (RobuxShopService "Buy"); in the tutorial too (2026-11-26);
-- it changes at most every 2 minutes and pulses at most 3 times in 10 minutes, at a calm moment, with a light tick; it
-- cannot be hidden; passes first, then products (2x boost, token pack) when the fitting passes are owned; in the lobby
-- too (no strong pulse); gone at the end of the match; the same in combat. Every number shown is real: the price comes
-- from Roblox (RobuxShopClient puts it on WH_LobbyRobux as Price_<Key>), the lines name what the pass does.
-- Triggers (all measured on this client; the 5-minute windows roll):
--   (2026-11-26: all in the last 2 minutes, WINDOW; they were 5 to 8 minutes)
--   bagFull      the bag filled in the last 2 min, quickly (75 s or less)        -> BIG BAG
--   (A, 2026-12-10, record A-2026-12-10-analytics-progression-description: every bag holds 30% more, so a bag takes ~30%
--   longer to fill and a trip to burn comes ~1.3x less often: quick fill 75 -> 98 s, longWalk 25 -> 19 s)
--   (A, 2026-12-13, record A-2026-12-13-bag-rebalance: each tool's own bag fills in ~20-30 s again and bags are offered
--   one tool later, so both are back to the old values: quick fill 98 -> 75 s, longWalk 19 -> 25 s)
--   slowFill     the bag filled in the last 2 min, slowly                         -> AUTO GRAB
--   furnaceWait  12+ s standing by a burning machine after a deposit             -> AUTO BURN
--   longWalk     25+ s walking with a full bag                                    -> AUTO BURN, late game FAST LEGS
--   savingGap    the Advisor's next purchase is 3+ min of income away            -> VIP (gear next) / 2x TOKENS
--   tokenRain / gemRain  just after a TOKEN RAIN / GEM RAIN                       -> 2x TOKENS / 2x GEMS
--   start / lobby: the default order; owned or unpriced items are skipped, then the next of each chain.
-- Measured for the Creator Dashboard by ServerScriptService/PassAdvisorService (Remotes.PassCard: Shown, Tap).
-- Studio test: WH_PassCard attributes DevTrigger (a trigger name forces it) and DevNoDwell (true: no 2-minute wait).
-- 2026-11-25 (Agent A, record A-2026-11-25-ui-fixes, user's playtest): the idle highlight always reads (faster, brighter rays,
-- the picture floats and sways); the strong pulse only on a change, in the lobby too; the lobby card on the right like the
-- heist's.

-- (Agent A, 2026-11-26, record A-2026-11-26-pass-card-rotation; user: "secondo te sarebbe meglio se ogni due minuti cambia ma
-- in base a cosa sta facendo il player in quel momento?", then "Sì, implementala") Every 2 minutes (CYCLE) the card picks
-- again (nextPick): for what the player did in the last 2 minutes, the first pass of that signal's chain that is not the
-- one shown (the shown one stays when its chain has no other); with no signal, the next pass not owned in the default
-- order (START, LOBBY in the lobby), in turn. It never changes during an event (raid, rain), a cutscene or right after a
-- purchase or notice; otherwise at a calm moment, or quietly after 25 s. A bought pass is replaced at once; the strong
-- pulse stays at 3 in 10 minutes. Studio: WH_PassCard attribute DevCycle (seconds) shortens the 2 minutes.
-- (B, 2026-12-19, phone UI; the user's choices: "Small chip, no rays", "Two taps on phones", "Hide pass card in tutorial")
-- on a touch screen or a compact view only (PC and gamepad unchanged):
--   * the card is a small chip: 55% of the HUD scale (~64 x 84 pt on a phone), the icon, the price and the name in fixed
--     sizes (~11 px), no white line, no rays, no motion, no strong pulse (setChip, layoutHeist);
--   * in the lobby it stands at the bottom-right (AnchorPoint 1, 1: it grows only upward), its bottom 8 px above Roblox's
--     jump button read inside TouchGui (jumpReserve: the card's AbsolutePosition read ~45 px off the jump button's, so the
--     old check left it on the jump), its top under the lobby counters + 8; smaller if it must (to 80%), else hidden there;
--   * on touch the first tap arms it for 3 s (TAP AGAIN, pressed in, a click) and only a second tap opens Roblox's
--     prompt; taps wait 0.6 s after the card moves, changes pick, pulses or shows (buy, settle);
--   * (hidden in the tutorial until 2026-12-24; user: "rendi la card gamepass visibile a tutti anche durante il
--     tutorial": it now shows there on every device, record A-2026-12-24-pass-card-idle).
-- (B, 2026-12-19, phone icons; user: "the icons are still too big on mobile") a phone (touch + compact) draws the chip at
-- 42% of the HUD scale (PHONE_K: ~49 x 64 px, was 55%: 63 x 83), its price and name at 11 px (setChip; nameFits).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Device = require(Shared:WaitForChild("Device")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any
local Config = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local Advisor = require(Shared:WaitForChild("Advisor")) :: any
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
-- (A, 2026-12-15, record A-2026-12-15-popup-pacing; vault note "Weekend Heist - Prompt Pacing"; user approved) a strong
-- pulse only when the shared gate allows a Robux moment (PromptGate.robuxOk: not in the tutorial nor before a first
-- session's first earnings, one every 2 min, never within 10 s of a reward, 60 s after a purchase, no other pop-up up) and
-- only while the card shows. (A, 2026-12-24, record A-2026-12-24-pass-card-idle; user: "che funzioni quando deve
-- funzionare, anche durante il tutorial") The idle motion no longer waits for the gate: see IDLE
local Gate = require(Shared:WaitForChild("PromptGate")) :: any
local icons = ReplicatedStorage:WaitForChild("UiIcons"):GetAttributes()
local remotes = ReplicatedStorage:WaitForChild("Remotes", math.huge)
local shopRemote = remotes:WaitForChild("RobuxShop", 60) :: RemoteEvent?
local cardRemote = remotes:WaitForChild("PassCard", 60) :: RemoteEvent?

local pg = player:WaitForChild("PlayerGui")
local gui = pg:WaitForChild("WH_PassCard") :: ScreenGui
local root = gui:WaitForChild("Root") :: Frame
local fit = root:WaitForChild("Fit") :: UIScale
local card = root:WaitForChild("Card") :: TextButton
local stage = card:WaitForChild("Stage") :: Frame
local pop = stage:WaitForChild("Pop") :: UIScale
local strip = stage:WaitForChild("Strip") :: Frame
local lineLabel = strip:WaitForChild("Line") :: TextLabel
local rays = stage:WaitForChild("Rays") :: ImageLabel
local iconHolder = stage:WaitForChild("Icon") :: Frame
local nameLabel = stage:WaitForChild("Name") :: TextLabel
local priceText = stage:WaitForChild("Price"):WaitForChild("Text") :: TextLabel
local keyBadge = stage:WaitForChild("Key") :: Frame

local robuxGui: ScreenGui? = nil
task.spawn(function()
	robuxGui = pg:WaitForChild("WH_LobbyRobux", 60) :: ScreenGui?
end)

local W, H = Folk.PASS_CARD.W, Folk.PASS_CARD.H
local IS_STUDIO = RunService:IsStudio()

----------------------------------------------------------------------------------------------------
-- What the card can show
----------------------------------------------------------------------------------------------------
local THIN = { crown = true, gem = true, chipCase = true, token = true, gift = true } -- art with its own thin outline
local INFO: { [string]: { icon: string, line: string, name: string?, small: string? } } = {
	StarterPack = { icon = "vault", line = "AUTO GRAB + 2X TOKENS 1H\n100 GEMS + DIE + DUFFEL" }, -- (B, 2026-12-07, record B-2026-12-07-starter-pack-kit; 2026-12-08, B-2026-12-08-starter-pack-auto-grab: + AUTO GRAB, by importance)
	HighRoller = { icon = "chipCase", line = "EVERY PASS IN ONE" },
	VIP = { icon = "crown", line = "20% OFF + MAXED BRANCH\nLUCKY DIE + GYM DUFFEL" }, -- (B, 2026-12-07, records B-2026-12-07-vip-description and -vip-duffel-texts: every VIP perk)
	TokenLevels = { icon = "tokenBonus", line = "MORE TOKENS FOREVER" }, -- (A, 2026-12-13) TOKEN LEVELS (was 2x TOKENS): paint() says the next level
	AutoSell = { icon = "fire", line = "BAG SELLS + BURNS ITSELF" },
	BigBag = { icon = "bagUpgrade", line = "BAGS HOLD TWICE AS MUCH" },
	AutoGrab = { icon = "magnet", line = "NEARBY CASH FLIES TO YOU" },
	FastLegs = { icon = "shoe", line = "WALK 30% FASTER" },
	DoubleGems = { icon = "gem", line = "DOUBLE THE GEMS YOU EARN" },
	Boost = { icon = "clock", line = "2X TOKENS FOR 30 MIN", name = "2X BOOST" },
	TokenPack = { icon = "token", line = "TOKENS FOR YOUR NEXT BUY", name = "TOKEN PACK" },
}
-- the line said for what just happened (else the item's own line)
local LINES: { [string]: { [string]: string } } = {
	bagFull = { BigBag = "BAG FULL? DOUBLE IT", AutoSell = "FULL BAGS SELL THEMSELVES", AutoGrab = "FILL YOUR BAG FASTER" },
	slowFill = { AutoGrab = "CASH FLIES TO YOU", BigBag = "FEWER TRIPS, BIGGER BAG" },
	furnaceWait = { AutoSell = "NO MORE FURNACE WAITS", FastLegs = "BACK TO THE CASH FASTER" },
	longWalk = { AutoSell = "SKIP THE WALK TO BURN", FastLegs = "LONG WALK? GO 30% FASTER", BigBag = "FEWER TRIPS, BIGGER BAG" },
	savingGap = { VIP = "20% OFF + MAXED BRANCH\nLUCKY DIE + GYM DUFFEL", Boost = "2X TOKENS FOR 30 MIN", TokenPack = "TOKENS FOR YOUR NEXT BUY" },
	tokenRain = { Boost = "2X TOKENS FOR 30 MIN" },
	gemRain = { DoubleGems = "DOUBLE EVERY GEM YOU EARN" },
}
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault 00 Projects/Weekend Heist/Rack Viewer and Tool Capacity - Design)
-- Shared/ReleaseFlags.RackV2: the bags are gone (each tool holds its own CAPACITY), so the lines that named a bag say what
-- the same perks give now: BIG BAG = x2 capacity on every tool; VIP and the STARTER PACK = the Lucky Die at max capacity
-- (was the Gym Duffel). The triggers are unchanged (they read the capacity, BagCapacity). Off: nothing changes.
do
	local flags = require(Shared:WaitForChild("ReleaseFlags")) :: any
	if flags.RackV2 then
		INFO.StarterPack.line = "AUTO GRAB + 2X TOKENS 1H\n100 GEMS + MAXED DIE" -- was "... + DIE + DUFFEL"
		INFO.VIP.line = "20% OFF + MAXED BRANCH\nLUCKY DIE MAX CAPACITY" -- was "... LUCKY DIE + GYM DUFFEL"
		INFO.BigBag.line = "2X CAPACITY ON EVERY TOOL" -- was "BAGS HOLD TWICE AS MUCH"
		LINES.bagFull.BigBag = "FULL? DOUBLE YOUR CAPACITY" -- was "BAG FULL? DOUBLE IT"
		LINES.slowFill.BigBag = "FEWER TRIPS, 2X CAPACITY" -- was "FEWER TRIPS, BIGGER BAG"
		LINES.longWalk.BigBag = "FEWER TRIPS, 2X CAPACITY"
		-- (B, 2026-12-18, RackV2) AUTO BURN and AUTO GRAB named the bag too
		INFO.AutoSell.line = "FULL LOAD SELLS + BURNS ITSELF" -- was "BAG SELLS + BURNS ITSELF"
		LINES.bagFull.AutoSell = "FULL LOADS SELL THEMSELVES" -- was "FULL BAGS SELL THEMSELVES"
		LINES.bagFull.AutoGrab = "FILL UP FASTER" -- was "FILL YOUR BAG FASTER"
		LINES.savingGap.VIP = INFO.VIP.line
	end
end
-- (A, 2026-12-22, record A-2026-12-22-monetization; user: "tutti i gamepass devono essere gia visibili dalla prima
-- partita") Shared/OfferFlags.Card. On:
--   * until every offer was on screen once (SEEN s each), the card changes every SHOW_CYCLE s, quietly, to one not seen
--     yet: first the ones that fit what the player just did, then the START / LOBBY order. Then the old 2 minutes;
--   * HIGH ROLLER shows in the heist too, so all the passes are there;
--   * the NEXT tool's INSTANT (Robux, this match only: its name and line say so) is one of the offers, and the first one
--     while the player is saving up. The server's rule stays the judge (MatchToolShop.BuyRefusal).
-- PIGGY POP and MAX TOOL are not on the card: they have their own hotbar slots.
local OFFERS = (require(Shared:WaitForChild("OfferFlags")) :: any).Card == true
local SHOW_CYCLE, SEEN = 30, 8
local NEXT = "NextTool" -- stands for the next tool's INSTANT in the lists below
local PREFIX = Config.MatchToolPrefix or "MatchTool_"
local seenFor: { [string]: number } = {} -- seconds each offer was really on screen
if OFFERS then
	-- (2026-12-22, user: "ma cos e questo?") name and picture of each tool: the UPGRADES window's cut-outs (HUD.UpgradeHub
	-- TOOL_ICONS: keep the two alike). They were the products' icons on Roblox, which sit on a teal square
	local SHORT: { [string]: { string } } = {
		CashBucket = { "CASH BUCKET", "rbxassetid://111963052396269" },
		LuckyDie = { "LUCKY DIE", "rbxassetid://87617947584629" },
		BillRake = { "BILL RAKE", "rbxassetid://114921848726210" },
		BandMagnet = { "BAND MAGNET", "rbxassetid://117253748851634" },
		IndustrialVacuum = { "VACUUM", "rbxassetid://101463541961724" },
		DominoChip = { "DOMINO CHIP", "rbxassetid://78502312956201" },
		JackpotGauntlet = { "GAUNTLET", "rbxassetid://126000806099290" },
	}
	for tool, look in SHORT do
		local item = Config.ByKey[PREFIX .. tool]
		if item then
			local iconKey = "instant_" .. tool
			-- small: a small screen has no white line, so the name itself says that it is for one match
			INFO[item.Key] = { icon = iconKey, line = "GET IT NOW\nTHIS MATCH ONLY", name = "INSTANT\n" .. look[1], small = look[1] .. "\nFOR 1 MATCH" }
			icons[iconKey] = look[2]
			THIN[iconKey] = true -- (its outline is in the picture: no black copies behind it)
		end
	end
end
local PRIORITY = { furnaceWait = 9, bagFull = 8, longWalk = 7, slowFill = 6, gemRain = 5, tokenRain = 5, savingGap = 4 }
local CYCLE = 120 -- (2026-11-26) seconds between two picks
local WINDOW = 120 -- (2026-11-26) the signals look at this many seconds back
local START = { "StarterPack", "BigBag", "AutoSell", "TokenLevels", "VIP", "FastLegs", "AutoGrab", "DoubleGems", "Boost", "TokenPack" }
local LOBBY = { "StarterPack", "HighRoller", "VIP", "DoubleGems", "TokenLevels", "BigBag", "AutoSell", "FastLegs", "AutoGrab" }
if OFFERS then
	START = { "StarterPack", NEXT, "BigBag", "AutoSell", "VIP", "TokenLevels", "AutoGrab", "FastLegs", "HighRoller", "DoubleGems", "Boost", "TokenPack" }
end
if Config.ByKey.RakePass then -- (A, 2026-12-22) FOREVER RAKE (Shared/OfferFlags.RakePass)
	INFO.RakePass = { icon = "rakePass", line = "START WITH THE BILL RAKE\nEVERY MATCH, MAX CAPACITY" }
	icons.rakePass = (Config.ByKey.RakePass :: any).Art
	THIN.rakePass = true -- (its outline is in the picture)
	table.insert(START, table.find(START, "VIP") or #START, "RakePass")
	table.insert(LOBBY, table.find(LOBBY, "VIP") or #LOBBY, "RakePass")
end

local function attr(o: Instance, name: string): number
	local v = o:GetAttribute(name)
	return if typeof(v) == "number" then v else 0
end
local function priceOf(key: string): number?
	local g = robuxGui
	local v = g and g:GetAttribute("Price_" .. key)
	return if typeof(v) == "number" then v else nil
end
local function inHeist(): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true
end
local function inLobby(): boolean
	return player:GetAttribute("InLobby") == true
end
local function ownsAll(keys: { string }): boolean
	for _, k in keys do
		if not ShopPrice.HasPass(player, k) then
			return false
		end
	end
	return true
end
-- (A, 2026-12-22) the key of the next tool's INSTANT, nil when it cannot be sold now (asked at most once a second)
local toolKeyAt, toolKey = -math.huge, nil :: string?
local function nextToolKey(): string?
	if os.clock() - toolKeyAt < 1 then
		return toolKey
	end
	toolKeyAt, toolKey = os.clock(), nil
	local tut = player:GetAttribute("TutStep")
	if not OFFERS or not inHeist() or player:GetAttribute("Eliminated") == true or (typeof(tut) == "number" and tut > 0) then
		return nil
	end
	local ok, opts = pcall(Advisor.Options, player)
	if ok and typeof(opts) == "table" then
		for _, o in opts do
			if o.Kind == "Tool" then
				toolKey = PREFIX .. tostring(o.Id)
				break
			end
		end
	end
	return toolKey
end
-- the real key of a list entry (NEXT: the next tool's INSTANT)
local function entry(key: string): string
	return if key == NEXT then (nextToolKey() or NEXT) else key
end
local function available(key: string): boolean
	local item = Config.ByKey[key]
	if OFFERS and item and item.Grant and item.Grant.MatchTool then
		return key == nextToolKey() and Config.OnSale(item) and priceOf(key) ~= nil
	end
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS: available while the next level is
	if item and item.Levels then
		local nextKey = ShopPrice.NextTokenKey(player)
		return nextKey ~= nil and available(nextKey)
	end
	if not item or not Config.OnSale(item) or priceOf(key) == nil then
		return false
	end
	if item.Kind == "Pass" then
		if ShopPrice.HasPass(player, key) then
			return false
		end
		if item.Includes and (ownsAll(item.Includes) or not (inLobby() or OFFERS)) then
			return false -- the bundle: lobby only, and only while it still gives something
		end
		return true
	elseif item.Kind == "Boost" then
		return attr(player, "BoostLeft") <= 0 and inHeist()
	elseif item.Grant and item.Grant.Tokens then
		-- (B, 2026-11-27, release review #5) token packs only during an active heist, the same rule as RobuxShopService's
		-- Buy: in the heist, not out (Eliminated), no GAME OVER (EventState), not won (LoopState Completed)
		local ev = ReplicatedStorage:FindFirstChild("EventState")
		local loop = ReplicatedStorage:FindFirstChild("LoopState")
		return inHeist() and player:GetAttribute("Eliminated") ~= true
			and not (ev ~= nil and ev:GetAttribute("GameOver") == true)
			and not (loop ~= nil and loop:GetAttribute("Completed") == true)
	end
	return inHeist() -- token packs: in the heist only
end

----------------------------------------------------------------------------------------------------
-- Signals
----------------------------------------------------------------------------------------------------
local now = os.clock
local fulls: { { t: number, dur: number } } = {}
local walkBuckets: { { t: number, s: number } } = {}
local waitBuckets: { { t: number, s: number } } = {}
local tokenSamples: { { t: number, v: number } } = {}
local emptyAt, wasFull, lastBagChange, lastNotice = now(), false, 0, 0
local rainUntil: { [string]: number } = {}
local depositMachine: Model? = nil
local depositUntil = 0

local function sumSince(list: { { t: number, s: number } }, since: number): number
	local s = 0
	for i = #list, 1, -1 do
		local b = list[i]
		if b.t < since then
			break
		end
		s += b.s
	end
	return s
end
local function addBucket(list: { { t: number, s: number } }, amount: number)
	local t = now()
	local last = list[#list]
	if last and t - last.t < 5 then
		last.s += amount
	else
		table.insert(list, { t = t, s = amount })
		while #list > 0 and t - list[1].t > 600 do
			table.remove(list, 1)
		end
	end
end

local function machines(): { Model }
	local casino = workspace:FindFirstChild("Casino")
	local folder = casino and casino:FindFirstChild("BurnMachines")
	local out = {}
	if folder then
		for _, m in folder:GetChildren() do
			if m:IsA("Model") then
				table.insert(out, m)
			end
		end
	end
	return out
end
local function rootPart(): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end
local function nearestMachine(maxDist: number): Model?
	local r = rootPart()
	if not r then
		return nil
	end
	local best, bestD = nil, maxDist
	for _, m in machines() do
		local d = (m:GetPivot().Position - r.Position).Magnitude
		if d < bestD then
			best, bestD = m, d
		end
	end
	return best
end

local function onBag()
	local n, cap = attr(player, "BagSpace"), attr(player, "BagCapacity")
	lastBagChange = now()
	if cap <= 0 then
		return
	end
	if n <= 0 then
		if wasFull or n == 0 then
			-- emptied: a deposit (by a machine, unless AUTO BURN did it)
			local m = nearestMachine(28)
			if m then
				depositMachine, depositUntil = m, now() + 60
			end
		end
		emptyAt = now()
		wasFull = false
	elseif n >= cap and not wasFull then
		wasFull = true -- (also during a MAX TOOL lend: a partial deposit or a steal of its haul afterwards is not a fill)
		if player:GetAttribute("BagUnlimited") ~= true then -- (A, 2026-12-11) a MAX TOOL haul is not a bag filled
			table.insert(fulls, { t = now(), dur = now() - emptyAt })
			while #fulls > 0 and now() - fulls[1].t > 600 do
				table.remove(fulls, 1)
			end
		end
	elseif n < cap * 0.5 then
		wasFull = false
	end
end
player:GetAttributeChangedSignal("BagSpace"):Connect(onBag)
player:GetAttributeChangedSignal("NoticeId"):Connect(function()
	lastNotice = now()
end)

local eventState = ReplicatedStorage:WaitForChild("EventState", 30)
local lastEvent: string? = nil
if eventState then
	local function phase()
		local p, ev = eventState:GetAttribute("Phase"), eventState:GetAttribute("Event")
		if p ~= "Idle" and typeof(ev) == "string" then
			lastEvent = ev
		elseif p == "Idle" and lastEvent then
			if lastEvent == "GemRain" then
				rainUntil.gemRain = now() + 75
			elseif lastEvent == "TokenRain" then
				rainUntil.tokenRain = now() + 75
			end
			lastEvent = nil
		end
	end
	eventState:GetAttributeChangedSignal("Phase"):Connect(phase)
	phase()
end
local function eventBusy(): boolean
	return eventState ~= nil and (eventState :: Instance):GetAttribute("Phase") ~= nil and (eventState :: Instance):GetAttribute("Phase") ~= "Idle"
end

-- sampled 4 times a second: walking with a full bag, standing by a burning machine
local sampleAt = 0
local function sample(dt: number)
	local r = rootPart()
	if not r or not inHeist() then
		return
	end
	local speed = Vector3.new(r.AssemblyLinearVelocity.X, 0, r.AssemblyLinearVelocity.Z).Magnitude
	local n, cap = attr(player, "BagSpace"), attr(player, "BagCapacity")
	if cap > 0 and n >= cap * 0.8 and speed > 6 and player:GetAttribute("BagUnlimited") ~= true then
		addBucket(walkBuckets, dt)
	end
	local m = depositMachine
	if m and now() < depositUntil and m.Parent then
		local d = (m:GetPivot().Position - r.Position).Magnitude
		local burning = m:GetAttribute("Burning") == true or attr(m, "BurnTimeLeft") > 0
		if d > 40 or not burning then
			depositMachine = nil
		elseif d < 24 and speed < 3 then
			addBucket(waitBuckets, dt)
		end
	end
end

local tokenAt = 0
local function sampleTokens()
	local t = now()
	table.insert(tokenSamples, { t = t, v = attr(player, "Tokens") })
	while #tokenSamples > 0 and t - tokenSamples[1].t > 200 do
		table.remove(tokenSamples, 1)
	end
end
-- tokens earned a minute over the last 3 minutes (rises only: purchases are not income)
local function incomePerMin(): number
	local gained, span = 0, 0
	for i = 2, #tokenSamples do
		local d = tokenSamples[i].v - tokenSamples[i - 1].v
		if d > 0 then
			gained += d
		end
	end
	if #tokenSamples >= 2 then
		span = tokenSamples[#tokenSamples].t - tokenSamples[1].t
	end
	return if span >= 30 then gained / (span / 60) else 0
end

-- the triggers active now, best first
local function triggers(): { string }
	local t = now()
	local list: { string } = {}
	local forced = IS_STUDIO and gui:GetAttribute("DevTrigger")
	if typeof(forced) == "string" and PRIORITY[forced] then
		return { forced }
	end
	-- bag fills in the last 2 minutes: quick ones (75 s or less from empty) or slow ones
	local fast, slow = 0, 0
	for _, f in fulls do
		if t - f.t <= WINDOW then
			if f.dur <= 75 then -- (2026-12-13) bag rebalance: was 98 (2026-12-10: 75 -> 98)
				fast += 1
			else
				slow += 1
			end
		end
	end
	if fast >= 1 then
		table.insert(list, "bagFull")
	elseif slow >= 1 then
		table.insert(list, "slowFill")
	end
	if sumSince(waitBuckets, t - WINDOW) >= 12 then
		table.insert(list, "furnaceWait")
	end
	if sumSince(walkBuckets, t - WINDOW) >= 25 then -- (2026-12-13) bag rebalance: was 19 (2026-12-10: 25 -> 19)
		table.insert(list, "longWalk")
	end
	for k, untilT in rainUntil do
		if t < untilT then
			table.insert(list, k)
		end
	end
	-- saving up for the Advisor's next purchase
	local ok, opt = pcall(Advisor.Pick, player)
	if ok and opt and typeof(opt.Cost) == "number" then
		local missing = opt.Cost - attr(player, "Tokens")
		local rate = incomePerMin()
		if missing > 0 and rate > 0 and missing / rate >= 3 then
			table.insert(list, "savingGap")
		end
	end
	table.sort(list, function(a, b)
		return (PRIORITY[a] or 0) > (PRIORITY[b] or 0)
	end)
	return list
end

local function lateGame(): boolean
	local ls = ReplicatedStorage:FindFirstChild("LoopState")
	if not ls then
		return false
	end
	local total, left = attr(ls, "TotalItems"), attr(ls, "VaultItems")
	return total > 0 and left / total < 0.55
end
local function chain(trigger: string): { string }
	if trigger == "bagFull" then
		return { "BigBag", "AutoSell", "AutoGrab", "FastLegs" }
	elseif trigger == "slowFill" then
		return { "AutoGrab", "BigBag", "TokenLevels" }
	elseif trigger == "furnaceWait" then
		return { "AutoSell", "FastLegs", "TokenLevels" }
	elseif trigger == "longWalk" then
		return if lateGame() then { "FastLegs", "AutoSell", "BigBag" } else { "AutoSell", "FastLegs", "BigBag" }
	elseif trigger == "savingGap" then
		local ok, opt = pcall(Advisor.Pick, player)
		local gear = ok and opt and (opt.Kind == "Tool" or opt.Kind == "Bag" or opt.Kind == "Weapon")
		if OFFERS and gear then
			return { entry(NEXT), "VIP", "TokenLevels", "Boost", "TokenPack" }
		end
		return if gear then { "VIP", "TokenLevels", "Boost", "TokenPack" } else { "TokenLevels", "VIP", "Boost", "TokenPack" }
	elseif trigger == "tokenRain" then
		return { "TokenLevels", "Boost" }
	elseif trigger == "gemRain" then
		return { "DoubleGems" }
	elseif trigger == "lobby" then
		return LOBBY
	end
	return START
end
local function choose(): (string?, string)
	if inLobby() then
		for _, k in LOBBY do
			if available(k) then
				return k, "lobby"
			end
		end
		return nil, "lobby"
	end
	for _, trig in triggers() do
		for _, k in chain(trig) do
			if available(k) then
				return k, trig
			end
		end
	end
	return nil, "start"
end
local function startPick(): string?
	for _, k0 in START do
		local k = entry(k0)
		if available(k) then
			return k
		end
	end
	return nil
end

----------------------------------------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------------------------------------
local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
local current: { key: string, trigger: string }? = nil
local lastChange = -math.huge
local pulses: { number } = {}
local pending: { key: string, trigger: string, since: number }? = nil
local boost = 0
local swap = 0 -- (A, 2026-12-24) 1 when the picture changes, then down to 0: the new one grows into place (IDLE.swap)
-- (B, 2026-12-19, phone UI) two taps on touch (buy): the first arms the card for ARM_TIME s; taps wait SETTLE s after it
-- moves, changes pick, pulses or shows (settle)
local ARM_TIME, SETTLE = 3, 0.6
local ARM_GOLD = Color3.fromRGB(255, 214, 64)
local armedUntil, settleUntil = 0, 0
local armedLook = false
local lastAt = Vector2.zero
local nameText = "" -- the name paint() wrote (the armed card shows TAP AGAIN over it)
local nameColor = nameLabel.TextColor3
local function settle()
	settleUntil = now() + SETTLE
	armedUntil = 0
end

-- (Agent A, 2026-11-24, follow-up 3) the white line goes on two even lines under the name, on PC and phones alike:
-- one line came out tiny and plain wrapping left a lone word ("1H"), so it breaks at the space nearest the middle.
local function balanced(s: string): string
	if string.find(s, "\n", 1, true) then
		return s -- (B, 2026-12-07) a line with its own break keeps it
	end
	local mid, best = #s / 2, nil
	for i = 1, #s do
		if string.sub(s, i, i) == " " and (best == nil or math.abs(i - mid) < math.abs(best - mid)) then
			best = i
		end
	end
	return if best then string.sub(s, 1, best - 1) .. "\n" .. string.sub(s, best + 1) else s
end
-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) the pass a card key buys: TOKEN LEVELS buys the next level (the
-- analytics name that pass, as the purchase does)
local function realKey(key: string): string
	local item = Config.ByKey[key]
	if item and item.Levels then
		return ShopPrice.NextTokenKey(player) or key
	end
	return key
end
local function paint(key: string, trigger: string)
	local info = INFO[key]
	local item = Config.ByKey[key]
	local line = (LINES[trigger] and LINES[trigger][key]) or (info and info.line) or ""
	local name = string.upper((info and ((Device.compact() and info.small) or info.name)) or (item and item.Name) or key) -- (A, 2026-12-22: small)
	local p = priceOf(key)
	local iconName = info and info.icon or "shop"
	local image = icons[iconName]
	-- (A, 2026-12-13, approved mockup) TOKEN LEVELS: the next level, its price and icon, and what it changes
	-- ("1.4X → 1.6X EVERY TOKEN")
	local level = 0
	if item and item.Levels then
		level = ShopPrice.TokenLevel(player)
		local nextLevel = math.min(level + 1, #item.Levels)
		local nextItem = Config.ByKey[realKey(key)]
		name = if nextItem and typeof(nextItem.Name) == "string" then string.upper(nextItem.Name) else "TOKENS LV " .. nextLevel
		line = ShopPrice.TokenText(level) .. " → " .. ShopPrice.TokenText(nextLevel) .. " EVERY TOKEN"
		p = priceOf(realKey(key))
		if nextItem and typeof(nextItem.Art) == "string" then
			image = nextItem.Art
		end
	end
	gui:SetAttribute("PassLevel", level)
	lineLabel.Text = balanced(line)
	nameText = name
	nameLabel.Text = if now() < armedUntil then "TAP AGAIN" else name
	nameLabel.TextColor3 = if now() < armedUntil then ARM_GOLD else nameColor -- (B, 2026-12-19, phone UI, review) the colour with the text: a repaint while hidden (an arm cleared off screen) left the new name gold
	priceText.Text = if p then formatNumber(p) else ""
	local thin = THIN[iconName] == true
	local inks = 0
	for _, c in iconHolder:GetChildren() do
		if c:IsA("ImageLabel") then
			if c.Name == "Art" and c.Image ~= image then
				swap = 1
			end
			c.Image = if typeof(image) == "string" then image else ""
			if c.Name == "Ink" then
				inks += 1
				c.Visible = not thin or inks == 1 -- thin art: only the soft shadow copy
			end
		end
	end
	gui:SetAttribute("PassKey", key)
	gui:SetAttribute("PassTrigger", trigger)
end

local function strongPulse()
	settle() -- (B, 2026-12-19, phone UI) taps wait while it pulses
	table.insert(pulses, now())
	boost = 1
	Feedback.play("Good", { volume = 0.16 }) -- a light tick (random pitch: Feedback)
	if Feedback.reduced() then
		return
	end
	pop.Scale = 1
	local up = TweenService:Create(pop, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.12 })
	up.Completed:Once(function()
		TweenService:Create(pop, TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end)
	up:Play()
end
local function pulsesLeft(): boolean
	local t, n = now(), 0
	for _, p in pulses do
		if t - p <= 600 then
			n += 1
		end
	end
	return n < 3
end
local function calm(): boolean
	return now() - lastNotice > 2.5 and now() - lastBagChange > 1.2 and not eventBusy()
end

local function apply(key: string, trigger: string, withPulse: boolean)
	local first = current == nil
	current = { key = key, trigger = trigger }
	lastChange = now()
	pending = nil
	paint(key, trigger)
	local r = cardRemote
	if r then
		r:FireServer("Shown", realKey(key), trigger)
	end
	settle() -- (B, 2026-12-19, phone UI) a new pick: taps wait, an armed card disarms
	-- (B, 2026-12-19, phone UI; user: "Small chip, no rays") no strong pulse on a compact view
	if withPulse and not first and card.Visible and (not Device.compact() or gui:GetAttribute("BigCard") == true) and Gate.robuxOk() then -- (A, 2026-12-22: BigCard)
		Gate.robuxStamp()
		strongPulse()
	end
end

----------------------------------------------------------------------------------------------------
-- Where it sits: under the quest strip, over the counters (pushed down when the card needs the room)
----------------------------------------------------------------------------------------------------
local hud = pg:WaitForChild("HeistHud", 60)
local currency = hud and hud:WaitForChild("Currency", 30) :: GuiObject?
local curStage = currency and currency:FindFirstChild("Stage") :: GuiObject?
local curBase = curStage and curStage.Position
local pushed = 0
local function setPush(px: number)
	local c, st = currency, curStage
	if not c or not st or not curBase then
		return
	end
	local fitc = c:FindFirstChildOfClass("UIScale")
	local k = if fitc then fitc.Scale else 1
	local off = math.floor(px / math.max(k, 0.1) + 0.5)
	if pushed ~= off then
		pushed = off
		st.Position = (curBase :: UDim2) + UDim2.fromOffset(0, off)
	end
end
-- (B, 2026-12-01, mobile UI audit P1) the card's two scaled labels keep a readable floor in screen px on touch / small screens
-- (the name 12 px, the white line 10 px: it was 8); the card itself draws at the full HUD scale there, not 80% of it
local nameLimit = nameLabel:FindFirstChildOfClass("UITextSizeConstraint")
local lineLimit = lineLabel:FindFirstChildOfClass("UITextSizeConstraint")
-- (B, 2026-12-19, phone UI; user: "Small chip, no rays") the compact chip (layoutHeist draws it at 55% of the HUD scale):
-- the price and the name in fixed sizes that stay ~11 px on a phone (38 and 34 design px; the name wraps to two lines), no
-- white line; the full card comes back off compact. (A scaled label shrinks with the card, a fixed size does not.)
local chipOn: boolean? = nil
-- (B, 2026-12-19, phone icons) a phone (touch + compact): the chip at 42% of the HUD scale (PHONE_K: ~49 x 64 px on a 780 x
-- 360 phone; it was 55%, 63 x 83), its price and name 46 design px (PHONE_TS: 11.2 px), the name on up to two top-aligned
-- lines in a box wider than the chip (PHONE_NAME_W: ~83 px, so a word is never cut); a name that needs a third line hides
-- (nameFits: the icon and the price stay). The tap area stays the whole card (49 x 64 px); in the lobby it shrinks no further
-- than 11 px text and a 44 px tap (PHONE_MIN_K). PC, gamepad, tablets and compact PC windows: unchanged.
local PHONE_K, PHONE_TS, PHONE_NAME_W = 0.42, 46, 340
local PHONE_MIN_K = math.max(11 / PHONE_TS, 44 / W)
local chipPhone = false
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; user: "il gamepass dovrebbe essere più grande e con animazione sua")
-- a phone's heist card with the new phone HUD: PhoneHud.PASS_SCALE (100 x 131 px), its price and name 34 design px (17 px),
-- with the rays, the float, the sway and the strong pulse a big screen has. The lobby's card keeps the chip's size
local PhoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
local BIG_TS = 34
local chipTs = PHONE_TS
local function bigCard(): boolean
	return PhoneHud.On and Device.input() == "touch" and Device.compact() and not inLobby()
end
local priceFrame = priceText.Parent :: Frame
local pricePos = priceFrame.Position
local nameYAlign = nameLabel.TextYAlignment
-- the name at the phone size in a see-through box 4 lines tall: its drawn height says how many lines the (translated) name takes
local nameMeasure = Instance.new("TextLabel")
nameMeasure.Name = "NameMeasure"
nameMeasure.BackgroundTransparency = 1
nameMeasure.TextTransparency = 1
nameMeasure.FontFace = nameLabel.FontFace
nameMeasure.TextWrapped = true
nameMeasure.TextSize = PHONE_TS
nameMeasure.Size = UDim2.fromOffset(PHONE_NAME_W, 4 * PHONE_TS + 8)
nameMeasure.Position = UDim2.fromOffset((W - PHONE_NAME_W) / 2, 0)
nameMeasure.Text = nameLabel.Text
nameMeasure.Parent = stage
local function nameFits()
	local show = true
	if chipPhone then
		local ay = nameMeasure.AbsoluteSize.Y
		if ay > 0 and nameMeasure.TextBounds.Y * nameMeasure.Size.Y.Offset / ay > 2 * chipTs + 4 then
			show = false
		end
	end
	if nameLabel.Visible ~= show then
		nameLabel.Visible = show
	end
end
nameLabel:GetPropertyChangedSignal("Text"):Connect(function()
	nameMeasure.Text = nameLabel.Text
	nameFits()
end)
nameMeasure:GetPropertyChangedSignal("TextBounds"):Connect(nameFits)
nameMeasure:GetPropertyChangedSignal("AbsoluteSize"):Connect(nameFits) -- (a property set is read back a frame later)
local robuxIcon = priceText:FindFirstChild("Robux") :: ImageLabel?
local namePos, nameSize, nameScaled, nameWrapped, nameTs = nameLabel.Position, nameLabel.Size, nameLabel.TextScaled, nameLabel.TextWrapped, nameLabel.TextSize
local priceTs, priceSize = priceText.TextSize, priceText.Size
local robuxSize = if robuxIcon then robuxIcon.Size else UDim2.new()
local function setChip(on: boolean, phone: boolean?) -- (B, 2026-12-19, phone icons: phone)
	local ph = on and phone == true -- (B, 2026-12-19, phone icons)
	local ts = if ph and bigCard() then BIG_TS else PHONE_TS -- (A, 2026-12-22)
	if chipOn == on and chipPhone == ph and chipTs == ts then
		return
	end
	chipTs = ts
	nameMeasure.TextSize = ts
	nameMeasure.Size = UDim2.fromOffset(PHONE_NAME_W, 4 * ts + 8)
	chipOn = on
	chipPhone = ph
	strip.Visible = not on
	if on then
		nameLabel.TextScaled = false
		nameLabel.TextWrapped = true
		nameLabel.TextSize = if ph then ts else 34
		nameLabel.Size = if ph then UDim2.fromOffset(PHONE_NAME_W, 2 * ts + 8) else UDim2.fromOffset(W + 16, 76)
		nameLabel.Position = if ph then UDim2.fromOffset((W - PHONE_NAME_W) / 2, 156) else UDim2.fromOffset(-8, 158)
		nameLabel.TextYAlignment = if ph then Enum.TextYAlignment.Top else nameYAlign
		priceFrame.Position = if ph then pricePos - UDim2.fromOffset(0, 4) else pricePos
		priceText.TextSize = if ph then ts else 38
		priceText.Size = UDim2.fromOffset(0, if ph then 50 else 42)
		if robuxIcon then
			robuxIcon.Size = if ph then (if ts == BIG_TS then UDim2.fromOffset(32, 32) else UDim2.fromOffset(40, 40)) else UDim2.fromOffset(34, 34)
		end
	else
		nameLabel.Position, nameLabel.Size = namePos, nameSize
		nameLabel.TextYAlignment = nameYAlign
		priceFrame.Position = pricePos
		nameLabel.TextScaled, nameLabel.TextWrapped, nameLabel.TextSize = nameScaled, nameWrapped, nameTs
		priceText.TextSize, priceText.Size = priceTs, priceSize
		if robuxIcon then
			robuxIcon.Size = robuxSize
		end
	end
end
-- (B, 2026-12-19, phone UI) in a phone lobby the stage stands on the card's bottom edge, so a pulse grows upward only
local function stageAt(bottom: boolean)
	local ap = if bottom then Vector2.new(0.5, 1) else Vector2.new(0.5, 0.5)
	if stage.AnchorPoint ~= ap then
		stage.AnchorPoint = ap
		stage.Position = UDim2.fromScale(0.5, ap.Y)
	end
end
-- (A, 2026-12-22; user: "sia da telefono che da pc rendi quel gamepass in alto a destra leggermente piu grande") a phone's
-- heist card: PhoneHud.PASS_SCALE. The phone lobby's chip keeps its size (it stands over the jump button)
local CARD_K = 1.15
local function layoutHeist()
	local vp = workspace.CurrentCamera.ViewportSize
	local s = Device.hudScale()
	local phone = Device.input() == "touch" and Device.compact() -- (B, 2026-12-19, phone icons)
	setChip(Device.compact(), phone) -- (B, 2026-12-19, phone UI; phone icons: the phone sizes)
	nameFits()
	local small = Device.input() == "touch" or Device.compact()
	if nameLimit and small then
		-- (B, 2026-12-19, phone icons; review) a phone's chip: 11, under its fixed 11.2 px name (the constraint counts screen px
		-- and lifts a fixed TextSize: at 12 the name drew wider than NameMeasure measures it)
		nameLimit.MinTextSize = if chipPhone then 11 else 12
	end
	if lineLimit then
		lineLimit.MinTextSize = if small then 10 else 8
	end
	-- (B, 2026-12-19, readiness 2) on touch / small screens the white line spans 224 units, 12 past each side of the card (inside
	-- its rays): in 200 the two-line STARTER PACK and VIP lines wrapped to 3-4 lines at the 10 px floor and lost their second
	-- half on 360-400 px high phones. Measured in Edit: every line fits; the others keep their size (set by the height).
	local lineW = if small then W + 24 else W
	if lineLabel.Size.X.Offset ~= lineW then
		lineLabel.Size = UDim2.fromOffset(lineW, lineLabel.Size.Y.Offset)
		lineLabel.Position = UDim2.fromOffset((W - lineW) / 2, lineLabel.Position.Y.Offset)
	end
	-- (the heist card must stay clear of the quest strip: it sits at the right edge, the strip is centred; layoutLobby adds its own check)
	-- (Agent A, 2026-11-24, HUD layout follow-up 1; user: the counters left the right side, "il pop up lo metti leggermente
	-- piu basso") The card stands alone on the right now: on PC where it was (centred 56 px left of where the counters'
	-- plates were) and 48 px lower, its bottom 24 px above the screen's middle; on a phone top-right, 40 px from the top.
	-- The counters are no longer pushed (setPush stays 0).
	setPush(0)
	if not Device.compact() then
		fit.Scale = s * CARD_K
		root.AnchorPoint = Vector2.new(0.5, 1)
		root.Position = UDim2.fromOffset(math.floor(vp.X - 16 - 109 * s - 56 + 0.5), math.floor(vp.Y * 0.5 - 24 + 0.5))
		return
	end
	if bigCard() then -- (A, 2026-12-22)
		fit.Scale = PhoneHud.PASS_SCALE
		root.AnchorPoint = Vector2.new(1, 0)
		root.Position = UDim2.new(1, -PhoneHud.PASS_RIGHT, 0, PhoneHud.PASS_TOP)
		return
	end
	fit.Scale = s * (if phone then PHONE_K else 0.55 * CARD_K) -- (B, 2026-12-19, phone icons: PHONE_K on a phone, ~49 x 64 px) (B, 2026-12-19, phone UI; user: "Small chip, no rays": ~64 x 84 pt) (B, 2026-12-01, mobile UI audit P1: s; was s * 0.8)
	root.AnchorPoint = Vector2.new(1, 0)
	root.Position = UDim2.new(1, -52, 0, 40) -- (2026-11-24, follow-up 2, user: "un po piu a sinistra anche da telefono")
	-- (A, 2026-12-17, readiness S3) in gui space: the safe area's right edge on notched phones (was the full viewport)
end
-- (B, 2026-12-19, phone UI; audit P0: on a 780 x 360 phone the lobby card covered 46-54% of the jump button and a tap on it
-- opened the Robux sheet) the jump button's top as its distance from the bottom edge, read inside TouchGui itself: TouchGui
-- (CoreUISafeInsets) and this gui (DeviceSafeInsets) end at the same safe bottom edge but start at different tops, and
-- AbsolutePosition across the two read ~45 px off, so only distances inside one gui are used. Without the button: where
-- Roblox puts it (70 px, 90 from the bottom when the short side is <= 500; else 120 px, 210 from the bottom).
local LOBBY_GAP = 8 -- px between the card's bottom and the jump button's top
local CHIP_MIN = 0.8 -- the card may shrink to this share of its scale to fit; below it, it hides in the lobby
local lastReserve = 90
local function jumpReserve(): number
	local tg = pg:FindFirstChild("TouchGui")
	local jb = tg and tg:FindFirstChild("JumpButton", true)
	if tg and tg:IsA("ScreenGui") and tg.Enabled and jb and jb:IsA("GuiObject") and jb.Visible and jb.AbsoluteSize.Y > 0 then
		-- the outermost frame under TouchGui (TouchControlFrame, the whole gui): the same space as the button
		local ref: Instance = jb
		while ref.Parent and ref.Parent ~= tg do
			ref = ref.Parent :: Instance
		end
		if ref ~= jb and ref:IsA("GuiObject") and ref.Size == UDim2.fromScale(1, 1) and ref.Position.Y == UDim.new(0, 0) then
			-- a full-screen TouchGui ends below this gui by the device's bottom inset
			local shift = if tg.ScreenInsets == Enum.ScreenInsets.None then math.max(0, tg.AbsoluteSize.Y - gui.AbsoluteSize.Y) else 0
			local r = ref.AbsolutePosition.Y + ref.AbsoluteSize.Y - jb.AbsolutePosition.Y - shift
			if r > 0 then
				return r
			end
		end
	end
	local vp = workspace.CurrentCamera.ViewportSize
	return if math.min(vp.X, vp.Y) <= 500 then 90 else 210
end
-- the lobby on touch / compact: the card's bottom-right corner LOBBY_GAP above the jump button, 52 px from the right edge
-- (as the heist's), so it only grows upward; its top 8 px under the lobby's top-right counters (WH_LobbyStats: the same
-- insets as this gui, so their own Position is in this gui's space), else under the top bar. False when even CHIP_MIN of
-- the card does not fit: it hides in the lobby on that phone.
local function lobbyPhone(): boolean
	local gh = gui.AbsoluteSize.Y
	if gh <= 0 then
		return false
	end
	lastReserve = jumpReserve()
	local bottom = gh - lastReserve - LOBBY_GAP
	local minTop = Device.topbar().Max.Y + 8
	local stats = pg:FindFirstChild("WH_LobbyStats")
	local sr = stats and stats:FindFirstChild("Root")
	if stats and stats:IsA("ScreenGui") and stats.Enabled and sr and sr:IsA("GuiObject") and sr.Visible and sr.AbsoluteSize.Y > 0 then
		local shift = if stats.ScreenInsets == gui.ScreenInsets then 0 else gui.AbsoluteSize.Y - stats.AbsoluteSize.Y
		local top = sr.Position.Y.Scale * stats.AbsoluteSize.Y + sr.Position.Y.Offset - sr.AnchorPoint.Y * sr.AbsoluteSize.Y
		minTop = math.max(minTop, shift + top + sr.AbsoluteSize.Y + 8)
	end
	local k = fit.Scale
	if H * k > bottom - minTop then
		local fitK = (bottom - minTop) / H
		if fitK < (if chipPhone then math.max(k * CHIP_MIN, PHONE_MIN_K) else k * CHIP_MIN) then -- (B, 2026-12-19, phone icons: a phone never under 11 px text / a 44 px tap)
			return false
		end
		fit.Scale = fitK
	end
	root.AnchorPoint = Vector2.new(1, 1)
	root.Position = UDim2.new(1, -52, 1, -(lastReserve + LOBBY_GAP))
	stageAt(true)
	return true
end
local function layoutLobby(): boolean
	-- (Agent A, 2026-11-25, user: "posizione gamepass non giusta in lobby, e affianco gli elementi ui dovrebbe essere a
	-- destra dello schermo, stessa posizione che in partita"; approved mockup) the lobby card sits where the heist's does
	-- (layoutHeist), on the right, no longer beside the left rail. It only moves down when the lobby's top-right counters
	-- (WH_LobbyStats: the gems and the NEXT skill badge) reach it, to 8 px under them: on a phone they hold the heist's
	-- top-right spot, on PC it stays the heist's place.
	layoutHeist()
	-- (B, 2026-12-19, phone UI) touch / compact: bottom-right above the jump button (lobbyPhone); false = no room, hidden
	if Device.input() == "touch" or Device.compact() then
		return lobbyPhone()
	end
	stageAt(false)
	local stats = pg:FindFirstChild("WH_LobbyStats")
	local sr = stats and stats:FindFirstChild("Root")
	if not (stats and stats:IsA("ScreenGui") and stats.Enabled and sr and sr:IsA("GuiObject") and sr.Visible) then
		return true
	end
	local inset = GuiService:GetGuiInset().Y
	local top = root.Position.Y.Offset - root.AnchorPoint.Y * H * fit.Scale
	local minTop = sr.AbsolutePosition.Y + sr.AbsoluteSize.Y + inset + 8
	if top < minTop then
		root.Position = root.Position + UDim2.fromOffset(0, math.ceil(minTop - top))
	end
	return true
end

-- (A, 2026-12-17, readiness S3; approved mockup) on touch the lobby card ends 8 px above Roblox's jump button (it ended
-- 9 px into it on a phone): the real button when the touch controls are there, else where Roblox puts it
-- (B, 2026-12-19, phone UI) a last check in this gui's own space (the phone lobby layout already puts it there): the card's
-- bottom, from its Position, AnchorPoint and scaled height, LOBBY_GAP above the jump button's top (jumpReserve, read
-- inside TouchGui). It compared the card's AbsolutePosition with the jump button's, ~45 px apart from where they are
-- drawn and touched on a phone, so the card covered half the jump button.
local function clearJump()
	if not (Device.input() == "touch" or Device.compact()) then
		return
	end
	local gh = gui.AbsoluteSize.Y
	local p = root.Position
	local bottom = p.Y.Scale * gh + p.Y.Offset + (1 - root.AnchorPoint.Y) * H * fit.Scale
	local over = bottom - (gh - lastReserve - LOBBY_GAP)
	if over > 0.5 then
		root.Position = p - UDim2.fromOffset(0, math.ceil(over))
	end
end

----------------------------------------------------------------------------------------------------
-- Showing, choosing, animating
----------------------------------------------------------------------------------------------------
local function cutscene(): boolean
	local cam = workspace.CurrentCamera
	return (cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable) or player:GetAttribute("EventCutscene") == true
end
local function matchOver(): boolean
	local ls = ReplicatedStorage:FindFirstChild("LoopState")
	return ls ~= nil and ls:GetAttribute("Completed") == true
end
local function shouldShow(): boolean
	-- (Agent A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades; user: "voglio che il gamepass lo mostri anche
	-- durante il tutorial") shown in the tutorial too (hidden there from 2026-11-24)
	if not (inHeist() or inLobby()) or cutscene() then
		return false
	end
	-- (A, 2026-11-29, record A-2026-11-29-robux-revive) not while knocked out: the REVIVE card is the only offer then
	if player:GetAttribute("Downed") == true then
		return false
	end
	-- (A, 2026-12-24; user: "rendi la card gamepass visibile a tutti anche durante il tutorial") phones and tablets too: the
	-- rule that hid it there while TutStep > 0 (2026-12-19) is gone
	if inHeist() and matchOver() then
		return false
	end
	-- (A, 2026-12-17, readiness S3; approved mockup) on a phone a nudge or goal card takes the pass card's place while it is up
	if (Device.input() == "touch" or Device.compact()) and Gate.cardUp() then
		return false
	end
	return current ~= nil and priceOf(realKey((current :: any).key)) ~= nil -- (A, 2026-12-13: TOKEN LEVELS has no price of its own)
end

-- (A, 2026-12-22) OFFERS: an offer that can be sold now and was not on screen yet, nil once all were
local function unseen(list: { string }, curKey: string?): string?
	for _, k0 in list do
		local k = entry(k0)
		if k ~= curKey and (seenFor[k] or 0) < SEEN and available(k) then
			return k
		end
	end
	return nil
end
local function homeList(): { string }
	return if inLobby() then LOBBY else START
end
-- the next pass in a list after the one shown, in turn (not owned, on sale)
local function rotate(list: { string }, curKey: string?): string?
	local start = if curKey then (table.find(list, curKey) or (if curKey:sub(1, #PREFIX) == PREFIX then table.find(list, NEXT) else nil) or 0) else 0
	for i = 1, #list do
		local k = entry(list[(start + i - 1) % #list + 1])
		if k ~= curKey and available(k) then
			return k
		end
	end
	return nil
end
-- (2026-11-26) the pick at each 2-minute turn (see the note at the top)
local function nextPick(curKey: string): (string?, string)
	if OFFERS and unseen(homeList(), curKey) then
		if not inLobby() then
			for _, trig in triggers() do
				local k = unseen(chain(trig), curKey)
				if k then
					return k, trig
				end
			end
		end
		return unseen(homeList(), curKey), if inLobby() then "lobby" else "start"
	end
	if inLobby() then
		return rotate(LOBBY, curKey), "lobby"
	end
	for _, trig in triggers() do
		local same = false
		for _, k in chain(trig) do
			if available(k) then
				if k ~= curKey then
					return k, trig
				end
				same = true
			end
		end
		if same then
			return curKey, trig -- what the player does now still points at the pass shown, and only at it
		end
	end
	return rotate(START, curKey), "start"
end
local function blocked(): boolean
	-- never during an event (raid, juggernaut, rains), a cutscene, or right after a purchase or a notice
	return eventBusy() or cutscene() or now() - lastNotice <= 2.5
end

local function tick()
	local key, trigger = choose()
	if current == nil then
		local k = key or startPick()
		if k then
			apply(k, if key then trigger else (if inLobby() then "lobby" else "start"), false)
		end
		return
	end
	local cur = current :: { key: string, trigger: string }
	if not available(cur.key) then
		-- bought (or no longer sold): change at once
		if ShopPrice.HasPass(player, cur.key) then
			Gate.markPurchase() -- (A, 2026-12-15) no Robux pulse for a minute after a purchase
		end
		local k = key or startPick()
		if k then
			apply(k, if key then trigger else "owned", pulsesLeft() and (inLobby() or calm())) -- (2026-11-25: the lobby pulses too)
		else
			current = nil
		end
		return
	end
	-- (A, 2026-12-13) TOKEN LEVELS: a level bought while the card shows it moves the card on to the next level at once
	local curItem = Config.ByKey[cur.key]
	if curItem and curItem.Levels and gui:GetAttribute("PassLevel") ~= ShopPrice.TokenLevel(player) then
		paint(cur.key, cur.trigger)
		settle() -- (B, 2026-12-19, phone UI) a new level and price: taps wait
	end
	-- the same pass, a truer line for what just happened: at once, no pulse
	if key == cur.key and trigger ~= cur.trigger and LINES[trigger] and LINES[trigger][key] then
		cur.trigger = trigger
		paint(cur.key, trigger)
	end
	local cycle = CYCLE
	-- (A, 2026-12-22) OFFERS: quicker while some offer was not on screen yet; the one shown has had its SEEN s first
	local touring = false
	if OFFERS then
		if card.Visible then
			seenFor[cur.key] = (seenFor[cur.key] or 0) + 1 -- tick runs once a second
		end
		touring = unseen(homeList(), cur.key) ~= nil
		if touring then
			if (seenFor[cur.key] or 0) < SEEN then
				return -- hidden (a scene, a card in its place on a phone): nothing passes unseen
			end
			cycle = SHOW_CYCLE
		end
	end
	local dev = IS_STUDIO and gui:GetAttribute("DevCycle")
	if typeof(dev) == "number" and dev > 0 then
		cycle = dev
	elseif IS_STUDIO and gui:GetAttribute("DevNoDwell") == true then
		cycle = 0
	end
	if now() - lastChange < cycle then
		pending = nil
		return
	end
	local nk, nt = nextPick(cur.key)
	if not nk or nk == cur.key then
		pending = nil
		return -- nothing better or nothing else to show: the next look in a second
	end
	if not pending or pending.key ~= nk then
		pending = { key = nk, trigger = nt, since = now() }
	end
	if blocked() then
		return
	end
	local p = pending :: { key: string, trigger: string, since: number }
	if touring then
		apply(p.key, p.trigger, false) -- (A, 2026-12-22) quietly: no pulse, no tick
	elseif inLobby() or calm() then
		apply(p.key, p.trigger, pulsesLeft())
	elseif now() - p.since > 25 then
		apply(p.key, p.trigger, false) -- busy digging (never calm enough): change quietly
	end
end

local function buy(input: InputObject?)
	local cur = current
	if not cur or not card.Visible then
		return
	end
	-- (B, 2026-12-19, phone UI; user: "Two taps on phones") on touch the first tap arms the card for ARM_TIME s (TAP AGAIN,
	-- pressed in, a click) and only a second tap in that time opens Roblox's prompt; taps wait SETTLE s after the card
	-- moved, changed pick, pulsed or showed (a careless second tap had bought a pass). R and a click: at once, as before.
	local touch = if input then input.UserInputType == Enum.UserInputType.Touch else Device.input() == "touch"
	if touch then
		local t = now()
		if t < settleUntil then
			return
		end
		if t >= armedUntil then
			armedUntil = t + ARM_TIME
			Feedback.play("Click")
			return
		end
		armedUntil = 0
	end
	Feedback.play("Click")
	local cr, sr = cardRemote, shopRemote
	if cr then
		cr:FireServer("Tap", realKey(cur.key), cur.trigger)
	end
	if sr then
		sr:FireServer("Buy", realKey(cur.key))
		Gate.purchaseBegin() -- (A, 2026-12-15) Roblox's purchase prompt: no automatic pop-up over it
	end
end
card.Activated:Connect(function(input: InputObject)
	buy(input)
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	-- R (2026-11-24, user: "R for both by context"): with the weapon out it is the reload (WeaponController); otherwise
	-- it buys the pass
	if Device.is("PassCard", input) and root.Visible and card.Visible and player:GetAttribute("WeaponOut") ~= true then
		buy(input)
	end
end)
local function badge()
	Device.badge(keyBadge, "PassCard")
end
badge()
Device.Changed:Connect(badge)

-- every frame: the breathing glow (3 s), the rays, the strong pulse fading; the layout and the signals more slowly
-- (Agent A, 2026-11-25, user: "aggiungere l'animazione al gamepass sempre, pulsa solo quando cambia") the idle highlight
-- must read at a glance, always, in the heist and the lobby: since the restyle (no panel, the glow rings hidden) only the
-- slow, faint rays moved (14 and 9 degrees a second). Now the rays turn about twice as fast and breathe brighter and a
-- little bigger, and the pass's picture floats and sways. None of it changes the card's size: the strong pulse (the Pop
-- scale, the tick) still comes only when the recommended pass changes (apply). Reduced motion: still.
-- (A, 2026-12-24, record A-2026-12-24-pass-card-idle; user: "migliorare l'animazione gia presente rendendola pulita, e che
-- funzioni quando deve funzionare, anche durante il tutorial") It plays whenever the card shows, the tutorial included (it
-- waited for PromptGate.robuxStill). One ray layer (that switch had also turned the hidden Rays2 back on). One loop of
-- `loop` s for everything: the picture is at its top twice a loop, leaning right, then left, and the light is brightest
-- there. Sizes and places are in Scale: an Offset keeps whole numbers only, so they moved in 1 px steps. `ampT` eases the
-- motion in from rest when the card shows (and out for Reduce effects), so nothing jumps.
local IDLE = { loop = 4.8, raySpeed = 30, rayGrow = 0.06, bob = 6, sway = 6, ease = 0.6, swap = 0.25, swapFrom = 0.88 }
local raysBase = rays.Size.X.Offset
local iconBase = iconHolder.Position
local iconScale = Instance.new("UIScale")
iconScale.Name = "Settle"
iconScale.Parent = iconHolder
local phase, ampT, push = 0, 0, 0 -- the place in the loop (0-1), how far the motion is eased in (0-1), the pulse's boost eased
local acc, slow = 0, 0
RunService.RenderStepped:Connect(function(dt)
	local visible = shouldShow()
	-- (B, 2026-12-19, phone UI) laid out before it shows: a phone lobby with no room above the jump button keeps it hidden
	if visible then
		if inLobby() then
			visible = layoutLobby()
			if visible then
				clearJump()
			end
		else
			layoutHeist()
			stageAt(false)
		end
	end
	if card.Visible ~= visible then
		card.Visible = visible
		settle() -- (B, 2026-12-19, phone UI) shown or hidden: taps wait, an armed card disarms
		if not visible and inHeist() then
			setPush(0)
		end
	end
	acc += dt
	if acc >= 0.25 then
		sample(acc)
		acc = 0
	end
	slow += dt
	if slow >= 1 then
		slow = 0
		if now() - tokenAt >= 5 then
			tokenAt = now()
			sampleTokens()
		end
		if inHeist() or inLobby() then -- (2026-11-26) the tutorial too
			tick()
		end
	end
	if not visible then
		ampT, swap = 0, 0 -- (A, 2026-12-24) the next time it shows it starts from rest
		return
	end
	-- (B, 2026-12-19, phone UI) the armed card (two taps on touch): TAP AGAIN in gold, pressed in a little
	local armed = now() < armedUntil
	local word = if armed then "TAP AGAIN" else nameText
	if nameLabel.Text ~= word then
		nameLabel.Text = word
		nameLabel.TextColor3 = if armed then ARM_GOLD else nameColor
	end
	if armed ~= armedLook then
		armedLook = armed
		pop.Scale = if armed then 0.92 else 1
	end
	-- (B, 2026-12-19, phone UI) the card moved (a new layout, a turned phone): taps wait
	local at = root.AbsolutePosition
	if math.abs(at.X - lastAt.X) + math.abs(at.Y - lastAt.Y) > 2 then
		lastAt = at
		settle()
	end
	local big = bigCard() -- (A, 2026-12-22) a phone's heist card moves like a big screen's
	if gui:GetAttribute("BigCard") ~= (if big then true else nil) then
		gui:SetAttribute("BigCard", if big then true else nil)
	end
	local chip = Device.compact() and not big -- (B, 2026-12-19, phone UI: the chip, no rays and no motion)
	if rays.Visible == chip then
		rays.Visible = not chip
	end
	local d = math.min(dt, 0.1) -- a hitch slows the motion for a moment, it never makes it jump
	local reduced = Feedback.reduced()
	boost = math.max(0, boost - d / 1.4)
	push += (boost - push) * (1 - math.exp(-d / 0.08))
	swap = math.max(0, swap - d / IDLE.swap)
	ampT = math.clamp(ampT + (if chip or reduced then -d else d) / IDLE.ease, 0, 1)
	local amp = ampT * ampT * (3 - 2 * ampT)
	phase = (phase + d / IDLE.loop) % 1
	local up = 0.5 + 0.5 * math.cos(phase * 4 * math.pi) -- 1 with the picture at its top, 0 at the bottom
	if not chip then
		rays.Rotation = (rays.Rotation + d * amp * (IDLE.raySpeed + push * 90)) % 360
		local size = raysBase * (1 + up * amp * IDLE.rayGrow)
		rays.Size = UDim2.fromScale(size / W, size / H)
		-- brighter with the beat (A, 2026-11-26, user: the lights a little less see-through: 0.16 to 0)
		rays.ImageTransparency = math.clamp(0.16 - (0.5 + (up - 0.5) * amp) * 0.16 - push * 0.1, 0, 1)
	end
	iconHolder.Position = iconBase + UDim2.fromScale(0, -(up * 2 - 1) * amp * IDLE.bob / H)
	iconHolder.Rotation = math.cos(phase * 2 * math.pi) * amp * IDLE.sway
	iconScale.Scale = if reduced then 1 else 1 - (1 - IDLE.swapFrom) * swap * swap
end)
