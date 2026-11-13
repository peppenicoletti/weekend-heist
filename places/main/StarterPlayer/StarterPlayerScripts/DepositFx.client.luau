--!strict
-- DepositFx (Agent A, 2026-11-12): the conveyor feed of an auto-deposit.
-- The server moves the money (Main auto-deposit on the Money Burn dais) and fires Remotes/DepositFx(player, machine,
-- kinds). Every client queues the items and feeds them in pairs, one on each belt: each one drops onto the belt, rides
-- the spinning rollers and slides through a glowing slot into the burn machine itself, with a burst of flame, sparks and
-- smoke and a furnace whoosh (Assets/Sounds/FurnaceFeed). Purely visual; at most 4 items per second, and never ahead of
-- the furnace (see spawnFromQueues).
-- Instant feel (user 2026-11-12): the local player's own feed starts the moment they step on the pad, from the bag counts
-- the server publishes (BagCash/BagGold/BagDiamond); the server's DepositFx for that same deposit is then skipped.
-- Map pieces (Workspace/Casino/Map/MoneyBurn): the feed pad (part with attribute FeedMachine = machine name), Roller parts
-- (attributes Side = -1/1, Index) and FeedMouth parts (attribute Side) with FxPoint/Flames|Sparks|Smoke and a Pulse light.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local assets = ReplicatedStorage:WaitForChild("Assets")
local sounds = assets:WaitForChild("Sounds")
local depositFx = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DepositFx") :: RemoteEvent
local casino = workspace:WaitForChild("Casino")

local TEMPLATES: { [string]: BasePart } = {
	Cash = assets:WaitForChild("MoneyBundle") :: BasePart,
	Gold = assets:WaitForChild("GoldBar") :: BasePart,
	Diamond = assets:WaitForChild("Diamond") :: BasePart,
}
local PAIR_SPACING = 0.5 -- seconds between pairs: both belts feed at the same time (user 2026-11-12), 4 items/s in all
local SOUND_MERGE = 0.1 -- two items entering together (one per side) make one furnace sound
local BELT_SPEED = 5 -- studs per second (was 9)
local DROP_TIME = 0.22 -- falling onto the belt
local ENTER_TIME = 0.2 -- sliding through the slot into the machine
local ROLLER_RADIUS = 0.35
local ROLLER_PITCH = 1.07 -- distance between rollers (bump rhythm)
local HEAT = Color3.fromRGB(255, 150, 70)
local LEAD = 2 -- items that may ride ahead of the furnace, so a deposit starts the moment it is made

