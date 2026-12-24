--!strict
-- EventBuffService (Agent A, 2026-12-03, record A-2026-12-03-eight-item-list): the reward for a won GUARD RAID or JUGGERNAUT.
-- User: "buff juggernaut and police raids buffs/add them like walk speed, grab speed, grab amount, and make them scale 20%
-- stronger each every time each comes back"; answers: the players get them as a reward, 3 minutes per win.
--   * When one of the two is won (EventSystem.OnEventEnd, result "won"), every player in the game (LifeSystem.ActivePlayers)
--     gets EventConfig.Buffs[id] for Buffs.Duration s, x Buffs.Growth^(n - 1) for the n-th time that event came in this
--     match (counted at each start). (A, 2026-12-17, record A-2026-12-17-rebalance-length; user: a repeated free buff
--     stacks its time, not its effect) A reward won while another still runs: the stronger value of each stat applies
--     (was: they added up) and the new one's minutes start after the time already left, so the time adds up; at most
--     Buffs.Cap. The same event won again replaces its own values, keeping the time it had left.
--   * WALK SPEED: LoopState.AddStatBonus on "WalkSpeed"; TalentSystem.ApplyWalkSpeed sets the Humanoid at the start and end.
--   * GRAB SPEED: player attribute BuffGrabSpeed (x >= 1). ToolSystem / ToolController divide every tool's wait by it;
--     the Hand's wait comes from LoopState.GetStat("GrabCooldown") (the stat bonus here) and MountainGrab on the client.
--   * GRAB AMOUNT: after every take (VaultSystem.AddCollectHook), n x the bonus extra items (fractions carried over),
--     taken with VaultSystem.TakeBonus and shown with PickupFx, as the talents do.
--   * For the HUD: player attributes BuffWalk, BuffGrabAmount (fractions), BuffGrabSpeed, BuffUntil (server time,
--     workspace:GetServerTimeNow()), BuffFrom ("GuardRaid", "Juggernaut" or both, comma separated); a notice at the win.
--   * Cleared when the player is no longer in the heist (InGame false) or leaves; the counts restart with a new match.
-- Studio only: the BindableFunction EventBuffTest under this script gives a reward by hand: (player, "GuardRaid" |
-- "Juggernaut", n?).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Systems = script.Parent:WaitForChild("Systems")
local LoopState = require(Systems.LoopState) :: any
local VaultSystem = require(Systems.VaultSystem) :: any
local LifeSystem = require(Systems.LifeSystem) :: any
local EventSystem = require(Systems.EventSystem) :: any
local TalentSystem = require(Systems.TalentSystem) :: any
local PickupFx = require(Systems.PickupFx) :: any
local EventConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Events"):WaitForChild("EventConfig")) :: any

local B = EventConfig.Buffs
local NAMES = { GuardRaid = "RAID", Juggernaut = "JUGGERNAUT" }

type Buff = { Walk: number, GrabSpeed: number, GrabAmount: number, Until: number }
local active: { [Player]: { [string]: Buff } } = {}
local carry: { [Player]: number } = {} -- GRAB AMOUNT: the fraction of an extra item still owed
local comes: { [string]: number } = {} -- how many times each event came this match
local lastPlayed = 0

local function sums(player: Player): (number, number, number, number, string)
	local list = active[player]
	local walk, speed, amount, untilAt = 0, 0, 0, 0
	local from = {}
	if list then
		for id, b in list do
			walk = math.max(walk, b.Walk) -- (A, 2026-12-17) the stronger, not the sum
			speed = math.max(speed, b.GrabSpeed)
			amount = math.max(amount, b.GrabAmount)
			untilAt = math.max(untilAt, b.Until)
			table.insert(from, id)
		end
	end
	table.sort(from)
	local cap = B.Cap or 1
	return math.min(walk, cap), math.min(speed, cap), math.min(amount, cap), untilAt, table.concat(from, ",")
end

local function publish(player: Player)
	local walk, speed, amount, untilAt, from = sums(player)
	local on = from ~= ""
	player:SetAttribute("BuffWalk", if on then walk else nil)
	player:SetAttribute("BuffGrabSpeed", if on then 1 + speed else nil)
	player:SetAttribute("BuffGrabAmount", if on then amount else nil)
	player:SetAttribute("BuffUntil", if on then workspace:GetServerTimeNow() + math.max(0, untilAt - os.clock()) else nil)
	player:SetAttribute("BuffFrom", if on then from else nil)
	pcall(TalentSystem.ApplyWalkSpeed, player)
end

local function clear(player: Player)
	if active[player] then
		active[player] = nil
		carry[player] = nil
		publish(player)
	end
end

local function pct(x: number): string
	return tostring(math.floor(x * 100 + 0.5)) .. "%"
