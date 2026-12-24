--!strict
-- QuestConfig (Agent A, 2026-11-22, records A-2026-11-22-quests and A-2026-11-22-quests-v2; vault note "Weekend Heist -
-- Crew and Rewards", Quests): the heist's quests, one at a time in a slim strip top right (StarterPlayerScripts/
-- QuestClient), run by Systems/QuestSystem. Nothing is saved: they are the match's.
--   * Until the player owns GrindAfter (the Croupier Paddle, the tool after the Hand): "next purchase" quests (the
--     purchase Shared/Advisor recommends now).
--   * Then (user 2026-11-22, v2): grind quests in turn (Grind.Order): earn N tokens, fill your bag N times, burn N bundles
--     of cash, grab N gold bars or diamonds. Each is sized when it starts to about Grind.Minutes of play with the tool the
--     player has ("magari 5 minuti l'una in base a dove si e arrivati"), so the numbers grow as the match goes on.
--   * "Buy the X" for a few tools only (ToolQuests), when the match reaches the minute that tool is expected (the x1.37
--     economy's simulation, per crew size, a little before the purchase), after the quest in progress; skipped when the
--     player already owns it.
--   * Vault milestones (crew-wide share of the vault's items burned) take over from MilestoneLead before their share
--     ("quando e al 20% circa bruciato ... dovrebbe essere arrivato alla quest del arrivare al 25%"); the quest they
--     interrupt comes back after them.
--   * (A, 2026-12-12) after GrindAfter, "Buy the X" for the next tool or bag in turn up to Ladder (below), every heist.
--   * Rewards in turn (BuyRewards): tokens back (a share of what the purchase cost, or of what the grind quest's minutes
--     earn), a few gems, small boosts for the rest of the match with a cap.

local QuestConfig = {}

QuestConfig.Enabled = true
QuestConfig.GrindAfter = "CashBucket" -- owning it ends the "next purchase" quests and starts the grind quests (the first
-- tool bought since 2026-11-24, when the Croupier Paddle left the game; was "CroupierPaddle")
QuestConfig.MilestoneLead = 0.05 -- a milestone takes over from 5 points before its share (the 25% quest from 20%)

-- crew-wide: the share of the vault burned, in bag spots like the HUD's LOOTED (LoopState BurnedSpots / TotalSpots; A,
-- 2026-11-28: was items)
-- (B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar) Share is now the number the HUD's LOOTED shows / 100 (the
-- quest and LOOTED read the same %): QuestSystem.burnedShare. That number runs ahead of the real share (Shared/
-- LootedDisplay: shown 50 / 75 / 90 = about 21% / 52% / 79% of the vault really gone), so the milestones moved from
-- 25 / 50 / 75 to 50 / 75 / 90 to keep their old timing (they came at 25% / 50% / 75% burned).
QuestConfig.Milestones = {
	{ Share = 0.50, Gems = 10, Boost = "Walk" },
	{ Share = 0.75, Gems = 15, Boost = "Burn" },
	{ Share = 0.90, Gems = 20, Boost = "Token" },
}