type Line = {
	Side: number,
	Rollers: { BasePart },
	RollerBase: { CFrame },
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
-- Per machine feed queue (user 2026-11-12): deposited items wait here and go onto the belts at the belts' own pace
-- (one pair every PAIR_SPACING, i.e. only when the previous pair has moved on far enough), so deposits never overlap and
-- nothing is capped. The counter above the machine is Queued + Riding: the items that still have to enter the furnace.
type Queue = { Machine: Model, Kinds: { string }, Riding: number, NextSpawn: number, Streaming: boolean, OnChange: (() -> ())? }
type Item = { Part: BasePart, Kind: string, Line: Line, T: number, Size: Vector3, Color: Color3, Yaw: number, Done: boolean, Burst: boolean, Q: Queue? }

local lineCache: { [Model]: { Line } } = {}
local items: { Item } = {}
local pool: { [string]: { BasePart } } = { Cash = {}, Gold = {}, Diamond = {} }
local fxFolder = Instance.new("Folder")
fxFolder.Name = "DepositFx"
fxFolder.Parent = workspace

local function reduced(): boolean
	return player:GetAttribute("ReduceEffects") == true
end

local function linesFor(machine: Model): { Line }?
	local cached = lineCache[machine]
	if cached then
		return cached
	end
	local pad: BasePart? = nil
	for _, d in casino:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("FeedMachine") == machine.Name then
			pad = d
			break
		end
	end
	if not pad or not pad.Parent then
		return nil
	end
	local lines: { Line } = {}
	for _, side in { -1, 1 } do
		local rollers: { BasePart } = {}
		local mouth: BasePart? = nil
		for _, c in pad.Parent:GetChildren() do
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
				return math.abs(a.Position.X) > math.abs(b.Position.X) -- outer end first
			end)
			local outer, inner = rollers[1], rollers[#rollers]
			local top = outer.Position.Y + ROLLER_RADIUS
			local base = {}
			for i, r in rollers do
				base[i] = r.CFrame
			end
			local voices = {}
			for i = 1, 4 do
				local v = (sounds:WaitForChild("FurnaceFeed") :: Sound):Clone()
				v.Name = "FeedVoice" .. i
				v.RollOffMode = Enum.RollOffMode.InverseTapered
				v.RollOffMinDistance = 10
				v.RollOffMaxDistance = 80
				v.Parent = mouth
				table.insert(voices, v)
			end
			table.insert(lines, {
				Side = side,
				Rollers = rollers,
				RollerBase = base,
				Mouth = mouth,
				Start = Vector3.new(outer.Position.X + side * 0.4, top, mouth.Position.Z),
				Finish = Vector3.new(mouth.Position.X + side * 0.45, top, mouth.Position.Z),
				Into = Vector3.new(side * 0.35, top, mouth.Position.Z),
				Riding = 0,
				Spin = 0,
				Angle = 0,
				Voices = voices,
				VoiceCursor = 0,
			})
		end
	end
	if #lines == 0 then
		return nil
	end
	lineCache[machine] = lines
	return lines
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

local function playFeed(line: Line, kind: string)
	line.VoiceCursor += 1
	local voice = line.Voices[(line.VoiceCursor - 1) % #line.Voices + 1]
	local previous = line.Voices[(line.VoiceCursor - 2) % #line.Voices + 1]
	if previous ~= voice and previous.IsPlaying then
		TweenService:Create(previous, TweenInfo.new(0.08), { Volume = 0 }):Play() -- short choke: crisp, not muddy
	end
	local pitch = if kind == "Gold" then 0.88 elseif kind == "Diamond" then 1.18 else 1
	voice.PlaybackSpeed = pitch * (0.94 + math.random() * 0.14)
	voice.Volume = (sounds.FurnaceFeed :: Sound).Volume * (0.85 + math.random() * 0.3)
	voice.TimePosition = 0
	voice:Play()
	task.delay(0.42, function()
		if voice.IsPlaying then
			TweenService:Create(voice, TweenInfo.new(0.18), { Volume = 0 }):Play()
		end
	end)
end

local lastFeedSound = -math.huge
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
	if now - lastFeedSound >= SOUND_MERGE then
		lastFeedSound = now
		playFeed(line, kind)
	end
end

local queues: { [Model]: Queue } = {}
local function queueFor(machine: Model): Queue
	local q = queues[machine]
	if not q then
		q = { Machine = machine, Kinds = {}, Riding = 0, NextSpawn = 0, Streaming = false, OnChange = nil }
		queues[machine] = q
	end
	return q
end
local function queuedCount(q: Queue): number
	return #q.Kinds + q.Riding
end
local function countChanged(q: Queue)
	-- (Agent B, 2026-11-13, record B-2026-11-13-burn-machine-evo-fixes) client-only attribute: items that still have to
	-- enter this furnace, so B's BurnMachineAnimator keeps the evolved machines burning until the last one is in
	q.Machine:SetAttribute("FeedLeft", queuedCount(q))
	if q.OnChange then
		q.OnChange()
	end
end
local function countKinds(kinds: { string }): { [string]: number }
	local counts = { Cash = 0, Gold = 0, Diamond = 0 }
	for _, kind in kinds do
		local k = if kind == "Gold" or kind == "Diamond" then kind else "Cash"
		counts[k] += 1
	end
	return counts
end
-- takes up to n items of one kind back out of the queue (newest first; items already on a belt stay)
local function unqueue(q: Queue, kind: string, n: number)
	for i = #q.Kinds, 1, -1 do
		if n <= 0 then
			break
		end
		if q.Kinds[i] == kind then
			table.remove(q.Kinds, i)
			n -= 1
		end
	end
end

local function feed(machine: Model, kinds: { string })
	if not linesFor(machine) then
		return
	end
	local q = queueFor(machine)
	for _, kind in kinds do
		table.insert(q.Kinds, if kind == "Gold" or kind == "Diamond" then kind else "Cash")
	end
	countChanged(q)
end

-- takes the next pair from each queue whenever the belts have room for it and the furnace is ready for it.
-- The furnace sets the pace too (user 2026-11-13: the items must keep going in for as long as the machine burns). The
-- server's ItemsLeft is how many items are still to burn in the machine, in proportion to the money left. A pair goes
-- onto the belts only once the furnace has burned enough for it (LEAD items may ride ahead), so a slow burn (gold bars
-- and diamonds are worth more money per item) feeds slower instead of emptying the belts while the machine still burns.
-- A fast burn changes nothing: the belts keep their speed and beat, and every item still rides in (user 2026-11-12).
local function spawnFromQueues(now: number)
	for machine, q in queues do
		if #q.Kinds > 0 and now >= q.NextSpawn then
			local lines = linesFor(machine)
			local left = machine:GetAttribute("ItemsLeft")
			local want = if lines then math.min(#lines, #q.Kinds) else 0
			-- items on the belts the furnace has not burned yet = left - #q.Kinds; a pair joins them while that stays <= LEAD
			local allowed = if typeof(left) == "number" then #q.Kinds - (left - LEAD) else want
			if lines and allowed < want then
				q.Streaming = false -- waiting for the furnace: the pair it lets go starts fresh on the beat
			elseif lines then
				-- in a running stream the pairs keep an exact beat: a pair that comes a frame late starts that much further
				-- along, so the gaps on the belts stay even at any frame rate
				local late = if q.Streaming then math.min(now - q.NextSpawn, 0.1) else 0
				for _, line in lines do
					-- (a dense list, so # stays exact: one shift per item, at most 4 per second)
					local k = table.remove(q.Kinds, 1)
					if not k then
						break
					end
					local part = takePart(k)
					local item: Item = { Part = part, Kind = k, Line = line, T = 0, Size = TEMPLATES[k].Size, Color = TEMPLATES[k].Color, Yaw = (math.random() - 0.5) * 0.12, Done = false, Burst = false, Q = q }
					item.T = late
					part.Size = item.Size * 0.7
					part.CFrame = CFrame.new(line.Start + Vector3.new(0, 2.6, 0))
					part.Parent = fxFolder
					line.Riding += 1
					q.Riding += 1
					table.insert(items, item)
				end
				q.NextSpawn = now - late + PAIR_SPACING
				q.Streaming = #q.Kinds > 0
			end
		end
	end
end

-- local prediction: the own deposit starts the instant the character is over a feed pad
-- the map may still be arriving when this script starts: the pads are (re)collected lazily
local feedPads: { BasePart } = {}
local padsScannedAt = -math.huge
local function scanPads()
	local now = os.clock()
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
local localFeed: { Machine: Model, Counts: { [string]: number } }? = nil -- what the prediction queued
-- A machine that took only part of a bag, or refused one, is (nearly) full: the server then trickles the bag in as it
-- burns, and each DepositFx says exactly what went in. No prediction there until it has burned everything (Burning
-- false), so the counter never shows items that are not going in.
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
local function bagKinds(): { string }
	local kinds = {}
	for _, pair in { { "Cash", "BagCash" }, { "Gold", "BagGold" }, { "Diamond", "BagDiamond" } } do
		local n = player:GetAttribute(pair[2])
		for _ = 1, (if typeof(n) == "number" then n else 0) do
			table.insert(kinds, pair[1])
		end
	end
	for i = #kinds, 2, -1 do
		local j = math.random(1, i)
		kinds[i], kinds[j] = kinds[j], kinds[i]
	end
	return kinds
end
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	local space = player:GetAttribute("BagSpace")
	if typeof(space) ~= "number" or space <= 0 or now < blockedUntil then
		return
	end
	if localFeedSkip then
		-- waiting for the server: if the bag did not empty in time, it refused (e.g. machine full): back off
		if now - localFeedAt > 3 then
			localFeedSkip = false
			if space >= bagAtFeed then
				blockedUntil = now + 5
				-- refused: what the prediction queued leaves the queue again (the counter must not count it)
				local guess = localFeed
				if guess then
					noPredict[guess.Machine] = true
					local q = queueFor(guess.Machine)
					for kind, n in guess.Counts do
						unqueue(q, kind, n)
					end
					countChanged(q)
				end
			end
			localFeed = nil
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
		local kinds = bagKinds()
		if #kinds > 0 then
			localFeedAt = now
			localFeedSkip = true
			bagAtFeed = space
			localFeed = { Machine = machine, Counts = countKinds(kinds) }
			feed(machine, kinds)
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
-- user 2026-11-13); an array of kind names is still accepted. Each client builds and shuffles its own list.
local function toCounts(kinds: { [any]: any }): { [string]: number }
	if kinds[1] ~= nil then
		return countKinds(kinds :: any)
	end
	local counts = { Cash = 0, Gold = 0, Diamond = 0 }
	for kind, n in kinds do
		if (kind == "Cash" or kind == "Gold" or kind == "Diamond") and typeof(n) == "number" and n == n then
			counts[kind] = math.clamp(math.floor(n), 0, 1000000)
		end
	end
	return counts
end
local function shuffled(counts: { [string]: number }): { string }
	local list = {}
	for _, kind in { "Cash", "Gold", "Diamond" } do
		for _ = 1, counts[kind] or 0 do
			table.insert(list, kind)
		end
	end
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

depositFx.OnClientEvent:Connect(function(who: Player, machine: Model, kinds: { [any]: any })
	if typeof(machine) ~= "Instance" or not machine:IsA("Model") or typeof(kinds) ~= "table" then
		return
	end
	local got = toCounts(kinds)
	if who == player and localFeedSkip then
		localFeedSkip = false -- already shown by the prediction
		-- the server may have taken less (machine nearly full) or more (the bag changed meanwhile): the queue, and so
		-- the counter, follow what it really took
		local guess = localFeed
		localFeed = nil
		if guess and guess.Machine == machine then
			local q = queueFor(machine)
			for kind, n in guess.Counts do
				if n > got[kind] then
					unqueue(q, kind, n - got[kind])
					noPredict[machine] = true -- it took only part of the bag
				end
			end
			-- items it took beyond the guess join the queue, mixed
			local extra = { Cash = 0, Gold = 0, Diamond = 0 }
			for kind, n in got do
				extra[kind] = math.max(0, n - (guess.Counts[kind] or 0))
			end
			for _, kind in shuffled(extra) do
				table.insert(q.Kinds, kind)
			end
			countChanged(q)
		end
		return
	end
	feed(machine, shuffled(got))
end)

local function easeInQuad(u: number): number
	return u * u
end
local function easeOutBack(u: number): number
	local c1, c3 = 1.4, 2.4
	return 1 + c3 * (u - 1) ^ 3 + c1 * (u - 1) ^ 2
end

RunService.RenderStepped:Connect(function(dt)
	spawnFromQueues(os.clock())
	-- items
	for i = #items, 1, -1 do
		local item = items[i]
		local line = item.Line
		item.T += dt
		local half = item.Size.Y / 2
		-- the slot's outer face is where the item disappears: it rides until its front touches it, then is swallowed
		local plane = line.Mouth.Position.X + line.Side * line.Mouth.Size.X / 2
		local halfLen = item.Size.X / 2
		local finish = Vector3.new(plane + line.Side * halfLen, line.Start.Y, line.Start.Z)
		local rideLen = (finish - line.Start).Magnitude
		local rideTime = rideLen / BELT_SPEED
		local t = item.T
		local p = item.Part
		if t < DROP_TIME then
			-- falls onto the outer end of the belt, growing to full size
			local u = t / DROP_TIME
			local pos = (line.Start + Vector3.new(0, 2.6, 0)):Lerp(line.Start, easeInQuad(u)) + Vector3.new(0, half, 0)
			p.Size = item.Size * (0.7 + 0.3 * math.min(1, u * 1.6))
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, item.Yaw, (1 - u) * 0.35 * line.Side)
		elseif t < DROP_TIME + rideTime then
			-- rides the rollers: tiny bump over every roller, a hint of wobble
			local d = (t - DROP_TIME) * BELT_SPEED
			local landing = math.max(0, 1 - (t - DROP_TIME) / 0.12) -- squash right after landing
			local bump = 0.045 * math.abs(math.sin(math.pi * d / ROLLER_PITCH))
			local pos = line.Start:Lerp(finish, d / rideLen) + Vector3.new(0, half + bump, 0)
			p.Size = item.Size * Vector3.new(1 + 0.08 * landing, 1 - 0.18 * landing, 1 + 0.08 * landing)
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, item.Yaw + math.sin(d * 1.7) * 0.03, math.sin(d * 2.3) * 0.02)
		else
			-- swallowed by the slot: only the part still outside the slot's face exists, so nothing is ever seen inside;
			-- it keeps the belt speed, heats up as it goes in
			local d = (t - DROP_TIME - rideTime) * BELT_SPEED
			local outside = item.Size.X - d
			if not item.Burst then
				item.Burst = true
				burst(line, item.Kind)
				local q = item.Q
				if q then
					q.Riding -= 1
					countChanged(q)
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
				p.CFrame = CFrame.new(plane + line.Side * outside / 2, line.Start.Y + half, line.Start.Z)
			end
		end
	end
	-- rollers spin while something rides their belt (eased in and out); top surface moves toward the machine
	for _, lines in lineCache do
		for _, line in lines do
			local target = if line.Riding > 0 then BELT_SPEED / ROLLER_RADIUS else 0
			line.Spin += (target - line.Spin) * math.min(1, dt * 6)
			if math.abs(line.Spin) > 0.01 then
				line.Angle = (line.Angle - line.Side * line.Spin * dt) % (2 * math.pi)
				for i, r in line.Rollers do
					r.CFrame = line.RollerBase[i] * CFrame.Angles(line.Angle, 0, 0)
				end
			end
		end
	end
end)

-- Items still to go into each burn machine (its feed queue + the items on its belts), shown above it on Body/Load
-- (user 2026-11-12): one less every time a banknote enters the furnace, gone with the last one. Hidden at 0 and while
-- the main menu is open; a small pop on every change. (The server's ItemsLeft attribute is no longer shown.)
local function watchMachine(machine: Instance)
	if not machine:IsA("Model") then
		return
	end
	local body = machine:WaitForChild("Body", 10)
	local load = body and body:WaitForChild("Load", 10)
	if not load or not load:IsA("BillboardGui") then
		return
	end
	local stage = load:WaitForChild("Stage")
	local count = stage:WaitForChild("Count") :: TextLabel
	local pop = stage:WaitForChild("Pop") :: UIScale
	local shown = -1
	local q = queueFor(machine)
	local function refresh()
		local n = queuedCount(q)
		load.Enabled = n > 0 and player:GetAttribute("InMenu") ~= true
		if n ~= shown then
			shown = n
			count.Text = tostring(n)
			pop.Scale = 1.14
			TweenService:Create(pop, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end
	q.OnChange = refresh
	player:GetAttributeChangedSignal("InMenu"):Connect(refresh)
	machine:GetAttributeChangedSignal("Burning"):Connect(function()
		if machine:GetAttribute("Burning") ~= true then
			noPredict[machine] = nil -- burned everything: room again, the own deposit is predicted again
		end
	end)
	refresh()
end
-- B's burn machine animates its whole body while burning (BurningLoop pulses it about half a stud) and throws FX parts
-- around its base. Two fixes on this client, without touching B's model or scripts (user 2026-11-12, "wrong while burning"):
--  * the intake slots (parts with attribute FollowMachine) ride on the body: they follow B's Body_gold every time B moves it
--    (B moves its parts with BulkMoveTo + FireCFrameChanged, so this runs in the same frame, after B's pose);
--  * B's FX_Note banknotes (notes flying in from the sides) are hidden, the conveyor feed replaces them, and any other
--    B FX part (Complete rings, Jackpot aura and bursts) is hidden only while it is inside a conveyor.
local function followMachine(machine: Instance)
	if not machine:IsA("Model") then
		return
	end
	local visual = machine:WaitForChild("Visual", 10)
	if not visual then
		return
	end
	-- slots (the map may still be streaming in: look again for a while)
	local followers: { BasePart } = {}
	local conveyorParts: { BasePart } = {}
	for _ = 1, 40 do
		table.clear(followers)
		table.clear(conveyorParts)
		for _, d in casino:GetDescendants() do
			if d:IsA("BasePart") then
				if d:GetAttribute("FollowMachine") == machine.Name then
					table.insert(followers, d)
				elseif d.Name == "ConveyorBody" then
					table.insert(conveyorParts, d)
				end
			end
		end
		if #followers > 0 and #conveyorParts > 0 then
			break
		end
		task.wait(0.5)
	end
	if #followers > 0 then
		local refName = followers[1]:GetAttribute("FollowRef")
		local ref = if typeof(refName) == "string" then visual:FindFirstChild(refName, true) else nil
		if ref and ref:IsA("BasePart") then
			local function glue()
				local refCF, refSize = ref.CFrame, ref.Size
				for _, f in followers do
					local rel = f:GetAttribute("FollowCF")
					local restSize = f:GetAttribute("FollowRefSize")
					if typeof(rel) == "CFrame" and typeof(restSize) == "Vector3" then
						local k = refSize / restSize
						f.CFrame = refCF * CFrame.new(rel.Position * k) * rel.Rotation
					end
				end
			end
			ref:GetPropertyChangedSignal("CFrame"):Connect(glue)
			glue()
		end
	end
	-- B's FX vs the conveyors
	local conveyors: { { Min: Vector3, Max: Vector3 } } = {}
	for _, d in conveyorParts do
		local h = d.Size / 2
		-- the volume reaches up to the roller tops
		table.insert(conveyors, { Min = d.Position - h, Max = d.Position + h + Vector3.new(0, 0.7, 0) })
	end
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
						for _, c in conveyors do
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
