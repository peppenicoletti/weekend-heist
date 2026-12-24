--!strict
-- WeaponConfig (Agent B, 2026-11-16): the ARMORY's weapons, their numbers and their sounds.
-- Record: agent-coordination tasks/B-2026-11-16-armory-weapons.md.
--
-- User 2026-11-16: 3 weapons for now (baseball bat, pistol - now the card fan, AR - now the casino pistol); they attack WITHOUT damage until the guards / raids
-- exist (Damage, Range, Spread are already here for them); prices fit the 90-minute economy (sim: bat at ~16-22 min,
-- pistol ~44-55, AR ~68-75; the game stays ~88-91 min solo); one weapon slot next to the tool slot, Q puts the
-- weapon in the hand or away (tools 1-9 untouched); guns have a magazine, R reloads (also by itself when empty), the
-- reserve is infinite.
--
-- Kinds: "Melee" one swing per Cooldown, a sweep of Range studs and Arc degrees in front of the head
--        "Gun"   one shot per FireDelay (Auto: keeps firing while held), MagSize rounds, ReloadTime seconds
-- Sounds: only Roblox-licensed Creator Store audio (LihFolk SFX rules). Ids holds the takes (a random one plays, never
-- the same twice in a row); Source says where they came from; Search lists what to look for. Empty plays nothing.
-- The bat's swing / hit (2026-11-16, user "aggiungi alla mazza sound") and the guns' sounds (2026-11-16, user "aggiungi i
-- suoni a tutte e 3 le armi"; record B-2026-11-16-weapon-sounds-pistol-vfx) are Pro Sound Effects / Roblox takes from the
-- Creator Store's Roblox-licensed catalogue, each checked to load. Start (or Starts, one per take in Ids) = where the take
-- begins in the file (s, skips leading silence / picks one hit of a file with several); Cut = it stops after that many
-- seconds (short fade); Speed = base pitch; Jitter = random pitch spread (default 0.08); Gains = per-take volume, to
-- even out takes that are louder than others. The casino pistol's reload is three marker sounds (MagOut, MagIn, then Rack +
-- Jackpot on the 777 confirm, played by CasinoPistolFX.SoundHook) instead of one Reload; the card fan's reload is
-- Fold, Reload (the shuffle) and FanOut at its viewmodel's three phases.

export type SoundDef = {
	Id: string, Ids: { string }?, Starts: { number }?, Gains: { number }?, Start: number?, Cut: number?, Speed: number?, Jitter: number?,
	Search: string, Source: string?, Volume: number,
}
export type WeaponDef = {
	Id: string,
	Number: number, -- order on the rack
	Name: string,
	Desc: string,
	Cost: number, -- tokens
	Kind: string, -- "Melee" | "Gun"
	Color: Color3, -- effects tint (swing trail, muzzle flash)
	Damage: number, -- [Placeholder] not applied yet: nothing can be hurt until the guards exist
	Range: number, -- studs
	Cooldown: number?, -- Melee: seconds between swings
	Arc: number?, -- Melee: half-angle of the sweep, degrees
	FireDelay: number?, -- Gun: seconds between shots
	Auto: boolean?, -- Gun: fires while held
	MagSize: number?, -- Gun: rounds per magazine
	ReloadTime: number?, -- Gun: seconds
	Spread: number?, -- Gun: degrees (random cone around the aim)
	Thrown: string?, -- "Card": every round is a card of the fan that flies off (WeaponController throwCard)
	Rig: string?, -- "CasinoPistol": moving parts + the package's effects (Shared.Weapons.CasinoPistolFX); "RoyalFlush": baked clips (Shared.Weapons.RoyalFlushFX)
	BlackMarket: boolean?, -- Agent B 2026-11-20: needs its Black Market unlock (Shared/GearConfig) to be bought
	Pierce: number?, PierceFalloff: number?, FlushEvery: number?, FlushCards: number?, FlushDamage: number?, FlushSpread: number?, -- the Royal Flush
	Sounds: { [string]: SoundDef },
}

local WeaponConfig = {}

