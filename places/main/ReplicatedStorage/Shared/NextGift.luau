--!strict
-- NextGift (Agent A, 2026-12-22, record A-2026-12-22-social-popups; user: "torna domani metti anche nella scritta quando premi
-- esc per uscire dal gioco in alto insieme a your progress saves"; mockups approved 2026-12-22): one line about this player's
-- next daily gift, for the line over Roblox's Esc menu (SocialPromptClient) and the LEAVE THE HEIST? window (GameSettings).
-- Read from the player attributes DailyDay / DailyReady (DailyService) and Shared/DailyConfig.Show.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DailyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DailyConfig")) :: any

local NextGift = {}

function NextGift.line(player: Player): string
	local day = tonumber(player:GetAttribute("DailyDay"))
	local show = if day and DailyConfig.Show then DailyConfig.Show[day] else nil
	local prize = "A NEW GIFT"
	if type(show) == "table" then
		local full = string.upper(`{show.Text} {show.Sub}`)
		prize = if #full <= 18 then full else string.upper(tostring(show.Text))
	end
	return (if player:GetAttribute("DailyReady") == true then "DAILY GIFT READY: " else "COME BACK TOMORROW: ") .. prize
end

return table.freeze(NextGift)
