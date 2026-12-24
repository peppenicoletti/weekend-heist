--!strict
-- Feedback (Agent A, 2026-11-21): shared client cues so every action reads with the sound off AND with it on
-- (user: "hunt down every single one that without audio wouldn't be very clear what's happening and add visual and
-- audio queues"). Client only.
--   Feedback.pitch()                 a fresh random pitch in 0.92-1.08 for every gameplay sound play (user 2026-11-21:
--                                    "never make the same action boring")
--   Feedback.play(name[, opts])      a named 2D cue from CUES (pooled; SFX group; random pitch)
--   Feedback.playId(id, vol[, speed][, start][, cut])  any sound id, same pool and pitch rule
--   Feedback.refuse()                the "nope" cue (buzz + dull knock)
--   Feedback.reduced()               the player's "Reduce effects" (attribute ReduceEffects) or the OS reduced motion
--   Feedback.shake(gui[, px])        a short side shake (skipped on reduced motion)
--   Feedback.flash(gui, colour[, t]) text (or background) tint that eases back
--   Feedback.pop(scale[, amount])    a Back-eased UIScale pop (skipped on reduced motion)
--   Feedback.float(from, text, colour[, dir])  a "+N" / "-N" that drifts from a GuiObject and fades
--   Feedback.tag(text, colour[, sound])  a short word under the crosshair ("NO CASH", "BAG FULL"), the dot flashing
--   Feedback.notice(text, kind)      a local notice on the HUD band (kind "good" | "bad" | "info"), same look as the
--                                    server's LoopState.Notify; the HUD listens on Feedback.Noticed
-- Every sound here is Roblox-licensed audio already used in this place (Pro Sound Effects via the Creator Store) or the
-- user's own uploads (ReplicatedStorage.Assets.Sounds).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local GuiService = game:GetService("GuiService")
local ContentProvider = game:GetService("ContentProvider")

local Feedback = {}

local player = Players.LocalPlayer
local PSE = "Pro Sound Effects (Creator Store, Roblox-licensed): "

export type Cue = {
	Id: string,
	Volume: number,
	Speed: number?,
	Start: number?,
	Cut: number?,
	Gap: number?,
	Group: string?, -- "UI" / "Ambience" (SoundGroups under SoundService.SFX) or "Music"; default SFX
	Fixed: boolean?, -- no random pitch (music stingers and signature cues)
	With: { string }?, -- other cues played at the same moment (layers)
	Source: string,
}

local CHING = "rbxassetid://131274456707506" -- the user's CoinChing (ReplicatedStorage.Assets.Sounds)
local CASCADE = "rbxassetid://95449607399192" -- the user's CoinCascade
local GLASS = "rbxassetid://9116682514" -- Metal Impacts 7 (SFX): a glassy ring, starts 0.34 s in (measured)

-- UI cue family (short, dry; positive higher, negative lower)
local CUES: { [string]: Cue } = {
	Click = { Id = "rbxassetid://9112955977", Volume = 0.32, Speed = 1.1, Gap = 0.04, Group = "UI", Source = PSE .. "the menu click (MenuPanels)" },
	Open = { Id = "rbxassetid://9119717529", Volume = 0.34, Speed = 1.12, Gap = 0.08, Group = "UI", Source = PSE .. "Switch Click On Or Off Toggle Button 1 (SFX)" },
	Close = { Id = "rbxassetid://9119717523", Volume = 0.3, Speed = 0.92, Gap = 0.08, Group = "UI", Source = PSE .. "Switch Click On Or Off Toggle Button 2 (SFX)" },
	-- "nope": a short cut of a fuzzy buzzer over a dull knock (the alarm buzzer of the intro, cut to its first 0.2 s)
	Refuse = { Id = "rbxassetid://9113085764", Volume = 0.26, Speed = 1.0, Start = 0.03, Cut = 0.2, Gap = 0.12, Source = PSE .. "Alarm Buzzer 5 (SFX)" },
	RefuseKnock = { Id = "rbxassetid://9114126496", Volume = 0.34, Speed = 0.62, Gap = 0.12, Source = PSE .. "Dominoes Smack 18 (SFX)" },
	-- a dull dry tick: nothing happened (a miss, nothing in reach)
	Dud = { Id = "rbxassetid://9116320625", Volume = 0.3, Speed = 0.95, Gap = 0.09, Source = PSE .. "dry fire click (WeaponConfig)" },
	-- a soft bright click for small good news
	Good = { Id = "rbxassetid://9119717529", Volume = 0.26, Speed = 1.42, Gap = 0.1, Group = "UI", Source = PSE .. "Switch Click On Or Off Toggle Button 1 (SFX)" },
	-- tokens spent: coins dropping into a machine
	Spend = { Id = "rbxassetid://9113704271", Volume = 0.34, Speed = 1.05, Gap = 0.1, Source = PSE .. "Candy Machine Coin Drops Insert Vending 7 (SFX)" },

	-- (A, 2026-11-29 sound pass, record A-2026-11-29-sound-audit; user: "devono essere adatti, belli da sentire e interattivi")
	-- the bag just filled up: a stuffed paper sack and a muffled coin (was the intro's body-fall thud)
	BagFull = { Id = "rbxassetid://9117205124", Volume = 2.5, Speed = 1.1, Start = 0.3, Cut = 0.6, Gap = 0.5, With = { "BagFullCoin" }, Source = PSE .. "Paper Bag Scrunching 3 (SFX)" },
	BagFullCoin = { Id = CHING, Volume = 0.3, Speed = 0.75, Start = 0.04, Source = "the user's CoinChing, low" },
	-- the bag is nearly full: two rising coin pings (Feedback.bagNear)
	BagNear = { Id = CHING, Volume = 0.3, Speed = 0.84, Start = 0.04, Gap = 2, Source = "the user's CoinChing" },
	-- a desktop mouse hover on a button: the Close click, higher and very soft (one family with the UI clicks)
	Hover = { Id = "rbxassetid://9119717523", Volume = 0.07, Speed = 1.6, Gap = 0.06, Group = "UI", Source = PSE .. "Switch Click On Or Off Toggle Button 2 (SFX)" },
	-- a real success (quest done, revived, bought): a glassy ring
	Success = { Id = GLASS, Volume = 0.3, Speed = 1.22, Start = 0.34, Cut = 1.1, Gap = 0.15, Group = "UI", Source = PSE .. "Metal Impacts 7 (SFX), glassy" },
	-- a purchase went through (Robux, packs, revive, tokens): ka-ching, coins and the success ring
	Purchase = { Id = CHING, Volume = 0.55, Start = 0.04, Gap = 0.3, Group = "UI", With = { "PurchaseCoins", "Success" }, Source = "the user's CoinChing" },
	PurchaseCoins = { Id = CASCADE, Volume = 0.32, Group = "UI", Source = "the user's CoinCascade" },
	Ching = { Id = CHING, Volume = 0.45, Start = 0.04, Gap = 0.04, Source = "the user's CoinChing" },
	Cascade = { Id = CASCADE, Volume = 0.35, Gap = 0.3, Source = "the user's CoinCascade" },
	-- gems gained: a glassy tick (the Gem Rain's pickup); callers may raise speed per step
	Gem = { Id = "rbxassetid://9119937112", Volume = 0.42, Speed = 1.6, Gap = 0.04, Source = PSE .. "tea cup impact (EventConfig GemPickup)" },
	-- one tick of a count-up (Feedback.countUp)
	CountTick = { Id = "rbxassetid://9114551884", Volume = 0.18, Speed = 1.15, Cut = 0.12, Source = PSE .. "Gambling Chips 1 (SFX)" },
	-- a grab combo milestone (10 / 25 / 50 / 100): a slot-machine ding; callers raise speed per tier
	Milestone = { Id = "rbxassetid://9119222212", Volume = 0.9, Start = 0.53, Cut = 0.8, Gap = 0.2, Source = PSE .. "Slot Machine 9 (SFX), the ding (0.53 s in)" },
	-- knocked out: a cartoon pan bonk and a falling horn
	KO = { Id = "rbxassetid://9117197405", Volume = 0.5, Speed = 1.05, Cut = 0.6, Gap = 1, With = { "KOFall" }, Source = PSE .. "Pan Drop Various Metal Pans Hit Wood Floor 2 (SFX)" },
	KOFall = { Id = "rbxassetid://9119072156", Volume = 0.3, Start = 0.05, Cut = 0.95, Source = PSE .. "Shell Horn By Doppler Effect 4 (SFX)" },
	-- a crewmate went down: a low glassy ring under the Close click
	CrewDown = { Id = GLASS, Volume = 0.3, Speed = 0.78, Start = 0.34, Cut = 0.9, Gap = 0.6, With = { "Close" }, Source = PSE .. "Metal Impacts 7 (SFX), low" },
	-- back on your feet: a high ring, a ching and coins
	Revived = { Id = GLASS, Volume = 0.34, Speed = 1.38, Start = 0.34, Cut = 1.2, Gap = 1, With = { "Ching", "Cascade" }, Source = PSE .. "Metal Impacts 7 (SFX), high" },
	-- a kill confirm: a bright ching (the hit tick stays for hits)
	Kill = { Id = CHING, Volume = 0.38, Speed = 1.3, Start = 0.04, Gap = 0.05, Source = "the user's CoinChing, high" },
	-- an event failed (raid timed out): the falling horn
	EventLost = { Id = "rbxassetid://9119072156", Volume = 0.32, Start = 0.05, Cut = 0.95, Gap = 2, Source = PSE .. "Shell Horn By Doppler Effect 4 (SFX)" },
	-- the boss is low: a rising whoosh
	BossLow = { Id = "rbxassetid://9125805579", Volume = 0.45, Speed = 1.1, Gap = 3, Source = PSE .. "Rising Whoosh Hissing Build Up (SFX)" },
	-- a new personal best: ascending slot scales
	NewBest = { Id = "rbxassetid://9119221750", Volume = 1.3, Start = 0.6, Cut = 2.4, Gap = 2, Fixed = true, Source = PSE .. "Slot Machine 2 (SFX), ascending scales" },
	-- (A, 2026-12-03, record A-2026-12-03-four-adjustments; user: "add light sound effects for other little things like
	-- putting to sell the cash"; the four groups the user picked) light, short, PSE takes measured in the 2026-11-29 cash
	-- sound search (side notes sound-cash-deep.md)
	-- the bag empties onto the burn pad: a dull bag drop (measured window 0.74-0.95 s)
	DepositDump = { Id = "rbxassetid://9113246398", Volume = 0.3, Speed = 1.0, Start = 0.74, Cut = 0.24, Gap = 0.6, Source = PSE .. "Bag Dull Sprinkling Impact 3 (SFX)" },
	-- a bill lands on the burn belt: a soft paper flop (one per pair; callers scale the volume by distance)
	BeltDrop = { Id = "rbxassetid://9114348888", Volume = 0.09, Speed = 1.15, Cut = 0.12, Gap = 0.09, Source = PSE .. "Envelope Slam Down 16 (SFX), manila, stuffed" },
	-- a tool comes out (number keys / hotbar): one casino chip clack
	ToolSwitch = { Id = "rbxassetid://9114551884", Volume = 0.22, Speed = 0.86, Cut = 0.1, Gap = 0.08, Source = PSE .. "Gambling Chips 1 (SFX), first clack" },
	-- a quest bar moves a step: a soft bright tick (callers raise the speed toward the end)
	QuestTick = { Id = "rbxassetid://9119717529", Volume = 0.15, Speed = 1.25, Gap = 0.12, Group = "UI", Source = PSE .. "Switch Click On Or Off Toggle Button 1 (SFX)" },
	-- results stingers (Music group, fixed pitch)
	Victory = { Id = "rbxassetid://1836860458", Volume = 0.28, Gap = 4, Group = "Music", Fixed = true, Source = "APM Music (Creator Store, Roblox-licensed): Elated In Love, funk horn riff" },
	Defeat = { Id = "rbxassetid://1848271878", Volume = 0.32, Gap = 4, Group = "Music", Fixed = true, Source = "APM Music (Creator Store, Roblox-licensed): Fairytown Waltz - Tag3, comedy tag" },
}
Feedback.Cues = CUES

local PITCH_MIN, PITCH_MAX = 0.92, 1.08
function Feedback.pitch(): number
	return PITCH_MIN + math.random() * (PITCH_MAX - PITCH_MIN)
end

function Feedback.reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true or GuiService.ReducedMotionEnabled
end

-- sound pool: a few voices per id and group, reused (no instance per play) -------------------------------
local function groupFor(name: string?): SoundGroup?
	local sfx = SoundService:FindFirstChild("SFX")
	if name == "Music" then
		local music = SoundService:FindFirstChild("Music")
		if music and music:IsA("SoundGroup") then
			return music
		end
	elseif name and sfx then
		local sub = sfx:FindFirstChild(name)
		if sub and sub:IsA("SoundGroup") then
			return sub
		end
	end
	return if sfx and sfx:IsA("SoundGroup") then sfx else nil
end
Feedback.groupFor = groupFor
local pool: { [string]: { Sound } } = {}
local VOICES = 3
local function voice(id: string, group: string?): Sound
	local key = id .. "|" .. (group or "SFX")
	local list = pool[key]
	if not list then
		list = {}
		pool[key] = list
	end
	for _, s in list do
		if not s.IsPlaying then
			return s
		end
	end
	if #list < VOICES then
		local s = Instance.new("Sound")
		s.Name = "Fb_" .. (id:match("%d+$") or "sound")
		s.SoundId = id
		s.SoundGroup = groupFor(group)
		s.Parent = SoundService
		table.insert(list, s)
		return s
	end
	-- all busy: steal the oldest (the first)
	local s = table.remove(list, 1) :: Sound
	table.insert(list, s)
	s:Stop()
	return s
end

local lastPlay: { [string]: number } = {}
function Feedback.playId(id: string, volume: number, speed: number?, start: number?, cut: number?, group: string?, fixed: boolean?): Sound?
	if id == "" then
		return nil
	end
	local s = voice(id, group)
	s.Volume = volume
	s.PlaybackSpeed = (speed or 1) * (if fixed then 1 else Feedback.pitch())
	s.TimePosition = start or 0
	s:Play()
	-- every play renews the token, so a cut from an earlier play never stops this one
	local token = (s:GetAttribute("FbTurn") or 0) + 1
	s:SetAttribute("FbTurn", token)
	if cut then
		task.delay(cut / s.PlaybackSpeed, function()
			if s:GetAttribute("FbTurn") == token and s.IsPlaying then
				TweenService:Create(s, TweenInfo.new(0.05), { Volume = 0 }):Play()
				task.delay(0.06, function()
					if s:GetAttribute("FbTurn") == token then
						s:Stop()
					end
				end)
			end
		end)
	end
	return s
end

function Feedback.play(name: string, opts: { volume: number?, speed: number? }?): Sound?
	local cue = CUES[name]
	if not cue then
		return nil
	end
	local now = os.clock()
	if cue.Gap and lastPlay[name] and now - lastPlay[name] < cue.Gap then
		return nil -- (a burst of the same cue in one moment plays once)
	end
	lastPlay[name] = now
	local o = opts or {}
	local s = Feedback.playId(cue.Id, cue.Volume * (o.volume or 1), (cue.Speed or 1) * (o.speed or 1), cue.Start, cue.Cut, cue.Group, cue.Fixed)
	if cue.With then
		for _, layer in cue.With do
			Feedback.play(layer, { volume = o.volume })
		end
	end
	return s
end

-- a count-up: `steps` chip ticks (3 to 12) that speed up and rise in pitch, then a ching when `final` is not false
-- (payouts, results rows). Skipped quietly when steps < 1.
function Feedback.countUp(steps: number, final: boolean?, volume: number?)
	local n = math.clamp(math.floor(steps), 0, 12)
	if n < 1 then
		return
	end
	n = math.max(n, 3)
	task.spawn(function()
		for i = 1, n do
			local t = (i - 1) / math.max(n - 1, 1)
			Feedback.playId(CUES.CountTick.Id, CUES.CountTick.Volume * (volume or 1), 0.92 + 0.42 * t, 0, CUES.CountTick.Cut)
			task.wait(0.09 - 0.05 * t)
		end
		if final ~= false then
			Feedback.playId(CHING, 0.45 * (volume or 1), 1.15, 0.04)
		end
	end)
end

-- the bag is nearly full: two rising pings, once until it empties again (the caller decides when)
function Feedback.bagNear()
	if Feedback.play("BagNear") then
		task.delay(0.11, function()
			Feedback.playId(CHING, 0.32, 1.0, 0.04)
		end)
	end
end

-- a short music dip under a big moment: SoundService attribute StingDuck (0..1), the lowest active request wins;
-- GameplayMusic multiplies its volume by it
local ducks: { [number]: number } = {}
local duckSerial = 0
local function applyDuck()
	local level = 1
	for _, l in ducks do
		level = math.min(level, l)
	end
	SoundService:SetAttribute("StingDuck", level)
end
function Feedback.duck(level: number, hold: number)
	duckSerial += 1
	local id = duckSerial
	ducks[id] = math.clamp(level, 0, 1)
	applyDuck()
	task.delay(hold, function()
		ducks[id] = nil
		applyDuck()
	end)
end

-- the refusal is two layers: the buzz and a dull knock under it. lastRefuseAt lets the HUD skip the second buzz when
-- the server's notice about the same refusal arrives a moment later.
Feedback.lastRefuseAt = -math.huge
function Feedback.refuse()
	Feedback.lastRefuseAt = os.clock()
	if Feedback.play("Refuse") then
		Feedback.play("RefuseKnock")
	end
end

task.spawn(function()
	local list = {}
	for _, cue in CUES do
		local s = Instance.new("Sound")
		s.SoundId = cue.Id
		table.insert(list, s)
	end
	pcall(function()
		ContentProvider:PreloadAsync(list)
	end)
end)

-- motion -------------------------------------------------------------------------------------------------
local shaking: { [GuiObject]: boolean } = {}
function Feedback.shake(gui: GuiObject?, px: number?)
	if not gui or Feedback.reduced() or shaking[gui] then
		return
	end
	shaking[gui] = true
	local base = gui.Position
	local a = px or 8
	local steps = { a, -a * 0.85, a * 0.6, -a * 0.35, 0 }
	task.spawn(function()
		for _, dx in steps do
			local tw = TweenService:Create(gui, TweenInfo.new(0.045, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
				Position = base + UDim2.fromOffset(dx, 0),
			})
			tw:Play()
			tw.Completed:Wait()
		end
		gui.Position = base
		shaking[gui] = nil
	end)
end

-- a tint that eases back to the element's own colour (kept in an attribute, so a flash during a flash never drifts)
function Feedback.flash(gui: GuiObject?, colour: Color3, hold: number?)
	if not gui then
		return
	end
	local isText = gui:IsA("TextLabel") or gui:IsA("TextButton")
	local prop = if isText then "TextColor3" else "BackgroundColor3"
	local key = "FbBase_" .. prop
	local base = gui:GetAttribute(key)
	if typeof(base) ~= "Color3" then
		base = (gui :: any)[prop]
		gui:SetAttribute(key, base)
	end
	local turn = (gui:GetAttribute("FbFlash") or 0) + 1
	gui:SetAttribute("FbFlash", turn)
	TweenService:Create(gui, TweenInfo.new(0.06), { [prop] = colour }):Play()
	task.delay(0.06 + (hold or 0.22), function()
		if gui:GetAttribute("FbFlash") == turn then
			TweenService:Create(gui, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { [prop] = base }):Play()
		end
	end)
end

function Feedback.pop(scale: UIScale?, amount: number?)
	if not scale or Feedback.reduced() then
		return
	end
	scale.Scale = 1 + (amount or 0.12)
	TweenService:Create(scale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- floating words and numbers ------------------------------------------------------------------------------
local FONT = Font.fromEnum(Enum.Font.FredokaOne)
local layer: ScreenGui? = nil
local function getLayer(): ScreenGui
	if layer and layer.Parent then
		return layer
	end
	local g = Instance.new("ScreenGui")
	g.Name = "WH_Feedback"
	g.IgnoreGuiInset = true
	g.ResetOnSpawn = false
	g.DisplayOrder = 72 -- over the windows (40-45) and the HUD, under fades and cutscenes
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.Parent = player:WaitForChild("PlayerGui")
	layer = g
	return g
end

local function makeLabel(text: string, colour: Color3, size: number): (TextLabel, UIScale, UIStroke)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Size = UDim2.fromOffset(0, size + 8)
	l.AutomaticSize = Enum.AutomaticSize.X
	l.FontFace = FONT
	l.TextSize = size
	l.TextColor3 = colour
	l.Text = text
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = math.max(2.5, size * 0.11)
	stroke.Color = Color3.new(0, 0, 0)
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = l
	local sc = Instance.new("UIScale")
	sc.Parent = l
	return l, sc, stroke
end

local function hudScale(): number
	local cam = workspace.CurrentCamera
	local h = if cam then cam.ViewportSize.Y else 800
	return math.clamp(h / 900, 0.55, 1.15)
end

-- "+N" / "-N" from a counter: dir -1 drifts up (gains), 1 drifts down (spending). Floats from the same counter within
-- 0.45 s start one line further along (lanes), so two quick purchases read as two numbers instead of one smudge.
local live = 0
local lanes: { [GuiObject]: { At: number, Lane: number } } = {}
function Feedback.float(from: GuiObject?, text: string, colour: Color3, dir: number?)
	if not from or live >= 10 then
		return
	end
	local g = getLayer()
	local k = hudScale()
	local d = dir or -1
	-- start just left of the counter's text, level with its middle (this layer ignores the top bar inset)
	local p = Vector2.new(from.AbsolutePosition.X - 10 * k, from.AbsolutePosition.Y + from.AbsoluteSize.Y / 2)
	local now = os.clock()
	local last = lanes[from]
	local lane = if last and now - last.At < 0.45 then (last.Lane + 1) % 3 else 0
	lanes[from] = { At = now, Lane = lane }
	p += Vector2.new(0, lane * 34 * k * d)
	-- AbsolutePosition counts from under Roblox's top bar; an offset in this layer counts from the layer's own origin:
	-- subtract the layer's AbsolutePosition (58 px on PC) so the number starts level with the counter
	p -= g.AbsolutePosition
	local l, sc, stroke = makeLabel(text, colour, math.floor(34 * k))
	l.AnchorPoint = Vector2.new(1, 0.5)
	l.Position = UDim2.fromOffset(p.X, p.Y)
	l.Parent = g
	live += 1
	if not Feedback.reduced() then
		sc.Scale = 0.6
		TweenService:Create(sc, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		TweenService:Create(l, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(p.X, p.Y + d * 46 * k),
		}):Play()
	end
	local fade = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.6)
	TweenService:Create(l, fade, { TextTransparency = 1 }):Play()
	TweenService:Create(stroke, fade, { Transparency = 1 }):Play()
	task.delay(1.0, function()
		l:Destroy()
		live -= 1
	end)
end

-- a short word under the crosshair; the same word again refreshes it instead of stacking
local tagLabel: TextLabel? = nil
local tagScale: UIScale? = nil
local tagStroke: UIStroke? = nil
local tagTurn = 0
local tagFades: { Tween } = {}
local function crosshairDot(): GuiObject?
	local pg = player:FindFirstChildOfClass("PlayerGui")
	local hud = pg and pg:FindFirstChild("HeistHud")
	local dot = hud and hud:FindFirstChild("Crosshair")
	return if dot and dot:IsA("GuiObject") then dot else nil
end
function Feedback.tag(text: string, colour: Color3, sound: string?)
	local g = getLayer()
	local k = hudScale()
	tagTurn += 1
	local turn = tagTurn
	for _, tw in tagFades do
		tw:Cancel() -- (a fade already running from the previous tag would hide the refreshed one)
	end
	table.clear(tagFades)
	local label, sc, stroke = tagLabel, tagScale, tagStroke
	if not label or not sc or not stroke or not label.Parent then
		label, sc, stroke = makeLabel(text, colour, math.floor(30 * k))
		label.Parent = g
		tagLabel, tagScale, tagStroke = label, sc, stroke
	end
	local cam = workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	local y = vp.Y / 2 + 46 * k
	label.Text = text
	label.TextSize = math.floor(30 * k)
	label.TextColor3 = colour
	label.TextTransparency = 0
	stroke.Transparency = 0
	label.Position = UDim2.fromOffset(vp.X / 2, y)
	if not Feedback.reduced() then
		sc.Scale = 0.55
		TweenService:Create(sc, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		TweenService:Create(label, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(vp.X / 2, y - 10 * k),
		}):Play()
	else
		sc.Scale = 1
	end
	local l2, s2 = label, stroke
	task.delay(0.55, function()
		if turn ~= tagTurn then
			return
		end
		local fade = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local a = TweenService:Create(l2, fade, { TextTransparency = 1 })
		local b = TweenService:Create(s2, fade, { Transparency = 1 })
		table.insert(tagFades, a)
		table.insert(tagFades, b)
		a:Play()
		b:Play()
	end)
	-- the crosshair dot flashes the same colour and swells
	local dot = crosshairDot()
	if dot then
		Feedback.flash(dot, colour, 0.18)
		if not Feedback.reduced() then
			local base = dot:GetAttribute("FbBaseSize")
			if typeof(base) ~= "UDim2" then
				base = dot.Size
				dot:SetAttribute("FbBaseSize", base)
			end
			local b = base :: UDim2
			dot.Size = UDim2.fromOffset(b.X.Offset * 1.9, b.Y.Offset * 1.9)
			TweenService:Create(dot, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = b }):Play()
		end
	end
	if sound then
		if sound == "Refuse" then
			Feedback.refuse()
		else
			Feedback.play(sound)
		end
	end
end

-- Cooldown ring (Agent A, 2026-11-22: a press during the cooldown did nothing visible, and the slot that refills is
-- far from the aim): a thin ring closes in on the crosshair over the cooldown, then the dot pops lime (ready).
-- Only for cooldowns of 0.75 s or more (the Hand's ~0.55 s would redraw it on every held grab), only in the heist. Feedback.cooldownNudge() flashes it gold when a press comes
-- too early.
local ring: Frame? = nil
local ringStroke: UIStroke? = nil
local ringTween: Tween? = nil
local ringUntil = 0
local ringTurn = 0
local function dotPop(colour: Color3)
	local dot = crosshairDot()
	if not dot then
		return
	end
	Feedback.flash(dot, colour, 0.1)
	if Feedback.reduced() then
		return
	end
	local base = dot:GetAttribute("FbBaseSize")
	if typeof(base) ~= "UDim2" then
		base = dot.Size
		dot:SetAttribute("FbBaseSize", base)
	end
	local b = base :: UDim2
	dot.Size = UDim2.fromOffset(b.X.Offset * 1.7, b.Y.Offset * 1.7)
	TweenService:Create(dot, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = b }):Play()
end
function Feedback.cooldown(seconds: number)
	local dot = crosshairDot()
	if seconds < 0.75 or player:GetAttribute("InGame") ~= true or (dot and not dot.Visible) then
		if ring then
			ring.Visible = false -- (no ring over an open window, out of the heist, or left from an earlier wait)
		end
		return
	end
	local g = getLayer()
	local f, st = ring, ringStroke
	if not f or not st or not f.Parent then
		local nf = Instance.new("Frame")
		nf.Name = "CooldownRing"
		nf.AnchorPoint = Vector2.new(0.5, 0.5)
		nf.Position = UDim2.fromScale(0.5, 0.5)
		nf.BackgroundTransparency = 1
		nf.Visible = false
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.5, 0)
		c.Parent = nf
		local s = Instance.new("UIStroke")
		s.Thickness = 2.5
		s.Color = Color3.new(1, 1, 1)
		s.Parent = nf
		nf.Parent = g
		f, st = nf, s
		ring, ringStroke = nf, s
		-- it goes away when the crosshair does (a window opens, a cutscene) or the player leaves the heist
		player:GetAttributeChangedSignal("InGame"):Connect(function()
			nf.Visible = false
		end)
		if dot then
			dot:GetPropertyChangedSignal("Visible"):Connect(function()
				if not dot.Visible then
					nf.Visible = false
				end
			end)
		end
	end
	local frame, stroke = f :: Frame, st :: UIStroke
	local k = hudScale()
	ringTurn += 1
	local turn = ringTurn
	ringUntil = os.clock() + seconds
	if ringTween then
		ringTween:Cancel()
	end
	frame.Size = UDim2.fromOffset(44 * k, 44 * k)
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.25
	frame.Visible = true
	local tw = TweenService:Create(frame, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Size = UDim2.fromOffset(12 * k, 12 * k) })
	ringTween = tw
	tw.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and turn == ringTurn then
			frame.Visible = false
			dotPop(Feedback.Colors.Good)
		end
	end)
	tw:Play()
