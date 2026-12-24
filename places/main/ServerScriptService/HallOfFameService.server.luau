--!strict
-- HallOfFameService (Agent B, 2026-11-29, record B-2026-11-29-hall-of-fame-crew-return): runs Systems/HallOfFame's board
-- reads on lobby servers (not on match servers), and puts each player's own best times on their attributes for the lobby
-- board's "YOUR BEST" line: Best_<Solo|Crew>_<Difficulty> = seconds (from PlayerData stats BestTimeByDifficulty).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local HallOfFame = require(Systems:WaitForChild("HallOfFame"))
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local MatchFlow = require(Systems:WaitForChild("MatchFlow"))
local DifficultyConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DifficultyConfig"))

if not MatchFlow.IsMatchServer() then
	HallOfFame.Start()
end

local function publish(player: Player)
	if not player.Parent or not PlayerData.CanSpend(player) then
		return
	end
	local stats = PlayerData.GetStats(player)
	local best = stats and stats.BestTimeByDifficulty or {}
	for _, d in DifficultyConfig.Difficulties do
		for _, kind in HallOfFame.Kinds do
			local v = best[kind .. "_" .. d.Id]
			local a = "Best_" .. kind .. "_" .. d.Id
			local value = if typeof(v) == "number" then math.floor(v) else nil
			if player:GetAttribute(a) ~= value then
				player:SetAttribute(a, value)
			end
		end
	end
end

PlayerData.OnLoaded(function(player: Player)
	publish(player)
end)
task.spawn(function()
	while true do
		task.wait(5)
		for _, p in Players:GetPlayers() do
			publish(p)
		end
	end
end)
