--!strict
-- ClassWindow (Agent B, 2026-12-15, record B-2026-12-15-classes; vault note "Classes - Design", sections 4-6): binds and
-- paints StarterGui/WH_LobbyClasses (FolkStudUI.classes) and runs the spin's presentation. ClassClient starts it once.
--   * The server decides everything: ReplicatedStorage.ClassRemotes (ServerScriptService ClassService). ClassRequest
--     (action, args) -> { ok, err?, state?, result? } for State / Spin / Select / AutoStart / AutoStop / Buy / Actor; ClassState
--     pushes "State" and "Result". This client never sends anything to the roll: it shows the odds the server sends
--     (state.odds, the same OddsFor the server rolls with) and plays the result it is given.
--   * Lobby only: the rail's CLASSES tile opens it while the player is in the lobby (attribute InLobby); it closes on BACK / X,
--     gamepad B, LobbyHud.Close (a pad sends the player in), leaving the lobby, a pad (PadName), death, the character's
--     removal, a teleport, and a watchdog every second. Opened with Enabled + FolkStudUI.pop (FolkStud "lobby": the HUD hides
--     around it, no blur).
--   * SPIN (section 5): the confirm before a spin replaces an EPIC or LEGENDARY class (can be turned off for the session)
--     and always before a MYTHIC or SECRET one; the avatar's anticipation at once (it hides the server's round trip); the
--     name cycle (1.2 s, 9 ticks slowing from 60 to 220 ms, a soft tick; the highlight jumps between rows; the last 4 ticks
--     light only the result's tier or lower and the last one lands on the result: no near miss); the rarity flash (the title
--     pops, the ring takes the colour; EPIC and rarer hold 0.3 s first, LEGENDARY and rarer get confetti, MYTHIC and SECRET
--     the lights down and a camera push); the reveal (Shared/Classes/ClassReveal, required on first use; without it the
--     window still works) and the idle loop; a NEW! or ALREADY YOURS sticker. A tap skips the reveal. The title, slots and
--     perks change only when the reveal ends.
--   * AUTO (a free feature, off at every open): STOP AT (above the slot's class, never below RARE), MAX 10 / 25 / 50, KEEP
--     at least N gems; the server runs the spins and pushes each result: quick reveals, a full one for the spin that stops
--     it. Greyed while a free spin waits; never for restricted accounts. It stops when the window closes.
--   * Restricted accounts (state.paidAllowed false): no gem SPIN and no AUTO, FREE SPIN only when one is ready, each class
--     sold directly at its catalogue price (BUY on the rows; on a phone under the perks).
--   * WATCH plays a class's reveal under a PREVIEW watermark. The "!" on the tile only while a free spin is ready.
--   * +1 SLOT: slot 2 locked without the pass; its BUY uses the Robux shop's path (Remotes.RobuxShop "Buy", key ClassSlot)
--     only when RobuxShopConfig has it on sale with a real id and a price is known; until then COMING SOON.
--   * (B, 2026-12-15, review fixes) While the save is not loaded (state.loaded false) the window shows LOADING: no odds,
--     no slots, no guarantee counts, no SPIN / AUTO / BUY. While the server has no policy answer yet (state.policyKnown
--     false) a gem spin, AUTO and the restricted catalogue wait (LOADING), a free spin does not. State pushed during a
--     reveal changes only the gems and the button until the reveal ends (the guarantee bars and odds never spoil it). An
--     empty slot puts the actor at rest (ClassReveal.Rest). A gamepad starts on SPIN and comes back to it after a confirm;
--     its B answers an open confirm first and leaves this window alone while the Robux shop is open over it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Folk = require(ReplicatedStorage:WaitForChild("FolkStudUI")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local C = require(Shared:WaitForChild("Classes"):WaitForChild("ClassConfig")) :: any
local Scene = require(script.Parent:WaitForChild("ClassScene")) :: any
local Device = Folk.Device

local Window = {}

local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromHex("FFD84A")
local SOFT = Color3.fromHex("D8C8FF")
local LIME = Color3.fromHex("A6F25A")
local BAD = Color3.fromHex("FFB3A8")
local GREY_BAR = Color3.fromHex("6B5A8A")
local INK = Folk.INK_DARK :: Color3
local TICKS = 9
local MAXES = { 10, 25, 50 }
local FLOORS = { 0, 100, 300, 1000 }
local ERRORS: { [string]: string } = {
	NotInLobby = "CLASSES ARE ONLY IN THE LOBBY.",
	Busy = "ONE MOMENT...",
	RateLimited = "TOO FAST: TRY AGAIN IN A MOMENT.",
	NotLoaded = "YOUR SAVE IS STILL LOADING.",
	Restricted = "SPINS WITH GEMS ARE NOT AVAILABLE ON YOUR ACCOUNT.",
	NoPass = "SLOT 2 NEEDS THE +1 SLOT PASS.",
	NoGems = "NOT ENOUGH GEMS.",
	AutoRule = "AUTO SPIN CANNOT START WITH THESE RULES.",
	Timeout = "NO ANSWER FROM THE SERVER: TRY AGAIN.",
}
local ERROR_DEFAULT = "THAT DID NOT WORK: TRY AGAIN."
-- why an auto run ended (ClassSystem's state.auto.stop)
local AUTO_ENDS: { [string]: string } = {
	Target = "AUTO SPIN REACHED YOUR TARGET.",
	Max = "AUTO SPIN: ALL SPINS DONE.",
	Floor = "AUTO SPIN STOPPED AT YOUR GEM LIMIT.",
	NoGems = "AUTO SPIN STOPPED: NOT ENOUGH GEMS.",
	Stopped = "AUTO SPIN STOPPED.",
}
-- the main button while something is under way (busyWhat)
local BUSY_TEXT: { [string]: string } = { spin = "SPINNING...", buy = "BUYING...", watch = "PREVIEW", slot = "...", auto = "STARTING..." }

-- the screens (set by start)
local gui: ScreenGui = nil :: any
local rail: ScreenGui? = nil
local W: any, K: any, OV: any = nil, nil, nil
local layouts: { any } = {}
local tile: any = nil
local remotes: { request: RemoteFunction?, push: RemoteEvent? } = { request = nil, push = nil }

-- what is known and what is on screen
local state: any = nil -- the server's last State
local session: any = nil -- the open window: { scene, conns }
local busy = false -- a spin, a preview, a purchase or a slot change is under way
local busyWhat = "spin" -- which one (BUSY_TEXT)
local aboveClosedAt = -math.huge -- when the Robux shop opened over this window last closed (gamepad B, see onClose)
local hold = false -- the title, slots and perks wait for the reveal to end
local autoSetup = false
local autoRun = false
local autoWorker = false
local autoQueue: { any } = {}
local autoRules = { stopTier = 5, max = 25, floor = 100 }
local perkView: string? = nil
local askOff = false -- "don't ask again this session" (EPIC / LEGENDARY only)
local confirmEvent: BindableEvent? = nil
local skipFlag = false
local playing: any = nil -- the last reveal (it holds its hero pose until the idle replaces it)
local idleH: any = nil
local antH: any = nil
local msgTurn, stickerTurn = 0, 0
local rng = Random.new()

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
end
local function find(o: any, path: string): any
	for part in path:gmatch("[^%.]+") do
		if not o then
			return nil
		end
		o = o:FindFirstChild(part)
	end
	return o
end
local function show(o: any, on: boolean)
	if o and o:IsA("GuiObject") then
		o.Visible = on
	end
end
local function label(o: any, str: string?, col: Color3?, stroke: boolean?)
	if not (o and o:IsA("TextLabel")) then
		return
	end
	if str then
		o.Text = str
	end
	if col then
		o.TextColor3 = col
	end
	if stroke ~= nil then
		local s = o:FindFirstChildOfClass("UIStroke")
		if s then
			s.Enabled = stroke
		end
	end
end

-- ClassReveal (contract 4): required on first use; without it the window works with no animation (retried every 10 s)
local revealMod: any = nil
local revealAt = -math.huge
local function Reveal(): any
	if revealMod then
		return revealMod
	end
	if os.clock() - revealAt < 10 then
		return nil
	end
	revealAt = os.clock()
	local folder = Shared:FindFirstChild("Classes")
	local m = folder and folder:FindFirstChild("ClassReveal")
	if not m then
		m = ReplicatedStorage:FindFirstChild("ClassReveal", true)
	end
	if m and m:IsA("ModuleScript") then
		local ok, res = pcall(require, m)
		if ok and type(res) == "table" then
			revealMod = res
		else
			warn("ClassWindow: ClassReveal failed to load: " .. tostring(res))
		end
	end
	return revealMod
end
-- the stage takes the rarity colour: ClassReveal does it when it is loaded (its stage effects), else the scene
local function tint(s: any, col: Color3?)
	if s and not Reveal() then
		s.scene:setRarity(col) -- (nil: the stage's own colours)
	end
end
local function stopHandle(h: any)
	if h ~= nil then
		pcall(function()
			h:Stop()
		end)
	end
end
-- waits for a reveal handle's Finished (a signal with Connect), a skip, the window's close or the time limit
local function waitHandle(h: any, timeout: number, s: any)
	local t0 = os.clock()
	local done = false
	local conn: any = nil
	if h ~= nil then
		pcall(function()
			local fin = h.Finished
			if h.Done == true then
				done = true
			elseif fin ~= nil then
				conn = fin:Connect(function()
					done = true
				end)
			end
		end)
	end
	while not done and not skipFlag and session == s and os.clock() - t0 < timeout do
		task.wait()
	end
	if conn ~= nil then
		pcall(function()
			conn:Disconnect()
		end)
	end
end

-- the server, with a time limit (a lost reply must not lock the window)
local function request(action: string, args: any): any
	local rf = remotes.request
	if not rf then
		return { ok = false, err = "NotLoaded" }
	end
	local done, reply = false, nil :: any
	task.spawn(function()
		local ok, res = pcall(function()
			return (rf :: RemoteFunction):InvokeServer(action, args or {})
		end)
		reply = if ok and type(res) == "table" then res else { ok = false, err = "Failed" }
		done = true
	end)
	local t0 = os.clock()
	while not done do
		if os.clock() - t0 > 12 then
			return { ok = false, err = "Timeout" }
		end
		task.wait()
	end
	return reply
end

local function classOf(id: any): any
	return if type(id) == "string" and id ~= "" then C.ById[id] else nil
end
local function hasPass(): boolean
	return state ~= nil and state.hasSlotPass == true
end
local function selectedSlot(): number
	return if state and state.selected == 2 and hasPass() then 2 else 1
end
local function slotClass(n: number): any
	return if state and type(state.slots) == "table" then classOf(state.slots[n]) else nil
end
local function current(): any
	return slotClass(selectedSlot())
end
-- restricted only on the server's answer (policyKnown false = no answer yet: LOADING, never the restricted screen)
local function restricted(): boolean
	return state ~= nil and state.policyKnown ~= false and state.paidAllowed == false
end
-- the save is not this server's yet (or failed): nothing of the player's classes is known
local function saveLoading(): boolean
	return state == nil or state.loaded == false
end
local function freeReady(): boolean
	return state ~= nil and (tonumber(state.freeSpins) or 0) > 0
end
local function price(): number
	return if state and tonumber(state.price) then tonumber(state.price) :: number else C.SpinPrice
end
local function gems(): number
	return if state then tonumber(state.gems) or 0 else 0
end
local function needsAsk(c: any): boolean
	return c ~= nil and (c.Tier >= 6 or (c.Tier >= 4 and not askOff))
end

-- the slot pass: on sale only when RobuxShopConfig has it on with a real id, at a price the server read from Roblox
local shopItem: any = nil
local function slotOnSale(): boolean
	if shopItem == nil then
		shopItem = false
		local mod = Shared:FindFirstChild("RobuxShopConfig")
		if mod and mod:IsA("ModuleScript") then
			local ok, cfg = pcall(require, mod)
			if ok and type(cfg) == "table" and type(cfg.ByKey) == "table" then
				shopItem = cfg.ByKey[C.SlotPassKey] or false
			end
		end
	end
	return shopItem ~= false and shopItem.Enabled == true and (tonumber(shopItem.Id) or 0) ~= 0
end
local function slotPassPrice(): number?
	if state and type(state.slotPassPrice) == "number" then
		return state.slotPassPrice
	end
	local pg = player:FindFirstChildOfClass("PlayerGui")
	local shop = pg and pg:FindFirstChild("WH_LobbyRobux")
	local p = shop and shop:GetAttribute("Price_" .. C.SlotPassKey)
	return if type(p) == "number" then p else nil
end

------------------------------------------------------------------ painting
local function slotsRoot(l: any): any
	return if l == W then l:FindFirstChild("Slots") else find(l, "Side.PageSlots")
end
local function perksRoot(l: any): any
	return if l == W then l:FindFirstChild("Slots") else find(l, "Side.PagePerks")
end
local function guarRoot(l: any): any
	return if l == W then l:FindFirstChild("Slots") else find(l, "Side.PageGuar")
end

local function setTitle(id: string?, tier: string?, loading: boolean?)
	local c = if loading then nil else classOf(id)
	local name = if c then c.Name elseif loading then "LOADING..." else "NO CLASS YET"
	for _, l in layouts do
		local plate = l:FindFirstChild("TitlePlate")
		local t = plate and plate:FindFirstChild("Title")
		local prism = t and t:FindFirstChild("Prism")
		label(plate and plate:FindFirstChild("TitleDrop"), name) -- the title's dark drop copy
		if c then
			label(t, c.Name, if c.Gradient then WHITE else c.Color)
			label(plate and plate:FindFirstChild("Tier"), tier or (c.TierName .. " CLASS"), if c.Gradient then GOLD else c.Color)
		else
			label(t, name, WHITE)
			label(plate and plate:FindFirstChild("Tier"), tier or (if loading then "" else "SPIN TO GET YOUR FIRST CLASS"), GOLD)
		end
		if prism and prism:IsA("UIGradient") then
			prism.Enabled = c ~= nil and c.Gradient ~= nil
		end
	end
end

-- the gold ring around one row (the name cycle, the class whose perks show)
local function glow(id: string?)
	for _, l in layouts do
		local odds = l:FindFirstChild("Odds")
		for _, c in C.Classes do
			show(odds and odds:FindFirstChild("Glow" .. c.Id), c.Id == id)
		end
	end
end

local function paintOdds()
	local odds = if state and type(state.odds) == "table" then state.odds else C.OddsFor(nil)
	local blank = saveLoading() -- (never odds that may not be this player's next spin: a guarantee may be due)
	local cur = current()
	local rest = restricted()
	for _, l in layouts do
		local list = l:FindFirstChild("Odds")
		for _, c in C.Classes do
			local row = list and list:FindFirstChild("Row" .. c.Id)
			if row then
				label(find(row, "Odds.Text"), if blank then "--" else C.Percent(tonumber(odds[c.Id]) or 0))
				if not hold then
					show(row:FindFirstChild("Check"), cur ~= nil and cur.Id == c.Id)
				end
				local buy = row:FindFirstChild("Buy")
				if buy then
					show(buy, rest)
					label(buy:FindFirstChild("Price"), "BUY " .. formatNumber(C.CataloguePrice[c.Id] or 0))
				end
			end
		end
	end
end

local function paintSlots()
	local sel, pass = selectedSlot(), hasPass()
	local blank = saveLoading()
	local p = slotPassPrice()
	local sale = not pass and p ~= nil and slotOnSale()
	for _, l in layouts do
		local root = slotsRoot(l)
		if root then
			for n = 1, 2 do
				local b = root:FindFirstChild("SlotTab" .. n)
				if b then
					local c = slotClass(n)
					local locked = n == 2 and not pass
					local on = n == sel and not locked
					Folk.paintButton(b, if on then Folk.COLOR.tabOn else Folk.COLOR.plum)
					label(b:FindFirstChild("Label"), "SLOT " .. n .. (if on then " · SELECTED" else ""), if on then INK else WHITE, not on)
					local subCol = if on then INK elseif c and not locked then (if c.Gradient then WHITE else c.Color) else SOFT
					label(b:FindFirstChild("Sub"), if locked then "LOCKED" elseif blank then "LOADING" elseif c then c.Name else "EMPTY", subCol, not on)
					local bar = b:FindFirstChild("Bar")
					show(bar, not locked)
					if bar and bar:IsA("Frame") then
						bar.BackgroundColor3 = if c then c.Color else GREY_BAR
					end
					show(b:FindFirstChild("Lock"), locked)
				end
			end
			show(root:FindFirstChild("SlotBuy"), sale)
			show(root:FindFirstChild("SlotSoon"), not pass and not sale)
			if sale then
				label(find(root, "SlotBuy.Price"), formatNumber(p :: number))
			end
		end
	end
end

local function paintPerks()
	local cur = current()
	local c = classOf(perkView) or cur
	local otherN = 3 - selectedSlot()
	local other = if hasPass() then slotClass(otherN) else nil
	for _, l in layouts do
		local box = find(perksRoot(l), "Perks")
		if box then
			if c then
				label(box:FindFirstChild("Head"), "PERKS · " .. c.Name)
				local parts = {}
				for _, p in c.Perks do
					table.insert(parts, p.Text)
				end
				label(box:FindFirstChild("Text"), table.concat(parts, " "))
				if cur and cur.Id == c.Id then
					label(box:FindFirstChild("Note"), "ACTIVE IN YOUR NEXT HEIST.", LIME)
				elseif other and other.Id == c.Id then
					label(box:FindFirstChild("Note"), "IN SLOT " .. otherN .. ": SELECT IT TO USE IT.", SOFT)
				else
					label(box:FindFirstChild("Note"), "NOT IN YOUR SLOTS.", SOFT)
				end
			else
				label(box:FindFirstChild("Head"), "PERKS")
				label(box:FindFirstChild("Text"), "Every class gives you perks in the heist. Spin to get one, or tap a class to see its perks.")
				label(box:FindFirstChild("Note"), "")
			end
			label(box:FindFirstChild("Cap"), "")
		end
	end
	-- the phone's WATCH / BUY under the perks act on the class shown
	local pp = find(K, "Side.PagePerks")
	if pp then
		local watch, buy = pp:FindFirstChild("Watch"), pp:FindFirstChild("Buy")
		show(watch, c ~= nil)
		show(buy, c ~= nil and restricted())
		if c then
			if watch then
				watch:SetAttribute("Offer", c.Id)
			end
			if buy then
				buy:SetAttribute("Offer", c.Id)
				label(buy:FindFirstChild("Price"), "BUY " .. formatNumber(C.CataloguePrice[c.Id] or 0))
			end
		end
	end
end

local function paintGuar()
	local pity = if state and type(state.pity) == "table" then state.pity else {}
	local blank = saveLoading()
	local rows = { { "Guar1", tonumber(pity.Mythic) or 0, C.Pity.MythicAt }, { "Guar2", tonumber(pity.Secret) or 0, C.Pity.SecretAt } }
	for _, l in layouts do
		local root = guarRoot(l)
		for _, d in rows do
			local g = root and root:FindFirstChild(d[1])
			if g then
				local n, at = d[2] :: number, d[3] :: number
				local due = not blank and n >= at - 1
				label(g:FindFirstChild("Count"), if blank then "--" elseif due then "NEXT SPIN" else string.format("%d/%d", n, at), if due then LIME else GOLD)
				local fill = find(g, "Track.Fill")
				if fill and fill:IsA("GuiObject") then
					fill.Size = UDim2.fromScale(if blank then 0 else math.clamp(n / math.max(1, at - 1), 0, 1), 1)
				end
			end
		end
	end
end

local function autoLine(): string
	local a = if state and type(state.auto) == "table" then state.auto else {}
	return string.format("SPIN %d/%d", tonumber(a.done) or 0, tonumber(a.max) or autoRules.max)
end

local function paintBottom()
	local rest, free = restricted(), freeReady()
	local sel = selectedSlot()
	local mode = if not state then "loading" elseif autoRun then "stop" elseif state.loaded == false then "loading" elseif autoSetup then "start"
		elseif free then "free" elseif state.policyKnown == false then "loading" elseif rest then "none" else "paid"
	local pal = if mode == "stop" then Folk.COLOR.btnRed elseif mode == "free" then Folk.COLOR.btnGold elseif mode == "loading" or mode == "none" then Folk.COLOR.btnGrey else Folk.COLOR.btnLime
	local text = if mode == "loading" then "LOADING..." elseif mode == "stop" then "STOP AUTO" elseif mode == "start" then "START AUTO"
		elseif mode == "free" then "FREE SPIN" elseif mode == "none" then "NO FREE SPIN" else "SPIN SLOT " .. sel
	if busy and mode ~= "stop" then
		text = BUSY_TEXT[busyWhat] or "..."
	end
	local sub = if mode == "free" then "SLOT " .. sel elseif mode == "none" then "ONE A DAY AFTER A HEIST" elseif mode == "stop" then autoLine() else nil
	local withPrice = mode == "paid" or mode == "start"
	local waiting = mode == "loading"
	local autoPal = if autoRun then Folk.COLOR.btnLime elseif free or waiting then Folk.COLOR.btnGrey else Folk.COLOR.btnBlue
	local autoState = if autoRun then "ON" elseif waiting then "LOADING" elseif free then "FREE SPIN FIRST" elseif autoSetup then "CANCEL" else "OFF"
	local stopC = C.Classes[autoRules.stopTier]
	for _, l in layouts do
		local spin = l:FindFirstChild("Spin")
		if spin then
			Folk.paintButton(spin, pal)
			label(spin:FindFirstChild("Label"), text)
			show(spin:FindFirstChild("Gem"), withPrice and not busy)
			show(spin:FindFirstChild("Price"), withPrice and not busy)
			label(spin:FindFirstChild("Price"), tostring(price()))
			show(spin:FindFirstChild("Sub"), sub ~= nil)
			if sub then
				label(spin:FindFirstChild("Sub"), sub)
			end
		end
		-- AUTO: never for restricted accounts; grey while a free spin waits (the free spin is used by hand first)
		local auto = l:FindFirstChild("Auto")
		show(auto, state ~= nil and not rest)
		show(l:FindFirstChild("AutoShadow"), state ~= nil and not rest)
		if auto then
			Folk.paintButton(auto, autoPal)
			label(auto:FindFirstChild("State"), autoState)
		end
		local rules = l:FindFirstChild("AutoRules")
		show(rules, (autoSetup or autoRun) and not rest)
		label(find(rules, "StopAt.Value"), stopC and stopC.TierName or "-", if stopC and not stopC.Gradient then stopC.Color else WHITE)
		label(find(rules, "Max.Value"), tostring(autoRules.max))
		label(find(rules, "Keep.Value"), formatNumber(autoRules.floor))
		show(l:FindFirstChild("Restricted"), rest)
	end
end

local function paintBadge()
	local badge = tile and tile:FindFirstChild("Badge")
	show(badge, freeReady())
end

local function paint()
	if not gui then
		return
	end
	for _, l in layouts do
		label(find(l, "GemPill.Value"), formatNumber(gems()))
	end
	paintBottom()
	-- during a reveal (hold) only the gems and the button change: the State pushed with a result would show it early
	-- (a MYTHIC or SECRET empties the guarantee bars before the name cycle lands); settle paints the rest
	if not hold then
		paintOdds()
		paintGuar()
		local cur = current()
		if saveLoading() then
			setTitle(nil, "YOUR SAVE IS STILL LOADING", true)
		else
			setTitle(cur and cur.Id)
		end
		paintSlots()
		paintPerks()
		glow(perkView)
		if session and cur then
			tint(session, cur.Color)
		end
	end
	paintBadge()
end

-- the phone's right panel: SLOTS / PERKS / GUARANTEES
local function setPage(p: string)
	local side = K and K:FindFirstChild("Side")
	if not side then
		return
	end
	for _, d in { { "Slots", "TabSlots", "PageSlots" }, { "Perks", "TabPerks", "PagePerks" }, { "Guar", "TabGuar", "PageGuar" } } do
		local on = d[1] == p
		local t = side:FindFirstChild(d[2])
		if t then
			Folk.tabPaint(t, on)
		end
		show(side:FindFirstChild(d[3]), on)
	end
end

local function say(str: string, col: Color3?)
	msgTurn += 1
	local turn = msgTurn
	for _, l in layouts do
		label(l:FindFirstChild("Message"), str, col or BAD)
	end
	task.delay(3.5, function()
		if msgTurn == turn then
			for _, l in layouts do
				label(l:FindFirstChild("Message"), "")
			end
		end
	end)
end
local function refuse(err: any)
	say(if type(err) == "string" and ERRORS[err] then ERRORS[err] else ERROR_DEFAULT)
	pcall(Feedback.refuse)
end

local function setState(s: any)
	if type(s) ~= "table" then
		return
	end
	state = s
	local on = type(s.auto) == "table" and s.auto.on == true
	if on then
		autoRun, autoSetup = true, false
	elseif autoRun then
		autoRun = false
		if session then
			local why = if type(s.auto) == "table" then s.auto.stop else nil
			say(if type(why) == "string" and AUTO_ENDS[why] then AUTO_ENDS[why] else "AUTO SPIN STOPPED.", SOFT)
		end
	end
	paint()
end

------------------------------------------------------------------ the show
local function flash(col: Color3)
	local f = gui:FindFirstChild("Flash")
	if not (f and f:IsA("Frame")) then
		return
	end
	f.BackgroundColor3 = col
	f.BackgroundTransparency = if reduced() then 0.85 else 0.55
	f.Visible = true
	local tw = TweenService:Create(f, TweenInfo.new(0.5), { BackgroundTransparency = 1 })
	tw.Completed:Once(function()
		if f.BackgroundTransparency > 0.99 then
			f.Visible = false
		end
	end)
	tw:Play()
end

local function confetti(c: any)
	local layer = gui:FindFirstChild("Confetti")
	if reduced() or not layer then
		return
	end
	local cols = { c.Color, GOLD, Color3.fromHex("FF5CCD"), Color3.fromHex("00E5FF"), WHITE }
	local k = if Device then Device.hudScale() else 1
	for _ = 1, 40 do
		local p = Instance.new("Frame")
		p.BorderSizePixel = 0
		p.BackgroundColor3 = cols[rng:NextInteger(1, #cols)]
		p.Size = UDim2.fromOffset(math.floor(10 * k + 0.5), math.floor(16 * k + 0.5))
		p.AnchorPoint = Vector2.new(0.5, 0.5)
		local x = rng:NextNumber(0.05, 0.95)
		p.Position = UDim2.fromScale(x, rng:NextNumber(-0.15, -0.02))
		p.Rotation = rng:NextNumber(0, 360)
		p.Parent = layer
		local t = rng:NextNumber(1.3, 2.1)
		TweenService:Create(p, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.fromScale(x + rng:NextNumber(-0.08, 0.08), 1.08),
			Rotation = p.Rotation + rng:NextNumber(-540, 540),
		}):Play()
		task.delay(t + 0.05, function()
			p:Destroy()
		end)
	end
end

local function popScale(o: Instance?): UIScale?
	if not o then
		return nil
	end
	local s = o:FindFirstChild("Pop")
	if not (s and s:IsA("UIScale")) then
		s = Instance.new("UIScale")
		s.Name = "Pop"
		s.Parent = o
	end
	return s :: UIScale
end
local function pop(o: Instance?, from: number)
	local s = popScale(o)
	if s then
		s.Scale = if reduced() then 1 else from
		TweenService:Create(s, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

local function sticker(str: string, col: Color3)
	local st = OV:FindFirstChild("Sticker")
	local plate = st and st:FindFirstChild("Plate")
	if not (st and plate) then
		return
	end
	label(plate:FindFirstChild("Text"), str)
	plate.BackgroundColor3 = col
	st.Visible = true
	pop(st, 0.5)
	stickerTurn += 1
	local turn = stickerTurn
	task.delay(2.2, function()
		if stickerTurn == turn then
			st.Visible = false
		end
	end)
end

-- the cycle's tick: the row lights and the title shows the class, with a soft tick (never a casino sound)
local function tickTo(id: string)
	local c = C.ById[id]
	glow(id)
	for _, l in layouts do
		local plate = l:FindFirstChild("TitlePlate")
		local t = plate and plate:FindFirstChild("Title")
		label(t, c.Name, if c.Gradient then WHITE else c.Color)
		label(plate and plate:FindFirstChild("TitleDrop"), c.Name)
		local prism = t and t:FindFirstChild("Prism")
		if prism and prism:IsA("UIGradient") then
			prism.Enabled = c.Gradient ~= nil
		end
		label(plate and plate:FindFirstChild("Tier"), "")
	end
	Feedback.play("QuestTick")
end
local function pick(prev: string?, maxTier: number): string
	local pool = {}
	for _, c in C.Classes do
		if c.Tier <= maxTier and c.Id ~= prev then
			table.insert(pool, c.Id)
		end
	end
	if #pool == 0 then
		return prev or C.Classes[1].Id
	end
	return pool[rng:NextInteger(1, #pool)]
end
-- the name cycle (section 5): 9 ticks slowing from 60 to 220 ms (1.26 s); the first 5 light any row, the last 4 only the
-- result's tier or lower, the last one the result. getRes: nil while the server has not answered, false when it
-- refused, else the result. Until it answers the cycle keeps ticking freely at the slow pace (at most 13 s).
local function cycle(getRes: () -> any, s: any): any
	local prev: string? = nil
	local i, t0 = 1, os.clock()
	while session == s do
		local res = getRes()
		if res == false then
			return nil
		end
		if res and skipFlag then
			tickTo(res.id)
			return res
		end
		if i > TICKS - 4 and res == nil then
			if os.clock() - t0 > 13 then
				return nil
			end
			prev = pick(prev, #C.Classes)
			tickTo(prev :: string)
			task.wait(0.22)
		elseif i == TICKS then
			tickTo(res.id)
			return res
		else
			prev = pick(prev, if i > TICKS - 4 then C.ById[res.id].Tier else #C.Classes)
			tickTo(prev :: string)
			task.wait((60 + 160 * (i - 1) / (TICKS - 1)) / 1000)
			i += 1
		end
	end
	return nil
end

-- the selected slot's class idles on the stage; a new show replaces the running one (a reveal's props stay for its idle)
-- (review fix) an empty slot: ClassReveal.Rest eases the actor to a plain stand and the ring to the stage's own colour
-- (stopping the show alone left the last pose, a seat with no chair, the last rarity colour)
local function playIdle()
	local s = session
	local R = Reveal()
	local cur = current()
	local fn = if R then (if cur then R.Idle else R.Rest) else nil
	if not (s and s.scene.actor and type(fn) == "function") then
		stopHandle(idleH)
		stopHandle(playing)
		idleH, playing = nil, nil
		if s and not cur then
			tint(s, nil)
		end
		return
	end
	local ok, h
	if cur then
		ok, h = pcall(fn, s.scene.actor, cur.Id, s.scene.stage)
	else
		ok, h = pcall(fn, s.scene.actor, s.scene.stage)
	end
	if ok then
		idleH = h
		if not cur then
			playing = nil
		end
	else
		warn("ClassWindow: ClassReveal idle / rest failed: " .. tostring(h))
	end
end

-- the reveal replaces the anticipation or the idle (the pose blends from where it was); the camera stays this script's:
-- the scene adds ClassReveal.CameraOffset to its own framing
local function playReveal(id: string, quick: boolean): any
	local s = session
	local R = Reveal()
	antH, idleH = nil, nil
	if not (s and s.scene.actor and R and type(R.Play) == "function") then
		return nil
	end
	local ok, h = pcall(R.Play, s.scene.actor, id, {
		stage = s.scene.stage,
		quick = quick,
		camera = false,
		onBeat = function(beat: any)
			if beat == "hero" and session == s and not quick then
				pop(find(if W.Visible then W else K, "TitlePlate"), 1.08)
			end
		end,
	})
	if ok then
		playing = h
		return h
	end
	warn("ClassWindow: ClassReveal.Play failed: " .. tostring(h))
	playIdle()
	return nil
end

-- the result lands: the title pops, the ring takes the colour; full = EPIC+ hold, flash, confetti, drama
local function land(c: any, full: boolean, s: any)
	if full and c.Tier >= 4 then
		task.wait(0.3)
		if session ~= s then
			return
		end
	end
	setTitle(c.Id)
	glow(c.Id)
	for _, l in layouts do
		pop(l:FindFirstChild("TitlePlate"), 1.22)
	end
	tint(s, c.Color)
	if not full then
		return
	end
	flash(c.Color)
	Feedback.play(if c.Tier >= 5 then "Success" else "Good")
	if c.Tier >= 5 then
		confetti(c)
	end
	if c.Tier >= 6 and not reduced() then
		s.scene:drama(1.4, Reveal() == nil)
	end
end

-- a sequence is over: the window is free again and the state painted; the player's avatar that came meanwhile steps in
-- (its onActor starts the idle), else the idle follows on the actor that is there
local function settle(s: any)
	busy, hold = false, false
	s.scene.busy = false
	paint()
	if not s.scene:takePending() then
		playIdle()
	end
end

-- the end of every sequence: the reveal, the sticker, then the state painted and the idle loop
local function present(res: any, quick: boolean, s: any)
	local c = classOf(res.id)
	if not (c and session == s) then
		if session == s then
			busy, hold = false, false
		end
		return
	end
	land(c, not quick, s)
	if session ~= s then
		return
	end
	skipFlag = false
	show(OV:FindFirstChild("Skip"), not quick)
	show(OV:FindFirstChild("SkipHint"), not quick)
	local h = playReveal(c.Id, quick)
	local limit = if h ~= nil then (if quick then 1.6 else (tonumber(c.RevealLength) or 3) + 2) else (if quick then 0.4 else 0.9)
	waitHandle(h, limit, s)
	show(OV:FindFirstChild("Skip"), false)
	show(OV:FindFirstChild("SkipHint"), false)
	if session ~= s then
		return
	end
	if res.isNew == true then
		sticker("NEW!", Folk.COLOR.btnGold[2])
	elseif res.duplicate == true then
		sticker("ALREADY YOURS", Folk.COLOR.btnBlue[2])
	end
	settle(s)
end

------------------------------------------------------------------ actions
-- a gamepad's selection: the visible layout's SPIN (never the gem "+": the shop opens only on a deliberate press)
local function selectSpin()
	if not (Device and Device.input() == "gamepad") or not gui.Enabled then
		return
	end
	local b = (if K.Visible then K else W):FindFirstChild("Spin")
	if b and b:IsA("GuiButton") and b.Visible then
		GuiService.SelectedObject = b
	else
		Folk.selectFirst(gui)
	end
end

-- a yes / no in the window's own box; false when the window closes meanwhile. title / no: the box's title and its No
-- button ("Replace class?" / "KEEP IT" unless given); a gamepad's selection goes back where it was (else SPIN)
local function ask(text: string, yes: string, canSkip: boolean, title: string?, no: string?): boolean
	if not session then
		return false
	end
	if confirmEvent then
		confirmEvent:Fire(false)
	end
	local ev = Instance.new("BindableEvent")
	confirmEvent = ev
	local before = GuiService.SelectedObject
	local box = OV:FindFirstChild("Confirm")
	label(box:FindFirstChild("Title"), title or "Replace class?")
	label(box:FindFirstChild("TitleDrop"), title or "Replace class?")
	label(find(box, "No.Label"), no or "KEEP IT")
	label(box:FindFirstChild("Text"), text)
	label(find(box, "Yes.Label"), yes)
	show(box:FindFirstChild("AskOff"), canSkip)
	show(find(box, "AskOff.Box.Tick"), askOff)
	show(OV:FindFirstChild("Dim"), true)
	show(box, true)
	pop(box, 0.8)
	Feedback.play("Open")
	if Device and Device.input() == "gamepad" then
		GuiService.SelectedObject = box:FindFirstChild("No")
	end
	local answer = ev.Event:Wait()
	if confirmEvent == ev then
		confirmEvent = nil
	end
	ev:Destroy()
	show(OV:FindFirstChild("Dim"), false)
	show(box, false)
	local sel = GuiService.SelectedObject
	if sel and sel:IsDescendantOf(box) then
		GuiService.SelectedObject = nil
		if session then
			if before and before:IsA("GuiObject") and before.Visible and before:IsDescendantOf(gui) and not before:IsDescendantOf(box) then
				GuiService.SelectedObject = before
			else
				selectSpin()
			end
		end
	end
	return answer == true and session ~= nil
end

local function runSpin()
	local s = session
	if busy or not s or not state then
		return
	end
	if saveLoading() then
		refuse("NotLoaded")
		return
	end
	local free = freeReady()
	if not free and state.policyKnown == false then
		refuse("Busy") -- the server has no policy answer yet
		return
	end
	if not free and restricted() then
		refuse("Restricted")
		return
	end
	if not free and gems() < price() then
		refuse("NoGems") -- a neutral line; never a gem-pack prompt
		return
	end
	local slot = selectedSlot()
	local cur = current()
	if needsAsk(cur) then
		if not ask(string.format("YOUR %s IN SLOT %d WILL BE REPLACED. SPIN ANYWAY?", cur.Name, slot), "SPIN ANYWAY", cur.Tier < 6, "Replace class?", "KEEP IT") then
			return
		end
	end
	if busy or session ~= s then
		return
	end
	busy, hold, skipFlag = true, true, false
	busyWhat = "spin"
	perkView = nil
	s.scene.busy = true
	paint()
	-- the avatar crouches at once: it hides the server's round trip
	local R = Reveal()
	if R and s.scene.actor and type(R.Anticipate) == "function" then
		local ok, h = pcall(R.Anticipate, s.scene.actor, s.scene.stage)
		if ok then
			antH = h
		end
	end
	local reply: any = nil
	task.spawn(function()
		reply = request("Spin", { slot = slot })
	end)
	local res = cycle(function(): any
		if reply == nil then
			return nil
		end
		if reply.ok ~= true or type(reply.result) ~= "table" or not classOf(reply.result.id) then
			return false
		end
		return reply.result
	end, s)
	if not res then
		s.scene.busy = false
		if session ~= s then
			return -- closed meanwhile (closeWindow has cleared everything; a newer window may be running)
		end
		stopHandle(antH)
		antH = nil
		glow(nil)
		if reply and type(reply.state) == "table" then
			state = reply.state
		end
		settle(s)
		refuse(if reply then reply.err else "Timeout")
		return
	end
	if type(reply.state) == "table" then
		state = reply.state -- painted when the reveal ends
	end
	present(res, false, s)
end

-- AUTO: tap once to set the rules, START AUTO (the SPIN button) to run, STOP AUTO / AUTO to stop
local function autoStop()
	if not autoRun then
		return
	end
	autoRun = false
	task.spawn(function()
		local r = request("AutoStop", {})
		if type(r.state) == "table" then
			setState(r.state)
		end
	end)
	paint()
end
local function minStop(): number
	local cur = current()
	return math.max(3, (if cur then cur.Tier else 0) + 1)
end
-- KEEP GEMS as the setup opens: never above what still leaves a spin (the highest step at most v and gems - price)
local function fitFloor(v: number): number
	local room = gems() - price()
	local best = FLOORS[1]
	for _, f in FLOORS do
		if f <= v and f <= room and f > best then
			best = f
		end
	end
	return best
end
local function autoToggle()
	if not session or not state or restricted() then
		return
	end
	if autoRun then
		autoStop()
		return
	end
	if busy then
		return
	end
	if saveLoading() or state.policyKnown == false then
		refuse(if saveLoading() then "NotLoaded" else "Busy")
		return
	end
	if freeReady() then
		say("USE YOUR FREE SPIN FIRST.", SOFT)
		return
	end
	if minStop() > #C.Classes then
		say("THIS SLOT ALREADY HOLDS THE TOP CLASS.", SOFT)
		return
	end
	autoSetup = not autoSetup
	if autoSetup then
		autoRules.stopTier = minStop()
		autoRules.floor = fitFloor(autoRules.floor)
	end
	paint()
end
local function nextIn(list: { number }, v: number): number
	for i, x in list do
		if x == v then
			return list[i % #list + 1]
		end
	end
	return list[1]
end
local function autoStart()
	local s = session
	if not autoSetup or busy or not s or not state then
		return
	end
	if saveLoading() or state.policyKnown == false then
		refuse(if saveLoading() then "NotLoaded" else "Busy")
		return
	end
	if gems() < price() then
		refuse("NoGems")
		return
	end
	if gems() - price() < autoRules.floor then
		-- (the server's AutoRule for this case, said plainly)
		say(string.format("KEEP GEMS (%s) IS MORE THAN YOU CAN SPEND: LOWER IT.", formatNumber(autoRules.floor)))
		pcall(Feedback.refuse)
		return
	end
	local cur, slot = current(), selectedSlot()
	if needsAsk(cur) then -- (as SPIN: EPIC / LEGENDARY only while asking is on; MYTHIC and SECRET always)
		if not ask(string.format("AUTO SPIN WILL REPLACE YOUR %s IN SLOT %d. START ANYWAY?", cur.Name, slot), "START AUTO", cur.Tier < 6, "Replace class?", "KEEP IT") then
			return
		end
	end
	if busy or session ~= s then
		return
	end
	busy = true
	busyWhat = "auto"
	paint()
	local r = request("AutoStart", { stopTier = autoRules.stopTier, max = autoRules.max, floor = autoRules.floor })
	if session ~= s then
		if r.ok == true then
			task.spawn(request, "AutoStop", {}) -- the window closed while it started
		end
		return
	end
	busy = false
	if r.ok ~= true then
		refuse(r.err)
	end
	if type(r.state) == "table" then
		setState(r.state)
	else
		paint()
	end
end

-- an auto run's results, pushed by the server: quick reveals, a full one for the spin that stops the run
local function onResult(res: any)
	if type(res) ~= "table" or res.auto ~= true or not classOf(res.id) or not session then
		return
	end
	table.insert(autoQueue, res)
	if autoWorker then
		return
	end
	autoWorker = true
	task.spawn(function()
		local s = session
		while session == s and #autoQueue > 0 do
			while busy and session == s do
				task.wait()
			end
			if session ~= s then
				break
			end
			-- only the latest one shows when they pile up
			local r = autoQueue[#autoQueue]
			table.clear(autoQueue)
			local stopAt = if state and type(state.auto) == "table" and tonumber(state.auto.stopTier) then state.auto.stopTier else autoRules.stopTier
			local stopping = C.ById[r.id].Tier >= stopAt
			busy, hold, skipFlag = true, true, false
			busyWhat = "spin"
			s.scene.busy = true
			paint()
			if stopping then
				-- the spin that stops the run gets the whole show (no cycle: the run has already shown it was spinning)
				present(r, false, s)
			else
				present(r, true, s)
			end
		end
		autoWorker = false
	end)
end

-- restricted accounts: a class bought directly (not a spin: the guarantee counters do not move)
local function buyClass(id: any)
	local s = session
	local c = classOf(id)
	if not c or busy or not s or not state or not restricted() then
		return
	end
	if saveLoading() then
		refuse("NotLoaded")
		return
	end
	local cost = C.CataloguePrice[c.Id] or 0
	local cur, slot = current(), selectedSlot()
	if cur and cur.Id == c.Id then
		say(string.format("SLOT %d ALREADY HOLDS THE %s.", slot, c.Name), SOFT)
		return
	end
	if gems() < cost then
		refuse("NoGems")
		return
	end
	local text = string.format("BUY THE %s FOR %s GEMS? IT GOES INTO SLOT %d", c.Name, formatNumber(cost), slot)
	text ..= if cur then string.format(" AND REPLACES YOUR %s.", cur.Name) else "."
	if not ask(text, "BUY", false, if cur then "Replace class?" else "Buy class?", if cur then "KEEP IT" else "CANCEL") or busy or session ~= s then
		return
	end
	busy, hold, skipFlag = true, true, false
	busyWhat = "buy"
	s.scene.busy = true
	paint()
	local r = request("Buy", { id = c.Id })
	if session ~= s then
		return
	end
	if r.ok ~= true then
		if type(r.state) == "table" then
			state = r.state
		end
		settle(s)
		refuse(r.err)
		return
	end
	if type(r.state) == "table" then
		state = r.state
	end
	local result = if type(r.result) == "table" then r.result else {}
	present({ id = c.Id, isNew = result.isNew == true, duplicate = false }, false, s)
end

-- WATCH: the class's reveal under a PREVIEW watermark; a tap ends it
local function watch(id: any)
	local s = session
	local c = classOf(id)
	if not c or busy or not s then
		return
	end
	busy, hold, skipFlag = true, true, false
	busyWhat = "watch"
	s.scene.busy = true
	paint()
	show(OV:FindFirstChild("Preview"), true)
	setTitle(c.Id, c.TierName .. " CLASS · PREVIEW")
	glow(c.Id)
	tint(s, c.Color)
	show(OV:FindFirstChild("Skip"), true)
	local h = playReveal(c.Id, false)
	waitHandle(h, if h ~= nil then (tonumber(c.RevealLength) or 3) + 2 else 1.5, s)
	show(OV:FindFirstChild("Skip"), false)
	show(OV:FindFirstChild("Preview"), false)
	if session ~= s then
		return
	end
	settle(s)
end

local function selectSlot(n: number?)
	local s = session
	if not n or busy or not s or not state then
		return
	end
	if n == 2 and not hasPass() then
		say(if slotOnSale() and slotPassPrice() then "SLOT 2 NEEDS THE +1 SLOT PASS." else "THE +1 SLOT PASS IS COMING SOON.", SOFT)
		return
	end
	if n == selectedSlot() then
		return
	end
	if autoRun then
		say("STOP AUTO SPIN FIRST.", SOFT)
		return
	end
	if saveLoading() then
		refuse("NotLoaded")
		return
	end
	autoSetup = false
	busy = true
	busyWhat = "slot"
	local r = request("Select", { slot = n })
	if session ~= s then
		return
	end
	busy = false
	if r.ok == true and type(r.state) == "table" then
		perkView = nil
		setState(r.state)
		playIdle()
	else
		refuse(r.err)
		paint()
	end
end

-- the gem "+": the Robux shop at its gem packs, only on a tap (never opened by itself)
local function openGems()
	local pg = player:FindFirstChildOfClass("PlayerGui")
	local shop = pg and pg:FindFirstChild("WH_LobbyRobux")
	if not (shop and shop:IsA("ScreenGui")) then
		return
	end
	if not shop.Enabled then
		Folk.show(shop, true)
	end
	task.delay(0.15, function()
		shop:SetAttribute("GoPage", "Gems") -- (A, 2026-12-22) the short shop (Shared/ShopPages) opens its GEMS page; no effect on the long one
		local scroll = find(shop, "Root.Stage.Scroll")
		if not (scroll and scroll:IsA("ScrollingFrame")) then
			return
		end
		local content = scroll:FindFirstChild("ContentCompact")
		if not (content and content:IsA("GuiObject") and content.Visible) then
			content = scroll:FindFirstChild("Content")
		end
		local sec = content and content:FindFirstChild("SecGems")
		if sec and sec:IsA("GuiObject") then
			local unit = scroll.AbsoluteSize.Y / math.max(scroll.Size.Y.Offset, 1)
			local y = sec.AbsolutePosition.Y - scroll.AbsolutePosition.Y + scroll.CanvasPosition.Y - 8 * unit
			scroll.CanvasPosition = Vector2.new(0, math.max(0, y))
		end
	end)
end

local function buySlotPass()
	if hasPass() or not (slotOnSale() and slotPassPrice()) then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	local r = folder and folder:FindFirstChild("RobuxShop")
	if r and r:IsA("RemoteEvent") then
		r:FireServer("Buy", C.SlotPassKey) -- RobuxShopService opens Roblox's prompt only for a pass on sale
	end
end

------------------------------------------------------------------ open / close
local function applyLayout()
	local compact = Device ~= nil and Device.compact()
	local name = if compact then "Compact" else "Wide"
	W.Visible = not compact
	K.Visible = compact
	local size, need = Folk.CLASS_SIZE[name], Folk.CLASS_NEED[name]
	local root = gui:FindFirstChild("Root")
	if root and root:IsA("GuiObject") then
		root.Size = UDim2.fromOffset(size.X, size.Y)
	end
	gui:SetAttribute("Layout", name)
	gui:SetAttribute("NeedW", need.X)
	gui:SetAttribute("NeedH", need.Y)
end

local function closeWindow()
	local s = session
	if not s then
		return
	end
	session = nil
	if autoRun then
		autoRun = false
		task.spawn(request, "AutoStop", {})
	end
	autoSetup = false
	skipFlag = true
	if confirmEvent then
		confirmEvent:Fire(false)
	end
	stopHandle(playing)
	stopHandle(idleH)
	stopHandle(antH)
	playing, idleH, antH = nil, nil, nil
	for _, c in s.conns do
		c:Disconnect()
	end
	s.scene:close()
	table.clear(autoQueue)
	for _, n in { "Preview", "Sticker", "Skip", "SkipHint", "Dim", "Confirm" } do
		show(OV:FindFirstChild(n), false)
	end
	show(gui:FindFirstChild("Flash"), false)
	local layer = gui:FindFirstChild("Confetti")
	if layer then
		layer:ClearAllChildren()
	end
	busy, hold = false, false
	perkView = nil
	glow(nil)
	local sel = GuiService.SelectedObject
	if sel and sel:IsDescendantOf(gui) then
		GuiService.SelectedObject = nil
	end
	if gui.Enabled then
		gui.Enabled = false
		Feedback.play("Close")
	end
	paint()
end

local function openWindow()
	if session or not gui or busy then
		return
	end
	if player:GetAttribute("InLobby") ~= true or player:GetAttribute("PadName") ~= nil or (rail and not rail.Enabled) then
		return
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	applyLayout()
	local s: any = { conns = {} }
	session = s
	perkView, autoSetup, skipFlag = nil, false, false
	s.scene = Scene.open(request)
	-- the player's own avatar replaces the stand-in: the old one's show stops, the new one idles
	s.scene.onActor = function()
		if session == s and not busy then
			stopHandle(idleH)
			stopHandle(playing)
			idleH, playing = nil, nil
			playIdle()
		end
	end
	-- ClassReveal's push-in and shake on this script's camera
	s.scene.camOffset = function(): CFrame
		local R = revealMod
		if R and type(R.CameraOffset) == "function" then
			return R.CameraOffset(s.scene.stage)
		end
		return CFrame.identity
	end
	setPage("Slots")
	paint()
	playIdle()
	gui.Enabled = true
	Folk.pop(gui)
	Feedback.play("Open")
	task.delay(0.1, function()
		if session == s then
			selectSpin()
		end
	end)
	-- the Robux shop opened over this window (the gem "+"): when it closes, a gamepad B of the same press is its own
	local pgui = player:FindFirstChildOfClass("PlayerGui")
	local shop = pgui and pgui:FindFirstChild("WH_LobbyRobux")
	if shop and shop:IsA("ScreenGui") then
		table.insert(s.conns, shop:GetPropertyChangedSignal("Enabled"):Connect(function()
			if not shop.Enabled then
				aboveClosedAt = os.clock()
			end
		end))
	end
	-- what closes it
	table.insert(s.conns, player:GetAttributeChangedSignal("InLobby"):Connect(function()
		if player:GetAttribute("InLobby") ~= true then
			closeWindow()
		end
	end))
	table.insert(s.conns, player:GetAttributeChangedSignal("PadName"):Connect(function()
		if player:GetAttribute("PadName") ~= nil then
			closeWindow()
		end
	end))
	table.insert(s.conns, hum.Died:Connect(closeWindow))
	table.insert(s.conns, player.CharacterRemoving:Connect(closeWindow))
	table.insert(s.conns, player.OnTeleport:Connect(function(st: Enum.TeleportState)
		if st ~= Enum.TeleportState.Failed then
			closeWindow()
		end
	end))
	local r = rail
	if r then
		table.insert(s.conns, r:GetPropertyChangedSignal("Enabled"):Connect(function()
			if not r.Enabled then
				closeWindow()
			end
		end))
	end
	-- the watchdog: the window, the stage, the lobby and a living character, every second
	task.spawn(function()
		while session == s do
			task.wait(1)
			if session ~= s then
				break
			end
			local ch = player.Character
			local h = ch and ch:FindFirstChildOfClass("Humanoid")
			if not gui.Enabled or not s.scene:alive() or player:GetAttribute("InLobby") ~= true or not h or h.Health <= 0 or (r ~= nil and not r.Enabled) then
				closeWindow()
			end
		end
	end)
	-- the server checks the policy gate and the pass again as the window opens
	task.spawn(function()
		local reply = request("State", {})
		if session == s then
			if type(reply.state) == "table" then
				setState(reply.state)
				if not busy then
					playIdle()
				end
			end
			if reply.ok ~= true then
				refuse(reply.err) -- e.g. NotLoaded: the save is still loading
			end
		end
	end)
end

-- a FolkStud window open over this one (the Robux shop from the gem "+"), or the shop closed this very moment: gamepad B
-- reaches every open window in one press (FolkStudUI.live), and it is the top window's
local function windowAbove(): boolean
	if os.clock() - aboveClosedAt < 0.25 then
		return true
	end
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return false
	end
	for _, g in pg:GetChildren() do
		if g ~= gui and g:IsA("ScreenGui") and g.Enabled and g.DisplayOrder > gui.DisplayOrder then
			local kind = g:GetAttribute("FolkStud")
			if kind ~= nil and kind ~= "hud" then
				return true
			end
		end
	end
	return false
end

-- BACK / X / gamepad B: an open confirm is answered first (KEEP IT); B leaves this window alone under another window
local function onClose()
	if confirmEvent then
		confirmEvent:Fire(false)
		return
	end
	if Device and Device.input() == "gamepad" and windowAbove() then
		return
	end
	closeWindow()
end

-- the State outside the window (the tile's "!")
local fetching = false
local function fetchState()
	if fetching or not remotes.request then
		return
	end
	fetching = true
	task.spawn(function()
		local r = request("State", {})
		fetching = false
		if type(r.state) == "table" then
			setState(r.state)
		end
	end)
end

function Window.start(g: ScreenGui, railGui: ScreenGui?)
	gui = g
	rail = railGui
	local stage = find(g, "Root.Stage")
	W, K, OV = stage:FindFirstChild("Wide"), stage:FindFirstChild("Compact"), stage:FindFirstChild("Overlay")
	assert(W and K and OV, "WH_LobbyClasses is not the FolkStudUI.classes build (Stage.Wide / Compact / Overlay)")
	layouts = { W, K }
	g.Enabled = false
	for _, l in layouts do
		popScale(l:FindFirstChild("TitlePlate"))
	end
	Folk.live(g, {
		close = onClose,
		spin = function()
			if autoRun then
				autoStop()
			elseif autoSetup then
				task.spawn(autoStart)
			else
				task.spawn(runSpin)
			end
		end,
		auto = autoToggle,
		watch = function(id: any)
			task.spawn(watch, id)
		end,
		row = function(id: any)
			if busy or not classOf(id) then
				return
			end
			perkView = id
			if K.Visible then
				setPage("Perks")
			end
			paintPerks()
			glow(perkView)
		end,
		slot = function(n: any)
			task.spawn(selectSlot, tonumber(n))
		end,
		buyslot = buySlotPass,
		gems = openGems,
		stopat = function()
			if autoSetup then
				local t = autoRules.stopTier + 1
				autoRules.stopTier = if t > #C.Classes then minStop() else math.max(t, minStop())
				paint()
			end
		end,
		max = function()
			if autoSetup then
				autoRules.max = nextIn(MAXES, autoRules.max)
				paint()
			end
		end,
		keep = function()
			if autoSetup then
				autoRules.floor = nextIn(FLOORS, autoRules.floor)
				paint()
			end
		end,
		confirm = function(offer: any)
			if confirmEvent then
				confirmEvent:Fire(offer == "yes")
			end
		end,
		askoff = function()
			askOff = not askOff
			show(find(OV, "Confirm.AskOff.Box.Tick"), askOff)
		end,
		ptab = function(p: any)
			if type(p) == "string" then
				setPage(p)
			end
		end,
		buy = function(id: any)
			task.spawn(buyClass, id)
		end,
	})
	local skip = OV:FindFirstChild("Skip")
	if skip and skip:IsA("GuiButton") then
		-- a tap jumps the reveal to its hero pose (ClassReveal's Skip; Stop without it); the idle follows
		skip.Activated:Connect(function()
			skipFlag = true
			local h = playing
			if h ~= nil then
				pcall(function()
					if type(h.Skip) == "function" then
						h:Skip()
					else
						h:Stop()
					end
				end)
			end
		end)
	end
	local dim = OV:FindFirstChild("Dim")
	if dim and dim:IsA("GuiButton") then
		dim.Activated:Connect(function()
			if confirmEvent then
				confirmEvent:Fire(false)
			end
		end)
	end
	g:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not g.Enabled and session then
			closeWindow()
		end
	end)
	if Device then
		Device.Changed:Connect(function()
			applyLayout()
			-- (a switch to the gamepad lets FolkStudUI.live select the first button: the gem "+"; SPIN instead)
			task.defer(function()
				local sel = GuiService.SelectedObject
				if session and sel and sel.Name == "GemPlus" and sel:IsDescendantOf(gui) then
					selectSpin()
				end
			end)
		end)
	end
	applyLayout()
	setPage("Slots")
	paint()
	-- the rail's tile (FolkStudUI.classesTile: Action "open", Offer WH_LobbyClasses; LobbyHud's hudLive only closes the
	-- other windows for it)
	tile = railGui and railGui:FindFirstChild("TileCLASSES", true)
	if tile and tile:IsA("GuiButton") then
		tile.Activated:Connect(openWindow)
	else
		warn("ClassWindow: WH_LobbyRail has no TileCLASSES: the CLASSES window cannot open")
	end
	player:GetAttributeChangedSignal("InLobby"):Connect(function()
		if player:GetAttribute("InLobby") == true then
			fetchState()
		end
	end)
	player:GetAttributeChangedSignal("Pass_" .. C.SlotPassKey):Connect(fetchState)
	-- the server's remotes (ClassService builds them at start)
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild("ClassRemotes", 120)
		if not folder then
			warn("ClassWindow: ReplicatedStorage.ClassRemotes is missing (ClassService): the CLASSES window shows the odds only")
			return
		end
		local rf = folder:WaitForChild("ClassRequest", 30)
		local re = folder:WaitForChild("ClassState", 30)
		if rf and rf:IsA("RemoteFunction") then
			remotes.request = rf
		end
		if re and re:IsA("RemoteEvent") then
			remotes.push = re
			re.OnClientEvent:Connect(function(kind: any, data: any)
				if kind == "State" then
					setState(data)
				elseif kind == "Result" then
					onResult(data)
				end
			end)
		end
		if player:GetAttribute("InLobby") == true then
			fetchState()
		end
	end)
end

return Window
