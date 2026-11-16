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
-- A slot is grabbable when it is exposed, every slot resting on it keeps a real support without it, and taking it leaves
-- no wall steeper than Mountain.MaxSlope (user 2026-11-13, like a sand pile: no digging straight down, nothing left
-- hanging in the air). See "Real support and slope limit" below.
-- A pick the client already shows flying also takes the items it alone still held up: they slide into the grab
-- (slidesWith), so what flies is what the server takes and nothing reappears on the pile (Agent A, 2026-11-13).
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

-- Real support and slope limit (Agent A, 2026-11-13; user: no banknotes left in mid-air, no digging straight down).
-- Support comes from the placed CFrames (random yaw, jitter, lean), not from the grid, so it matches what players see.
local COL = 1.5 -- studs: column cells of the surface height map used by the slope limit
local SLOPE_R = M.SlopeRadius or 3
local TAN_SLOPE = math.tan(math.rad(M.MaxSlope or 60))
local SLOPE_TOL = M.SlopeTolerance or 1
local SLOPE_MIN_D = 0.75 -- studs: closer items are the same spot within placement noise (overhangs are the support rule's job)
local SLOPE_DEPTH = SLOPE_R * TAN_SLOPE + SLOPE_TOL + 2 * M.LayerHeight -- deepest wall the limit lets a take leave
local SUPPORT_REACH = 2.3 -- studs: placed items whose centres are further apart cannot overlap
-- 9 footprint sample points per item: bit (a * 3 + b), a along the item's X (long) axis and b along Z, at -0.8, 0 and
-- +0.8 of the half extent. An item rests stably when its centre is on something, or when it is held at both ends of an axis.
local CENTRE_BIT = 0b000010000
local LOW_X, HIGH_X = 0b000000111, 0b111000000
local LOW_Z, HIGH_Z = 0b001001001, 0b100100100
local slotLayer: { number } = {}
local slotTop: { number } = {} -- top height of each placed item
local supp: { { number } } = {} -- items of the layer below that really sit under this one
local suppMask: { { number } } = {} -- parallel to supp: the footprint points each of them is under
local dep: { { number } } = {} -- the inverse of supp: items resting on this one
local loose: { [number]: boolean } = {} -- items without a stable support even in the full mountain (placement noise)
local colOf: { number } = {} -- column key of each slot (COL-stud cells on the placed centres)
local colPos: { number } = {} -- index of the slot in its column list
local colSlots: { [number]: { number } } = {} -- slots of each column, highest first
local colTop: { [number]: number } = {} -- index of the highest present slot of each column (past the end when empty)
local colRing: { { number } } = {} -- column offsets that can hold a slot within SLOPE_R of the centre cell
local colOriginX, colOriginZ = 0, 0
local initialLoose = 0
local buildSeconds, supportSeconds = 0, 0 -- server start cost of the mountain and of its support/column data

local template: BasePart
local goldTemplate: BasePart
local diamondTemplate: BasePart
local mountainFolder: Folder
local grabCredit: { [Player]: { Tokens: number, At: number } } = {} -- grab cooldown as a small token bucket (see Grab)

type Layer = { CellX: number, CellZ: number, Offset: number, Map: { [number]: number }, Y: number }

local function key(i: number, j: number): number
	return (i + 1000) * 4000 + (j + 1000)
end

local function stableMask(mask: number): boolean
	return bit32.band(mask, CENTRE_BIT) ~= 0
		or (bit32.band(mask, LOW_X) ~= 0 and bit32.band(mask, HIGH_X) ~= 0)
		or (bit32.band(mask, LOW_Z) ~= 0 and bit32.band(mask, HIGH_Z) ~= 0)
end

-- the footprint points of `id` covered by its present supporters (leaving `skip` out)
local function supportOf(id: number, skip: number?): number
	local mask = 0
	local masks = suppMask[id]
	for i, b in supp[id] do
		if b ~= skip and present[b] then
			mask = bit32.bor(mask, masks[i])
		end
	end
	return mask
end

-- `id` rests on something real (without `skip`): the vault floor for the bottom layer, else a stable support. An item
-- already loose in the full mountain only needs to touch something.
local function isSupported(id: number, skip: number?): boolean
	if slotLayer[id] == 0 then
		return true
	end
	local mask = supportOf(id, skip)
	return stableMask(mask) or (loose[id] == true and mask ~= 0)
end

local function columnOf(x: number, z: number): (number, number)
	return math.floor((x - colOriginX) / COL), math.floor((z - colOriginZ) / COL)
end

-- Slope limit: taking `id` must not leave a wall steeper than MaxSlope next to its spot. The surface around is the highest
-- present item of each column within SLOPE_R; the spot itself drops by one layer.
local function slopeOK(id: number): boolean
	local p = slotCFrame[id].Position
	local limit = slotTop[id] - M.LayerHeight + SLOPE_TOL
	local ci, cj = columnOf(p.X, p.Z)
	for _, off in colRing do
		local ck = key(ci + off[1], cj + off[2])
		local list = colSlots[ck]
		if list then
			local top = list[colTop[ck]]
			if top and top ~= id then
				local q = slotCFrame[top].Position
				local dx, dz = q.X - p.X, q.Z - p.Z
				local d = math.sqrt(dx * dx + dz * dz)
				if d >= SLOPE_MIN_D and d <= SLOPE_R and slotTop[top] > limit + d * TAN_SLOPE then
					return false
				end
			end
		end
	end
	return true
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
	-- what an exposed item rests on is drawn too, so nothing seems to hang over a hole (Agent A, 2026-11-13)
	for _, n in dep[id] do
		if isExposed(n) then
			return true
		end
	end
	return false
end

-- taking `id` leaves every item resting on it with a real support (nothing hangs in the air)
local function holdsNothingUp(id: number): boolean
	for _, a in dep[id] do
		if present[a] and not isSupported(a, id) then
			return false
		end
	end
	return true
end

local function isGrabbable(id: number): boolean
	return isExposed(id) and holdsNothingUp(id) and slopeOK(id)
end

-- the Grabbable value last written on each part (Agent A, 2026-11-13, performance audit): a refresh that does not
-- change it no longer calls SetAttribute (only refresh writes this attribute)
local grabbableShown: { [number]: boolean } = {}
-- when each part's Grabbable last turned false (Agent A, 2026-11-13): a client may have predicted it before it knew
local lockedAt: { [number]: number } = {}

local function refresh(id: number)
	local visible = isVisible(id)
	local part = parts[id]
	if visible and not part then
		local newPart = (if slotDiamond[id] then diamondTemplate elseif slotGold[id] then goldTemplate else template):Clone()
		newPart.Name = if slotDiamond[id] then "Diamond" elseif slotGold[id] then "GoldBar" else "Bundle"
		-- (Agent B, 2026-11-16, perf, record B-2026-11-16-world-events) no shadow: the vault is under the roof and far from
		-- the furnace's shadow light, so it never showed, while the shadow pass drew ~180k triangles a frame
		newPart.CastShadow = false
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
		lockedAt[id] = nil
	elseif part then
		local grabbable = isGrabbable(id)
		if grabbableShown[id] ~= grabbable then
			if not grabbable then
				lockedAt[id] = os.clock()
			end
			grabbableShown[id] = grabbable
			part:SetAttribute("Grabbable", grabbable)
		end
	end
end

-- A pick the player's client predicted, i.e. showed flying (Agent A, 2026-11-13, user: predicted banknotes came back on
-- the pile after an attack). The client's view lags one round trip and the other picks of the same take change what it
-- saw, so a slope lock newer than `grace` seconds does not stop it, and the items resting on it that it alone still held
-- up slide into the grab with it (then what rests on those), so nothing is left hanging. Returns those items (usually
-- none), or nil when it cannot be taken: hidden, slope-locked for longer, or more than SLIDE_MAX items would slide.
local SLIDE_MAX = 8
local function slidesWith(id: number, grace: number): { number }?
	if not isExposed(id) then
		return nil
	end
	if not slopeOK(id) then
		local at = lockedAt[id]
		if at == nil or os.clock() - at > grace then
			return nil
		end
	end
	local slide: { number } = {}
	local ok = true
	present[id] = false -- tried out, then put back
	local current, index = id, 0
	while true do
		for _, a in dep[current] do
			if present[a] and not isSupported(a) then
				if #slide >= SLIDE_MAX then
					ok = false
					break
				end
				present[a] = false
				table.insert(slide, a)
			end
		end
		index += 1
		if not ok or index > #slide then
			break
		end
		current = slide[index]
	end
	for _, a in slide do
		present[a] = true
	end
	present[id] = true
	return if ok then slide else nil
