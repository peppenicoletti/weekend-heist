--!strict
-- AvalancheService (Agent A, 2026-12-22, record A-2026-12-22-gameplay-feel-build; user: "parti pure le 3", idea 1 of the note
-- "Weekend Heist - Gameplay Feel Study 2026-12"): avalanches the players cause. PROTOTYPE, off unless
-- FeelFlags.Avalanches (public: off; Studio: ReplicatedStorage attribute DevAvalanches = true, set before Play).
--   * (2026-12-24, user: "si capirebbe molto meglio dai piedi della pila, che e anche piu realistico"; drawing approved) only
--     at the FOOT of the mountain: a player who stands on the floor and digs into its base takes the support away from the
--     slope above. A patch of bills up to some 12 studs up the slope gets loose; every take at the base loosens it more (the
--     attribute Dug, 0..1; Stage 1 and 2 on the way, 3 just before it goes); then it comes down the slope and lies as a heap
--     a few steps in front of that player, who takes it in a few big gulps by standing near it.
--   * (2026-12-24, user: "la crepa ... veramente fuoriluogo") no patch is drawn any more: the bills themselves show it.
--   * Never during the tutorial, never from up on the pile. A player who goes on digging elsewhere at the foot gets the patch
--     above that spot instead.
--   * The patch sinks with the surface; when a wide tool has dug a hole under it, the rim above gives way.
--   * The size follows the player's own pace: a patch asks for DIG_S seconds of digging near it and lets go of FALL_S seconds
--     of it (now and then BIG_S), so it is as big a moment with the Hand as with the last tool.
--   * (2026-12-24, user: "Si, falla cosi") it comes after so many seconds of digging, not by the clock. With its player near,
--     the bills fly straight into their bag on the way down, as far as there is room; the rest lies on the floor.
--   * Only items the player's tool lifts fall. Their money never leaves the vault's count until someone takes it
--     (VaultSystem.Loosen / TakeFloor), so a heap left behind loses nothing.
--   * State for the clients (StarterPlayerScripts/AvalancheView): one Configuration per patch or heap in
--     ReplicatedStorage/WH_Avalanches (a late joiner sees them too); RemoteEvent WH_AvalancheFall carries the falling items.
-- Studio: setting the ReplicatedStorage attribute DevAvalancheNow = true opens a patch for every digging player at once.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FeelFlags = require(Shared:WaitForChild("FeelFlags")) :: any
if FeelFlags.Avalanches ~= true then
	return
end

local Systems = ServerScriptService:WaitForChild("Systems")
local VaultSystem = require(Systems:WaitForChild("VaultSystem")) :: any
local LoopState = require(Systems:WaitForChild("LoopState")) :: any
local LifeSystem = require(Systems:WaitForChild("LifeSystem")) :: any
local PickupFx = require(Systems:WaitForChild("PickupFx")) :: any

