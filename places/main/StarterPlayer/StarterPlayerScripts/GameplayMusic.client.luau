--!strict
-- GameplayMusic (Agent A, user 2026-11-12): calm night-time lounge jazz while playing; the sessions are long.
-- It starts once the main menu closes (LocalPlayer attribute InMenu = false, set by B's MainMenu on PLAY, which fades its
-- own menu music out meanwhile), fades out and pauses if the menu opens again, and resumes where it was.
-- A playlist in random order (never the same track twice in a row); each track crossfades into the next one before it
-- ends (two decks, Sine in-out curves), with no silences, like the background music of a real casino. It sits low in the
-- mix, under the effects. Everything plays in SoundService.Music (B's SoundGroup), so the music slider in the menu
-- Settings controls it. The menu music is B's and is not touched.
-- Tracks: Creator Store audio licensed for Roblox experiences (DistroKid); the user auditions them and may swap ids.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer

-- Gain levels the tracks against each other: average PlaybackLoudness over 5 points of each track (2026-11-12:
-- 129, 142, 127, 127, 216; B's menu track 133), so each plays at about 130. MUSIC_VOLUME sets the whole music.
local PLAYLIST = {
	{ Id = 83790710295419, Name = "Smooth Lounge Jazz with Warm Piano and Sax", Gain = 1 }, -- 154 s
	{ Id = 118925330228809, Name = "Late Night Saxophone Soul Jazz Lounge", Gain = 0.92 }, -- 197 s
	{ Id = 81972581156700, Name = "Amber Midnight Cocktail Reflections", Gain = 1 }, -- 188 s
	{ Id = 118638936958413, Name = "Midnight Chill Jazz - Relaxing Background Vibes", Gain = 1 }, -- 181 s
	{ Id = 80525171164141, Name = "Noir Ghost Lounge (Late Night Jazz Ambient)", Gain = 0.6 }, -- 179 s
}
local MUSIC_VOLUME = 0.2 -- low background, under the effects: about 45% of the menu music's level (B's plays at 0.45)
local CROSSFADE = 4 -- seconds: the next track fades in while the current one fades out, before it ends
local FADE_IN = 3 -- first start after PLAY (the menu music fades out in 1.6 s meanwhile)
local START_DELAY = 0.2 -- B's menu sets InMenu false once its music has faded: the lounge follows right after
local FADE_OUT = 1.5 -- when the menu opens again
local LOAD_TIMEOUT = 10 -- a track that has not loaded this long after its start is skipped
local MENU_GRACE = 10 -- if no menu ever sets InMenu, the music starts anyway after this long

local musicGroup = SoundService:WaitForChild("Music", 10)

type Deck = { Sound: Sound, Fader: NumberValue, Gain: number, Track: number, StartedAt: number }

local gate = Instance.new("NumberValue") -- 0..1 for the whole music (the menu fades it)
gate.Value = 1
-- (Agent B, 2026-11-16, record B-2026-11-16-world-events) the world events duck this playlist under their own music:
-- LocalPlayer attribute MusicDuck (0..1, none = 1) set by EventController's EventMusic, eased here (down fast, back slowly)
local duck = Instance.new("NumberValue")
duck.Value = 1
local decks: { Deck } = {}

local function apply(deck: Deck)
	deck.Sound.Volume = MUSIC_VOLUME * deck.Gain * deck.Fader.Value * gate.Value * duck.Value
end

for i = 1, 2 do
	local sound = Instance.new("Sound")
	sound.Name = "WH_GameplayMusic" .. i
	sound.Looped = false
	sound.Volume = 0
	if musicGroup and musicGroup:IsA("SoundGroup") then
		sound.SoundGroup = musicGroup
	end
	sound.Parent = SoundService
	local deck: Deck = { Sound = sound, Fader = Instance.new("NumberValue"), Gain = 1, Track = 0, StartedAt = 0 }
	deck.Fader.Changed:Connect(function()
		apply(deck)
	end)
	decks[i] = deck
end
gate.Changed:Connect(function()
	for _, deck in decks do
		apply(deck)
	end
end)
duck.Changed:Connect(function()
	for _, deck in decks do
		apply(deck)
	end
end)
local duckTween: Tween? = nil
local function onDuck()
	local v = player:GetAttribute("MusicDuck")
	local target = if typeof(v) == "number" then math.clamp(v, 0, 1) else 1
	if duckTween then
		duckTween:Cancel()
	end
	local tween = TweenService:Create(duck, TweenInfo.new(if target < duck.Value then 1.0 else 3.0, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = target })
	duckTween = tween
	tween:Play()
end
player:GetAttributeChangedSignal("MusicDuck"):Connect(onDuck)
onDuck()

-- shuffled order, refilled when used up; the first track of a new round is never the one that just played
local order: { number } = {}
local lastTrack = 0
local function nextTrack(): number
	if #order == 0 then
		for i = 1, #PLAYLIST do
			order[i] = i
		end
		for i = #order, 2, -1 do
			local j = math.random(1, i)
			order[i], order[j] = order[j], order[i]
		end
		if #order > 1 and order[#order] == lastTrack then
			order[1], order[#order] = order[#order], order[1]
		end
	end
	lastTrack = table.remove(order) :: number
	return lastTrack
end

-- loads the next track on an idle deck (setting the id starts the download)
local function prepare(deck: Deck)
	local index = nextTrack()
	local track = PLAYLIST[index]
	deck.Track = index
	deck.Gain = track.Gain
	deck.Sound:Stop()
	deck.Sound.SoundId = "rbxassetid://" .. track.Id
	deck.Sound.TimePosition = 0
	deck.Fader.Value = 0
end

local fades: { [Deck]: Tween } = {}
local function fade(deck: Deck, to: number, time: number, done: (() -> ())?)
	local previous = fades[deck]
	if previous then
		previous:Cancel()
	end
	local tween = TweenService:Create(deck.Fader, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = to })
	fades[deck] = tween
	tween.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed and done then
			done()
		end
	end)
	tween:Play()