end
function Feedback.cooldownNudge()
	local st = ringStroke
	if os.clock() >= ringUntil or not st then
		return
	end
	st.Color = Feedback.Colors.Gold
	st.Transparency = 0
	TweenService:Create(st, TweenInfo.new(0.3, Enum.EasingStyle.Quad), { Color = Color3.new(1, 1, 1), Transparency = 0.25 }):Play()
end

-- local notices (shown by the HUD on its band)
local noticed = Instance.new("BindableEvent")
Feedback.Noticed = noticed.Event
function Feedback.notice(text: string, kind: string?)
	noticed:Fire(text, kind or "info")
end

-- colours of the Folk Stud kit
-- (Agent A, 2026-11-22, user: "if the player really gets to activate that rule i want you to prompt the player to move
-- position to mine") a take that found nothing next to items only the slope rule holds back (part attribute Steep, set
-- by Systems/VaultSystem): steepNear finds them around the aimed point; steepCue says "TOO STEEP!" under the crosshair
-- and, at most every STEEP_GAP seconds, a notice to dig from another spot (MountainGrab, ToolController).
local STEEP_GAP = 6
local lastSteepNotice = -math.huge
local steepParams: OverlapParams? = nil
function Feedback.steepNear(point: Vector3, eye: Vector3, reach: number, radius: number): boolean
	if not steepParams then
		local casino = workspace:FindFirstChild("Casino")
		local vault = casino and casino:FindFirstChild("Vault")
		local mountain = vault and vault:FindFirstChild("Mountain")
		if not mountain then
			return false
		end
		local p = OverlapParams.new()
		p.FilterType = Enum.RaycastFilterType.Include
		p.FilterDescendantsInstances = { mountain }
		steepParams = p
	end
	for _, part in workspace:GetPartBoundsInRadius(point, radius, steepParams :: OverlapParams) do
		if part:GetAttribute("Steep") == true and (part.Position - eye).Magnitude <= reach + 1 then
			return true
		end
	end
	return false
