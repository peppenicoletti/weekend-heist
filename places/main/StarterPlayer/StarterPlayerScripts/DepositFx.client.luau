--!strict
-- DepositFx (Agent A, 2026-11-12): the conveyor feed of an auto-deposit.
-- The server moves the money (Main auto-deposit on the Money Burn dais) and fires Remotes/DepositFx(player, machine,
-- kinds). Every client feeds items in pairs, one on each belt: each one drops onto the belt, rides the spinning rollers
-- and slides through a glowing slot into the burn machine itself, with a burst of flame, sparks and smoke and a furnace
-- whoosh (Assets/Sounds/FurnaceFeed). Purely visual (see spawnFeeds).
-- Instant feel (user 2026-11-12): the local player's own feed starts the moment they step on the pad, from the bag counts
-- the server publishes (BagCash/BagGold/BagDiamond); the server's DepositFx for that same deposit is then skipped.
-- Map pieces (Workspace/Casino/Map/MoneyBurn): the feed pad (part with attribute FeedMachine = machine name), Roller parts
-- (attributes Side = -1/1, Index) and FeedMouth parts (attribute Side) with FxPoint/Flames|Sparks|Smoke and a Pulse light.
-- Belts fit the machine shown (user 2026-11-14): for an evolved burn machine (B's BurnMachineAnimator publishes its sides
-- as FeedXMinus / FeedXPlus) each belt stops at that machine's side and the intake slot sits there; see followMachine.
-- Synced to the burn (user 2026-11-14): the cash on the belts is visual only. It runs exactly as long as the machine burns
-- (server BurnTimeLeft) at a pace set by the burning speed (server BurnSpeed: a bit slower than before at HOT MACHINES x1,
-- a bit faster at the top), and the count above the machine is the server's ItemsLeft, the items not burned yet.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- random pitch 0.92-1.08 on every play (Agent A, 2026-11-21, user: "never make the same action boring")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local assets = ReplicatedStorage:WaitForChild("Assets")
local sounds = assets:WaitForChild("Sounds")
local depositFx = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("DepositFx") :: RemoteEvent
local casino = workspace:WaitForChild("Casino")
local LoopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LoopConfig"))
-- Economy v5 (Agent A, 2026-11-16): every item kind, cash packs included (Shared.Economy.Kinds), rides the belts
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy"))

local TEMPLATES: { [string]: BasePart } = {}
for kind, def in Economy.Kinds do
	local t = assets:WaitForChild(def.Template, 5)
	TEMPLATES[kind] = if t and t:IsA("BasePart") then t else assets:WaitForChild("MoneyBundle") :: BasePart
end
local PAIR_SPACING = 0.5 -- seconds between pairs: both belts feed at the same time (user 2026-11-12), 4 items/s in all
local SOUND_MERGE = 0.1 -- two items entering together (one per side) make one furnace sound
local BELT_SPEED = 5 -- studs per second (was 9)
local DROP_TIME = 0.22 -- falling onto the belt
local ENTER_TIME = 0.2 -- sliding through the slot into the machine
local ROLLER_RADIUS = 0.35
local ROLLER_PITCH = 1.07 -- distance between rollers (bump rhythm)
local HEAT = Color3.fromRGB(255, 150, 70)
-- visual feed pace at HOT MACHINES x1 / at the top speed, x the old fixed one (user 2026-11-14). (A, 2026-12-03, record
-- A-2026-12-03-four-adjustments; user: "when upgrading the furnace don't make it go so much faster animation matter")
-- the top is 0.96 (was 1.3): the belt runs 1.2x faster at x12 than at x1 (was 1.6x). Visual only: the burn time is the
-- server's, and an item that would not make it drops nearer the slot (spawnItem).
local PACE_MIN, PACE_MAX = 0.8, 0.96
local BELT_HEAR = 34 -- studs: the paper flop of items landing on a belt is heard this close to the machine (fades out)
local MIN_RIDE = 0.35 -- seconds: with less burn time left than this, nothing more drops onto the belts
local SLOT_OUT = 0.1 -- an evolved machine's intake slot face sits this far out from its side
local SLOT_GAP = 0.32 -- slot face to the belt's inner end, as on v1 (face at 2.08, belt from 2.4)
local BASE_GAP = 0.12 -- the belt's box stops this far from a machine base wider than its body (FeedClear*)