end

local active = 0 -- deck playing now (0: none yet)
local function startNext(fadeTime: number)
	local nextIndex = if active == 0 then 1 else 3 - active
	local incoming = decks[nextIndex]
	if incoming.Track == 0 or incoming.Sound.IsPlaying then
		prepare(incoming)
	end
	incoming.StartedAt = os.clock()
	incoming.Sound.TimePosition = 0
	incoming.Sound:Play()
	fade(incoming, 1, fadeTime)
	local outgoing = if active ~= 0 then decks[active] else nil
	active = nextIndex
	if outgoing then
		fade(outgoing, 0, fadeTime, function()
			outgoing.Sound:Stop()
			prepare(outgoing) -- the one after next starts loading now, minutes before it is needed
		end)
	else
		prepare(decks[3 - nextIndex])
	end
end

-- the first track loads while the menu is still open, so it can start the moment PLAY is pressed
prepare(decks[1])

local playing = false
local menuGraceOver = false
local paused: { Deck } = {}
local gateTween: Tween? = nil
local function setGate(to: number, time: number, done: (() -> ())?)
	if gateTween then
		gateTween:Cancel()
	end
	local tween = TweenService:Create(gate, TweenInfo.new(time, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = to })
	gateTween = tween
	tween.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed and done then
			done()
		end
	end)
	tween:Play()
end

local function inMenu(): boolean
	local value = player:GetAttribute("InMenu")
	if value == nil then
		return not menuGraceOver
	end
	return value == true
end

local function refresh()
	if inMenu() then
		if playing then
			playing = false
			setGate(0, FADE_OUT, function()
				for _, deck in decks do
					if deck.Sound.IsPlaying then
						deck.Sound:Pause()
						table.insert(paused, deck)
					end
				end
			end)
		end
	elseif not playing then
		playing = true
		if active == 0 then
			task.delay(START_DELAY, function()
				if playing and active == 0 then
					gate.Value = 1
					startNext(FADE_IN)
				end
			end)
		else
			for _, deck in paused do
				deck.Sound:Resume()
			end
			table.clear(paused)
			setGate(1, FADE_IN)
		end
	end
end
player:GetAttributeChangedSignal("InMenu"):Connect(refresh)
task.delay(MENU_GRACE, function()
	menuGraceOver = true
	refresh()
end)
refresh()

-- next track before the current one ends; a track that will not load is skipped
local nextCheck = 0
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now < nextCheck or not playing or active == 0 then
		return
	end
	nextCheck = now + 0.25
	local deck = decks[active]
	local sound = deck.Sound
	if not sound.IsLoaded then
		if now - deck.StartedAt > LOAD_TIMEOUT then
			startNext(CROSSFADE)
		end
		return
	end
	if (sound.TimeLength > 0 and sound.TimeLength - sound.TimePosition <= CROSSFADE) or not sound.IsPlaying then
		startNext(CROSSFADE)
	end
end)
