--!strict
-- EventSystem (Agent B, 2026-11-16): the world-event schedule, the rains and the loot on the floor (record
-- B-2026-11-16-world-events; numbers in Shared.Events.EventConfig).
--   * Clock: seconds of play, counted while at least one player is in the game (LifeSystem.AnyInGame); it stops when the
--     vault is burned or at game over. First event at FirstAt, then every Interval (random in between).
--   * Choice: the first GoodFirst events are good; a bad event needs its From minute and (NegativeNeedsWeapon) a player in
--     the game who owns a weapon; never two bad events in a row; never the same event twice in a row; after two good ones
--     a bad one comes if it can.
--   * Phases: Warning (countdown banner) -> Active -> Idle. Rains last Duration; the guard raid ends when every guard is
--     down; the juggernaut when it is KO'd. A bad event holds the next one until AfterBad s after it ends.
--   * Rains are personal: the server picks each player's drops around them (on the floor, never on props) and sends them
--     to that player only; the client shows them falling and asks for a pickup when the player runs over one; the server
--     checks the owner, the time and the distance, then pays (LoopState.AddCurrency). Token rain total = IncomeMinutes x
--     the game's average income so far x the player's Token Bonus (at least Min).
--   * Loot piles (a KO'd guard's sack, the bag of a player who is out): server models on the floor; walking over one puts
--     what fits in the bag (LoopState.LootToBag); after Loot.Linger s the rest goes back to the vault mountain.
--   * State folder ReplicatedStorage.EventState: Phase, Event, StartsAt / EndsAt (server time), Played (s of play), Count,
--     GuardsLeft, GuardsTotal, BossId (the juggernaut model's name).
--   * Studio test hooks: ReplicatedStorage attribute DevEvent = "<event id>" starts that event now (after the warning);
--     DevEventClock = seconds sets the clock; DevEventsOnStart = "TokenRain,GemRain" (set in Edit, kept into Play) plays
--     those events one after the other as soon as a player is in the game (user 2026-11-16: "appena entro nel playtest
--     voglio vedere una pioggia di token e di gemme"). An entry "Id@minutes" (e.g. "Juggernaut@50") first sets the clock to
--     that minute of play, so a test can try each juggernaut level; "Id~seconds" waits that long first, counted down on
--     the HUD's next-event timer with the event's kind as the hint (e.g. "TokenRain~15,GuardRaid~20"). All three do nothing on live servers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EventConfig = require(ReplicatedStorage.Shared.Events.EventConfig)
local LoopState = require(script.Parent.LoopState)
local VaultSystem = require(script.Parent.VaultSystem)
local LifeSystem = require(script.Parent.LifeSystem)
local EnemySystem = require(script.Parent.EnemySystem)

local R = EventConfig.Rain
local IS_STUDIO = RunService:IsStudio()

local EventSystem = {}

type Drop = { Kind: string, Value: number, Pos: Vector3, LandAt: number, ExpireAt: number }
type Rain = { Kind: string, Total: number, Plan: { number }, Index: number, Values: { number }, Big: { boolean }, Drops: { [string]: Drop } }
type Pile = { Model: Model, Pos: Vector3, Money: number, Items: { [string]: number }, ExpireAt: number, Label: TextLabel? }

local remote: RemoteEvent? = nil
local state: Folder? = nil
local played = 0 -- seconds of play
local nextAt = EventConfig.FirstAt
-- the next event's forecast for the HUD timer (user 2026-11-16: "metti un timer per il prossimo evento", with a good / bad
-- hint): the good-or-bad coin is thrown when the next event is scheduled (plannedRoll) and pick() uses that same throw,
-- so the hint matches what comes unless the rules change meanwhile (somebody buys a first weapon, a player leaves); the
-- HUD shows the live forecast. EventState: NextAt (server time of the warning), NextIn (seconds, while paused), NextSpan
-- (seconds from scheduling to the warning), NextKind ("Good" / "Bad" / ""), NextPaused (nobody in the game: the clock stops)
local plannedRoll = Random.new():NextNumber()
local scheduledAt = 0
local pubAt, pubIn, pubKind, pubSpan = -1, -1, "?", -1
local pubPaused: boolean? = nil
local phase = "Idle"
local current: string? = nil
local startsAt = 0 -- os.clock() when the warned event starts
local endsAt = 0 -- os.clock() when a rain ends (its drops can still be taken until they expire)
local history: { string } = {}
local rains: { [Player]: Rain } = {}
local dropSeq = 0
local piles: { Pile } = {}
local pileFolder: Folder? = nil
local guardsTotal = 0
local stopped = false
local rng = Random.new()
local devQueue: { { Id: string, At: number?, Gap: number?, Armed: boolean? } }? = nil -- DevEventsOnStart, still to play (At = minute of play to set first, Gap = idle seconds before it, shown on the HUD timer)
local devKind: string? = nil -- while a queued event with a Gap waits: its kind, for the HUD's hint

local function fire(player: Player?, ...: any)
	local r = remote
	if not r then
		return
	end
	if player then
		r:FireClient(player, ...)
	else
		r:FireAllClients(...)
	end
end

local function setState(name: string, value: any)
	if state then
		state:SetAttribute(name, value)
	end
end

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

-- ===== floor points (drops only land on the floors, never on props) =====
local floorParts: { BasePart } = {}
local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Include
local blockParams = RaycastParams.new()
blockParams.FilterType = Enum.RaycastFilterType.Exclude
local mountainCenter: Vector3? = nil
local mountainRadius = 0

local function floorPointNear(center: Vector3): Vector3?
	for _ = 1, 10 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = math.sqrt(rng:NextNumber((R.Radius[1] / R.Radius[2]) ^ 2, 1)) * R.Radius[2]
		local p = center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local mc = mountainCenter
		if not mc or (Vector3.new(p.X, 0, p.Z) - Vector3.new(mc.X, 0, mc.Z)).Magnitude > mountainRadius then
			local top = Vector3.new(p.X, 24, p.Z)
			-- the first thing straight below must be a floor part (not a slot machine, a rack or a wall)
			local any = workspace:Raycast(top, Vector3.new(0, -30, 0), blockParams)
			if any and table.find(floorParts, any.Instance :: BasePart) then
				return any.Position
			end
		end
	end
	return nil
end

-- ===== rains =====
local function averageIncomePerMinute(): number
	local minutes = math.max(3, played / 60)
	local burned = LoopState.GetTotal() - LoopState.GetVault() -- everything out of the vault (most of it burns soon)
	return burned / minutes
end

local function startRain(kind: string)
	local cfg = if kind == "TokenRain" then R.Tokens else R.Gems
	for _, p in LifeSystem.ActivePlayers() do
		local n = cfg.Drops
		local big: { boolean } = {}
		local units = 0
		for i = 1, n do
			big[i] = i % cfg.BigEvery == 0
			units += if big[i] then cfg.BigMult else 1
		end
		local values: { number } = {}
		local total = 0
		if kind == "TokenRain" then
			local bonus = LoopState.GetStat(p, "TokenBonus", 1)
			total = math.max(R.Tokens.Min, math.floor(R.Tokens.IncomeMinutes * averageIncomePerMinute() * bonus))
			local unit = total / units
			for i = 1, n do
				values[i] = math.max(1, math.floor(unit * (if big[i] then cfg.BigMult else 1) + 0.5))
			end
		else
			for i = 1, n do
				values[i] = R.Gems.Each * (if big[i] then cfg.BigMult else 1)
			end
		end
		-- when each drop starts falling: spread over the rain, a little random
		local plan: { number } = {}
		local now = os.clock()
		for i = 1, n do
			plan[i] = now + (i - 1) / n * R.Duration + rng:NextNumber(0, R.Duration / n)
		end
		table.sort(plan)
		rains[p] = { Kind = kind, Total = total, Plan = plan, Index = 1, Values = values, Big = big, Drops = {} }
	end
end

-- where each player with a rain was over the last ~1.2 s (sampled every 0.1 s): a pickup is checked against all of them,
-- so a fast runner is not refused because they already moved on when the request arrives (playtest 2026-11-16)
local trail: { [Player]: { Vector3 } } = {}
local trailAt = 0
local function sampleTrails(now: number)
	if now < trailAt then
		return
	end
	trailAt = now + 0.1
	for p in rains do
		local root = LifeSystem.RootOf(p)
		if root then
			local t = trail[p]
			if not t then
				t = {}
				trail[p] = t
			end
			table.insert(t, root.Position)
			if #t > 12 then
				table.remove(t, 1)
			end
		end
	end
	for p in trail do
		if not rains[p] then
			trail[p] = nil
		end
	end
end

local function stepRains(now: number)
	sampleTrails(now)
	for p, rain in rains do
		if not p.Parent then
			rains[p] = nil
			continue
		end
		local batch = {}
		while rain.Index <= #rain.Plan and rain.Plan[rain.Index] <= now do
			local i = rain.Index
			rain.Index += 1
			local root = LifeSystem.RootOf(p)
			local pos = if root and LifeSystem.IsActive(p) then floorPointNear(root.Position) else nil
			if pos then
				dropSeq += 1
				local id = tostring(dropSeq)
				local kind = if rain.Kind == "TokenRain" then "Token" else "Gem"
				local d: Drop = { Kind = kind, Value = rain.Values[i], Pos = pos, LandAt = now + R.Fall, ExpireAt = now + R.Fall + R.Duration + R.Linger }
				rain.Drops[id] = d
				table.insert(batch, { Id = id, Kind = kind, Value = d.Value, Pos = pos, Big = rain.Big[i], Fall = R.Fall, Life = d.ExpireAt - now })
			end
		end
		if #batch > 0 then
			fire(p, "Drops", batch)
		end
		-- forget expired drops; a finished rain with nothing left goes
		local left = false
		for id, d in rain.Drops do
			if now > d.ExpireAt + 1 then
				rain.Drops[id] = nil
			else
				left = true
			end
		end
		if not left and rain.Index > #rain.Plan then
			rains[p] = nil
		end
	end
end

-- a pickup request: ids the client ran over (it already showed them taken)
function EventSystem.Collect(player: Player, ids: unknown)
	if typeof(ids) ~= "table" then
		return
	end
	local rain = rains[player]
	if not rain then
		return
	end
	local root = LifeSystem.RootOf(player)
	if not root or not LifeSystem.IsActive(player) then
		return
	end
	local now = os.clock()
	local tokens, gems = 0, 0
	local count = 0
	for _, id in ids :: { any } do
		count += 1
		if count > 40 then
			break
		end
		if typeof(id) == "string" then
			local d = rain.Drops[id]
			local near = d ~= nil and (root.Position - d.Pos).Magnitude <= R.ServerReach
			if d and not near and trail[player] then
				for _, pos in trail[player] do
					if (pos - d.Pos).Magnitude <= R.ServerReach then
						near = true
						break
					end
				end
			end
			if d and now >= d.LandAt - 0.35 and now <= d.ExpireAt + 0.5 and near then
				rain.Drops[id] = nil
				if d.Kind == "Token" then
					tokens += d.Value
				else
					gems += d.Value
				end
			end
		end
	end
	if tokens > 0 or gems > 0 then
		LoopState.AddCurrency(player, tokens, gems)
	end
end

-- the juggernaut's KO: a shower of gems around its body, for every player in the game (personal, like a rain)
local function gemShower(at: Vector3, perPlayer: number?)
	local cfg = { PerPlayer = perPlayer or EventConfig.Juggernaut.Gems.PerPlayer, Drops = EventConfig.Juggernaut.Gems.Drops }
	for _, p in LifeSystem.ActivePlayers() do
		local now = os.clock()
		local per = math.max(1, math.floor(cfg.PerPlayer / cfg.Drops))
		local rem = math.max(0, cfg.PerPlayer - per * cfg.Drops) -- the first `rem` drops carry one more, so the total is exact
		local batch = {}
		local rain = rains[p]
		if not rain then
			rain = { Kind = "GemRain", Total = 0, Plan = {}, Index = 1, Values = {}, Big = {}, Drops = {} }
			rains[p] = rain
		end
		for i = 1, cfg.Drops do
			local value = per + (if i <= rem then 1 else 0)
			local a = rng:NextNumber(0, math.pi * 2)
			local r = rng:NextNumber(2, 11)
			local pos = Vector3.new(at.X + math.cos(a) * r, at.Y, at.Z + math.sin(a) * r)
			local hit = workspace:Raycast(pos + Vector3.new(0, 12, 0), Vector3.new(0, -30, 0), blockParams)
			if hit then
				pos = hit.Position
			end
			dropSeq += 1
			local id = tostring(dropSeq)
			local fall = 0.5 + i * 0.04
			local d: Drop = { Kind = "Gem", Value = value, Pos = pos, LandAt = now + fall, ExpireAt = now + fall + 30 }
			(rain :: Rain).Drops[id] = d
			table.insert(batch, { Id = id, Kind = "Gem", Value = value, Pos = pos, Big = i % 4 == 0, Fall = fall, Life = d.ExpireAt - now, From = at + Vector3.new(0, 6, 0) })
		end
		fire(p, "Drops", batch)
	end
end

-- ===== loot piles =====
local function pileLabelText(money: number): string
	return "$" .. tostring(math.floor(money))
end

local function dropLoot(at: Vector3, money: number, items: { [string]: number })
	if money <= 0 then
		return
	end
	local model = Instance.new("Model")
	model.Name = "LootPile"
	local base = Instance.new("Part")
	base.Name = "Sack"
	base.Shape = Enum.PartType.Ball
	base.Size = Vector3.new(2.2, 2.2, 2.2)
	base.Color = Color3.fromRGB(150, 110, 60)
	base.Material = Enum.Material.Fabric
	base.Anchored = true
	base.CanCollide = false
	base.CanQuery = false
	base.CanTouch = false
	base.CFrame = CFrame.new(at + Vector3.new(0, 0.9, 0))
	base.Parent = model
	-- a few bundles spilling out (green, gold, white for diamonds), anchored decor
	local kinds = { { "Cash", Color3.fromRGB(80, 160, 70) }, { "Gold", Color3.fromRGB(255, 196, 40) }, { "Diamond", Color3.fromRGB(190, 240, 255) } }
	for _, k in kinds do
		local n = math.min(4, items[k[1]] or 0)
		for _ = 1, n do
			local b = Instance.new("Part")
			b.Size = if k[1] == "Cash" then Vector3.new(1.2, 0.3, 0.6) else Vector3.new(0.7, 0.35, 0.4)
			b.Color = k[2]
			b.Material = if k[1] == "Diamond" then Enum.Material.Glass else Enum.Material.SmoothPlastic
			b.Anchored = true
			b.CanCollide = false
			b.CanQuery = false
			b.CanTouch = false
			local a = rng:NextNumber(0, math.pi * 2)
			local r = rng:NextNumber(1.1, 2.2)
			b.CFrame = CFrame.new(at + Vector3.new(math.cos(a) * r, 0.2, math.sin(a) * r)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0)
			b.Parent = model
		end
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 80)
	light.Range = 8
	light.Brightness = 1.2
	light.Parent = base
	local bb = Instance.new("BillboardGui")
	bb.Name = "Label"
	bb.Size = UDim2.fromOffset(140, 40)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 90
	bb.LightInfluence = 0
	bb.Parent = base
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.FontFace = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
	t.TextScaled = true
	t.TextColor3 = Color3.fromRGB(140, 255, 90)
	t.Text = pileLabelText(money)
	t.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 3
	st.Parent = t
	model.PrimaryPart = base
	model:SetAttribute("Money", money)
	model.Parent = pileFolder
	table.insert(piles, { Model = model, Pos = at, Money = money, Items = table.clone(items), ExpireAt = os.clock() + EventConfig.Loot.Linger, Label = t })
	fire(nil, "LootDrop", at, money)