end

-- gives the reward of event id, the n-th of this match, to one player
local function give(player: Player, id: string, n: number)
	local base = B[id]
	if not base then
		return
	end
	local k = (B.Growth or 1) ^ math.max(0, n - 1)
	local list = active[player] or {}
	active[player] = list
	-- (A, 2026-12-17) the time adds up: this reward's minutes start when the ones still running end
	local from = os.clock()
	for _, b in list do
		from = math.max(from, b.Until)
	end
	-- (B, 2026-12-17, record B-2026-12-17-classes-stronger) ENFORCER's RAID BREAKER: an Enforcer in the crew (the player
	-- included; one counts) adds its seconds to this reward
	local okV, v = pcall(TalentSystem.CrewPerk, player, "RaidTime", false)
	local raidExtra = if okV and type(v) == "number" then math.clamp(v, 0, 120) else 0
	list[id] = {
		Walk = base.Walk * k, GrabSpeed = base.GrabSpeed * k, GrabAmount = base.GrabAmount * k,
		Until = from + (B.Duration or 180) + raidExtra,
	}
	if raidExtra > 0 then
		pcall(TalentSystem.ClassPing, player, "raid")
	end
	publish(player)
	local b = list[id]
	local minutes = math.floor(((B.Duration or 180) + raidExtra) / 60 + 0.5) -- (B, 2026-12-17) RAID BREAKER included
	local text = if b.Walk == b.GrabSpeed and b.Walk == b.GrabAmount
		then string.format("%s BEATEN! +%s SPEED, GRAB SPEED AND GRAB AMOUNT FOR %d MIN", NAMES[id] or id, pct(b.Walk), minutes)
		else string.format("%s BEATEN! +%s SPEED, +%s GRAB SPEED, +%s GRAB AMOUNT FOR %d MIN", NAMES[id] or id, pct(b.Walk), pct(b.GrabSpeed), pct(b.GrabAmount), minutes)
	-- after the event's own "won" notice
	task.delay(2.5, function()
		if player.Parent and active[player] and active[player][id] == b then
			LoopState.Notify(player, text, "good:won")
		end
	end)
end

EventSystem.OnEventStart(function(id: string)
	local played = EventSystem.Played()
	if played < lastPlayed then
		table.clear(comes) -- a new match
	end
	lastPlayed = played
	comes[id] = (comes[id] or 0) + 1
end)

EventSystem.OnEventEnd(function(id: string, result: string?)
	if result ~= "won" or not B[id] then
		return
	end
	local n = math.max(1, comes[id] or 1)
	for _, p in LifeSystem.ActivePlayers() do
		give(p, id, n)
	end
end)

-- WALK SPEED and the Hand's GRAB SPEED, as stat multipliers
LoopState.AddStatBonus(function(player: Player, stat: string): number
	if not active[player] then
		return 1
	end
	local walk, speed = sums(player)
	if stat == "WalkSpeed" then
		return 1 + walk
	elseif stat == "GrabCooldown" then
		return 1 / (1 + speed)
	end
	return 1
end)

-- GRAB AMOUNT: extra items after a take
VaultSystem.AddCollectHook(function(player: Player, n: number, lastId: number)
	if not active[player] then
		return
	end
	local _, _, amount = sums(player)
	if amount <= 0 then
		return
	end
	local owed = (carry[player] or 0) + n * amount
	local whole = math.floor(owed)
	carry[player] = owed - whole
	if whole > 0 then
		task.defer(function() -- after this take's own pickup message
			if not player.Parent then
				return
			end
			local taken, kinds = VaultSystem.TakeBonus(player, lastId, whole)
			if #taken > 0 then
				PickupFx.Send(player, taken, kinds)
			end
		end)
	end
end)

-- the end of a reward, leaving the heist, leaving the game
task.spawn(function()
	while true do
		task.wait(0.5)
		local now = os.clock()
		for player, list in active do
			if not player.Parent or player:GetAttribute("InGame") ~= true then
				clear(player)
			else
				local changed = false
				for id, b in list do
					if now >= b.Until then
						list[id] = nil
						changed = true
					end
				end
				if next(list) == nil then
					active[player] = nil
					carry[player] = nil
					changed = true
				end
				if changed then
					publish(player)
				end
			end
		end
	end
end)
Players.PlayerRemoving:Connect(function(player)
	active[player] = nil
	carry[player] = nil
end)

if RunService:IsStudio() then
	local test = Instance.new("BindableFunction")
	test.Name = "EventBuffTest"
	test.OnInvoke = function(player: Player, id: string, n: number?)
		if not B[id] then
			return "unknown event"
		end
		give(player, id, n or 1)
		return "ok"
	end
	test.Parent = script
end