end
function Feedback.steepCue()
	Feedback.tag("TOO STEEP!", Feedback.Colors.Gold, "Dud")
	local now = os.clock()
	if now - lastSteepNotice >= STEEP_GAP then
		lastSteepNotice = now
		Feedback.notice("Too steep here: move and dig from another spot", "info")
	end
end

-- (Agent A, 2026-11-24, user: players must understand why a tool leaves some banknotes behind) cash packs heavier than
-- the tool lifts: heavyNear finds the nearest exposed one around the aimed point (a take that found nothing then says
-- TOO HEAVY! at the crosshair); heavyProbe also shows "TOO HEAVY!" over that pack, with the first tool that lifts it
-- (ToolConfig order, so a removed tool drops out by itself). At most every HEAVY_GAP s; once a pack kind was shown
-- HEAVY_EARLY times, that kind waits HEAVY_LATE s (user 2026-11-24: "15 s, poi piu rara").
local HEAVY_GAP, HEAVY_EARLY, HEAVY_LATE = 15, 4, 90
local lastHeavy = -math.huge
local heavyCount: { [string]: number } = {}
local heavyAt: { [string]: number } = {}
local heavyModel: Instance? = nil
local heavyParams: OverlapParams? = nil
local function mountainParams(): OverlapParams?
	if heavyParams and heavyModel and heavyModel.Parent then
		return heavyParams
	end
	local casino = workspace:FindFirstChild("Casino")
	local vault = casino and casino:FindFirstChild("Vault")
	local mountain = vault and vault:FindFirstChild("Mountain")
	if not mountain then
		return nil
	end
	local p = OverlapParams.new()
	p.FilterType = Enum.RaycastFilterType.Include
	p.FilterDescendantsInstances = { mountain }
	heavyModel, heavyParams = mountain, p
	return p