type Line = {
	Side: number,
	Rollers: { BasePart },
	RollerBase: { CFrame },
	RestBase: { CFrame }, -- the map's own roller places (RollerBase changes when the belt fits an evolved machine)
	Mouth: BasePart,
	Start: Vector3,
	Finish: Vector3,
	Into: Vector3,
	Riding: number,
	Spin: number,
	Angle: number,
	Voices: { Sound },
	VoiceCursor: number,
}
-- Visual feed per machine (user 2026-11-14): the cash on the belts is visual only and runs exactly while the machine
-- burns (the server's BurnTimeLeft, counted down here between its updates, plus the own deposit it has not got yet),
-- paced by the burning speed (the server's BurnSpeed). Mix = what was deposited, for the look of the visual items.
type Feed = {
	Machine: Model,
	Mix: { [string]: number },
	ServerLeft: number,
	ServerAt: number,
	Predicted: number, -- own deposit (instant feel): burn seconds and items, until the server's DepositFx for it arrives
	PredItems: number,
	PredAt: number,
	NextSpawn: number,
	Streaming: boolean,
	Riding: number,
	Speed: number, -- belt speed of the last pair (the rollers spin with it)
	OnChange: (() -> ())?,
}
type Item = { Part: BasePart, Kind: string, Line: Line, T: number, Size: Vector3, Color: Color3, Yaw: number, Done: boolean, Burst: boolean, Q: Feed?, Start: Vector3, Speed: number, Landed: boolean? }

local lineCache: { [Model]: { Line } } = {}
local items: { Item } = {}
local pool: { [string]: { BasePart } } = {}
for kind in Economy.Kinds do
	pool[kind] = {}
end
local fxFolder = Instance.new("Folder")
fxFolder.Name = "DepositFx"
fxFolder.Parent = workspace

local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true
end

-- Where the map puts each conveyor piece (place and size), taken the first time this client sees it, before anything
-- here moves it: fitting the belts to an evolved machine and back always starts from these. With StreamingEnabled the
-- pieces arrive (and may leave) one by one; a piece that arrives is seen on arrival (the casino watcher, below).
local mapRest: { [BasePart]: { CF: CFrame, Size: Vector3 } } = setmetatable({} :: any, { __mode = "k" })
local function restOf(p: BasePart): { CF: CFrame, Size: Vector3 }
	local r = mapRest[p]
	if not r then
		r = { CF = p.CFrame, Size = p.Size }
		mapRest[p] = r
	end
	return r
end

-- the folder holding a machine's feed pad, belts and slots (Map/MoneyBurn)
local feedFolder: { [Model]: Instance } = {}
local function folderFor(machine: Model): Instance?
	local f = feedFolder[machine]
	if f and f.Parent then
		return f
	end
	for _, d in casino:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("FeedMachine") == machine.Name and d.Parent then
			feedFolder[machine] = d.Parent
			return d.Parent
		end
	end
	return nil
end

-- One line per side (rollers + intake slot). Cached only once both sides are there (fix 2026-11-14: a set built while
-- the pieces were still streaming in had one side only, and that side alone got items). Until then each call builds them
-- again; the state of the previous build (items riding, roller spin, sounds) carries over. A piece streaming in or out
-- drops the cache the same way (dropLines).
local lineStale: { [Model]: { Line } } = {}
local function linesFor(machine: Model): { Line }?
	local cached = lineCache[machine]
	if cached then
		return cached
	end
	local folder = folderFor(machine)
	if not folder then
		return nil
	end
	local old = lineStale[machine]
	local lines: { Line } = {}
	for _, side in { -1, 1 } do
		local rollers: { BasePart } = {}
		local mouth: BasePart? = nil
		for _, c in folder:GetChildren() do
			if c:IsA("BasePart") and c:GetAttribute("Side") == side then
				if c.Name == "Roller" then
					table.insert(rollers, c)
				elseif c.Name == "FeedMouth" then
					mouth = c
				end
			end
		end
		if mouth and #rollers > 0 then
			table.sort(rollers, function(a, b)
				return math.abs(restOf(a).CF.Position.X) > math.abs(restOf(b).CF.Position.X) -- outer end first
			end)
			local prev: Line? = nil
			for _, l in old or {} do
				if l.Side == side then
					prev = l
				end
			end
			local base = {}
			for i, r in rollers do
				base[i] = restOf(r).CF
			end
			local voices: { Sound } = {}
			if prev and prev.Mouth == mouth then
				voices = prev.Voices
			else
				for i = 1, 4 do
					local v = (sounds:WaitForChild("FurnaceFeed") :: Sound):Clone()
					v.Name = "FeedVoice" .. i
					v.SoundGroup = Feedback.groupFor(nil) -- (A, 2026-11-29 sound pass) SFX group (template has it too)
					v.RollOffMode = Enum.RollOffMode.InverseTapered
					v.RollOffMinDistance = 10
					v.RollOffMaxDistance = 80
					v.Parent = mouth
					table.insert(voices, v)
				end
			end
			local outer = base[1].Position
			local top = outer.Y + ROLLER_RADIUS
			local m = restOf(mouth).CF.Position
			local line: Line = {
				Side = side,
				Rollers = rollers,
				RollerBase = table.clone(base),
				RestBase = base,
				Mouth = mouth,
				Start = Vector3.new(outer.X + side * 0.4, top, m.Z),
				Finish = Vector3.new(m.X + side * 0.45, top, m.Z),
				Into = Vector3.new(side * 0.35, top, m.Z),
				Riding = if prev then prev.Riding else 0,
				Spin = if prev then prev.Spin else 0,
				Angle = if prev then prev.Angle else 0,
				Voices = voices,
				VoiceCursor = if prev then prev.VoiceCursor else 0,
			}
			if prev then
				for _, item in items do
					if item.Line == prev then
						item.Line = line -- items already on the belt ride on with the new line
					end
				end
			end
			table.insert(lines, line)
		end
	end
	if #lines == 0 then
		return nil
	end
	if #lines == 2 then
		lineCache[machine] = lines
		lineStale[machine] = nil
	else
		lineStale[machine] = lines
	end
	return lines
end
local function dropLines(machine: Model)
	local cached = lineCache[machine]
	if cached then
		lineStale[machine] = cached
		lineCache[machine] = nil
	end
end

local function takePart(kind: string): BasePart
	local list = pool[kind]
	local p = table.remove(list)
	if not p then
		p = TEMPLATES[kind]:Clone()
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
	end
	return p :: BasePart
end

local function release(item: Item)
	item.Part.Parent = nil
	item.Part.Size = item.Size
	item.Part.Color = item.Color
	item.Part.Transparency = 0
	table.insert(pool[item.Kind], item.Part)
end

local function playFeed(line: Line, kind: string, ladder: number)
	line.VoiceCursor += 1
	local voice = line.Voices[(line.VoiceCursor - 1) % #line.Voices + 1]
	local previous = line.Voices[(line.VoiceCursor - 2) % #line.Voices + 1]
	if previous ~= voice and previous.IsPlaying then
		TweenService:Create(previous, TweenInfo.new(0.08), { Volume = 0 }):Play() -- short choke: crisp, not muddy
	end
	local def = Economy.Kinds[kind]
	local pitch = if kind == "Gold" then 0.88 elseif kind == "Diamond" then 1.18 elseif def and def.Spots > 1 then 0.94 else 1
	voice.PlaybackSpeed = pitch * Feedback.pitch() * 2 ^ (ladder / 12) -- (A, 2026-11-29 sound pass) +1 semitone per consecutive item
	voice.Volume = (sounds.FurnaceFeed :: Sound).Volume * (0.85 + math.random() * 0.3)
	voice.TimePosition = 0
	voice:Play()
	task.delay(0.42, function()
		if voice.IsPlaying then
			TweenService:Create(voice, TweenInfo.new(0.18), { Volume = 0 }):Play()
		end
	end)
end

-- (A, 2026-11-29 sound pass) merge and pitch ladder are per furnace mouth (was one global 0.1 s merge): players no longer
-- starve each other; +1 semitone per consecutive item within 0.6 s, cap +6
local feedState: { [Instance]: { Sound: number, Item: number, Steps: number } } = {}
local function burst(line: Line, kind: string)
	local fx = line.Mouth:FindFirstChild("FxPoint")
	local k = if reduced() then 0.4 else 1
	local rich = if kind == "Cash" then 1 else 1.6
	if fx then
		local flames = fx:FindFirstChild("Flames") :: ParticleEmitter?
		local sparks = fx:FindFirstChild("Sparks") :: ParticleEmitter?
		local smoke = fx:FindFirstChild("Smoke") :: ParticleEmitter?
		if flames then flames:Emit(math.max(1, math.floor(6 * k * rich))) end
		if sparks then sparks:Emit(math.max(1, math.floor(7 * k * rich))) end
		if smoke and math.random() < 0.6 then smoke:Emit(1) end
	end
	local pulse = line.Mouth:FindFirstChild("Pulse") :: PointLight?
	if pulse then
		pulse.Brightness = 2.6
		TweenService:Create(pulse, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0.35 }):Play()
	end
	line.Mouth.Color = Color3.fromRGB(255, 205, 90)
	TweenService:Create(line.Mouth, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Color = Color3.fromRGB(255, 110, 25) }):Play()
	local now = os.clock()
	local st = feedState[line.Mouth]
	if not st then
		for key in feedState do
			if not key.Parent then
				feedState[key] = nil
			end
		end
		st = { Sound = -math.huge, Item = -math.huge, Steps = 0 }
		feedState[line.Mouth] = st
	end
	if now - st.Item <= 0.6 then
		st.Steps = math.min(st.Steps + 1, 6)
	else
		st.Steps = 0
	end
	st.Item = now
	if now - st.Sound >= SOUND_MERGE then
		st.Sound = now
		playFeed(line, kind, st.Steps)
	end
end

local feeds: { [Model]: Feed } = {}
local function feedFor(machine: Model): Feed
	local existing = feeds[machine]
	if existing then
		return existing
	end
	local left = machine:GetAttribute("BurnTimeLeft")
	local f: Feed = {
		Machine = machine,
		Mix = Economy.EmptyItems(),
		ServerLeft = if typeof(left) == "number" then left else 0,
		ServerAt = os.clock(),
		Predicted = 0,
		PredItems = 0,
		PredAt = 0,
		NextSpawn = 0,
		Streaming = false,
		Riding = 0,
		Speed = BELT_SPEED,
		OnChange = nil,
	}
	feeds[machine] = f
	machine:GetAttributeChangedSignal("BurnTimeLeft"):Connect(function()
		local v = machine:GetAttribute("BurnTimeLeft")
		f.ServerLeft = if typeof(v) == "number" then v else 0
		f.ServerAt = os.clock()
	end)
	return f
end
-- seconds of burning still to go on this client
local function timeLeft(f: Feed, now: number): number
	local t = math.max(0, f.ServerLeft - (now - f.ServerAt))
	if f.Predicted > 0 then
		t += math.max(0, f.Predicted - (now - f.PredAt))
	end
	return t
end
local function feedChanged(f: Feed)
	-- (Agent B, 2026-11-13) client-only attribute: items still riding in, so B's BurnMachineAnimator keeps the evolved
	-- machines busy until the last one is in (since 2026-11-14 the last one goes in as the burn ends)
	f.Machine:SetAttribute("FeedLeft", f.Riding)
	if f.OnChange then
		f.OnChange()
	end
end
local function countKinds(kinds: { string }): { [string]: number }
	local counts = Economy.EmptyItems()
	for _, kind in kinds do
		local k = if Economy.Kinds[kind] then kind else "Cash"
		counts[k] += 1
	end
	return counts
end
local function addMix(f: Feed, counts: { [string]: number }, sign: number)
	for kind in Economy.Kinds do
		f.Mix[kind] = math.max(0, (f.Mix[kind] or 0) + sign * (counts[kind] or 0))
	end
end
local function mixTotal(mix: { [string]: number }): number
	local total = 0
	for _, n in mix do
		total += n
	end
	return total
end
-- a kind drawn in proportion to the mix (the special ones first, so a lone diamond still shows)
local function pickKind(f: Feed): string
	local total = mixTotal(f.Mix)
	if total <= 0 then
		return "Cash"
	end
	local r = math.random() * total
	for _, kind in Economy.KindOrder do
		local n = f.Mix[kind] or 0
		if r < n then
			return kind
		end
		r -= n
	end
	return "Cash"
end

-- HOT MACHINES speeds by level (LoopConfig), for the pace and the own deposit's predicted burn time
local burnLevels: { number } = {}
for _, group in LoopConfig.Upgrades do
	if type(group) == "table" then
		for _, u in group do
			if type(u) == "table" and u.Stat == "BurnSpeed" and type(u.Levels) == "table" then
				for i, l in u.Levels do
					burnLevels[i] = l.Value
				end
			end
		end
	end
end
local TOP_SPEED = math.max(1, burnLevels[#burnLevels] or 1)
local function ownSpeed(): number
	local level = player:GetAttribute("Up_BurnSpeed")
	return burnLevels[if typeof(level) == "number" then level else 1] or 1
end
-- pace of the visual feed: PACE_MIN at x1 .. PACE_MAX at the top speed, linear in the speed of the batch burning
local function paceFor(f: Feed): number
	local s = f.Machine:GetAttribute("BurnSpeed")
	local speed = if typeof(s) == "number" and f.ServerLeft > 0 then s else ownSpeed()
	-- (A, 2026-11-25, furnace rework) on a log scale: the 7 levels grow +50-60% each (x1 .. x12), so every level shows
	local u = if TOP_SPEED > 1 then math.clamp(math.log(math.max(speed, 1)) / math.log(TOP_SPEED), 0, 1) else 0
	return PACE_MIN + (PACE_MAX - PACE_MIN) * u
end

-- one visual item onto a belt: its ride ends at the slot face, and it drops nearer the machine when the burn has less
-- time left than a full ride, so it is in before the burn ends
local function spawnItem(f: Feed, line: Line, kind: string, speed: number, left: number, late: number)
	local part = takePart(kind)
	local size = TEMPLATES[kind].Size
	local plane = line.Mouth.Position.X + line.Side * line.Mouth.Size.X / 2
	local finishX = plane + line.Side * size.X / 2
	local full = math.max(0, (line.Start.X - finishX) * line.Side)
	local ride = math.clamp((left - DROP_TIME - size.X / speed) * speed, 0, full)
	local start = Vector3.new(finishX + line.Side * ride, line.Start.Y, line.Start.Z)
	local item: Item = {
		Part = part, Kind = kind, Line = line, T = late, Size = size, Color = TEMPLATES[kind].Color,
		Yaw = (math.random() - 0.5) * 0.12, Done = false, Burst = false, Q = f, Start = start, Speed = speed,
	}
	part.Size = size * 0.7
	part.CFrame = CFrame.new(start + Vector3.new(0, 2.6, 0))
	part.Parent = fxFolder
	line.Riding += 1
	f.Riding += 1
	table.insert(items, item)
end

-- while a machine burns: a pair (one item per belt) every PAIR_SPACING / pace; none once less than MIN_RIDE is left
local function spawnFeeds(now: number)
	for machine, f in feeds do
		local left = timeLeft(f, now)
		if left <= MIN_RIDE then
			f.Streaming = false
		elseif now >= f.NextSpawn then
			local lines = linesFor(machine)
			if lines then
				local pace = paceFor(f)
				local speed = BELT_SPEED * pace
				-- in a running stream the pairs keep an exact beat: a pair that comes a frame late starts that much further
				-- along, so the gaps on the belts stay even at any frame rate
				local late = if f.Streaming then math.min(now - f.NextSpawn, 0.1) else 0
				for _, line in lines do
					spawnItem(f, line, pickKind(f), speed, left, late)
				end
				f.Speed = speed
				f.NextSpawn = now - late + PAIR_SPACING / pace
				f.Streaming = true
				feedChanged(f)
			end
		end
		if left <= 0 and f.Riding == 0 and f.Predicted <= 0 and mixTotal(f.Mix) > 0 then
			f.Mix = Economy.EmptyItems() -- burn over: the next one shows its own mix
		end
	end
end

-- local prediction: the own deposit starts the instant the character is over a feed pad
-- the map may still be arriving when this script starts: the pads are (re)collected lazily
local feedPads: { BasePart } = {}
local padsScannedAt = -math.huge
local function scanPads()
	local now = os.clock()
	for i = #feedPads, 1, -1 do
		if not feedPads[i].Parent then
			table.remove(feedPads, i) -- streamed out
		end
	end
	if #feedPads > 0 or now - padsScannedAt < 2 then
		return
	end
	padsScannedAt = now
	for _, d in casino:GetDescendants() do
		if d:IsA("BasePart") and typeof(d:GetAttribute("FeedMachine")) == "string" then
			table.insert(feedPads, d)
		end
	end
end
local localFeedAt = -math.huge -- when the last own feed was predicted
local localFeedSkip = false -- the server's DepositFx for it is still to come
local localFeed: { Machine: Model, Counts: { [string]: number } }? = nil -- what the prediction added
-- A machine that took only part of a bag, or refused one, is (nearly) full: the server then trickles the bag in as it
-- burns. No prediction there until it has burned everything (Burning false), so the counter never shows items that are
-- not going in.
local noPredict: { [Model]: boolean } = {}
local blockedUntil = 0
local bagAtFeed = 0
local function padUnder(position: Vector3): BasePart?
	scanPads()
	for _, pad in feedPads do
		local rel = pad.CFrame:PointToObjectSpace(position)
		if math.abs(rel.X) <= pad.Size.X / 2 + 0.5 and math.abs(rel.Z) <= pad.Size.Z / 2 + 0.5 and rel.Y >= 0 and rel.Y <= 9 then
			return pad
		end
	end
	return nil
end
local function bagCounts(): { [string]: number }
	local counts = Economy.EmptyItems()
	for kind in Economy.Kinds do
		local n = player:GetAttribute("Bag" .. kind) -- BagCash, BagGold, BagDiamond, BagPack5, ...
		counts[kind] = if typeof(n) == "number" then n else 0
	end
	return counts
end
local function dropPrediction(f: Feed)
	if f.Predicted > 0 or f.PredItems > 0 then
		f.Predicted, f.PredItems = 0, 0
		if f.OnChange then
			f.OnChange()
		end
	end
end
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	local space = player:GetAttribute("BagSpace")
	if typeof(space) ~= "number" or space <= 0 or now < blockedUntil then
		return
	end
	if localFeedSkip then
		-- waiting for the server: if its DepositFx did not come in time, it refused (e.g. machine full): back off
		if now - localFeedAt > 3 then
			localFeedSkip = false
			local guess = localFeed
			localFeed = nil
			if guess then
				local f = feedFor(guess.Machine)
				addMix(f, guess.Counts, -1)
				dropPrediction(f)
				if space >= bagAtFeed then
					blockedUntil = now + 5
					noPredict[guess.Machine] = true
				end
			end
		end
		return
	end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return
	end
	local pad = padUnder(root.Position)
	local machine = if pad then casino:FindFirstChild("BurnMachines") and casino.BurnMachines:FindFirstChild(pad:GetAttribute("FeedMachine")) else nil
	if machine and machine:IsA("Model") and not noPredict[machine] then
		local counts = bagCounts()
		local n = mixTotal(counts)
		if n > 0 then
			-- (A, 2026-12-03, record A-2026-12-03-four-adjustments; user: "putting to sell the cash") the bag empties onto the
			-- pad: a dull bag drop, a little lower for a big load
			Feedback.play("DepositDump", { speed = if n >= 200 then 0.9 else 1 })
			localFeedAt = now
			localFeedSkip = true
			bagAtFeed = space
			localFeed = { Machine = machine, Counts = counts }
			local f = feedFor(machine)
			-- the server's burn time for n items (MachineSystem.batchSeconds), until its own BurnTimeLeft arrives (Economy v5:
			-- packs are worth far more than BurnRate per second, so money / BurnRate no longer fits)
			f.Predicted = Economy.BurnSeconds(n, ownSpeed()) -- the server's formula (Shared.Economy, 2026-11-17)
			f.PredItems = n
			f.PredAt = now
			addMix(f, counts, 1)
			if f.OnChange then
				f.OnChange()
			end
		end
	end
end)
player:GetAttributeChangedSignal("BagSpace"):Connect(function()
	local space = player:GetAttribute("BagSpace")
	if typeof(space) == "number" and space < bagAtFeed then
		bagAtFeed = space
	end
end)

-- The server sends the items moved by kind ({ Cash = n, Gold = n, Diamond = n }: a full bag can be thousands of items,
-- user 2026-11-13); an array of kind names is still accepted. They only set the look of the visual feed now.
local function toCounts(kinds: { [any]: any }): { [string]: number }
	if kinds[1] ~= nil then
		return countKinds(kinds :: any)
	end
	local counts = Economy.EmptyItems()
	for kind, n in kinds do
		if typeof(kind) == "string" and Economy.Kinds[kind] and typeof(n) == "number" and n == n then
			counts[kind] = math.clamp(math.floor(n), 0, 1000000)
		end
	end
	return counts
end

depositFx.OnClientEvent:Connect(function(who: Player, machine: Model, kinds: { [any]: any })
	if typeof(machine) ~= "Instance" or not machine:IsA("Model") or typeof(kinds) ~= "table" then
		return
	end
	local got = toCounts(kinds)
	local f = feedFor(machine)
	if who == player and localFeedSkip then
		localFeedSkip = false -- the prediction already showed it
		local guess = localFeed
		localFeed = nil
		if guess and guess.Machine == machine then
			-- the server's BurnTimeLeft / ItemsLeft count it now: the prediction goes (bridged, so the feed never gaps
			-- if this message comes before the attributes)
			local now = os.clock()
			local predLeft = math.max(0, f.Predicted - (now - f.PredAt))
			if math.max(0, f.ServerLeft - (now - f.ServerAt)) < predLeft then
				f.ServerLeft, f.ServerAt = predLeft, now
			end
			for kind, n in guess.Counts do
				if n > (got[kind] or 0) then
					noPredict[machine] = true -- it took only part of the bag: (nearly) full
				end
			end
			addMix(f, guess.Counts, -1)
			addMix(f, got, 1)
			dropPrediction(f)
			return
		end
	end
	addMix(f, got, 1)
	if f.OnChange then
		f.OnChange()
	end
end)

local function easeInQuad(u: number): number
	return u * u
end
local function easeOutBack(u: number): number
	local c1, c3 = 1.4, 2.4
	return 1 + c3 * (u - 1) ^ 3 + c1 * (u - 1) ^ 2
end

RunService.RenderStepped:Connect(function(dt)
	spawnFeeds(os.clock())
	-- items
	for i = #items, 1, -1 do
		local item = items[i]
		local line = item.Line
		item.T += dt
		local half = item.Size.Y / 2
		-- the slot's outer face is where the item disappears: it rides until its front touches it, then is swallowed
		local plane = line.Mouth.Position.X + line.Side * line.Mouth.Size.X / 2
		local halfLen = item.Size.X / 2
		local finish = Vector3.new(plane + line.Side * halfLen, item.Start.Y, item.Start.Z)
		local rideLen = math.max(0, (item.Start.X - finish.X) * line.Side)
		local rideTime = rideLen / item.Speed
		local t = item.T
		local p = item.Part
		if t < DROP_TIME then
			-- falls onto the belt, growing to full size
			local u = t / DROP_TIME
			local pos = (item.Start + Vector3.new(0, 2.6, 0)):Lerp(item.Start, easeInQuad(u)) + Vector3.new(0, half, 0)
			p.Size = item.Size * (0.7 + 0.3 * math.min(1, u * 1.6))
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, item.Yaw, (1 - u) * 0.35 * line.Side)
		elseif t < DROP_TIME + rideTime then
			if not item.Landed then
				-- (A, 2026-12-03, record A-2026-12-03-four-adjustments) a soft paper flop as it lands on the belt, near the
				-- machine only (the cue's Gap merges a pair into one); random pitch through Feedback
				item.Landed = true
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") then
					local near = 1 - (root.Position - item.Start).Magnitude / BELT_HEAR
					if near > 0 then
						local def = Economy.Kinds[item.Kind]
						local heavy = if def and def.Spots > 1 then 0.88 elseif item.Kind == "Gold" then 0.82 else 1
						Feedback.play("BeltDrop", { volume = math.min(1, near * 1.4), speed = heavy })
					end
				end
			end
			-- rides the rollers: tiny bump over every roller, a hint of wobble
			local d = (t - DROP_TIME) * item.Speed
			local landing = math.max(0, 1 - (t - DROP_TIME) / 0.12) -- squash right after landing
			local bump = 0.045 * math.abs(math.sin(math.pi * d / ROLLER_PITCH))
			local pos = item.Start:Lerp(finish, d / rideLen) + Vector3.new(0, half + bump, 0)
			p.Size = item.Size * Vector3.new(1 + 0.08 * landing, 1 - 0.18 * landing, 1 + 0.08 * landing)
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, item.Yaw + math.sin(d * 1.7) * 0.03, math.sin(d * 2.3) * 0.02)
		else
			-- swallowed by the slot: only the part still outside the slot's face exists, so nothing is ever seen inside;
			-- it keeps the belt speed, heats up as it goes in
			local d = (t - DROP_TIME - rideTime) * item.Speed
			local outside = item.Size.X - d
			if not item.Burst then
				item.Burst = true
				burst(line, item.Kind)
				local f = item.Q
				if f then
					f.Riding -= 1
					feedChanged(f)
				end
			end
			if outside <= 0.02 then
				line.Riding -= 1
				release(item)
				table.remove(items, i)
			else
				local u = d / item.Size.X
				p.Size = Vector3.new(outside, item.Size.Y * (1 - 0.08 * u), item.Size.Z * (1 - 0.08 * u))
				p.Color = item.Color:Lerp(HEAT, math.min(1, u * 1.4))
				p.CFrame = CFrame.new(plane + line.Side * outside / 2, item.Start.Y + half, item.Start.Z)
			end
		end
	end
	-- rollers spin while something rides their belt (eased in and out), at the feed's belt speed; top surface moves
	-- toward the machine
	for machine, lines in lineCache do
		local f = feeds[machine]
		local speed = if f then f.Speed else BELT_SPEED
		for _, line in lines do
			local target = if line.Riding > 0 then speed / ROLLER_RADIUS else 0
			line.Spin += (target - line.Spin) * math.min(1, dt * 6)
			if math.abs(line.Spin) > 0.01 then
				line.Angle = (line.Angle - line.Side * line.Spin * dt) % (2 * math.pi)
				for j, r in line.Rollers do
					r.CFrame = line.RollerBase[j] * CFrame.Angles(line.Angle, 0, 0)
				end
			end
		end
	end
end)

