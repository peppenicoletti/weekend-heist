--!strict
-- FreeBuffs (Agent A, 2026-12-17, record A-2026-12-17-rebalance-length; user: "se alcuni buff si ripetono viene stackato
-- il tempo non il buff (il buff si deve stackare solo se si stacka un effetto ad un gamepass, non un effetto gratuito ad
-- un altro gratuito)"): the FREE timed boosts of one kind never multiply each other. Of the ones a player has running,
-- only the strongest works (a tie: the one registered first) and only its clock counts down; the others wait with their
-- time left, so a second free boost adds its time, not its effect. Paid effects are not in here and still multiply on
-- top: TOKEN LEVELS passes and the 2x TOKENS timer of ShopPerks (PlayerData BoostSeconds: the Robux boosts, the
-- STARTER PACK, and the daily / wheel 2x that add their minutes to that same timer).
--   Kind "Token": QuestToken (QuestSystem: bonus quests), GiftX2 (PlaytimeGifts: the 12-minute gift), Favorite
--   (Retention: FAVORITE BONUS). A source registers the multiplier it has while its time lasts (1 = none), and applies
--   its bonus and runs its clock only while FreeBuffs.Runs(player, kind, name) is true.

local FreeBuffs = {}

type Source = { Name: string, Kind: string, Mult: (Player) -> number }
local sources: { Source } = {}

function FreeBuffs.Register(kind: string, name: string, mult: (Player) -> number)
	for _, s in sources do
		if s.Name == name then
			s.Mult = mult
			return
		end
	end
	table.insert(sources, { Name = name, Kind = kind, Mult = mult })
end

-- the free source of that kind that works now for this player (nil: none has time left)
function FreeBuffs.Active(player: Player, kind: string): string?
	local best: string?, bestMult = nil, 1
	for _, s in sources do
		if s.Kind == kind then
			local ok, m = pcall(s.Mult, player)
			if ok and type(m) == "number" and m > bestMult then
				best, bestMult = s.Name, m
			end
		end
	end
	return best
end

function FreeBuffs.Runs(player: Player, kind: string, name: string): boolean
	return FreeBuffs.Active(player, kind) == name
end

return FreeBuffs
