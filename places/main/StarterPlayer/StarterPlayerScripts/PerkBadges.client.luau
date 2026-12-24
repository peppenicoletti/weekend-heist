--!strict
-- PerkBadges (Agent B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar; user: "aggiungi a schermo in basso a destra, se
-- comprati i gamepass 2x token e 2x gemme, un icona scritto 2x con l'icona del token e 2x con l'icona delle gemme, inoltre
-- se comprati i boost a tempo per i 2x token, mettere sempre in basso a destra, l'icona del token 2x pero con un timer di
-- sotto che definisce quanto tempo hai ancora prima che scada il 2x"). A row of badges at the bottom right of the heist HUD.
-- The row is a frame inside HeistHud, so it hides with the HUD (menu, lobby, cutscenes, the window cover); hidden too when
-- out (Eliminated). PC: 16 px from the bottom-right corner. Touch: left of the touch buttons (Roblox's jump button and the
-- FIRE / VACUUM button of WH_TouchPad, as DeviceControls places it).
--
-- (A, 2026-12-13, record A-2026-12-12-active-buff-icons; user: "voglio che per i buff attivi come il x2 gems e il favorite
-- fai un piccola icona per ognuno che va in un angolo dello schermo che quando viene hovered mostra gli effetti e sotto il
-- timer della durata (infinito se gamepass), dovrebbe un po capirsi dall icona cosa fa"; mockups approved 2026-12-13) the row
-- became the one buff tray: a small icon for every active effect, up to 6 a row, more rows above, first icon in the corner:
--   * timed: the 2x TOKENS boost (BoostLeft: Systems/ShopPerks counts it down only while the heist is really played and
--     publishes whole seconds, so the pill shows that number), the FAVORITE bonus (FavBuffLeft, Systems/Retention, same
--     rule), WEEKEND RUSH (ReplicatedStorage RushLive / RushEnd);
--   * (A, 2026-12-15) the heist's playtime gifts: 2x TOKENS (PGiftX2Left), GRAB / BAG until the heist ends (PGiftGrab /
--     PGiftBag; Systems/PlaytimeGifts);
--   * the CREW bonus (FriendBonus / FriendCount, Systems/Retention) and quest rewards (QuestBoosts from QuestSystem,
--     "WALK SPEED +4%  TOKENS +3%": they last the heist);
--   * every pass with an effect in play (Shared/ShopPrice.HasPass: the pass, HIGH ROLLER, Studio's DevPasses).
--   * (A, 2026-12-13, record A-2026-12-13-token-pass-levels; approved mockup) TOKEN LEVELS in place of the 2x TOKENS pass:
--	 the multiplier ("1.4x"), the level on a green pill ("LV 2"; gold "MAX" at 5) and the next level in the tooltip.
-- An icon = the art (UiIcons) + the value ("2x", "+25%") + a small white badge saying why (heart = favorite, fire = weekend,
-- friends = crew, check = quest) + a pill (time left, infinity for a pass, CREW, QUEST). Hover (mouse free: V), tap (touch)
-- or gamepad select opens a tooltip above the tray (never over an icon): name, effect, time. A buff gained mid-heist opens
-- its tooltip alone for 3 s (the mouse is locked in first person). Retention's heist chips for these buffs are gone.
-- (review 2026-12-13) touch: taps of 48+ px (scale floor) and 8 px gaps; beside the hotbar only while the icons fit in
-- the lower half, else in rows above the hotbar; the tooltip never reaches the FIRE button or the hotbar; text 12+ px.
-- (B, 2026-12-19, mobile HUD; user screenshot: on a phone the tray climbed over the view, two rows over the hotbar and the
-- tokens) touch: what does not fit beside the hotbar on a phone, or over the hotbar's right half (one row on a phone with no
-- room beside it, two on a tablet), folds into one "+N" cell whose tap lists those buffs in the tooltip. The "why" badge
-- (heart, fire...) sits on its own icon's corner, out of the gap to the next icon.
-- (B, 2026-12-19, phone UI; user: "quei robi dei boost comunque mettili in basso non in mezzo allo schermo"; Play audit: the
-- badges sat by the crosshair and took grab taps) a phone: ONE row of 40-44 px icons (no time pill: the tap's tooltip has
-- it) on the bottom edge, on the hotbar's baseline, between the hotbar's real right end and the FIRE button; what does not
-- fit folds into the "+N" cell (alone, with the first buff's icon, when two do not fit; none when not even one fits); only
-- the shown icons take taps; a buff gained mid-heist pulses its icon for 1 s (no tooltip by itself); the tooltip opens on a
-- tap, above the row, left of the FIRE button. A tablet: one or two rows at the bottom, below 62% and the central half.
-- (B, 2026-12-20, record B-2026-12-20-phone-robux-picker; user: "non mostrare solo 1 gamepass mostrane 2 a schermo con
-- sempre quella roba li del + che se viene cliccato si mostra tutti i gamepass") a phone shows two icons at least when
-- there are two or more buffs (smaller, CELL_TIGHT px GAP_TIGHT apart, when the room holds one at the normal size: the R$
-- slot and the weapon slot left ~57 px on a 685 x 338 phone: WeaponController now moves the hotbar left, up to 48 px, to
-- leave 78 px; in that tight look the values are pulled in, clear of the next icon); with room for two, the second is the "+N" cell wearing the
-- next buff's icon; the "+N" cell's tap lists EVERY buff on a phone (the shown ones too).
-- (B, 2026-12-20, record B-2026-12-20-quest-open-buff-small; user: "le icon dei buff rimpiccioliscile un po il giusto per far
-- fittare quei 3/4 con il +") a phone's icons are 25-34 px, 4 px apart (were 40-44, 10 apart), the row 5 px after the hotbar
-- (was 8) and 4 px before the FIRE / VACUUM button (was 10): three on a 685 x 338 phone (~87 px of room with the weapon slot;
-- the hotbar cannot move further left: the bag readout follows it and would reach the thumbstick), four on a wider phone;
-- sized for the buffs there are (one or two stay 34 px); the values always sit in (the tight look), and the "+N" cell always
-- wears the next buff's icon on a phone, so every cell shown is a buff and the last one carries "+N".
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; user about ClassBadge's box: "e tanto spazio occupato per poche info,
-- non si puo aggiungere come icon tra i buff?") with Shared/PhoneHud.On the equipped class is the first icon of the tray
-- (cell "Class", in the corner, never folded): the crown on a tile of the class's colour that fills with its counter, the
-- value beside it ("+25%", "2/4", "8s"); hover or tap says what it does.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Device = require(Shared:WaitForChild("Device")) :: any
local ShopPrice = require(Shared:WaitForChild("ShopPrice")) :: any
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local ShopConfig = require(Shared:WaitForChild("RobuxShopConfig")) :: any
local Retention = require(Shared:WaitForChild("RetentionConfig")) :: any
local QuestConfig = require(Shared:WaitForChild("QuestConfig")) :: any
local icons = ReplicatedStorage:WaitForChild("UiIcons")
local hud = playerGui:WaitForChild("HeistHud") :: ScreenGui

local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local TOKEN_GOLD, GEM_BLUE, LIME, GOLD = Color3.fromHex("FFE600"), Color3.fromHex("2FD0FF"), Color3.fromHex("8CFF00"), Color3.fromHex("FFD84A")
local PLATE, SKY, LAVENDER = Color3.fromHex("160628"), Color3.fromHex("6FD0FF"), Color3.fromHex("C9B6EF")
local CW, CH, GAP, COLS = 72, 88, 10, 6 -- design px: a cell (icon 64 + its pill), the gap, icons a row
local ICON, PILL_H = 64, 24
local TIP_W = 330
local TIP_MIN = 0.75 -- the tooltip's scale floor (its note stays 12+ px)
local TOUCH_MIN, GAP_TOUCH = 48, 12 -- touch: a tap target of 48+ px, 12 design px apart (8+ on screen)
local INF = "\u{221E}"
local CELL_MIN, CELL_MAX, GAP_PHONE = 25, 34, 4 -- (B, 2026-12-19, phone UI) a phone's icons on the screen; (B, 2026-12-20) 25-34 px, 4 apart (were 40-44, 10)
local CELL_TIGHT, GAP_TIGHT = 22, 3 -- (B, 2026-12-20) the smallest two icons a phone draws when one does not leave room for two (was 36, 6)
local PHONE_MAX_CELLS = 4 -- (B, 2026-12-20; user: "3/4 con il +") a phone shows at most four cells: a wide phone gets four bigger icons, not 6-7 small ones
local VALUE_LONG_PHONE = 29 -- (B, 2026-12-20, pre-publish audit) a phone's 4-character values ("+30%", "AUTO", "1.4x"): 25 drew under 11 px on a 25-28 px icon

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	for key, v in props do
		(i :: any)[key] = v
	end
	i.Parent = parent
	return i
end

local function art(key: string): string
	local id = icons:GetAttribute(key)
	return if typeof(id) == "string" then id else ""
end

-- a FredokaOne label with the kit's black outline
local function text(parent: Instance, name: string, size: number, color: Color3, props: { [string]: any }?): TextLabel
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, FontFace = FONT, Text = "", TextSize = size, TextColor3 = color }, parent)
	new("UIStroke", { Thickness = if size >= 24 then 3 else 2.2, Color = BLACK, LineJoinMode = Enum.LineJoinMode.Bevel }, l)
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	return l
end

------------------------------------------------------------------------------------------------------------------------
-- what can be shown

type Kind = "time" | "inf" | "crew" | "quest" | "class"
type Spec = { Key: string, Art: string, Color: Color3, Src: string?, Kind: Kind, Title: string, Line: string?, Note: string? }
type Now = { Value: string, Pill: string, Time: string, Line: string?, Sig: string, Title: string?, Note: string?, PillColor: Color3?, Class: any?, Fill: number? }

local function passLine(key: string, fallback: string): string
	local item = ShopConfig.ByKey and ShopConfig.ByKey[key]
	local line = item and item.Text -- (the shop's own line: "Double the gems you earn")
	return string.upper(if typeof(line) == "string" and line ~= "" then line else fallback)
end

local NOTE_PLAY = "COUNTS DOWN ONLY WHILE YOU PLAY A HEIST"
local SPECS: { Spec } = {
	{ Key = "Boost", Art = "token", Color = TOKEN_GOLD, Kind = "time", Title = "2X TOKENS", Line = "EVERY TOKEN YOU EARN IS DOUBLED", Note = NOTE_PLAY },
	{ Key = "Favorite", Art = "token", Color = TOKEN_GOLD, Src = "heart", Kind = "time", Title = "FAVORITE BONUS", Note = NOTE_PLAY },
	-- (A, 2026-12-13, record A-2026-12-13-varied-quests-timed-boosts) the bonus quests' timed boosts (QBoost_<Kind>,
	-- QBoostLeft_<Kind> from Systems/QuestSystem; texts in QuestConfig.TimedBoosts)
	{ Key = "QTimeToken", Art = "token", Color = TOKEN_GOLD, Src = "check", Kind = "time", Title = "QUEST BOOST", Note = NOTE_PLAY },
	{ Key = "QTimeGrab", Art = "hand", Color = WHITE, Src = "check", Kind = "time", Title = "QUEST BOOST", Note = NOTE_PLAY },
	{ Key = "QTimeWalk", Art = "shoe", Color = WHITE, Src = "check", Kind = "time", Title = "QUEST BOOST", Note = NOTE_PLAY },
	-- (A, 2026-12-15, record A-2026-12-15-playtime-gifts) the heist's playtime gifts (PGiftX2Left / PGiftGrab / PGiftBag from
	-- Systems/PlaytimeGifts): a gift badge, a GIFT pill for the ones that last the heist
	{ Key = "GiftX2", Art = "token", Color = TOKEN_GOLD, Src = "gift", Kind = "time", Title = "PLAYTIME GIFT",
		Line = "EVERY TOKEN YOU EARN IS DOUBLED", Note = NOTE_PLAY },
	{ Key = "GiftGrab", Art = "hand", Color = WHITE, Src = "gift", Kind = "quest", Title = "PLAYTIME GIFT" },
	{ Key = "GiftBag", Art = "bagUpgrade", Color = LIME, Src = "gift", Kind = "quest", Title = "PLAYTIME GIFT" },
	{ Key = "Rush", Art = "gem", Color = GEM_BLUE, Src = "fire", Kind = "time", Title = "WEEKEND RUSH", Note = "EVERY SATURDAY AND SUNDAY" },
	{ Key = "Crew", Art = "token", Color = TOKEN_GOLD, Src = "friends", Kind = "crew", Title = "CREW BONUS" },
	{ Key = "QuestWalk", Art = "shoe", Color = WHITE, Src = "check", Kind = "quest", Title = "QUEST REWARD" },
	{ Key = "QuestBurn", Art = "fire", Color = WHITE, Src = "check", Kind = "quest", Title = "QUEST REWARD" },
	{ Key = "QuestToken", Art = "token", Color = TOKEN_GOLD, Src = "check", Kind = "quest", Title = "QUEST REWARD" },
	{ Key = "TokenLevels", Art = "token", Color = TOKEN_GOLD, Kind = "inf", Title = "TOKEN LEVELS" }, -- (A, 2026-12-13) was 2x TOKENS
	{ Key = "DoubleGems", Art = "gem", Color = GEM_BLUE, Kind = "inf", Title = "2X GEMS PASS" },
	{ Key = "DoubleMoney", Art = "cash2", Color = LIME, Kind = "inf", Title = "2X MONEY" },
	{ Key = "AutoGrab", Art = "magnet", Color = WHITE, Kind = "inf", Title = "AUTO GRAB" },
	{ Key = "AutoSell", Art = "fire", Color = WHITE, Kind = "inf", Title = "AUTO BURN" },
	{ Key = "InstantBurn", Art = "fire", Color = WHITE, Kind = "inf", Title = "INSTANT BURN" },
	{ Key = "BigBag", Art = "bagUpgrade", Color = LIME, Kind = "inf", Title = "BIG BAG" },
	{ Key = "FastLegs", Art = "shoe", Color = WHITE, Kind = "inf", Title = "FAST LEGS" },
	{ Key = "VIP", Art = "crown", Color = GOLD, Kind = "inf", Title = "VIP" },
}
local PASS_VALUE = { DoubleGems = "2x", DoubleMoney = "2x", AutoGrab = "", AutoSell = "AUTO", InstantBurn = "FAST",
	BigBag = "2x", FastLegs = "+30%", VIP = "VIP" }
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) Shared/ReleaseFlags.RackV2: the bags are gone, BIG BAG doubles every
-- tool's CAPACITY: its badge reads 2X CAPACITY (its line is the shop's own text, swapped in RobuxShopConfig; the value
-- stays "2x"). Off: nothing changes.
do
	local flags = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ReleaseFlags")) :: any
	if flags.RackV2 then
		for _, spec in SPECS do
			if spec.Key == "BigBag" then
				spec.Title = "2X CAPACITY" -- was "BIG BAG"
			end
		end
	end