-- The count above each burn machine (Body/Load, user 2026-11-14): the items not burned yet, i.e. the server's ItemsLeft,
-- plus the own deposit it has not got yet. Hidden at 0 and while the main menu is open; a small pop on every change.
local function watchMachine(machine: Instance)
	if not machine:IsA("Model") then
		return
	end
	local model = machine :: Model
	local f = feedFor(model)
	local body = model:WaitForChild("Body", 10)
	local load = body and body:WaitForChild("Load", 10)
	if not load or not load:IsA("BillboardGui") then
		return
	end
	local stage = load:WaitForChild("Stage")
	local count = stage:WaitForChild("Count") :: TextLabel
	local pop = stage:WaitForChild("Pop") :: UIScale
	local shown = -1
	local function refresh()
		local server = model:GetAttribute("ItemsLeft")
		local n = (if typeof(server) == "number" then server else 0) + f.PredItems
		load.Enabled = n > 0 and player:GetAttribute("InMenu") ~= true
		if n ~= shown then
			shown = n
			count.Text = tostring(n)
			pop.Scale = 1.14
			TweenService:Create(pop, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end
	f.OnChange = refresh
	model:GetAttributeChangedSignal("ItemsLeft"):Connect(refresh)
	player:GetAttributeChangedSignal("InMenu"):Connect(refresh)
	model:GetAttributeChangedSignal("Burning"):Connect(function()
		if model:GetAttribute("Burning") ~= true then
			noPredict[model] = nil -- burned everything: room again, the own deposit is predicted again
		end
	end)
	refresh()
end

-- Belts and slots fit the machine this client shows (user 2026-11-14). B's BurnMachineAnimator publishes how far the
-- shown machine's sides are from its axis on world -X / +X: FeedXMinus / FeedXPlus at belt height (where the intake slot
-- goes) and FeedClearMinus / FeedClearPlus from the floor up to the belt (a wider base); all nil for v1. An evolved
-- machine gets belts that stop SLOT_GAP short of its intake slot (and BASE_GAP short of a wider base), the slot on its
-- side, and the rollers spread evenly from the new inner end to the map's outer roller. v1 gets the map's own layout,
-- with the slots riding on its body (glue). Everything starts from the map's rest values (restOf), and pieces that stream
-- in late are fitted as they come (fix 2026-11-14). Client only.
local SIDE_ATTR = { [-1] = "FeedXMinus", [1] = "FeedXPlus" }
local CLEAR_ATTR = { [-1] = "FeedClearMinus", [1] = "FeedClearPlus" }
local FEED_PIECES = { Roller = true, FeedMouth = true, SlotFrame = true, ConveyorBody = true, ConveyorRail = true }
local glueRef: { [Model]: BasePart } = {}
local followersOf: { [Model]: { BasePart } } = {}
local conveyorBoxes: { [Model]: { { Min: Vector3, Max: Vector3 } } } = {}
local watched: { [Model]: boolean } = {}
local fitPending: { [Model]: boolean } = {}