end

-- the predicted picks of the tools and the Hand (Stats): taken, items that slid along, and refused by reason
local predictedStats = { Taken = 0, Slid = 0, Hidden = 0, Slope = 0, Hanging = 0, Full = 0 }
local function noteRefused(id: number, grace: number)
	local at = lockedAt[id]
	if not parts[id] or not isExposed(id) then
		predictedStats.Hidden += 1
	elseif not slopeOK(id) and (at == nil or os.clock() - at > grace) then
		predictedStats.Slope += 1
	elseif not slidesWith(id, grace) then
		predictedStats.Hanging += 1
	else
		predictedStats.Full += 1 -- the bag or the tool's count
	end
end

-- about the player's round trip, with a margin
local function graceFor(player: Player): number
	local ok, ping = pcall(function()
		return player:GetNetworkPing()
	end)
	return math.clamp((if ok and typeof(ping) == "number" then ping else 0.2) * 1.5 + 0.15, 0.25, 1.5)
end

-- Visible items whose slope check may change when `id` goes or comes back: those of the columns around it, from just
-- above it down to the deepest wall the limit allows (Agent A, 2026-11-13).
local function addSlopeNeighbours(id: number, seen: { [number]: boolean })
	local p = slotCFrame[id].Position
	local ci, cj = columnOf(p.X, p.Z)
	local yMax = slotTop[id] + M.LayerHeight
	local yMin = slotTop[id] - SLOPE_DEPTH
	for _, off in colRing do
		local ck = key(ci + off[1], cj + off[2])
		local list = colSlots[ck]
		if list then
			for i = colTop[ck], #list do
				local s = list[i]
				local y = slotTop[s]
				if y < yMin then
					break
				end
				if y <= yMax and parts[s] then
					seen[s] = true
				end
			end
		end
	end
