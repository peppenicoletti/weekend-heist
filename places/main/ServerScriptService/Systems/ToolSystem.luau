--!strict
-- ToolSystem (Agent B, 2026-11-12): server side of the collection tools 2-9 (ReplicatedStorage.Shared.Tools.ToolConfig).
-- The server is authoritative; the client only reports press / release / aim direction (ToolService remotes).
-- This module owns:
--   * ownership (bought with tokens at the TOOLS rack; Studio dev accounts own them all) and equipping
--     (LoopState.SetTool; the Hand is tool 1 and always owned),
--   * the held placeholder model on the character (welded to the right hand; the industrial vacuum's pack on the back),
--   * collection: the tool's area is tested from the HEAD along the aim (shapes below), with the cooldown / rate and the
--     bag space checked here; VaultSystem.TakeSlots re-checks every slot and does the accounting. Pickups go to the
--     grabber through GrabFx (A's MountainGrab draws the flyers, sounds and "+N"; at most 10 items per event) and, as
--     a lighter effect, to the other players (A's PickupFx, user 2026-11-13),
--   * ToolFx events for the effects everyone sees: "Pulse" (area), "Dice" (roll), "Throw" + "Wave" (chain), "Bought".
-- Client prediction (Agent A, 2026-11-13, user: tool pickups must fly at the click, like the Hand's): pulses are asked
-- for by the client ("Pulse") and streams receive its picks ("Want"), both with the slot ids it already shows flying;
-- the shapes are shared with the client (Shared.Tools.ToolShapes), so the server takes the same items, still checked.
-- Levels (future upgrades): per player and tool, 1 by default. ToolSystem.SetLevel is the hook for the Upgrade window.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local ToolConfig = require(ReplicatedStorage.Shared.Tools.ToolConfig)
local ToolModels = require(ReplicatedStorage.Shared.Tools.ToolModels)
local LoopState = require(script.Parent.LoopState)
local VaultSystem = require(script.Parent.VaultSystem)
local PickupFx = require(script.Parent.PickupFx)
local ToolShapes = require(ReplicatedStorage.Shared.Tools.ToolShapes)
local Economy = require(ReplicatedStorage.Shared.Economy)
local ShopPrice = require(ReplicatedStorage.Shared:WaitForChild("ShopPrice")) -- the VIP price (B, 2026-11-21)
-- Economy v5 (Agent A, 2026-11-16, user's deep rebalance): tools take only the cash packs their lift allows (the stat
-- Lift; VaultSystem.TakeSlots checks it too), prices follow the crew factor (def.Cost, Economy.Track), and a player who
-- comes back within Economy.RejoinSeconds gets their tools back (RejoinCache).
local RejoinCache = require(script.Parent.RejoinCache)
-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) Shared/ReleaseFlags.RackV2: BuyOrEquip below waits for an open Robux
-- INSTANT window (Systems/MatchToolShop). Off: nothing changes.
local RACK_V2 = (require(ReplicatedStorage.Shared:WaitForChild("ReleaseFlags")) :: any).RackV2 == true

local HAND = LoopConfig.Upgrades.DefaultTool
local IS_STUDIO = RunService:IsStudio()
local STREAM_TICK = 0.1 -- seconds between two takes of a stream tool
local PRESS_EARLY = 0.25 -- a tap this early still pulses once the cooldown ends
local AIM_TIMEOUT = 2.5 -- a held button with no aim update for this long is released (client gone / frozen)
local MAX_EVENTS = 40 -- ToolUse events accepted per player per second
-- GrabFx items per event. A pulse's whole take goes in its first message, so MountainGrab can reuse the predicted flyers
-- for any items the server swapped instead of launching new ones (Agent A, 2026-11-13; MountainGrab now draws them all)
local BATCH = 64
local BATCH_GAP = 0.07
local EYE_TOLERANCE = 12 -- studs: the client's head position may be this far from the server's (latency while moving;
-- a character is client-owned, so this adds no reach a cheat would not already have by moving it)
local PULSE_EARLY = 0.2 -- s: a client pulse may arrive this much before the cooldown ends (network jitter)
local PULSE_SLACK = 0.4 -- s: a pulse that arrives late does not push the next ones back (jitter bunches them; Agent A)
local SHAPE_SLACK = 0.5 -- studs: a client's predicted picks are checked against the shape this much larger (Agent A)
-- (Agent A, 2026-11-25, record A-2026-11-25-events-upgrades-gauntlet; user: with the gauntlet the banknotes taken
-- during the grab came back on the pile for a second) was 64: the Jackpot Gauntlet predicts its whole take (75, up to
-- 90 x GOLDEN TOUCH 2 = 180), so the ids past 64 were dropped and those items went back on the pile until the next grab.
-- Each id is still checked one by one (VaultSystem.TakeSlots).
-- (A, 2026-12-11, record A-2026-12-11-maxtool-unlimited-bag-funnels) was 256: the MAX TOOL's bag has no limit, so a
-- Gauntlet jackpot predicts its whole take (75 x 5 = 375, up to 90 x GOLDEN TOUCH 2 x 5 = 900)
local MAX_PICKS = 1024 -- slot ids accepted per message
local WANT_FRESH = 0.4 -- s: a stream whose client sent picks this recently is taken from those picks only
local STREAM_DEBT = 2 -- items a predicting stream may take ahead of its credit (the client's first item flies at the press)

type State = {
	Owned: { [string]: boolean },
	Levels: { [string]: number },
	Holding: boolean,
	Pending: boolean,
	Aim: Vector3,
	LastAim: number,
	NextPulse: number,
	Credit: number,
	TickAt: number,
	LastFull: number,
	Events: number,
	WindowAt: number,
	Streaming: boolean,
	Held: { Instance },
	Eye: Vector3?, -- the client's head position when it last sent one (client prediction)
	EyeAt: number,
	WantAt: number, -- when the client last sent stream picks (or pressed)
	DiceRolls: { number }, -- the next pre-rolled pairs (r1 * 10 + r2), oldest first
	DiceIndex: number, -- how many pairs this player has used (+1)
	Hidden: boolean?, -- a weapon is out (WeaponSystem, 2026-11-16): no held tool, no collecting
	Lent: string?, -- (A, 2026-12-04) a tool lent for a while (MAX TOOL, Systems/MaxToolShop): equippable, never owned
}

local ToolSystem = {}

local states: { [Player]: State } = {}
local grabFx: RemoteEvent
local toolFx: RemoteEvent
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include
local pileRay = RaycastParams.new()
pileRay.FilterType = Enum.RaycastFilterType.Include
local rng = Random.new()

-- Pre-rolled dice (Agent A, 2026-11-13, user: the double die looked choppy, its roll only showed with the server's
-- answer). The server rolls ahead and tells the owner the next DICE_AHEAD pairs (player attributes DiceNext, numbers
-- r1 * 10 + r2, and DiceIndex). The client shows that roll and flies all its items at the click; the server then uses
-- the same pair. Knowing the next rolls gives no edge: every pulse takes the next one in order.
local DICE_AHEAD = 12
local function fillDice(st: State)
	while #st.DiceRolls < DICE_AHEAD do
		table.insert(st.DiceRolls, rng:NextInteger(1, 6) * 10 + rng:NextInteger(1, 6))
	end
end
local function publishDice(player: Player, st: State)
	player:SetAttribute("DiceNext", table.concat(st.DiceRolls, " "))
	player:SetAttribute("DiceIndex", st.DiceIndex)
end
local function takeDice(player: Player, st: State): number
	fillDice(st)
	local code = table.remove(st.DiceRolls, 1) :: number
	st.DiceIndex += 1
	fillDice(st)
	publishDice(player, st)
	return code
end

-- A tool's stats with this player's upgrade levels (user 2026-11-13: every tool can be upgraded). The levels live in
-- LoopState (bought through A's UpgradeSystem, ladders from ToolConfig merged into LoopConfig). In Studio the
-- ReplicatedStorage attribute DevToolLevel forces one level on every upgrade, for testing.
local statsCache: { [string]: { [string]: number } } = {}
-- (A, 2026-12-22, record A-2026-12-22-phone-hud-layout; user: "quando lo compri sia puramente maxato") the MAX TOOL's lent
-- Gauntlet ran at the player's own Gauntlet levels, so at level 1: while Shared/PhoneHud.On it has every upgrade's last level.
-- Nothing is saved and no level attribute changes. ToolController.statsOf does the same on the client.
local PhoneHud = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PhoneHud")) :: any
local function statsFor(player: Player, id: string): { [string]: number }
	local def = ToolConfig.ById[id]
	if not def then
		return {}
	end
	local dev = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevToolLevel") else nil
	local levels: { [string]: number } = {}
	local yield = ToolConfig.CurrentYield() -- co-op share of every grab (2026-11-15)
	local key = id .. "|" .. yield
	local mine = states[player]
	local lent = PhoneHud.On and mine ~= nil and mine.Lent == id -- (A, 2026-12-22)
	for _, up in def.Upgrades do
		local lv = if lent then #up.Values elseif typeof(dev) == "number" then math.floor(dev) else LoopState.GetUpgradeLevel(player, up.Id)
		levels[up.Id] = lv
		key ..= ":" .. lv
	end
	local s = statsCache[key]
	if not s then
		s = ToolConfig.StatsFor(id, function(upId)
			return levels[upId] or 1
		end, yield)
		statsCache[key] = s
	end
	-- (A, 2026-12-03, record A-2026-12-03-eight-item-list) the GRAB SPEED reward of a won raid / juggernaut (player
	-- attribute BuffGrabSpeed, x >= 1, set by ServerScriptService/EventBuffService): every wait shorter, a stream faster.
	-- ToolController's statsOf does the same on the client, so its prediction keeps the server's pace.
	local m = player:GetAttribute("BuffGrabSpeed")
	if typeof(m) == "number" and m > 1.0001 and m < 10 then
		local b = table.clone(s)
		if b.Cooldown then
			b.Cooldown /= m
		end
		if b.Interval then
			b.Interval /= m
		end
		if b.ItemsPerSecond then
			b.ItemsPerSecond *= m
		end
		return b
	end
	return s
end

local function devAll(player: Player): boolean
	return IS_STUDIO and (ToolConfig.DevOwners[player.UserId] == true or ReplicatedStorage:GetAttribute("DevAllTools") == true)
end

local function owns(player: Player, st: State, id: string): boolean
	return id == HAND or st.Owned[id] == true or devAll(player)
end

-- player attribute for the client: ToolsOwned ("Hand,CroupierPaddle,..."); upgrade levels are LoopState's Up_<UpgradeId>
local function publish(player: Player, st: State)
	local list = { HAND }
	for _, def in ToolConfig.Tools do
		if owns(player, st, def.Id) then
			table.insert(list, def.Id)
		end
	end
	player:SetAttribute("ToolsOwned", table.concat(list, ","))
end

local function setStreaming(player: Player, st: State, on: boolean)
	if st.Streaming ~= on then
		st.Streaming = on
		player:SetAttribute("ToolStream", on)
	end
end

----------------------------------------------------------------------------------------------------
-- Held model
----------------------------------------------------------------------------------------------------

local function clearHeld(st: State)
	for _, m in st.Held do
		m:Destroy()
	end
	table.clear(st.Held)
end

local function weldTo(model: Model, anchor: BasePart)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local w = Instance.new("WeldConstraint")
			w.Part0 = anchor
			w.Part1 = d
			w.Parent = d
			d.Anchored = false
		end
	end
end

local function attach(player: Player, st: State, id: string)
	clearHeld(st)
	-- (B, 2026-11-25, user: "ogni volta che torniamo in lobby mi ritrovo con l'ultimo item che ho comprato nelle mani") nothing
	-- is held in the hideout lobby (player attribute InLobby, LobbyService): the tool stays equipped (LoopState Tool) and
	-- owned, and comes back in the hand when a pad sends the player in (the InLobby hook in ToolSystem.AddPlayer)
	if st.Hidden or player:GetAttribute("InLobby") == true then
		return
	end
	local character = player.Character
	if not character or id == HAND or not ToolConfig.ById[id] then
		return
	end
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if not hand or not hand:IsA("BasePart") then
		return
	end
	local model = ToolModels.Build(id)
	if not model then
		return
	end
	model.Name = "WH_HeldTool"
	-- a Tool's Handle with the default Grip: the grip attachment's look = where the tool points
	local grip = hand:FindFirstChild("RightGripAttachment")
	local gripCF = if grip and grip:IsA("Attachment") then grip.WorldCFrame else hand.CFrame * CFrame.new(0, -hand.Size.Y / 2, 0) * CFrame.Angles(math.rad(-90), 0, 0)
	model:PivotTo(gripCF)
	weldTo(model, hand)
	model.Parent = character
	table.insert(st.Held, model)
	local pack = ToolModels.BuildPack(id)
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if pack and torso and torso:IsA("BasePart") then
		pack.Name = "WH_HeldPack"
		pack:PivotTo(torso.CFrame * CFrame.new(0, 0.1, torso.Size.Z / 2 + 0.5))
		weldTo(pack, torso)
		pack.Parent = character
		table.insert(st.Held, pack)
		local out = pack:FindFirstChild("HoseOut", true)
		local into = model:FindFirstChild("HoseIn", true)
		if out and into and out:IsA("Attachment") and into:IsA("Attachment") then
			local hose = Instance.new("Beam")
			hose.Name = "Hose"
			hose.Attachment0 = out
			hose.Attachment1 = into
			hose.Width0 = 0.32
			hose.Width1 = 0.32
			hose.Segments = 14
			hose.CurveSize0 = -1.6
			hose.CurveSize1 = 1.2
			hose.FaceCamera = true
			hose.LightInfluence = 1
			hose.Color = ColorSequence.new(Color3.fromRGB(45, 45, 52))
			hose.Parent = pack
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Areas (the tool's shape, from the head along the aim) -> grabbable slot ids, best first
----------------------------------------------------------------------------------------------------

local function body(player: Player): (Vector3?, BasePart?)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not character or not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end
	local head = character:FindFirstChild("Head")
	return (if head and head:IsA("BasePart") then head.Position else root.Position + Vector3.new(0, 1.5, 0)), root
end

local function grabbableIn(centre: Vector3, radius: number, lift: number?): { BasePart }
	local list = {}
	for _, p in workspace:GetPartBoundsInRadius(centre, radius, overlap) do
		if p:GetAttribute("Grabbable") == true and typeof(p:GetAttribute("Slot")) == "number"
			and (not lift or Economy.LiftOfPart(p) <= lift)
		then
			table.insert(list, p)
		end
	end
	return list
end

type Pick = { Id: number, Score: number }
local function ordered(picks: { Pick }): { number }
	table.sort(picks, function(a, b)
		return a.Score < b.Score
	end)
	local ids = table.create(#picks)
	for i, p in picks do
		ids[i] = p.Id
	end
	return ids
end

-- returns the slot ids (best first) and, for aimed shapes, the point on the pile. The shapes live in
-- Shared.Tools.ToolShapes since 2026-11-13 (Agent A), shared with the client's prediction.
-- anyState: every item of the shape, grabbable or not, the shape SHAPE_SLACK larger (to check a client's predicted
-- picks, Agent A 2026-11-13). shift: moves the root to the client's (see pulse); point: a "Scoop"'s point on the pile
-- (anchorFor)
local function selectArea(def: ToolConfig.ToolDef, s: { [string]: number }, eye: Vector3, aim: Vector3, root: BasePart, anyState: boolean?, shift: Vector3?, point: Vector3?): ({ number }, Vector3?)
	local stats = s
	if anyState then
		stats = table.clone(s)
		for _, k in { "Reach", "Radius", "Width", "Height", "Down", "Up" } do
			if stats[k] then
				stats[k] += SHAPE_SLACK
			end
		end
		if stats.Angle then
			stats.Angle += 2
		end
	end
	local rootCF = if shift then root.CFrame + shift else root.CFrame
	local parts, at = ToolShapes.Select(def.Shape, stats, eye, aim, rootCF, overlap, pileRay, anyState, point)
	local ids = table.create(#parts)
	for i, p in parts do
		ids[i] = p:GetAttribute("Slot") :: number
	end
	return ids, at
end

-- the client's head position if it sent one recently and it is near the server's: the client predicted from there
local function eyeFor(st: State, serverEye: Vector3): Vector3
	local e = st.Eye
	if e and os.clock() - st.EyeAt <= 0.5 and (e - serverEye).Magnitude <= EYE_TOLERANCE then
		return e
	end
	return serverEye
end

-- where the client's "Scoop" aim hit its pile, if that lies on the client's aim within reach (Agent A, 2026-11-13): while
-- takes are on their way the pile under the aim is lower on the server, so its own cast lands elsewhere
local function anchorFor(def: ToolConfig.ToolDef, s: { [string]: number }, eye: Vector3, aim: Vector3, point: Vector3?): Vector3?
	if def.Shape ~= "Scoop" or not point then
		return nil
	end
	local v = point - eye
	local t = v:Dot(aim)
	if t ~= t or t < 0 or t > (s.Reach or 0) + SHAPE_SLACK or (v - aim * t).Magnitude > 0.5 then
		return nil
	end
	return point
end

-- the client's picks that lie in the shape (shapeIds: grabbable or not, Agent A 2026-11-13), in the client's order; with
-- fill, the rest of the server's grabbable selection (ids) follows. Returns the order and how many of the client's
-- picks lead it (VaultSystem.TakeSlots gives those the benefit of a lock it could not know about yet).
local function preferPicks(picks: { number }?, shapeIds: { number }, ids: { number }, fill: boolean): ({ number }, number)
	local inArea: { [number]: boolean } = {}
	for _, id in shapeIds do
		inArea[id] = true
	end
	local order: { number } = {}
	local used: { [number]: boolean } = {}
	for _, id in picks or {} do
		if inArea[id] and not used[id] then
			used[id] = true
			table.insert(order, id)
		end
	end
	local lead = #order
	if fill then
		for _, id in ids do
			if not used[id] then
				table.insert(order, id)
			end
		end
	end
	return order, lead
end

local function predictedSet(order: { number }, lead: number): { [number]: boolean }
	local set: { [number]: boolean } = {}
	for i = 1, lead do
		set[order[i]] = true
	end
	return set
end

----------------------------------------------------------------------------------------------------
-- Collection
----------------------------------------------------------------------------------------------------

-- pickups: the grabber gets every item through A's GrabFx, in batches; the other players get one light message (A's
-- PickupFx, user 2026-11-13). A predicted pulse's request id rides on the first message, which then holds at least all
-- the predicted items (lead), so MountainGrab settles the prediction at once; without an id MountainGrab matches the
-- items it predicted by position (streams) and draws the others.
local function sendPickups(player: Player, taken: { CFrame }, kinds: { string }, requestId: number?, lead: number?)
	PickupFx.ToOthers(player, taken, kinds)
	local first = math.max(BATCH, lead or 0)
	local index, batch = 1, 0
	while index <= #taken do
		local size = if batch == 0 then first else BATCH
		local cfs, kds = {}, {}
		for i = index, math.min(#taken, index + size - 1) do
			table.insert(cfs, taken[i])
			table.insert(kds, kinds[i])
		end
		index += size
		if batch == 0 then
			PickupFx.ToGrabber(player, cfs, kds, requestId)
		else
			task.delay(batch * BATCH_GAP, function()
				if player.Parent then
					PickupFx.ToGrabber(player, cfs, kds, nil)
				end
			end)
		end
		batch += 1
	end
end

-- a predicted pulse that took nothing: the empty answer puts the client's predicted items back at once
local function refusePicks(player: Player, requestId: number?)
	if requestId then
		PickupFx.ToGrabber(player, {}, {}, requestId)
	end
end

local function bagFull(player: Player, st: State): boolean
	if LoopState.GetBagFree(player) >= 1 then
		return false
	end
	local now = os.clock()
	if now - st.LastFull > 2 then
		st.LastFull = now
		LoopState.Notify(player, "Bag full: take it to a burn machine", "bad:bag")
	end
	return true
end

-- Domino Chip: the chain, wave after wave from the hit point outwards
-- chip = 1 or 2 (DOUBLE CHIP): which thrown chip this chain belongs to (the client plays Catena on that one)
local function runChain(player: Player, st: State, def: ToolConfig.ToolDef, s: { [string]: number }, landing: Vector3, chip: number)
	local budget = s.ChainItems
	local chosen: { [number]: boolean } = {}
	local front = { landing }
	local wave = 0
	while budget > 0 and #front > 0 and wave < s.MaxWaves and player.Parent and not LoopState.IsCompleted() do
		wave += 1
		if bagFull(player, st) then
			break
		end
		local radius = if wave == 1 then s.SeedRadius else s.ChainRadius
		local per = math.max(1, math.floor((if wave == 1 then s.SeedCount else s.Branch) + 0.5))
		local ids: { number } = {}
		for _, pos in front do
			local near: { Pick } = {}
			for _, p in grabbableIn(pos, radius, s.Lift) do
				local id = p:GetAttribute("Slot") :: number
				local d = (p.Position - pos).Magnitude
				if not chosen[id] and d <= radius then
					table.insert(near, { Id = id, Score = d })
				end
			end
			local n = 0
			for _, id in ordered(near) do
				if n >= per then
					break
				end
				if not chosen[id] then
					chosen[id] = true
					table.insert(ids, id)
					n += 1
				end
			end
		end
		local taken, kinds = VaultSystem.TakeSlots(player, ids, budget)
		if #taken == 0 then
			break
		end
		budget -= #taken
		sendPickups(player, taken, kinds)
		local positions = table.create(#taken)
		for i, cf in taken do
			positions[i] = cf.Position
		end
		toolFx:FireAllClients("Wave", player, def.Id, { Positions = positions, Wave = wave, Chip = chip })
		-- the next wave starts from the items furthest from the hit, so the chain runs outwards over the pile
		table.sort(positions, function(a, b)
			return (a - landing).Magnitude > (b - landing).Magnitude
		end)
		front = {}
		for i = 1, math.min(#positions, math.floor(s.MaxFront)) do
			front[i] = positions[i]
		end
		task.wait(s.WaveDelay)
	end
end

-- turn: radians around the vertical, so the two chips of DOUBLE CHIP fly left and right of the aim
local function throwChip(player: Player, st: State, def: ToolConfig.ToolDef, s: { [string]: number }, eye: Vector3, chip: number, turn: number)
	local aim = CFrame.Angles(0, turn, 0):VectorToWorldSpace(st.Aim)
	local hit = workspace:Raycast(eye, aim * s.Reach, pileRay)
	local landing = if hit then hit.Position else nil
	local to = landing
	if not to then
		-- missed the pile: it lands on whatever is in the way (characters ignored)
		local world = RaycastParams.new()
		world.FilterType = Enum.RaycastFilterType.Exclude
		local skip = {}
		for _, p in Players:GetPlayers() do
			if p.Character then
				table.insert(skip, p.Character)
			end
		end
		world.FilterDescendantsInstances = skip
		local any = workspace:Raycast(eye, aim * s.Reach, world)
		to = if any then any.Position else eye + aim * s.Reach
	end
	local from = eye + aim * 1.5 + Vector3.new(0, -0.6, 0)
	local landAt = to :: Vector3
	local flight = math.clamp((landAt - from).Magnitude / s.Speed, 0.15, 1.2)
	toolFx:FireAllClients("Throw", player, def.Id, { From = from, To = landAt, Time = flight, Hit = landing ~= nil, Chip = chip })
	if landing then
		task.delay(flight, runChain, player, st, def, s, landing, chip)
	end
end

local function pulse(player: Player, st: State, def: ToolConfig.ToolDef, s: { [string]: number }, picks: { number }?, requestId: number?, point: Vector3?)
	local serverEye, root = body(player)
	if not serverEye or not root or LoopState.IsCompleted() then
		refusePicks(player, requestId)
		return
	end
	-- from where the client aimed (it predicted its picks from there), within EYE_TOLERANCE of the server's view
	local eye = eyeFor(st, serverEye)
	if def.Mode == "Chain" then
		if not bagFull(player, st) then
			-- DOUBLE CHIP (user 2026-11-13): two chips, a little left and right of the aim, each with its own full chain
			local chips = math.max(1, math.floor(s.Chips or 1))
			local spread = math.rad(s.ChipSpread or 8)
			for k = 1, math.min(chips, 2) do
				local turn = if chips >= 2 then (if k == 1 then spread else -spread) else 0
				throwChip(player, st, def, s, eye, k, turn)
			end
		end
		return
	end
	local roll: number? = nil
	local roll2: number? = nil
	local count = s.Items or 1
	if def.Mode == "Dice" then
		-- the next pre-rolled pair: the one the client already showed at the click (Agent A, 2026-11-13)
		local code = takeDice(player, st)
		roll = code // 10
		local pips = roll :: number
		-- DOUBLE DIE (user 2026-11-13): two dice roll together and their pips add up (2-12)
		if (s.Dice or 1) >= 2 then
			roll2 = code % 10
			pips += roll2 :: number
		end
		count = math.max(1, math.floor(pips * s.PerPip * s.Multiplier * (s.Yield or 1) + 0.5))
	end
	local full = bagFull(player, st)
	-- the Jackpot Gauntlet (Agent B, 2026-11-20, Black Market): every JackpotEvery-th grab (that is not refused for a full
	-- bag) is a 777 JACKPOT: JackpotMult x the items, in JackpotRadius. The player attribute JackpotIn = grabs left until the
	-- next one, so the client spins its reels to 777 on the right grab.
	local jackpot = false
	if (s.JackpotEvery or 0) > 0 and not full then
		local grabs = ((st :: any).Grabs or 0) + 1
		if grabs >= s.JackpotEvery then
			grabs = 0
			jackpot = true
			count = math.max(1, math.floor(count * (s.JackpotMult or 5) + 0.5))
			s = table.clone(s)
			s.Radius = s.JackpotRadius or s.Radius
		end
		(st :: any).Grabs = grabs
		player:SetAttribute("JackpotIn", s.JackpotEvery - grabs)
	end
	-- the shape where the client predicted it (Agent A, 2026-11-13): around its root (moved like its eye) and at its point
	-- on the pile
	local shift = eye - serverEye
	local anchor = anchorFor(def, s, eye, st.Aim, point)
	local ids, at = selectArea(def, s, eye, st.Aim, root, nil, shift, anchor)
	-- the client's predicted picks first (those in the shape, even if locked since the client saw them), then the server's
	-- own, up to the same count
	local shape = if picks and #picks > 0 then selectArea(def, s, eye, st.Aim, root, true, shift, anchor) else ids
	local order, lead = preferPicks(picks, shape, ids, true)
	local taken, kinds, slid = {}, {}, 0
	if not full then
		taken, kinds, slid = VaultSystem.TakeSlots(player, order, count, predictedSet(order, lead))
	end
	if #taken > 0 then
		-- the predicted items and what slid along with them (listed right after them) go in the first message (Agent A)
		sendPickups(player, taken, kinds, requestId, lead + slid)
	else
		refusePicks(player, requestId)
	end
	if roll then
		toolFx:FireAllClients("Dice", player, def.Id, { Roll = roll, Roll2 = roll2, Got = #taken, Hit = at })
	else
		toolFx:FireAllClients("Pulse", player, def.Id, { Eye = eye, Aim = st.Aim, Hit = at, Got = #taken, Jackpot = jackpot })
	end
end

-- a pulse the client asked for ("Pulse": its local pulse fired, with its predicted picks). Same cooldown as before; a
-- request may come PULSE_EARLY early (jitter), and the next one is due a full cooldown after this one's slot.
local function pulseRequest(player: Player, st: State, picks: { number }?, requestId: number?, point: Vector3?)
	local id = LoopState.GetTool(player)
	local def = ToolConfig.ById[id]
	local now = os.clock()
	if not def or def.Mode == "Stream" or now < st.NextPulse - PULSE_EARLY then
		refusePicks(player, requestId)
		return
	end
	local s = statsFor(player, id)
	-- a late pulse (network jitter) does not push the next ones back: they may arrive bunched (Agent A, 2026-11-13)
	st.NextPulse = math.max(now - PULSE_SLACK, st.NextPulse) + (s.Cooldown or s.Interval or 1)
	pulse(player, st, def, s, picks, requestId, point)
end

local function streamTick(player: Player, st: State, def: ToolConfig.ToolDef, s: { [string]: number }, dt: number, now: number)
	-- while the client sends its predicted picks ("Want", or it has just pressed), they are taken as they arrive
	-- (streamWant) from this same credit, which may then hold a little more (network jitter bunches the messages)
	local predicting = now - st.WantAt <= WANT_FRESH
	local cap = if predicting then s.ItemsPerSecond * 0.5 + 2 else s.ItemsPerSecond * STREAM_TICK * 2 + 1
	st.Credit = math.min(st.Credit + s.ItemsPerSecond * dt, cap)
	if predicting or now < st.TickAt then
		return
	end
	st.TickAt = now + STREAM_TICK
	local n = math.floor(st.Credit)
	if n < 1 then
		return
	end
	local eye, root = body(player)
	if not eye or not root or LoopState.IsCompleted() then
		return
	end
	if bagFull(player, st) then
		st.Credit = 0
		return
	end
	local ids = selectArea(def, s, eye, st.Aim, root)
	local taken, kinds = VaultSystem.TakeSlots(player, ids, n)
	if #taken > 0 then
		st.Credit -= #taken
		sendPickups(player, taken, kinds)
	else
		st.Credit = math.min(st.Credit, 1) -- nothing in the cone: no burst saved up for later
	end
end

-- stream picks the client predicted ("Want"): taken now, within the credit, if the cone (from the client's eye and
-- aim) covers them
local function streamWant(player: Player, st: State, picks: { number }?)
	st.WantAt = os.clock()
	local id = LoopState.GetTool(player)
	local def = ToolConfig.ById[id]
	if not def or def.Mode ~= "Stream" or not st.Holding or not picks or #picks == 0 then
		return
	end
	local n = math.floor(st.Credit + STREAM_DEBT)
	if n < 1 then
		return
	end
	local serverEye, root = body(player)
	if not serverEye or not root or LoopState.IsCompleted() or bagFull(player, st) then
		return
	end
	local s = statsFor(player, id)
	local eye = eyeFor(st, serverEye)
	local ids = selectArea(def, s, eye, st.Aim, root)
	local order = preferPicks(picks, selectArea(def, s, eye, st.Aim, root, true), ids, false)
	if #order == 0 then
		return
	end
	local taken, kinds, slid = VaultSystem.TakeSlots(player, order, n, predictedSet(order, #order))
	if #taken > 0 then
		st.Credit -= #taken - slid -- what slid along with a predicted item is not charged (Agent A, 2026-11-13)
		sendPickups(player, taken, kinds)
	end
end

----------------------------------------------------------------------------------------------------
-- API (ToolService)
----------------------------------------------------------------------------------------------------

function ToolSystem.Init(grabFxRemote: RemoteEvent, toolFxRemote: RemoteEvent, mountain: Instance)
	grabFx = grabFxRemote
	toolFx = toolFxRemote
	overlap.FilterDescendantsInstances = { mountain }
	pileRay.FilterDescendantsInstances = { mountain }
	if IS_STUDIO then
		local function republish()
			for player, st in states do
				publish(player, st)
			end
		end
		ReplicatedStorage:GetAttributeChangedSignal("DevAllTools"):Connect(republish)
		ReplicatedStorage:GetAttributeChangedSignal("DevToolLevel"):Connect(republish)
	end
end

-- co-op (user 2026-11-15): the share of every tool grab for the players in the server, for the server and every client
-- (ToolConfig.CurrentYield). Counted after the join / leave has gone through.
local function publishYield()
	task.defer(function()
		ReplicatedStorage:SetAttribute("CoopYield", ToolConfig.CoopYieldFor(#Players:GetPlayers()))
	end)
end

function ToolSystem.AddPlayer(player: Player)
	publishYield()
	if states[player] then
		return
	end
	local st: State = {
		Owned = {}, Levels = {}, Holding = false, Pending = false, Aim = Vector3.new(0, 0, -1), LastAim = 0,
		NextPulse = 0, Credit = 0, TickAt = 0, LastFull = 0, Events = 0, WindowAt = 0, Streaming = false, Held = {}, EyeAt = 0, WantAt = 0,
		DiceRolls = {}, DiceIndex = 1,
	}
	states[player] = st
	-- back within Economy.RejoinSeconds: the tools it owned (Economy v5, user 2026-11-16)
	local saved = RejoinCache.Take(player.UserId, "Tools")
	if typeof(saved) == "table" then
		for id, owned in saved do
			if owned == true and ToolConfig.ById[id] then
				st.Owned[id] = true
			end
		end
	end
	publish(player, st)
	fillDice(st)
	publishDice(player, st)
	player:SetAttribute("ToolStream", false)
	player.CharacterAdded:Connect(function(character)
		-- the equipped tool goes back in the hand after a respawn
		character:WaitForChild("HumanoidRootPart", 10)
		character:WaitForChild("RightHand", 5)
		if states[player] == st then
			attach(player, st, LoopState.GetTool(player))
		end
	end)
	if player.Character then
		attach(player, st, LoopState.GetTool(player))
	end
	-- the hideout lobby (B, 2026-11-25): entering it takes the held model off (attach skips it while InLobby); leaving it
	-- through a pad (LobbyService.depart sets InLobby false after the move to the casino) puts the equipped tool back
	player:GetAttributeChangedSignal("InLobby"):Connect(function()
		if states[player] ~= st then
			return
		end
		st.Holding = false
		st.Pending = false
		st.Credit = 0
		setStreaming(player, st, false)
		attach(player, st, LoopState.GetTool(player))
	end)
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots) called with a leaving player's tools, before they are dropped
local leaveHook: ((Player, { string }?) -> ())? = nil
function ToolSystem.RemovePlayer(player: Player)
	publishYield()
	local st = states[player]
	if st then
		RejoinCache.Put(player.UserId, "Tools", table.clone(st.Owned))
		local hook = leaveHook -- (A, 2026-11-30) Systems/HeistSave keeps this for the leave save
		if hook then
			pcall(hook, player, ToolSystem.Export(player))
		end
		clearHeld(st)
	end
	states[player] = nil
end

-- The weapon slot (WeaponSystem, user 2026-11-16): while a weapon is out the collection tool is put away (no held
-- model, no collecting). It comes back as it was when the weapon goes away.
function ToolSystem.SetHidden(player: Player, hidden: boolean)
	local st = states[player]
	if not st or (st.Hidden == true) == hidden then
		return
	end
	st.Hidden = hidden
	st.Holding = false
	st.Pending = false
	st.Credit = 0
	setStreaming(player, st, false)
	attach(player, st, LoopState.GetTool(player))
end

-- which: a tool number (1 = Hand, 2-9) or a tool id. Returns true if equipped.
function ToolSystem.Equip(player: Player, which: unknown): boolean
	local st = states[player]
	if not st then
		return false
	end
	local id: string? = nil
	if typeof(which) == "number" then
		if which == 1 then
			id = HAND
		else
			local def = ToolConfig.ByNumber[which]
			id = if def then def.Id else nil
		end
	elseif typeof(which) == "string" and (which == HAND or ToolConfig.ById[which]) then
		id = which
	end
	if not id or not (owns(player, st, id) or (st.Lent ~= nil and st.Lent == id)) then
		return false
	end
	st.Holding = false
	st.Pending = false
	st.Credit = 0
	setStreaming(player, st, false)
	if LoopState.GetTool(player) ~= id then
		LoopState.SetTool(player, id)
		attach(player, st, id)
	end
	return true
end

-- the TOOLS window (RackShopService; until 2026-11-17 the rack prompt): buy (tokens) or, if owned, equip
function ToolSystem.BuyOrEquip(player: Player, id: unknown)
	local st = states[player]
	if not st or typeof(id) ~= "string" then
		return
	end
	local def = ToolConfig.ById[id]
	if not def then
		return
	end
	if owns(player, st, id) then
		if LoopState.GetTool(player) ~= id then
			ToolSystem.Equip(player, id)
			LoopState.Notify(player, def.Name .. " equipped", "good")
		else
			LoopState.Notify(player, def.Name .. " is already equipped", "info") -- (Agent A, 2026-11-22: it was silent)
		end
		return
	end
	-- Black Market gear (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): first unlocked with gems in the lobby
	if def.BlackMarket and not (require(script.Parent.GearSystem) :: any).Owns(player, id) then
		LoopState.Notify(player, string.format("Locked: unlock the %s in the lobby's Black Market first", def.Name), "bad:locked")
		return
	end
	-- Tools are bought in order (Agent A, user 2026-11-17: "no skipping from the first to the third or the last"): the
	-- tool before this one must be owned. Tool 2 follows the Hand, which everyone has.
	local before = ToolConfig.ByNumber[def.Number - 1]
	if before and not owns(player, st, before.Id) then
		LoopState.Notify(player, string.format("Locked: buy the %s first", before.Name), "bad:locked")
		return
	end
	if LoopState.PurchaseRefused(player, "Tool", id) then -- the tutorial (A, 2026-11-22)
		return
	end
	-- (B, 2026-12-18, record B-2026-12-18-rack-viewer) RACK V2: Roblox's window for this tool's INSTANT is open (the rack
	-- viewer): no token buy meanwhile, so one tool is never paid twice. Required here: MatchToolShop requires this module.
	if RACK_V2 then
		local okM, MatchToolShop = pcall(require, script.Parent:FindFirstChild("MatchToolShop") :: any)
		if okM and type(MatchToolShop) == "table" and MatchToolShop.IsPromptOpen(player, id) then
			LoopState.Notify(player, "Finish the Robux purchase first", "bad")
			return
		end
	end
	local cost = ShopPrice.For(player, def.Cost) -- VIP: 20% off (B, 2026-11-21)
	if not LoopState.TrySpendTokens(player, cost) then
		LoopState.Notify(player, string.format("Not enough tokens: %s costs %s", def.Name, Economy.Format(cost)), "bad:tokens")
		return
	end
	st.Owned[id] = true
	publish(player, st)
	ToolSystem.Equip(player, id)
	LoopState.Notify(player, string.format("%s bought! It is your tool now", def.Name), "good") -- one tool is carried (2026-11-19)
	toolFx:FireAllClients("Bought", player, id, {})
end

-- tools given for free (B, 2026-11-21, record B-2026-11-21-robux-shop-prices-perks: the VIP pass starts every heist with the
-- Lucky Die, and the ones before it so the order rule holds); equips `equip` if given. False if nothing was new.
function ToolSystem.Grant(player: Player, ids: { string }, equip: string?): boolean
	local st = states[player]
	if not st then
		return false
	end
	local new = false
	for _, id in ids do
		if ToolConfig.ById[id] and not st.Owned[id] then
			st.Owned[id] = true
			new = true
		end
	end
	if new then
		publish(player, st)
		if equip and st.Owned[equip] then
			ToolSystem.Equip(player, equip)
		end
	end
	return new
end

-- (Agent A, 2026-12-04, record A-2026-12-03-eight-item-list, item 7) MAX TOOL (Systems/MaxToolShop): a tool lent for a
-- while can be equipped like an owned one (Equip) but is never owned: not in ToolsOwned, not in Export, not in the
-- rejoin cache. id nil ends the lend (the caller puts another tool in hand first). False when there is no state here.
function ToolSystem.Lend(player: Player, id: string?): boolean
	local st = states[player]
	if not st or (id ~= nil and not ToolConfig.ById[id]) then
		return false
	end
	st.Lent = id
	return true
end

-- does the player own this tool (the Hand always; a lent tool never)
function ToolSystem.Owns(player: Player, id: string): boolean
	local st = states[player]
	return st ~= nil and owns(player, st, id)
end

-- a tool's current stats for a player (its upgrades included)
function ToolSystem.GetStats(player: Player, id: string): { [string]: number }
	return statsFor(player, id)
end

-- slot ids from a client message (its predicted picks): at most MAX_PICKS whole positive numbers
local function readPicks(picks: unknown): { number }?
	if typeof(picks) ~= "table" then
		return nil
	end
	local out: { number } = {}
	for i, id in picks :: { any } do
		if typeof(i) ~= "number" or i > MAX_PICKS then
			break
		end
		if typeof(id) == "number" and id == id and id % 1 == 0 and id >= 1 and id < 2 ^ 24 then
			table.insert(out, id)
		end
	end
	return out
end

-- action: "Press" | "Release" | "Aim" | "Pulse" | "Want"; aim: the camera direction (unit vector). Since 2026-11-13
-- (client prediction, Agent A) also eye: the client's head position; picks: the slot ids it shows flying; requestId:
-- echoed in the GrabFx answer to a "Pulse"; point: where a "Scoop" pulse's aim hit its pile.
function ToolSystem.Input(player: Player, action: unknown, aim: unknown, eye: unknown?, picks: unknown?, requestId: unknown?, point: unknown?)
	if player:GetAttribute("Downed") == true then -- (Agent A, 2026-11-22) a downed player waits for a revive
		return
	end
	if player:GetAttribute("InLobby") == true then -- (B, 2026-11-25) no heist tool is used in the hideout lobby
		return
	end
	-- (B, 2026-11-27, release review #11) only in the heist: not before the start (InGame), nor once out (Eliminated)
	if player:GetAttribute("InGame") ~= true or player:GetAttribute("Eliminated") == true then
		return
	end
	local st = states[player]
	if not st then
		return
	end
	local now = os.clock()
	if now - st.WindowAt >= 1 then
		st.WindowAt = now
		st.Events = 0
	end
	st.Events += 1
	local rid = if typeof(requestId) == "number" and requestId == requestId and requestId % 1 == 0 and math.abs(requestId) < 2 ^ 31
		then requestId
		else nil
	if st.Hidden then
		-- a weapon is out (WeaponSystem, 2026-11-16): the tool does nothing
		st.Holding = false
		st.Pending = false
		refusePicks(player, rid)
		return
	end
	if st.Events > MAX_EVENTS then
		refusePicks(player, rid)
		return
	end
	if typeof(aim) == "Vector3" and aim.X == aim.X and aim.Y == aim.Y and aim.Z == aim.Z and aim.Magnitude > 0.5 and aim.Magnitude < 2 then
		st.Aim = aim.Unit
		st.LastAim = now
	end
	if typeof(eye) == "Vector3" and eye.X == eye.X and eye.Y == eye.Y and eye.Z == eye.Z then
		local serverEye = body(player)
		if serverEye and (eye - serverEye).Magnitude <= EYE_TOLERANCE then
			st.Eye = eye
			st.EyeAt = now
		end
	end
	if action == "Press" then
		st.Holding = true
		st.Pending = true
		st.LastAim = now
		st.WantAt = now -- a stream waits for the client's picks before taking any by itself
	elseif action == "Release" then
		st.Holding = false
		if st.NextPulse - now > PRESS_EARLY then
			st.Pending = false
		end
	elseif action == "Pulse" then
		pulseRequest(player, st, readPicks(picks), rid, if typeof(point) == "Vector3" then point else nil)
	elseif action == "Want" then
		streamWant(player, st, readPicks(picks))
	end
end

function ToolSystem.Step(dt: number)
	local now = os.clock()
	for player, st in states do
		local id = LoopState.GetTool(player)
		local def = ToolConfig.ById[id]
		if not def or st.Hidden then
			st.Holding = false
			st.Pending = false
			setStreaming(player, st, false)
			continue
		end
		if st.Holding and now - st.LastAim > AIM_TIMEOUT then
			st.Holding = false
			st.Pending = false
		end
		local s = statsFor(player, id)
		if def.Mode == "Stream" then
			setStreaming(player, st, st.Holding)
			if st.Holding then
				streamTick(player, st, def, s, dt, now)
			else
				st.Credit = 0
			end
		end
		-- pulses (pulse, dice, chain) come from the client's "Pulse" request with its predicted picks (pulseRequest)
	end
end

-- (Agent A, 2026-11-30, record A-2026-11-30-quit-points-data-safety, heist save slots): Systems/HeistSave only
function ToolSystem.SetLeaveHook(fn: ((Player, { string }?) -> ())?)
	leaveHook = fn
end
-- the tools a player owns, as a sorted list of ids (nil: no state here); put back with Grant and Equip
function ToolSystem.Export(player: Player): { string }?
	local st = states[player]
	if not st then
		return nil
	end
	local ids: { string } = {}
	for id, owned in st.Owned do
		if owned then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

return ToolSystem
