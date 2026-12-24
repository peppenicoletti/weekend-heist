--!strict
-- EventSystem (Agent B, 2026-11-16): the world-event schedule, the rains and the loot on the floor (record
-- B-2026-11-16-world-events; numbers in Shared.Events.EventConfig).
--   * Clock: seconds of play, counted while at least one player is in the game (LifeSystem.AnyInGame); it stops when the
--     vault is burned or at game over. First event at FirstAt, then every Interval (both random in a range: 5-7 min).
--   * Choice (B, 2026-11-28, user): one weighted roll per event on EventConfig.Odds' row for the minute of play (0-15:
--     the two rains 50/50; 15-30: rains 20/20, guard raid 50, juggernaut 10; 30+: 20/20/30/30); the first GoodFirst events
--     are good, a bad event needs its From minute and (NegativeNeedsWeapon) a player in the game who owns a weapon.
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
--   * Entrance cutscene of a bad event (A, 2026-11-17; EventConfig.Cutscene): one GUARD ACCESS door for the whole event;
--     EventState CutId, CutLen, CutDoorPos, then CutAt (server time of its first frame; 0 = none). The clients'
--     EventCutscenes renders it from those; EnemySystem brings the enemies through the door and holds them until it ends.
--   * Studio test hooks: ReplicatedStorage attribute DevEvent = "<event id>" starts that event now (after the warning);
--     DevEventClock = seconds sets the clock; DevEventsOnStart = "TokenRain,GemRain" (set in Edit, kept into Play) plays
--     those events one after the other as soon as a player is in the game (user 2026-11-16: "appena entro nel playtest
--     voglio vedere una pioggia di token e di gemme"). An entry "Id@minutes" (e.g. "Juggernaut@50") first sets the clock to
--     that minute of play, so a test can try each juggernaut level; "Id~seconds" waits that long first, counted down on
--     the HUD's next-event timer with the event's kind as the hint (e.g. "TokenRain~15,GuardRaid~20"). All three do nothing on live servers.
--   * Studio test loop of the entrance cutscenes (A, user 2026-11-17: "scatta la prima cutscene e 5 secondi dopo che
--     finisce scatta l'altra"): ReplicatedStorage attribute DevCutsceneLoop = true, or a UserId (then only while that
--     player is in the playtest); set in Edit, kept into Play. EventConfig.Cutscene.Loop: the first cutscene First s
--     after somebody is in the game, then the next one Gap s after each ends, in Order, with no warning; the enemies
--     are removed Clear s after their cutscene (no fight) and the normal schedule waits. Nothing on live servers.
--   * Difficulty (2026-11-20, record B-2026-11-20-difficulty-maps; Shared/DifficultyConfig): a raid brings Guards x the guards
--     (Max too) with GuardHealth x their HP; the juggernaut has JuggernautHealth x its HP; the gem rains and the juggernaut's
--     shower give Gems x the gems (whole drops, the total exact). The schedule is the same on every difficulty.
--   * Arm-up before the raids (A, user 2026-11-25, record A-2026-11-25-raids-royalvault; EventConfig.ArmUp): on NORMAL,
--     from a minute before the raids, a player with no weapon gets the Baseball Bat free if they can't afford it, else
--     the tutorial's guide to it (player attribute ArmGuide, StarterPlayerScripts/TutorialClient); a player guided for
--     ArmUp.Grace s counts as armed. See stepArmUp.
--   * Balance fixes (2026-11-20, record B-2026-11-20-difficulty-balance): the Juggernaut's level minutes x the difficulty's
--     JuggernautPace (its level follows progress in the longer matches); with FreeBat (HARD / IMPOSSIBLE) the bad events
--     come even if nobody bought a weapon; a knock-out saved by an extra life (LifeSystem.OnRevive) drops the bag as a
--     player who is out does, and tells the player.
--   * Late stop (B, 2026-12-07, record B-2026-12-07-hud-badges-boss-bar; user: "verso la fine del game disattiva gli
--     eventi, magari arrivati ad un 90 percento"): once the HUD's LOOTED shows EventConfig.StopAtLooted (Shared/
--     LootedDisplay of LoopState.LootedShare) no new event is picked (lateOff); one already warned or running ends
--     normally. EventState LateStop = true from then; the HUD's forecast (NextKind) turns "".
--   * Pity and an earlier start (A, 2026-12-15, user, record A-2026-12-15-events-pity): choose() multiplies every bad
--     event's weight by EventConfig.Pity.ByStreak for the bad events in a row at the end of the history (after a good one
--     x1.5, after one bad x0.5 and no juggernaut, after two only good ones): never more than two in a row. The state is
--     the history, so the forecast and a resume follow it. The first event waits for the tutorial (TutorialGap); a bad
--     event running at a quit starts again after the resume (Restore, resumeId).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EventConfig = require(ReplicatedStorage.Shared.Events.EventConfig)
-- (B, 2026-12-17, Christmas update, record B-2026-12-17-xmas-m1-foundations) the Juggernaut and the guard raids only where
-- the game mode allows them (Shared/Christmas/ModeConfig: not in the Christmas modes)
local ModeConfig = require(ReplicatedStorage.Shared.Christmas.ModeConfig)
local LoopState = require(script.Parent.LoopState)
local VaultSystem = require(script.Parent.VaultSystem)
local LifeSystem = require(script.Parent.LifeSystem)
local EnemySystem = require(script.Parent.EnemySystem)
local DifficultySystem = require(script.Parent.DifficultySystem)
local WeaponConfig = require(ReplicatedStorage.Shared.Weapons.WeaponConfig) -- (A, 2026-11-25) the arm-up's bat
local ShopPrice = require(ReplicatedStorage.Shared:WaitForChild("ShopPrice")) -- (A, 2026-11-25) its price for that player
local LootedDisplay = require(ReplicatedStorage.Shared:WaitForChild("LootedDisplay")) -- (B, 2026-12-07) the late stop
-- (B, 2026-12-18, RackV2) Shared/ReleaseFlags.RackV2: no bags, so the extra life's notice names the loot
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local R = EventConfig.Rain
local IS_STUDIO = RunService:IsStudio()