-- the intake slot pieces of a machine (attribute FollowMachine), rest noted before anything moves them
local function followersFor(machine: Model): { BasePart }
	local list = followersOf[machine]
	if list then
		return list
	end
	local found: { BasePart } = {}
	local folder = folderFor(machine)
	if folder then
		for _, d in folder:GetChildren() do
			if d:IsA("BasePart") and d:GetAttribute("FollowMachine") == machine.Name then
				restOf(d)
				table.insert(found, d)
			end
		end
	end
	followersOf[machine] = found
	return found
end

-- the map's conveyor boxes (rest), up to the roller tops: B's v1 FX parts inside them are hidden
local function boxesFor(machine: Model): { { Min: Vector3, Max: Vector3 } }
	local list = conveyorBoxes[machine]
	if list then
		return list
	end
	local found = {}
	local folder = folderFor(machine)
	if folder then
		for _, d in folder:GetChildren() do
			if d:IsA("BasePart") and d.Name == "ConveyorBody" then
				local rest = restOf(d)
				local h = rest.Size / 2
				table.insert(found, { Min = rest.CF.Position - h, Max = rest.CF.Position + h + Vector3.new(0, 0.7, 0) })
			end
		end
	end
	conveyorBoxes[machine] = found
	return found
end

-- v1: the intake slots ride on its body (B moves its parts with BulkMoveTo + FireCFrameChanged, so this runs in the same
-- frame, after B's pose)
local function glue(machine: Model)
	local ref = glueRef[machine]
	if not ref or typeof(machine:GetAttribute("FeedXPlus")) == "number" then
		return -- no v1 body yet, or an evolved machine is shown: its side holds the slots (fit)
	end
	local refCF, refSize = ref.CFrame, ref.Size
	for _, f in followersFor(machine) do
		local rel = f:GetAttribute("FollowCF")
		local restSize = f:GetAttribute("FollowRefSize")
		if typeof(rel) == "CFrame" and typeof(restSize) == "Vector3" then
			local k = refSize / restSize
			f.CFrame = refCF * CFrame.new(rel.Position * k) * rel.Rotation
		end
	end
end

local function fit(machine: Model)
	local folder = folderFor(machine)
	local body = machine.PrimaryPart
	if not (folder and body) then
		return
	end
	local axisX = body.Position.X
	local lines = linesFor(machine) or {}
	local mouthCF: { [number]: CFrame } = {}
	local restMouth: { [number]: CFrame } = {}
	for _, side in { -1, 1 } do
		local hw = machine:GetAttribute(SIDE_ATTR[side])
		local clear = machine:GetAttribute(CLEAR_ATTR[side])
		local evolved = typeof(hw) == "number"
		local inner = if evolved
			then math.max((hw :: number) + SLOT_OUT + SLOT_GAP, (if typeof(clear) == "number" then clear else 0) + BASE_GAP)
			else 0
		for _, d in folder:GetChildren() do
			if d:IsA("BasePart") then
				local isBelt = d.Name == "ConveyorBody" or d.Name == "ConveyorRail"
				local isMouth = d.Name == "FeedMouth" and d:GetAttribute("FollowMachine") == machine.Name
				if isBelt or isMouth then
					local rest = restOf(d)
					if (if rest.CF.Position.X > axisX then 1 else -1) == side then
						if isMouth then
							restMouth[side] = rest.CF
							if evolved then
								local x = (hw :: number) + SLOT_OUT - rest.Size.X / 2
								mouthCF[side] = CFrame.new(axisX + side * x, rest.CF.Position.Y, rest.CF.Position.Z) * rest.CF.Rotation
							end
						elseif evolved then
							local outer = math.abs(rest.CF.Position.X - axisX) + rest.Size.X / 2
							local len = math.max(0.5, outer - inner)
							d.Size = Vector3.new(len, rest.Size.Y, rest.Size.Z)
							d.CFrame = CFrame.new(axisX + side * (outer - len / 2), rest.CF.Position.Y, rest.CF.Position.Z) * rest.CF.Rotation
						else
							d.Size = rest.Size
							d.CFrame = rest.CF
						end
					end
				end
			end
		end
		for _, line in lines do
			if line.Side == side then
				local count, first, pitch = #line.Rollers, 0, 0
				if evolved then
					first = math.abs(line.RestBase[1].Position.X - axisX)
					local span = math.max(0, first - (inner + 0.4))
					count = math.clamp(math.floor(span / ROLLER_PITCH + 0.5) + 1, 2, #line.Rollers)
					pitch = span / (count - 1)
				end
				for i, r in line.Rollers do
					local rest = line.RestBase[i]
					line.RollerBase[i] = if evolved and i <= count
						then CFrame.new(axisX + side * (first - (i - 1) * pitch), rest.Position.Y, rest.Position.Z) * rest.Rotation
						else rest
					r.LocalTransparencyModifier = if evolved and i > count then 1 else 0
					r.CFrame = line.RollerBase[i] * CFrame.Angles(line.Angle, 0, 0)
				end
			end
		end
	end
	if next(mouthCF) == nil then
		glue(machine) -- v1
		return
	end
	for _, f in followersFor(machine) do
		local rest = restOf(f)
		local side = if rest.CF.Position.X > axisX then 1 else -1
		local newMouth, m0 = mouthCF[side], restMouth[side]
		if newMouth and m0 then
			f.CFrame = newMouth * m0:ToObjectSpace(rest.CF)
		end
	end
end

local function refit(machine: Model)
	if fitPending[machine] then
		return
	end
	fitPending[machine] = true
	task.defer(function()
		fitPending[machine] = nil
		if machine.Parent then
			fit(machine)
		end
	end)
end

-- pieces streaming in or out: note where the map puts a new one, rebuild the lines and lists, fit again
local function feedPieceChanged(d: Instance, added: boolean)
	if not (d:IsA("BasePart") and FEED_PIECES[d.Name]) then
		return
	end
	if added then
		restOf(d)
	end
	for machine in watched do
		dropLines(machine)
		followersOf[machine] = nil
		conveyorBoxes[machine] = nil
		refit(machine)
	end
end
casino.DescendantAdded:Connect(function(d)
	feedPieceChanged(d, true)
end)
casino.DescendantRemoving:Connect(function(d)
	feedPieceChanged(d, false)
end)

local function followMachine(machine: Instance)
	if not machine:IsA("Model") then
		return
	end
	local model = machine :: Model
	watched[model] = true
	local visual = model:WaitForChild("Visual", 10)
	if not visual then
		return
	end
	-- the map may still be streaming in: look for the feed area for a while
	for _ = 1, 40 do
		if folderFor(model) then
			break
		end
		task.wait(0.5)
	end
	local folder = folderFor(model)
	if folder then
		for _, d in folder:GetChildren() do
			if d:IsA("BasePart") and FEED_PIECES[d.Name] then
				restOf(d) -- before anything here moves them
			end
		end
	end
	-- v1's body part the slots follow (their FollowRef, Body_gold)
	local refName = "Body_gold"
	for _, f in followersFor(model) do
		local n = f:GetAttribute("FollowRef")
		if typeof(n) == "string" then
			refName = n
			break
		end
	end
	local ref = visual:FindFirstChild(refName, true)
	if ref and ref:IsA("BasePart") then
		glueRef[model] = ref
		ref:GetPropertyChangedSignal("CFrame"):Connect(function()
			glue(model)
		end)
	end
	model:GetAttributeChangedSignal("FeedXPlus"):Connect(function()
		refit(model)
	end)
	model:GetAttributeChangedSignal("FeedXMinus"):Connect(function()
		refit(model)
	end)
	fit(model)
	-- B's FX: the FX_Note banknotes are hidden (the conveyor feed replaces them); any other FX part only while it is inside
	-- a conveyor
	local fx = visual:FindFirstChild("FX")
	if fx then
		for _, d in fx:GetDescendants() do
			if d:IsA("BasePart") then
				if d.Name:find("^FX_Note") then
					d.LocalTransparencyModifier = 1
				else
					local part = d
					part:GetPropertyChangedSignal("CFrame"):Connect(function()
						local p = part.Position
						local inside = false
						for _, c in boxesFor(model) do
							if p.X > c.Min.X and p.X < c.Max.X and p.Y > c.Min.Y and p.Y < c.Max.Y and p.Z > c.Min.Z and p.Z < c.Max.Z then
								inside = true
								break
							end
						end
						part.LocalTransparencyModifier = if inside then 1 else 0
					end)
				end
			end
		end
	end
end

local machinesFolder = casino:WaitForChild("BurnMachines")
for _, m in machinesFolder:GetChildren() do
	task.spawn(watchMachine, m)
	task.spawn(followMachine, m)
end
machinesFolder.ChildAdded:Connect(function(m)
	task.spawn(watchMachine, m)
	task.spawn(followMachine, m)
end)
