--!strict
-- PaidRandomPolicy (Agent B, 2026-12-15, record B-2026-12-15-classes; vault "00 Projects/Weekend Heist/Classes - Design"
-- section 6): the game's ONE PolicyService caller for paid random items. Gems are sold for Robux, so a gem spin of the
-- CLASSES is one; so is a bought PRIZE WHEEL spin. Extracted from WheelService.checkPolicy (B, 2026-11-28, record
-- B-2026-11-28-wheel-compliance) with the same rule, and shared by Systems/ClassSystem and WheelService.
--   * Allowed(player) -> boolean, never yields: true only when the last finished check read
--     ArePaidRandomItemsRestricted == false. FAILS CLOSED: an error after the tries, a missing key, a check still running
--     or never run = not allowed.
--   * Check(player) -> boolean? (yields): the result already known, else one check (a check already running is waited
--     for, never doubled). nil = the player left meanwhile (nothing is set then).
--   * Recheck(player) -> boolean (yields): a new check unless one started less than RECHECK s ago (the CLASSES window
--     calls it when it opens; this also fixes the wheel's "checked once at join, never again").
--   * OnResult(fn(player, allowed)): called after every finished check (WheelService keeps its WheelPaid attribute with it).
--   * Studio only: the ServerStorage attribute DevPaidRandomRestricted (set in Edit or in Play) makes every player
--     restricted; any value but nil / false counts as on (it fails closed too). Never read outside Studio.
--   * (B, 2026-12-15, review fix) a check whose PolicyService reads all fail keeps the last real answer when there is one
--     (no listener call then): a PolicyService outage during a later recheck never downgrades an allowed player (their
--     bought wheel spins, the CLASSES window) for the rest of the session. With no earlier answer it still fails closed
--     (not allowed, and Known). No wait after the last failed try (a failing check takes about 6 s plus 3 reads).
--   * (B, 2026-12-20, record B-2026-12-20-xmas-build; contracts B-2026-12-18-xmas-contracts Q3) Answered(player) -> boolean,
--     never yields: true only once a PolicyService read SUCCEEDED for this player. Unlike Known, a first check whose reads
--     all failed is no answer: Systems/XmasCrates calls that "unknown" (LOADING), never "restricted". Additive: Allowed /
--     Known / Check / Recheck / OnResult are unchanged. Studio only: the ServerStorage attribute DevPaidRandomUnknown
--     makes Answered false for everyone (the crates' "policy unknown" test; nothing else reads Answered).

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local IS_STUDIO = RunService:IsStudio()
local TRIES = 3 -- PolicyService reads per check (waits 2 and 4 s between them; WheelService also waited 6 s after the last)
local RECHECK = 30 -- s: Recheck runs a new check at most this often per player
local WAIT_RUNNING = 25 -- s at most a caller waits for a check that is already running

local PaidRandomPolicy = {}

local allowed: { [Player]: boolean } = {} -- the last finished check (true = PolicyService allows paid random items)
local startedAt: { [Player]: number } = {} -- os.clock() when the last check started
local running: { [Player]: boolean } = {}
local answered: { [Player]: boolean } = {} -- (B, 2026-12-20) a PolicyService read succeeded (Answered)
local listeners: { (Player, boolean) -> () } = {}

-- the Studio test switch (see the header)
local function devRestricted(): boolean
	if not IS_STUDIO then
		return false
	end
	local v = ServerStorage:GetAttribute("DevPaidRandomRestricted")
	return v ~= nil and v ~= false
end

-- one PolicyService read, the WheelService rule as it was: an error is tried again and never read as allowed (a missing
-- key = restricted). Returns the answer and whether every try failed (then the answer is false); nil = the player left
local function read(player: Player): (boolean?, boolean)
	for try = 1, TRIES do
		local ok, info = pcall(function()
			return PolicyService:GetPolicyInfoForPlayerAsync(player)
		end)
		if not player.Parent then
			return nil, false
		end
		if ok and type(info) == "table" then
			return info.ArePaidRandomItemsRestricted == false, false
		end
		if try < TRIES then
			task.wait(try * 2)
		end
	end
	if not player.Parent then
		return nil, false
	end
	return false, true
end

function PaidRandomPolicy.Allowed(player: Player): boolean
	return allowed[player] == true and not devRestricted()
end

-- has a check finished for this player (the answer of Allowed is PolicyService's, not the fail-closed default)
function PaidRandomPolicy.Known(player: Player): boolean
	return allowed[player] ~= nil
end

-- one check (or the one already running); nil = the player left
local function run(player: Player): boolean?
	if running[player] then
		local t0 = os.clock()
		while running[player] and player.Parent and os.clock() - t0 < WAIT_RUNNING do
			task.wait(0.1)
		end
		if not player.Parent then
			return nil
		end
		return PaidRandomPolicy.Allowed(player)
	end
	running[player] = true
	startedAt[player] = os.clock()
	local paid, failed = read(player)
	running[player] = nil
	if paid == nil or not player.Parent then
		return nil
	end
	if failed and allowed[player] ~= nil then
		return PaidRandomPolicy.Allowed(player) -- the outage keeps the last real answer (see the header)
	end
	allowed[player] = paid
	if not failed then
		answered[player] = true -- (B, 2026-12-20)
	end
	local result = PaidRandomPolicy.Allowed(player)
	for _, fn in listeners do
		task.spawn(fn, player, result)
	end
	return result
end

-- (B, 2026-12-20, record B-2026-12-20-xmas-build) has a PolicyService read SUCCEEDED for this player (see the header)
function PaidRandomPolicy.Answered(player: Player): boolean
	if IS_STUDIO then
		local v = ServerStorage:GetAttribute("DevPaidRandomUnknown")
		if v ~= nil and v ~= false then
			return false
		end
	end
	return answered[player] == true
end

function PaidRandomPolicy.Check(player: Player): boolean?
	if allowed[player] ~= nil and not running[player] then
		return PaidRandomPolicy.Allowed(player)
	end
	return run(player)
end

function PaidRandomPolicy.Recheck(player: Player): boolean
	local at = startedAt[player]
	if not running[player] and at ~= nil and os.clock() - at < RECHECK then
		return PaidRandomPolicy.Allowed(player)
	end
	return run(player) == true
end

function PaidRandomPolicy.OnResult(fn: (Player, boolean) -> ())
	table.insert(listeners, fn)
end

Players.PlayerRemoving:Connect(function(player: Player)
	allowed[player] = nil
	startedAt[player] = nil
	running[player] = nil
	answered[player] = nil -- (B, 2026-12-20)
end)

return PaidRandomPolicy