local EventSystem = {}

type Drop = { Kind: string, Value: number, Pos: Vector3, LandAt: number, ExpireAt: number }
type Rain = { Kind: string, Total: number, Plan: { number }, Index: number, Values: { number }, Big: { boolean }, Drops: { [string]: Drop } }
type Pile = { Model: Model, Pos: Vector3, Money: number, Items: { [string]: number }, ExpireAt: number, Label: TextLabel? }

local remote: RemoteEvent? = nil
local state: Folder? = nil
local played = 0 -- seconds of play
local nextAt = Random.new():NextNumber(EventConfig.FirstAt[1], EventConfig.FirstAt[2])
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
local cutLoop = { At = nil :: number?, ClearAt = nil :: number?, N = 0 } -- DevCutsceneLoop: os.clock() of the next cutscene's start and of the enemies' removal, cutscenes played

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

-- (A, 2026-12-16, record A-2026-12-16-fix-intro-ftue; readiness audit S3: a still child got 8 tokens from a whole rain) a
-- share of the drops lands close (Rain.Near), and a drop with no floor in the big ring tries close to the player instead of
-- being lost
local function floorPointNear(center: Vector3, near: boolean?): Vector3?
	local nearR = if (R :: any).Near then (R :: any).Near.Radius else R.Radius[2]
	for try = 1, 20 do
		local lo, hi = R.Radius[1], R.Radius[2]
		if near or try > 10 then
			hi = nearR
		end
		local a = rng:NextNumber(0, math.pi * 2)
		local r = math.sqrt(rng:NextNumber((lo / hi) ^ 2, 1)) * hi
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
			-- x the difficulty's Gems (B, 2026-11-20): whole drops, the rain's total exact (the extra gems go to the big drops first)
			local mult = DifficultySystem.Current().Gems
			local want, sum = 0, 0
			for i = 1, n do
				local base = R.Gems.Each * (if big[i] then cfg.BigMult else 1)
				want += base * mult
				values[i] = math.floor(base * mult)
				sum += values[i]
			end
			local extra = math.floor(want + 0.5) - sum
			for pass = 1, 2 do
				for i = 1, n do
					if extra > 0 and (pass == 2 or big[i]) then
						values[i] += 1
						extra -= 1
					end
				end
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
			local nearDrop = (R :: any).Near ~= nil and rng:NextNumber() < (R :: any).Near.Share -- (A, 2026-12-16, S3)
			local pos = if root and LifeSystem.IsActive(p) then floorPointNear(root.Position, nearDrop) else nil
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
	-- x the difficulty's Gems (B, 2026-11-20)
	local cfg = { PerPlayer = DifficultySystem.Gems(perPlayer or EventConfig.Juggernaut.Gems.PerPlayer), Drops = EventConfig.Juggernaut.Gems.Drops }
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
	t.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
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
-- (A, 2026-11-25) the arm-up (EventConfig.ArmUp): player -> the clock (played) when their guide to the bat started
local armGuided: { [Player]: number } = {}
local armNext = 0
local function hasWeapon(p: Player): boolean
	local owned = p:GetAttribute("WeaponsOwned")
	return typeof(owned) == "string" and owned ~= ""