-- the grind quests. Minutes: the play a quest is sized to, from the Paddle (tool 2) to the last tool (10), in between by
-- the tool's number. Its numbers come from the tool's money per second in the x1.37 simulation (Economy.Tools[id].Cash,
-- walking and burning included): Earn = its tokens, Burn = its bundles (money / BundleValue), Fill = full bags (money of
-- a full bag: capacity x SpotValue for the tool's lift), Collect = its gold bars (GoldShare of the money, GoldValue each).
QuestConfig.Grind = {
	Order = { "Earn", "Fill", "Burn", "Collect" },
	Minutes = { 4.5, 6 },
	SpotValue = { [1] = 2, [5] = 2.8, [25] = 4.5, [100] = 7 }, -- $ a bag spot holds on average, by the tool's lift
	Fill = { 2, 8 }, -- min, max bags
	GoldShare = 0.012, -- the money in gold bars (1,553 x $50 of $5.7M)
	GoldValue = 50,
	Collect = { 2, 40 }, -- min, max gold bars or diamonds
}

-- (A, 2026-12-08, record A-2026-12-08-vip-best-buy; user: "ci dovrebbe essere sempre quando si approccia il prezzo",
-- "solo per i tool buy") "Buy the X" for the next tool in order once the player's tokens reach ToolQuestAt of its price
-- (each tool once, every player, over a grind quest too). ToolQuests below is no longer read (kept for its numbers).
QuestConfig.ToolQuestAt = 0.8

-- (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest; user: after the tutorial, "fino a un certo tool e
-- zaino deve essere messa come quest di comprare il prossimo tool/zaino", every heist, up to the Band Magnet and the Money
-- Sack) the ladder: once GrindAfter is owned, "Buy the X" for the next item in turn, each bag right after the tool it goes
-- with (LoopConfig.Bags[i].Tool): Cash Satchel, Lucky Die, Gym Duffel, Bill Rake, Heist Backpack, Band Magnet, Money Sack.
-- Past Ladder.Tool and Ladder.Bag: the grind quests and the ToolQuestAt tool quests as before. The item of a "Buy" quest
-- (player attribute QuestItem, "Tool:Id" / "Bag:Id") gets ItemOutline once the tokens pay it (QuestClient): a gold outline
-- round it on its rack pad, seen through walls, that breathes like the tutorial's mountain outline (its transparency
-- Breath[1] .. Breath[2], the fill's Fill[1] .. Fill[2], over Period seconds). (User, later the same day: "e anche il best
-- buy deve essere sempre evidenziato anche se non si hanno abbastanza soldi") otherwise the BEST BUY gets it when a rack
-- sells it (a tool, bag or weapon), in the Locked look (paler, a fainter fill) while the tokens do not pay it.
-- (User, later: "dovrebbe andare oltre l outline, cambia il colore di tutta la sagoma del tool o bag e falla respirare")
-- the fill colours the whole item and breathes too: its transparency goes Fill[1] (weakest) .. Fill[2] (strongest).
QuestConfig.Ladder = { Tool = "BandMagnet", Bag = "MoneySack" }
QuestConfig.ItemOutline = {
	Color = Color3.fromRGB(255, 200, 40), Breath = { 0, 0.55 }, Fill = { 0.6, 0.15 }, Period = 1.6,
	Locked = { Color = Color3.fromRGB(255, 226, 150), Breath = { 0, 0.4 }, Fill = { 0.8, 0.45 } },
}
-- (A, 2026-12-12, record A-2026-12-12-quest-strip-breath; user: "puoi aggiungere animazione respiro sul ui della task
-- quando puoi comprare tool o bag? si deve notare abbastanza") while the strip shows a tool's or bag's "Buy" quest and the
-- tokens pay it, the strip breathes in step with the item's outline (ItemOutline.Period): it grows up to 1 + Grow, a gold
-- tint over its sheet goes Tint[1] .. Tint[2] (transparency, weakest .. strongest) and a gold rim RimWidth wide behind it
-- goes Rim[1] .. Rim[2]. Reduce effects: no growing; the tint and rim stay still at the Still point of the breath (0..1).
-- (Same day, round 2: the first look was too weak in a capture: a thin gold over the purple sheet read brown and the rim
-- vanished on the yellow walls.) The tint and rim are a burning gold gradient (Light at the top, Deep at the bottom), the
-- tint nearly opaque at the strongest breath; the rim sits on a black edge Edge wide (a black plate behind it) so it
-- stands out on yellow walls; the reward line turns white while the strip glows (its gold text on gold). Round 3: a
-- see-through gold over the purple went tan at the weak end of the breath, so the tint is now (almost) solid and the
-- breath brightens it instead: a white Shine over it goes Shine[1] .. Shine[2].
QuestConfig.CardBreath = {
	Light = Color3.fromRGB(255, 242, 120), Deep = Color3.fromRGB(255, 160, 0),
	Grow = 0.08, Tint = { 0.06, 0 }, Shine = { 1, 0.5 }, Rim = { 0.35, 0 }, RimWidth = 7, Edge = 4, Still = 0.6,
}

-- "Buy the X" for a few tools (user 2026-11-22: "non dovrebbe capitare per ogni tool"): the match minute it shows from,
-- for a crew of 1 / 2 / 3 / 4 (the simulated purchase minute, central, minus about 2 / 1.5 / 1 / 1; since 2026-11-23 the
-- stronger tools and the longer match (prices x1.25, crew of 4), tools/balance/zA_final_length.py, records
-- A-2026-11-23-tools-lift-popups and A-2026-11-23-match-length)
QuestConfig.ToolQuests = {
	-- (A, 2026-11-24) Paddle and Bill Vacuum gone, tools/balance/zA_remove.py: the Bucket is GrindAfter now (its quest
	-- went), the Die took its turn. Was Bucket 7 / 3.5 / 2.5 / 2, Rake 21 / 12.5 / 9 / 8, Magnet 39.5 / 23 / 17 / 15.5,
	-- Chip 63 / 38 / 27.5 / 26.
	{ Tool = "LuckyDie", Minutes = { 13, 8, 6, 5.5 } }, -- expected 15.2 / 9.4 / 7.1 / 6.3
	{ Tool = "BillRake", Minutes = { 21.5, 12.5, 9.5, 9 } }, -- expected 23.3 / 13.9 / 10.4 / 9.9
	{ Tool = "BandMagnet", Minutes = { 36, 20.5, 15, 13.5 } }, -- expected 37.9 / 22.2 / 16.1 / 14.4
	{ Tool = "DominoChip", Minutes = { 62, 40.5, 29, 26.5 } }, -- expected 64.1 / 42.0 / 30.1 / 27.4
}

-- the rewards of the quests that are not milestones, in turn (the n-th one done takes row n; past the end, the rows from
-- Repeat on repeat). Refund = a share of what the purchase cost (a grind quest: of what its minutes earn), back as
-- tokens; Gems = gems (x the difficulty, like every match gem); Boost = a boost for the rest of the match.
QuestConfig.BuyRewards = {
	{ Refund = 0.15 },
	{ Boost = "Walk" },
	{ Gems = 5 },
	{ Refund = 0.15 },
	{ Boost = "Burn" },
	{ Gems = 8 },
	{ Refund = 0.10 },
	{ Boost = "Token" },
	{ Gems = 5 },
	{ Refund = 0.10 },
	{ Boost = "Walk" },
	{ Gems = 8 },
}
QuestConfig.Repeat = 7

-- the boosts: each step adds Step to its stat (x the upgrade value) for the rest of the match, up to Cap in all; a boost
-- already at its cap gives FallbackGems instead
QuestConfig.Boosts = {
	Walk = { Stat = "WalkSpeed", Step = 0.04, Cap = 0.10, Name = "WALK SPEED" },
	Burn = { Stat = "BurnSpeed", Step = 0.04, Cap = 0.10, Name = "BURN SPEED" },
	Token = { Stat = "TokenBonus", Step = 0.04, Cap = 0.10, Name = "TOKENS" },
}
QuestConfig.FallbackGems = 5

-- (A, 2026-12-13, record A-2026-12-13-varied-quests-timed-boosts; user: "quest piu varie come maxare il tool che si ha
-- comprato (e che il next buy ascolti anche questa quest) con ricompense migliori ... (x2, 1.5x di token o velocita o
-- capacita di presa per tot tempo, pochissimi minuti (non piu di 2/3))") BONUS QUESTS with a short timed boost:
--   * MAX YOUR TOOL (QuestKind "Max"): after each new tool (once the ladder's bag that goes with it is bought): every
--     upgrade line of a tool in MaxFull, else its best line; the BEST BUY is that tool's next upgrade meanwhile.
--   * Timed challenges (QuestKind "Challenge", QuestLeft): every Every-th quest of the grind, sized from the player's own
--     pace (Pace x what he did in the same time); out of time: Tries tries, then the next quest.
--   * Boosts (TimedBoosts): Token = TokenBonus, Walk = WalkSpeed (with the raid's WALK SPEED at most WalkCap), Grab =
--     extra items after every take. Seconds of play (only while the heist runs, not in cutscenes); the same kind won
--     again restarts at the bigger one. Player attributes QBoost_<Kind> / QBoostLeft_<Kind> (PerkBadges, QuestClient).
QuestConfig.Special = {
	Enabled = true,
	MaxFull = { CashBucket = true, LuckyDie = true, BillRake = true, BandMagnet = true },
	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length; user: "nerfare un po alcuni buff") Token and Grab were 2
	MaxRewards = { { Kind = "Token", Mult = 1.5 }, { Kind = "Grab", Mult = 1.5 }, { Kind = "Walk", Mult = 1.5 } },
	ChallengeRewards = { { Kind = "Walk", Mult = 1.5 }, { Kind = "Token", Mult = 1.5 }, { Kind = "Grab", Mult = 1.5 } },
	Seconds = 120, -- (the boost; at most 180)
	Every = 3, -- a challenge in place of every 3rd grind quest
	Tries = 2,
	Challenges = {
		{ Kind = "FillTimed", Seconds = 180, Pace = 0.75, Min = 1, Max = 4, Default = 110 }, -- Default: seconds a bag
		{ Kind = "GoldTimed", Seconds = 120, Pace = 0.55, Min = 2, Max = 12, Default = 0.02 }, -- Default: gold a second
	},
	WalkCap = 1.6,
	Red = 30, -- the timer turns red
}
QuestConfig.TimedBoosts = {
	Token = { Name = "TOKENS", Art = "token", Double = "EVERY TOKEN YOU EARN IS DOUBLED", More = "+%d%% ON EVERY TOKEN YOU EARN" },
	Grab = { Name = "GRAB", Art = "hand", Double = "EVERY GRAB TAKES TWICE THE CASH", More = "EVERY GRAB TAKES %d%% MORE CASH" },
	Walk = { Name = "SPEED", Art = "shoe", Double = "YOU WALK TWICE AS FAST", More = "WALK %d%% FASTER" },
}

-- the strip's sentences (%s: a name or a number; Device keys come from Shared/Device on the client)
QuestConfig.Text = {
	Tool = "Buy the %s at the TOOLS rack",
	Bag = "Buy the %s at the BAGS rack",
	Weapon = "Buy the %s at the ARMORY",
	Upgrade = "Upgrade %s",
	BagLevel = "Upgrade your %s",
	Vault = "Crew: burn %d%% of the vault",
	Earn = "Earn %s tokens",
	Fill = "Fill your bag %s times",
	Burn = "Burn %s bundles of cash",
	Collect = "Grab %s gold bars or diamonds",
	UpgradeHint = "press %s", UpgradeHintTouch = "tap UPGRADES",
	Done = "QUEST COMPLETE!",
	Bonus = "BONUS QUEST",
	MaxTool = "Max your %s",
	MaxLine = "Max %s on your %s",
	MaxUnit = "UPGRADES",
	MaxLineUnit = "LEVELS",
	MaxEquip = "Equip your %s", -- (a MAX quest while another tool is in hand: its upgrades are bought with it equipped)
	FillTimed = "Fill your bag %s times",
	FillTimedOne = "Fill your bag once",
	GoldTimed = "Grab %s gold bars or diamonds",
	TimeUp = "TIME'S UP! ONE MORE TRY",
	TimeUpSkip = "TIME'S UP! NEXT QUEST",
}

-- (B, 2026-12-18, record B-2026-12-18-rack-viewer; vault "Rack Viewer and Tool Capacity - Design") ReleaseFlags.RackV2: no
-- more bags. The ladder has no bag steps (Ladder.Bag goes): the bag that went with each ladder tool is now that tool's
-- CAPACITY, and its level 2 is the ladder's step right after the tool (Systems/QuestSystem: QuestSub "Capacity", Text.Capacity
-- with the tool's name). The Fill quests count the same loads (the carried loot reaching the tool's CAPACITY), worded
-- without a bag. Off: as above.
QuestConfig.RackV2 = (require(script.Parent:WaitForChild("ReleaseFlags")) :: any).RackV2 == true
if QuestConfig.RackV2 then
	(QuestConfig.Ladder :: any).Bag = nil
	local text = QuestConfig.Text :: any
	text.Capacity = "Raise your %s's CAPACITY"
	text.Fill = "Fill your pockets %s times"
	text.FillTimed = "Fill your pockets %s times"
	text.FillTimedOne = "Fill your pockets once"
end

return QuestConfig
