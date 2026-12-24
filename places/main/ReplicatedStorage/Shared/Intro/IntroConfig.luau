--!strict
-- IntroConfig (Agent A, 2026-11-18): every number, text and sound of the story cutscene that plays when a crew enters the
-- heist from a lobby pad (user brief 2026-11-18; vault note "Weekend Heist - Intro Story Cutscene").
--   * server: ServerScriptService/Systems/IntroCast (cast, scene clock, skip votes)
--   * client: StarterPlayerScripts/IntroCutscene (camera, actors, texts, sounds) with Shared/Intro/IntroRig (poses) and
--     Shared/Intro/IntroScene (who does what, when, where)
-- Times are seconds of the scene's own clock (0 = first frame). Places are world positions in the casino.

local IntroConfig = {}

IntroConfig.Enabled = true -- false: no cutscene at all; the crew goes straight into the game
IntroConfig.Length = 30 -- seconds
IntroConfig.Seats = 4 -- the crew on screen: real players first, then friends' avatars, then default robbers

-- ===== cast (server) =====
IntroConfig.Cast = {
	FriendsTimeout = 2.5, -- s to read the friends lists of the crew
	Deadline = 6.0, -- s after the pad's departure: whatever seat has no avatar by then gets a default robber
	TriesPerSeat = 3, -- friends tried for one seat before a default robber takes it
	FriendPages = 2, -- pages of a friends list that are read (50 friends each)
	MaxAccessory = 6.0, -- studs: a bigger accessory (wings, auras) is left out of the scene copy, it would cut through doors and people
	-- s after the first client is ready: the scene starts even if another client is still loading. (A, 2026-12-11, record
	-- A-2026-12-11-double-loading-trailer) 15, was 3: "Ready" now comes when each client's cover can lift (MainMenu's "Go",
	-- after the map and its light are in), and crew members finish loading many seconds apart (the last one to join a match
	-- server is still on its opening screen when the crew is sent in), so with 3 s the slower ones lifted onto a running scene
	ReadyWait = 15.0,
	StartLead = 1.0, -- s between "everybody is ready" and the first frame (the loading cover lifts meanwhile)
	Keep = 6.0, -- s after the scene's end before the server removes its folder
}