end

local function returnLoot(money: number, items: { [string]: number })
	local m = LoopState.LootToVault(items)
	if m > 0 then
		VaultSystem.Restore(m, items)
	end
end

local function stepPiles(now: number)
	for i = #piles, 1, -1 do
		local pile = piles[i]
		local done = false
		for _, p in LifeSystem.ActivePlayers() do
			local root = LifeSystem.RootOf(p)
			if root and (root.Position - pile.Pos).Magnitude <= EventConfig.Loot.PickupRadius + 1.5 then
				local money, moved = LoopState.LootToBag(p, pile.Items)
				if money > 0 then
					for k, n in moved do
						pile.Items[k] = (pile.Items[k] or 0) - n
					end
					pile.Money -= money
					fire(p, "LootTaken", money, pile.Money > 0)
					if pile.Money <= 0 then
						done = true
						break
					end
					pile.Model:SetAttribute("Money", pile.Money)
					if pile.Label then
						pile.Label.Text = pileLabelText(pile.Money)
					end
				end
			end
		end
		if not done and now >= pile.ExpireAt then
			returnLoot(pile.Money, pile.Items)
			done = true
		end
		if done then
			pile.Model:Destroy()
			table.remove(piles, i)
		end
	end
end

-- ===== the schedule =====
local function anyoneArmed(): boolean
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevAllWeapons") == true then
		return true
	end
	for _, p in LifeSystem.ActivePlayers() do
		local owned = p:GetAttribute("WeaponsOwned")
		if typeof(owned) == "string" and owned ~= "" then
			return true
		end
	end
	return false
