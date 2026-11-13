--!strict
-- Vault money mountain: a 3D grid of slots built from ReplicatedStorage.Assets.MoneyBundle / GoldBar.
-- Each slot holds a $ value: banknote bundles are worth LoopConfig.BundleValue; gold bars (LoopConfig.Gold)
-- fill a seeded share of the slots, more likely deeper inside, and are worth Gold.Value.
-- Diamonds (LoopConfig.Diamond) work the same way: rarer, deeper, worth Diamond.Value (part "Diamond").
-- Vault money == sum of the values of the slots still present.
-- Shape: a soft bell, height(r) = Height * exp(-(r / Spread)^2) cut at Radius; Spread is solved so the
-- mountain holds exactly Mountain.TotalBundles slots.
-- Placement is messy on purpose: random yaw, a lean that follows the slope, random tilt and offsets.
-- Only slots near the surface (exposed, or directly under/next to an exposed one) get a MeshPart, so
-- the pile looks solid without gaps while most of it stays virtual. Removing a slot reveals more.
-- A slot is grabbable when it is exposed and taking it leaves nothing above without support.
-- Parts ("Bundle" / "GoldBar") carry attributes Slot (id) and Grabbable (bool) for clients.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local LoopState = require(script.Parent.LoopState)

local VaultSystem = {}

local M = LoopConfig.Mountain
local VALUE = LoopConfig.BundleValue
local G = LoopConfig.Gold
local DIA = LoopConfig.Diamond

-- Slot data, indexed by slot id.
local slotCFrame: { CFrame } = {}
local slotValue: { number } = {}
local slotGold: { boolean } = {}
local slotDiamond: { boolean } = {}
local slotDepth: { number } = {}
local present: { boolean } = {}
local parts: { [number]: BasePart } = {}
local above: { { number } } = {}
local below: { { number } } = {}
local side: { { number } } = {}
local slotCount = 0
local presentCount = 0
local removedStack: { number } = {} -- grabbed slots, most recent last (used to restore money)

local template: BasePart
local goldTemplate: BasePart
local diamondTemplate: BasePart
local mountainFolder: Folder
local grabCredit: { [Player]: { Tokens: number, At: number } } = {} -- grab cooldown as a small token bucket (see Grab)

type Layer = { CellX: number, CellZ: number, Offset: number, Map: { [number]: number }, Y: number }

local function key(i: number, j: number): number
	return (i + 1000) * 4000 + (j + 1000)
end

local function isExposed(id: number): boolean
	if not present[id] then
		return false
	end
	local ups = above[id]
	if #ups == 0 or #side[id] < 4 then
		return true
	end
	for _, a in ups do
		if not present[a] then
			return true
		end
	end
	for _, s in side[id] do
		if not present[s] then
			return true
		end
	end
	return false
end

-- Exposed, or right under / beside an exposed slot: drawn so the messy surface shows no holes.
local function isVisible(id: number): boolean
	if not present[id] then
		return false
	end
	if isExposed(id) then
		return true
	end
	for _, n in above[id] do
		if isExposed(n) then
			return true
		end
	end
	for _, n in side[id] do
		if isExposed(n) then
			return true
		end
	end
	return false
end

local function isGrabbable(id: number): boolean
	if not isExposed(id) then
		return false
	end
	for _, a in above[id] do
		if present[a] then
			-- taking this slot must leave every slot above it with some support (nothing floats)
			local support = 0
			for _, b in below[a] do
				if b ~= id and present[b] then
					support += 1
				end
			end
			if support == 0 then
				return false
			end
		end
	end
	return true
end

-- the Grabbable value last written on each part (Agent A, 2026-11-13, performance audit): a refresh that does not
-- change it no longer calls SetAttribute (only refresh writes this attribute)
local grabbableShown: { [number]: boolean } = {}

