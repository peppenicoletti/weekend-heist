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
EventConfig.FirstAt = 7 * 60
EventConfig.Interval = { 7 * 60, 8 * 60 } -- then one every 7-8 minutes (random in between)
EventConfig.Warning = 10 -- countdown banner before an event starts
EventConfig.AfterBad = 60 -- the next event comes at least this long after a bad one ends (they have no timer)
EventConfig.GoodFirst = 2 -- the first events are always good
EventConfig.NegativeNeedsWeapon = true -- a bad event only comes once a player in the game owns a weapon

export type EventDef = { Name: string, Good: boolean, Weight: number, From: number?, Desc: string, Color: string }
EventConfig.Events = {
	TokenRain = { Name = "TOKEN RAIN", Good = true, Weight = 1, Desc = "Run over the falling tokens!", Color = "gold" },
	GemRain = { Name = "GEM RAIN", Good = true, Weight = 1, Desc = "Run over the falling gems!", Color = "blue" },
	GuardRaid = { Name = "GUARD RAID", Good = false, Weight = 1, From = 15 * 60, Desc = "Guards want your money back!", Color = "red" },
	Juggernaut = { Name = "JUGGERNAUT", Good = false, Weight = 1, From = 35 * 60, Desc = "Take it down!", Color = "purple" },
} :: { [string]: EventDef }
EventConfig.Order = { "TokenRain", "GemRain", "GuardRaid", "Juggernaut" }

-- ===== rains (personal: every player gets their own drops around them) =====
EventConfig.Rain = {
	Duration = 20, -- seconds the drops keep coming
	Linger = 14, -- seconds a landed drop stays after the last one fell
	Fall = 1.3, -- seconds from the sky to the floor
	Radius = { 7, 44 }, -- studs around the player
	Magnet = 6.5, -- the client pulls a landed drop in from this close
	ServerReach = 11, -- the server accepts a pickup within this many studs of the drop (magnet + latency)
	Tokens = {
		Drops = 36,
		IncomeMinutes = 1.25, -- a rain is worth this many minutes of the game's average income so far (x Token Bonus)
		Min = 150, -- never less than this, in total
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
	KoTokens = 10, -- to every player who hit that guard (was 25 with 3 guards: 12-15 guards keep a raid at ~120-150 tokens)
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
		GemRain = { Id = 1839946917, Gain = 0.6, Name = "Crystal Shower", Source = "APM Music, Juice Music: Minimal Electronica (stylish synth pop, rising melodies, 170 s)" },
		GuardRaid = { Id = 9038872739, Gain = 0.6, Name = "F.b.i. Jet Rhythm And Brass", Source = "APM Music, Sonoton Vintage Series: Vintage Action Grooves (70s wah-wah and brass chase, 137 s)" },
		Juggernaut = { Id = 9039853271, Gain = 0.78, Name = "Leviathan D", Source = "APM Music, Rockshop: Metalworks (hybrid metal rock for extreme action, 131 s)" },
	},
} :: { Volume: number, FadeIn: number, FadeOut: number, DuckWarn: number, Tracks: { [string]: { Id: number, Gain: number, Name: string, Source: string, Start: number? } } }

-- ===== sounds: Roblox-licensed Creator Store audio (Pro Sound Effects / APM), plus the user's own coin sounds =====
export type SoundDef = { Ids: { string }, Volume: number, Speed: number?, Start: number?, Cut: number?, Source: string }
EventConfig.Sounds = {
	BossFire = { Ids = { "rbxassetid://9114716907", "rbxassetid://9114716927", "rbxassetid://9114689054" }, Volume = 0.55, Speed = 0.78, Cut = 0.3, Source = "Pro Sound Effects 9mm takes (as GuardShot), slowed for the juggernaut's guns" },
	WarnGood = { Ids = { "rbxassetid://9119222953" }, Volume = 0.5, Source = "Pro Sound Effects: Slot Machine 16 (SFX)" },
	WarnGuards = { Ids = { "rbxassetid://9125775930", "rbxassetid://9125776474" }, Volume = 0.6, Source = "Pro Sound Effects: Police Whistle Long Short Various Versions 22 / 28 (SFX)" },
	WarnBoss = { Ids = { "rbxassetid://9114630843" }, Volume = 0.55, Source = "Pro Sound Effects: Gong Three Variations Non-Musical Crash 3 (SFX)" },
	StartGood = { Ids = { "rbxassetid://9119220836" }, Volume = 0.45, Source = "Pro Sound Effects: Slot Machine 3 (SFX)" },
	TokenRain = { Ids = { "rbxassetid://95449607399192" }, Volume = 0.45, Source = "the user's CoinCascade (ReplicatedStorage.Assets.Sounds)" },
	TokenPickup = { Ids = { "rbxassetid://131274456707506" }, Volume = 0.4, Source = "the user's CoinChing (ReplicatedStorage.Assets.Sounds)" },
	GemPickup = { Ids = { "rbxassetid://9119937112", "rbxassetid://9119933506", "rbxassetid://9119931158" }, Volume = 0.45, Speed = 1.6, Source = "Pro Sound Effects: Tea Cup Impacts 14 / 13 / 2 (SFX), pitched up" },
	GuardSwing = { Ids = { "rbxassetid://9120972444", "rbxassetid://9120972323" }, Volume = 0.5, Speed = 0.9, Source = "Pro Sound Effects: Wood Whoosh Slicing Air Quick Swings 1 / 3 (SFX)" },
	PlayerHit = { Ids = { "rbxassetid://9113303299" }, Volume = 0.8, Source = "Pro Sound Effects: Baseball Bat Impacts 2 (SFX)" },
	Steal = { Ids = { "rbxassetid://103708510171982", "rbxassetid://103396854126660" }, Volume = 0.6, Source = "the user's GrabRustle1 / 2 (ReplicatedStorage.Assets.Sounds)" },
	EnemyHit = { Ids = { "rbxassetid://9114126496" }, Volume = 0.35, Speed = 1.5, Source = "Pro Sound Effects: Dominoes Smack 18 (SFX), the hit-marker tick" },
	LootSpill = { Ids = { "rbxassetid://9113849583" }, Volume = 0.55, Source = "Pro Sound Effects: Coin Throws 2 (SFX)" },
	Slam = { Ids = { "rbxassetid://9116673439" }, Volume = 0.7, Cut = 1.6, Speed = 0.8, Source = "Pro Sound Effects: Metal Impact Hammer Hits On 5 Ft I-Beam 2 (SFX), lower" },
	ChargeUp = { Ids = { "rbxassetid://9125805579" }, Volume = 0.6, Speed = 0.8, Source = "Pro Sound Effects: Rising Whoosh Hissing Build Up Ascending Swoosh 2 (SFX)" },
	EventWon = { Ids = { "rbxassetid://9119221148" }, Volume = 0.5, Source = "Pro Sound Effects: Slot Machine 7 (SFX)" },
	PlayerOut = { Ids = { "rbxassetid://115055593775910" }, Volume = 0.5, Source = "APM: Downfall StingB" },
	GuardShot = { Ids = { "rbxassetid://9114716907", "rbxassetid://9114716927", "rbxassetid://9114689054" }, Volume = 0.45, Cut = 0.3, Speed = 1.05, Source = "Pro Sound Effects: Gun Live Ammunition 302 / 202, Gun 9 Mm 302 (SFX) (the casino pistol's takes)" },
}

return EventConfig