end

local function pick(): string?
	local n = #history
	local last = history[n]
	local lastGood = last == nil or EventConfig.Events[last].Good
	local prevGood = n < 2 or EventConfig.Events[history[n - 1]].Good
	local goods, bads = {}, {}
	for _, id in EventConfig.Order do
		local ev = EventConfig.Events[id]
		if id ~= last then
			if ev.Good then
				table.insert(goods, id)
			elseif n >= EventConfig.GoodFirst and lastGood and played >= (ev.From or 0) and (not EventConfig.NegativeNeedsWeapon or anyoneArmed()) then
				table.insert(bads, id)
			end
		end
	end
	local pool = goods
	if #bads > 0 then
		-- after two good events a bad one comes; otherwise even odds between good and bad
		if (lastGood and prevGood and n >= EventConfig.GoodFirst) or plannedRoll < 0.5 then
			pool = bads
		end
	end
	if #pool == 0 then
		pool = goods
	end
	if #pool == 0 then
		return nil
	end
	local total = 0
	for _, id in pool do
		total += EventConfig.Events[id].Weight
	end
	local x = rng:NextNumber(0, total)
	for _, id in pool do
		x -= EventConfig.Events[id].Weight
		if x <= 0 then
			return id
		end
	end
	return pool[#pool]
end

-- what pick() would choose if the clock were at atTime: "Good", "Bad" or "" (nothing allowed)
local function forecast(atTime: number): string
	local n = #history
	local last = history[n]
	local lastGood = last == nil or EventConfig.Events[last].Good
	local prevGood = n < 2 or EventConfig.Events[history[n - 1]].Good
	local hasGood, hasBad = false, false
	for _, id in EventConfig.Order do
		local ev = EventConfig.Events[id]
		if id ~= last then
			if ev.Good then
				hasGood = true
			elseif n >= EventConfig.GoodFirst and lastGood and atTime >= (ev.From or 0) and (not EventConfig.NegativeNeedsWeapon or anyoneArmed()) then
				hasBad = true
			end
		end
	end
	if hasBad and ((lastGood and prevGood and n >= EventConfig.GoodFirst) or plannedRoll < 0.5) then
		return "Bad"
	end
	return if hasGood then "Good" elseif hasBad then "Bad" else ""
end

-- the HUD's next-event timer: written only when a value really changes (NextAt drifts only when the clock pauses or jumps)
local function publishNext()
	local left = math.max(0, nextAt - played)
	local paused = not LifeSystem.AnyInGame()
	if paused ~= pubPaused then
		pubPaused = paused
		setState("NextPaused", paused)
	end
	if paused then
		local inSec = math.floor(left * 10 + 0.5) / 10
		if inSec ~= pubIn then
			pubIn = inSec
			setState("NextIn", inSec)
		end
	else
		local at = serverNow() + left
		if math.abs(at - pubAt) > 0.35 then
			pubAt = at
			setState("NextAt", at)
		end
	end
	local span = math.max(1, nextAt - scheduledAt)
	if math.abs(span - pubSpan) > 0.5 then
		pubSpan = span
		setState("NextSpan", span)
	end
	local kind = devKind or forecast(nextAt)
	if kind ~= pubKind then
		pubKind = kind
		setState("NextKind", kind)
	end
end

local function announce(id: string)
	phase = "Warning"
	current = id
	startsAt = os.clock() + EventConfig.Warning
	setState("Phase", "Warning")
	setState("Event", id)
	setState("StartsAt", serverNow() + EventConfig.Warning)
	fire(nil, "Warn", id)
end

local function minutesSince(from: number?): number
	return math.max(0, (played - (from or 0)) / 60)
end

local function begin(id: string)
	phase = "Active"
	table.insert(history, id)
	setState("Phase", "Active")
	setState("Count", #history)
	local ev = EventConfig.Events[id]
	local active = #LifeSystem.ActivePlayers()
	if id == "TokenRain" or id == "GemRain" then
		startRain(id)
		endsAt = os.clock() + R.Duration
		setState("EndsAt", serverNow() + R.Duration)
	elseif id == "GuardRaid" then
		-- the raid's number in this game picks its tier: the first raid is the easiest (user 2026-11-16)
		local G = EventConfig.Guard
		local raidNo = 0
		for _, h in history do
			if h == "GuardRaid" then
				raidNo += 1
			end
		end
		local tier = G.Tiers[math.clamp(raidNo, 1, #G.Tiers)]
		local count = math.min(G.Max, (tier.Count or G.Count) + G.PerExtraPlayer * math.max(0, active - 1))
		local health = tier.Health or G.Health
		setState("RaidNo", raidNo)
		guardsTotal = count
		setState("GuardsTotal", count)
		setState("GuardsLeft", count)
		EnemySystem.SpawnGuards(count, health, tier)
	elseif id == "Juggernaut" then
		local J = EventConfig.Juggernaut
		-- the minute of play picks its level: early = an easier boss fight (user 2026-11-16)
		local level = 1
		for i, t in J.Tiers do
			if played >= (t.From or 0) then
				level = i
			end
		end
		local tier = J.Tiers[level]
		local health = math.floor((tier.Health or J.Health) * (1 + J.PerExtraPlayer * math.max(0, active - 1)))
		setState("BossLevel", level)
		setState("BossMax", health)
		EnemySystem.SpawnJuggernaut(health, tier, level)
	end
	fire(nil, "Start", id)
end

local function finish(result: string?)
	local id = current
	local wasGood = id ~= nil and EventConfig.Events[id].Good
	phase = "Idle"
	current = nil
	setState("Phase", "Idle")
	setState("Event", "")
	if id and not wasGood then
		nextAt = math.max(nextAt, played + EventConfig.AfterBad)
	end
	-- (Studio test queue) the next queued event with a gap starts its countdown now, so the HUD timer never shows the
	-- normal schedule in between
	local q = devQueue
	local head = q and q[1]
	if head and head.Gap and not head.Armed and not stopped then
		head.Armed = true
		if head.At then
			played = head.At * 60
		end
		nextAt = played + head.Gap
		scheduledAt = played
		devKind = if EventConfig.Events[head.Id].Good then "Good" else "Bad"
	end
	publishNext()
	fire(nil, "End", id, result)
end

local function schedule()
	nextAt = played + rng:NextNumber(EventConfig.Interval[1], EventConfig.Interval[2])
	scheduledAt = played
	plannedRoll = rng:NextNumber()
end

-- ===== public =====
function EventSystem.Init(r: RemoteEvent, folder: Folder)
	remote = r
	state = folder
	setState("Phase", "Idle")
	setState("Event", "")
	setState("Played", 0)
	setState("Count", 0)
	local pf = Instance.new("Folder")
	pf.Name = "WH_LootPiles"
	pf.Parent = workspace
	pileFolder = pf
	-- floors: the map's Floors folder (casino carpet, raid floor, vault tiles); the vault's money mountain is avoided
	local casino = workspace:FindFirstChild("Casino")
	local floors = casino and casino:FindFirstChild("Map") and casino.Map:FindFirstChild("Floors")
	if floors then
		for _, f in floors:GetChildren() do
			if f:IsA("BasePart") then
				table.insert(floorParts, f)
			end
		end
	end
	local vaultFloor = floors and floors:FindFirstChild("VaultFloorTiles")
	if vaultFloor and vaultFloor:IsA("BasePart") then
		mountainCenter = vaultFloor.Position
		mountainRadius = 43 -- LoopConfig.Mountain.Radius 40 + a margin
	end
	local exclude: { Instance } = {}
	for _, n in { "WH_Enemies", "WH_LootPiles" } do
		local f = workspace:FindFirstChild(n)
		if f then
			table.insert(exclude, f)
		end
	end
	blockParams.FilterDescendantsInstances = exclude
	EnemySystem.SetHandlers(dropLoot, returnLoot, gemShower)
	EnemySystem.OnKO(function(e)
		if current == "GuardRaid" and e.Kind == "Guard" then
			setState("GuardsLeft", EnemySystem.Remaining("Guard"))
		end
	end)
	-- a player who is out of the game drops their bag where they fell
	LifeSystem.OnOut(function(player, where)
		local money, items = LoopState.StealFromBag(player, 1)
		if money > 0 then
			local pos = where or Vector3.new(0, 0.5, 40)
			local hit = workspace:Raycast(pos + Vector3.new(0, 3, 0), Vector3.new(0, -20, 0), blockParams)
			dropLoot(if hit then hit.Position else pos, money, items)
		end
		rains[player] = nil
	end)
	local function shutdown()
		stopped = true
		EnemySystem.DespawnAll()
		if phase ~= "Idle" then
			finish("stopped")
		end
	end
	LifeSystem.OnGameOver(shutdown)
	LoopState.OnCompleted(shutdown)
	Players.PlayerRemoving:Connect(function(p)
		rains[p] = nil
	end)
end

local acc = 0
function EventSystem.Step(dt: number)
	local now = os.clock()
	stepRains(now)
	acc += dt
	if acc < 0.2 then
		return
	end
	local step = acc
	acc = 0
	stepPiles(now)
	if stopped then
		return
	end
	-- Studio hooks
	if IS_STUDIO then
		local clock = ReplicatedStorage:GetAttribute("DevEventClock")
		if typeof(clock) == "number" then
			ReplicatedStorage:SetAttribute("DevEventClock", nil)
			played = clock
		end
		local dev = ReplicatedStorage:GetAttribute("DevEvent")
		if typeof(dev) == "string" and EventConfig.Events[dev] and phase == "Idle" then
			ReplicatedStorage:SetAttribute("DevEvent", nil)
			announce(dev)
		end
		local onStart = ReplicatedStorage:GetAttribute("DevEventsOnStart")
		if devQueue == nil and typeof(onStart) == "string" and onStart ~= "" then
			local list = {}
			for item in onStart:gmatch("[^,%s]+") do
				-- "Id", "Id@minutes", "Id~seconds", "Id@minutes~seconds"
				local id = item:match("^(%a+)")
				if id and EventConfig.Events[id] then
					table.insert(list, { Id = id, At = tonumber(item:match("@([%d%.]+)")), Gap = tonumber(item:match("~([%d%.]+)")) })
				end
			end
			devQueue = list
		end
		local q = devQueue
		if q and #q > 0 and phase == "Idle" and #LifeSystem.ActivePlayers() > 0 then
			local nextDev = q[1]
			if nextDev.Gap and not nextDev.Armed then
				-- a gap first: the HUD timer counts it down with this event's kind as the hint
				nextDev.Armed = true
				if nextDev.At then
					played = nextDev.At * 60
				end
				nextAt = played + nextDev.Gap
				scheduledAt = played
				devKind = if EventConfig.Events[nextDev.Id].Good then "Good" else "Bad"
			elseif not nextDev.Gap or played >= nextAt then
				table.remove(q, 1)
				if nextDev.At and not nextDev.Armed then
					played = nextDev.At * 60
				end
				devKind = nil
				announce(nextDev.Id)
				schedule() -- the normal schedule takes over after the queue
			end
		end
		if q then
			-- Studio diagnostic: what the test queue is doing
			local head = q[1]
			local info = string.format("%d left%s | phase %s", #q, if head then (" | next " .. head.Id .. (if head.Armed then " (armed)" else "")) else "", phase)
			if ReplicatedStorage:GetAttribute("DevQueueInfo") ~= info then
				ReplicatedStorage:SetAttribute("DevQueueInfo", info)
			end
		end
	end
	if LifeSystem.AnyInGame() then
		played += step
	end
	setState("Played", math.floor(played))
	publishNext()
	if phase == "Idle" then
		-- (a Studio test queue in progress plays its own events: the normal pick waits until it is empty)
		if played >= nextAt and #LifeSystem.ActivePlayers() > 0 and not (devQueue and #devQueue > 0) then
			local id = pick()
			if id then
				announce(id)
			end
			schedule()
		end
	elseif phase == "Warning" then
		if now >= startsAt and current then
			begin(current)
		end
	elseif phase == "Active" then
		if current == "TokenRain" or current == "GemRain" then
			if now >= endsAt then
				finish("done")
			end
		elseif current == "GuardRaid" then
			local left = EnemySystem.Remaining("Guard")
			setState("GuardsLeft", left)
			if left <= 0 then
				finish("won")
			end
		elseif current == "Juggernaut" then
			local boss = EnemySystem.Living("Juggernaut")[1]
			setState("BossHealth", if boss then boss.Health else 0)
			if EnemySystem.Remaining("Juggernaut") <= 0 then
				finish("won")
			end
		end
	end
end

function EventSystem.Played(): number
	return played
end

return EventSystem