end
local function economy(): any
	return require(script.Parent:WaitForChild("Economy") :: ModuleScript)
end
function Feedback.heavyReady(): boolean
	return os.clock() - lastHeavy >= HEAVY_GAP and player:GetAttribute("InGame") == true
end
function Feedback.heavyNear(point: Vector3, eye: Vector3, reach: number, radius: number, lift: number): BasePart?
	local params = mountainParams()
	if not params then
		return nil
	end
	local Economy = economy()
	local best: BasePart? = nil
	local bestD = math.huge
	for _, part in workspace:GetPartBoundsInRadius(point, radius, params) do
		if part:IsA("BasePart") and part:GetAttribute("Grabbable") == true and Economy.LiftOfPart(part) > lift
			and (part.Position - eye).Magnitude <= reach + 1 then
			local d = (part.Position - point).Magnitude
			if d < bestD then
				best, bestD = part, d
			end
		end
	end
	return best
end
local function firstToolLifting(kind: string): string?
	local Economy = economy()
	local ToolConfig = require(script.Parent:WaitForChild("Tools"):WaitForChild("ToolConfig") :: ModuleScript) :: any
	local need = Economy.Kinds[kind].Lift
	for _, def in ToolConfig.Tools do
		local eco = Economy.Tools[def.Id]
		if eco and eco.Lift >= need then
			return def.Name
		end
	end
	return nil