end

-- Visibility reaches two steps and grabbability depends on shared supports, so refresh a 2-step
-- neighbourhood of a changed slot (plus the slope neighbours above).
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
			for _, list in { above[n], below[n], side[n], supp[n], dep[n] } do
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
	for _, id in ids do
		addSlopeNeighbours(id, seen)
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
			for _, list in { above[n], below[n], side[n], supp[n], dep[n] } do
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
	addSlopeNeighbours(id, seen)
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

-- Real support and the column map (Agent A, 2026-11-13), from the placed CFrames. Runs once at server start (yields).
local function buildSupportAndColumns(layers: { [number]: Layer }, origin: Vector3)
	local sizes = { template.Size, goldTemplate.Size, diamondTemplate.Size }
	-- each placed item's footprint in the XZ plane: centre, unit axes, half extents (shortened by its tilt)
	local fx, fz, axX, axZ, azX, azZ, hx, hz = {}, {}, {}, {}, {}, {}, {}, {}
	for id = 1, slotCount do
		local cf = slotCFrame[id]
		local size = sizes[if slotDiamond[id] then 3 elseif slotGold[id] then 2 else 1]
		local xv, zv = cf.XVector, cf.ZVector
		local xl = math.max(1e-3, math.sqrt(xv.X * xv.X + xv.Z * xv.Z))
		local zl = math.max(1e-3, math.sqrt(zv.X * zv.X + zv.Z * zv.Z))
		local pos = cf.Position
		fx[id], fz[id] = pos.X, pos.Z
		axX[id], axZ[id] = xv.X / xl, xv.Z / xl
		azX[id], azZ[id] = zv.X / zl, zv.Z / zl
		hx[id], hz[id] = size.X / 2 * xl, size.Z / 2 * zl
		slotTop[id] = pos.Y + size.Y / 2
		supp[id], suppMask[id], dep[id] = {}, {}, {}
	end
	local reach2 = SUPPORT_REACH * SUPPORT_REACH
	local window = SUPPORT_REACH + 2 * M.PosJitter
	for k, layer in layers do
		local lower = layers[k - 1]
		if lower then
			for _, u in layer.Map do
				local x, z = fx[u] - origin.X, fz[u] - origin.Z
				local i0 = math.floor((x - window) / lower.CellX - lower.Offset)
				local i1 = math.ceil((x + window) / lower.CellX - lower.Offset)
				local j0 = math.floor((z - window) / lower.CellZ - lower.Offset)
				local j1 = math.ceil((z + window) / lower.CellZ - lower.Offset)
				local all = 0
				for i = i0, i1 do
					for j = j0, j1 do
						local b = lower.Map[key(i, j)]
						if b then
							local ddx, ddz = fx[b] - fx[u], fz[b] - fz[u]
							if ddx * ddx + ddz * ddz <= reach2 then
								-- which of u's 9 footprint points lie inside b's footprint
								local mask, bit = 0, 1
								for a = -1, 1 do
									for c = -1, 1 do
										local px = fx[u] + axX[u] * (a * 0.8 * hx[u]) + azX[u] * (c * 0.8 * hz[u]) - fx[b]
										local pz = fz[u] + axZ[u] * (a * 0.8 * hx[u]) + azZ[u] * (c * 0.8 * hz[u]) - fz[b]
										if math.abs(px * axX[b] + pz * axZ[b]) <= hx[b] and math.abs(px * azX[b] + pz * azZ[b]) <= hz[b] then
											mask += bit
										end
										bit *= 2
									end
								end
								if mask ~= 0 then
									table.insert(supp[u], b)
									table.insert(suppMask[u], mask)
									table.insert(dep[b], u)
									all = bit32.bor(all, mask)
								end
							end
						end
					end
				end
				if not stableMask(all) then
					loose[u] = true
					initialLoose += 1
				end
			end
			task.wait()
		end
	end
	-- column map: each slot in the COL-stud cell of its placed centre, highest first
	colOriginX, colOriginZ = origin.X, origin.Z
	for id = 1, slotCount do
		local ci, cj = columnOf(fx[id], fz[id])
		local ck = key(ci, cj)
		colOf[id] = ck
		local list = colSlots[ck]
		if not list then
			list = {}
			colSlots[ck] = list
		end
		table.insert(list, id)
	end
	for ck, list in colSlots do
		table.sort(list, function(a, b)
			return slotTop[a] > slotTop[b]
		end)
		for i, id in list do
			colPos[id] = i
		end
		colTop[ck] = 1
	end
	-- offsets of the cells that can hold an item within SLOPE_R of any point of the centre cell
	local n = math.ceil(SLOPE_R / COL) + 1
	for di = -n, n do
		for dj = -n, n do
			local gx = math.max(0, math.abs(di) - 1) * COL
			local gz = math.max(0, math.abs(dj) - 1) * COL
			if gx * gx + gz * gz <= SLOPE_R * SLOPE_R then
				table.insert(colRing, { di, dj })
			end
		end
	end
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
		slotLayer[id] = c.K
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
	local t0 = os.clock()
	buildSupportAndColumns(layers, origin)
	supportSeconds = os.clock() - t0