end
-- (A, 2026-12-22) the equipped class's cell: only with the new HUD (PhoneHud) and UPDATE 1 (the classes) on
local phoneHud = require(Shared:WaitForChild("PhoneHud")) :: any
local classes: any = nil
if phoneHud.On and (require(Shared:WaitForChild("ReleaseFlags")) :: any).Update1 then
	classes = require(Shared:WaitForChild("Classes"):WaitForChild("ClassConfig"))
	table.insert(SPECS, 1, { Key = "Class", Art = "crown", Color = WHITE, Kind = "class", Title = "YOUR CLASS" })
end
local CLASS_WINDOW = { runner = "GETAWAY", safecracker = "SAFE CRACKED", mastermind = "THE PLAN" } -- (ClassUntil's window)
local QUEST_KIND = { QuestWalk = "Walk", QuestBurn = "Burn", QuestToken = "Token" }
local QTIME_KIND = { QTimeToken = "Token", QTimeGrab = "Grab", QTimeWalk = "Walk" } -- (A, 2026-12-13)

local function clock(s: number): string
	s = math.max(0, math.floor(s))
	if s >= 86400 then
		return string.format("%dD %02dH", s // 86400, (s // 3600) % 24)
	elseif s >= 3600 then
		return string.format("%dH %02dM", s // 3600, (s // 60) % 60)
	end
	return string.format("%d:%02d", s // 60, s % 60)
end

local function num(v: any): number
	return if typeof(v) == "number" and v == v then v else 0
end

-- QuestBoosts "WALK SPEED +4%  TOKENS +3%" -> { Walk = 4, Token = 3 } (names from QuestConfig.Boosts)
local questNames: { [string]: string } = {}
local questName: { [string]: string } = {}
for kind, b in (QuestConfig.Boosts or {}) :: any do
	if typeof(b) == "table" and typeof(b.Name) == "string" then
		questNames[b.Name] = kind
		questName[kind] = b.Name
	end
end
local function questBoosts(): { [string]: number }
	local out: { [string]: number } = {}
	local s = player:GetAttribute("QuestBoosts")
	if typeof(s) ~= "string" then
		return out
	end
	for name, pct in string.gmatch(s, "(%u[%u ]-) %+(%d+)%%") do
		local kind = questNames[name]
		if kind then
			out[kind] = (out[kind] or 0) + (tonumber(pct) or 0)
		end
	end
	return out
end

-- (A, 2026-12-22) the class now, as ClassBadge read it (attributes from Systems/TalentSystem): the player's own, else a
-- crewmate's crew perk (ClassCrew). Value: a window's seconds, THE PLAN's countdown, a counter, or what the class gives
local function classState(): Now?
	local own = classes.ById[player:GetAttribute("Class") or ""]
	local c = own or classes.ById[player:GetAttribute("ClassCrew") or ""]
	if not c then
		return nil
	end
	local crew = own == nil
	local t = workspace:GetServerTimeNow()
	local planLeft, ownLeft = num(player:GetAttribute("PlanUntil")) - t, num(player:GetAttribute("ClassUntil")) - t
	local nextPlan = num(player:GetAttribute("PlanAt")) - t
	local charge = player:GetAttribute("ClassCharge")
	local bonus = num(player:GetAttribute("ClassBonus"))
	local value, pill, line, fill = "", if crew then "CREW" else "CLASS", c.TierName .. " CLASS", 1
	if planLeft > 0 or ownLeft > 0 then
		local plan = planLeft >= ownLeft
		local left = math.max(planLeft, ownLeft)
		value, pill = string.format("%ds", math.ceil(left)), "ON"
		line = string.format("%s: %s LEFT", if plan then "THE PLAN" else CLASS_WINDOW[c.Id] or "ACTIVE", value)
		fill = left / math.max(1, if plan then classes.Signature.PlanWindow else num(player:GetAttribute("ClassSpan")))
	elseif nextPlan > 0 and (crew or c.Id == "mastermind") then
		value = clock(nextPlan)
		line = "THE PLAN IN " .. value
		fill = 1 - nextPlan / math.max(1, num(player:GetAttribute("PlanPeriod")))
	elseif typeof(charge) == "number" then
		local said = player:GetAttribute("ClassChargeText") -- "x2 IN 3", "HOT DROP 2/4", "SAFE 40%", "READY: GRAB!"
		line = if typeof(said) == "string" and said ~= "" then said else string.format("%d%%", math.floor(charge * 100 + 0.5))
		value = if charge >= 1 then "GO!" else string.match(line, "%d+/%d+") or string.match(line, "%d+%%") or string.match(line, "^x%d+") or ""
		fill = charge
	elseif not crew then
		local perks = classes.PerksFor(c.Id)
		if (perks.ItemsPerTake or 0) > 0 or bonus > 0 then
			value = if bonus >= 1000 then string.format("+%dK", bonus // 1000) elseif bonus > 0 then string.format("+%d", bonus)
				else string.format("+%d%%", math.floor((perks.ItemsPerTake or 0) * 100 + 0.5)) -- (before the first bonus item: "+16%")
		elseif (perks.BagCapacity or 0) > 0 then
			value = string.format("+%d%%", math.floor(perks.BagCapacity * 100 + 0.5))
		end
	end
	return { Value = value, Pill = pill, Time = line, Sig = c.Id, Title = (if crew then "CREW: " else "") .. c.Name,
		Line = classes.Pitch[c.Id], Note = if bonus > 0 then string.format("+%d BONUS ITEMS SO FAR", bonus) else nil,
		PillColor = c.Color, Class = c, Fill = math.clamp(fill, 0, 1) }
end

-- the state of one buff now, or nil when it is off
local function state(spec: Spec): Now?
	local key = spec.Key
	if key == "Class" then -- (A, 2026-12-22)
		return classState()
	elseif key == "Boost" then
		local left = num(player:GetAttribute("BoostLeft"))
		if left <= 0 then
			return nil
		end
		return { Value = "2x", Pill = clock(left), Time = clock(left) .. " LEFT", Sig = "on" }
	elseif key == "Favorite" then
		local left = num(player:GetAttribute("FavBuffLeft"))
		if left <= 0 then
			return nil
		end
		local pct = math.floor(Retention.Favorite.TokenBonus * 100 + 0.5)
		return { Value = string.format("+%d%%", pct), Pill = clock(left), Time = clock(left) .. " LEFT",
			Line = string.format("+%d%% TOKENS, THANKS FOR THE FAVORITE!", pct), Sig = "on" }
	elseif key == "Rush" then
		local en = ReplicatedStorage:GetAttribute("RushEnd")
		if ReplicatedStorage:GetAttribute("RushLive") ~= true or typeof(en) ~= "number" then
			return nil
		end
		local left = en - workspace:GetServerTimeNow()
		if left <= 0 then
			return nil
		end
		local x = Retention.Weekend.GemMultiplier
		return { Value = string.format("%dx", x), Pill = clock(left), Time = clock(left) .. " LEFT",
			Line = string.format("%dX GEMS FROM EVERY HEIST", x), Sig = "on" }
	elseif key == "Crew" then
		local pct = math.floor(num(player:GetAttribute("FriendBonus")) * 100 + 0.5) -- (a share: 0.2 = +20%)
		if pct <= 0 then
			return nil
		end
		local n = math.max(1, num(player:GetAttribute("FriendCount")))
		return { Value = string.format("+%d%%", pct), Pill = "CREW", Time = "WHILE YOUR FRIENDS PLAY",
			Line = string.format("+%d%% TOKENS FOR EACH FRIEND IN YOUR CREW (%s)", math.floor(Retention.FriendBonus.PerFriend * 100 + 0.5),
				if n == 1 then "1 FRIEND" else string.format("%d FRIENDS", n)), Sig = tostring(pct) }
	elseif key == "GiftX2" then -- (A, 2026-12-15) the playtime gift's 2x tokens
		local left = num(player:GetAttribute("PGiftX2Left"))
		if left <= 0 then
			return nil
		end
		return { Value = "2x", Pill = clock(left), Time = clock(left) .. " LEFT", Sig = "on" }
	elseif key == "GiftGrab" or key == "GiftBag" then -- (A, 2026-12-15) the playtime gifts' grab and bag, until the heist ends
		local grab = key == "GiftGrab"
		local pct = math.floor(num(player:GetAttribute(if grab then "PGiftGrab" else "PGiftBag")) * 100 + 0.5)
		if pct <= 0 then
			return nil
		end
		return { Value = string.format("+%d%%", pct), Pill = "GIFT", Time = "UNTIL THIS HEIST ENDS",
			Line = string.format(if grab then "EVERY GRAB TAKES %d%% MORE" elseif (require(Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 then "YOUR CAPACITY IS %d%% BIGGER" else "YOUR BAG HOLDS %d%% MORE", pct), Sig = tostring(pct) } -- (B, 2026-12-18, RackV2)
	end
	local tk = QTIME_KIND[key]
	if tk then -- (A, 2026-12-13) a bonus quest's timed boost
		local m, left = num(player:GetAttribute("QBoost_" .. tk)), num(player:GetAttribute("QBoostLeft_" .. tk))
		if m <= 1 or left <= 0 then
			return nil
		end
		local tb = QuestConfig.TimedBoosts and QuestConfig.TimedBoosts[tk]
		local line = if tb then (if m == 2 then tb.Double else string.format(tb.More, math.floor((m - 1) * 100 + 0.5))) else nil
		return { Value = if m == math.floor(m) then string.format("%dx", m) else string.format("%.1fx", m), Pill = clock(left),
			Time = clock(left) .. " LEFT", Line = line, Sig = tostring(m) }
	end
	local qk = QUEST_KIND[key]
	if qk then
		local pct = questBoosts()[qk]
		if not pct or pct <= 0 then
			return nil
		end
		local name = questName[qk] or "BOOST"
		return { Value = string.format("+%d%%", pct), Pill = "QUEST", Time = "UNTIL THIS HEIST ENDS",
			Line = string.format("%s +%d%%", name, pct), Sig = tostring(pct) }
	end
	-- (A, 2026-12-13, record A-2026-12-13-token-pass-levels) TOKEN LEVELS: 2x TOKENS and HIGH ROLLER owners have level 5
	if key == "TokenLevels" then
		local lv = ShopPrice.TokenLevel(player)
		if lv <= 0 then
			return nil
		end
		local all = #ShopPrice.TokenLevelKeys
		local max = lv >= all
		local x = ShopPrice.TokenText(lv)
		return { Value = string.lower(x), Pill = if max then "MAX" else "LV " .. lv, Time = INF .. " GAME PASS", Sig = tostring(lv),
			Title = if max then "TOKEN LEVELS MAX" else string.format("TOKEN LEVEL %d OF %d", lv, all),
			Line = string.format("EVERY TOKEN YOU EARN X%s, FOREVER", string.sub(x, 1, -2)),
			Note = if max then nil else string.format("NEXT: LEVEL %d = %s IN THE SHOP", lv + 1, ShopPrice.TokenText(lv + 1)),
			PillColor = if max then GOLD else LIME }
	end
	-- a pass
	if not ShopPrice.HasPass(player, key) then
		return nil
	end
	if key == "InstantBurn" and ShopPrice.HasPass(player, "AutoSell") then
		return nil -- AUTO BURN burns at once too: one fire icon
	end
	return { Value = PASS_VALUE[key] or "", Pill = INF, Time = INF .. " GAME PASS", Sig = "on" }
end

------------------------------------------------------------------------------------------------------------------------
-- the tray and its cells

local tray = new("Frame", { Name = "PerkBadges", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16),
	Size = UDim2.fromOffset(0, 0) })
local fit = new("UIScale", { Name = "Fit" }, tray)

type Cell = { Spec: Spec, Button: ImageButton, Pop: UIScale, Art: ImageLabel, Value: TextLabel, Pill: TextLabel, Ring: Frame, On: boolean, Now: Now? }
local cells: { Cell } = {}
local byKey: { [string]: Cell } = {}
local folded: { Cell } = {} -- (B, 2026-12-19, mobile HUD) the buffs folded into the "+N" cell, and their keys (place)
local foldedKey: { [string]: boolean } = {}
local allOn: { Cell } = {} -- (B, 2026-12-20) every buff on now, shown or folded (a phone's "+N" list shows them all)
local phoneLook = false -- (B, 2026-12-19, phone UI) the cells' phone look is on (setPhoneLook)
local moreAlone = false -- (B, 2026-12-19, phone UI) the "+N" cell is the only one shown, with the first buff's icon (setMoreAlone)
local tightLook = false -- (B, 2026-12-20) the values sit 10 design px further in (place): on every phone since the 25-34 px icons

local PILL_STYLE: { [Kind]: { Stroke: Color3, Text: Color3, Size: number } } = {
	time = { Stroke = GOLD, Text = GOLD, Size = 18 },
	inf = { Stroke = WHITE, Text = WHITE, Size = 28 }, -- (the infinity sign comes from a fallback font: thin, so bigger)
	crew = { Stroke = LIME, Text = LIME, Size = 18 },
	quest = { Stroke = SKY, Text = SKY, Size = 18 },
	class = { Stroke = WHITE, Text = WHITE, Size = 18 }, -- (A, 2026-12-22; the class's colour: Now.PillColor)
}

local showTip: (key: string, source: string, seconds: number?) -> ()
local hideTip: (key: string?, source: string?) -> ()

-- (B, 2026-12-19, mobile HUD) the "+N" cell is built with the others (last), then taken out of the refreshed list below
local MORE_SPEC: Spec = { Key = "More", Art = "", Color = WHITE, Kind = "quest", Title = "MORE PERKS" }
table.insert(SPECS, MORE_SPEC)
for i, spec in SPECS do
	local b = new("ImageButton", { Name = spec.Key, LayoutOrder = i, BackgroundTransparency = 1, Image = "", AutoButtonColor = false,
		Selectable = true, Size = UDim2.fromOffset(CW, CH), Visible = false, ZIndex = 5 }, tray)
	-- (HeistHud draws by sibling order: the stage over the ring)
	local st = new("Frame", { Name = "Stage", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1), ZIndex = 5 }, b)
	local pop = new("UIScale", { Name = "Pop" }, st)
	local image = art(spec.Art)
	local x = (CW - ICON) / 2
	-- the icons carry their own thin outline: only the soft drop copy (the kit's sticker)
	new("ImageLabel", { Name = "Ink", BackgroundTransparency = 1, Image = image, ImageColor3 = BLACK, ImageTransparency = 0.55,
		ScaleType = Enum.ScaleType.Fit, Position = UDim2.fromOffset(x, 5), Size = UDim2.fromOffset(ICON, ICON), ZIndex = 5 }, st)
	local a = new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, Image = image, ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x + ICON / 2, ICON / 2), Size = UDim2.fromOffset(ICON, ICON), ZIndex = 6 }, st)
	-- the value over the icon's lower right corner
	local v = text(st, "Value", 32, spec.Color, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromOffset(CW + 6, 46),
		Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 8 })
	-- why: a small white badge top-left
	if spec.Src then
		-- (B, 2026-12-19, mobile HUD) on its own icon's corner (at -6 it reached into the gap, by the next icon's value)
		local s = new("Frame", { Name = "Why", BackgroundColor3 = WHITE, Position = UDim2.fromOffset(-1, -6), Size = UDim2.fromOffset(30, 30), ZIndex = 8 }, st)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, s)
		new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, s)
		new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, Image = art(spec.Src), ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(22, 22), ZIndex = 9 }, s)
	end
	-- the pill under it
	local ps = PILL_STYLE[spec.Kind]
	local plate = new("Frame", { Name = "Pill", BackgroundColor3 = PLATE, BackgroundTransparency = 0.1, Position = UDim2.fromOffset(2, ICON),
		Size = UDim2.fromOffset(CW - 4, PILL_H), ZIndex = 8 }, st)
	new("UICorner", { CornerRadius = UDim.new(0, PILL_H // 2) }, plate)
	new("UIStroke", { Thickness = 2.5, Color = ps.Stroke, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, plate)
	local pill = text(plate, "Text", ps.Size, ps.Text, { Size = UDim2.fromScale(1, 1), ZIndex = 9, TextScaled = true })
	new("UITextSizeConstraint", { MaxTextSize = ps.Size, MinTextSize = 10 }, pill) -- (a long clock, "23H 59M", shrinks to fit)
	new("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, pill)
	-- the hover / select ring
	-- (a UIStroke on a fully see-through frame draws nothing: a faint white plate carries it)
	local ring = new("Frame", { Name = "Ring", BackgroundColor3 = WHITE, BackgroundTransparency = 0.85, Position = UDim2.fromOffset(-4, -6), Size = UDim2.new(1, 8, 1, 10),
		Visible = false, ZIndex = 4 }, b)
	new("UICorner", { CornerRadius = UDim.new(0, 16) }, ring)
	new("UIStroke", { Thickness = 3, Color = WHITE, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, ring)
	local c: Cell = { Spec = spec, Button = b, Pop = pop, Art = a, Value = v, Pill = pill, Ring = ring, On = false, Now = nil }
	table.insert(cells, c)
	byKey[spec.Key] = c
	b.MouseEnter:Connect(function()
		if Device.input() ~= "touch" then
			showTip(spec.Key, "hover")
		end
	end)
	b.MouseLeave:Connect(function()
		hideTip(spec.Key, "hover")
	end)
	b.Activated:Connect(function()
		if Device.input() == "touch" then
			showTip(spec.Key, "tap", 4) -- (a second tap on the same icon closes it: showTip toggles taps)
		end
	end)
	b.SelectionGained:Connect(function()
		showTip(spec.Key, "select")
	end)
	b.SelectionLost:Connect(function()
		hideTip(spec.Key, "select")
	end)
end
-- (A, 2026-12-22) the class cell: a smaller crown on a tile of the class's colour (VIP's crown has no tile). The tile is lit
-- from the bottom up as far as the class's counter or window goes (paintClass); FloatAt: where ClassBadge's "+N" starts
-- (Feedback.float puts its right edge 10 px left of it)
local paintClass: (now: Now) -> () = function() end
do
	local cell = byKey.Class
	if cell then
		local st = cell.Button:FindFirstChild("Stage") :: Frame
		local ink = st:FindFirstChild("Ink") :: ImageLabel
		ink.Visible = false
		local tile = new("Frame", { Name = "Tile", BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(CW / 2, ICON / 2),
			Size = UDim2.fromOffset(ICON - 6, ICON - 6), ZIndex = 5 }, st)
		new("UICorner", { CornerRadius = UDim.new(0, 14) }, tile)
		new("UIStroke", { Thickness = 3, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, tile)
		local light = new("UIGradient", { Rotation = 90 }, tile)
		new("UIScale", { Name = "Small", Scale = 0.74 }, cell.Art)
		new("Frame", { Name = "FloatAt", BackgroundTransparency = 1, Position = UDim2.fromOffset(CW + 10, -26), Size = UDim2.fromOffset(1, 1) }, cell.Button)
		local painted = ""
		paintClass = function(now: Now)
			local c, level = now.Class, now.Fill or 1
			local sig = string.format("%s %d", c.Id, math.floor(level * 24 + 0.5))
			if sig == painted then
				return
			end
			painted = sig
			local keys = {}
			if c.Gradient and level > 0.98 then -- (the SECRET class: its own colours)
				for i, col in c.Gradient do
					table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#c.Gradient - 1), col))
				end
			else
				local lit: Color3 = if c.Gradient then c.Gradient[2] else c.Color
				local dark = lit:Lerp(BLACK, 0.62)
				local cut = math.clamp(1 - level, 0, 0.998)
				if cut > 0.01 then
					keys = { ColorSequenceKeypoint.new(0, dark), ColorSequenceKeypoint.new(cut, dark), ColorSequenceKeypoint.new(cut + 0.001, lit),
						ColorSequenceKeypoint.new(1, lit) }
				else
					keys = { ColorSequenceKeypoint.new(0, lit), ColorSequenceKeypoint.new(1, lit:Lerp(BLACK, 0.2)) }
				end
			end
			light.Color = ColorSequence.new(keys)
			light.Rotation = if c.Gradient and level > 0.98 then 45 else 90
		end
	end
end
-- (B, 2026-12-19, mobile HUD) the "+N" cell: out of the refreshed list (place shows it), its count on a round plate
local moreCell = table.remove(cells) :: Cell
do
	local st = moreCell.Button:FindFirstChild("Stage") :: Frame
	local disc = new("Frame", { Name = "Disc", BackgroundColor3 = PLATE, BackgroundTransparency = 0.1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(CW / 2, ICON / 2), Size = UDim2.fromOffset(ICON - 8, ICON - 8), ZIndex = 6 }, st)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, disc)
	new("UIStroke", { Thickness = 3, Color = SKY, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, disc)
	moreCell.Value.AnchorPoint = Vector2.new(0.5, 0.5)
	moreCell.Value.Position = UDim2.fromOffset(CW / 2, ICON / 2)
	moreCell.Pill.Text = "MORE"
end
-- (B, 2026-12-19, phone UI) a phone's cells: the icon alone in a 64 x 64 button (the time pill would draw under 11 px on
-- the screen at this size: the tap's tooltip has the time), the stage still 72 wide so the art keeps its place; elsewhere
-- the 72 x 88 cell with its pill, as before
local moreStage = moreCell.Button:FindFirstChild("Stage") :: Frame
local moreInk = moreStage:FindFirstChild("Ink") :: ImageLabel
local moreDisc = moreStage:FindFirstChild("Disc") :: Frame
local function setPhoneLook(on: boolean)
	phoneLook = on
	local all = table.clone(cells)
	table.insert(all, moreCell)
	for _, c in all do
		c.Button.Size = if on then UDim2.fromOffset(ICON, ICON) else UDim2.fromOffset(CW, CH)
		local st = c.Button:FindFirstChild("Stage") :: Frame
		st.Size = if on then UDim2.new(1, CW - ICON, 1, 0) else UDim2.fromScale(1, 1)
		local plate = c.Pill.Parent :: Frame
		plate.Visible = not on
		if not on then
			c.Button.Active = true
			c.Value.Visible = true
			if c ~= moreCell and #c.Value.Text >= 4 then
				c.Value.TextSize = 25 -- (B, 2026-12-20) off a phone, a 4-character value back at 25
			end
		end
	end
end
-- (B, 2026-12-19, phone UI) the "+N" cell alone (a phone with room for one icon): the first folded buff's icon, "+N" for
-- the others at its corner like a value; else the count on its round plate
local function setMoreAlone(on: boolean, image: string)
	moreAlone = on
	moreCell.Art.Image = image
	moreInk.Image = image
	moreDisc.Visible = not on
	moreCell.Value.AnchorPoint = if on then Vector2.new(1, 0.5) else Vector2.new(0.5, 0.5)
	moreCell.Value.Position = if on then UDim2.fromOffset(if tightLook then CW - 4 else CW + 6, 46) else UDim2.fromOffset(CW / 2, ICON / 2)
end
tray.Parent = hud

------------------------------------------------------------------------------------------------------------------------
-- the tooltip (inside HeistHud too, so it hides with the HUD)

local tip = new("Frame", { Name = "BuffTip", BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0, 1), Size = UDim2.fromOffset(TIP_W, 0),
	AutomaticSize = Enum.AutomaticSize.Y, Visible = false, ZIndex = 20 })
new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromHex("3D1670"), Color3.fromHex("260A42")) }, tip)
new("UICorner", { CornerRadius = UDim.new(0, 16) }, tip)
new("UIStroke", { Thickness = 4, Color = BLACK, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, tip)
new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14), PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12) }, tip)
new("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, tip)
local tipFit = new("UIScale", { Name = "Fit" }, tip)
local head = new("Frame", { Name = "Head", BackgroundTransparency = 1, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 34), ZIndex = 21 }, tip)
local tipArt = new("ImageLabel", { Name = "Art", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromOffset(34, 34), ZIndex = 21 }, head)
local tipTitle = text(head, "Title", 25, GOLD, { Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -44, 1, 0), TextXAlignment = Enum.TextXAlignment.Left,
	TextScaled = false, ZIndex = 22 })