local function refresh(id: number)
	local visible = isVisible(id)
	local part = parts[id]
	if visible and not part then
		local newPart = (if slotDiamond[id] then diamondTemplate elseif slotGold[id] then goldTemplate else template):Clone()
		newPart.Name = if slotDiamond[id] then "Diamond" elseif slotGold[id] then "GoldBar" else "Bundle"
		newPart.CFrame = slotCFrame[id]
		newPart:SetAttribute("Slot", id)
		local grabbable = isGrabbable(id)
		grabbableShown[id] = grabbable
		newPart:SetAttribute("Grabbable", grabbable)
		newPart.Parent = mountainFolder
		parts[id] = newPart
	elseif not visible and part then
		part:Destroy()
		parts[id] = nil
		grabbableShown[id] = nil
	elseif part then
		local grabbable = isGrabbable(id)
		if grabbableShown[id] ~= grabbable then
			grabbableShown[id] = grabbable
			part:SetAttribute("Grabbable", grabbable)
		end
	end
end

-- Visibility reaches two steps and grabbability depends on shared supports, so refresh a 2-step
-- neighbourhood of a changed slot.
-- Several slots at once (Agent A, 2026-11-13, performance audit): the union of their neighbourhoods, each slot refreshed
-- once. A slot's look and grabbability depend only on slots within 2 steps (the relation is symmetric), so refreshing
-- the union after all the changes gives exactly the state that refreshing after each change gave.
local function refreshAroundAll(ids: { number })
	local seen: { [number]: boolean } = {}
	local ring: { number } = {}
	for _, id in ids do
		if not seen[id] then
			seen[id] = true
			table.insert(ring, id)
		end
	end
	for _ = 1, 2 do
		local nextRing = {}
		for _, n in ring do
			for _, list in { above[n], below[n], side[n] } do
				for _, m in list do
					if not seen[m] then
						seen[m] = true
						table.insert(nextRing, m)
					end
				end
			end
		end
		ring = nextRing
	end
	for n in seen do
		refresh(n)
	end
end

local function refreshAround(id: number)
	local seen: { [number]: boolean } = { [id] = true }
	local ring = { id }
	for _ = 1, 2 do
		local nextRing = {}
		for _, n in ring do
			for _, list in { above[n], below[n], side[n] } do
				for _, m in list do
					if not seen[m] then
						seen[m] = true
						table.insert(nextRing, m)
					end
				end
			end
		end
		ring = nextRing
	end
	for n in seen do
		refresh(n)
	end
end

type Candidate = { K: number, I: number, J: number, X: number, Z: number, R: number }

local function layerGrid(k: number, size: Vector3): (number, number, number)
	local rotated = k % 2 == 1
	local cellX = if rotated then size.Z else size.X
	local cellZ = if rotated then size.X else size.Z
	local offset = if k % 4 >= 2 then 0.5 else 0
	return cellX, cellZ, offset
end

-- Radius of the bell at height y for a given spread (0 above the peak).
local function radiusAt(y: number, spread: number): number
	if y >= M.Height then
		return 0
	end
	return math.min(M.Radius, spread * math.sqrt(math.log(M.Height / y)))
end

local function collectCandidates(spread: number, size: Vector3, list: { Candidate }?): number
	local count = 0
	local layerCount = math.floor(M.Height / M.LayerHeight)
	for k = 0, layerCount - 1 do
		local radius = radiusAt((k + 0.5) * M.LayerHeight, spread)
		if radius > 0 then
			local cellX, cellZ, offset = layerGrid(k, size)
			local ni = math.ceil(radius / cellX) + 1
			local nj = math.ceil(radius / cellZ) + 1
			for i = -ni, ni do
				for j = -nj, nj do
					local x = (i + offset) * cellX
					local z = (j + offset) * cellZ
					local r = math.sqrt(x * x + z * z)
					if r <= radius then
						count += 1
						if list then
							table.insert(list, { K = k, I = i, J = j, X = x, Z = z, R = r })
						end
					end
				end
			end
		end
	end
	return count
end

local function solveSpread(size: Vector3): number
	local lo, hi = 1, M.Radius * 4
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		if collectCandidates(mid, size, nil) >= M.TotalBundles then
			hi = mid
		else
			lo = mid
		end
	end
	return hi
end

