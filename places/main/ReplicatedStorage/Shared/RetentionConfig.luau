--!strict
-- RetentionConfig (Agent A, 2026-12-12, record A-2026-12-12-retention-acquisition-prompts; user: "applica tutto, fallo in modo
-- non estremamente disturbante ... tramite pop up ben fatti", then "per aver messo il gioco tra i preferiti dai buff
-- temporanei e fallo anche sapere nel pop up"; vault note "Weekend Heist - Social Prompts"). The numbers of the retention
-- touches: the nudge cards (Shared/NudgeCard, StarterPlayerScripts/SocialPromptClient), playtime gifts (the heist's
-- HeistGifts since 2026-12-15), the favorite buff,
-- the friend crew bonus, referral rewards and WEEKEND RUSH (ServerScriptService/Systems/Retention,
-- StarterPlayerScripts/RetentionClient). Change a number here; nothing else needs to move.

local RetentionConfig = {}

-- the slide-in card: on screen this long (s) unless pressed or closed
RetentionConfig.Card = {
	Seconds = 12,
}

-- favoriting the game (Roblox's own favorite prompt, from the card): a token buff once per account, counted only while
-- in a heist (paused in the lobby). Also given to players who had favorited before.
RetentionConfig.Favorite = {
	TokenBonus = 0.25, -- +25% tokens
	Seconds = 15 * 60, -- of heist time
}

-- Roblox friends in the same heist crew: tokens +PerFriend per friend, at most Max
RetentionConfig.FriendBonus = {
	PerFriend = 0.10,
	Max = 0.30,
}

-- playtime gifts: gems at these minutes of active play per UTC day (claimed by themselves).
-- (A, 2026-12-15, record A-2026-12-15-playtime-gifts) retired: the heist's playtime gifts below replace them (user: "Ogni
-- partita"). Empty Minutes = no daily gift: Systems/Retention publishes no GiftAt, RetentionClient's chip stays hidden.
-- The ladder was Minutes { 2, 5, 8, 12, 20 }, Gems { 5, 10, 10, 20, 25 }.
RetentionConfig.Gifts = {
	Minutes = {},
	Gems = {},
	IdleAfter = 90, -- s without moving: the clock stops
}

-- (A, 2026-12-15, record A-2026-12-15-playtime-gifts; user: "fai piccola icona per il gift, con regali graduali in base al
-- play time fino ad arrivare a mezz'ora", "Ogni partita", "oltre ad a anche cose come ampliazione zaino, presa di tot.
-- percento non troppo poco", mockups approved "Approve, build them") the heist's playtime gifts (Systems/PlaytimeGifts,
-- StarterPlayerScripts/GiftClient, the buff tray PerkBadges): 8 gifts at Minute minutes of active play in the heist,
-- restarting every heist. Kinds: Tokens = Minutes minutes of this player's income now (at least TokenFloor); Grab = every
-- grab takes Add more items until the heist ends; Gems = earned gems (x2 with the 2x GEMS pass and WEEKEND RUSH); Bag = the
-- bag holds Add more until the heist ends (never the hands, like the talent); X2 = 2x tokens for Seconds of heist play;
-- Big = Gems + Minutes minutes of income. IdleAfter = s without moving 1 stud: the clock stops; OpenAfter = s a gift the
-- client has not opened waits before the server gives it anyway.
RetentionConfig.HeistGifts = {
	IdleAfter = 90,
	OpenAfter = 6,
	TokenFloor = 300,
	-- (A, 2026-12-17, record A-2026-12-16-fix-gifts; readiness S9 / balance 1) crews end sooner: each minute x
	-- CrewScale[crew size] x DifficultyScale[Difficulty] (at most 1, rounded, each gift a minute after the one before), so
	-- gift 8 comes at 30 / 21 / 18 / 18 min for 1-4 players on NORMAL (sim: crews end 27-29% sooner than with no gifts,
	-- solo unchanged). On the win the gifts not opened yet give their gems if the player's clock reached FinishShare of
	-- gift 8's time (no AFK farming)
	CrewScale = { 1, 0.7, 0.6, 0.6 },
	DifficultyScale = { Normal = 1, Hard = 1.15, Impossible = 1.2 },
	FinishShare = 0.5,
	Ladder = {
		{ Minute = 1, Kind = "Tokens", Minutes = 1 },
		{ Minute = 3, Kind = "Grab", Add = 0.15 }, -- (A, 2026-12-17, record A-2026-12-17-rebalance-length) Grab / Bag were 0.25
		{ Minute = 5, Kind = "Gems", Gems = 10 },
		{ Minute = 8, Kind = "Bag", Add = 0.15 },
		{ Minute = 12, Kind = "X2", Seconds = 180 },
		{ Minute = 17, Kind = "Grab", Add = 0.15 },
		{ Minute = 23, Kind = "Bag", Add = 0.15 },
		{ Minute = 30, Kind = "Big", Gems = 30, Minutes = 2 },
	},
}

-- Roblox referral rewards (Creator Hub > Engagement > Referral Rewards must say the same): a new player who arrived from a
-- friend's invite gets NewPlayerGems once the tutorial is done AND PlaySeconds of active play are reached (real play, not
-- a skipped tutorial: review 2026-12-12, vault "Friend Invites Referrals and Experience Invites"); that friend gets
-- InviterGems for each such player, at most InviterCap players ever
RetentionConfig.Referral = {
	NewPlayerGems = 50,
	InviterGems = 100,
	InviterCap = 5,
	PlaySeconds = 600,
}

-- WEEKEND RUSH: Saturday 00:00 to Monday 00:00 UTC, gems earned in heists x GemMultiplier (not bought gems, not the daily
-- reward). The lobby chip shows from ShowBefore s before it starts.
RetentionConfig.Weekend = {
	GemMultiplier = 2,
	ShowBefore = 24 * 3600,
}

-- the thumbs-up line on the VICTORY screen (no reward of any kind): from the player's FromWin-th won heist
RetentionConfig.Like = {
	FromWin = 2,
}

-- a Roblox notification when tomorrow's daily reward is ready (Open Cloud). Dormant until the owner fills these in:
-- Secret = the experience Secret's name holding an Open Cloud API key with user.user-notification:write; MessageId = the
-- notification string's id (Creator Dashboard > Engagement > Notifications). Roblox delivers only to opted-in players.
RetentionConfig.Notify = {
	Enabled = false,
	Secret = "",
	MessageId = "",
}

-- the moments the cards come at (server SocialPrompts): the TOMORROW card after the first finished heist, the INVITE card
-- from the second; each at most once per UTC day
-- (A, 2026-12-22, record A-2026-12-22-social-popups; user approved) TOMORROW also with no finished heist, for a player who
-- left it early: from TomorrowAfterPlay s of active play today (Retention's GiftPlay)
RetentionConfig.Lobby = {
	TomorrowFromHeists = 1,
	TomorrowAfterPlay = 300,
	InviteFromHeists = 2,
}
-- (A, 2026-12-14, record A-2026-12-14-in-match-social-prompts; user: "these shouldnt be shown only one time for game, maybe
-- itd be a good idea to show them in rotation every tot time, Favorites, Invite friends, Rate the game"; 6 min chosen with
-- the mockups) the heist's rotating card (StarterPlayerScripts/SocialPromptClient, ServerScriptService/SocialPrompts):
-- after First s of calm heist play, then every Every s, the next kind in Order this player can have (Favorite: the game
-- not a favorite yet; Invite: Roblox lets them invite; Rate: Roblox's rating prompt, once per UTC day, no reward of any
-- kind). A card closed with its X does not come back in that heist.
-- (A, 2026-12-22, record A-2026-12-22-social-popups; user: "puoi aggiungere promemoria evento"; mockups approved 2026-12-22)
-- Event first: the reminder of the soonest Roblox event this player has not answered (once per UTC day), in the place of
-- the second favorite ask; Favorite comes last now (the tutorial's favorite card stays)
RetentionConfig.Rotation = {
	First = 180,
	Every = 360,
	Order = { "Event", "Invite", "Rate", "Favorite" },
	-- (A, 2026-12-22; user approved: the like card after the first tool, in the place of that heist's invite) Rate comes on its
	-- own at the first tool bought in the heist after the tutorial: from From s of calm play, Gap s or more after another
	-- rotating card (the 3-card cap and once per UTC day stay); the next kind then waits Every s, and Invite leaves this heist
	AfterTool = { From = 180, Gap = 120 },
}

-- (A, 2026-12-14; user: "la comeback tomorrow e bring your crew secondo me dovrebbero apparire anche quando premi esc in modo
-- che si veda in una buona maniera nello sfondo") the two tall cards beside Roblox's Esc menu (Shared/NudgeCard.sides):
-- MenuWidth = the menu's centred panel, px (measured 840 at a 1269x764 window, 2026-12-14); after the menu closes they
-- stay Linger s, clickable, when it was open MinOpen s or more
RetentionConfig.EscCards = {
	MenuWidth = 840,
	Linger = 6,
	MinOpen = 0.4,
}

return RetentionConfig
