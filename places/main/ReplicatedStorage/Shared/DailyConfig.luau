--!strict
-- DailyConfig (Agent B, 2026-11-28, record B-2026-11-28-daily-rewards): the 7-day daily reward.
-- User 2026-11-28: "fai un bel daily reward ... una bella ui con delle animazioni ... un tasto (solo per la lobby) in alto
-- a destra ... si devono aprire in automatico la prima volta al giorno in cui entra il player".
--   * One claim per UTC day, in the lobby. The streak climbs Day 1 -> Day 7, then starts again at Day 1. One missed day is
--     forgiven; two or more start again at Day 1 (PlayerData.DailyState / ClaimDaily, field DailyReward).
--   * Tokens become TokenCredit (paid at the next heist's start), BoostMinutes are 2x tokens time, Spins are LUCKY WHEEL
--     spins, Gems go to the account (never doubled).
--   * Server: ServerScriptService/DailyService. Window, lobby button, auto-open: StarterPlayerScripts/DailyClient.

local DailyConfig = {}

DailyConfig.Days = {
	{ Gems = 20 },
	{ Tokens = 50000 },
	{ Spins = 1 },
	{ BoostMinutes = 15 },
	{ Gems = 60 },
	{ Tokens = 150000 },
	{ Gems = 150, Spins = 2, BoostMinutes = 30 },
} :: { { [string]: number } }

-- how each day shows on its card: UiIcons picture, big text, small text, FolkStudUI palette name
DailyConfig.Show = {
	{ Icon = "gem", Text = "20", Sub = "GEMS", Color = "blue" },
	{ Icon = "chipStack", Text = "50K", Sub = "TOKENS", Color = "gold" },
	{ Icon = "ticket", Text = "1", Sub = "WHEEL SPIN", Color = "lime" },
	{ Icon = "tokenBonus", Text = "15 MIN", Sub = "2x TOKENS", Color = "purple" },
	{ Icon = "gemPouch", Text = "60", Sub = "GEMS", Color = "blue" },
	{ Icon = "chipCase", Text = "150K", Sub = "TOKENS", Color = "orange" },
	{ Icon = "gemChest", Text = "MEGA PRIZE", Sub = "150 GEMS + 2 SPINS + 2x 30 MIN", Color = "jackpot" },
}

DailyConfig.AutoOpenDelay = 2.0 -- s after reaching the lobby before the window opens by itself

return DailyConfig