local tipLine = text(tip, "Line", 20, WHITE, { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 22 })
new("Frame", { Name = "Rule", LayoutOrder = 3, BackgroundColor3 = BLACK, BackgroundTransparency = 0.5, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 3), ZIndex = 21 }, tip)
local timeRow = new("Frame", { Name = "Time", BackgroundTransparency = 1, LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 26), ZIndex = 21 }, tip)
local tipClock = new("ImageLabel", { Name = "Clock", BackgroundTransparency = 1, Image = art("clock"), ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromOffset(26, 26), ZIndex = 21 }, timeRow)
local tipTime = text(timeRow, "Text", 21, LIME, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 22 })
local tipNote = text(tip, "Note", 16, LAVENDER, { LayoutOrder = 5, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 22 })
tip.Parent = hud

local tipKey: string? = nil
local tipSource: string? = nil
local tipUntil = 0
local tipTween: Tween? = nil

local function reduced(): boolean
	return Feedback.reduced() == true
end

local function tipScale(): number
	return math.max(fit.Scale, TIP_MIN)
end

local function fillTip()
	local c = tipKey and byKey[tipKey]
	-- (B, 2026-12-19, mobile HUD) the "+N" cell: the buffs folded into it, one a line (a quest, crew or gift buff says what
	-- it gives), the passes together on the last line; no time row
	if c and c == moreCell then
		-- (B, 2026-12-20; user: "+ che se viene cliccato si mostra tutti i gamepass") a phone lists every buff, the shown ones too
		local listed = if phoneLook then allOn else folded
		local first = listed[1]
		tipArt.Image = if first then art(first.Spec.Art) else ""
		tipTitle.Text = string.format(if phoneLook or moreAlone then "%d PERKS" else "%d MORE PERKS", #listed) -- (B, 2026-12-19, phone UI: alone, it lists them all)
		local lines: { string } = {}
		local passes: { string } = {}
		for _, f in listed do
			local fnow = f.Now
			if fnow then
				local name = fnow.Title or f.Spec.Title
				if f.Spec.Kind == "inf" then
					table.insert(passes, name)
				else
					if (f.Spec.Kind == "quest" or f.Spec.Kind == "crew") and fnow.Line then
						name = fnow.Line :: string
					end
					table.insert(lines, name .. "  " .. fnow.Pill)
				end
			end
		end
		if #passes > 0 then
			table.insert(lines, table.concat(passes, ", ") .. "  " .. INF)
		end
		tipLine.Text = table.concat(lines, "\n")
		timeRow.Visible = false
		tipNote.Visible = false
		return
	end
	timeRow.Visible = true
	local now = c and c.Now
	if not c or not now then
		return
	end
	local spec = c.Spec
	tipArt.Image = art(spec.Art)
	tipTitle.Text = now.Title or spec.Title -- (A, 2026-12-13: TOKEN LEVELS says its level)
	local line = now.Line or spec.Line
	if spec.Kind == "inf" and not now.Line then
		line = passLine(spec.Key, spec.Title)
	end
	tipLine.Text = line or ""
	local inf = spec.Kind == "inf"
	tipClock.Visible = spec.Kind == "time"
	tipTime.Position = UDim2.fromOffset(if spec.Kind == "time" then 34 else 0, 0)
	tipTime.Size = UDim2.new(1, if spec.Kind == "time" then -34 else 0, 1, 0)
	tipTime.Text = now.Time
	tipTime.TextColor3 = if inf then WHITE elseif spec.Kind == "crew" then LIME elseif spec.Kind == "quest" then SKY else LIME
	tipNote.Text = now.Note or spec.Note or ""
	tipNote.Visible = (now.Note or spec.Note) ~= nil
	tipNote.TextColor3 = if now.Note then LIME else LAVENDER -- (A, 2026-12-13: TOKEN LEVELS' next level)
end

local placeTip: () -> () = function() end

function showTip(key: string, source: string, seconds: number?)
	-- (B, 2026-12-19, mobile HUD) a folded buff shows through the "+N" cell, whose list stays a little longer; one that
	-- just started only pops that cell (no list over the view)
	if foldedKey[key] then
		if source == "auto" then
			if not reduced() then
				Feedback.pop(moreCell.Pop, 0.3)
			end
			return
		end
		key = "More"
	end
	if key == "More" and seconds then
		seconds = math.max(seconds, 6)
	end
	local c = byKey[key]
	if not c or not c.On then
		return
	end
	if source == "tap" and tipKey == key and tipSource == "tap" then
		hideTip(key, "tap")
		return
	end
	-- an automatic tooltip never replaces one the player asked for
	if source == "auto" and tipKey ~= nil and tipSource ~= "auto" then
		return
	end
	local was = tipKey
	if was and byKey[was] then
		byKey[was].Ring.Visible = false
		byKey[was].Art.Size = UDim2.fromOffset(ICON, ICON)
	end
	tipKey, tipSource = key, source
	tipUntil = if seconds then os.clock() + seconds else math.huge
	c.Ring.Visible = source ~= "auto"
	c.Art.Size = UDim2.fromOffset(ICON * 1.08, ICON * 1.08)
	fillTip()
	tip.Visible = true
	placeTip()
	if was == nil and not reduced() then
		if tipTween then
			tipTween:Cancel()
		end
		local tk = tipScale()
		tipFit.Scale = tk * 0.9
		tipTween = TweenService:Create(tipFit, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = tk })
		;(tipTween :: Tween):Play()
	end
end

function hideTip(key: string?, source: string?)
	if tipKey == nil or (key and tipKey ~= key) or (source and tipSource ~= source) then
		return
	end
	local c = byKey[tipKey :: string]
	if c then
		c.Ring.Visible = false
		c.Art.Size = UDim2.fromOffset(ICON, ICON)
	end
	tipKey, tipSource = nil, nil
	tip.Visible = false
end

------------------------------------------------------------------------------------------------------------------------
-- layout (HeistHud's own coordinates; it uses DeviceSafeInsets)

local order: { Cell } = {}

-- (B, 2026-12-19, phone UI) the hotbar's real box in this gui's space (left, top, right), or nil when no slot shows: the
-- tool slot (HeistHud.ToolSlot) and the slots WeaponController lays beside it (WH_WeaponHud.WeaponSlot, WH_PiggyPop.Slot,
-- WH_MaxTool.Slot); all are IgnoreGuiInset + DeviceSafeInsets guis like this one, compared through AbsolutePosition
-- (B, 2026-12-19, phone UI) + WH_RobuxSlot.Slot: a phone's 44 px R$ slot (WeaponController; attribute HotbarSlot), which
-- stands for the PIGGY and MAX slots there
local HOTBAR = { { "HeistHud", "ToolSlot" }, { "WH_WeaponHud", "WeaponSlot" }, { "WH_PiggyPop", "Slot" }, { "WH_MaxTool", "Slot" }, { "WH_RobuxSlot", "Slot" } }
local function hotbarBox(): (number?, number?, number?)
	local origin = hud.AbsolutePosition
	local l, t, r = math.huge, math.huge, -math.huge
	for _, path in HOTBAR do
		local g = playerGui:FindFirstChild(path[1])
		local s = g and g:FindFirstChild(path[2])
		if g and g:IsA("ScreenGui") and g.Enabled and s and s:IsA("GuiObject") and s.Visible and s.AbsoluteSize.X > 0 then
			local p = s.AbsolutePosition - origin
			l, t, r = math.min(l, p.X), math.min(t, p.Y), math.max(r, p.X + s.AbsoluteSize.X)
		end
	end
	if r < l then
		return nil, nil, nil
	end
	return l, t, r
end

local function place()
	if phoneHud.covered(hud) then
		return -- (A, 2026-12-22) under an open window the slots are hidden: the tray keeps the place it had beside them
	end
	local touch = Device.input() == "touch"
	local phone = touch and Device.compact() -- (B, 2026-12-19, phone UI)
	-- (B, 2026-12-19, phone icons) a phone's hotbar is drawn at HeistHud's HotbarScale (HUD: 0.8 of the HUD's scale); elsewhere
	-- (no attribute) the HUD's scale, as before
	local hs = hud:GetAttribute("HotbarScale")
	local hk = if phone and typeof(hs) == "number" and hs > 0 then hs else Device.hudScale() -- (the hotbar's scale)
	local k = if touch then math.max(hk, TOUCH_MIN / CW) else hk
	local gap = if touch then GAP_TOUCH else GAP
	if phone ~= phoneLook then
		setPhoneLook(phone)
	end
	if fit.Scale ~= k and not phone then -- (B, 2026-12-19, phone UI: a phone's scale is set below)
		fit.Scale = k
	end
	local margin = if Device.compact() then 12 else 16
	local size = hud.AbsoluteSize
	local n = #order
	local cols = COLS
	local right = size.X - margin
	local bottom = margin
	local cap = n -- (B, 2026-12-19, mobile HUD) the cells that fit; past it the rest folds into the "+N" cell
	local alone = false -- (B, 2026-12-19, phone UI) a phone with room for one icon: the "+N" cell alone
	local tight = false -- (B, 2026-12-20) the tight look (values further in): on every phone now
	local rowGap: number? = nil -- (A, 2026-12-22) between two rows, design px (nil: gap)
	if touch then
		-- left of Roblox's jump button and of the big FIRE / VACUUM button that WH_TouchPad puts beside it (its room is kept
		-- even while it is hidden, so the tray does not jump when the weapon comes out)
		local origin = hud.AbsolutePosition
		local touchGui = playerGui:FindFirstChild("TouchGui")
		local jump = touchGui and touchGui:FindFirstChild("JumpButton", true)
		local jumpLeft: number, js: number = 0, 0
		if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
			jumpLeft, js = jump.AbsolutePosition.X - origin.X, jump.AbsoluteSize.X
		else
			local small = math.min(size.X, size.Y) <= 500
			js = if small then 70 else 120
			jumpLeft = size.X - (if small then 95 else 170)
		end
		local du = math.clamp(js * 1.25, 84, 150) -- DeviceControls' FIRE / VACUUM size
		right = math.min(size.X - margin, jumpLeft - 12 - du - 10)
		-- (B, 2026-12-19, phone UI) the hotbar's real right end and top (WeaponController: 1-4 slots of 104 px, 16 apart,
		-- centred, 16 px up; the PIGGY and MAX slots widen it), or the old 3-slot guess when none shows; the tray never goes
		-- above 62% of the screen, nor into its central half while it is in its middle half across
		local _, hbTop, hbRight = hotbarBox()
		local hotbarRight = hbRight or (size.X / 2 + 172 * hk)
		local hotbarTop = hbTop or (size.Y - 16 - 104 * hk)
		local floorY = if hotbarRight + 8 < size.X * 0.75 then size.Y * 0.75 else size.Y * 0.62
		if phone then
			-- (B, 2026-12-19, phone UI; user: "quei robi dei boost comunque mettili in basso non in mezzo allo schermo") ONE
			-- row on the bottom edge, on the hotbar's baseline (16 px up), from the hotbar's real right end + 8 to the FIRE /
			-- VACUUM button: 40-44 px icons 10 px apart, as many as fit; the rest folds into the "+N" cell, alone (with the
			-- first buff's icon) when two do not fit, nothing when not even one does (the old blocks beside and over the
			-- hotbar climbed into the view: gone on a phone)
			-- (B, 2026-12-20, record B-2026-12-20-quest-open-buff-small) now 25-34 px icons 4 px apart, from the hotbar + 5 to 4 px
			-- before the FIRE / VACUUM button, at most PHONE_MAX_CELLS; the last cell shown carries "+N" when more are on
			right += 6 -- (B, 2026-12-20, later) 4 px before the FIRE / VACUUM button (was 10)
			local room = right - (hotbarRight + 5) -- (B, 2026-12-20, later) 5 px after the hotbar (was 8)
			local fits = math.max(0, math.floor((room + GAP_PHONE) / (CELL_MIN + GAP_PHONE)))
			fits = math.min(fits, PHONE_MAX_CELLS) -- (B, 2026-12-20) four at most
			local sized = math.min(fits, math.max(n, 1)) -- (B, 2026-12-20) sized for the cells drawn: one or two buffs keep 34 px
			local px = if sized > 0 then math.clamp((room - (sized - 1) * GAP_PHONE) / sized, CELL_MIN, CELL_MAX) else CELL_MAX
			local gapPx = GAP_PHONE
			-- (B, 2026-12-20; user: show two, not one) two or more buffs and room for one at the normal size: two smaller ones
			if fits < 2 and n >= 2 then
				local px2 = math.min(CELL_MAX, (room - GAP_TIGHT) / 2)
				if px2 >= CELL_TIGHT then
					fits, px, gapPx = 2, px2, GAP_TIGHT
				end
			end
			tight = true -- (B, 2026-12-20) every phone gap is 4-5 px now: the values always sit in, clear of the next icon
			bottom = 16
			if size.Y - bottom - px < floorY then
				fits = 0
			end
			-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout) the new phone HUD: where the row holds fewer icons than there
			-- are (all four slots shown on a small phone), two over two instead
			local block = false
			if fits < math.min(n, PHONE_MAX_CELLS) and n >= 3
				and (require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any).On then
				local px2 = math.min(30, (room - GAP_PHONE) / 2, (size.Y - bottom - floorY - 7) / 2)
				if px2 >= CELL_TIGHT then
					block, fits, px, gapPx = true, PHONE_MAX_CELLS, px2, GAP_PHONE
				end
			end
			k = px / ICON
			gap = gapPx / k
			if fit.Scale ~= k then
				fit.Scale = k
			end
			cols = math.max(1, fits)
			cap = fits
			-- (B, 2026-12-20) with room for two and more buffs, the second is the "+N" cell wearing the next buff's icon;
			-- (B, 2026-12-20, later) with room for any number, the last is ("+N" at its corner, the tap lists them all)
			alone = fits >= 1 and n > fits
			if block then -- (A, 2026-12-22)
				cols = 2
				rowGap = 7 / k
			end
		else
			-- (B, 2026-12-19, phone UI) a tablet: one or two rows at the bottom beside the hotbar's real right end, else one
			-- row over its right half, below the central half (the old blocks climbed to 30% of the screen)
			local cellW, cellH = (CW + gap) * k, (CH + gap) * k
			local besideCols = math.min(COLS, math.floor((right - hotbarRight - 8 + gap * k) / cellW))
			local besideRows = math.clamp(math.floor((size.Y - margin - floorY + gap * k) / cellH), 0, 2)
			if besideCols >= 1 and besideRows >= 1 then
				cols = besideCols
				cap = besideCols * besideRows
			else
				bottom = size.Y - hotbarTop + 8
				cols = math.clamp(math.floor((right - size.X / 2 + gap * k) / cellW), 1, COLS)
				cap = cols * math.clamp(math.floor((hotbarTop - 8 - size.Y * 0.75 + gap * k) / cellH), 0, 1)
			end
		end
	end
	-- (B, 2026-12-19, mobile HUD) the cells laid out: every buff, or the first cap - 1 and the "+N" cell
	table.clear(folded)
	table.clear(foldedKey)
	local list = order
	if n > cap then
		list = table.move(order, 1, cap - 1, 1, {})
		for i = math.max(cap, 1), n do -- (B, 2026-12-19, phone UI: cap 0 = no room at all, everything folds and hides)
			table.insert(folded, order[i])
			foldedKey[order[i].Spec.Key] = true
		end
		if cap >= 1 then
			table.insert(list, moreCell)
		end
	end
	for _, c in order do
		c.Button.Visible = not foldedKey[c.Spec.Key]
	end
	table.clear(allOn) -- (B, 2026-12-20)
	for _, c in order do
		table.insert(allOn, c)
	end
	moreCell.On = #folded > 0 and cap >= 1
	moreCell.Button.Visible = moreCell.On
	-- (B, 2026-12-19, phone UI) alone, the "+N" cell wears the first buff's icon and counts the others
	local wantAlone = alone and moreCell.On
	local firstArt = if wantAlone and folded[1] then art(folded[1].Spec.Art) else ""
	if wantAlone ~= moreAlone or moreCell.Art.Image ~= firstArt then
		setMoreAlone(wantAlone, firstArt)
	end
	if moreCell.On then
		moreCell.Value.Text = "+" .. (if moreAlone then #folded - 1 else #folded)
	end
	if tipKey and foldedKey[tipKey :: string] then
		hideTip() -- (its icon just folded)
	end
	n = #list
	cols = math.max(1, math.min(cols, n))
	local rows = math.max(1, math.ceil(n / cols))
	local cw, ch = if phoneLook then ICON else CW, if phoneLook then ICON else CH -- (B, 2026-12-19, phone UI: icon-only cells)
	local rg = rowGap or gap -- (A, 2026-12-22)
	local w, h = cols * cw + (cols - 1) * gap, rows * ch + (rows - 1) * rg
	tray.Size = UDim2.fromOffset(if n > 0 then w else 0, if n > 0 then h else 0)
	tray.Position = if touch then UDim2.new(0, math.floor(right + 0.5), 1, -math.floor(bottom + 0.5)) else UDim2.new(1, -margin, 1, -margin)
	for i, c in list do
		local col, row = (i - 1) % cols, (i - 1) // cols
		c.Button.Position = UDim2.fromOffset(w - (col + 1) * cw - col * gap, h - (row + 1) * ch - row * rg)
	end
	if phoneLook then
		-- (B, 2026-12-19, phone UI) only the icons shown take taps (the tray itself is a plain frame); a value that would
		-- draw under 11 px on the screen goes, the icon stays
		for _, c in cells do
			c.Button.Active = c.Button.Visible
			local ts = if #c.Value.Text >= 4 then VALUE_LONG_PHONE else 32 -- (B, 2026-12-20) a 4-character value a bit bigger on a phone
			if c.Value.TextSize ~= ts then
				c.Value.TextSize = ts
			end
			c.Value.Visible = c.Value.TextSize * k >= 11
		end
		moreCell.Button.Active = moreCell.Button.Visible
	end
	-- (B, 2026-12-20) the tight look: a value (and the alone "+N") 10 design px further in, so it does not reach into the
	-- 3-4 px gap and touch the next icon (every phone now)
	if tight ~= tightLook then
		tightLook = tight
		local vx = if tight then CW - 4 else CW + 6
		for _, c in cells do
			c.Value.Position = UDim2.fromOffset(vx, 46)
		end
		if moreAlone then
			moreCell.Value.Position = UDim2.fromOffset(vx, 46)
		end
	end
	-- (B, 2026-12-20) an open "+N" list follows the buffs as soon as they change (it lists allOn, refreshed above)
	if tip.Visible and tipKey == "More" then
		fillTip()
	end
	placeTip()
end

function placeTip()
	if not tip.Visible or tipKey == nil then
		return
	end
	local c = byKey[tipKey :: string]
	if not c or not c.On then
		return
	end
	local tk = tipScale()
	if tipFit.Scale ~= tk and not (tipTween and tipTween.PlaybackState == Enum.PlaybackState.Playing) then
		tipFit.Scale = tk
	end
	local origin = hud.AbsolutePosition
	local size = hud.AbsoluteSize
	local tw = TIP_W * tk
	local th = tip.AbsoluteSize.Y
	local tp = tray.AbsolutePosition - origin
	local ts = tray.AbsoluteSize
	-- (on touch no further right than the tray: the FIRE button is there)
	local maxRight = math.min(size.X - 12, if Device.input() == "touch" then tp.X + ts.X else size.X - 12)
	local cx = c.Button.AbsolutePosition.X - origin.X + c.Button.AbsoluteSize.X / 2
	local top = tp.Y - 10
	-- (B, 2026-12-19, mobile HUD) above the tray only when it stays clear of the quest strip (WH_Quests draws over this gui:
	-- on a phone the tooltip's head was hidden under it)
	local x0 = math.clamp(cx - tw / 2, 12, math.max(12, maxRight - tw))
	if phoneLook then
		-- (B, 2026-12-19, phone UI) it opens on a tap only, always above the bottom row: left of the FIRE button (maxRight),
		-- its bottom clear of the hotbar's top and its price tags where it reaches over it, kept on the screen. (On a phone
		-- 360 px high it cannot clear the central box: a few seconds, asked for.)
		local low = tp.Y - 8
		local hbLeft, hbTop, hbRight = hotbarBox()
		if hbLeft and hbTop and hbRight and x0 < hbRight and x0 + tw > hbLeft then
			low = math.min(low, hbTop - 14)
		end
		tip.AnchorPoint = Vector2.new(0, 1)
		tip.Position = UDim2.fromOffset(math.floor(x0 + 0.5), math.floor(math.max(low, th + 8) + 0.5))
		return
	end
	local clear = true
	local qs = playerGui:FindFirstChild("WH_Quests")
	local qr = if qs and qs:IsA("ScreenGui") and qs.Enabled then qs:FindFirstChild("Root") else nil
	if qr and qr:IsA("GuiObject") and qr.Visible then
		local qp, qz = qr.AbsolutePosition - origin, qr.AbsoluteSize
		clear = top - th >= qp.Y + qz.Y + 6 or x0 >= qp.X + qz.X or x0 + tw <= qp.X
	end
	if top - th >= 8 and clear then
		-- above the whole tray, centred on the icon, kept on the screen
		tip.AnchorPoint = Vector2.new(0, 1)
		tip.Position = UDim2.fromOffset(math.floor(x0 + 0.5), math.floor(top + 0.5))
	else
		-- no room above (a short screen with many rows): left of the tray, level with its bottom, kept on the screen
		tip.AnchorPoint = Vector2.new(1, 1)
		local x = math.max(tw + 12, tp.X - 10)
		local low = tp.Y + ts.Y
		if Device.input() == "touch" then
			-- (B, 2026-12-19, mobile HUD) on touch its bottom stays over the hotbar and its price tags (it covered them)
			local hs = hud:GetAttribute("HotbarScale") -- (B, 2026-12-19, phone icons: the hotbar's scale, nil off a phone)
			low = math.min(low, size.Y - 16 - 104 * (if typeof(hs) == "number" and hs > 0 then hs else Device.hudScale()) - 14)
		end
		local y = math.clamp(low, th + 8, math.max(th + 8, size.Y - 8))
		tip.Position = UDim2.fromOffset(math.floor(x + 0.5), math.floor(y + 0.5))
	end
end

------------------------------------------------------------------------------------------------------------------------
-- refresh

local liveSince = math.huge
local wasLive = false

-- a hover tooltip whose icon is no longer under the cursor (MouseLeave does not come when the HUD hides under it). Only
-- where the cursor is counts: the free mouse (V) is a Modal button, MouseBehavior still reads LockCenter; a locked
-- mouse sits at the centre.
local function hoverGone(c: Cell): boolean
	if not hud.Enabled then
		return true
	end
	local m = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
	local p, sz = c.Button.AbsolutePosition, c.Button.AbsoluteSize
	return m.X < p.X - 8 or m.X > p.X + sz.X + 8 or m.Y < p.Y - 8 or m.Y > p.Y + sz.Y + 8
end

-- a buff that just started, or a crew / quest bonus that just went up
local function grew(c: Cell, now: Now): boolean
	local prev = c.Now
	if prev == nil then
		return true
	end
	local a, b = tonumber(prev.Sig), tonumber(now.Sig)
	return a ~= nil and b ~= nil and b > a
end

-- (B, 2026-12-19, phone UI) a buff gained mid-heist on a phone: its icon (or the "+N" cell it folded into) pulses for about
-- 1 s, no tooltip by itself (the tip opens on a tap); with reduced motion its ring shows for that second instead
local function pulse(c: Cell)
	if reduced() then
		c.Ring.Visible = true
		task.delay(1, function()
			if tipKey ~= c.Spec.Key then
				c.Ring.Visible = false
			end
		end)
		return
	end
	c.Pop.Scale = 1
	TweenService:Create(c.Pop, TweenInfo.new(0.25, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, 1, true), { Scale = 1.2 }):Play()
end

local function refresh()
	local live = player:GetAttribute("InGame") == true and player:GetAttribute("Eliminated") ~= true
	if live and not wasLive then
		liveSince = os.clock()
	end
	wasLive = live
	local changed = false
	local fresh: string? = nil
	local newOrder: { Cell } = {}
	for _, c in cells do
		local now = if live then state(c.Spec) else nil
		local on = now ~= nil
		if on ~= c.On then
			changed = true
			c.On = on
			c.Button.Visible = on
			if on then
				c.Pop.Scale = 1
				if not reduced() then
					Feedback.pop(c.Pop, 0.3)
				end
			end
		end
		-- a buff gained (or grown) mid-heist: its tooltip for 3 s
		if now and os.clock() - liveSince > 5 and grew(c, now) then
			fresh = c.Spec.Key
		end
		c.Now = now
		if now then
			table.insert(newOrder, c)
			if c.Value.Text ~= now.Value then
				c.Value.Text = now.Value
				c.Value.TextSize = if #now.Value >= 4 then (if phoneLook then VALUE_LONG_PHONE else 25) else 32 -- (B, 2026-12-20: phone 29)
			end
			if c.Pill.Text ~= now.Pill then
				c.Pill.Text = now.Pill
			end
			if now.Class then -- (A, 2026-12-22)
				paintClass(now)
			end
			-- (A, 2026-12-13) a buff's own pill colour (TOKEN LEVELS: green LV n, gold MAX)
			local ps = PILL_STYLE[c.Spec.Kind]
			local pc = now.PillColor or ps.Text
			if c.Pill.TextColor3 ~= pc then
				c.Pill.TextColor3 = pc
				local rim = c.Pill.Parent and c.Pill.Parent:FindFirstChildOfClass("UIStroke")
				if rim then
					rim.Color = now.PillColor or ps.Stroke
				end
			end
		end
	end
	order = newOrder
	if tipKey then
		local c = byKey[tipKey :: string]
		if not c or not c.On or os.clock() > tipUntil or (tipSource == "hover" and hoverGone(c)) then
			hideTip()
		else
			fillTip()
		end
	end
	if changed then
		place()
	end
	if fresh then
		if Device.input() == "touch" and Device.compact() then
			-- (B, 2026-12-19, phone UI) on a phone no tooltip by itself: the icon (or its "+N" cell) pulses; a tap opens it
			local c = if foldedKey[fresh] then moreCell else byKey[fresh]
			if c and c.On and c.Button.Visible then
				pulse(c)
			end
		else
			showTip(fresh, "auto", 3)
		end
	end
end

player.AttributeChanged:Connect(function(name: string)
	if name == "BoostLeft" or name == "FavBuffLeft" or name == "FriendBonus" or name == "FriendCount" or name == "QuestBoosts" or string.sub(name, 1, 6) == "QBoost"
		or name == "PGiftX2Left" or name == "PGiftGrab" or name == "PGiftBag"
		or name == "InGame" or name == "Eliminated" or string.sub(name, 1, 5) == "Pass_"
		or (classes ~= nil and (string.sub(name, 1, 5) == "Class" or string.sub(name, 1, 4) == "Plan")) then -- (A, 2026-12-22)
		refresh()
	end
end)
for _, a in { "DevPasses", "RushLive", "RushEnd" } do
	ReplicatedStorage:GetAttributeChangedSignal(a):Connect(refresh)
end
Device.Changed:Connect(function()
	place()
end)
hud:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
tip:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeTip)
refresh()
place()
task.spawn(function()
	while true do
		task.wait(0.5)
		-- (protected: one bad tick must not stop the clocks for the session)
		local ok, err = pcall(function()
			refresh()
			place() -- (the touch buttons move with the screen and the jump button's size)
		end)
		if not ok then
			warn("[PerkBadges]", err)
		end
	end
end)
