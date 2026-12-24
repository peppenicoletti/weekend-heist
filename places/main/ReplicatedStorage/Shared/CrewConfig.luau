--!strict
-- CrewConfig (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault note "Weekend Heist - Video Tips", ideas 4
-- and 5): the revive, the crew awards on the results screen, the daily first-win bonus and the badges.
--   * server: Systems/LifeSystem (downed + revive), Systems/CrewStats (per-player stats, awards, daily bonus, gems banked),
--     Systems/Badges, all started by ServerScriptService/CrewService; EndingService gives the awards and the daily bonus.
--   * client: StarterPlayerScripts/CrewClient (the downed screen, the revive markers, the "gems banked" toast) and
--     Shared/ResultsPanel (the CREW block and INVITE FRIENDS on the VICTORY screen).

local CrewConfig = {}

-- Revive (user 2026-11-22: "Entro 30 s, tieni E 4 s"). A knock-out while a teammate is still up leaves the player DOWNED
-- for DownedSeconds: flat on the floor, ignored by the enemies, unable to grab. A teammate within Range holds the prompt
-- for HoldSeconds and brings them back with ReviveHealth of their max health (and Immune s of protection). Nobody
-- comes in time (or the whole crew is down): the knock-out goes on as before (an extra life on HARD / IMPOSSIBLE, else
-- out). Alone: no downed state, as before.
CrewConfig.Revive = {
	Enabled = true,
	DownedSeconds = 30,
	HoldSeconds = 4,
	Range = 8, -- studs (the prompt's MaxActivationDistance)
	ReviveHealth = 0.5, -- of MaxHealth
	Immune = 2, -- s of a hidden ForceField after the revive
	ActionText = "Revive",
}

-- (Agent A, 2026-11-29, record A-2026-11-29-robux-revive; user: "puoi anche aggiungere un opzione a robux per resuscitare
-- se si muore?", then: 25 R$, at most 3 a heist, up on the spot with full health, the bag and a 5 s shield, 10 s on screen,
-- also while a teammate could revive) the Robux REVIVE (RobuxShopConfig key "Revive"): Systems/ReviveShop sells it,
-- Systems/LifeSystem holds the knock-out, StarterPlayerScripts/ReviveClient draws the card.
CrewConfig.RobuxRevive = {
	Enabled = true,
	Key = "Revive", -- the RobuxShopConfig item
	OfferSeconds = 10, -- nobody up to revive: the knock-out waits this long for the purchase (alone: the GAME OVER too)
	MaxPerHeist = 3, -- revives per player per heist (bought or saved)
	Shield = 5, -- s of a visible ForceField after the revive
	PayHold = 60, -- s the knock-out may wait while Roblox's purchase window is open (past the first opening)
	ReceiptWait = 20, -- s it waits for the receipt after Roblox says "bought"
	CreditDelay = 1, -- s after a knock-out before a saved revive gets the player up
	-- (Agent A, 2026-12-17, record A-2026-12-16-fix-free-revive; readiness S7, user-approved mockup) the first knock-down of a
	-- player's first heist (career HeistsPlayed 0) is a free revive: card FREE REVIVE! (no Robux, no countdown), up after
	-- AutoSeconds or on GET UP; saved per account as the PlayerData Seen flag Flag (a rejoin never gets it again); not
	-- counted in MaxPerHeist
	FreeFirst = { Enabled = true, AutoSeconds = 3, Flag = "FreeRevive1" },
}

-- Awards on the VICTORY screen (user 2026-11-22: "li puoi mettere tutti ma con bonus minori in base all'importanza"):
-- only for a crew of AwardsMinCrew or more. Each goes to the player with the highest Stat (ties: all of them; nobody
-- with 0). Gems: a small bonus, x the difficulty's gem multiplier, given at the win.
CrewConfig.AwardsMinCrew = 2
CrewConfig.Awards = {
	{ Id = "Carrier", Name = "TOP CARRIER", Stat = "Carried", Gems = 20 }, -- the most cash burned (the goal of the game)
	{ Id = "Lifesaver", Name = "LIFESAVER", Stat = "Revives", Gems = 15 }, -- the most teammates revived
	{ Id = "GuardBreaker", Name = "GUARD BREAKER", Stat = "KOs", Gems = 10 }, -- the most enemies knocked out (a hit counts)
	{ Id = "Grabber", Name = "TOP GRABBER", Stat = "Grabbed", Gems = 5 }, -- the most items grabbed from the mountain
}

-- The first win of each UTC day (user 2026-11-22: "Bonus prima vittoria"): DailyBonus x the gems this player earned in
-- the match (rewards only: gems bought with Robux do not count), at least DailyMin, after the win bonus. Saved per account
-- (PlayerData DailyWin = the UTC day number).
CrewConfig.DailyBonus = 0.5
CrewConfig.DailyMin = 10
CrewConfig.DailyMax = 250 -- (a cap: an odd gem count can never pay a huge bonus)

-- Badges (experience 10775919550; created by Agent A through Open Cloud, 5 free a UTC day, art in the repo at
-- assets/ui/badges). 0 = not created yet: nothing is awarded for it.
CrewConfig.Badges = {
	Tutorial = 3442850205660181, -- "Heist School": finished the tutorial
	FirstBurn = 1869978089597261, -- "Up in Smoke": burned cash for the first time
	FirstTool = 2424442645475197, -- "Tooled Up": bought a tool
	BlackMarket = 2734254089155940, -- "Black Market Client": unlocked a Black Market item
	Revive = 1414525902140622, -- "Lifesaver": revived a teammate
	WinNormal = 940188750128672, -- "Weekend Done": won a heist on NORMAL
	WinHard = 647418631264952, -- "Hard Weekend": won on HARD
	WinImpossible = 3411117000053344, -- "Impossible Weekend": won on IMPOSSIBLE
	FullCrew = 1883139828354500, -- "Full Crew": won with a crew of 4
}

return CrewConfig
