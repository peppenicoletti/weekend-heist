--!strict
-- EndingConfig (Agent B, 2026-11-18, record B-2026-11-18-victory-cutscene): every number, text and sound of the victory
-- cutscene, the story's ending (user brief 2026-11-18; vault note "Victory Cutscene"). On Monday the bulkhead over the
-- crew's air duct unlocks, the police walk in through a GUARD ACCESS door, find the vault empty and the robbers locked in,
-- take them for people to rescue and lead them out. It plays for the players of the heist once the SERVER has confirmed
-- the victory (LoopState's Completed).
-- The way in and out (user 2026-11-18, after A replaced the service door with the vault's air ducts): the west duct's
-- bulkhead ("LOCKED UNTIL MONDAY") opens as a gag; the police use the west GUARD ACCESS door, the raids' door.
--   * server: ServerScriptService/EndingService (cast, +gems, scene clock, skip votes, PLAY AGAIN, RETURN TO LOBBY)
--   * client: StarterPlayerScripts/EndingCutscene (camera, actors, texts, sounds, the VICTORY results screen) with
--     Shared/Ending/EndingScene (who does what, when, where) and A's Shared/Intro/IntroRig (actors and poses).
-- Times are seconds of the scene's own clock (0 = first frame). Built like A's intro (IntroConfig), which it follows.

local EndingConfig = {}

EndingConfig.Enabled = true -- false: no cutscene; the victory goes straight to the results screen
EndingConfig.Length = 15 -- seconds
EndingConfig.Seats = 4 -- the crew on screen, the intro's seats: 1 leader, 2 muscle, 3 brain, 4 rookie

-- ===== reward (user 2026-11-18: +50 gems each, once, from the server) =====
EndingConfig.WinGems = 50

-- ===== before the first frame =====
EndingConfig.Banner = 1.5 -- s the HUD's "VAULT BURNED!" banner stays before the screen goes dark
EndingConfig.Cover = 0.5 -- s of fade to black
EndingConfig.Cast = {
	Deadline = 4.0, -- s after the victory: a seat with no avatar by then gets a default robber
	MinLead = 2.6, -- s from the victory to the first frame at the least (the banner and the fade)
	StartLead = 0.8, -- s between "the cast is ready" and the first frame (the clients build their actors)
	MaxAccessory = 6.0, -- studs: bigger accessories are left out of the scene copies (as in the intro)
}

-- ===== skip (the intro's rule: more than half of the crew's real players) =====
EndingConfig.Skip = { After = 1.5, VoteGap = 0.4, Fade = 0.45 }
function EndingConfig.VotesNeeded(players: number): number
	return math.floor(players / 2) + 1
end

-- ===== texts (user 2026-11-18: English, like the intro; one table per language) =====
EndingConfig.Language = "en"
EndingConfig.Text = {
	en = {
		Monday = "Monday morning...",
		Locked = "You got locked in here?",
		Out = "Come on, we'll get you out.",
		Title1 = "NO LOOT. NO SUSPECTS.",
		Title2 = "VICTORY!",
		Skip = "SKIP",
		-- the results screen (the GAME OVER screen's rows, Shared/ResultsPanel)
		Time = "TIME PLAYED",
		Burned = "VAULT BURNED",
		Events = "EVENTS",
		Tokens = "TOKENS",
		Gems = "GEMS",
		Bonus = "VICTORY BONUS",
		Again = "PLAY AGAIN",
		Lobby = "RETURN TO LOBBY",
		Restarting = "RESTARTING...",
		Leaving = "LEAVING...",
		Studio = "Studio can't teleport: stop the test",
		Failed = "Could not teleport: try again",
	},
}

-- subtitles: { from, to, key }
EndingConfig.Lines = {
	{ 0.3, 2.6, "Monday" },
	{ 5.9, 7.4, "Locked" },
	{ 7.6, 9.7, "Out" },
}
EndingConfig.Title = { First = 12.0, Second = 13.1 }
EndingConfig.FadeOut = 14.5 -- the last fade to black starts here and is full at Length

-- ===== shots: { from, name }. Cameras and looks are in EndingScene =====
EndingConfig.Shots = {
	{ 0.0, "Empty" }, -- the empty vault and the relieved crew under their sealed duct; the bulkhead unlocks
	{ 3.0, "Door" }, -- the GUARD ACCESS door opens from outside: the police
	{ 4.6, "Rescue" }, -- in the vault: the misunderstanding
	{ 10.0, "Out" }, -- everybody leaves through the open door
}

-- ===== moments of the world (moved on the watching client only, and put back) =====
-- A's Map/VaultDucts/West/Bulkhead: Monday has come, the lock lets go and it slides up
EndingConfig.Bulkhead = { From = 1.85, Up = 2.3 }
-- A's Map/RaidArea/GuardDoorWest: a knock, then its two leaves swing into the hall
EndingConfig.Door = { Knock = 3.0, From = 3.15, Open = 3.95, Angle = 100 }
EndingConfig.Daylight = Color3.fromRGB(255, 232, 186)

-- ===== sounds: only assets the project already uses (Pro Sound Effects on the Creator Store, or the user's own) =====
-- Start = where the file's sound begins; At = scene times; Cut = seconds after which it is stopped
EndingConfig.Sounds = {
	Clunk = { Id = "rbxassetid://9116673439", Volume = 0.6, Speed = 1.15, At = { 1.85 }, Cut = 1.3, Source = "Pro Sound Effects: Metal Impact Hammer Hits On 5 Ft I-Beam 2 (SFX): the bulkhead's lock lets go (EventConfig Slam, the intro's Clank)" },
	Knock = { Id = "rbxassetid://9114129501", Volume = 0.55, Speed = 0.9, Start = 0.085, At = { 3.0 }, Source = "Pro Sound Effects: Door Bang Rattle 7 (SFX): a knock on the GUARD ACCESS door (EventConfig DoorKnock)" },
	DoorOpen = { Id = "rbxassetid://9116527992", Volume = 0.5, Speed = 0.7, Start = 0.05, At = { 3.15 }, Source = "Pro Sound Effects: Metal Box Set Down Metal Drawer 5 (SFX), lower: the door opens (the intro's DoorOpen)" },
	Swing = { Id = "rbxassetid://9125805579", Volume = 0.25, Speed = 1.3, At = { 3.2 }, Cut = 1.0, Source = "Pro Sound Effects: Rising Whoosh Hissing Build Up Ascending Swoosh 2 (SFX): the leaves swing and the light comes in (the intro's VaultRumble)" },
	Whistle = { Id = "rbxassetid://9125775930", Volume = 0.28, At = { 4.62 }, Cut = 0.9, Source = "Pro Sound Effects: Police Whistle Long Short Various Versions 22 (SFX): the raid warning, one last scare (EventConfig WarnGuards)" },
	Ching = { Id = "rbxassetid://131274456707506", Volume = 0.4, Start = 0.04, At = { 9.25 }, Source = "the user's CoinChing: the rookie's little fist pump" },
	Whoosh = { Id = "rbxassetid://9120972444", Volume = 0.6, Start = 0.02, At = { 11.98 }, Source = "Pro Sound Effects: Wood Whoosh Slicing Air Quick Swings 1 (SFX): the first title" },
	Win = { Id = "rbxassetid://9119220836", Volume = 0.8, Start = 0.3, At = { 13.1 }, Source = "Pro Sound Effects: Slot Machine 3 (SFX): the jackpot jingle on VICTORY! (the intro's Wonder)" },
	Coins = { Id = "rbxassetid://95449607399192", Volume = 0.35, Start = 0.2, At = { 13.2 }, Source = "the user's CoinCascade" },
}
-- the game's music keeps playing: the scene only turns the Music sound group down and up. { time, volume factor }
EndingConfig.Music = {
	{ 0.0, 0.35 },
	{ 2.9, 0.35 },
	{ 3.0, 0.12 }, -- the knock at the door: a moment of tension
	{ 7.4, 0.12 },
	{ 8.2, 0.4 },
	{ 11.9, 0.5 },
	{ 13.1, 0.3 }, -- room for the jingle
	{ 15.0, 0.6 },
}

return EndingConfig
