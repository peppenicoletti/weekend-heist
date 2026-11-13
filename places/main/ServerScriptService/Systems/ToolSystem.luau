--!strict
-- ToolSystem (Agent B, 2026-11-12): server side of the collection tools 2-9 (ReplicatedStorage.Shared.Tools.ToolConfig).
-- The server is authoritative; the client only reports press / release / aim direction (ToolService remotes).
-- This module owns:
--   * ownership (bought with tokens at the TOOLS rack; Studio dev accounts own them all) and equipping
--     (LoopState.SetTool; the Hand is tool 1 and always owned),
--   * the held placeholder model on the character (welded to the right hand; the industrial vacuum's pack on the back),
--   * collection: the tool's area is tested from the HEAD along the aim (shapes below), with the cooldown / rate and the
--     bag space checked here; VaultSystem.TakeSlots re-checks every slot and does the accounting. Pickups go to all
--     clients through GrabFx (A's MountainGrab draws the flyers, sounds and "+N"; at most 10 items per event),
--   * ToolFx events for the effects everyone sees: "Pulse" (area), "Dice" (roll), "Throw" + "Wave" (chain), "Bought".
-- Levels (future upgrades): per player and tool, 1 by default. ToolSystem.SetLevel is the hook for the Upgrade window.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local ToolConfig = require(ReplicatedStorage.Shared.Tools.ToolConfig)
local ToolModels = require(ReplicatedStorage.Shared.Tools.ToolModels)
local LoopState = require(script.Parent.LoopState)
local VaultSystem = require(script.Parent.VaultSystem)

local HAND = LoopConfig.Upgrades.DefaultTool
local IS_STUDIO = RunService:IsStudio()
local STREAM_TICK = 0.1 -- seconds between two takes of a stream tool
local PRESS_EARLY = 0.25 -- a tap this early still pulses once the cooldown ends
local AIM_TIMEOUT = 2.5 -- a held button with no aim update for this long is released (client gone / frozen)
local MAX_EVENTS = 40 -- ToolUse events accepted per player per second
local BATCH = 10 -- GrabFx items per event (MountainGrab draws at most 10)
local BATCH_GAP = 0.07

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

-- A tool's stats with this player's upgrade levels (user 2026-11-13: every tool can be upgraded). The levels live in
-- LoopState (bought through A's UpgradeSystem, ladders from ToolConfig merged into LoopConfig). In Studio the
-- ReplicatedStorage attribute DevToolLevel forces one level on every upgrade, for testing.
local statsCache: { [string]: { [string]: number } } = {}
local function statsFor(player: Player, id: string): { [string]: number }
	local def = ToolConfig.ById[id]
	if not def then
		return {}
	end
	local dev = if IS_STUDIO then ReplicatedStorage:GetAttribute("DevToolLevel") else nil
	local levels: { [string]: number } = {}
	local key = id
	for _, up in def.Upgrades do
		local lv = if typeof(dev) == "number" then math.floor(dev) else LoopState.GetUpgradeLevel(player, up.Id)
		levels[up.Id] = lv
		key ..= ":" .. lv
	end
	local s = statsCache[key]
	if not s then
		s = ToolConfig.StatsFor(id, function(upId)
			return levels[upId] or 1
		end)
		statsCache[key] = s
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

local function grabbableIn(centre: Vector3, radius: number): { BasePart }
	local list = {}
	for _, p in workspace:GetPartBoundsInRadius(centre, radius, overlap) do
		if p:GetAttribute("Grabbable") == true and typeof(p:GetAttribute("Slot")) == "number" then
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

-- returns the slot ids (best first) and, for aimed shapes, the point on the pile
local function selectArea(def: ToolConfig.ToolDef, s: { [string]: number }, eye: Vector3, aim: Vector3, root: BasePart): ({ number }, Vector3?)
	local picks: { Pick } = {}
	local shape = def.Shape
	if shape == "Box" then
		local frame = CFrame.lookAt(eye, eye + aim)
		local reach, halfW, halfH = s.Reach, s.Width / 2, s.Height / 2
		for _, p in grabbableIn(eye + aim * (reach / 2), math.sqrt((reach / 2) ^ 2 + halfW ^ 2 + halfH ^ 2)) do
			local l = frame:PointToObjectSpace(p.Position)
			local f = -l.Z
			if f >= 0 and f <= reach and math.abs(l.X) <= halfW and math.abs(l.Y) <= halfH then
				table.insert(picks, { Id = p:GetAttribute("Slot") :: number, Score = f + math.abs(l.X) * 0.3 })
			end
		end
		return ordered(picks), nil
	elseif shape == "Scoop" then
		local hit = workspace:Raycast(eye, aim * s.Reach, pileRay)
		if not hit then
			return {}, nil
		end
		local at = hit.Position
		for _, p in grabbableIn(at, s.Radius) do
			local d = (p.Position - at).Magnitude
			if d <= s.Radius then
				table.insert(picks, { Id = p:GetAttribute("Slot") :: number, Score = d })
			end
		end
		return ordered(picks), at
	elseif shape == "Strip" then
		local flat = Vector3.new(aim.X, 0, aim.Z)
		if flat.Magnitude < 0.2 then
			flat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		end
		flat = flat.Unit
		local frame = CFrame.lookAt(eye, eye + flat)
		local len, halfW, down, up = s.Reach, s.Width / 2, s.Down, s.Up
		local centre = eye + flat * (len / 2) + Vector3.new(0, (up - down) / 2, 0)
		for _, p in grabbableIn(centre, math.sqrt((len / 2) ^ 2 + halfW ^ 2 + ((up + down) / 2) ^ 2)) do
			local l = frame:PointToObjectSpace(p.Position)
			local f = -l.Z
			if f >= 0 and f <= len and math.abs(l.X) <= halfW and l.Y >= -down and l.Y <= up then
				table.insert(picks, { Id = p:GetAttribute("Slot") :: number, Score = f })
			end
		end
		return ordered(picks), nil
	elseif shape == "Cone" then
		local cosA = math.cos(math.rad(s.Angle))
		for _, p in grabbableIn(eye, s.Reach) do
			local v = p.Position - eye
			local d = v.Magnitude
			if d > 0.01 and d <= s.Reach and aim:Dot(v / d) >= cosA then
				table.insert(picks, { Id = p:GetAttribute("Slot") :: number, Score = d })
			end
		end
		return ordered(picks), nil
	elseif shape == "Around" then
		local c = root.Position
		for _, p in grabbableIn(c, s.Radius) do
			local d = (p.Position - c).Magnitude
			if d <= s.Radius then
				table.insert(picks, { Id = p:GetAttribute("Slot") :: number, Score = d })
			end
		end
		return ordered(picks), nil
	end
	return {}, nil
end

----------------------------------------------------------------------------------------------------
-- Collection
----------------------------------------------------------------------------------------------------

-- pickups to every client through A's GrabFx (no request id: MountainGrab draws them as confirmed pickups)
local function sendPickups(player: Player, taken: { CFrame }, kinds: { string })
	local batch = 0
	for first = 1, #taken, BATCH do
		local cfs, kds = {}, {}
		for i = first, math.min(#taken, first + BATCH - 1) do
			table.insert(cfs, taken[i])
			table.insert(kds, kinds[i])
		end
		if batch == 0 then
			grabFx:FireAllClients(player, cfs, kds, nil)
		else
			task.delay(batch * BATCH_GAP, function()
				if player.Parent then
					grabFx:FireAllClients(player, cfs, kds, nil)
				end
			end)
		end
		batch += 1
	end
end

local function bagFull(player: Player, st: State): boolean
	if LoopState.GetBagFree(player) >= 1 then
		return false
	end
	local now = os.clock()
	if now - st.LastFull > 2 then
		st.LastFull = now
		LoopState.Notify(player, "Bag full: take it to a burn machine")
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
			for _, p in grabbableIn(pos, radius) do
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

local function pulse(player: Player, st: State, def: ToolConfig.ToolDef, s: { [string]: number })
	local eye, root = body(player)
	if not eye or not root or LoopState.IsCompleted() then
		return
	end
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
		roll = rng:NextInteger(1, 6)
		local pips = roll :: number
		-- DOUBLE DIE (user 2026-11-13): two dice roll together and their pips add up (2-12)
		if (s.Dice or 1) >= 2 then
			roll2 = rng:NextInteger(1, 6)
			pips += roll2 :: number
		end
		count = math.max(1, math.floor(pips * s.PerPip * s.Multiplier + 0.5))
	end
	local full = bagFull(player, st)
	local ids, at = selectArea(def, s, eye, st.Aim, root)
	local taken, kinds = {}, {}
	if not full then
		taken, kinds = VaultSystem.TakeSlots(player, ids, count)
		if #taken > 0 then
			sendPickups(player, taken, kinds)
		end
	end
	if roll then
		toolFx:FireAllClients("Dice", player, def.Id, { Roll = roll, Roll2 = roll2, Got = #taken, Hit = at })
	else
		toolFx:FireAllClients("Pulse", player, def.Id, { Eye = eye, Aim = st.Aim, Hit = at, Got = #taken })
	end
end

local function streamTick(player: Player, st: State, def: ToolConfig.ToolDef, s: { [string]: number }, dt: number, now: number)
	st.Credit = math.min(st.Credit + s.ItemsPerSecond * dt, s.ItemsPerSecond * STREAM_TICK * 2 + 1)
	if now < st.TickAt then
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

function ToolSystem.AddPlayer(player: Player)
	if states[player] then
		return
	end
	local st: State = {
		Owned = {}, Levels = {}, Holding = false, Pending = false, Aim = Vector3.new(0, 0, -1), LastAim = 0,
		NextPulse = 0, Credit = 0, TickAt = 0, LastFull = 0, Events = 0, WindowAt = 0, Streaming = false, Held = {},
	}
	states[player] = st
	publish(player, st)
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
end

function ToolSystem.RemovePlayer(player: Player)
	local st = states[player]
	if st then
		clearHeld(st)
	end
	states[player] = nil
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
	if not id or not owns(player, st, id) then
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

-- the TOOLS rack prompt: buy (tokens) or, if owned, equip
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
			LoopState.Notify(player, def.Name .. " equipped")
		end
		return
	end
	if not LoopState.TrySpendTokens(player, def.Cost) then
		LoopState.Notify(player, string.format("Not enough tokens: %s costs %d", def.Name, def.Cost))
		return
	end
	st.Owned[id] = true
	publish(player, st)
	ToolSystem.Equip(player, id)
	LoopState.Notify(player, string.format("%s bought! Press %d to equip it", def.Name, def.Number))
	toolFx:FireAllClients("Bought", player, id, {})
end

-- a tool's current stats for a player (its upgrades included)
function ToolSystem.GetStats(player: Player, id: string): { [string]: number }
	return statsFor(player, id)
end

-- action: "Press" | "Release" | "Aim"; aim: the camera direction (unit vector)
function ToolSystem.Input(player: Player, action: unknown, aim: unknown)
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
	if st.Events > MAX_EVENTS then
		return
	end
	if typeof(aim) == "Vector3" and aim.X == aim.X and aim.Y == aim.Y and aim.Z == aim.Z and aim.Magnitude > 0.5 and aim.Magnitude < 2 then
		st.Aim = aim.Unit
		st.LastAim = now
	end
	if action == "Press" then
		st.Holding = true
		st.Pending = true
		st.LastAim = now
	elseif action == "Release" then
		st.Holding = false
		if st.NextPulse - now > PRESS_EARLY then
			st.Pending = false
		end
	end
end

function ToolSystem.Step(dt: number)
	local now = os.clock()
	for player, st in states do
		local id = LoopState.GetTool(player)
		local def = ToolConfig.ById[id]
		if not def then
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
		elseif (st.Holding or st.Pending) and now >= st.NextPulse then
			st.Pending = false
			st.NextPulse = now + (s.Cooldown or s.Interval or 1)
			pulse(player, st, def, s)
		end
	end
end

return ToolSystem