end

local function anyoneArmed(): boolean
	if IS_STUDIO and ReplicatedStorage:GetAttribute("DevAllWeapons") == true then
		return true
	end
	if DifficultySystem.Current().FreeBat then
		return true -- HARD / IMPOSSIBLE: everyone has the free bat, and the fights come anyway (B, 2026-11-20)
	end
	for _, p in LifeSystem.ActivePlayers() do
		if hasWeapon(p) then
			return true
		end
		-- (A, 2026-11-25) guided to the bat for ArmUp.Grace s: counts as armed (they can buy it any time)
		local since = armGuided[p]
		if since and played - since >= EventConfig.ArmUp.Grace then
			return true
		end
	end
	return false
end

-- (A, 2026-11-25, user: "se il player non ha soldi gli viene data una mazza gratuita, se no viene puntato a mo' di tutorial
-- verso la mazza, questo solo se ha abbastanza soldi per prenderla") from ArmUp.Lead s before the guard raid's From
-- minute, on NORMAL: every player in the game with no weapon and not in the tutorial gets the bat free if their tokens
-- are below its price (WeaponSystem.Grant, the FreeBat path), else the guide to it (ArmGuide) until they own a weapon.
local function stepArmUp()
	local A = EventConfig.ArmUp
	if not A or not A.Enabled or DifficultySystem.Current().FreeBat then
		return
	end
	if not ModeConfig.Current().Raids then
		return -- (B, 2026-12-17) no raid to arm up for (a Christmas mode)
	end
	if played < (EventConfig.Events.GuardRaid.From or 0) - A.Lead then
		return
	end
	local def = WeaponConfig.ById[A.Weapon]
	if not def then
		return
	end
	local WeaponSystem = require(script.Parent.WeaponSystem) :: any -- at call time (its requires load after this one)
	for _, p in LifeSystem.ActivePlayers() do
		if hasWeapon(p) then
			if armGuided[p] then
				armGuided[p] = nil
				p:SetAttribute("ArmGuide", nil)
			end
		elseif (tonumber(p:GetAttribute("TutStep")) or 0) <= 0 then
			local price = ShopPrice.For(p, def.Cost)
			local tokens = tonumber(p:GetAttribute("Tokens")) or 0
			if tokens < price then
				if WeaponSystem.Grant(p, A.Weapon) then
					LoopState.Notify(p, A.FreeNotice, "good")
				end
				armGuided[p] = nil
				p:SetAttribute("ArmGuide", nil)
			elseif not armGuided[p] then
				armGuided[p] = played
				p:SetAttribute("ArmGuide", A.Weapon)
				LoopState.Notify(p, A.GuideNotice, "info")
			end
		end
	end
end

-- (B, 2026-11-28, user) the event for a moment of play: one weighted roll (plannedRoll, thrown when the event is
-- scheduled) on EventConfig.Odds' row for that minute. Only allowed events take part: good ones always; a bad one after the
-- first GoodFirst events, from its From minute and (NegativeNeedsWeapon) once a player in the game owns a weapon. An event
-- not allowed leaves its share to the others. pick() and the HUD's hint (forecast) use the same roll, so they agree.
local function oddsAt(atTime: number): { [string]: number }
	local row = EventConfig.Odds[1]
	for _, r in EventConfig.Odds do
		if atTime >= r.From then
			row = r
		end
	end
	return row.Weights
end

-- (A, 2026-12-15, user: "pity eventi negativi"; EventConfig.Pity) the bad events in a row at the end of the history. An
-- event warned but not begun yet counts too: the HUD's forecast runs during its warning (pick() only while Idle).
local function badStreak(): number
	local k = 0
	if phase == "Warning" and current then
		local ev = EventConfig.Events[current]
		if not ev or ev.Good then
			return 0
		end
		k = 1
	end
	for i = #history, 1, -1 do
		local ev = EventConfig.Events[history[i]]
		if not ev or ev.Good then
			break
		end
		k += 1
	end
	return k
end

-- a bad event's weight multiplier after that streak (1 = the Odds row as it is)
local function pityMul(id: string, streak: number): number
	local P = (EventConfig :: any).Pity
	if not P or not P.Enabled or EventConfig.Events[id].Good then
		return 1
	end
	local row = P.ByStreak[math.min(streak + 1, #P.ByStreak)]
	return row[id] or row.Bad or 1
end

local function choose(atTime: number): string?
	local n = #history + (if phase == "Warning" and current then 1 else 0) -- (A, 2026-12-15) the warned one counts
	local streak = badStreak()
	local weights = oddsAt(atTime)
	local pool: { string } = {}
	local poolW: { number } = {}
	local total = 0
	local gameMode = ModeConfig.Current() -- (B, 2026-12-17)
	for _, id in EventConfig.Order do
		local ev = EventConfig.Events[id]
		local off = (id == "Juggernaut" and not gameMode.Juggernaut) or (id == "GuardRaid" and not gameMode.Raids)
		local w = if off then 0 else (weights[id] or 0) * pityMul(id, streak)
		if w > 0 and (ev.Good or (n >= EventConfig.GoodFirst and atTime >= (ev.From or 0)
			and (not EventConfig.NegativeNeedsWeapon or anyoneArmed()))) then
			table.insert(pool, id)
			table.insert(poolW, w)
			total += w
		end
	end
	if total <= 0 then
		return nil
	end
	local x = plannedRoll * total
	for i, id in pool do
		x -= poolW[i]
		if x < 0 then
			return id
		end
	end
	return pool[#pool]
end

local function pick(): string?
	return choose(played)
end

-- (A, 2026-12-15, Quit Points rule) a bad event that was running at a quit: Restore sets it, and it is the next event
-- once a player in the game is armed (kept until then), so a quit never skips a raid. announce() clears it when it comes;
-- the pity can rule it out (only a save from before the pity could hold a third bad event in a row), then it is dropped
local resumeId: string? = nil
local function resumed(): string?
	local id = resumeId
	if id and EventConfig.Events[id] and pityMul(id, badStreak()) > 0
		and (not EventConfig.NegativeNeedsWeapon or anyoneArmed()) then
		return id
	end
	return nil
end

-- (A, 2026-12-15) a player in the game is in the tutorial (the first event waits for it)
local function inTutorial(): boolean
	for _, p in LifeSystem.ActivePlayers() do
		if (tonumber(p:GetAttribute("TutStep")) or 0) > 0 then
			return true
		end
	end
	return false
end

-- (B, 2026-12-07) the late stop: true once LOOTED shows EventConfig.StopAtLooted, latched (the HUD's number never goes
-- back); open again only if the real share falls well back (a Studio TestHeist reset), like the HUD's own start-over
local lateShut, lateAt = false, 0
local function lateOff(): boolean
	local cut = EventConfig.StopAtLooted
	if typeof(cut) ~= "number" then
		return false
	end
	local real = LoopState.LootedShare()
	if lateShut then
		if real < lateAt - 0.2 then
			lateShut = false
		else
			lateAt = math.max(lateAt, real)
		end
	elseif LootedDisplay.Percent(real) >= cut then
		lateShut, lateAt = true, real
	end
	if state and state:GetAttribute("LateStop") ~= lateShut then
		setState("LateStop", lateShut)
	end
	return lateShut
end

-- what pick() would choose if the clock were at atTime: "Good", "Bad" or "" (nothing allowed)
local function forecast(atTime: number): string
	if lateOff() then
		return "" -- (B, 2026-12-07) no more events this heist
	end
	local id = resumed() or choose(atTime)
	if not id then
		return ""
	end
	return if EventConfig.Events[id].Good then "Good" else "Bad"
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
	if id == resumeId then
		resumeId = nil -- (A 2026-12-15) the event cut by a quit comes now
	end
	phase = "Warning"
	current = id
	startsAt = os.clock() + EventConfig.Warning
	setState("Phase", "Warning")
	setState("Event", id)
	setState("StartsAt", serverNow() + EventConfig.Warning)
	fire(nil, "Warn", id)
end

-- the entrance of a bad event (A, user 2026-11-17: "la scena taglia alla porta da dove dovrebbero entrare, che viene
-- sfondata"): picks the door, tells it when to burst and publishes the cutscene's clock. Returns the Entry for EnemySystem.
local function entrance(id: string): EnemySystem.Entry
	local C = EventConfig.Cutscene
	local K = (C :: any)[id]
	local door = EnemySystem.PickDoor()
	local cutAt = serverNow() + C.Lead
	local doorPos = EnemySystem.BreachDoor(door, id, cutAt + K.Breach)
	local now = os.clock()
	if doorPos then
		setState("CutId", id)
		setState("CutLen", K.Length)
		setState("CutDoorPos", doorPos)
		setState("CutAt", if C.Enabled then cutAt else 0) -- last: a client that sees CutAt has the rest
	end
	-- with the cutscene off the enemies only wait until they are through the door
	return { Door = door, BreachAt = now + C.Lead + K.Breach, HoldUntil = now + C.Lead + (if C.Enabled then K.Length + C.Grace else K.Breach + 0.6) }
end

local function minutesSince(from: number?): number
	return math.max(0, (played - (from or 0)) / 60)
end

-- Talents (2026-11-18, record B-2026-11-18-gem-skill-tree): listeners of an event's start (id) and end (id, result: "won",
-- "done", "stopped"...). Adrenalina rewards who fought in a raid that was won.
local startListeners: { (string) -> () } = {}
local endListeners: { (string, string?) -> () } = {}
function EventSystem.OnEventStart(listener: (string) -> ())
	table.insert(startListeners, listener)
end
function EventSystem.OnEventEnd(listener: (string, string?) -> ())
	table.insert(endListeners, listener)
end

-- (A, 2026-12-07, record A-2026-12-07-fix-list-2; user: "scalare vita e altre stats boss in base alla armi equipaggiate",
-- asked: "Pieno", plus "Danno del boss", "Velocita e attacchi", "Anche le guardie") the crew's weapon power: each active
-- player's selected weapon (attribute Weapon) as its damage per second over the Baseball Bat's (at least 1; no weapon =
-- 1), averaged over the crew at the event's start. With WeaponConfig as of today: bat 1, Card Fan 1, Casino Pistol 1.27,
-- Royal Flush 2.19. Health x power (a fight lasts about as long with any weapon); damage x (1 + WEAPON_DMG_PER x
-- (power - 1)); walk and charge speed x, attack cooldowns and the guards' shot interval / (1 + WEAPON_SPEED_PER x
-- (power - 1)). The telegraphs' wind-ups stay as they are. EventState WeaponPower shows the value used.
local WEAPON_DMG_PER = 0.25 -- Royal Flush: about +30% damage
local WEAPON_SPEED_PER = 0.125 -- Royal Flush: about +15% speed and attack rate
local function weaponDps(w: any): number
	if type(w) ~= "table" or type(w.Damage) ~= "number" then
		return 0
	end
	if w.Kind == "Melee" then
		return w.Damage / math.max(0.05, w.Cooldown or 1)
	end
	local mag = math.max(1, w.MagSize or 1)
	local per = w.Damage * mag
	if type(w.FlushEvery) == "number" and type(w.FlushCards) == "number" and type(w.FlushDamage) == "number" and w.FlushEvery > 0 then
		per += math.floor(mag / w.FlushEvery) * w.FlushCards * w.FlushDamage
	end
	return per / math.max(0.05, mag * (w.FireDelay or 0.2) + (w.ReloadTime or 0))
end
local function crewWeaponPower(): number
	local byId = (WeaponConfig :: any).ById or {}
	local base = weaponDps(byId.BaseballBat)
	if base <= 0 then
		return 1
	end
	local sum, n = 0, 0
	for _, p in LifeSystem.ActivePlayers() do
		local id = p:GetAttribute("Weapon")
		local w = if typeof(id) == "string" and id ~= "" then byId[id] else nil
		sum += math.max(1, weaponDps(w) / base)
		n += 1
	end
	return if n > 0 then sum / n else 1
end
local function weaponMuls(power: number): (number, number)
	return 1 + WEAPON_DMG_PER * (power - 1), 1 + WEAPON_SPEED_PER * (power - 1)
end
local function hit(v: any, mul: number): any
	return if type(v) == "number" then math.max(1, math.floor(v * mul + 0.5)) else v
end
-- one juggernaut attack (Slam / Charge / Fire): the tier's own numbers over the base ones, scaled
local function scaledAttack(base: any, over: any, dmg: number, speed: number): { [string]: any }
	local t = table.clone(over or {})
	t.Damage = hit(t.Damage or base.Damage, dmg)
	local cd = t.Cooldown or base.Cooldown
	if type(cd) == "number" then
		t.Cooldown = cd / speed
	end
	return t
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
		-- the difficulty (B, 2026-11-20): HARD / IMPOSSIBLE x2 guards per raid (the cap too), x1.5 / x2 their HP
		local D = DifficultySystem.Current()
		count = math.max(1, math.floor(count * D.Guards + 0.5))
		health = math.floor(health * D.GuardHealth + 0.5)
		-- (A, 2026-12-07, fix list 2) x the crew's weapons (crewWeaponPower)
		local power = crewWeaponPower()
		setState("WeaponPower", math.floor(power * 100 + 0.5) / 100)
		if power > 1.001 then
			local dmg, speed = weaponMuls(power)
			health = math.floor(health * power + 0.5)
			local t = table.clone(tier)
			t.Damage = hit(tier.Damage or G.Damage, dmg)
			t.ShotDamage = hit(tier.ShotDamage or G.ShotDamage, dmg)
			t.ShotInterval = (tier.ShotInterval or G.ShotInterval) / speed
			t.Cooldown = (tier.Cooldown or G.Cooldown) / speed
			t.WalkSpeed = (tier.WalkSpeed or G.WalkSpeed) * speed
			tier = t
		end
		setState("RaidNo", raidNo)
		guardsTotal = count
		setState("GuardsTotal", count)
		setState("GuardsLeft", count)
		EnemySystem.SpawnGuards(count, health, tier, entrance(id))
	elseif id == "Juggernaut" then
		local J = EventConfig.Juggernaut
		-- the minute of play picks its level: early = an easier boss fight (user 2026-11-16)
		local level = 1
		local pace = DifficultySystem.Current().JuggernautPace -- (B, 2026-11-20) the level minutes stretch with the match
		for i, t in J.Tiers do
			if played >= (t.From or 0) * pace then
				level = i
			end
		end
		local tier = J.Tiers[level]
		-- x the difficulty's JuggernautHealth (B, 2026-11-20): HARD x2, IMPOSSIBLE x3.5
		local health = math.floor((tier.Health or J.Health) * (1 + J.PerExtraPlayer * math.max(0, active - 1)) * DifficultySystem.Current().JuggernautHealth)
		-- (A, 2026-12-07, fix list 2) x the crew's weapons (crewWeaponPower)
		local power = crewWeaponPower()
		setState("WeaponPower", math.floor(power * 100 + 0.5) / 100)
		if power > 1.001 then
			local dmg, speed = weaponMuls(power)
			health = math.floor(health * power)
			local t = table.clone(tier)
			t.Slam = scaledAttack(J.Slam, tier.Slam, dmg, speed)
			t.Charge = scaledAttack(J.Charge, tier.Charge, dmg, speed)
			t.Charge.Speed = ((tier.Charge and tier.Charge.Speed) or J.Charge.Speed) * speed
			t.Fire = scaledAttack(J.Fire, tier.Fire, dmg, speed)
			t.WalkSpeed = (tier.WalkSpeed or J.WalkSpeed) * speed
			t.EnragedSpeed = (tier.EnragedSpeed or J.EnragedSpeed) * speed
			tier = t
		end
		setState("BossLevel", level)
		setState("BossMax", health)
		EnemySystem.SpawnJuggernaut(health, tier, level, entrance(id))
	end
	fire(nil, "Start", id)
	for _, cb in startListeners do
		task.spawn(cb, id)
	end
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
		EnemySystem.RestoreDoors() -- the broken GUARD ACCESS door is whole again
		setState("CutAt", 0)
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
	if id then
		for _, cb in endListeners do
			task.spawn(cb, id, result)
		end
	end
end

local function schedule()
	nextAt = played + rng:NextNumber(EventConfig.Interval[1], EventConfig.Interval[2])
	scheduledAt = played
	plannedRoll = rng:NextNumber()
end

-- ===== Studio test loop of the entrance cutscenes (DevCutsceneLoop; see the header) =====
local function cutLoopOn(): boolean
	local v = ReplicatedStorage:GetAttribute("DevCutsceneLoop")
	return v == true or (typeof(v) == "number" and Players:GetPlayerByUserId(v) ~= nil)
end

local function stepCutLoop(now: number)
	local L = EventConfig.Cutscene.Loop
	if phase == "Active" and cutLoop.ClearAt and now >= cutLoop.ClearAt then
		-- no fight in this test: the enemies of the last cutscene go and the door is whole for the next one
		cutLoop.ClearAt = nil
		EnemySystem.DespawnAll()
		finish("stopped")
	end
	if phase ~= "Idle" then
		return
	end
	cutLoop.ClearAt = nil
	if #LifeSystem.ActivePlayers() == 0 then
		cutLoop.At = nil -- nobody in the game: the first delay again
		return
	end
	local at = cutLoop.At
	if not at then
		cutLoop.At = now + L.First
		return
	end
	if now < at then
		return
	end
	cutLoop.N += 1
	local id = L.Order[(cutLoop.N - 1) % #L.Order + 1]
	current = id
	setState("Event", id)
	begin(id) -- the real start, without the warning
	-- the pass leaves no trace: every raid of the loop is this game's first, and the schedule rules see nothing
	table.remove(history)
	setState("Count", #history)
	local len = (EventConfig.Cutscene :: any)[id].Length
	cutLoop.ClearAt = now + EventConfig.Cutscene.Lead + len + L.Clear
	cutLoop.At = now + len + L.Gap -- its first frame comes Lead later: Gap s after this one's last
end

-- ===== public =====
function EventSystem.Init(r: RemoteEvent, folder: Folder)
	remote = r
	state = folder
	setState("Phase", "Idle")
	setState("Event", "")
	setState("Played", 0)
	setState("Count", 0)
	setState("CutAt", 0)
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
	local function dropBag(player: Player, where: Vector3?)
		local money, items = LoopState.StealFromBag(player, 1)
		if money > 0 then
			local pos = where or Vector3.new(0, 0.5, 48) -- (A, 2026-12-20, record A-2026-12-20-map-light-layout) south of the dais, which is 8 south
			local hit = workspace:Raycast(pos + Vector3.new(0, 3, 0), Vector3.new(0, -20, 0), blockParams)
			dropLoot(if hit then hit.Position else pos, money, items)
		end
	end
	LifeSystem.OnOut(function(player, where)
		dropBag(player, where)
		rains[player] = nil
	end)
	-- an extra life (HARD / IMPOSSIBLE, B 2026-11-20): the same bag drop, then the player is back at the spawn
	LifeSystem.OnRevive(function(player, where)
		dropBag(player, where)
		LoopState.Notify(player, if RACK_V2 then "EXTRA LIFE USED! Your loot dropped where you fell. The next knock-out is out" -- (B, 2026-12-18, RackV2)
			else "EXTRA LIFE USED! Your bag dropped where you fell. The next knock-out is out")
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
		armGuided[p] = nil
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
	if now >= armNext then -- (A, 2026-11-25) the arm-up, once a second
		armNext = now + 1
		stepArmUp()
	end
	-- (A, 2026-12-15) the first event never during the tutorial: TutorialGap s after the last player in it is done
	if phase == "Idle" and #history == 0 and played < ((EventConfig :: any).TutorialHoldMax or 0) and inTutorial() then
		nextAt = math.max(nextAt, played + ((EventConfig :: any).TutorialGap or 0))
	end
	publishNext()
	local loopOn = IS_STUDIO and cutLoopOn() -- (A) the cutscene test loop plays its own events: the normal pick waits
	if phase == "Idle" then
		-- (a Studio test queue in progress plays its own events: the normal pick waits until it is empty)
		if played >= nextAt and #LifeSystem.ActivePlayers() > 0 and not (devQueue and #devQueue > 0) and not loopOn then
			local id = if lateOff() then nil else (resumed() or pick()) -- (B, 2026-12-07) none near the end; (A 2026-12-15) a resumed one first
			if resumeId and (not EventConfig.Events[resumeId] or pityMul(resumeId, badStreak()) <= 0) then
				resumeId = nil -- (A 2026-12-15) the pity rules it out
			end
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
	if loopOn then
		stepCutLoop(now)
	end
end

function EventSystem.Played(): number
	return played
end

-- the heist's average burned money per minute of play so far (the token rain's measure; B 2026-11-21: the Robux token packs
-- are sized on it, Systems/ShopPerks)
function EventSystem.IncomePerMinute(): number
	return averageIncomePerMinute()
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only. The event clock of a heist, to save and to put back: the
-- seconds played (the raid and juggernaut gates follow them) and the events so far. A running event is never saved; On
-- names one that was warned or under way, so that a quit does not skip it: the next event then comes 30 s after the
-- heist goes on (the usual roll decides which; A 2026-12-15: a bad one starts again, resumeId).
function EventSystem.Export(): { [string]: any }
	local h: { string } = {}
	for i = math.max(1, #history - 47), #history do
		table.insert(h, history[i])
	end
	return { P = math.floor(played), H = h, On = if phase ~= "Idle" then current else nil }
end
function EventSystem.Restore(t: any)
	if type(t) ~= "table" or phase ~= "Idle" then
		return
	end
	played = if type(t.P) == "number" and t.P == t.P then math.clamp(t.P, 0, 1e7) else 0
	table.clear(history)
	if type(t.H) == "table" then
		for _, id in t.H do
			if type(id) == "string" and #history < 64 then
				table.insert(history, id)
			end
		end
	end
	if type(t.On) == "string" then
		if history[#history] == t.On then -- it was counted when it began, and did not finish
			table.remove(history)
		end
		nextAt = played + 30
		-- (A, 2026-12-15, Quit Points rule) a bad event cut by the quit starts again; after a rain the roll decides
		local ev = EventConfig.Events[t.On]
		resumeId = if ev and not ev.Good then t.On else nil
	else
		nextAt = played + rng:NextNumber(EventConfig.Interval[1], EventConfig.Interval[2])
		resumeId = nil
	end
	scheduledAt = played
	plannedRoll = rng:NextNumber()
	setState("Played", math.floor(played))
	setState("Count", #history)
	publishNext()
end

return EventSystem
