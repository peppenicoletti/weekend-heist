--!strict
-- PlaytimeGifts (Agent A, 2026-12-15, record A-2026-12-15-playtime-gifts; user: "fai piccola icona per il gift, con regali
-- graduali in base al play time fino ad arrivare a mezz'ora, il regalo dopo che si sta sbloccando non si vede", then "Ogni
-- partita", "oltre ad a anche cose come ampliazione zaino, presa di tot. percento non troppo poco", "c'e l icona dei regali
-- a tempo che fa animazioni quando e pronto col timer nell icona"; mockups approved: "Approve, build them"; vault note
-- "Weekend Heist - Retention Rewards"). The heist's playtime gifts: RetentionConfig.HeistGifts.Ladder, 8 gifts at minutes of
-- active play in the heist, restarting every heist. Started by Systems/Retention (Retention.Start, on its buff clock); the
-- HUD icon and the gifts window are StarterPlayerScripts/GiftClient; the boosts show in the buff tray (PerkBadges).
--   * The clock: +1 s each second while Retention's buff clock runs (in a heist, not won, no victory scene, no event
--     cutscene), the player is not out (Eliminated), not in the first heist's tutorial (TutStep) and moved more than 1 stud
--     in the last IdleAfter s. It waits at a gift's minute until that gift is opened.
--   * A gift is due when the clock reaches its minute. The client opens it (Remotes.PlaytimeGifts "Open": by itself when no
--     scene is up, or at once on a tap); OpenAfter s later the server gives it anyway. In order, one per call.
--   * Rewards: Tokens = Minutes minutes of this player's income now (the tool's Cash per s x 60, through
--     LoopState.TokensFor: their token bonus and passes, without this ladder's own 2x), at least TokenFloor, paid flat
--     (LoopState.AddCurrency); Gems = earned gems (AddCurrency, not bought: the 2x GEMS pass and WEEKEND RUSH double them);
--     Grab = +Add items on every take until the heist ends (VaultSystem collect hook, as QuestSystem's GRAB boost: the
--     raid's GRAB AMOUNT multiplies it, fractions carried); Bag = +Add of the bag's capacity (LoopState.AddCapacityBonus,
--     never the hands, like the talent); X2 = 2x tokens for Seconds of the buff clock (LoopState.AddStatBonus
--     "TokenBonus"); Big = Gems + Minutes minutes of income.
--   * Player attributes: PGiftNo (the next gift, 1..8; 9 = all opened), PGiftPlay (s this heist), PGiftFrom / PGiftAt (s of
--     the last and the next gift), PGiftVal (the next gift's tokens), PGiftGrab / PGiftBag (0.25 = +25%), PGiftX2Left (s).
--     To the client: Remotes.PlaytimeGifts "Opened", i, tokens, gems given.
--   * A player who leaves and comes back to the same server keeps their ladder (never a second one); going back to the
--     lobby (Studio's one-server loop) starts a new one. A continued heist (HeistSave) is a new server: a new ladder.
--   * (A, 2026-12-17, record A-2026-12-16-fix-gifts) The minutes scale with the crew and the difficulty
--     (HeistGifts.CrewScale x DifficultyScale, at most 1, fixed when the clock first runs: ReplicatedStorage CrewSize, else
--     the players in the heist; Difficulty). Player attribute PGiftMins = "1,2,3,..." when scaled. On the win
--     (LoopState.OnCompleted) the gifts not opened yet give their gems (client event "Finished", count, gems) if the clock
--     reached FinishShare of gift 8's time. Studio: ReplicatedStorage DevGiftCrew = n tests a crew of n.
--   * Studio: ReplicatedStorage attribute DevGiftFast = true: a gift minute lasts 6 s (the daily gifts' switch).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Systems = script.Parent
local LoopState = require(Systems:WaitForChild("LoopState")) :: any
local PlayerData = require(Systems:WaitForChild("PlayerData")) :: any
local Analytics = require(Systems:WaitForChild("Analytics")) :: any
local FreeBuffs = require(Systems:WaitForChild("FreeBuffs")) :: any -- (A, 2026-12-17) free token boosts: one at a time
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local LoopConfig = require(Shared:WaitForChild("LoopConfig")) :: any
local Config = (require(Shared:WaitForChild("RetentionConfig")) :: any).HeistGifts
local ModeConfig = require(Shared:WaitForChild("Christmas"):WaitForChild("ModeConfig")) :: any -- (B, 2026-12-17)

local PlaytimeGifts = {}

local IS_STUDIO = RunService:IsStudio()

type State = {
	Play: number, -- s of the clock this heist
	Next: number, -- the next gift (#Ladder + 1 = all opened)
	DueAt: number?, -- os.clock() the next gift became due
	Grab: number, Bag: number, -- shares won (0.25 = +25%)
	X2Left: number, -- s of 2x tokens left
	GrabCarry: number, -- the grab's fraction of an item
	MovedAt: number, LastPos: Vector3?,
	Scale: number?, -- this heist's ladder scale (crew size x difficulty), fixed when the clock first runs
}
local states: { [Player]: State } = {}
local kept: { [number]: State } = {} -- left this server mid-ladder: theirs again if they come back
local remote: RemoteEvent? = nil
local buffRuns: (Player) -> boolean = function()
	return false
end
local started = false

local function fresh(): State
	return { Play = 0, Next = 1, DueAt = nil, Grab = 0, Bag = 0, X2Left = 0, GrabCarry = 0, MovedAt = os.clock(), LastPos = nil }
end

local function inHeist(player: Player): boolean
	return player:GetAttribute("InGame") == true and player:GetAttribute("InLobby") ~= true
end

-- the ladder's scale now: CrewScale[crew size] x DifficultyScale[Difficulty], at most 1
local function scaleNow(): number
	local size = ReplicatedStorage:GetAttribute("CrewSize")
	local dev = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevGiftCrew") else nil
	if typeof(dev) == "number" then
		size = dev
	end
	local n = if typeof(size) == "number" and size >= 1 then math.floor(size) else 0
	if n < 1 then
		for _, p in Players:GetPlayers() do
			if inHeist(p) then
				n += 1
			end
		end
	end
	local crew = Config.CrewScale or { 1 }
	local c = crew[math.clamp(n, 1, #crew)] or 1
	local d = (Config.DifficultyScale or {})[tostring(ReplicatedStorage:GetAttribute("Difficulty") or "Normal")] or 1
	return math.clamp(c * d, 0.2, 1)
end

-- gift i's minute at this scale: rounded, at least one more than the gift before
local function minuteOf(i: number, scale: number): number
	local m = 0
	for j = 1, i do
		m = math.max(m + 1, math.floor(Config.Ladder[j].Minute * scale + 0.5))
	end
	return m
end

-- s of the clock when gift i is due (nil: no such gift)
local function secondsOf(i: number, st: State): number?
	if not Config.Ladder[i] then
		return nil
	end
	local fast = IS_STUDIO and ReplicatedStorage:GetAttribute("DevGiftFast") == true
	return minuteOf(i, st.Scale or 1) * (if fast then 6 else 60)
end

-- the scaled minutes for the client's window ("1,2,3,..."; nil when not scaled)
local function minutesText(st: State): string?
	local s = st.Scale
	if not s or s >= 1 then
		return nil
	end
	local list = {}
	for i = 1, #Config.Ladder do
		list[i] = tostring(minuteOf(i, s))
	end
	return table.concat(list, ",")
end

local function clockRuns(player: Player): boolean
	local step = player:GetAttribute("TutStep")
	return buffRuns(player) and player:GetAttribute("Eliminated") ~= true and not (typeof(step) == "number" and step > 0)
end

-- the tokens of `minutes` minutes of this player's income now (nil outside a heist)
local function tokensFor(player: Player, st: State, minutes: number): number?
	if not LoopState.GetPlayer(player) then
		return nil
	end
	local def = Economy.Tools[LoopState.GetTool(player)] or Economy.Tools.Hand
	local cash = if def and typeof(def.Cash) == "number" then def.Cash else 5.6
	local base = cash * 60 * minutes / (LoopConfig.MoneyPerToken or 1)
	local n = LoopState.TokensFor(player, base) / (if st.X2Left > 0 and inHeist(player) and FreeBuffs.Runs(player, "Token", "GiftX2") then 2 else 1)
	return math.max(Config.TokenFloor, math.floor(n / 10 + 0.5) * 10)
end

local function set(player: Player, k: string, v: any)
	if player:GetAttribute(k) ~= v then
		player:SetAttribute(k, v)
	end
end

local function publish(player: Player, st: State)
	local g = Config.Ladder[st.Next]
	set(player, "PGiftNo", st.Next)
	set(player, "PGiftPlay", math.floor(st.Play))
	set(player, "PGiftFrom", if st.Next > 1 then secondsOf(st.Next - 1, st) else 0)
	set(player, "PGiftAt", secondsOf(st.Next, st))
	set(player, "PGiftMins", minutesText(st))
	set(player, "PGiftVal", if g and (g.Kind == "Tokens" or g.Kind == "Big") then tokensFor(player, st, g.Minutes or 1) else nil)
	set(player, "PGiftGrab", if st.Grab > 0 then st.Grab else nil)
	set(player, "PGiftBag", if st.Bag > 0 then st.Bag else nil)
	set(player, "PGiftX2Left", if st.X2Left > 0 then math.ceil(st.X2Left) else nil)
end

-- gives the next gift when it is due; true when given
local function give(player: Player, st: State): boolean
	local i = st.Next
	local g = Config.Ladder[i]
	local at = secondsOf(i, st)
	if not g or not at or st.Play < at or not player.Parent or not LoopState.GetPlayer(player) then
		return false
	end
	local gems = if g.Kind == "Gems" or g.Kind == "Big" then g.Gems or 0 else 0
	if gems > 0 and not PlayerData.CanSpend(player) then
		return false -- (the save cannot take gems now: due again next second)
	end
	local tokens = if g.Kind == "Tokens" or g.Kind == "Big" then tokensFor(player, st, g.Minutes or 1) or 0 else 0
	st.Next = i + 1
	st.DueAt = nil
	if g.Kind == "Grab" then
		st.Grab += g.Add or 0
	elseif g.Kind == "Bag" then
		st.Bag += g.Add or 0
	elseif g.Kind == "X2" then
		st.X2Left += g.Seconds or 0
	end
	local added = 0
	if tokens > 0 or gems > 0 then
		added = LoopState.AddCurrency(player, tokens, gems)
	end
	if g.Kind == "Bag" then
		LoopState.Republish(player) -- (the capacity grew)
	end
	publish(player, st)
	if remote then
		(remote :: RemoteEvent):FireClient(player, "Opened", i, tokens, added)
	end
	Analytics.Custom(player, "HeistGift", { tostring(i), tostring(g.Kind) })
	return true
end

-- one second of a player's clock
local function step(player: Player, st: State)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local pos = root.Position
		if not st.LastPos or (pos - (st.LastPos :: Vector3)).Magnitude > 1 then
			st.MovedAt = os.clock()
		end
		st.LastPos = pos
	end
	local runs = clockRuns(player)
	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length) the 2x waits while another free token boost runs (FreeBuffs)
	if runs and st.X2Left > 0 and FreeBuffs.Runs(player, "Token", "GiftX2") then
		st.X2Left = math.max(0, st.X2Left - 1)
	end
	if runs and not st.Scale then
		st.Scale = scaleNow() -- (the crew and the difficulty are set by the time the heist's clock runs)
		publish(player, st)
	end
	local at = secondsOf(st.Next, st)
	if at then
		if st.Play < at and runs and os.clock() - st.MovedAt < Config.IdleAfter then
			st.Play = math.min(at, st.Play + 1)
		end
		if st.Play >= at then
			if not st.DueAt then
				st.DueAt = os.clock()
			elseif os.clock() - (st.DueAt :: number) >= Config.OpenAfter and give(player, st) then
				return -- (published by give)
			end
		end
	end
	publish(player, st)
end

-- back in the lobby: the next heist has a new ladder
local function reset(player: Player)
	local st = states[player]
	if not st or (st.Play <= 0 and st.Next == 1) then
		if st then
			st.Scale = nil -- (the next heist may have another crew or difficulty)
		end
		return
	end
	local hadBag = st.Bag > 0
	local new = fresh()
	states[player] = new
	if hadBag then
		LoopState.Republish(player)
	end
	publish(player, new)
end

local function added(player: Player)
	if states[player] then
		return
	end
	local st = kept[player.UserId] or fresh()
	kept[player.UserId] = nil
	st.MovedAt, st.LastPos, st.DueAt = os.clock(), nil, nil
	states[player] = st
	player:GetAttributeChangedSignal("InLobby"):Connect(function()
		if player:GetAttribute("InLobby") == true then
			reset(player)
		end
	end)
	publish(player, st)
end

-- the win: the gifts not opened yet are opened; only their gems last past the heist (tokens and boosts end with it).
-- Only if the clock reached FinishShare of gift 8's time (an AFK player gets nothing)
local function finish(player: Player, st: State, tries: number?)
	local n = #Config.Ladder
	local last = secondsOf(n, st)
	if st.Next > n or not last or not player.Parent or not LoopState.GetPlayer(player) then
		return
	end
	if st.Play < (Config.FinishShare or 0.5) * last then
		return
	end
	local gems = 0
	for i = st.Next, n do
		local g = Config.Ladder[i]
		if g.Kind == "Gems" or g.Kind == "Big" then
			gems += g.Gems or 0
		end
	end
	if gems > 0 and not PlayerData.CanSpend(player) then
		local k = (tries or 0) + 1
		if k <= 5 then -- (the save cannot take gems now: try again, the clock has stopped)
			task.delay(2, finish, player, st, k)
		end
		return
	end
	local count = n - st.Next + 1
	st.Next = n + 1
	st.DueAt = nil
	local added = if gems > 0 then LoopState.AddCurrency(player, 0, gems) else 0
	publish(player, st)
	if remote then
		(remote :: RemoteEvent):FireClient(player, "Finished", count, added)
	end
	Analytics.Custom(player, "HeistGiftFinish", { tostring(count), tostring(added) })
end

function PlaytimeGifts.Start(runs: ((Player) -> boolean)?)
	if started then
		return
	end
	started = true
	if runs then
		buffRuns = runs
	end
	local r = Instance.new("RemoteEvent")
	r.Name = "PlaytimeGifts"
	r.Parent = ReplicatedStorage:WaitForChild("Remotes", math.huge)
	remote = r
	local lastAsk: { [Player]: number } = {}
	r.OnServerEvent:Connect(function(player: Player, what: any)
		if typeof(what) ~= "string" or what ~= "Open" then -- (the only call; the server checks the gift is due)
			return
		end
		local now = os.clock()
		if now - (lastAsk[player] or -math.huge) < 0.5 then
			return
		end
		lastAsk[player] = now
		local st = states[player]
		if st then
			give(player, st)
		end
	end)

	-- 2x tokens: one more multiplier on TokenBonus
	LoopState.AddStatBonus(function(player: Player, stat: string): number
		if stat ~= "TokenBonus" then
			return 1
		end
		local st = states[player]
		return if st and st.X2Left > 0 and inHeist(player) and FreeBuffs.Runs(player, "Token", "GiftX2") then 2 else 1
	end)
	-- (A, 2026-12-17, record A-2026-12-17-rebalance-length; user: a free buff on a free buff adds time, not effect) the
	-- gift's 2x is a free token boost: with a bonus quest's TOKENS boost or FAVORITE only the stronger runs, the other waits
	FreeBuffs.Register("Token", "GiftX2", function(player: Player): number
		local st = states[player]
		return if st and st.X2Left > 0 and inHeist(player) then 2 else 1
	end)
	-- the bag: a share of the bag's capacity, next to the talent's
	if LoopState.AddCapacityBonus then
		LoopState.AddCapacityBonus(function(player: Player): number
			local st = states[player]
			return if st and st.Bag > 0 then st.Bag else 0
		end)
	else
		warn("[PlaytimeGifts] LoopState.AddCapacityBonus is missing: the BAG gifts add no capacity")
	end
	-- the grab: after every take, Grab x as many items again (fractions carried), taken and shown as QuestSystem does
	local VaultSystem = require(Systems:WaitForChild("VaultSystem")) :: any
	local PickupFx = require(Systems:WaitForChild("PickupFx")) :: any
	VaultSystem.AddCollectHook(function(player: Player, n: number, lastId: number)
		local st = states[player]
		if not st or st.Grab <= 0 or typeof(n) ~= "number" or n <= 0 then
			return
		end
		local raid = player:GetAttribute("BuffGrabAmount")
		local owed = st.GrabCarry + n * st.Grab * (1 + (if typeof(raid) == "number" then math.max(0, raid) else 0))
		local whole = math.floor(owed)
		st.GrabCarry = owed - whole
		if whole > 0 then
			task.defer(function() -- (after this take's own pickup message)
				if not player.Parent then
					return
				end
				local ok, taken, kinds = pcall(VaultSystem.TakeBonus, player, lastId, whole)
				if ok and type(taken) == "table" and #taken > 0 then
					PickupFx.Send(player, taken, kinds)
				end
			end)
		end
	end)

	-- the win opens the rest (crews that end before gift 8)
	LoopState.OnCompleted(function()
		if ModeConfig.IsXmas() then
			return -- (B, 2026-12-17, record B-2026-12-17-xmas-m1-foundations) a Christmas end (the Blitz timer) is no casino win
		end
		for player, st in states do
			local ok, err = pcall(finish, player, st)
			if not ok then
				warn("[PlaytimeGifts] " .. tostring(err))
			end
		end
	end)

	Players.PlayerAdded:Connect(added)
	for _, p in Players:GetPlayers() do
		added(p)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		local st = states[player]
		states[player] = nil
		lastAsk[player] = nil
		if st and (st.Play > 0 or st.Next > 1) then
			kept[player.UserId] = st
		end
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			for player, st in states do
				if player.Parent then
					local ok, err = pcall(step, player, st)
					if not ok then
						warn("[PlaytimeGifts] " .. tostring(err))
					end
				end
			end
		end
	end)
end

return PlaytimeGifts
