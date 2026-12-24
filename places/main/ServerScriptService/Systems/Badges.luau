--!strict
-- Badges (Agent A, 2026-11-22, record A-2026-11-22-ideas-1-3-4-5; vault notes "Weekend Heist - Video Tips" idea 5,
-- "Badges and Achievement Design"): awards the experience's badges, server only. Ids in Shared/CrewConfig.Badges
-- (0 = not created yet: skipped). Each badge: its info is read once per server (GetBadgeInfoAsync, IsEnabled), then per
-- player and server one UserHasBadgeAsync check and one AwardBadgeAsync, all in pcall; a failed call can try again on
-- the next occasion (the feats come back: every burn, every win).
--   Triggers (CrewService wires them): Tutorial (saved tutorial >= 1), FirstBurn (LoopState "Deposit"), FirstTool
--   (ToolsOwned has a tool besides the Hand), BlackMarket (Gear not empty), Revive (LifeSystem.OnRevived, the reviver),
--   Win(list, difficultyId): WinNormal / WinHard / WinImpossible, and FullCrew for a crew of 4.

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ids = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CrewConfig")).Badges :: { [string]: number }

local Badges = {}

local enabled: { [number]: boolean } = {} -- badge id -> enabled (read once)
local done: { [Player]: { [string]: boolean } } = {} -- owned or awarded in this server
local busy: { [Player]: { [string]: number } } = {} -- key -> os.clock() until which nothing is tried

local function isEnabled(id: number): boolean
	local v = enabled[id]
	if v == nil then
		local ok, info = pcall(function()
			return BadgeService:GetBadgeInfoAsync(id)
		end)
		v = ok and typeof(info) == "table" and info.IsEnabled == true
		if ok then
			enabled[id] = v -- a failed read is tried again next time
		end
	end
	return v == true
end

function Badges.Award(player: Player, key: string)
	local id = Ids[key]
	if typeof(id) ~= "number" or id <= 0 or not player.Parent then
		return
	end
	local d = done[player] or {}
	done[player] = d
	local b = busy[player] or {}
	busy[player] = b
	if d[key] or os.clock() < (b[key] or 0) then
		return
	end
	b[key] = math.huge -- (while the calls run)
	task.spawn(function()
		if isEnabled(id) and player.Parent then
			local okHas, has = pcall(function()
				return BadgeService:UserHasBadgeAsync(player.UserId, id)
			end)
			if okHas and has then
				d[key] = true
			elseif okHas then
				local ok, awarded = pcall(function()
					return BadgeService:AwardBadgeAsync(player.UserId, id)
				end)
				if ok then
					d[key] = true -- awarded, or refused for good (it cannot be earned here): not asked again
				else
					warn("[Badges] " .. key .. ": " .. tostring(awarded))
				end
			end
		end
		b[key] = os.clock() + 60 -- a failed call is tried again after a minute at most
	end)
end

local WIN = { NORMAL = "WinNormal", HARD = "WinHard", IMPOSSIBLE = "WinImpossible" }
function Badges.Win(list: { Player }, difficultyId: string)
	local key = WIN[string.upper(difficultyId or "")]
	for _, p in list do
		if key then
			Badges.Award(p, key)
		end
		if #list >= 4 then
			Badges.Award(p, "FullCrew")
		end
	end
end

Players.PlayerRemoving:Connect(function(p)
	done[p] = nil
	busy[p] = nil
end)

return Badges