local function buildSlots(origin: Vector3)
	local rng = Random.new(M.Seed)
	local size = template.Size
	local spread = solveSpread(size)
	local candidates: { Candidate } = {}
	collectCandidates(spread, size, candidates)

	-- trim any excess from the very top so the count is exact
	local excess = #candidates - M.TotalBundles
	if excess > 0 then
		local order = table.clone(candidates)
		table.sort(order, function(a, b)
			if a.K ~= b.K then
				return a.K > b.K
			end
			return a.R > b.R
		end)
		local drop: { [Candidate]: boolean } = {}
		for n = 1, excess do
			drop[order[n]] = true
		end
		local kept = {}
		for _, c in candidates do
			if not drop[c] then
				table.insert(kept, c)
			end
		end
		candidates = kept
	end

	local layers: { [number]: Layer } = {}
	for _, c in candidates do
		local layer = layers[c.K]
		if not layer then
			local cellX, cellZ, offset = layerGrid(c.K, size)
			layer = { CellX = cellX, CellZ = cellZ, Offset = offset, Map = {}, Y = origin.Y + (c.K + 0.5) * M.LayerHeight }
			layers[c.K] = layer
		end
		slotCount += 1
		local id = slotCount
		layer.Map[key(c.I, c.J)] = id

		-- messy placement: lean with the bell's slope, random yaw, tilt and offsets
		local h = M.Height * math.exp(-(c.R / spread) ^ 2)
		local slope = math.atan(2 * c.R / (spread * spread) * h) * M.SlopeTilt
		local lean = CFrame.new()
		if c.R > 0.01 then
			local tangent = Vector3.new(c.Z / c.R, 0, -c.X / c.R)
			lean = CFrame.fromAxisAngle(tangent, slope)
		end
		local tilt = math.rad(M.TiltJitter)
		local pos = Vector3.new(
			origin.X + c.X + rng:NextNumber(-M.PosJitter, M.PosJitter),
			layer.Y + rng:NextNumber(-M.LiftJitter, M.LiftJitter),
			origin.Z + c.Z + rng:NextNumber(-M.PosJitter, M.PosJitter)
		)
		slotCFrame[id] = CFrame.new(pos)
			* lean
			* CFrame.Angles(rng:NextNumber(-tilt, tilt), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-tilt, tilt))
		present[id] = true
		slotDepth[id] = math.max(0, h - (c.K + 0.5) * M.LayerHeight) / M.Height
		above[id] = {}
		below[id] = {}
		side[id] = {}
	end

	-- neighbours (grid adjacency, independent of the messy visual placement)
	local eps = 0.05
	for k, layer in layers do
		local upper = layers[k + 1]
		for packed, id in layer.Map do
			local i = packed // 4000 - 1000
			local j = packed % 4000 - 1000
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local n = layer.Map[key(i + d[1], j + d[2])]
				if n then
					table.insert(side[id], n)
				end
			end
			if upper then
				local x = (i + layer.Offset) * layer.CellX
				local z = (j + layer.Offset) * layer.CellZ
				local i0 = math.floor((x - layer.CellX / 2) / upper.CellX - upper.Offset - 0.5)
				local i1 = math.ceil((x + layer.CellX / 2) / upper.CellX - upper.Offset + 0.5)
				local j0 = math.floor((z - layer.CellZ / 2) / upper.CellZ - upper.Offset - 0.5)
				local j1 = math.ceil((z + layer.CellZ / 2) / upper.CellZ - upper.Offset + 0.5)
				for ui = i0, i1 do
					for uj = j0, j1 do
						local u = upper.Map[key(ui, uj)]
						if u then
							local ux = (ui + upper.Offset) * upper.CellX
							local uz = (uj + upper.Offset) * upper.CellZ
							if math.abs(ux - x) < (upper.CellX + layer.CellX) / 2 - eps
								and math.abs(uz - z) < (upper.CellZ + layer.CellZ) / 2 - eps
							then
								table.insert(above[id], u)
								table.insert(below[u], id)
							end
						end
					end
				end
			end
		end
	end

	-- gold: exact seeded count, weighted towards deeper slots (weighted sampling without replacement)
	for id = 1, slotCount do
		slotValue[id] = VALUE
		slotGold[id] = false
		slotDiamond[id] = false
	end
	-- weighted sampling without replacement (Efraimidis-Spirakis), seeded; skips already-taken slots
	local function pick(count: number, depthBias: number, seed: number, mark: (number) -> ())
		local rng = Random.new(seed)
		local keys = table.create(slotCount)
		for id = 1, slotCount do
			if not slotGold[id] and not slotDiamond[id] then
				local weight = 1 + depthBias * slotDepth[id]
				table.insert(keys, { Id = id, Key = rng:NextNumber() ^ (1 / weight) })
			end
		end
		table.sort(keys, function(a, b)
			return a.Key > b.Key
		end)
		for n = 1, math.min(count, #keys) do
			mark(keys[n].Id)
		end
	end
	pick(math.floor(slotCount * DIA.Share + 0.5), DIA.DepthBias, M.Seed + 11, function(id)
		slotDiamond[id] = true
		slotValue[id] = DIA.Value
	end)
	pick(math.floor(slotCount * G.Share + 0.5), G.DepthBias, M.Seed + 7, function(id)
		slotGold[id] = true
		slotValue[id] = G.Value
	end)
	presentCount = slotCount
end

-- Builds the mountain and returns the total money it represents.
function VaultSystem.Init(casino: Folder): number
	local vaultFolder = casino:WaitForChild("Vault")
	local floor = vaultFolder:WaitForChild("VaultFloor") :: BasePart
	local center = floor:WaitForChild("MountainCenter") :: Attachment
	local assets = ReplicatedStorage:WaitForChild("Assets")
	template = assets:WaitForChild("MoneyBundle") :: BasePart
	goldTemplate = assets:WaitForChild("GoldBar") :: BasePart
	diamondTemplate = assets:WaitForChild("Diamond") :: BasePart

	if LoopConfig.MachineCapacity % VALUE ~= 0 then
		warn("[VaultSystem] MachineCapacity should be a multiple of BundleValue")
	end
	for _, level in LoopConfig.BagLevels do
		if level.Capacity % VALUE ~= 0 then
			warn("[VaultSystem] bag capacities should be multiples of BundleValue")
		end
	end

	local folder = Instance.new("Folder")
	folder.Name = "Mountain"
	folder.Parent = vaultFolder
	mountainFolder = folder

	local origin = center.WorldPosition + Vector3.new(0, floor.Size.Y / 2 - center.Position.Y, 0)
	buildSlots(origin)
	local built = 0
	for id = 1, slotCount do
		if isVisible(id) then
			refresh(id)
			built += 1
			if built % 400 == 0 then
				task.wait()
			end
		end
	end
	local total = 0
	for id = 1, slotCount do
		total += slotValue[id]
	end
	return total
end

function VaultSystem.GetMountainFolder(): Folder
	return mountainFolder
end

-- Nearest grabbable, in-reach slots to `startId` (inclusive) that fit in `budget` (free bag spots),
-- walking the neighbour graph. The start slot may already be gone (another player was faster): its
-- neighbours are used instead. `eye` is the player's head position.
-- bag spots a slot takes (the bag holds items, not money: user 2026-11-12)
local function slotSpots(id: number): number
	return if slotDiamond[id] then LoopState.ItemSpots("Diamond") elseif slotGold[id] then LoopState.ItemSpots("Gold") else 1
end

local function collectBundles(startId: number, count: number, eye: Vector3, budget: number, range: number): { number }
	local result: { number } = {}
	local queue = { startId }
	local seen: { [number]: boolean } = { [startId] = true }
	local head = 1
	while head <= #queue and #result < count and head <= 300 do
		local id = queue[head]
		head += 1
		if parts[id] and isGrabbable(id) and slotSpots(id) <= budget
			and (slotCFrame[id].Position - eye).Magnitude <= range + 2
		then
			table.insert(result, id)
			budget -= slotSpots(id)
		end
		for _, list in { side[id], above[id], below[id] } do
			for _, n in list do
				if not seen[n] then
					seen[n] = true
					table.insert(queue, n)
				end
			end
		end
	end
	return result
end

-- a slot taken: gone at once (later checks in the same take see it); the caller refreshes the neighbourhoods
-- (refreshAroundAll) once all the slots of that take are gone
local function markRemoved(id: number)
	present[id] = false
	presentCount -= 1
	table.insert(removedStack, id)
end

-- Validated grab request from a client. Returns the taken CFrames and their kinds ("Cash" / "Gold" / "Diamond").
local GRAB_EARLY = 0.2 -- seconds of client/server jitter tolerated on the grab cooldown
-- The cooldown is a small token bucket: one grab per cooldown in the long run, but up to GRAB_BURST requests may arrive
-- together. After a network hiccup the client's grabs (sent on time) reach the server bunched; refusing them made the
-- client's predicted pickups go back on the pile (user 2026-11-12, the "+N" going back down).
local GRAB_BURST = 3

-- `extra`: the other slots the client predicted for a multi-grab (Bigger Grab). Each one is validated (grabbable, near the
-- aimed slot, in reach, fits the bag); the rest are picked by the server as before. This keeps client and server in sync.
local EXTRA_RADIUS = 3.7
function VaultSystem.Grab(player: Player, slotId: unknown, extra: unknown?): ({ CFrame }?, { string }?)
	if LoopState.IsCompleted() then
		return nil
	end
	-- the Hand grabs only while it is the equipped tool (Agent B, 2026-11-12: tools 2-9 collect through ToolSystem)
	if LoopState.GetTool(player) ~= LoopConfig.Upgrades.DefaultTool then
		return nil
	end
	if typeof(slotId) ~= "number" or slotId ~= slotId or slotId % 1 ~= 0 or slotId < 1 or slotId > slotCount then
		return nil
	end
	local now = os.clock()
	-- cooldown and reach come from the player's equipped tool and its upgrades
	local cooldown = math.max(0.05, LoopState.GetStat(player, "GrabCooldown", LoopConfig.GrabCooldown))
	local credit = grabCredit[player]
	if not credit then
		credit = { Tokens = GRAB_BURST, At = now }
		grabCredit[player] = credit
	end
	credit.Tokens = math.min(GRAB_BURST, credit.Tokens + (now - credit.At) / cooldown) -- one token per cooldown
	credit.At = now
	-- network jitter: a grab may also arrive up to GRAB_EARLY s early (the bucket then dips a little below zero)
	if credit.Tokens < 1 - math.min(GRAB_EARLY, cooldown * 0.4) / cooldown then
		return nil
	end
	local data = LoopState.GetPlayer(player)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not data or not character or not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local id = slotId :: number
	-- reach is measured from the head (first-person eye point), with a little latency tolerance
	local head = character:FindFirstChild("Head")
	local eye = if head and head:IsA("BasePart") then head.Position else root.Position
	-- the aimed slot must be in reach; the slots actually taken are the nearest grabbable ones to it
	local range = LoopState.GetStat(player, "GrabRange", LoopConfig.GrabRange)
	if (eye - slotCFrame[id].Position).Magnitude > range + 2 then
		return nil
	end
	credit.Tokens -= 1

	local free = LoopState.GetBagFree(player)
	if free < 1 then
		LoopState.Notify(player, "Bag full: take it to a burn machine")
		return nil
	end
	local perGrab = player:GetAttribute("GrabBundles")
	local count = if typeof(perGrab) == "number" then perGrab else LoopConfig.GrabBundles
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	local money = 0
	local items = { Cash = 0, Gold = 0, Diamond = 0 }
	local chosen: { number } = {}
	local chosenSet: { [number]: boolean } = {}
	local left = free
	local function choose(n: number)
		chosenSet[n] = true
		left -= slotSpots(n)
		table.insert(chosen, n)
	end
	if parts[id] and isGrabbable(id) and slotSpots(id) <= left then
		choose(id)
		if typeof(extra) == "table" then
			for _, e in extra :: { any } do
				if #chosen >= count then
					break
				end
				if typeof(e) == "number" and e == e and e % 1 == 0 and e >= 1 and e <= slotCount and not chosenSet[e]
					and parts[e] and isGrabbable(e) and slotSpots(e) <= left
					and (slotCFrame[e].Position - slotCFrame[id].Position).Magnitude <= EXTRA_RADIUS
					and (slotCFrame[e].Position - eye).Magnitude <= range + 2
				then
					choose(e)
				end
			end
		end
	end
	if #chosen < count then
		for _, n in collectBundles(id, count + #chosen, eye, left, range) do
			if #chosen >= count then
				break
			end
			if not chosenSet[n] and slotSpots(n) <= left then
				choose(n)
			end
		end
	end
	for _, n in chosen do
		taken[#taken + 1] = slotCFrame[n]
		kinds[#kinds + 1] = if slotDiamond[n] then "Diamond" elseif slotGold[n] then "Gold" else "Cash"
		money += slotValue[n]
		items[kinds[#kinds]] += 1
		markRemoved(n)
	end
	refreshAroundAll(chosen)
	if #taken == 0 then
		LoopState.Notify(player, "Bag full: take it to a burn machine")
		return nil
	end
	LoopState.TakeFromVault(player, items)
	if LoopState.GetVault() <= 0 then
		LoopState.Notify(player, "The vault is empty")
	end
	return taken, kinds
end

-- Tools 2-9 (Agent B, 2026-11-12, ToolSystem): takes up to `maxCount` of the given slots, in the given order, for one
-- player. ToolSystem has already checked reach and the tool's area; each slot is re-checked here (still there,
-- grabbable, fits the bag). Same accounting as Grab. Returns the CFrames and kinds actually taken (empty if none).
function VaultSystem.TakeSlots(player: Player, ids: { number }, maxCount: number): ({ CFrame }, { string })
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	if LoopState.IsCompleted() or maxCount < 1 then
		return taken, kinds
	end
	local left = LoopState.GetBagFree(player)
	local items = { Cash = 0, Gold = 0, Diamond = 0 }
	local removed: { number } = {}
	for _, id in ids do
		if #taken >= maxCount or left < 1 then
			break
		end
		if typeof(id) == "number" and id == id and id % 1 == 0 and id >= 1 and id <= slotCount
			and parts[id] and isGrabbable(id) and slotSpots(id) <= left
		then
			left -= slotSpots(id)
			local kind = if slotDiamond[id] then "Diamond" elseif slotGold[id] then "Gold" else "Cash"
			taken[#taken + 1] = slotCFrame[id]
			kinds[#kinds + 1] = kind
			items[kind] += 1
			markRemoved(id)
			table.insert(removed, id)
		end
	end
	refreshAroundAll(removed)
	if #taken > 0 then
		LoopState.TakeFromVault(player, items)
		if LoopState.GetVault() <= 0 then
			LoopState.Notify(player, "The vault is empty")
		end
	end
	return taken, kinds
end

-- Puts `amount` money back on the mountain (most recently grabbed slots first), e.g. when a player
-- leaves with a full bag. Slots worth more than what is left to restore are skipped.
function VaultSystem.Restore(amount: number)
	local remaining = amount
	local index = #removedStack
	while remaining > 0 and index >= 1 do
		local id = removedStack[index]
		if slotValue[id] <= remaining then
			table.remove(removedStack, index)
			present[id] = true
			presentCount += 1
			remaining -= slotValue[id]
			refreshAround(id)
		end
		index -= 1
	end
	if remaining > 0 then
		warn(string.format("[VaultSystem] could not put $%d back on the mountain (no matching grabbed slots)", remaining))
	end
end

function VaultSystem.RemovePlayer(player: Player)
	grabCredit[player] = nil
end

-- Debug/test helper.
function VaultSystem.Stats(): { [string]: number }
	local instantiated, grabbable, goldParts = 0, 0, 0
	for id, part in parts do
		instantiated += 1
		if isGrabbable(id) then
			grabbable += 1
		end
		if slotGold[id] then
			goldParts += 1
		end
	end
	local gold, goldPresent, value, diamonds, diamondParts = 0, 0, 0, 0, 0
	for id in parts do
		if slotDiamond[id] then
			diamondParts += 1
		end
	end
	for id = 1, slotCount do
		if slotDiamond[id] then
			diamonds += 1
		end
		if slotGold[id] then
			gold += 1
			if present[id] then
				goldPresent += 1
			end
		end
		if present[id] then
			value += slotValue[id]
		end
	end
	return {
		Slots = slotCount,
		Present = presentCount,
		Parts = instantiated,
		Grabbable = grabbable,
		Gold = gold,
		GoldPresent = goldPresent,
		GoldParts = goldParts,
		PresentValue = value,
		Diamonds = diamonds,
		DiamondParts = diamondParts,
	}
end

return VaultSystem