-- ===== skip (user 2026-11-18: majority of the crew's real players) =====
IntroConfig.Skip = {
	After = 1.5, -- s before the SKIP button shows
	VoteGap = 0.4, -- s between two votes of one player (rate limit)
	Fade = 0.45, -- s of fade to black once the vote has passed
}
-- more than half: 1 of 1, 2 of 2, 2 of 3, 3 of 4
function IntroConfig.VotesNeeded(players: number): number
	return math.floor(players / 2) + 1
end

-- ===== texts (user 2026-11-18: English; one table per language, Roblox locale prefix -> table) =====
IntroConfig.Language = "en"
IntroConfig.Text = {
	en = {
		Arrive = "Saturday night. The plan looked perfect.",
		Blocked = "The way out is blocked!",
		Monday = "The police arrive on Monday.",
		Weekend = "We only have the weekend.",
		Plan = "No loot, no evidence... let's make it all disappear!",
		Goal1 = "MAKE ALL THE MONEY DISAPPEAR",
		Goal2 = "BEFORE MONDAY",
		Verbs = "Collect  \u{2022}  Burn  \u{2022}  Upgrade",
		Sat = "SAT",
		Sun = "SUN",
		Mon = "MON",
		Today = "TONIGHT",
		Police = "POLICE",
		Skip = "SKIP",
		Problem = "Locked in! The police come on Monday!", -- (A, 2026-12-16) the First cut's one subtitle
	},
}

-- subtitles: { from, to, key }
IntroConfig.Lines = {
	{ 0.5, 3.9, "Arrive" },
	{ 11.0, 13.8, "Blocked" },
	{ 15.0, 17.0, "Monday" },
	{ 17.15, 18.9, "Weekend" },
	{ 21.0, 24.7, "Plan" },
}
IntroConfig.Calendar = { From = 14.7, To = 18.95, Police = 15.5, Weekend = 17.15 }
IntroConfig.Title = { From = 25.7, Verbs = 26.5, To = 29.5 }
IntroConfig.FadeOut = 29.55 -- the last fade to black starts here and is full at Length

-- ===== cuts (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue; readiness audit B1, approved by the user) =====
-- The full scene above took 31.7 s at every heist (87% of the wait from PLAY to control). IntroCast picks a cut at the start:
--   * First: somebody in the crew has not seen the scene (saved Seen flag SeenFlag): 14.45 s, 3 captions (the problem,
--	 then the title's goal and its Collect / Burn / Upgrade);
--   * Repeat: the whole crew has seen it: the title shot only, 4.7 s.
-- Segs: { from, to } in the full scene's time, played one after another (sounds and dust of the skipped stretches stay
-- quiet). Lines, MusicParts ({ from, to, the track's time at from }) and Music (volume keys) are in the cut's own time.
-- Studio only: ReplicatedStorage attribute DevIntroCut = "First" | "Repeat" | "Full" forces one.
IntroConfig.CutFade = 0.45 -- s of the last fade to black of a cut
IntroConfig.SeenFlag = "IntroSeen"
IntroConfig.SoloSkipFade = 0.2 -- s: a solo SKIP ends the scene on the spot (no wait for the server)
IntroConfig.Cuts = {
	First = {
		Length = 0, -- the sum of the segments (filled below)
		Segs = {
			{ 0.3, 3.7 }, -- the grille is kicked out, they slide out and land
			{ 5.5, 8.75 }, -- the money mountain, the party, the clank
			{ 9.0, 10.0 }, -- the bulkhead slams
			{ 14.7, 16.4 }, -- the calendar: the police on MONDAY
			{ 22.4, 24.3 }, -- the bundle goes into the burn machine
			{ 25.6, 28.8 }, -- the title: MAKE ALL THE MONEY DISAPPEAR / BEFORE MONDAY / Collect, Burn, Upgrade
		},
		Lines = { { 6.75, 9.25, "Problem" } },
		MusicParts = { { 0, 6.52, 0.3 }, { 9.35, 15.0, 31.0 } },
		Music = { { 0, 0.75 }, { 3.3, 0.75 }, { 3.45, 1.0 }, { 6.45, 1.0 }, { 6.52, 0.0 }, { 9.3, 0.0 }, { 9.45, 1.1 }, { 14.45, 1.0 } },
	},
	Repeat = {
		Length = 0,
		Segs = { { 25.3, 30.0 } }, -- the crew at its start places, the title, the fade
		Lines = {},
		MusicParts = { { 0, 6.0, 31.0 } },
		Music = { { 0, 1.0 }, { 4.7, 1.0 } },
	},
}
for _, cut in IntroConfig.Cuts do
	local n = 0
	for _, seg in cut.Segs do
		n += seg[2] - seg[1]
	end
	cut.Length = n
end

-- ===== shots: { from, name }. The camera, light and grade of each are in IntroScene =====
IntroConfig.Shots = {
	{ 0.0, "Arrive" }, -- the vault's west duct: the grille is kicked out, the four slide out and drop
	{ 4.2, "Faces" }, -- they turn around: four stunned faces
	{ 5.5, "Mountain" }, -- from behind them: the money mountain, the party
	{ 9.0, "Sealed" }, -- the bulkhead slams over the duct
	{ 10.2, "Blocked" }, -- the muscle pushes, jumps, hangs, falls
	{ 14.0, "Deadline" }, -- the four under the sealed duct, the calendar
	{ 19.0, "Idea" },
	{ 20.0, "Machine" }, -- the burn machine seen through the vault door
	{ 21.0, "Plan" },
	{ 25.0, "Ready" },
}

-- ===== moments of the world (user 2026-11-18: the way in and out is an air duct in the vault) =====
IntroConfig.Vent = { Kick = 0.4, GrilleLand = 0.95, Drop = 9.12, Land = 9.42, Push = 11.0, Hang = 11.92, Fall = 12.35, Butt = 12.62 }
IntroConfig.Lands = { 1.62, 3.08, 3.58, 4.08 } -- when each of the four hits the floor, by seat
IntroConfig.Alarm = { From = 9.1, To = 19.6 }
IntroConfig.Clank = 8.6 -- the noise that stops the party
IntroConfig.Toss = { From = 7.9, To = 8.95 } -- the rookie throws bundles in the air
IntroConfig.Burn = { Throw = 22.75, Land = 23.25, Mouth = 23.85, On = 23.9, Off = 26.2 }

-- ===== sounds: licensed assets only (Pro Sound Effects / APM on the Creator Store, or the user's own) =====
-- Start = where the file's sound begins (measured); At = scene times; Cut = seconds after which it is stopped
local PSE = "Pro Sound Effects: "
IntroConfig.Sounds = {
	GrilleKick = { Id = "rbxassetid://9116673439", Volume = 0.7, Speed = 1.15, At = { 0.4 }, Cut = 1.2, Source = PSE .. "Metal Impact Hammer Hits On 5 Ft I-Beam 2 (SFX): the grille is kicked out" },
	GrilleLand = { Id = "rbxassetid://9114129501", Volume = 0.6, Start = 0.085, At = { 0.95 }, Source = PSE .. "Door Bang Rattle 7 (SFX): the grille on the floor" },
	Whistle = { Id = "rbxassetid://9119197913", Volume = 1.3, Start = 0.03, At = { 0.9, 3.38 }, Source = PSE .. "Slide Whistle 2 (SFX), classic cartoon riff: the first and the last one down the duct" },
	Whoosh = { Id = "rbxassetid://9120972444", Volume = 0.75, Start = 0.02, At = { 2.38, 2.88, 6.3, 19.98, 22.9 }, Source = PSE .. "Wood Whoosh Slicing Air Quick Swings 1 (SFX): slides, the dash to the money, the cut to the machine, the throw" },
	Thud = { Id = "rbxassetid://9113480917", Volume = 0.7, Start = 0.12, At = { 1.62, 3.08, 3.58 }, Source = PSE .. "Body Fall Thud 1 (SFX): the landings" },
	ThudBig = { Id = "rbxassetid://9113480915", Volume = 0.85, Start = 0.08, At = { 4.08, 12.62 }, Source = PSE .. "Body Fall Thud 2 (SFX): the rookie's face plant, the muscle on his back" },
	Wonder = { Id = "rbxassetid://9119220836", Volume = 0.75, Start = 0.3, At = { 4.3 }, Source = PSE .. "Slot Machine 3 (SFX): the jackpot jingle at the mountain" },
	Coins = { Id = "rbxassetid://95449607399192", Volume = 0.4, Start = 0.2, At = { 5.55, 7.95 }, Source = "the user's CoinCascade" },
	Grab = { Id = "rbxassetid://9113727630", Volume = 3.5, Cut = 0.22, At = { 7.2, 23.27 }, Source = "Pro Sound Effects (Creator Store, Roblox-licensed): Cash Movement 6, Pick Up Cash Bundle (A, 2026-11-29 sound pass: was the unlicensed ElevenLabs GrabRustle1)" },
	Ching = { Id = "rbxassetid://131274456707506", Volume = 0.55, Start = 0.04, At = { 7.6, 19.6 }, Source = "the user's CoinChing: the bundle held up, the idea" },
	Clank = { Id = "rbxassetid://9116673439", Volume = 0.9, Speed = 0.8, At = { 8.6 }, Cut = 1.6, Source = PSE .. "Metal Impact Hammer Hits On 5 Ft I-Beam 2 (SFX), lower: the lock noise" },
	Slam = { Id = "rbxassetid://9116546358", Volume = 1.0, Start = 0.25, At = { 9.42 }, Cut = 2.6, Source = PSE .. "Metal Crash 3 (SFX): the bulkhead lands" },
	Buzzer = { Id = "rbxassetid://9113085764", Volume = 0.3, Start = 0.03, At = { 9.15, 10.6, 12.05, 13.5 }, Source = PSE .. "Alarm Buzzer 5 (SFX): the alarm" },
	Rattle = { Id = "rbxassetid://9114129501", Volume = 0.5, Speed = 0.9, Start = 0.085, At = { 11.3, 12.05 }, Source = PSE .. "Door Bang Rattle 7 (SFX): the bulkhead rattles and stays shut" },
	Tick = { Id = "rbxassetid://9116527992", Volume = 0.4, Speed = 1.3, Start = 0.05, At = { 14.7, 14.86, 15.02 }, Cut = 0.3, Source = PSE .. "Metal Box Set Down Metal Drawer 5 (SFX): the calendar's days" },
	Police = { Id = "rbxassetid://9125775930", Volume = 0.45, Start = 0.04, At = { 15.5 }, Cut = 1.6, Source = PSE .. "Police Whistle Long Short Various Versions 22 (SFX): MONDAY" },
	Feed = { Id = "rbxassetid://9114446852", Volume = 0.6, Start = 0.08, At = { 23.85 }, Source = "the user's FurnaceFeed: the bundle goes into the machine" },
	Title = { Id = "rbxassetid://9114630843", Volume = 0.5, Start = 0.28, At = { 25.7 }, Cut = 3.4, Source = PSE .. "Gong Three Variations Non-Musical Crash 3 (SFX): the title" },
}

-- ===== music: the scene's own track (user 2026-11-18: "una musica sua ... che non sia la stessa della lobby") =====
-- The lobby's music is silent for the whole scene. The track plays in two parts: { from, to (scene times), at (the
-- track's own time when the part starts) }; between the parts there is only the alarm.
IntroConfig.MusicTrack = {
	Id = "rbxassetid://9043530390",
	Volume = 0.5,
	Parts = { { 0, 8.62, 0 }, { 19.95, 31.5, 31.0 } }, -- measured: sparse stabs and pizzicato from 0 s; its fuller stretch starts at 31 s
	Source = "APM Music: Feely Touchy (c), album Quirky Dramedy Tension (pizzicato strings, brass stabs, light comedic tension), 72 s",
}
-- { time, volume factor }: under the whispers of the arrival, up at the mountain, cut by the lock, back for the plan
IntroConfig.Music = {
	{ 0.0, 0.75 },
	{ 4.1, 0.75 },
	{ 4.4, 1.0 },
	{ 8.55, 1.0 },
	{ 8.62, 0.0 },
	{ 19.9, 0.0 },
	{ 20.05, 1.1 },
	{ 30.0, 1.0 },
}

return IntroConfig
