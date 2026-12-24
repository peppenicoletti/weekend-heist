--!strict
-- IdealMatch (Agent A, 2026-12-13, record A-2026-12-13-play-stats-ideal-match; user: "cosi possiamo assicurarci che i
-- player giochino la 'partita ideale' che intendiamo noi", plan approved the same day; vault note "Weekend Heist -
-- Analytics", ## Play stats and the ideal match): the ideal match that ServerScriptService/PlayStatsService compares each
-- player with (the Play_Pace verdict). Server only, data only.
--   * The numbers are ESTIMATES from the balance sim's balanced player (repo tools/balance: econ_v6_sim through
--     zA_die_cut option A = the 2026-12-12 economy, first world event at 6 min, crew of 4 through zA_length.crew4),
--     difficulty Normal, without the tutorial. They are not measurements.
--   * When the economy changes, run the sim again and change the minutes here: the event names and fields stay the same, so
--     the Creator Hub charts go on (only the verdicts move).

local IdealMatch = {}

-- the ladder tools the verdict follows, in buy order (ToolConfig; the Jackpot Gauntlet is left out: the sim stops at the Chip)
IdealMatch.Order = { "CashBucket", "LuckyDie", "BillRake", "BandMagnet", "IndustrialVacuum", "DominoChip" }

-- minutes into the heist at which the balanced player owns each tool, by crew size
IdealMatch.ToolMinutes = {
	[1] = { CashBucket = 3.1, LuckyDie = 6.9, BillRake = 11.8, BandMagnet = 20.6, IndustrialVacuum = 32.5, DominoChip = 49.8 },
	[2] = { CashBucket = 1.6, LuckyDie = 4.2, BillRake = 7.2, BandMagnet = 12.2, IndustrialVacuum = 19.2, DominoChip = 31.1 },
	[3] = { CashBucket = 1.6, LuckyDie = 3.5, BillRake = 6.0, BandMagnet = 10.1, IndustrialVacuum = 14.2, DominoChip = 24.1 },
	[4] = { CashBucket = 1.7, LuckyDie = 3.6, BillRake = 5.6, BandMagnet = 9.9, IndustrialVacuum = 13.9, DominoChip = 23.5 },
} :: { [number]: { [string]: number } }

-- the verdict at a checkpoint (minutes counted without the time spent in the tutorial):
--   Ahead: more tools than the ideal at this minute; OnTrack: every tool whose ideal minute x Behind has passed;
--   Behind: a tool missing past its ideal minute x Behind; Idle: no grab, burn or purchase for IdleSeconds;
--   Tutorial: the tutorial still runs; Out: knocked out of the heist (a spectator).
IdealMatch.Behind = 1.5
IdealMatch.IdleSeconds = 120

-- Play_IdleMin counts the seconds of a gap with no grab, burn or purchase past its first IdleCount seconds
IdealMatch.IdleCount = 30

-- minutes into the player's heist when the counts are sent (labels "02m" ... "45m")
IdealMatch.Checkpoints = { 2, 5, 10, 15, 20, 30, 45 }

-- Reference only (no code reads it): the balanced player's counts at the checkpoints, solo / crew of 2, to set beside the
-- Creator Hub's averages. Trips = deposits into the burn machines (Play_Burns); buys = every token purchase, upgrade
-- levels included (Play_Buys); vault = % burned by the crew (Play_Vault).
IdealMatch.Reference = {
	Solo = {
		Trips = { [2] = 3, [5] = 8, [10] = 19, [15] = 30, [20] = 39, [30] = 60, [45] = 85 },
		Buys = { [2] = 3, [5] = 15, [10] = 35, [15] = 48, [20] = 53, [30] = 75, [45] = 93 },
		Vault = { [10] = 0.3, [20] = 1.7, [30] = 8.4, [45] = 26.6 },
		EndMinutes = 56,
		BurnSpeedLevels = { 5.9, 10.4, 25.0, 29.5, 43.8, 48.3 }, -- HOT MACHINES levels 2-7, minutes
		BaseballBat = 8.7,
	},
	Duo = {
		Trips = { [2] = 1.5, [5] = 4, [10] = 13, [15] = 22.5, [20] = 31, [30] = 48 },
		Buys = { [2] = 9, [5] = 32, [10] = 49, [15] = 70, [20] = 77, [30] = 94 },
		Vault = { [10] = 0.9, [20] = 10.5, [30] = 39.6 },
		EndMinutes = 35,
		BaseballBat = 5.5,
	},
	EndMinutes = { 56, 35, 27.6, 26.4 }, -- crew of 1 / 2 / 3 / 4
	TripEverySeconds = 30, -- median gap between two deposits of one player (28 s solo, 34 s crew of 2)
}

return IdealMatch
