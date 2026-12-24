--!strict
-- WheelConfig (Agent B, 2026-11-28, record B-2026-11-28-spin-wheel): the lobby's LUCKY WHEEL, a casino prize wheel on the
-- east wall where the Black Market booth stood (Workspace.Lobby.Wheel; moved there 2026-11-30, record
-- B-2026-11-30-wheel-to-market-spot: the Black Market is UI only now, the MARKET rail tile).
-- User 2026-11-28: "sara possibile spinnarla una volta ogni ora e gli spin possono essere anche comprati, uno spin 49
-- robux"; "metti nella wheel oggetti casuali, quelli piu di valore sono: 5 percento per il 2x token bonus per un ora e 1
-- percento per il gauntlet comprabile nel black market".
--   * One free spin every FreeEvery s (real time, saved: PlayerData Wheel.NextFree); bought spins are saved too
--     (developer product RobuxShopConfig "WheelSpin", 49 R$, PlayerData Wheel.Spins). Every slice wins something.
--   * Paid random items (Roblox 2026): the odds below are the true odds of every spin, free or bought, shown at the wheel
--     as percentages that sum to 100 (Chance). A player whose PolicyService says ArePaidRandomItemsRestricted (or whose
--     check failed) cannot buy spins; the free spin stays.
--   * Shared by ServerScriptService/WheelService (the roll, the grant) and StarterPlayerScripts/WheelClient (the wheel's
--     motion, the window, the odds list). The order of Slices is the order on the wheel, clockwise from the top.

local WheelConfig = {}

WheelConfig.Name = "PRIZE WHEEL" -- (A, 2026-12-07, gambling review: was "LUCKY WHEEL")
WheelConfig.FreeEvery = 60 * 60 -- s between two free spins
WheelConfig.ProductKey = "WheelSpin" -- RobuxShopConfig item (Grant = { Spins = 1 })
WheelConfig.SpinTime = 6.0 -- s from the push to the stop
WheelConfig.Turns = { 5, 6 } -- full turns before the stop (random in between)
WheelConfig.GearOwnedGems = 300 -- the Jackpot Gauntlet slice for a player who already owns it
WheelConfig.Range = 18 -- studs: spinning needs the player this close to the wheel

export type Slice = {
	Id: string,
	Kind: string, -- "Gems" | "Tokens" (credit for the next heist) | "Boost" (2x tokens, Amount in minutes) | "Spin" | "Gear"
	Amount: number,
	Gear: string?,
	Chance: number, -- percent; all of them sum to 100
	Label: string, -- on the wheel, big
	Unit: string, -- on the wheel, small, under Label
	Name: string, -- in the odds list and the prize card
	Icon: string, -- ReplicatedStorage.UiIcons attribute
	Color: string, -- FolkStudUI.COLOR palette name (or "jackpot")
	Big: boolean?, -- announced to the lobby
}

WheelConfig.Slices = {
	{ Id = "Gems10", Kind = "Gems", Amount = 10, Chance = 17, Label = "10", Unit = "GEMS", Name = "10 GEMS", Icon = "gem", Color = "blue" },
	{ Id = "Tokens25K", Kind = "Tokens", Amount = 25000, Chance = 14, Label = "25K", Unit = "TOKENS", Name = "25,000 TOKENS", Icon = "token", Color = "gold" },
	{ Id = "Boost10", Kind = "Boost", Amount = 10, Chance = 12, Label = "10", Unit = "MIN", Name = "2x TOKENS 10 MIN", Icon = "tokenBonus", Color = "purple" },
	{ Id = "Gems25", Kind = "Gems", Amount = 25, Chance = 12, Label = "25", Unit = "GEMS", Name = "25 GEMS", Icon = "gem", Color = "lime" },
	{ Id = "Tokens60K", Kind = "Tokens", Amount = 60000, Chance = 10, Label = "60K", Unit = "TOKENS", Name = "60,000 TOKENS", Icon = "chipStack", Color = "orange" },
	{ Id = "Gauntlet", Kind = "Gear", Amount = 1, Gear = "JackpotGauntlet", Chance = 1, Label = "JACKPOT", Unit = "GAUNTLET", Name = "JACKPOT GAUNTLET", Icon = "gauntlet", Color = "jackpot", Big = true },
	{ Id = "Gems50", Kind = "Gems", Amount = 50, Chance = 7, Label = "50", Unit = "GEMS", Name = "50 GEMS", Icon = "gemPouch", Color = "blue" },
	{ Id = "Boost20", Kind = "Boost", Amount = 20, Chance = 8, Label = "20", Unit = "MIN", Name = "2x TOKENS 20 MIN", Icon = "tokenBonus", Color = "purple" },
	{ Id = "Spin", Kind = "Spin", Amount = 1, Chance = 7, Label = "+1", Unit = "SPIN", Name = "EXTRA SPIN", Icon = "ticket", Color = "lime" },
	{ Id = "Tokens150K", Kind = "Tokens", Amount = 150000, Chance = 4, Label = "150K", Unit = "TOKENS", Name = "150,000 TOKENS", Icon = "chipCase", Color = "gold" },
	{ Id = "Boost60", Kind = "Boost", Amount = 60, Chance = 5, Label = "1", Unit = "HOUR", Name = "2x TOKENS 1 HOUR", Icon = "tokenBonus", Color = "red", Big = true },
	{ Id = "Gems100", Kind = "Gems", Amount = 100, Chance = 3, Label = "100", Unit = "GEMS", Name = "100 GEMS", Icon = "gemSack", Color = "orange", Big = true },
} :: { Slice }

WheelConfig.Degrees = 360 / #WheelConfig.Slices -- one slice; slice i is centred at (i - 1) * Degrees clockwise from the top

-- the sum of the chances (must be 100: Studio warns otherwise)
function WheelConfig.Total(): number
	local t = 0
	for _, s in WheelConfig.Slices do
		t += s.Chance
	end
	return t
end
if game:GetService("RunService"):IsStudio() and math.abs(WheelConfig.Total() - 100) > 1e-6 then
	warn("[WheelConfig] the chances sum to " .. WheelConfig.Total() .. "%, not 100%")
end

-- the slice for a roll in [0, 1)
function WheelConfig.Pick(roll: number): number
	local x = roll * WheelConfig.Total()
	for i, s in WheelConfig.Slices do
		x -= s.Chance
		if x < 0 then
			return i
		end
	end
	return #WheelConfig.Slices
end

-- "12.5%" / "1%": the odds as shown
function WheelConfig.Percent(s: Slice): string
	local c = s.Chance
	return (if c == math.floor(c) then string.format("%d", c) else string.format("%.1f", c)) .. "%"
end

return WheelConfig
