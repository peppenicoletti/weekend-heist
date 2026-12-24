--!strict
-- XmasRewards (Agent B, 2026-12-17, Christmas update XU-08, record B-2026-12-17-xmas-m1-foundations; vault 00 Projects/
-- Weekend Heist/Christmas Update 2026 - Master Plan): pays the crate coins of a Christmas match, once per player and kind.
--   * Key = "<match>:<userId>:<kind>" (at most 64 characters): <match> is the reserved match server's id; any other
--     server (public, or a VIP server, whose PrivateServerId repeats across its instances) uses its JobId (one heist per
--     server); Studio a new id every run (its saves are the Studio store's, WH_Player_v1_Studio).
--     PlayerData.AddXmasCoins refuses a key it paid already, so a repeated call never pays twice.
--   * The amount comes from the caller (Systems/XmasMatch with Shared/Christmas/XmasEconomy); this module only checks it.
--   * Player attribute XmasEarned = the coins this match gave (the results screen and the escape show it).
--   * Server only; no remote reaches it.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local MatchFlow = require(script.Parent:WaitForChild("MatchFlow"))

local XmasRewards = {}

local IS_STUDIO = RunService:IsStudio()
local runId = HttpService:GenerateGUID(false)

-- this match's part of the payout keys
function XmasRewards.MatchKey(): string
	local id = if IS_STUDIO or not MatchFlow.IsMatchServer() then "" else MatchFlow.MatchId()
	if id == "" or id == "studio" then
		id = if not IS_STUDIO and game.JobId ~= "" then game.JobId else "run-" .. runId
	end
	return string.sub(id, 1, 40)
end

-- pays `coins` to `player` for `kind` ("blitz", "challenge"). Returns PlayerData.AddXmasCoins's answer ("ok" | "dup" |
-- "pending" | "notloaded" | "bad") or "none" for 0 coins. Never yields; saves soon.
function XmasRewards.Pay(player: Player, coins: number, kind: string): string
	if typeof(coins) ~= "number" or coins ~= coins or coins < 1 then
		return "none"
	end
	coins = math.floor(coins)
	local key = XmasRewards.MatchKey() .. ":" .. tostring(player.UserId) .. ":" .. string.sub(kind, 1, 10)
	local res = PlayerData.AddXmasCoins(player, coins, key)
	if res == "ok" or res == "pending" then
		local before = player:GetAttribute("XmasEarned")
		player:SetAttribute("XmasEarned", (if typeof(before) == "number" then before else 0) + coins)
		if res == "ok" then
			PlayerData.SaveSoon(player)
		end
	elseif res ~= "dup" then
		warn(string.format("[XmasRewards] %s: %d coins (%s) not paid: %s", player.Name, coins, kind, res))
	end
	return res
end

return XmasRewards
