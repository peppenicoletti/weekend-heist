--!strict
-- EventConfig (Agent B, 2026-11-16): the world events. Record: agent-coordination tasks/B-2026-11-16-world-events.md.
-- User 2026-11-16: "ogni 7/8 minuti avverrà un evento ... 4 eventi: due che vanno in vantaggio del giocatore 2 che lo
-- svantaggiano": token rain, gem rain (good), guard raid, juggernaut (bad). Answers: guards steal from the bag and deal
-- damage; at 0 HP a player is out of the game (co-op: spectator; everyone out = game over); a guard carries what it stole
-- and drops it when KO'd; a raid ends when every guard is down; the juggernaut has no timer and drops lots of gems; the
-- rains are personal; the first events are good, guards from ~15 min, the juggernaut from ~35 min, never two bad events
-- in a row; health regenerates after ~6 s without hits.
-- [Placeholder] every number here is a first guess, to tune in play.

local EventConfig = {}

-- ===== schedule (seconds of play: the clock runs while at least one player is in the game) =====
-- A (user 2026-11-17, record A-2026-11-17-events-balance-cutscenes): "dovrebbe capitare una di queste a random ogni 5 ai 7
-- minuti, gli eventi negativi dovrebbero essere piu rari di quelli positivi ma non di cosi tanto". Answers: the
-- start-of-game protections below stay as they were (GoodFirst, the events' From minutes, NegativeNeedsWeapon, never two
-- bad events in a row); bad events are "circa 4 su 10" (BadChance). Before: first at 7 min, then every 7-8 min, even odds
-- and a bad event forced after two good ones.
-- (A, 2026-12-15, user: "credo sia meglio iniziarli prima gli eventi perche la progressione e anche piu veloce di prima e
-- quindi appaiono gli eventi negativi praticamente in endgame"; record A-2026-12-15-events-pity) the first event at 3-4 min
-- (was 5-7), never during the tutorial (TutorialGap), only the first one surely good (GoodFirst 1, was 2), the guard raid
-- and the juggernaut from minute 8 (was 15), the Odds rows from minute 8 and 20 (were 15 and 30). Interval unchanged.
EventConfig.FirstAt = { 3 * 60, 4 * 60 } -- the first event: random in between (was 5-7 min)
EventConfig.Interval = { 5 * 60, 7 * 60 } -- then one every 5-7 minutes (random in between), counted start to start
EventConfig.BadChance = 2 / 3 -- (not used since 2026-11-28: EventConfig.Odds below) after a good event the next one was bad this often
-- (B, 2026-11-28, user: "dal min 15-30 facciamo 20 token rain 20 gem rain 50 guard raid e 10 juggernout, dal min 30 fai
-- 20 token 20 gem 30 guard 30 juggernout"; 0-15 as it was) the chance of each event, in percent, by minutes of play: every
-- event is one weighted roll on the row of its minute. An event not allowed at that moment (GoodFirst, its From minute,
-- NegativeNeedsWeapon) leaves its share to the others. This replaces BadChance and the "never two bad events / never the
-- same event twice in a row" rules, which capped bad events at 50%.
EventConfig.Odds = {
	{ From = 0, Weights = { TokenRain = 50, GemRain = 50, GuardRaid = 0, Juggernaut = 0 } },
	{ From = 8 * 60, Weights = { TokenRain = 20, GemRain = 20, GuardRaid = 50, Juggernaut = 10 } }, -- (A 2026-12-15: was 15 * 60)
	{ From = 20 * 60, Weights = { TokenRain = 20, GemRain = 20, GuardRaid = 30, Juggernaut = 30 } }, -- (A 2026-12-15: was 30 * 60)
}
EventConfig.Warning = 10 -- countdown banner before an event starts
EventConfig.AfterBad = 60 -- the next event comes at least this long after a bad one ends (they have no timer)
-- (A, 2026-12-15, user: "pity eventi negativi", option C; record A-2026-12-15-events-pity) no unfair streak of bad events.
-- By the bad events in a row at the end of the history (0, 1, 2 or more), every bad event's weight in the Odds row is
-- multiplied by its row here (an id's own key, else Bad): after a good one x1.5 (about as many raids as without the
-- pity), after one bad x0.5 and never the juggernaut, after two only good events. A good event resets it. Simulated
-- (solo 56 min, raids from minute 8): 2 bad in a row in 61% of heists and never 3 (87% and 55% without it); raids
-- 2.54 -> 2.45, juggernauts 1.71 -> 1.08. The state is the event history, so the HUD's good / bad hint (forecast) and a
-- quit / resume follow it. Enabled = false: the Odds rows as they are.
EventConfig.Pity = {
	Enabled = true,
	ByStreak = { -- [bad events in a row + 1]; the last row also for longer streaks
		{ Bad = 1.5 }, -- after a good event (or none yet)
		{ Bad = 0.5, Juggernaut = 0 }, -- after one bad event: half as likely, and never the juggernaut
		{ Bad = 0 }, -- after two: a good event
	},
}
-- (A, 2026-12-15) the first event never during the tutorial: while a player in the game is in it, the first event waits
-- until TutorialGap s after the last one is done (TUTORIAL COMPLETE, KEEP LOOTING!), but never past TutorialHoldMax s of
-- play (a crew mate idle in the tutorial does not hold the events for everybody)
EventConfig.TutorialGap = 60
EventConfig.TutorialHoldMax = 8 * 60
EventConfig.GoodFirst = 1 -- the first events are always good (A 2026-12-15: 1, was 2)
EventConfig.NegativeNeedsWeapon = true -- a bad event only comes once a player in the game owns a weapon
-- (B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar; user: "verso la fine del game disattiva gli eventi, magari
-- arrivati ad un 90 percento") no new event once the HUD's LOOTED shows this % (Shared/LootedDisplay: about 79% of the
-- vault really gone). An event already warned or running plays to its end. nil = events until the end.
EventConfig.StopAtLooted = 90
-- Arm-up before the raids (A, user 2026-11-25, record A-2026-11-25-raids-royalvault): "se il player non ha soldi gli viene
-- data una mazza gratuita, se no viene puntato a mo' di tutorial verso la mazza, questo solo se ha abbastanza soldi per
-- prenderla" (the user had asked to drop NegativeNeedsWeapon, but only weapons hurt the enemies: an unarmed crew could
-- never end a raid). NORMAL only: HARD / IMPOSSIBLE give the bat at the start (DifficultyConfig FreeBat). From Lead s
-- before the guard raid's From minute, every player in the game with no weapon (and not in the tutorial): fewer tokens
-- than the bat's price (ShopPrice, the crew's price) -> the bat free (WeaponSystem.Grant, like FreeBat) and FreeNotice;
-- enough -> GuideNotice and the tutorial's guide to the ARMORY bat pad (player attribute ArmGuide, TutorialClient) until
-- they own a weapon; if their tokens drop below the price meanwhile, the bat is free. A player guided for Grace s counts
-- as armed for NegativeNeedsWeapon, so a player who never buys it can't hold the raids back (they can still buy it).
EventConfig.ArmUp = {
	Enabled = true,
	Weapon = "BaseballBat",
	Lead = 60, -- s before the guard raid's From: the check starts at minute 7 of play (14 until 2026-12-15)
	Grace = 120, -- s of guiding after which that player counts as armed
	-- (B, 2026-11-27, release review #4) the weapon is on Slot2, not Q (Q opens the upgrades): the HUD swaps
	-- {WEAPON_KEY} for this player's control ("2", the pad's button, or the weapon slot's tap on touch)
	FreeNotice = "FREE BASEBALL BAT: raids are coming! {WEAPON_KEY}: in / out",
	GuideNotice = "Buy the BASEBALL BAT at the ARMORY: raids are coming!",
}

export type EventDef = { Name: string, Good: boolean, Weight: number, From: number?, Desc: string, Color: string }
EventConfig.Events = {
	TokenRain = { Name = "TOKEN RAIN", Good = true, Weight = 1, Desc = "Run over the falling tokens!", Color = "gold" },
	GemRain = { Name = "GEM RAIN", Good = true, Weight = 1, Desc = "Run over the falling gems!", Color = "blue" },
	-- From 8 min (A, 2026-12-15, user: events earlier; was 15 * 60), the juggernaut too
	GuardRaid = { Name = "GUARD RAID", Good = false, Weight = 1, From = 8 * 60, Desc = "Guards want your money back!", Color = "red" },
	-- From 30 min (A, user 2026-11-25: "Dal minuto 30"; was 35 * 60): a crew of 2 meets it in about 46% of matches (was 33%)
	-- From 15 min (B, 2026-11-28, user: 10% from minute 15, see Odds; was 30 * 60)
	Juggernaut = { Name = "JUGGERNAUT", Good = false, Weight = 1, From = 8 * 60, Desc = "Take it down!", Color = "purple" },
} :: { [string]: EventDef }
EventConfig.Order = { "TokenRain", "GemRain", "GuardRaid", "Juggernaut" }

-- ===== rains (personal: every player gets their own drops around them) =====
EventConfig.Rain = {
	Duration = 20, -- seconds the drops keep coming
	Linger = 14, -- seconds a landed drop stays after the last one fell
	Fall = 1.3, -- seconds from the sky to the floor
	Radius = { 3, 44 }, -- studs around the player (A, 2026-12-16, readiness audit S3: the nearest was 7)
	Near = { Share = 0.2, Radius = 10 }, -- (A, 2026-12-16) this share of the drops lands 3..Radius studs from the player
	Magnet = 6.5, -- the client pulls a landed drop in from this close
	ServerReach = 11, -- the server accepts a pickup within this many studs of the drop (magnet + latency)
	Tokens = {
		Drops = 36,
		IncomeMinutes = 1.25, -- a rain is worth this many minutes of the game's average income so far (x Token Bonus)
		Min = 410, -- taller mountain (A 2026-11-22): x1.37, was 300; never less than this, in total (mountain x2, Agent A 2026-11-21: every price x2, was 150)
		BigEvery = 6, BigMult = 4, -- every 6th drop is a big chip worth 4 normal ones
	},
	Gems = {
		Drops = 30,
		Each = 1, BigEvery = 6, BigMult = 3, -- [Placeholder] gems have no use yet: 1 per gem, 3 per big gem (~40 a rain)
	},
}

-- ===== players =====
EventConfig.Player = {
	MaxHealth = 100,
	RegenDelay = 6, -- seconds without a hit before health comes back
	RegenRate = 5, -- HP per second
	KillCredit = 10, -- a death within this many seconds of an enemy hit puts the player out of the game
	StartDistance = 30, -- studs from the spawn that count as "in the game" (the menu blocks walking)
}

-- ===== guards (GUARD RAID) =====
EventConfig.Guard = {
	-- How many and how strong: by the raid's number in the game (Tiers below; user 2026-11-16 "è troppo difficile ... se è il
	-- primo raid della partita è piu facile ... meno guardie con meno vita ... andando piu avanti ... leggermente piu
	-- difficile"; before that "circa 12/15 guardie", reached from the 4th raid). +PerExtraPlayer guard per extra player in
	-- the game, never more than Max. The values below are the last tier's / fallbacks.
	Count = 12, PerExtraPlayer = 1, Max = 15,
	Health = 100,
	WalkSpeed = 15, -- players walk 16 (26 with Speedy Feet)
	Damage = 10,
	Reach = 4.5, -- studs (flat) for a strike
	WindUp = 0.45, -- the baton goes up, then it hits if the player is still in reach
	Cooldown = 1.4,
	StealShare = 0.25, -- of the bag's items per hit (at least one item)
	KoTokens = 27, -- taller mountain (A 2026-11-22): x1.37, was 20; mountain x2 (Agent A 2026-11-21: every price x2, was 10); to every player who hit that guard (was 25 with 3 guards: 12-15 guards keep a raid at ~120-150 tokens)
	MaxPerTarget = 2, -- at most this many guards strike one player; the others hold a ring 8-11 studs around them
	SpawnGap = 0.45, -- seconds between guards coming through the doors (two doors, alternating)
	-- police models (user 2026-11-16: the PoliceNPC package, "con queste animazioni"; answer: "sparano + rubano a contatto"):
	-- every GrabberEvery-th guard is a GRABBER (runs in, pistol-whips and steals, as above); the others are SHOOTERS: within
	-- ShootRange with a clear line they take a turn (at most ShootersPerTarget at once on one player), stop, raise the
	-- pistol (red laser for everyone: the warning) and fire a burst, one shot every ShotInterval; spread grows with the
	-- target's speed, so running dodges shots. Between bursts they hold a ring ShooterRing studs around the player.
	GrabberEvery = 3,
	ShootRange = 34, ShootMin = 8, ShootersPerTarget = 3,
	ShotDamage = 4, ShotInterval = 0.75, FirstShot = 0.56, -- FirstShot = the Shoot animation's Fire marker
	BurstTime = { 2.4, 3.4 }, BurstCooldown = { 1.4, 2.6 },
	ShotSpread = 2.5, ShotSpreadPerSpeed = 0.3, ShotSpreadMax = 9, -- degrees; + 0.3 per stud/s the target moves
	ShooterRing = { 16, 26 },
	-- raid 1, 2, 3, 4, 5+ of the game: every key here overrides the one above for that raid's guards
	Tiers = {
		{ Count = 6, Health = 60, Damage = 5, StealShare = 0.15, ShotDamage = 2, ShotInterval = 1.0, ShotSpread = 4, ShootersPerTarget = 1, BurstCooldown = { 2.2, 3.4 } },
		{ Count = 8, Health = 75, Damage = 6, StealShare = 0.2, ShotDamage = 2, ShotInterval = 0.9, ShotSpread = 3.5, ShootersPerTarget = 2, BurstCooldown = { 2.0, 3.0 } },
		{ Count = 10, Health = 90, Damage = 8, StealShare = 0.2, ShotDamage = 3, ShotInterval = 0.85, ShotSpread = 3, ShootersPerTarget = 2, BurstCooldown = { 1.8, 2.8 } },
		{ Count = 12, Health = 100, Damage = 10, StealShare = 0.25, ShotDamage = 3, ShotInterval = 0.8, ShotSpread = 2.5, ShootersPerTarget = 3, BurstCooldown = { 1.6, 2.6 } },
		{ Count = 14, Health = 115, Damage = 10, StealShare = 0.25, ShotDamage = 4, ShotInterval = 0.75, ShotSpread = 2.5, ShootersPerTarget = 3, BurstCooldown = { 1.4, 2.6 } },
	},
}

-- ===== juggernaut =====
EventConfig.Juggernaut = {
	Health = 1800, PerExtraPlayer = 0.6, -- x(1 + 0.6 per extra player in the game)
	Scale = 2.4, -- the old placeholder rig's scale; the user's PoliceJuggernaut model has its own (attribute ModelScale 4: ~12.5 studs)
	WalkSpeed = 9, EnragedSpeed = 12, EnrageAt = 0.5, EnragedCooldown = 0.7,
	-- dodge rule (LihFolk AoE telegraphs): radius <= walk speed x (wind-up - 0.25): 16 x 0.85 = 13.6 > 11
	-- Recover 1.0 (was 0.7): the HeavyGroundSlam clip needs about that long to stand back up (2026-11-16, police model)
	Slam = { Radius = 11, Damage = 25, WindUp = 1.1, Cooldown = 4.5, Knock = 70, Trigger = 9, Recover = 1.0 },
	Charge = { Damage = 22, WindUp = 1.1, Speed = 55, Length = 36, Width = 7, Cooldown = 9, MinDist = 14, MaxDist = 45, Knock = 80, Recover = 1.1 },
	-- FIRE (user 2026-11-16, "Sì, terzo attacco": the package's AreaSuppressiveFire): at a player Min-MaxDist away with a clear
	-- line it stops, a red zone of Radius appears on the player's spot for Lead seconds, then both guns fire for Duration:
	-- every Tick anyone inside takes Damage. Dodge rule: Radius <= 16 x (Lead - 0.25).
	Fire = { Radius = 11, Damage = 5, Tick = 0.25, Lead = 1.05, Duration = 1.667, Recover = 1.0, Cooldown = 8, MinDist = 10, MaxDist = 30 },
	-- STUN (user 2026-11-16, "Carica a vuoto"): a charge that hits nobody leaves it dazed for Duration, taking DamageMul.
	Stun = { Duration = 2.0, DamageMul = 2 },
	Gems = { PerPlayer = 80, Drops = 24 }, -- the KO showers every player in the game with gems
	-- How strong: by the minute of play it appears (user 2026-11-16: "scala in base a che punto sei del gameplay (se
	-- l'evento appare all'inizio risulta una boss fight piu semplice, in caso contrario è piu difficile)"). The tier with the
	-- highest From (seconds of play) not after now; its keys override the ones above (Slam / Charge key by key). Level 3 is
	-- the juggernaut as it was before the tiers. Dodge rule kept: slam radius <= 16 x (wind-up - 0.25). Gems = per player.
	Tiers = {
		{ From = 0, Health = 900, WalkSpeed = 8, EnragedSpeed = 10, EnragedCooldown = 0.8, Gems = 60,
			Slam = { Radius = 9, Damage = 15, WindUp = 1.3, Cooldown = 6 }, Charge = { Damage = 14, WindUp = 1.3, Speed = 45, Cooldown = 11 },
			Fire = { Radius = 9, Damage = 3, Lead = 1.25, Cooldown = 10 }, Stun = { Duration = 2.4 } },
		{ From = 45 * 60, Health = 1300, WalkSpeed = 8.5, EnragedSpeed = 11, EnragedCooldown = 0.75, Gems = 80,
			Slam = { Radius = 10, Damage = 20, WindUp = 1.2, Cooldown = 5.2 }, Charge = { Damage = 18, WindUp = 1.2, Speed = 50, Cooldown = 10 },
			Fire = { Radius = 10, Damage = 4, Lead = 1.15, Cooldown = 9 }, Stun = { Duration = 2.2 } },
		{ From = 60 * 60, Health = 1800, WalkSpeed = 9, EnragedSpeed = 12, EnragedCooldown = 0.7, Gems = 100,
			Slam = { Radius = 11, Damage = 25, WindUp = 1.1, Cooldown = 4.5 }, Charge = { Damage = 22, WindUp = 1.1, Speed = 55, Cooldown = 9 },
			Fire = { Radius = 11, Damage = 5, Lead = 1.05, Cooldown = 8 }, Stun = { Duration = 2.0 } },
		{ From = 75 * 60, Health = 2400, WalkSpeed = 10, EnragedSpeed = 13, EnragedCooldown = 0.65, Gems = 120,
			Slam = { Radius = 12, Damage = 30, WindUp = 1.0, Cooldown = 4 }, Charge = { Damage = 26, WindUp = 1.0, Speed = 60, Cooldown = 8 },
			Fire = { Radius = 12, Damage = 6, Lead = 1.0, Cooldown = 7 }, Stun = { Duration = 1.8 } },
	},
}

-- ===== entrance cutscenes (A, user 2026-11-17; record A-2026-11-17-events-balance-cutscenes) =====
-- "crei delle cutscene per quando inizia il raid: la scena taglia alla porta da dove dovrebbero entrare, che viene
-- sfondata dai poliziotti che raidano il posto. fai lo stesso con il juggernaut, il juggernaut sfonda la porta, fa un
-- ruggito e inizia a correre, le cutscene dovrebbe essere corte, chiare e fatte bene".
-- One GUARD ACCESS door per event (the server picks it): every enemy of that event comes through it. The times are
-- seconds from the cutscene's first frame. The server publishes that moment (EventState.CutAt, server time) and both
-- sides read the same numbers here, so every client shows the same moment (LihFolk: Multiplayer Cutscene Sync). The
-- enemies do nothing to the players before Length has passed. Camera, door and sounds: StarterPlayerScripts.EventCutscenes.
EventConfig.Cutscene = {
	Enabled = true, -- false: no camera cut; the door still bursts and the enemies still come through it
	Lead = 0.4, -- from the server's start to the first frame (time for the state to reach the clients)
	Grace = 0.35, -- the enemies wait this much longer than Length: a client sees the server, and ends its cutscene, a little late
	GuardRaid = {
		Length = 3.9,
		Knocks = { 0.6, 1.1 }, -- the door is hit from outside
		Breach = 1.65, -- it bursts; the first guard is in the doorway
	},
	Juggernaut = {
		Length = 6.1,
		Knocks = { 0.55, 1.25 },
		Breach = 1.95, -- its shield meets the door
		Roar = 2.8, RoarTime = 2.4, -- it stops RoarStop studs inside and plays the Roar clip
		Sprint = 5.25, -- then it runs down the room until Length
		RunSpeed = 16, SprintSpeed = 20, RoarStop = 9,
	},
	Door = { Back = 15, BossBack = 10 }, -- studs behind the door where the guards / the juggernaut appear (the guard room)
	-- Studio test loop (A, user 2026-11-17: "scatta la prima cutscene e 5 secondi dopo che finisce scatta l'altra"), on
	-- with the ReplicatedStorage attribute DevCutsceneLoop (see EventSystem): the first cutscene First s after somebody
	-- is in the game, the next one Gap s after each ends, in Order; the enemies are removed Clear s after their cutscene
	Loop = { First = 10, Gap = 5, Clear = 2.5, Order = { "GuardRaid", "Juggernaut" } },
}

-- ===== loot on the floor (a KO'd guard's sack, an out player's bag) =====
EventConfig.Loot = {
	Linger = 45, -- then it goes back to the vault mountain
	PickupRadius = 5,
}

-- ===== event music (user 2026-11-16: "per ogni evento aggiungi una musica coerente all'evento") =====
-- One Roblox-licensed APM Music track per event (Creator Store, APMOfficial), played by EventController's EventMusic: it
-- fades in when the event starts, loops while it lasts and fades out when it ends; the lounge playlist (A's
-- GameplayMusic) dips during the warning and goes silent under the track (LocalPlayer attribute MusicDuck). Gain levels
-- the tracks against each other: RMS measured 2026-11-16 (AudioAnalyzer, 4 points each) 0.128 / 0.215 / 0.216 / 0.166,
-- so each plays at ~0.13 like A's lounge tracks; Volume 0.3 (the lounge's is 0.2) keeps events ~1.5x more present.
-- Volume is the whole event music, in SoundService.Music.
EventConfig.Music = {
	Volume = 0.3,
	FadeIn = 1.2,
	FadeOut = 2.5,
	DuckWarn = 0.35, -- the lounge's level during the 10 s warning
	Tracks = {
		TokenRain = { Id = 9042125016, Gain = 1, Name = "Vegas Baby (a)", Source = "APM Music, Juice on Demand: Jazzed Up (glossy feel-good jazz band, 78 s)" },
		GemRain = { Id = 1839946917, Gain = 0.9, Name = "Crystal Shower", Source = "APM Music, Juice Music: Minimal Electronica (stylish synth pop, rising melodies, 170 s)" },
		GuardRaid = { Id = 9038872739, Gain = 0.9, Name = "F.b.i. Jet Rhythm And Brass", Source = "APM Music, Sonoton Vintage Series: Vintage Action Grooves (70s wah-wah and brass chase, 137 s)" },
		Juggernaut = { Id = 9039853271, Gain = 0.85, Name = "Leviathan D", Source = "APM Music, Rockshop: Metalworks (hybrid metal rock for extreme action, 131 s)" },
	},
} :: { Volume: number, FadeIn: number, FadeOut: number, DuckWarn: number, Tracks: { [string]: { Id: number, Gain: number, Name: string, Source: string, Start: number? } } }

-- ===== sounds: Roblox-licensed Creator Store audio (Pro Sound Effects / APM), plus the user's own coin sounds =====
export type SoundDef = { Ids: { string }, Volume: number, Speed: number?, Start: number?, Cut: number?, Source: string }
EventConfig.Sounds = {
	BossFire = { Ids = { "rbxassetid://9114716907", "rbxassetid://9114716927", "rbxassetid://9114689054" }, Volume = 0.55, Speed = 0.78, Cut = 0.3, Source = "Pro Sound Effects 9mm takes (as GuardShot), slowed for the juggernaut's guns" },
	WarnGood = { Ids = { "rbxassetid://9119222953" }, Volume = 0.5, Source = "Pro Sound Effects: Slot Machine 16 (SFX)" },
	WarnGuards = { Ids = { "rbxassetid://9125775930", "rbxassetid://9125776474" }, Volume = 0.45, Cut = 1.0, Source = "Pro Sound Effects: Police Whistle Long Short Various Versions 22 / 28 (SFX)" },
	WarnBoss = { Ids = { "rbxassetid://9114630843" }, Volume = 0.55, Source = "Pro Sound Effects: Gong Three Variations Non-Musical Crash 3 (SFX)" },
	StartGood = { Ids = { "rbxassetid://9119222212" }, Volume = 0.9, Start = 0.53, Source = "Pro Sound Effects: Slot Machine 9 (SFX), its ding at 0.53 s" }, -- (A, 2026-11-29 sound pass) was the jackpot jingle 9119220836 at 0.45
	TokenRain = { Ids = { "rbxassetid://95449607399192" }, Volume = 0.45, Source = "the user's CoinCascade (ReplicatedStorage.Assets.Sounds)" },
	TokenPickup = { Ids = { "rbxassetid://131274456707506" }, Volume = 0.4, Source = "the user's CoinChing (ReplicatedStorage.Assets.Sounds)" },
	GemPickup = { Ids = { "rbxassetid://9119937112", "rbxassetid://9119933506", "rbxassetid://9119931158" }, Volume = 0.45, Speed = 1.6, Source = "Pro Sound Effects: Tea Cup Impacts 14 / 13 / 2 (SFX), pitched up" },
	GuardSwing = { Ids = { "rbxassetid://9120972444", "rbxassetid://9120972323" }, Volume = 0.5, Speed = 0.9, Source = "Pro Sound Effects: Wood Whoosh Slicing Air Quick Swings 1 / 3 (SFX)" },
	PlayerHit = { Ids = { "rbxassetid://9113303299" }, Volume = 0.8, Source = "Pro Sound Effects: Baseball Bat Impacts 2 (SFX)" },
	Steal = { Ids = { "rbxassetid://9113727630", "rbxassetid://9113727467" }, Volume = 2.8, Starts = { 0, 0.23 }, Cut = 0.22, Source = "Pro Sound Effects: Cash Movement snaps (licensed; quiet files); was the user's ElevenLabs GrabRustle1 / 2" }, -- (A, 2026-11-29 sound pass) licence swap
	EnemyHit = { Ids = { "rbxassetid://9114126496" }, Volume = 0.35, Speed = 1.5, Source = "Pro Sound Effects: Dominoes Smack 18 (SFX), the hit-marker tick" },
	LootSpill = { Ids = { "rbxassetid://9113849583" }, Volume = 0.55, Source = "Pro Sound Effects: Coin Throws 2 (SFX)" },
	Slam = { Ids = { "rbxassetid://9116673439" }, Volume = 0.7, Cut = 1.6, Speed = 0.8, Source = "Pro Sound Effects: Metal Impact Hammer Hits On 5 Ft I-Beam 2 (SFX), lower" },
	ChargeUp = { Ids = { "rbxassetid://9125805579" }, Volume = 0.6, Speed = 0.8, Source = "Pro Sound Effects: Rising Whoosh Hissing Build Up Ascending Swoosh 2 (SFX)" },
	EventWon = { Ids = { "rbxassetid://9119221148" }, Volume = 0.5, Source = "Pro Sound Effects: Slot Machine 7 (SFX)" },
	PlayerOut = { Ids = { "rbxassetid://115055593775910" }, Volume = 0.5, Source = "APM: Downfall StingB" },
	-- the entrance cutscenes (A, 2026-11-17), played by EventCutscenes at the door / at the juggernaut
	-- (A, 2026-11-17) the four cutscene sounds. Start / Starts (one per id) = where the file's sound begins, measured: the
	-- files open with 0.09-0.28 s of silence and EventCutscenes starts past it, so a hit is heard with the picture.
	-- Voices = instances kept per id (EventCutscenes keeps them loaded; a new Sound per play started 0.3-0.4 s late).
	DoorKnock = { Ids = { "rbxassetid://9114129501" }, Volume = 0.8, Speed = 0.9, Start = 0.085, Voices = 2, Source = "Pro Sound Effects: Door Bang Rattle 7 (SFX): a bang on double doors" },
	DoorKnockHeavy = { Ids = { "rbxassetid://9113431245", "rbxassetid://9113431334" }, Volume = 0.95, Speed = 0.7, Starts = { 0.155, 0.25 }, Source = "Pro Sound Effects: Bicycle Tire Impact Metal Door 1 / 2 (SFX), slowed: the juggernaut's hits" },
	DoorBreach = { Ids = { "rbxassetid://9116546358" }, Volume = 0.9, Start = 0.25, Cut = 3.15, Source = "Pro Sound Effects: Metal Crash 3 (SFX): huge impact, debris scattering (Start skips its light first crack: the crash lands on the breach)" },
	BossRoar = { Ids = { "rbxassetid://9113987603" }, Volume = 2, Start = 0.58, Cut = 3.0, Source = "Pro Sound Effects: Creature Vocal Giant Crab Monster Roars 1 (SFX): a deep roar that builds for 2.3 s (user 2026-11-17: louder and longer; measured deeper and stronger than the first one, 9113985445)" },
	GuardShot = { Ids = { "rbxassetid://9114716907", "rbxassetid://9114716927", "rbxassetid://9114689054" }, Volume = 0.45, Cut = 0.3, Speed = 1.05, Source = "Pro Sound Effects: Gun Live Ammunition 302 / 202, Gun 9 Mm 302 (SFX) (the casino pistol's takes)" },
}

-- ===== the GUARD RAID's sounds, softer (A, 2026-12-03, record A-2026-12-03-eight-item-list) =====
-- User: "make sounds less loud and allarming, unboost some basses on that", then "just the raid sounds for now". While a
-- GUARD RAID is on (EventState Event, from its warning), the sounds below play at Volume x their own and through a bass
-- cut (EqualizerSoundEffect gains, dB), and so does the raid's siren (x Siren).
-- (A, 2026-12-04, record A-2026-12-04-sound-mix; user: "anche juggernaut") the JUGGERNAUT gets the same: Events lists
-- the events this applies to; Sounds holds both events' own sounds (DoorBreach and PlayerHit play in both).
EventConfig.RaidSoft = {
	Volume = 0.65,
	Siren = 0.6,
	LowGain = -10, MidGain = -2, HighGain = 0,
	Events = { GuardRaid = true, Juggernaut = true },
	Sounds = {
		WarnGuards = true, DoorKnock = true, DoorBreach = true, GuardShot = true, GuardSwing = true, PlayerHit = true,
		WarnBoss = true, BossFire = true, BossRoar = true, Slam = true, ChargeUp = true, DoorKnockHeavy = true,
	},
}

-- ===== rewards for a won raid or juggernaut (A, 2026-12-03, record A-2026-12-03-eight-item-list) =====
-- User: "buff juggernaut and police raids buffs/add them like walk speed, grab speed, grab amount, and make them scale 20%
-- stronger each every time each comes back". Answers: the players get them as a reward, 3 minutes per win. Every player
-- in the game when the event is won (LifeSystem.ActivePlayers) gets for Duration s: walk speed x (1 + Walk), every grab's
-- wait / (1 + GrabSpeed), and GrabAmount more items per take (extra items, as the talents give them). The n-th time that
-- event comes in the match: x Growth^(n - 1). A raid's and the juggernaut's add up while both last, each at most Cap.
-- Run by ServerScriptService/EventBuffService.
EventConfig.Buffs = {
	Duration = 180,
	Growth = 1.2,
	Cap = 0.6,
	GuardRaid = { Walk = 0.10, GrabSpeed = 0.10, GrabAmount = 0.10 },
	Juggernaut = { Walk = 0.20, GrabSpeed = 0.20, GrabAmount = 0.20 },
}

return EventConfig