end
function Feedback.heavyProbe(point: Vector3, eye: Vector3, reach: number, radius: number, lift: number): BasePart?
	if not Feedback.heavyReady() then
		return nil
	end
	local part = Feedback.heavyNear(point, eye, reach, radius, lift)
	if not part then
		return nil
	end
	local kind = economy().KindOfPart[part.Name]
	if not kind then
		return nil
	end
	local now = os.clock()
	if (heavyCount[kind] or 0) >= HEAVY_EARLY and now - (heavyAt[kind] or -math.huge) < HEAVY_LATE then
		lastHeavy = now - HEAVY_GAP + 2 -- (this kind is resting: look again in 2 s, not on every use)
		return part
	end
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return part
	end
	lastHeavy = now
	heavyCount[kind] = (heavyCount[kind] or 0) + 1
	heavyAt[kind] = now
	local tool = firstToolLifting(kind)
	local k = hudScale()
	local bb = Instance.new("BillboardGui")
	bb.Name = "WH_TooHeavy"
	bb.AlwaysOnTop = true
	bb.ResetOnSpawn = false
	bb.LightInfluence = 0
	bb.MaxDistance = 160
	bb.Size = UDim2.fromOffset(math.floor(460 * k), math.floor(104 * k))
	bb.SizeOffset = Vector2.new(0, 0.5) -- the bottom of the label (the arrow's tip) sits on the pack
	bb.StudsOffsetWorldSpace = Vector3.new(0, part.Size.Y / 2 + 0.3, 0)
	bb.Adornee = part
	local box = Instance.new("Frame")
	box.BackgroundTransparency = 1
	box.Size = UDim2.fromScale(1, 1)
	box.Parent = bb
	local pop = Instance.new("UIScale")
	pop.Parent = box
	local title, _, s1 = makeLabel("TOO HEAVY!", Feedback.Colors.Bad, math.floor(36 * k))
	title.Position = UDim2.new(0.5, 0, 0, math.floor(22 * k))
	title.Parent = box
	local sub, _, s2 = makeLabel(if tool then "NEEDS " .. tool else "TOO HEAVY FOR THIS TOOL", Feedback.Colors.Gold, math.floor(21 * k))
	sub.Position = UDim2.new(0.5, 0, 0, math.floor(60 * k))
	sub.Parent = box
	local arrow = Instance.new("Frame")
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(math.floor(13 * k), math.floor(13 * k))
	arrow.Position = UDim2.new(0.5, 0, 0, math.floor(88 * k))
	arrow.Rotation = 45
	arrow.BackgroundColor3 = Feedback.Colors.Gold
	arrow.BorderSizePixel = 0
	local as = Instance.new("UIStroke")
	as.Thickness = 2.5
	as.Color = Color3.new(0, 0, 0)
	as.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	as.Parent = arrow
	arrow.Parent = box
	bb.Parent = pg
	if not Feedback.reduced() then
		pop.Scale = 0.55
		TweenService:Create(pop, TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		TweenService:Create(bb, TweenInfo.new(2.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			StudsOffsetWorldSpace = bb.StudsOffsetWorldSpace + Vector3.new(0, 0.8, 0),
		}):Play()
	end
	task.delay(1.75, function()
		local fade = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		for _, t in { title, sub } do
			TweenService:Create(t, fade, { TextTransparency = 1 }):Play()
		end
		for _, st in { s1, s2, as } do
			TweenService:Create(st, fade, { Transparency = 1 }):Play()
		end
		TweenService:Create(arrow, fade, { BackgroundTransparency = 1 }):Play()
	end)
	task.delay(2.2, function()
		bb:Destroy()
	end)
	Feedback.play("Dud")
	return part
end

Feedback.Colors = {
	Good = Color3.fromRGB(140, 255, 0), -- the bag counter's lime
	Bad = Color3.fromRGB(255, 70, 70),
	Gold = Color3.fromRGB(255, 230, 0), -- the token counter's yellow
	Gem = Color3.fromRGB(47, 208, 255),
	White = Color3.new(1, 1, 1),
	Grey = Color3.fromRGB(190, 190, 200),
}

return Feedback