local FIRST = 12 -- seconds of digging before a player's first patch
local EVERY = { 11, 15 } -- seconds of digging between a player's avalanche and their next patch (was the clock: 45-75 s)
local DIG_S = 4 -- seconds of digging a patch asks for
local FALL_S, BIG_S = 3.6, 6 -- seconds of digging that fall; the first one and now and then another is a big one
local SMALL = { 2, 4 } -- falls between two big ones
local MIN_FALL, MAX_SMALL, MAX_FALL = 14, 550, 900 -- items
local WAVES = 5 -- what flies into a bag is this many takes
local PATCH_REACH = 10 -- studs around the dig at the foot (seen from above) where digging counts; wide takes reach farther
local TAKE_S = 1.6 -- seconds: the most one take counts for (the slowest tool's pause)
local SUNK = 2.5 -- studs: dug this deep under the patch, the highest rim around the hole falls instead
local FOOT_UP = 2.5 -- studs of pile under the feet at most: a player higher than this is not at the foot
local UPHILL = { 12, 11, 13, 10, 14, 9, 8, 7 } -- studs up the slope from the dig to the patch; the near ones where a step hides the rest
local BEST = 12 -- of them
local TURNS = { 0, 0.35, -0.35 } -- radians off straight up
local ABOVE = 0.5 -- radians above the player's aim: higher than this it leaves the screen while they look at the dig
local CLEAR = 9 -- studs from the player's eyes
local TOO_NEAR = 6 -- studs between the dig and the patch: dug this close, it opens farther up
local PIECE = 3 -- studs below the patch: the middle of what falls
local AWAY = 16 -- studs: digging this far from the dig it opened for closes it (a wide tool's takes jump about)
local PATCH_LIFE = 80 -- seconds: an ignored patch closes, a new one opens elsewhere later
local WARN = 1.1 -- seconds between the last creak and the fall
local ROLL = { 1.3, 2.6 } -- seconds of the fall, a small one and the biggest
local REST = 0.5 -- seconds the heap lies there before it can be taken: long enough to be seen
local LAND = { 6.5, 7.6 } -- studs in front of the player where the heap comes to lie: not into their eyes, and within PICK
local OWNER_S = 5 -- seconds a heap is only for who caused it; then for anyone near (user, 2026-12-24: "Prima chi l'ha causata")
local GULP_GAP = 0.32 -- seconds between two gulps
local GULPS = 6 -- a heap goes in about this many
local PICK = 8 -- studs from a heap's centre
local SHOWN = 110 -- falling items sent to the clients
local LEFT_MIN = 0.06 -- share of the mountain left: below it no new patches (the last bits are found by the guide)
local BATCH = 64 -- items per GrabFx message (ToolSystem's)

local folder = Instance.new("Folder")
folder.Name = "WH_Avalanches"
folder.Parent = ReplicatedStorage
local fall = Instance.new("RemoteEvent")
fall.Name = "WH_AvalancheFall"
fall.Parent = ReplicatedStorage

type Patch = {
	Info: Configuration, Pos: Vector3, Slab: Vector3, Dig: Vector3, Top: number, Dug: number, Last: number, Stage: number, Ends: number,
	Opener: Player, Owner: Player, Falling: boolean, Big: boolean, -- it opened for Opener; it answers to Owner, whoever made it fall
}
type Heap = { Info: Configuration, Pos: Vector3, Items: { [string]: number }, Left: number, Full: number, ReadyAt: number, Owner: Player }
type Pace = {
	Rate: number, Window: number, Since: number, LastTake: number, LastPos: Vector3?, -- about where they aim
	Rest: number, Again: number, -- seconds of digging before the next patch; not looked for a spot before this time
	Kept: number, Small: number, -- seconds dug at a patch left behind; small falls before the next big one
}
local patches: { Patch } = {}
local heaps: { Heap } = {}
local paces: { [Player]: Pace } = {}
local gulped: { [Player]: number } = {}
local rng = Random.new()
local played = 0

local function info(kind: string, pos: Vector3): Configuration
	local c = Instance.new("Configuration")
	c.Name = kind
	c:SetAttribute("Pos", pos)
	return c
end

-- how big a fall feels, 0..1 (AvalancheView has the same line)
local function mightOf(count: number): number
	local m = math.clamp(math.log(math.max(count, 1) / 20) / math.log(45), 0, 1)
	return m - 0.25 * m ^ 3 -- (2026-12-24, user: a little too much with the last tools; the small falls stay the same)
end

local function dropPatch(c: Patch)
	local i = table.find(patches, c)
	if i then
		table.remove(patches, i)
	end
	c.Info:Destroy()
end

local function groundAt(x: number, z: number): number
	local top = VaultSystem.SurfaceAt(x, z)
	return if top then top.Y else VaultSystem.FloorY()
end

-- on the floor, or on no more than a thin layer of the pile
local function atFoot(player: Player): boolean
	local root = LifeSystem.RootOf(player)
	return root ~= nil and groundAt(root.Position.X, root.Position.Z) - VaultSystem.FloorY() <= FOOT_UP
end

-- where the piece comes to lie: in front of the player who dug it loose, on the floor or on the slope below it, at worst at
-- their feet; where they dug when they have left it or are down (not the nearest edge of the pile: in a hollowed-out mountain
-- that can be the far side)
-- (and whether they are near)
local function landing(owner: Player, from: Vector3, dig: Vector3): (Vector3, boolean)
	local root = LifeSystem.RootOf(owner)
	local d = if root then Vector3.new(from.X - root.Position.X, 0, from.Z - root.Position.Z) else Vector3.zero
	if not root or Vector3.new(dig.X - root.Position.X, 0, dig.Z - root.Position.Z).Magnitude > 20 or owner:GetAttribute("Downed") == true then
		local y = groundAt(dig.X, dig.Z)
		return if y <= from.Y - 0.3 then Vector3.new(dig.X, y, dig.Z) else VaultSystem.FootBelow(from), false
	end
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	local dir = if d.Magnitude > 3 then d.Unit elseif look.Magnitude > 0.1 then look.Unit else Vector3.xAxis
	local far = math.clamp(d.Magnitude * 0.65, LAND[1], LAND[2])
	while far >= LAND[1] - 0.01 do
		local p = root.Position + dir * far
		local y = groundAt(p.X, p.Z)
		if y <= from.Y - 0.3 then
			return Vector3.new(p.X, y, p.Z), true
		end
		far -= 0.8
	end
	return Vector3.new(root.Position.X, groundAt(root.Position.X, root.Position.Z), root.Position.Z), true
end

local function addHeap(owner: Player, pos: Vector3, items: { [string]: number }, count: number, readyIn: number)
	local c = info("Heap", pos)
	local parts: { string } = {}
	for kind, n in items do
		if n > 0 then
			table.insert(parts, string.format("%s=%.3f", kind, n / count))
		end
	end
	c:SetAttribute("Mix", table.concat(parts, ";"))
	c:SetAttribute("Full", count)
	c:SetAttribute("Left", count)
	c:SetAttribute("ReadyIn", readyIn)
	c.Parent = folder
	table.insert(heaps, { Info = c, Pos = pos, Items = items, Left = count, Full = count, ReadyAt = os.clock() + readyIn + REST, Owner = owner })
end

local gulping = false -- a heap is being taken: that is no digging, it neither sets the pace nor opens a patch
-- items that go into a bag: the take's own flyers and counters, from around `at`
local function handOver(player: Player, took: { [string]: number }, at: Vector3, radius: number)
	if not player.Parent then
		return
	end
	local cfs: { CFrame }, kinds: { string } = {}, {}
	for kind, count in took do
		for _ = 1, count do
			local a, r = rng:NextNumber(0, 2 * math.pi), radius * math.sqrt(rng:NextNumber())
			table.insert(cfs, CFrame.new(at + Vector3.new(math.cos(a) * r, rng:NextNumber(0.3, 1.8), math.sin(a) * r)) * CFrame.Angles(0, a, 0))
			table.insert(kinds, kind)
		end
	end
	for i = 1, #cfs, BATCH do
		local j = math.min(#cfs, i + BATCH - 1)
		PickupFx.ToGrabber(player, table.move(cfs, i, j, 1, {}), table.move(kinds, i, j, 1, {}))
	end
	PickupFx.ToOthers(player, cfs, kinds)
end

-- the slope gives way
local function letGo(c: Patch)
	local owner = c.Owner
	local pace = paces[owner]
	local opener = paces[c.Opener]
	if opener then
		opener.Rest = rng:NextNumber(EVERY[1], EVERY[2])
		opener.Small = if c.Big then rng:NextInteger(SMALL[1], SMALL[2]) else opener.Small - 1
	end
	if not owner.Parent or not pace then
		dropPatch(c)
		return
	end
	local want = math.clamp(math.floor(pace.Rate * (if c.Big then BIG_S else FALL_S) + 0.5), MIN_FALL, if c.Big then MAX_FALL else MAX_SMALL)
	local from = Vector3.new(c.Slab.X, groundAt(c.Slab.X, c.Slab.Z), c.Slab.Z)
	if c.Top - c.Pos.Y > SUNK then
		from = c.Pos
		for ring = 3, 9, 3 do
			for k = 0, 11 do
				local a = k * math.pi / 6
				local top = VaultSystem.SurfaceAt(c.Pos.X + math.cos(a) * ring, c.Pos.Z + math.sin(a) * ring)
				if top and top.Y > from.Y + 0.5 then
					from = top
				end
			end
		end
	end
	local cfs, kinds = VaultSystem.Loosen(owner, from, want)
	dropPatch(c)
	if #cfs == 0 then
		return
	end
	local items: { [string]: number } = {}
	for _, k in kinds do
		items[k] = (items[k] or 0) + 1
	end
	local foot, near = landing(owner, from, c.Dig)
	local roll = ROLL[1] + (ROLL[2] - ROLL[1]) * mightOf(#cfs)
	-- what flies into the owner's bag: taken at once, so what flies is what they have; it shows as the bills arrive (from the
	-- first one to about the last: AvalancheView's Off and flyTo)
	local air = 0
	if near then
		local first, last = 0.39 * roll + 0.72, 0.69 * roll + 0.85
		local mid, slot = from:Lerp(foot, 0.5) + Vector3.new(0, 1, 0), VaultSystem.PileNear(foot)
		for wave = 1, WAVES do
			gulping = true
			local took: { [string]: number }, n = VaultSystem.TakeFloor(owner, items, math.ceil((#cfs - air) / (WAVES + 1 - wave)), slot)
			gulping = false
			if n <= 0 then
				break
			end
			air += n
			task.delay(first + (last - first) * (wave - 1) / (WAVES - 1), handOver, owner, took, mid, 2.5)
		end
	end
	if air < #cfs then
		addHeap(owner, foot, items, #cfs - air, roll)
	end
	-- an even pick of the falling items
	local shown: { CFrame }, shownKinds: { string } = {}, {}
	local step = math.max(1, #cfs / SHOWN)
	local i = 1
	while i <= #cfs do
		local at = math.floor(i)
		table.insert(shown, cfs[at])
		table.insert(shownKinds, kinds[at])
		i += step
	end
	fall:FireAllClients(from, foot, shown, shownKinds, #cfs, roll, air, owner.UserId)
end

-- straight up the slope at p, seen from above; nil where it is nearly flat (a top, the bare floor)
local function uphill(p: Vector3): Vector3?
	local sum = Vector3.zero
	for k = 0, 7 do
		local a = k * math.pi / 4
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		sum += d * groundAt(p.X + d.X * 4, p.Z + d.Z * 4)
	end
	return if sum.Magnitude > 3 then sum.Unit else nil -- (3: about 10 degrees)
end

local onPile = RaycastParams.new()
onPile.FilterType = Enum.RaycastFilterType.Include
onPile.FilterDescendantsInstances = { VaultSystem.GetMountainFolder() }

-- the spot up the slope from the dig at `from`: about BEST studs, nearer where that is hidden from the player or too high
-- to see while they look at the dig; `own`: the patch that asks for itself
local function patchSpot(from: Vector3, player: Player, own: Patch?): Vector3?
	local root = LifeSystem.RootOf(player)
	local up = uphill(from)
	if not root or not up then
		return nil
	end
	-- up the slope in front of the player's eyes, where it allows that (a wide tool also takes beside and behind them)
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude > 0.1 and look.Unit:Dot(up) > 0.3 then
		up = (up + look.Unit * 1.5).Unit
	end
	local eye = root.Position + Vector3.new(0, 1.5, 0)
	local function rise(p: Vector3): number
		local v = p - eye
		return math.atan2(v.Y, Vector3.new(v.X, 0, v.Z).Magnitude)
	end
	local aim = rise(from)
	local best: Vector3?, score = nil, math.huge
	for _, turn in TURNS do
		local dir = CFrame.Angles(0, turn, 0):VectorToWorldSpace(up)
		for _, far in UPHILL do
			local top = VaultSystem.SurfaceAt(from.X + dir.X * far, from.Z + dir.Z * far)
			-- above the dig, high enough to fall, not at the player's feet
			if not top or top.Y - from.Y < 1.5 or top.Y - VaultSystem.FloorY() < 3 or (top - eye).Magnitude < CLEAR then
				continue
			end
			local over = rise(top + Vector3.new(0, 0.5, 0)) - aim
			local worth = math.abs(far - BEST) * 0.04 + math.max(0, over - ABOVE) + math.abs(turn) * 0.15
			if worth >= score then
				continue
			end
			local clear = true
			for _, c in patches do
				clear = clear and (c == own or (c.Pos - top).Magnitude > 12)
			end
			for _, h in heaps do
				clear = clear and (h.Pos - top).Magnitude > 6
			end
			local see = top + Vector3.new(0, 0.6, 0) - eye
			if clear and not Workspace:Raycast(eye, see * (1 - 0.8 / see.Magnitude), onPile) then
				best, score = top, worth
			end
		end
	end
	return best
end

-- the middle of the piece that falls: just below the patch, on the way to the dig
local function slabOf(top: Vector3, from: Vector3): Vector3
	local flat = Vector3.new(from.X - top.X, 0, from.Z - top.Z)
	local mid = if flat.Magnitude > PIECE then top + flat.Unit * PIECE else top
	return Vector3.new(mid.X, groundAt(mid.X, mid.Z), mid.Z)
end

local function dugAt(player: Player, n: number, pos: Vector3)
	if #patches == 0 or not atFoot(player) then
		return
	end
	for _, c in patches do
		local flat = Vector3.new(c.Dig.X - pos.X, 0, c.Dig.Z - pos.Z).Magnitude
		if flat <= PATCH_REACH + math.min(3, (n * 0.5) ^ (1 / 3)) then
			if c.Falling then
				return
			end
			c.Dig = c.Dig:Lerp(pos, 0.3)
			c.Info:SetAttribute("Dig", c.Dig)
			-- it stays where it opened, unless the player has dug nearly up to it
			if Vector3.new(c.Pos.X - pos.X, 0, c.Pos.Z - pos.Z).Magnitude < TOO_NEAR then
				local top = patchSpot(pos, player, c)
				if top then
					c.Pos, c.Top, c.Slab = top, top.Y, slabOf(top, pos)
					c.Info:SetAttribute("Pos", c.Pos)
					c.Info:SetAttribute("Slab", c.Slab)
				end
			end
			local now = os.clock()
			c.Dug += math.min(now - c.Last, TAKE_S) -- seconds of digging, whatever the tool takes at once
			c.Last = now
			local share = c.Dug / DIG_S
			c.Info:SetAttribute("Dug", math.min(share, 1))
			local stage = if share >= 1 then 3 elseif share >= 0.66 then 2 elseif share >= 0.33 then 1 else 0
			if stage > c.Stage then
				c.Stage = stage
				c.Info:SetAttribute("Stage", stage)
			end
			if stage == 3 then
				c.Falling = true
				c.Owner = player
				task.delay(WARN, letGo, c)
			end
			return
		end
	end
end

VaultSystem.AddCollectHook(function(player: Player, n: number, lastId: number)
	local pos = VaultSystem.SlotPosition(lastId)
	if not pos or gulping then
		return
	end
	local now = os.clock()
	local p = paces[player]
	if not p then
		p = { Rate = 0, Window = 0, Since = now, LastTake = now, LastPos = nil, Rest = FIRST, Again = 0, Kept = 0, Small = 0 }
		paces[player] = p
	end
	-- the pace: items per second while digging (a pause of 2 s starts a new stretch)
	if now - p.LastTake > 2 then
		p.Window, p.Since = 0, now
	end
	p.Window += n
	p.Rest -= if now - p.LastTake > 2 then 0.3 else now - p.LastTake
	p.LastTake = now
	-- (a wide take reports its last item, somewhere on the rim of what it took, often beside or behind: the aim is in front
	-- of the player, about the middle of the last few)
	local root = LifeSystem.RootOf(player)
	local look = if root then root.CFrame.LookVector * Vector3.new(1, 0, 1) else Vector3.zero
	if n > 2 and root and look.Magnitude > 0.1 then
		local far = math.clamp(Vector3.new(pos.X - root.Position.X, 0, pos.Z - root.Position.Z).Magnitude, 3, 8)
		local at = root.Position + look.Unit * far
		pos = Vector3.new(at.X, groundAt(at.X, at.Z), at.Z)
	end
	local before = p.LastPos
	if before and n > 2 and (pos - before).Magnitude < 7 then
		pos = before:Lerp(pos, 0.35)
	end
	p.LastPos = pos
	local span = now - p.Since
	if span >= 1.5 then
		local rate = p.Window / span
		p.Rate = if p.Rate == 0 then rate else p.Rate + (rate - p.Rate) * 0.35
		p.Window, p.Since = 0, now
	end
	dugAt(player, n, pos)
end)

local function openPatch(player: Player, p: Pace)
	local from = p.LastPos
	local root = LifeSystem.RootOf(player)
	if not from or not root or p.Rate <= 0 or Vector3.new(root.Position.X - from.X, 0, root.Position.Z - from.Z).Magnitude > 20 then
		return -- (they just came down from somewhere else: the next dig says where they are)
	end
	local top = patchSpot(from, player)
	if not top then
		p.Again = played + 1 -- the player moves on as they dig: look again soon
		return
	end
	local big = p.Small <= 0
	local slab = slabOf(top, from)
	local want = math.clamp(p.Rate * (if big then BIG_S else FALL_S), MIN_FALL, if big then MAX_FALL else MAX_SMALL)
	local c = info("Patch", top)
	c:SetAttribute("Owner", player.UserId)
	c:SetAttribute("Slab", slab)
	c:SetAttribute("Dig", from)
	c:SetAttribute("Size", want)
	local kept = p.Kept
	p.Kept = 0
	local stage = if kept >= DIG_S * 0.66 then 2 elseif kept >= DIG_S * 0.33 then 1 else 0
	c:SetAttribute("Dug", kept / DIG_S)
	c:SetAttribute("Stage", stage)
	c.Parent = folder
	table.insert(patches, {
		Info = c, Pos = top, Slab = slab, Dig = from, Top = top.Y, Dug = kept, Last = os.clock() - 0.3, Stage = stage, Ends = played + PATCH_LIFE,
		Opener = player, Owner = player, Falling = false, Big = big,
	})
	p.Rest = math.huge -- set again when it falls or closes
end

local function hasPatch(player: Player): boolean
	for _, c in patches do
		if c.Opener == player then
			return true
		end
	end
	return false
end

-- one gulp: a share of the heap, every kind in proportion, what the bag and the tool allow
local function gulp(player: Player, h: Heap): boolean
	if LoopState.GetBagFree(player) < 1 then
		return false
	end
	local want = math.max(6, math.ceil(h.Full / GULPS))
	gulping = true
	-- (the extra items of talents, classes and boosts come from the pile beside the heap: the hole dug before it is empty)
	local took: { [string]: number }, n = VaultSystem.TakeFloor(player, h.Items, math.min(want, h.Left), VaultSystem.PileNear(h.Pos))
	gulping = false
	if n <= 0 then
		return false
	end
	h.Left -= n
	h.Info:SetAttribute("By", player.UserId) -- (before Left: the clients let its bills fly to them)
	h.Info:SetAttribute("Left", h.Left)
	handOver(player, took, h.Pos, 1.5 + math.sqrt(h.Left) * 0.14)
	return true
end

Players.PlayerRemoving:Connect(function(player)
	paces[player] = nil
	gulped[player] = nil
end)

local gate = 0
local serial = -1
RunService.Heartbeat:Connect(function(dt)
	gate += dt
	if gate < 0.1 then
		return
	end
	local step = gate
	gate = 0
	if LoopState.IsCompleted() then
		for i = #patches, 1, -1 do
			dropPatch(patches[i])
		end
		return
	end
	-- a mountain built anew (the crew's start, Blitz): what lay on the floor belonged to the old one
	if serial ~= VaultSystem.BuildSerial() then
		serial = VaultSystem.BuildSerial()
		for i = #patches, 1, -1 do
			dropPatch(patches[i])
		end
		for _, h in heaps do
			h.Info:Destroy()
		end
		table.clear(heaps)
		for _, p in paces do
			p.Rest = FIRST
		end
	end
	local active = LifeSystem.ActivePlayers()
	if #active == 0 then
		return
	end
	played += step
	local now = os.clock()
	for _, player in active do
		local p = paces[player]
		if p and p.Rest <= 0 and played >= p.Again and now - p.LastTake < 1.5 and ((player:GetAttribute("TutStep") :: number?) or 0) == 0 and not hasPatch(player) and LoopState.LootedShare() < 1 - LEFT_MIN and atFoot(player) then
			openPatch(player, p)
		end
		local root = LifeSystem.RootOf(player)
		if root and player:GetAttribute("Downed") ~= true and now - (gulped[player] or 0) >= GULP_GAP then
			for _, h in heaps do
				local d = root.Position - h.Pos
				local mine = h.Owner == player or now >= h.ReadyAt + OWNER_S or not h.Owner.Parent
				if now >= h.ReadyAt and mine and Vector3.new(d.X, 0, d.Z).Magnitude <= PICK and math.abs(d.Y) < 10 and gulp(player, h) then
					gulped[player] = now
					break
				end
			end
		end
	end
	for i = #heaps, 1, -1 do
		local h = heaps[i]
		if h.Left <= 0 then
			h.Info:Destroy()
			table.remove(heaps, i)
		else -- a heap on the slope sinks when the pile under it is dug away
			local y = groundAt(h.Pos.X, h.Pos.Z)
			if y < h.Pos.Y - 0.4 then
				h.Pos = Vector3.new(h.Pos.X, y, h.Pos.Z)
				h.Info:SetAttribute("Pos", h.Pos)
			end
		end
	end
	for i = #patches, 1, -1 do
		local c = patches[i]
		-- it sinks with the pile under it (the clients read Pos again only when it moved enough to matter)
		local top = VaultSystem.SurfaceAt(c.Pos.X, c.Pos.Z)
		local y = if top then top.Y else VaultSystem.FloorY()
		if math.abs(y - c.Pos.Y) > 0.4 then
			c.Pos = Vector3.new(c.Pos.X, y, c.Pos.Z)
			c.Info:SetAttribute("Pos", c.Pos)
		end
		local p = paces[c.Opener]
		local dig = if p then p.LastPos else nil
		if c.Falling then
			continue
		elseif played >= c.Ends then
			if p then
				p.Rest = rng:NextNumber(EVERY[1], EVERY[2]) * 0.4
			end
			dropPatch(c)
		else
			-- they dig somewhere else now: it opens again above the new spot, as wide as it was
			if p and dig and Vector3.new(dig.X - c.Dig.X, 0, dig.Z - c.Dig.Z).Magnitude > AWAY then
				p.Kept = math.min(c.Dug, DIG_S * 0.9)
				p.Rest, p.Again = 0, played + 1
				dropPatch(c)
			end
		end
	end
end)

if RunService:IsStudio() then
	ReplicatedStorage:GetAttributeChangedSignal("DevAvalancheNow"):Connect(function()
		if ReplicatedStorage:GetAttribute("DevAvalancheNow") == true then
			for _, p in paces do
				if p.Rest ~= math.huge then
					p.Rest = 0
				end
			end
			ReplicatedStorage:SetAttribute("DevAvalancheNow", nil)
		end
	end)
end