WeaponConfig.Weapons = {
	{
		Id = "BaseballBat", Number = 1, Name = "BASEBALL BAT", Cost = 250,
		Desc = "A heavy swing at whatever stands in front of you",
		-- model: the user's card bat (ReplicatedStorage.Assets.Weapons.BaseballBat, 2026-11-16); effects in its colours
		Kind = "Melee", Color = Color3.fromRGB(150, 70, 235),
		Damage = 35, Range = 7, Cooldown = 0.65, Arc = 60,
		Sounds = {
			Swing = {
				Id = "", Volume = 0.55, Search = "wood whoosh quick swing",
				Ids = { "rbxassetid://9120972444", "rbxassetid://9120972323", "rbxassetid://9120972321", "rbxassetid://9120972689" },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Wood Whoosh Slicing Air Quick Swings 1 / 3 / 4 / 3 (SFX), found 2026-11-16",
			},
			Hit = {
				Id = "", Volume = 0.7, Search = "wood hit board impact",
				Ids = { "rbxassetid://9120888471", "rbxassetid://9120888730", "rbxassetid://9120888847", "rbxassetid://9120888980" },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Wood Hits Board Impacts On Fence Post 1 / 3 / 5 / 7 (SFX), found 2026-11-16",
			},
			Equip = {
				Id = "rbxassetid://9120972457", Volume = 0.3, Search = "wood whoosh",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Wood Whoosh Slicing Air Quick Swings 2 (SFX), found 2026-11-16",
			},
			-- the combo's second hit (the backhand) cracks on top of the wood hit
			Crack = {
				Id = "rbxassetid://9113303305", Volume = 0.45, Search = "baseball bat crack",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Baseball Bat Hollow Crack Wooden Ring 7 (SFX), found 2026-11-16",
			},
		},
	},
	{
		-- user 2026-11-16: the card fan replaces the pistol (same firing; 5 cards in the fan = 5 rounds). Model:
		-- ReplicatedStorage.Assets.Weapons.CardFan (Card1..Card5 = A, K, Q, J, 10); each throw sends that card flying,
		-- the fan shows the cards left, the reload closes it and fans out a fresh hand
		Id = "CardFan", Number = 2, Name = "CARD FAN", Cost = 1500,
		Desc = "Five cards: throw them one by one",
		Kind = "Gun", Thrown = "Card", Color = Color3.fromRGB(255, 200, 90),
		-- ReloadTime 2.0 (user 2026-11-16: "rendi il reload un po piu lento"; was 1.3): fold, shuffle, fan out
		Damage = 22, Range = 150, FireDelay = 0.22, Auto = false, MagSize = 5, ReloadTime = 2.0, Spread = 1.2,
		Sounds = {
			Shot = {
				Id = "", Volume = 0.45, Search = "short whoosh",
				Ids = { "rbxassetid://15675028888", "rbxassetid://15675012262", "rbxassetid://15675024286" },
				Source = "Creator Store, Roblox-licensed (Roblox): Roblox_UI_Whoosh_02 / 04 / 01, found 2026-11-16",
			},
			-- the card sticking in: one of the two slaps in the file
			Hit = {
				Id = "", Volume = 0.9, Cut = 0.3, Search = "paper slap",
				Ids = { "rbxassetid://9117232502", "rbxassetid://9117232502" }, Starts = { 0.38, 0.9 },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Paper Slap 2 (SFX), its slaps 0.38 s / 0.9 s in, found 2026-11-16",
			},
			-- the poker chips splashing off the hit
			Chips = {
				Id = "rbxassetid://9114126496", Volume = 0.3, Speed = 1.15, Search = "dominoes smack",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Dominoes Smack 18 (SFX), found 2026-11-16",
			},
			-- reload: the fan folds, the hand is shuffled, the fan opens again
			Fold = {
				Id = "rbxassetid://9118107443", Volume = 0.55, Start = 0.12, Search = "sleeve slide",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Record Sleeve Pulled Out Back In 16 (SFX), found 2026-11-16",
			},
			Reload = {
				Id = "", Volume = 0.6, Search = "deck of cards shuffle",
				Ids = { "rbxassetid://9114035590", "rbxassetid://9114035710" },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Deck Of Cards 6 / 9 (SFX), found 2026-11-16",
			},
			FanOut = {
				Id = "rbxassetid://9118104432", Volume = 0.6, Start = 0.1, Search = "sleeve slide out",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Record Sleeve Pulled Out Back In 22 (SFX), found 2026-11-16",
			},
			Empty = {
				Id = "rbxassetid://9118107443", Volume = 0.45, Start = 0.12, Speed = 1.2, Search = "card slide",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Record Sleeve Pulled Out Back In 16 (SFX), faster, found 2026-11-16",
			},
			Equip = {
				Id = "rbxassetid://9118104432", Volume = 0.5, Start = 0.1, Speed = 1.1, Search = "card slide out",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Record Sleeve Pulled Out Back In 22 (SFX), faster, found 2026-11-16",
			},
		},
	},
	{
		-- user 2026-11-16: the "Casino Pistol" package replaces the AR: automatic, 12 rounds. Model:
		-- ReplicatedStorage.Assets.Weapons.CasinoPistol (Slide / Magazine / Trigger move); animations and effects are the
		-- package's (420 shots a minute, 1.8 s reload with the magazine swap), in Shared.Weapons.CasinoPistolFX
		Id = "CasinoPistol", Number = 3, Name = "CASINO PISTOL", Cost = 4000,
		Desc = "Lucky 777: 12 rounds, hold to keep firing",
		Kind = "Gun", Rig = "CasinoPistol", Color = Color3.fromRGB(255, 197, 58),
		Damage = 20, Range = 200, FireDelay = 60 / 420, Auto = true, MagSize = 12, ReloadTime = 1.8, Spread = 1.5,
		Sounds = {
			-- 9mm singles (user 2026-11-16: "lo sparo ... va un po in delay e non è omogeneo"): only the three full, close takes
			-- (spectral centroid ~2.6 kHz, a lot of low end, measured), their loudness matched with Gains (RMS of the first
			-- 0.2 s: 4.0 / 4.9 / 5.5), cut at 0.24 s before the echo, little pitch spread. Dropped: 9114719551 (strong echoes
			-- 0.1 / 0.25 / 0.45 s in, sounded like a double shot) and 9114715210 (thin, half the energy).
			Shot = {
				Id = "", Volume = 0.42, Cut = 0.24, Jitter = 0.03, Search = "9mm pistol single shot",
				Ids = { "rbxassetid://9114716907", "rbxassetid://9114716927", "rbxassetid://9114689054" },
				Gains = { 1, 0.82, 0.72 },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Gun Live Ammunition 302 / 202 (SFX) (9mm Beretta, full flash singles) and Gun 9 Mm 302 (SFX) (9mm Beretta blanks, close-up), found 2026-11-16",
			},
			-- the gold chip casing landing (0.3 s after every third shot)
			Casing = {
				Id = "rbxassetid://9113850236", Volume = 0.2, Start = 0.14, Cut = 0.35, Speed = 1.15, Search = "coin throw clink",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Coin Throws 9 (SFX), found 2026-11-16",
			},
			-- reload markers (CasinoPistolFX): magazine out, magazine in, then the slide and the 777 jackpot
			MagOut = {
				Id = "rbxassetid://9117509117", Volume = 0.6, Speed = 0.85, Search = "plastic click",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Plastic Flashlight 11 (SFX), lower, found 2026-11-16",
			},
			MagIn = {
				Id = "rbxassetid://9116321026", Volume = 0.5, Search = "mechanical snap",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Locking Wrench 7 (SFX), found 2026-11-16",
			},
			Rack = {
				Id = "rbxassetid://9116357355", Volume = 0.45, Cut = 0.42, Speed = 1.1, Search = "gun bolt close",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Machine Gun Bolt 2 (SFX), found 2026-11-16",
			},
			Jackpot = {
				Id = "rbxassetid://9119220620", Volume = 0.4, Start = 0.12, Search = "slot machine jackpot 7",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Slot Machine 19 (SFX), found 2026-11-16",
			},
			Empty = {
				Id = "rbxassetid://9116320625", Volume = 0.35, Speed = 1.25, Search = "dry fire click",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Locking Wrench 1 (SFX), faster, found 2026-11-16",
			},
			Equip = {
				Id = "rbxassetid://9114703955", Volume = 0.5, Start = 1.2, Cut = 0.45, Search = "pistol grab",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Gun Grab Hard Grabs 6 (SFX), the grab 1.26 s in, found 2026-11-16",
			},
		},
	},
	{
		-- Black Market (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): unlocked for good with gems (Shared/
		-- GearConfig), then bought on the armory after the Casino Pistol. The user's "Royal Flush" card gun: every card goes
		-- through up to Pierce more enemies (PierceFalloff of the damage each time); every FlushEvery-th shot fans out
		-- FlushCards cards (FlushDamage each, FlushSpread degrees apart). One guard: ~83 damage a second against the Casino
		-- Pistol's ~68 (12 x 20 over 12 x 0.143 + 1.8 s), about x1.22, counting 2-3 flush cards on one guard; more on a group
		-- (user: "piu forti ma in modo bilanciato"). Model: ReplicatedStorage.Assets.Weapons.RoyalFlush.
		Id = "RoyalFlush", Number = 4, Name = "ROYAL FLUSH", Cost = 130000, BlackMarket = true,
		Desc = "Cards that go through guards; every 5th shot is a five-card flush",
		Kind = "Gun", Rig = "RoyalFlush", Color = Color3.fromRGB(255, 40, 70),
		Damage = 28, Range = 200, FireDelay = 0.18, Auto = true, MagSize = 10, ReloadTime = 1.6, Spread = 1.2,
		Pierce = 2, PierceFalloff = 0.7, FlushEvery = 5, FlushCards = 5, FlushDamage = 12, FlushSpread = 4,
		Sounds = {
			Shot = {
				Id = "", Volume = 0.45, Search = "short whoosh",
				Ids = { "rbxassetid://15675028888", "rbxassetid://15675012262", "rbxassetid://15675024286" },
				Source = "Creator Store, Roblox-licensed (Roblox): Roblox_UI_Whoosh_02 / 04 / 01 (the card fan's takes)",
			},
			Hit = {
				Id = "", Volume = 0.9, Cut = 0.3, Search = "paper slap",
				Ids = { "rbxassetid://9117232502", "rbxassetid://9117232502" }, Starts = { 0.38, 0.9 },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Paper Slap 2 (SFX) (the card fan's takes)",
			},
			Flush = {
				Id = "rbxassetid://9119220470", Volume = 0.5, Start = 0.1, Search = "slot machine jackpot", -- (A, 2026-11-29 sound pass) flush = Slot Machine 17 coins-in blip (was 9119220620 at .45)
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Slot Machine 17 (SFX)",
			},
			Reload = {
				Id = "", Volume = 0.6, Search = "deck of cards shuffle",
				Ids = { "rbxassetid://9114035590", "rbxassetid://9114035710" },
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Deck Of Cards 6 / 9 (SFX) (the card fan's takes)",
			},
			Empty = {
				Id = "rbxassetid://9118107443", Volume = 0.45, Start = 0.12, Speed = 1.2, Search = "card slide",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Record Sleeve Pulled Out Back In 16 (SFX), faster",
			},
			Equip = {
				Id = "rbxassetid://9118104432", Volume = 0.5, Start = 0.1, Speed = 1.1, Search = "card slide out",
				Source = "Creator Store, Roblox-licensed (Pro Sound Effects): Record Sleeve Pulled Out Back In 22 (SFX), faster",
			},
		},
	},
} :: { WeaponDef }

WeaponConfig.ById = {} :: { [string]: WeaponDef }
for _, def in WeaponConfig.Weapons do
	WeaponConfig.ById[def.Id] = def
end

-- Economy v5 (Agent A, 2026-11-16, user's deep rebalance; record A-2026-11-16-economy-rebalance): prices come from
-- Shared.Economy.Weapons and follow the crew's price factor (Economy.Track). Before: 250 / 1500 / 4000.
local Economy = require(script.Parent.Parent:WaitForChild("Economy"))
for _, def in WeaponConfig.Weapons do
	local price = Economy.Weapons[def.Id]
	if price then
		def.Cost = price
	end
	Economy.Track(def, "Cost")
end

-- Studio testing: ReplicatedStorage attribute DevAllWeapons = true gives everyone every weapon (like DevAllTools).
-- (the keys below are kept for reference: since 2026-11-19 the scripts read Shared/Device.Binds, where the weapon is
-- slot 2: key 2, gamepad D-pad right or Y)
WeaponConfig.ToggleKey = Enum.KeyCode.Two
WeaponConfig.ReloadKey = Enum.KeyCode.R
WeaponConfig.PadToggle = Enum.KeyCode.ButtonY
WeaponConfig.PadReload = Enum.KeyCode.ButtonB -- ButtonX is a tool grab key (ToolController)
WeaponConfig.AttackKeys = { Enum.KeyCode.ButtonR2 } -- plus the left mouse button and a tap (E stays the prompt key)

return WeaponConfig
