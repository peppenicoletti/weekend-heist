--!strict
-- DailyService (Agent B, 2026-11-28, record B-2026-11-28-daily-rewards): the 7-day daily reward on the server (prizes in
-- Shared.DailyConfig; window and lobby button in StarterPlayerScripts/DailyClient).
--   * Remote ReplicatedStorage.Remotes.Daily. Client -> server "Claim" (in the lobby only). PlayerData.ClaimDaily writes the
--     claim and the saved part of the prize in one change (then SaveNow); gems go through LoopState (never doubled).
--     Server -> client "Claimed" { Day }, "Refused" text.
--   * Player attributes: DailyDay (the day the next claim gives, 1..7), DailyReady (claimable now), DailyReset (os.time of
--     the next UTC midnight, when a new day starts).
--   * (A, 2026-12-12, record A-2026-12-12-firstjoin-daily-outlines-buy-quest; user: no daily reward popup at a player's
--     first visit) a first visit (the saved Joins is 1, the first real join, and the tutorial never finished: a save from
--     before Joins existed also reads 1 on its first join since, but has its tutorial done) claims Day 1 quietly on the server, with no
--     window: the streak starts, and the next visit's window shows Day 1 ticked and offers Day 2. Player attribute
--     DailyFirstVisit (true for that whole first session) keeps DailyClient's auto-open shut.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Systems = script.Parent:WaitForChild("Systems")
local PlayerData = require(Systems:WaitForChild("PlayerData"))
local LoopState = require(Systems:WaitForChild("LoopState"))
local ShopPerks = require(Systems:WaitForChild("ShopPerks"))
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DailyConfig"))

local remote = Instance.new("RemoteEvent")
remote.Name = "Daily"
remote.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)

local lastAsk: { [Player]: number } = {}

-- (A, 2026-12-12) the first real join: Joins counts real joins only (the game's own teleports keep it). A save from
-- before Joins existed (save data v1, until 2026-11-27) gets Joins 1 at its first join since, so the tutorial must also
-- never have been finished (Tutorial 0): a returning player keeps the window (independent review, 2026-12-12)
local function firstVisit(player: Player): boolean
	local p = PlayerData.Get(player)
	return p ~= nil and p.Joins == 1 and (p.Tutorial or 0) == 0
end

local function publish(player: Player)
	local day, ready = PlayerData.DailyState(player, #Config.Days)
	if day == nil or not player.Parent then
		return
	end
	local first = firstVisit(player) -- (A, 2026-12-12) set before DailyReady, so the client never sees a ready first visit
	if player:GetAttribute("DailyFirstVisit") ~= first then
		player:SetAttribute("DailyFirstVisit", first)
	end
	if player:GetAttribute("DailyDay") ~= day then
		player:SetAttribute("DailyDay", day)
	end
	if player:GetAttribute("DailyReady") ~= ready then
		player:SetAttribute("DailyReady", ready)
	end
	local reset = (os.time() // 86400 + 1) * 86400
	if player:GetAttribute("DailyReset") ~= reset then
		player:SetAttribute("DailyReset", reset)
	end
end

local function refuse(player: Player, text: string)
	remote:FireClient(player, "Refused", text)
end

-- the claim itself (the window's CLAIM and a first visit's quiet Day 1): the day claimed, or nil and the refusal's text
local function grant(player: Player): (number?, string?)
	if not PlayerData.CanSpend(player) then
		return nil, if PlayerData.Mode(player) == "Loading" then "Your progress is still loading" else "Rewards wait until your progress is saved"
	end
	local nextDay, ready = PlayerData.DailyState(player, #Config.Days)
	if not ready or not nextDay then
		return nil, "Already claimed today: come back tomorrow!"
	end
	local want = Config.Days[nextDay]
	if want and want.Gems and not LoopState.GetPlayer(player) then
		return nil, "Try again in a moment"
	end
	local day, r = PlayerData.ClaimDaily(player, Config.Days)
	if not day or not r then
		return nil, "Already claimed today: come back tomorrow!"
	end
	if r.Gems and r.Gems > 0 then
		LoopState.AddCurrency(player, 0, r.Gems, true) -- the profile follows (LoopState.OnGemsChanged)
	end
	if r.BoostMinutes and r.BoostMinutes > 0 then
		ShopPerks.Publish(player)
	end
	task.spawn(PlayerData.SaveNow, player)
	publish(player)
	return day, nil
end

remote.OnServerEvent:Connect(function(player: Player, kind: unknown)
	if kind ~= "Claim" then
		return
	end
	local now = os.clock()
	if now - (lastAsk[player] or -math.huge) < 0.8 then
		return
	end
	lastAsk[player] = now
	if player:GetAttribute("InLobby") ~= true then
		refuse(player, "Claim it in the lobby")
		return
	end
	local day, why = grant(player)
	if not day then
		refuse(player, why or "Try again in a moment")
		return
	end
	remote:FireClient(player, "Claimed", { Day = day })
end)

-- (A, 2026-12-12) a first visit's Day 1, claimed quietly (no "Claimed" to the client, so no window or sound)
local function quietFirst(player: Player)
	if not firstVisit(player) then
		return
	end
	local nextDay, ready = PlayerData.DailyState(player, #Config.Days)
	if not ready or nextDay ~= 1 or not PlayerData.CanSpend(player) or not LoopState.GetPlayer(player) then
		return
	end
	grant(player)
end

PlayerData.OnLoaded(function(player: Player)
	quietFirst(player)
	publish(player)
end)
Players.PlayerRemoving:Connect(function(player: Player)
	lastAsk[player] = nil
end)

-- a new UTC day makes the reward claimable again for players who stay
task.spawn(function()
	while true do
		task.wait(1)
		for _, p in Players:GetPlayers() do
			quietFirst(p) -- (A, 2026-12-12) its LoopState may come after the load
			publish(p)
		end
	end
end)