end

-- Builds the mountain and returns the total money it represents and its number of items.
function VaultSystem.Init(casino: Folder): (number, number)
	local vaultFolder = casino:WaitForChild("Vault")
	local floor = vaultFolder:WaitForChild("VaultFloor") :: BasePart
	local center = floor:WaitForChild("MountainCenter") :: Attachment
	local assets = ReplicatedStorage:WaitForChild("Assets")
	template = assets:WaitForChild("MoneyBundle") :: BasePart
	goldTemplate = assets:WaitForChild("GoldBar") :: BasePart
	diamondTemplate = assets:WaitForChild("Diamond") :: BasePart

	-- (Agent A, 2026-11-15) no check that capacities are multiples of BundleValue any more: bags and machines count items,
	-- one spot per item, so any BundleValue works (it is $2 since 2026-11-15)

	local folder = Instance.new("Folder")
	folder.Name = "Mountain"
	folder.Parent = vaultFolder
	mountainFolder = folder

	local origin = center.WorldPosition + Vector3.new(0, floor.Size.Y / 2 - center.Position.Y, 0)
	local started = os.clock()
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
	buildSeconds = os.clock() - started
	return total, slotCount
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
	LoopState.SetVaultItems(presentCount) -- the vault bar counts items (Agent A, 2026-11-13)
	table.insert(removedStack, id)
	-- the column's highest present item moves down past the removed ones (slope limit)
	local ck = colOf[id]
	local list = colSlots[ck]
	local t = colTop[ck]
	while t <= #list and not present[list[t]] do
		t += 1
	end
	colTop[ck] = t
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
	-- nor while a weapon is out (Agent B, 2026-11-16: WeaponSystem sets WeaponOut; the tool is put away meanwhile)
	if player:GetAttribute("WeaponOut") == true then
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
	local picked = 0 -- slots chosen as such; what slides along with a predicted one comes on top (Agent A, 2026-11-13)
	-- gone at once, so the later checks of this grab see it: two picks never leave a third hanging between them
	local function choose(n: number)
		chosenSet[n] = true
		left -= slotSpots(n)
		table.insert(chosen, n)
		markRemoved(n)
	end
	-- the aimed slot and the extras are what the client shows flying: honoured like the tools' predicted picks, with
	-- what slides along (slidesWith)
	local grace = graceFor(player)
	local function choosePredicted(n: number): boolean
		if not parts[n] or not present[n] then
			return false
		end
		local slide = slidesWith(n, grace)
		if not slide then
			return false
		end
		local spots = slotSpots(n)
		for _, a in slide do
			spots += slotSpots(a)
		end
		if spots > left then
			return false
		end
		choose(n)
		picked += 1
		for _, a in slide do
			choose(a)
		end
		return true
	end
	-- the extras go even when the aimed slot itself cannot (the client shows them all flying)
	local shown: { number } = { id }
	choosePredicted(id)
	if typeof(extra) == "table" then
		for _, e in extra :: { any } do
			if picked >= count then
				break
			end
			if typeof(e) == "number" and e == e and e % 1 == 0 and e >= 1 and e <= slotCount and not chosenSet[e]
				and (slotCFrame[e].Position - slotCFrame[id].Position).Magnitude <= EXTRA_RADIUS
				and (slotCFrame[e].Position - eye).Magnitude <= range + 2
			then
				table.insert(shown, e)
				choosePredicted(e)
			end
		end
	end
	predictedStats.Taken += picked
	predictedStats.Slid += #chosen - picked
	for _, n in shown do
		if present[n] then
			noteRefused(n, grace)
		end
	end
	if #chosen < count then
		for _, n in collectBundles(id, count + #chosen, eye, left, range) do
			if #chosen >= count then
				break
			end
			-- checked again: the slots chosen before it are gone now
			if not chosenSet[n] and slotSpots(n) <= left and isGrabbable(n) then
				choose(n)
			end
		end
	end
	for _, n in chosen do
		taken[#taken + 1] = slotCFrame[n]
		kinds[#kinds + 1] = if slotDiamond[n] then "Diamond" elseif slotGold[n] then "Gold" else "Cash"
		money += slotValue[n]
		items[kinds[#kinds]] += 1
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
-- predicted: the slots the client showed flying (Agent A, 2026-11-13). They go first, in up to 3 passes (one refused
-- because an item resting on it was still there is taken once that one has gone), each with the items that slide along
-- (slidesWith: extra, not counted in maxCount, listed right after the predicted ones); then the server's own fill, up
-- to maxCount items in all. The third result is how many items slid along.
function VaultSystem.TakeSlots(player: Player, ids: { number }, maxCount: number, predicted: { [number]: boolean }?): ({ CFrame }, { string }, number)
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	if LoopState.IsCompleted() or maxCount < 1 then
		return taken, kinds, 0
	end
	local left = LoopState.GetBagFree(player)
	local items = { Cash = 0, Gold = 0, Diamond = 0 }
	local removed: { number } = {}
	local grace = if predicted then graceFor(player) else 0
	local counted = 0 -- slots of `ids` taken (what slid along is not counted)
	local slidCF: { CFrame } = {}
	local slidKinds: { string } = {}
	local function take(id: number, cfs: { CFrame }, kds: { string })
		left -= slotSpots(id)
		local kind = if slotDiamond[id] then "Diamond" elseif slotGold[id] then "Gold" else "Cash"
		cfs[#cfs + 1] = slotCFrame[id]
		kds[#kds + 1] = kind
		items[kind] += 1
		markRemoved(id)
		table.insert(removed, id)
	end
	local function tryTake(id: number, isPredicted: boolean): boolean
		if not parts[id] or not present[id] or slotSpots(id) > left then
			return false
		end
		local slide: { number } = {}
		if isPredicted then
			local s = slidesWith(id, grace)
			if not s then
				return false
			end
			local spots = slotSpots(id)
			for _, a in s do
				spots += slotSpots(a)
			end
			if spots > left then
				return false
			end
			slide = s
		elseif not isGrabbable(id) then
			return false
		end
		take(id, taken, kinds)
		counted += 1
		for _, a in slide do
			take(a, slidCF, slidKinds)
		end
		return true
	end
	local first: { number } = {}
	local rest: { number } = {}
	local seen: { [number]: boolean } = {}
	for _, id in ids do
		if typeof(id) == "number" and id == id and id % 1 == 0 and id >= 1 and id <= slotCount and not seen[id] then
			seen[id] = true
			table.insert(if predicted and predicted[id] then first else rest, id)
		end
	end
	local pending = first
	for _ = 1, 3 do
		local retry: { number } = {}
		for _, id in pending do
			if counted >= maxCount or left < 1 then
				break
			end
			if not tryTake(id, true) and present[id] and parts[id] then
				table.insert(retry, id)
			end
		end
		if #retry == 0 or #retry == #pending or counted >= maxCount or left < 1 then
			break
		end
		pending = retry
	end
	predictedStats.Taken += counted
	predictedStats.Slid += #slidCF
	for _, id in first do
		if present[id] then
			noteRefused(id, grace)
		end
	end
	for i, cf in slidCF do
		taken[#taken + 1] = cf
		kinds[#kinds + 1] = slidKinds[i]
	end
	for _, id in rest do
		if #taken >= maxCount or left < 1 then
			break
		end
		tryTake(id, false)
	end
	refreshAroundAll(removed)
	if #taken > 0 then
		LoopState.TakeFromVault(player, items)
		if LoopState.GetVault() <= 0 then
			LoopState.Notify(player, "The vault is empty")
		end
	end
	return taken, kinds, #slidCF
end

-- Puts `amount` money back on the mountain (most recently grabbed slots first), e.g. when a player
-- leaves with a full bag. With `items` (the bag's items by kind) it puts back exactly those kinds and counts, so the
-- item counts stay right (Agent A, 2026-11-13); without it, slots worth more than what is left to restore are skipped.
function VaultSystem.Restore(amount: number, items: { [string]: number }?)
	local remaining = amount
	local want = if items then table.clone(items) else nil
	-- two passes: an item skipped for lack of support may rest on one put back later in the first pass
	for _ = 1, 2 do
		local index = #removedStack
		while remaining > 0 and index >= 1 do
			local id = removedStack[index]
			local kind = if slotDiamond[id] then "Diamond" elseif slotGold[id] then "Gold" else "Cash"
			local fits = if want then (want[kind] or 0) > 0 else slotValue[id] <= remaining
			-- only where it rests on something real (Agent A, 2026-11-13: put-back items no longer hang in the air)
			if fits and isSupported(id, nil) then
				table.remove(removedStack, index)
				present[id] = true
				presentCount += 1
				colTop[colOf[id]] = math.min(colTop[colOf[id]], colPos[id])
				remaining -= slotValue[id]
				if want then
					want[kind] -= 1
				end
				refreshAround(id)
			end
			index -= 1
		end
	end
	LoopState.SetVaultItems(presentCount)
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
	-- digging limits (Agent A, 2026-11-13): exposed parts held back by the slope limit, and present items without a real
	-- support (0 apart from the loose ones)
	local slopeLocked, unsupported, stale = 0, 0, 0
	for id in parts do
		if isExposed(id) and not slopeOK(id) then
			slopeLocked += 1
		end
		-- the Grabbable attribute clients predict with must match the server's own check
		if grabbableShown[id] ~= isGrabbable(id) then
			stale += 1
		end
	end
	for id = 1, slotCount do
		if present[id] and not isSupported(id, nil) then
			unsupported += 1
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
		Loose = initialLoose,
		BuildSeconds = buildSeconds,
		SupportSeconds = supportSeconds,
		SlopeLocked = slopeLocked,
		Unsupported = unsupported,
		StaleGrabbable = stale,
		PredictedTaken = predictedStats.Taken,
		PredictedSlid = predictedStats.Slid,
		RefusedHidden = predictedStats.Hidden,
		RefusedSlope = predictedStats.Slope,
		RefusedHanging = predictedStats.Hanging,
		RefusedFull = predictedStats.Full,
	}
end

return VaultSystem
