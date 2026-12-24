--!strict
-- Vault money mountain: a 3D grid of slots built from ReplicatedStorage.Assets.MoneyBundle / GoldBar.
-- Each slot holds a $ value: banknote bundles are worth LoopConfig.BundleValue; gold bars (LoopConfig.Gold)
-- fill a seeded share of the slots, more likely deeper inside, and are worth Gold.Value.
-- Diamonds (LoopConfig.Diamond) work the same way: rarer, deeper, worth Diamond.Value (part "Diamond").
-- Vault money == sum of the values of the slots still present.
-- Shape: a soft bell, height(r) = Height * exp(-(r / Spread)^2), lowered by its value at Radius and scaled back to Height
-- so it reaches the floor at Radius (2026-11-16: no step at its foot); Spread is solved so the mountain holds exactly
-- Mountain.TotalBundles slots.
-- Placement is messy on purpose: random yaw, a lean that follows the slope, random tilt and offsets.
-- Only slots near the surface (exposed, or directly under/next to an exposed one) get a MeshPart, so
-- the pile looks solid without gaps while most of it stays virtual. Removing a slot reveals more.
-- A slot is grabbable when it is exposed, every slot resting on it keeps a real support without it, and taking it leaves
-- no wall steeper than Mountain.MaxSlope (user 2026-11-13, like a sand pile: no digging straight down, nothing left
-- hanging in the air). See "Real support and slope limit" below.
-- A pick the client already shows flying also takes the items it alone still held up: they slide into the grab
-- (slidesWith), so what flies is what the server takes and nothing reappears on the pile (Agent A, 2026-11-13).
-- Parts ("Bundle" / "GoldBar") carry attributes Slot (id) and Grabbable (bool) for clients.
-- Economy v5 (Agent A, 2026-11-16, user's deep rebalance): every slot holds one item KIND of Shared.Economy.Kinds: single
-- bundles, packs of 5 / 25 / 100 bundles (parts "Pack5" / "Pack25" / "Pack100", 3 / 8 / 20 bag spots), gold bars
-- and diamonds. Kinds are placed by depth band (Economy.Bands: the slots are ranked by depth under the bell's surface,
-- each band takes its share with exact counts per kind). A tool takes only the kinds its lift allows (Economy.Tools[id].
-- Lift: the Hand, Paddle and Bucket single items; packs of 5 from the Die; 25 from the Bill Vacuum; 100 from the Industrial
-- Vacuum). The crew at the first PLAY sets the size: Rebuild makes the mountain again, bigger, while nothing was taken.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoopConfig = require(ReplicatedStorage.Shared.LoopConfig)
local Economy = require(ReplicatedStorage.Shared.Economy)
local LoopState = require(script.Parent.LoopState)

local VaultSystem = {}

local M = LoopConfig.Mountain
local KINDS = Economy.Kinds
-- (B, 2026-12-18, XU-31, record B-2026-12-18-xu31-blitz-pile-mix) the depth bands the next build uses: Economy.Bands, or a
-- game mode's own table of the same shape (Shared/Christmas/XmasEconomy.Bands: Blitz has no packs of 100). Main sets it
-- before the boot build and at the crew's rebuild; it stays between builds, so every Rebuild caller (TestHeist, HeistSave)
-- gets the mode's bands. builtBands = the table the mountain in place (or the one being built) was made with.
local bands: { any } = Economy.Bands
local builtBands: { any } = Economy.Bands
-- the mountain's size: TotalBundles slots, Height studs (Rebuild changes both for the crew)
local target = M.TotalBundles
local height = M.Height
local building = false
-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes) while Rebuild builds a crew's mountain, its new parts go here (outside
-- the world); the old mountain stays visible until the new one is swapped in at once
local stagingFolder: Model? = nil
local mountainOrigin = Vector3.zero

-- Slot data, indexed by slot id.
local slotCFrame: { CFrame } = {}
local slotValue: { number } = {}
local slotKind: { string } = {} -- Economy kind (Cash, Pack5, Pack25, Pack100, Gold, Diamond)
local slotDepth: { number } = {}
-- (A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades) each slot's depth band (Economy.Bands index), and the mountain's
-- front for the front swap in buildSlots: +Z faces the vault door, where players come in and the tutorial starts digging
local slotBand: { number } = {}
local FRONT_DIR = Vector3.new(0, 0, 1)
local FRONT_ANGLE = 45 -- degrees either side of FRONT_DIR, seen from the mountain's centre
local FRONT_BANDS = { 4, 5 } -- the first depth bands that hold packs of 5
local FRONT_SHARE = 0.75 -- of the front's packs in those bands, swapped with single bundles of the same band
local frontStats: { [string]: any } = { Packs = 0, Moved = 0 }
local frontOrigin: Vector3? = nil
local present: { boolean } = {}
local parts: { [number]: BasePart } = {}
local above: { { number } } = {}
local below: { { number } } = {}
local side: { { number } } = {}
local slotCount = 0
local presentCount = 0
-- bag spots of the items still on the mountain (user 2026-11-17: the vault bar counts like the bag, a pack of 5 / 25 /
-- 100 takes 3 / 8 / 20 spots)
local presentSpots = 0
local floorPile = { Items = 0, Spots = 0, Serial = 0 } -- (A, 2026-12-22) avalanche heaps on the floor: still the vault's (see Loosen)
local removedStack: { number } = {} -- grabbed slots, most recent last (used to restore money)
-- Vault gems (Agent B, 2026-11-18): diamond slots that already gave their +1 gem in this mountain (see payGems)
local gemPaid: { [number]: boolean } = {}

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
local phase: { [string]: number } = {} -- (A, 2026-11-22, fast server start) seconds of each build phase, for Stats

local template: BasePart -- the banknote bundle: its size sets the grid
local templates: { [string]: BasePart } = {} -- kind -> part to clone
local kindSize: { [string]: Vector3 } = {} -- kind -> footprint used by the support rule (packs: a bundle's)
local mountainFolder: Model -- a Model since 2026-11-19 (Agent A): a Highlight cannot adorn a Folder (the tutorial lights the pile)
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
-- (Agent A, 2026-11-22, user: "il sistema che previene i buchi, lo voglio molto meno severo") with Mountain.SupportTouch an
-- item stays up while any one of its 9 footprint points rests on something (it was: its centre, or both ends of an axis)
local SUPPORT_TOUCH = M.SupportTouch == true
local function isSupported(id: number, skip: number?): boolean
	if slotLayer[id] == 0 then
		return true
	end
	local mask = supportOf(id, skip)
	return stableMask(mask) or ((loose[id] == true or SUPPORT_TOUCH) and mask ~= 0)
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
-- (Agent A, 2026-11-22, taller mountain; user: "if the player really gets to activate that rule i want you to prompt the
-- player to move position to mine") attribute "Steep" on a drawn part that is on the surface and holds nothing up, so
-- only the slope rule keeps it: MountainGrab / ToolController then tell the player to dig from another spot. Written only
-- when it changes (true on few parts; nil otherwise).
local steepShown: { [number]: boolean } = {}
local function steepOf(id: number, grabbable: boolean): boolean
	return not grabbable and isExposed(id) and holdsNothingUp(id) and not slopeOK(id)
end

-- Part pool (A, 2026-11-28, record A-2026-11-28-live-fixes-burn-global-lag; user: late-game lag "quando ci sono tante
-- banconote scoperte", many spikes in the MicroProfiler). Measured in Studio with the Jackpot Gauntlet at max: one player
-- made ~240 parts and destroyed ~160 a second, and on a client 1,000 new parts cost ~50 ms against ~4 ms to move 1,000.
-- So a part whose slot stops being visible is parked (out of the mountain, hidden, under the floor) and reused for the
-- next slot of its kind that shows: every client gets a move and a few values instead of a new part. POOL_COOL keeps a
-- parked part out of use long enough that its move out of the mountain reaches the clients on its own (MountainGrab shows
-- a part again locally once it leaves the mountain). The pool is a Persistent Model, so parked parts never stream out.
local POOL_MAX = 2000 -- parked parts in all; past it a part is destroyed as before
local POOL_COOL = 0.5 -- seconds (far more than a network frame; 2 s reused about half the parts in the test, see the note)
type PoolQueue = { List: { BasePart }, At: { number }, Head: number, Tail: number }
local pool: { [string]: PoolQueue } = {}
local poolCount = 0
local poolFolder: Model? = nil
local poolCF = CFrame.new()
local poolStats = { Parked = 0, Reused = 0, Made = 0, Destroyed = 0 }
local function park(part: BasePart, kind: string): boolean
	local pf = poolFolder
	if not pf or stagingFolder or poolCount >= POOL_MAX then
		return false
	end
	local q = pool[kind]
	if not q then
		q = { List = {}, At = {}, Head = 1, Tail = 0 }
		pool[kind] = q
	end
	part.Transparency = 1
	-- (A, 2026-11-29, record A-2026-11-29-invisible-bills) not solid while parked: no client can ever stand on one
	part.CanCollide = false
	part.CanQuery = false
	part.CFrame = poolCF
	part.Parent = pf
	q.Tail += 1
	q.List[q.Tail] = part
	q.At[q.Tail] = os.clock()
	poolCount += 1
	poolStats.Parked += 1
	return true
end
local function takePooled(kind: string): BasePart?
	local q = pool[kind]
	if not q or q.Head > q.Tail or os.clock() - q.At[q.Head] < POOL_COOL then
		return nil
	end
	local part = q.List[q.Head]
	q.List[q.Head] = nil
	q.At[q.Head] = nil
	q.Head += 1
	poolCount -= 1
	poolStats.Reused += 1
	return part
end
local function clearPool()
	for _, q in pool do
		for i = q.Head, q.Tail do
			local part = q.List[i]
			if part then
				part:Destroy()
			end
		end
	end
	table.clear(pool)
	poolCount = 0
end

local function refresh(id: number)
	local visible = isVisible(id)
	local part = parts[id]
	if visible and not part then
		local kind = slotKind[id]
		local reused = if stagingFolder then nil else takePooled(kind) -- (A, 2026-11-28) see the part pool above
		local newPart = reused or (templates[kind] or template):Clone()
		if reused then
			local tmpl = templates[kind] or template
			newPart.Transparency = tmpl.Transparency
			newPart.CanCollide = tmpl.CanCollide -- (A, 2026-11-29) parked parts are not solid (see park)
			newPart.CanQuery = tmpl.CanQuery
		else
			poolStats.Made += 1
		end
		newPart.Name = KINDS[kind].Part
		-- (Agent B, 2026-11-16, perf, record B-2026-11-16-world-events) no shadow: the vault is under the roof and far from
		-- the furnace's shadow light, so it never showed, while the shadow pass drew ~180k triangles a frame
		newPart.CastShadow = false
		newPart.CFrame = slotCFrame[id]
		newPart:SetAttribute("Slot", id)
		local grabbable = isGrabbable(id)
		grabbableShown[id] = grabbable
		newPart:SetAttribute("Grabbable", grabbable)
		if steepOf(id, grabbable) then
			steepShown[id] = true
			newPart:SetAttribute("Steep", true)
		elseif reused and newPart:GetAttribute("Steep") ~= nil then
			newPart:SetAttribute("Steep", nil)
		end
		newPart.Parent = stagingFolder or mountainFolder
		parts[id] = newPart
	elseif not visible and part then
		if not park(part, slotKind[id]) then -- (A, 2026-11-28) parked for reuse (see the part pool above)
			part:Destroy()
			poolStats.Destroyed += 1
		end
		parts[id] = nil
		grabbableShown[id] = nil
		lockedAt[id] = nil
		steepShown[id] = nil
	elseif part then
		local grabbable = isGrabbable(id)
		if grabbableShown[id] ~= grabbable then
			if not grabbable then
				lockedAt[id] = os.clock()
			end
			grabbableShown[id] = grabbable
			part:SetAttribute("Grabbable", grabbable)
		end
		local steep = steepOf(id, grabbable)
		if (steepShown[id] == true) ~= steep then
			steepShown[id] = if steep then true else nil
			part:SetAttribute("Steep", if steep then true else nil)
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
-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "lag pesante durante l'animazione di quando si prendono soldi
-- ... specialmente verso gli ultimi tool") A big take refreshed its whole neighbourhood in the same frame: measured in
-- Studio, 40-54 ms per Jackpot Gauntlet grab (~180 items) and 188 ms for its jackpot (901), all on the server's Heartbeat,
-- so every player felt it. Now refreshAroundAll refreshes a slot that is gone at once (its part leaves with the take) and
-- queues the rest (the parts a take uncovers, the Grabbable / Steep flags), which the Heartbeat below refreshes
-- REFRESH_BUDGET s at a time, each slot once, oldest first. refresh() reads the current state, so a later refresh gives
-- exactly the same result. A slot not drawn yet cannot be taken (tryTake needs its part), as before.
-- The neighbourhood itself (2 steps, plus the slope neighbours above) is worked out in the queue too (Expand: the
-- changed slots, oldest first), so a take only pays for its own slots.
local REFRESH_BUDGET = 0.004
local refreshQueue = {
	List = {} :: { number }, Head = 1, Queued = {} :: { [number]: boolean },
	Expand = {} :: { number }, ExpandHead = 1,
	-- (A, 2026-12-24, record A-2026-12-22-gameplay-feel-build; user: the lag when hundreds of pieces go at once) of a big take
	-- only the first AtOnce parts leave in its own frame; the others wait here and leave AtOnce a frame. Only the parts wait:
	-- the take itself (present, money, bag) is settled in its own frame, and a slot that is not present cannot be taken.
	Leave = {} :: { number }, LeaveHead = 1, Leaving = {} :: { [number]: boolean }, AtOnce = 60,
}
local function drainLeaving(all: boolean?)
	local q = refreshQueue
	local n = 0
	while q.LeaveHead <= #q.Leave and (all or n < q.AtOnce) do
		local id = q.Leave[q.LeaveHead]
		q.LeaveHead += 1
		if q.Leaving[id] then
			q.Leaving[id] = nil
			if parts[id] and not present[id] then -- (put back meanwhile: it stays)
				refresh(id)
				n += 1
			end
		end
	end
	if q.LeaveHead > #q.Leave then
		table.clear(q.Leave)
		q.LeaveHead = 1
	end
end
local function expandRefresh(id: number)
	local q = refreshQueue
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
		if present[n] then
			if not q.Queued[n] then
				q.Queued[n] = true
				table.insert(q.List, n)
			end
		elseif parts[n] and not q.Leaving[n] then
			refresh(n) -- gone: its part leaves now
		end
	end
end
local function drainRefresh(budget: number?)
	local q = refreshQueue
	if not budget then
		drainLeaving(true)
	end
	local t0 = os.clock()
	while true do
		if q.ExpandHead <= #q.Expand then
			local id = q.Expand[q.ExpandHead]
			q.ExpandHead += 1
			expandRefresh(id)
		elseif q.Head <= #q.List then
			local id = q.List[q.Head]
			q.Head += 1
			q.Queued[id] = nil
			refresh(id)
		else
			break
		end
		if budget and os.clock() - t0 >= budget then
			break
		end
	end
	if q.ExpandHead > #q.Expand then
		table.clear(q.Expand)
		q.ExpandHead = 1
	end
	if q.Head > #q.List then
		table.clear(q.List)
		q.Head = 1
	end
end
game:GetService("RunService").Heartbeat:Connect(function()
	local q = refreshQueue
	if not building and q.LeaveHead <= #q.Leave then
		drainLeaving()
	end
	if not building and (q.ExpandHead <= #q.Expand or q.Head <= #q.List) then
		drainRefresh(REFRESH_BUDGET)
	end
end)

local function refreshAroundAll(ids: { number })
	-- (A, 2026-11-28) a gone slot's part leaves now; its neighbourhood is worked out and refreshed by the queue above
	-- (past the first AtOnce parts: they wait in Leave)
	local q = refreshQueue
	local now = q.AtOnce - (#q.Leave - q.LeaveHead + 1)
	for _, id in ids do
		if not present[id] and parts[id] and not q.Leaving[id] then
			if now > 0 then
				now -= 1
				refresh(id)
			else
				q.Leaving[id] = true
				table.insert(q.Leave, id)
			end
		end
		table.insert(q.Expand, id)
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

type Candidate = { K: number, I: number, J: number, X: number, Z: number, R: number, GX: number?, GZ: number? }

local function layerGrid(k: number, size: Vector3): (number, number, number)
	local rotated = k % 2 == 1
	local cellX = if rotated then size.Z else size.X
	local cellZ = if rotated then size.X else size.Z
	local offset = if k % 4 >= 2 then 0.5 else 0
	return cellX, cellZ, offset
end

-- The bell's profile (Agent A, 2026-11-16, user: "the start of the mountain is a bit high, as if it had a step"): the
-- Gaussian minus its value at Radius, scaled back to Height, so the mountain reaches the floor at Radius instead of
-- being cut there 2-4 studs high. height(r) = Height * (exp(-(r/S)^2) - gR) / (1 - gR), gR = exp(-(Radius/S)^2).
local function edgeShare(spread: number): number
	return math.exp(-(M.Radius / spread) ^ 2)
end

-- Radius of the bell at height y for a given spread (0 above the peak).
local function radiusAt(y: number, spread: number): number
	if y >= height then
		return 0
	end
	local gR = edgeShare(spread)
	local g = y / height * (1 - gR) + gR
	return math.min(M.Radius, spread * math.sqrt(-math.log(g)))
end

local function collectCandidates(spread: number, size: Vector3, list: { Candidate }?): number
	local count = 0
	local layerCount = math.floor(height / M.LayerHeight)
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
	local lo, hi = 1, M.Radius * 10 -- the floor-reaching profile needs a wider spread for the same pieces
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		if collectCandidates(mid, size, nil) >= target then
			hi = mid
		else
			lo = mid
		end
	end
	return hi
end

-- (perf audit 2026-11-22 #5, user: the gameplay must not change) A crew's Rebuild runs while the players are already in the
-- game: in one piece its slot placement, neighbours, support and the 15-21k Destroy calls froze the server for up to 1.2 s
-- (measured). During a Rebuild the work now gives the server a frame back every BUILD_SLICE seconds. Same slots, same
-- order, same random numbers: only where the frames end changes. The build at server start (no player in the heist yet)
-- gives a frame back every INIT_SLICE seconds since 2026-11-22 (Agent A, fast server start).
local BUILD_SLICE = 0.04
-- (A, 2026-11-22, fast server start) the build at server start gives a frame back every INIT_SLICE seconds instead of
-- after every layer and every 400 parts: fewer, longer frames while nobody can play yet, so it ends sooner.
local INIT_SLICE = 0.25 -- (A, 2026-11-28, playtest fixes: the match server's start; was 0.1)
local slice = BUILD_SLICE
local breatheOn = false
local sliceStart = 0
local function breathe()
	if breatheOn and os.clock() - sliceStart > slice then
		task.wait()
		sliceStart = os.clock()
	end
end

-- Real support and the column map (Agent A, 2026-11-13), from the placed CFrames. Runs once at server start (yields).
local function buildSupportAndColumns(layers: { [number]: Layer }, origin: Vector3)
	-- each placed item's footprint in the XZ plane: centre, unit axes, half extents (shortened by its tilt)
	local fx, fz, axX, axZ, azX, azZ, hx, hz = {}, {}, {}, {}, {}, {}, {}, {}
	for id = 1, slotCount do
		local cf = slotCFrame[id]
		local size = kindSize[slotKind[id]] or template.Size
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
		breathe()
	end
	local reach2 = SUPPORT_REACH * SUPPORT_REACH
	local window = SUPPORT_REACH + 2 * M.PosJitter
	-- (Agent A, 2026-11-22, fast server start) the same test as before, cheaper: u's 9 footprint points are computed once
	-- per item instead of once per neighbour, the arrays are read into locals and key() is inlined. The arithmetic is the
	-- very same, in the same order (q - fx[b] is how the old expression ended), so the support data is identical (checked
	-- with DebugFingerprint for crews 1-4).
	local qx: { number }, qz: { number } = table.create(9, 0), table.create(9, 0)
	for k, layer in layers do
		local lower = layers[k - 1]
		if lower then
			local lowerMap, lcx, lcz, loff = lower.Map, lower.CellX, lower.CellZ, lower.Offset
			for _, u in layer.Map do
				breathe()
				local fxu, fzu = fx[u], fz[u]
				local x, z = fxu - origin.X, fzu - origin.Z
				local i0 = math.floor((x - window) / lcx - loff)
				local i1 = math.ceil((x + window) / lcx - loff)
				local j0 = math.floor((z - window) / lcz - loff)
				local j1 = math.ceil((z + window) / lcz - loff)
				-- u's 9 footprint points (a along X, c along Z, at -0.8, 0, +0.8 of the half extent; bit order a * 3 + c)
				local axXu, axZu, azXu, azZu, hxu, hzu = axX[u], axZ[u], azX[u], azZ[u], hx[u], hz[u]
				local np = 0
				for a = -1, 1 do
					for c = -1, 1 do
						np += 1
						qx[np] = fxu + axXu * (a * 0.8 * hxu) + azXu * (c * 0.8 * hzu)
						qz[np] = fzu + axZu * (a * 0.8 * hxu) + azZu * (c * 0.8 * hzu)
					end
				end
				local suppU, maskU = supp[u], suppMask[u]
				local all = 0
				for i = i0, i1 do
					local rowKey = (i + 1000) * 4000 + 1000 -- key(i, j) = rowKey + j
					for j = j0, j1 do
						local b = lowerMap[rowKey + j]
						if b then
							local fxb, fzb = fx[b], fz[b]
							local ddx, ddz = fxb - fxu, fzb - fzu
							if ddx * ddx + ddz * ddz <= reach2 then
								-- which of u's 9 footprint points lie inside b's footprint
								local axXb, axZb, azXb, azZb, hxb, hzb = axX[b], axZ[b], azX[b], azZ[b], hx[b], hz[b]
								local mask, bit = 0, 1
								for m = 1, 9 do
									local px = qx[m] - fxb
									local pz = qz[m] - fzb
									if math.abs(px * axXb + pz * axZb) <= hxb and math.abs(px * azXb + pz * azZb) <= hzb then
										mask += bit
									end
									bit *= 2
								end
								if mask ~= 0 then
									suppU[#suppU + 1] = b
									maskU[#maskU + 1] = mask
									local depB = dep[b]
									depB[#depB + 1] = u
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
			breathe() -- (A, 2026-11-22) was task.wait() after every layer
		end
	end
	breathe()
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
	-- (A, 2026-12-22, record A-2026-12-22-gameplay-feel-build) another mountain every match (FeelFlags.MountainLayouts,
	-- VaultSystem/MountainLayouts): the layout's seed instead of M.Seed, never with a mode's own bands
	local layouts: any, layout: any = nil, nil
	if (require(ReplicatedStorage.Shared.FeelFlags) :: any).MountainLayouts == true and builtBands == Economy.Bands then
		layouts = require(script:WaitForChild("MountainLayouts"))
		layout = layouts.pick()
	end
	local seed: number = if layout then layout.Seed else M.Seed
	local rng = Random.new(seed)
	local size = template.Size
	local tPhase = os.clock()
	local spread: number
	local candidates: { Candidate } = {}
	if layout then -- (A, 2026-12-23) its own shape: same foot, same height, same number of items
		spread, candidates = layouts.place(layout, {
			Size = size, Height = height, LayerHeight = M.LayerHeight, Radius = M.Radius, Target = target,
			Grid = layerGrid, RadiusAt = radiusAt,
		})
	else
		spread = solveSpread(size)
	end
	phase.Spread = os.clock() - tPhase
	breathe()
	tPhase = os.clock()
	if not layout then
		collectCandidates(spread, size, candidates)
	end
	breathe()

	-- trim any excess from the very top so the count is exact
	local excess = #candidates - target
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

	phase.Candidates = os.clock() - tPhase
	tPhase = os.clock()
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
		local gR = edgeShare(spread)
		local g = math.exp(-(c.R / spread) ^ 2)
		local h = height * (g - gR) / (1 - gR)
		local downX, downZ, downLen, steep = c.X, c.Z, c.R, 1
		if c.GX then -- (A, 2026-12-23) a shaped mountain: down its own slope, not away from the centre
			downX, downZ = c.GX, c.GZ :: number
			downLen = math.sqrt(downX * downX + downZ * downZ)
			steep = downLen
		end
		local slope = math.atan(2 * c.R / (spread * spread) * height * g / (1 - gR) * steep) * M.SlopeTilt
		local lean = CFrame.new()
		if downLen > 0.01 then
			local tangent = Vector3.new(downZ / downLen, 0, -downX / downLen)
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
		slotDepth[id] = math.max(0, h - (c.K + 0.5) * M.LayerHeight) / height
		above[id] = {}
		below[id] = {}
		side[id] = {}
		breathe()
	end

	phase.Place = os.clock() - tPhase
	tPhase = os.clock()
	-- neighbours (grid adjacency, independent of the messy visual placement)
	local eps = 0.05
	local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } -- (perf 2026-11-22) one table, not one per slot
	for k, layer in layers do
		local upper = layers[k + 1]
		for packed, id in layer.Map do
			breathe()
			local i = packed // 4000 - 1000
			local j = packed % 4000 - 1000
			for _, d in SIDES do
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

	phase.Neighbours = os.clock() - tPhase
	tPhase = os.clock()
	breathe()
	-- Economy v5: item kinds by depth band (Economy.Bands), exact counts per kind, seeded. The slots are ranked by depth
	-- under the bell's surface (outermost first); each band takes its share and shuffles its kinds over its slots.
	for id = 1, slotCount do
		slotKind[id] = "Cash"
		slotValue[id] = KINDS.Cash.Value
	end
	local order = table.create(slotCount)
	for id = 1, slotCount do
		order[id] = id
	end
	table.sort(order, function(a, b)
		if slotDepth[a] ~= slotDepth[b] then
			return slotDepth[a] < slotDepth[b]
		end
		return a < b
	end)
	breathe()
	table.clear(slotBand)
	local kindRng = Random.new(seed + 13)
	local first, cumulative = 1, 0
	local useBands = builtBands -- (B, 2026-12-18, XU-31) the mode's bands, taken once per build (build())
	for bi, band in useBands do
		cumulative += band.Share
		local last = if bi == #useBands then slotCount else math.min(slotCount, math.floor(cumulative * slotCount + 0.5))
		local n = last - first + 1
		if n > 0 then
			local names: { string } = {}
			for kind in band.Mix do
				table.insert(names, kind)
			end
			table.sort(names)
			local counts: { [string]: number } = {}
			local rest: { [string]: number } = {}
			local used = 0
			for _, kind in names do
				local exact = band.Mix[kind] * n
				counts[kind] = math.floor(exact)
				rest[kind] = exact - counts[kind]
				used += counts[kind]
			end
			local byRest = table.clone(names)
			table.sort(byRest, function(a, b)
				if rest[a] ~= rest[b] then
					return rest[a] > rest[b]
				end
				return a < b
			end)
			local r = 1
			while used < n and #byRest > 0 do
				counts[byRest[r]] += 1
				used += 1
				r = r % #byRest + 1
			end
			local ids = table.create(n)
			for i = first, last do
				table.insert(ids, order[i])
				slotBand[order[i]] = bi
			end
			for i = #ids, 2, -1 do
				local j = kindRng:NextInteger(1, i)
				ids[i], ids[j] = ids[j], ids[i]
			end
			local i = 1
			for _, kind in names do
				for _ = 1, counts[kind] do
					local id = ids[i]
					if not id then
						break
					end
					slotKind[id] = kind
					slotValue[id] = KINDS[kind].Value
					i += 1
				end
			end
		end
		first = last + 1
	end
	-- (Agent A, 2026-11-26, record A-2026-11-26-pass-looted-mountain-upgrades; user: "per diluire il trovare banconote troppo pesanti
	-- subito suggerisco spostare alcune banconote che sono in giro alla montagna da 1 nella parte davanti della montagna
	-- affacciata al giocatore"; chosen: 3 in 4) The front (within FRONT_ANGLE of FRONT_DIR seen from the centre), in the
	-- first bands that hold packs of 5 (FRONT_BANDS): FRONT_SHARE of its packs swap places with single bundles of the same
	-- band from the sides and the back. Same bands, same counts, same money: only where the items lie changes, so a player
	-- digging the front with the Hand finds bundles to lift for longer. Seeded like the bands (Init and Rebuild alike).
	-- Studio A/B: ServerStorage attribute DevNoFrontSwap = true leaves the front as the bands made it.
	frontOrigin = origin
	frontStats = { Packs = 0, Moved = 0, Skipped = false }
	if game:GetService("RunService"):IsStudio() and game:GetService("ServerStorage"):GetAttribute("DevNoFrontSwap") == true then
		frontStats.Skipped = true
	else
		local swapRng = Random.new(seed + 29)
		local cosMax = math.cos(math.rad(FRONT_ANGLE))
		local fdir = Vector3.new(FRONT_DIR.X, 0, FRONT_DIR.Z).Unit
		for _, bi in FRONT_BANDS do
			local packs: { number }, cashOut: { number } = {}, {}
			for id = 1, slotCount do
				if slotBand[id] == bi then
					local k = slotKind[id]
					local p = slotCFrame[id].Position
					local d = Vector3.new(p.X - origin.X, 0, p.Z - origin.Z)
					local front = d.Magnitude > 0.01 and d.Unit:Dot(fdir) >= cosMax
					if front and (k == "Pack5" or k == "Pack25" or k == "Pack100") then
						table.insert(packs, id)
					elseif not front and k == "Cash" then
						table.insert(cashOut, id)
					end
				end
			end
			for i = #packs, 2, -1 do
				local j = swapRng:NextInteger(1, i)
				packs[i], packs[j] = packs[j], packs[i]
			end
			for i = #cashOut, 2, -1 do
				local j = swapRng:NextInteger(1, i)
				cashOut[i], cashOut[j] = cashOut[j], cashOut[i]
			end
			local n = math.min(math.floor(#packs * FRONT_SHARE + 0.5), #cashOut)
			for i = 1, n do
				local a, b = packs[i], cashOut[i]
				slotKind[a], slotKind[b] = slotKind[b], slotKind[a]
				slotValue[a], slotValue[b] = slotValue[b], slotValue[a]
			end
			frontStats.Packs += #packs
			frontStats.Moved += n
			breathe()
		end
	end
	mountainFolder:SetAttribute("Glints", nil)
	if layout then
		local packBands: { [number]: boolean } = {}
		for _, bi in FRONT_BANDS do
			packBands[bi] = true
		end
		local list: { string } = {}
		for _, g in layouts.arrange(layout, {
			Count = slotCount, Kind = slotKind, Value = slotValue, Band = slotBand, CFrame = slotCFrame,
			Origin = origin, Radius = M.Radius, PackBands = packBands, Breathe = breathe,
		}) do
			table.insert(list, string.format("%.1f,%.1f,%s", g.X, g.Z, g.Kind))
		end
		mountainFolder:SetAttribute("Glints", table.concat(list, ";"))
	end
	floorPile.Items, floorPile.Spots = 0, 0
	floorPile.Serial += 1 -- another mountain: AvalancheService drops its cracks and heaps
	presentCount = slotCount
	presentSpots = 0
	for id = 1, slotCount do
		presentSpots += KINDS[slotKind[id] or "Cash"].Spots
	end
	LoopState.SetVaultSpots(presentSpots, presentSpots) -- the full mountain: left and total
	phase.Kinds = os.clock() - tPhase
	local t0 = os.clock()
	buildSupportAndColumns(layers, origin)
	supportSeconds = os.clock() - t0
end

-- builds the mountain (slots, kinds, support, the visible parts); returns its money and its number of items
-- (A, 2026-11-28, record A-2026-11-28-test-heist) the test heist's mountain: VaultSystem.SetPreDig makes the next build dig
-- `Share` of the mountain's bag spots before any part is made (digSlots, below markRemoved), so the parts are made once,
-- for what is left. lastPreDig = the money and items that build took (VaultSystem.LastPreDig).
local preDig: { Share: number, Seed: number }? = nil
local lastPreDig: { Money: number, Items: { [string]: number } }? = nil
local digSlots: ((number, number) -> (number, { [string]: number }))? = nil
local function build(): (number, number)
	building = true
	builtBands = bands -- (B, 2026-12-18, XU-31) this build's depth bands, fixed from its start
	table.clear(gemPaid) -- a new mountain: every diamond pays again
	table.clear(refreshQueue.List) -- (A, 2026-11-28) nothing queued for the old slots
	table.clear(refreshQueue.Queued)
	refreshQueue.Head = 1
	table.clear(refreshQueue.Expand)
	refreshQueue.ExpandHead = 1
	table.clear(refreshQueue.Leave)
	table.clear(refreshQueue.Leaving)
	refreshQueue.LeaveHead = 1
	local started = os.clock()
	buildSlots(mountainOrigin)
	lastPreDig = nil
	local dig, digFn = preDig, digSlots
	if dig and digFn then
		local money, items = digFn(dig.Share, dig.Seed)
		lastPreDig = { Money = money, Items = items }
	end
	local tParts = os.clock()
	local built = 0
	for id = 1, slotCount do
		-- (A, 2026-11-22, fast server start) refresh checks isVisible itself and does nothing for a hidden slot without a part,
		-- so it is called directly (it used to be isVisible, then refresh, which ran isVisible again)
		refresh(id)
		if parts[id] then
			built += 1
			breathe() -- (A, 2026-11-22) was task.wait() every 400 parts
		end
	end
	phase.Parts = os.clock() - tParts
	local total = 0
	for id = 1, slotCount do
		total += slotValue[id]
	end
	buildSeconds = os.clock() - started
	building = false
	return total, slotCount
end

-- Builds the mountain and returns the total money it represents and its number of items.
function VaultSystem.Init(casino: Folder): (number, number)
	local vaultFolder = casino:WaitForChild("Vault")
	local floor = vaultFolder:WaitForChild("VaultFloor") :: BasePart
	local center = floor:WaitForChild("MountainCenter") :: Attachment
	local assets = ReplicatedStorage:WaitForChild("Assets")
	template = assets:WaitForChild("MoneyBundle") :: BasePart
	-- one template per kind (Economy.Kinds[kind].Template); a missing pack model falls back to the bundle. Packs keep a
	-- bundle's footprint for the support rule, so the pile stands the same whatever they look like.
	for kind, def in KINDS do
		local t = assets:FindFirstChild(def.Template) or assets:WaitForChild(def.Template, 5)
		if t and t:IsA("BasePart") then
			templates[kind] = t
		else
			warn("[VaultSystem] no ReplicatedStorage.Assets." .. def.Template .. ": " .. kind .. " uses the bundle model")
			templates[kind] = template
		end
		kindSize[kind] = if kind == "Gold" or kind == "Diamond" then templates[kind].Size else template.Size
	end

	-- (Agent A, 2026-11-15) no check that capacities are multiples of BundleValue any more: bags and machines count items,
	-- one spot per item, so any BundleValue works (it is $2 since 2026-11-15)

	local folder = Instance.new("Model")
	folder.Name = "Mountain"
	folder.Parent = vaultFolder -- parented empty first, as before (the Model's pivot is set here)
	mountainFolder = folder
	-- (A, 2026-11-22, fast server start) the first build makes its parts outside the world and adds them in one go
	folder.Parent = nil

	mountainOrigin = center.WorldPosition + Vector3.new(0, floor.Size.Y / 2 - center.Position.Y, 0)
	-- (A, 2026-11-28) the part pool (see park): a Persistent Model in the vault, its parts parked 40 studs under the floor
	local pf = Instance.new("Model")
	pf.Name = "MountainPool"
	pf.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	pf.Parent = vaultFolder
	poolFolder = pf
	poolCF = CFrame.new(mountainOrigin - Vector3.new(0, 40, 0))
	breatheOn, sliceStart, slice = true, os.clock(), INIT_SLICE -- (A, 2026-11-22) see INIT_SLICE
	local total, count = build()
	breatheOn, slice = false, BUILD_SLICE
	folder.Parent = vaultFolder
	return total, count
end

-- Economy v5 (user 2026-11-16): the crew at the first PLAY sets the mountain's size. It is built again from scratch (same
-- seed and bands, `pieces` slots, `newHeight` studs tall) in the same folder, only while nothing has been taken (the
-- caller checks LoopState.IsVaultUntouched). Returns its money and items, like Init.
-- (B, 2026-12-18, XU-31) a band table is { { Share, Mix = { [kind] = share } } }: known kinds, shares >= 0, each Mix and
-- the Shares summing to 1 (within 1 %)
local function bandsOk(b: any): boolean
	if typeof(b) ~= "table" or #b == 0 then
		return false
	end
	local sum = 0
	for _, band in b do
		if typeof(band) ~= "table" or typeof(band.Share) ~= "number" or band.Share < 0 or typeof(band.Mix) ~= "table" then
			return false
		end
		local mixSum = 0
		for kind, share in band.Mix do
			if not KINDS[kind] or typeof(share) ~= "number" or share < 0 then
				return false
			end
			mixSum += share
		end
		if math.abs(mixSum - 1) > 0.01 then
			return false
		end
		sum += band.Share
	end
	return math.abs(sum - 1) <= 0.01
end

-- (B, 2026-12-18, XU-31) the depth bands for the next build (nil = Economy.Bands); a malformed table warns and uses
-- Economy.Bands. Returns true when that changes the table in use. Bands() = the table in use, BuiltBands() = the one the
-- mountain in place was made with.
function VaultSystem.SetBands(b: { any }?): boolean
	local want: { any } = if b == nil then Economy.Bands else b :: { any }
	if not bandsOk(want) then
		warn("[VaultSystem] SetBands: not a band table, Economy.Bands used")
		want = Economy.Bands
	end
	local changed = want ~= bands
	bands = want
	return changed
end

function VaultSystem.Bands(): { any }
	return bands
end

function VaultSystem.BuiltBands(): { any }
	return builtBands
end

-- (B, 2026-12-18, XU-31) mix: the depth bands to build with from now on (VaultSystem.SetBands); nil keeps the ones in use
function VaultSystem.Rebuild(pieces: number, newHeight: number, mix: { any }?): (number, number)
	-- (A, 2026-12-15, record A-2026-12-14-match-scene-light) the build at server start runs in the background now (Main): a
	-- rebuild asked for meanwhile (a crew's prebuild, a continued heist, the test heist) waits for the build in progress
	while building do
		task.wait()
	end
	if mix ~= nil then
		VaultSystem.SetBands(mix)
	end
	building = true
	clearPool() -- (A, 2026-11-28) parked parts were the old mountain's
	breatheOn, sliceStart = true, os.clock() -- (perf audit 2026-11-22 #5) see breathe()
	-- (A, 2026-11-28, record A-2026-11-28-playtest-fixes; user: "delay caricare la montagna") the old mountain stays in place
	-- while the new one is built outside the world (stagingFolder); then the two are swapped in one frame. It was destroyed
	-- first, so a crew's mountain was missing for seconds.
	local oldParts: { BasePart } = {}
	for _, part in parts do
		table.insert(oldParts, part)
	end
	local staging = Instance.new("Model")
	staging.Name = "MountainStaging"
	stagingFolder = staging
	local all: { any } = { slotCFrame, slotValue, slotKind, slotDepth, present, parts, above, below, side, slotLayer, slotTop,
		supp, suppMask, dep, loose, colOf, colPos, colSlots, colTop, colRing, removedStack, grabbableShown, lockedAt, steepShown }
	for _, t in all do
		table.clear(t)
	end
	slotCount, presentCount, initialLoose = 0, 0, 0
	target = math.max(1000, math.floor(pieces + 0.5))
	height = newHeight
	local total, count = build()
	for _, part in oldParts do
		part:Destroy()
	end
	for _, part in staging:GetChildren() do
		part.Parent = mountainFolder
	end
	stagingFolder = nil
	staging:Destroy()
	breatheOn = false
	return total, count
end

function VaultSystem.GetMountainFolder(): Folder
	return mountainFolder
end

-- (A, 2026-11-28, record A-2026-11-28-test-heist) the next build (Rebuild) digs `share` of the mountain's bag spots first,
-- with `seed` (see digSlots); nil turns it off. LastPreDig: the money and items that the last build dug.
function VaultSystem.SetPreDig(share: number?, seed: number?)
	preDig = if share and share > 0 then { Share = share, Seed = seed or 1 } else nil
end
function VaultSystem.LastPreDig(): (number, { [string]: number })
	local r = lastPreDig
	if not r then
		return 0, Economy.EmptyItems()
	end
	return r.Money, r.Items
end

-- Nearest grabbable, in-reach slots to `startId` (inclusive) that fit in `budget` (free bag spots),
-- walking the neighbour graph. The start slot may already be gone (another player was faster): its
-- neighbours are used instead. `eye` is the player's head position.
-- bag spots a slot takes (the bag holds items, not money: user 2026-11-12)
local function slotSpots(id: number): number
	return KINDS[slotKind[id]].Spots
end

-- the pack size needed to take this slot (Economy v5)
local function slotLift(id: number): number
	return KINDS[slotKind[id]].Lift
end

-- the largest pack the player's equipped tool lifts
local function liftOf(player: Player): number
	return Economy.ToolLift(LoopState.GetTool(player))
end

local function collectBundles(startId: number, count: number, eye: Vector3, budget: number, range: number, lift: number): { number }
	local result: { number } = {}
	local queue = { startId }
	local seen: { [number]: boolean } = { [startId] = true }
	local head = 1
	while head <= #queue and #result < count and head <= 300 do
		local id = queue[head]
		head += 1
		if parts[id] and slotLift(id) <= lift and isGrabbable(id) and slotSpots(id) <= budget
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
	presentSpots -= KINDS[slotKind[id]].Spots
	LoopState.SetVaultItems(presentCount + floorPile.Items) -- the vault bar counts items (Agent A, 2026-11-13)
	LoopState.SetVaultSpots(presentSpots + floorPile.Spots)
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

-- (A, 2026-11-28, record A-2026-11-28-test-heist; user: a test heist that starts "60% bruciato") digs the way players do:
-- only items a grab could take, picked at random over the whole surface with a fixed seed (every RESET gives the same
-- mountain), until `share` of the mountain's bag spots is gone. No parts are touched (build makes them afterwards). Returns
-- the money and the items taken by kind.
digSlots = function(share: number, seed: number): (number, { [string]: number })
	local rng = Random.new(seed)
	local fullSpots = 0
	for id = 1, slotCount do
		fullSpots += KINDS[slotKind[id]].Spots
	end
	local keep = math.floor(fullSpots * (1 - math.clamp(share, 0, 0.95)) + 0.5)
	local money = 0
	local items = Economy.EmptyItems()
	local frontier: { number } = {}
	local inFrontier: { [number]: boolean } = {}
	for id = 1, slotCount do
		if present[id] and isGrabbable(id) then
			table.insert(frontier, id)
			inFrontier[id] = true
		end
	end
	local steps = 0
	while presentSpots > keep and #frontier > 0 do
		local i = rng:NextInteger(1, #frontier)
		local id = frontier[i]
		frontier[i] = frontier[#frontier]
		frontier[#frontier] = nil
		inFrontier[id] = nil
		if present[id] and isGrabbable(id) then
			local kind = slotKind[id]
			money += slotValue[id]
			items[kind] += 1
			markRemoved(id)
			for _, list in { above[id], below[id], side[id], supp[id], dep[id] } do
				for _, n in list do
					if present[n] and not inFrontier[n] then
						inFrontier[n] = true
						table.insert(frontier, n)
					end
				end
			end
		end
		steps += 1
		if steps % 4000 == 0 then
			task.wait()
		end
	end
	return money, items
end

-- Loose groups (Agent A, 2026-11-23, user: "ogni gruppetto di banconote piu piccolo di 5/10 separato dal resto della
-- montagna venga automaticamente messo in borsa, se non spazio nella borsa allora venduto, cosi da evitare mucchietti
-- sparsi"; record A-2026-11-23-loose-clusters). After a take, every group of at most LOOSE_MAX present items cut off from
-- the rest of the mountain (grid adjacency: side, above, below) goes to the taker: into the bag while it fits, the rest
-- sold (burned at once, tokens to everyone like the furnace, LoopState.SellFromVault). Items the taker's tool cannot lift
-- stay, with whatever holds them up (taken top down, holdsNothingUp). Bounded search: a fill stops past LOOSE_MAX items or
-- at an item already known to belong to a bigger body.
local LOOSE_MAX = (LoopConfig.Mountain :: any).LooseMax or 9
local looseStats = { Groups = 0, Bagged = 0, Sold = 0, Ms = 0, Swept = 0 }
-- (2026-11-23, user: "i wouldnt want players to take advantage of it too much ... only if at least one player has the first
-- aspirapolvere") loose groups are collected only once someone in the server owns the Bill Vacuum (player attribute
-- ToolsOwned, set by ToolSystem): at the takes, by the sweep and after background slides
local LOOSE_TOOL = "BandMagnet" -- (A, 2026-11-24, user) was "BillVacuum", which left the game
local function looseOn(): boolean
	if LOOSE_MAX < 1 then
		return false
	end
	for _, pl in game:GetService("Players"):GetPlayers() do
		local owned = pl:GetAttribute("ToolsOwned")
		if typeof(owned) == "string" and string.find("," .. owned .. ",", "," .. LOOSE_TOOL .. ",", 1, true) then
			return true
		end
	end
	return false
end
local function cutOffGroups(removed: { number }): { { number } }
	local big: { [number]: boolean } = {}
	local done: { [number]: boolean } = {}
	local groups: { { number } } = {}
	local function fill(s: number)
		local comp = { s }
		local seen: { [number]: boolean } = { [s] = true }
		local i = 1
		while i <= #comp do
			local c = comp[i]
			i += 1
			for pass = 1, 3 do
				local list = if pass == 1 then side[c] elseif pass == 2 then above[c] else below[c]
				for _, n in list do
					if present[n] and not seen[n] then
						if big[n] or #comp >= LOOSE_MAX then
							for m in seen do
								big[m] = true
							end
							return
						end
						seen[n] = true
						comp[#comp + 1] = n
					end
				end
			end
		end
		for _, m in comp do
			done[m] = true
		end
		table.insert(groups, comp)
	end
	for _, r in removed do
		for pass = 1, 3 do
			local list = if pass == 1 then side[r] elseif pass == 2 then above[r] else below[r]
			for _, s in list do
				if present[s] and not big[s] and not done[s] then
					fill(s)
				end
			end
		end
	end
	return groups
end

-- Takes the cut-off groups around `removed` for `player`: bag items are added to items / taken / kinds (the caller pays
-- them with its own TakeFromVault and sends the pickups), the rest is sold here. Returns the bag room left and every slot
-- taken (for the gems).
local function takeCutOff(player: Player, removed: { number }, lift: number, left: number, items: { [string]: number },
	taken: { CFrame }, kinds: { string }): (number, { number })
	local got: { number } = {}
	if #removed == 0 or not looseOn() then
		return left, got
	end
	local t0 = os.clock()
	local soldMoney = 0
	for _, group in cutOffGroups(removed) do
		table.sort(group, function(a, b)
			return slotLayer[a] > slotLayer[b]
		end)
		local progress = true
		while progress do
			progress = false
			for _, id in group do
				if present[id] and slotLift(id) <= lift and holdsNothingUp(id) then
					local spots = slotSpots(id)
					local kind = slotKind[id]
					if spots <= left then
						left -= spots
						items[kind] += 1
						taken[#taken + 1] = slotCFrame[id]
						kinds[#kinds + 1] = kind
						looseStats.Bagged += 1
					else
						soldMoney += slotValue[id]
						looseStats.Sold += 1
					end
					markRemoved(id)
					table.insert(got, id)
					progress = true
				end
			end
		end
		looseStats.Groups += 1
	end
	if #got > 0 then
		refreshAroundAll(got)
		if soldMoney > 0 then
			local sold = LoopState.SellFromVault(soldMoney)
			if sold > 0 then
				LoopState.GiveTokensToAll(sold / LoopConfig.MoneyPerToken)
			end
		end
	end
	looseStats.Ms += (os.clock() - t0) * 1000
	return left, got
end

-- Landslides (Agent A, 2026-11-23, user: late in a match the mountain leaves column-shaped heaps; real physics would cost
-- too much, so the pile settles on the slot grid instead; record A-2026-11-23-loose-clusters). After a take, the top item
-- of a column slides into the lowest empty spot of an adjacent column when the column is a spire: at least SLIDE_LOW of
-- its 8 neighbour columns are lower by more than tan(ReposeAngle) x the distance (a column or a peak, not a wall of the
-- mountain, which keeps its shape), and the spot is lower by that much too. The spot must be a slot that was dug (so the mountain never grows past its first shape), rest on
-- something (isSupported) and be clear of players; the top must hold nothing up. The item keeps its kind and value (no
-- money moves; the gem flag moves with a diamond), its part moves with it and clients animate the move (RemoteEvent
-- ReplicatedStorage/WH_MountainSlide, StarterPlayerScripts/MountainSlide). Up to SLIDE_BUDGET moves a take, then the loose
-- group check runs on the takes and the emptied spots. A slow sweep queues every column in turn, so spires far from
-- any digging settle too. On with LoopConfig.Mountain.Landslide (on since 2026-11-23; in Studio also the
-- ReplicatedStorage attribute DevLandslide).
local SLIDE_TAN = math.tan(math.rad((M :: any).ReposeAngle or 55))
local SLIDE_BUDGET = 30 -- slides a take may run at once
local SLIDE_STEP = 6 -- slides per Heartbeat for the columns a take left queued
local SLIDE_CHECKS_TAKE = 400 -- column checks a take may run at once (2026-11-23: a 1,200-check pass took 14.8 ms)
local SLIDE_CHECKS_STEP = 150 -- column checks per Heartbeat
local SWEEP_COLS = 25 -- (user 2026-11-23: "this system works wonderfully") columns queued per Heartbeat by the slow sweep of
-- the whole mountain, so spires far from any digging settle too (a full pass every few seconds)
local SLIDE_LOW = 5 -- neighbour columns (of 8) that must be much lower: a spire, not a wall
-- (A, 2026-11-28, record A-2026-11-28-steep-slides; user: late in a heist the Domino Chip leaves spiky heaps that it can
-- hardly dig, "possiamo far cadere e rendere montagne piu schiacciate"; answers: from when someone owns the Domino Chip,
-- 55 degrees) the steep rule: while someone in the server owns STEEP_TOOL, a column's top slides when ANY neighbour
-- column is lower by more than tan(55) x the distance (walls and steps too, not only spires). The budgets, the dug-spot
-- rule, the player clearance, the hanger rule and the animation stay the same.
local STEEP_TOOL = "DominoChip"
local STEEP_TAN = math.tan(math.rad(55))
local steepCache, steepAt = false, -math.huge
local function steepOn(): boolean
	local now = os.clock()
	if now - steepAt < 1 then
		return steepCache
	end
	steepAt = now
	steepCache = false
	for _, pl in game:GetService("Players"):GetPlayers() do
		local owned = pl:GetAttribute("ToolsOwned")
		if typeof(owned) == "string" and string.find("," .. owned .. ",", "," .. STEEP_TOOL .. ",", 1, true) then
			steepCache = true
			break
		end
	end
	return steepCache
end
local slideStats = { Moves = 0, Ms = 0, MaxMs = 0 }
local IS_STUDIO = game:GetService("RunService"):IsStudio()
local slideRemote: RemoteEvent = (function()
	local found = ReplicatedStorage:FindFirstChild("WH_MountainSlide")
	if found and found:IsA("RemoteEvent") then
		return found
	end
	local r = Instance.new("RemoteEvent")
	r.Name = "WH_MountainSlide"
	r.Parent = ReplicatedStorage
	return r
end)()
local function slidesOn(): boolean
	return (M :: any).Landslide == true or (IS_STUDIO and ReplicatedStorage:GetAttribute("DevLandslide") == true)
end
local function colIJ(ck: number): (number, number)
	return ck // 4000 - 1000, ck % 4000 - 1000
end
-- the lowest empty spot of column `ck` that would rest on something (the first few above its top), or nil
local function spotIn(ck: number): number?
	local list = colSlots[ck]
	if not list then
		return nil
	end
	local t = math.min(colTop[ck], #list + 1)
	for k = t - 1, math.max(1, t - 3), -1 do
		local e = list[k]
		if not present[e] and isSupported(e) then
			return e
		end
	end
	return nil
end
local function slideItem(from: number, to: number, moved: { { any } })
	if refreshQueue.Leaving[to] then -- (A, 2026-12-24) the taken item's part still waits in this spot: it leaves first
		refreshQueue.Leaving[to] = nil
		refresh(to)
	end
	slotKind[to] = slotKind[from]
	slotValue[to] = slotValue[from]
	gemPaid[to] = gemPaid[from]
	gemPaid[from] = nil
	present[from] = false
	present[to] = true
	table.insert(removedStack, from) -- the emptied spot can take put-back money later, like a taken one
	local ck = colOf[from]
	local list = colSlots[ck]
	local t = colTop[ck]
	while t <= #list and not present[list[t]] do
		t += 1
	end
	colTop[ck] = t
	colTop[colOf[to]] = math.min(colTop[colOf[to]], colPos[to])
	local part = parts[from]
	if part then
		parts[from] = nil
		grabbableShown[from] = nil
		lockedAt[from] = nil
		steepShown[from] = nil
		part:SetAttribute("Slot", to)
		part:SetAttribute("Steep", nil)
		part.CFrame = slotCFrame[to]
		parts[to] = part
		table.insert(moved, { part, slotCFrame[from], slotCFrame[to] })
	end
end
-- columns waiting for a check: a take queues the columns around it, and what its own budget does not reach is checked
-- a few at a time on the next Heartbeats (a big Domino Chip take changes hundreds of columns)
local slideQueue: { number } = {}
local slideQueued: { [number]: boolean } = {}
local slideHead = 1
local function slidePush(ck: number)
	if not slideQueued[ck] and colSlots[ck] then
		slideQueued[ck] = true
		table.insert(slideQueue, ck)
	end
end
-- what would hang if `top` left: nil when nothing does; the one item when exactly one does and it holds nothing up itself
-- (it then drops into the spot `top` leaves, like sand); false when more would hang
local function hangerOf(top: number): number | boolean | nil
	local found: number? = nil
	for _, a in dep[top] do
		if present[a] and not isSupported(a, top) then
			if found then
				return false
			end
			found = a
		end
	end
	if found and not holdsNothingUp(found) then
		return false
	end
	return found
end
-- runs queued column checks, at most `budget` slides; returns the spots the slides emptied
local function runSlides(budget: number, maxChecks: number): { number }
	local vacated: { number } = {}
	local t0 = os.clock()
	local bodies: { Vector3 } = {}
	for _, pl in game:GetService("Players"):GetPlayers() do
		local root = pl.Character and pl.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(bodies, root.Position)
		end
	end
	local moved: { { any } } = {}
	local targets: { number } = {}
	local checks = 0 -- column checks are capped too, so one call never runs long
	local slideTan, slideLow = SLIDE_TAN, SLIDE_LOW
	if steepOn() then -- (A, 2026-11-28) the steep rule (see STEEP_TOOL)
		slideTan, slideLow = STEEP_TAN, 1
	end
	while slideHead <= #slideQueue and #vacated < budget and checks < maxChecks do
		local ck = slideQueue[slideHead]
		slideHead += 1
		checks += 1
		slideQueued[ck] = nil
		local list = colSlots[ck]
		local top = list and list[colTop[ck]]
		local ci, cj = colIJ(ck)
		local spire = false
		if top and present[top] then
			local low = 0
			for di = -1, 1 do
				for dj = -1, 1 do
					if di ~= 0 or dj ~= 0 then
						local nk = key(ci + di, cj + dj)
						local nl = colSlots[nk]
						local nt = nl and nl[colTop[nk]]
						local h = if nt then slotTop[nt] else mountainOrigin.Y
						if slotTop[top] - h > math.sqrt(di * di + dj * dj) * COL * slideTan then
							low += 1
						end
					end
				end
			end
			spire = low >= slideLow
		end
		local hanger = if top and spire then hangerOf(top) else false
		if top and spire and hanger ~= false then
			local p = slotCFrame[top].Position
			local best: number? = nil
			local bestDrop = 0
			for di = -1, 1 do
				for dj = -1, 1 do
					if di ~= 0 or dj ~= 0 then
						local e = spotIn(key(ci + di, cj + dj))
						if e then
							local q = slotCFrame[e].Position
							local dx, dz = q.X - p.X, q.Z - p.Z
							local drop = slotTop[top] - slotTop[e] - math.sqrt(dx * dx + dz * dz) * slideTan
							if drop > bestDrop then
								local clear = true
								for _, bp in bodies do
									local bx, bz = q.X - bp.X, q.Z - bp.Z
									if bx * bx + bz * bz < 6.25 and q.Y > bp.Y - 4 and q.Y < bp.Y + 3 then
										clear = false
										break
									end
								end
								if clear then
									best, bestDrop = e, drop
								end
							end
						end
					end
				end
			end
			if best then
				slideItem(top, best, moved)
				table.insert(targets, best)
				if typeof(hanger) == "number" then
					-- the one item that rested on it drops into its spot
					slideItem(hanger, top, moved)
					table.insert(vacated, hanger)
					table.insert(targets, top)
					local hi, hj = colIJ(colOf[hanger])
					slidePush(key(hi, hj))
				else
					table.insert(vacated, top)
				end
				local bi, bj = colIJ(colOf[best :: number])
				for di = -1, 1 do
					for dj = -1, 1 do
						slidePush(key(ci + di, cj + dj))
						slidePush(key(bi + di, bj + dj))
					end
				end
			end
		end
	end
	if slideHead > #slideQueue then
		slideQueue = {}
		slideHead = 1
	end
	if #vacated > 0 then
		local changed = table.clone(vacated)
		for _, t in targets do
			table.insert(changed, t)
		end
		refreshAroundAll(changed)
		if #moved > 0 then
			slideRemote:FireAllClients(moved)
		end
		slideStats.Moves += #vacated
	end
	local ms = (os.clock() - t0) * 1000
	slideStats.Ms += ms
	slideStats.MaxMs = math.max(slideStats.MaxMs, ms)
	return vacated
end
-- a take: queues the columns around the slots `removed` just lost, runs up to SLIDE_BUDGET slides now; returns the
-- spots the slides emptied
local function slideAround(removed: { number }): { number }
	if #removed == 0 or not slidesOn() then
		return {}
	end
	for _, id in removed do
		local ci, cj = colIJ(colOf[id])
		for di = -1, 1 do
			for dj = -1, 1 do
				slidePush(key(ci + di, cj + dj))
			end
		end
	end
	return runSlides(SLIDE_BUDGET, SLIDE_CHECKS_TAKE)
end
-- (2026-11-23, the user saw isolated pieces left) groups that no take saw being cut off (a landslide that ran on its own,
-- money put back by Restore): the slow sweep looks at each column's top item, and the background slides at what they
-- emptied. A group of at most LOOSE_MAX items is sold (burned at once, tokens to everyone like the furnace).
local function smallGroupOf(s: number): { number }?
	local comp = { s }
	local seen: { [number]: boolean } = { [s] = true }
	local i = 1
	while i <= #comp do
		local c = comp[i]
		i += 1
		for pass = 1, 3 do
			local list = if pass == 1 then side[c] elseif pass == 2 then above[c] else below[c]
			for _, n in list do
				if present[n] and not seen[n] then
					if #comp >= LOOSE_MAX then
						return nil
					end
					seen[n] = true
					comp[#comp + 1] = n
				end
			end
		end
	end
	return comp
end
local function sellGroups(groups: { { number } })
	local got: { number } = {}
	local money = 0
	for _, group in groups do
		table.sort(group, function(a, b)
			return slotLayer[a] > slotLayer[b]
		end)
		local progress = true
		while progress do
			progress = false
			for _, id in group do
				if present[id] and holdsNothingUp(id) then
					money += slotValue[id]
					markRemoved(id)
					table.insert(got, id)
					progress = true
				end
			end
		end
		looseStats.Swept += 1
	end
	if #got > 0 then
		refreshAroundAll(got)
		looseStats.Sold += #got
		local sold = LoopState.SellFromVault(money)
		if sold > 0 then
			LoopState.GiveTokensToAll(sold / LoopConfig.MoneyPerToken)
		end
	end
end
local function sweepLoose(ck: number)
	local list = colSlots[ck]
	local top = list and list[colTop[ck]]
	if top and present[top] then
		local g = smallGroupOf(top)
		if g then
			sellGroups({ g })
		end
	end
end
local sweepKeys: { number } = {}
local sweepIndex = 1
game:GetService("RunService").Heartbeat:Connect(function()
	local sliding = slidesOn()
	local loose = looseOn()
	if building or LoopState.IsCompleted() or (not sliding and not loose) then
		return
	end
	-- the slow sweep: a few more columns of the whole mountain each frame (the key list is rebuilt every pass, so a
	-- rebuilt crew mountain is picked up)
	if sweepIndex > #sweepKeys then
		sweepKeys = {}
		for ck in colSlots do
			table.insert(sweepKeys, ck)
		end
		sweepIndex = 1
	end
	for _ = 1, SWEEP_COLS do
		local ck = sweepKeys[sweepIndex]
		if not ck then
			break
		end
		sweepIndex += 1
		if sliding then
			slidePush(ck)
		end
		if loose then
			sweepLoose(ck)
		end
	end
	if sliding and slideHead <= #slideQueue then
		local vacated = runSlides(SLIDE_STEP, SLIDE_CHECKS_STEP)
		if #vacated > 0 and loose then
			sellGroups(cutOffGroups(vacated))
		end
	end
end)
-- the takes plus the spots the slides emptied (what the loose group check looks around)
local function withSlides(removed: { number }): { number }
	local vacated = slideAround(removed)
	if #vacated == 0 then
		return removed
	end
	local all = table.clone(removed)
	for _, v in vacated do
		table.insert(all, v)
	end
	return all
end

-- Talents (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): told of every take by the Hand (Grab) or a tool
-- (TakeSlots): the player, how many items, the last item's slot id. TalentSystem sets it (SetCollectHook). Extra items from
-- a talent (TakeBonus) never come through here, so they never feed a talent again.
local collectHook: ((Player, number, number) -> ())? = nil
function VaultSystem.SetCollectHook(fn: (Player, number, number) -> ())
	collectHook = fn
end
-- (A, 2026-12-03, record A-2026-12-03-eight-item-list) more listeners of every take (EventBuffService: a won raid's /
-- juggernaut's GRAB AMOUNT asks for extra items with TakeBonus, like the talents); the talents' hook stays the first
local moreCollectHooks: { (Player, number, number) -> () } = {}
function VaultSystem.AddCollectHook(fn: (Player, number, number) -> ())
	table.insert(moreCollectHooks, fn)
end
local function collected(player: Player, n: number, lastId: number?)
	local hook = collectHook
	if hook and n > 0 and lastId then
		hook(player, n, lastId)
	end
	if n > 0 and lastId then
		for _, more in moreCollectHooks do
			local ok, err = pcall(more, player, n, lastId)
			if not ok then
				warn("[VaultSystem] a collect hook failed: " .. tostring(err))
			end
		end
	end
end

-- Vault gems (Agent B, 2026-11-18, record B-2026-11-18-vault-gems; user: "ogni volta che si raccoglie una gemma dal vault
-- viene considerata anche come +1 gemma"): every diamond taken from the mountain (Hand, tools, talent extras) also gives
-- its taker +1 gem, the saved currency (LoopState.AddCurrency -> PlayerData). Once per diamond slot per mountain: a
-- diamond put back on the mountain (Restore) pays nothing the next time, and loose loot never pays (it is not taken here).
-- The diamond itself is still bag money ($250) as before.
-- Difficulty (B, 2026-11-20, record B-2026-11-20-difficulty-maps): the gems x the difficulty's Gems (HARD x1.5, IMPOSSIBLE
-- x2.5), the fraction carried per player by Systems/DifficultySystem (required on first use).
local difficulty: any = nil
local function payGems(player: Player, ids: { number })
	local n = 0
	for _, id in ids do
		if slotKind[id] == "Diamond" and not gemPaid[id] then
			gemPaid[id] = true
			n += 1
		end
	end
	if n > 0 then
		difficulty = difficulty or require(script.Parent:WaitForChild("DifficultySystem") :: ModuleScript)
		local gems = difficulty.ScaleGems(player, n)
		if gems > 0 then
			LoopState.AddCurrency(player, 0, gems)
		end
	end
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
	-- (B, 2026-11-27, release review #11) only in the heist: never from the hideout lobby (a modified client could reach the
	-- mountain and take diamonds, whose gems are saved), never before the start (InGame) nor once out (Eliminated)
	if player:GetAttribute("InLobby") == true or player:GetAttribute("InGame") ~= true or player:GetAttribute("Eliminated") == true then
		return nil, nil
	end
	if player:GetAttribute("Downed") == true then -- (Agent A, 2026-11-22) a downed player waits for a revive
		return nil, nil
	end
	if LoopState.IsCompleted() or building then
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
		LoopState.Notify(player, "Bag full: take it to a burn machine", "bad:bag")
		return nil
	end
	local perGrab = player:GetAttribute("GrabBundles")
	local count = if typeof(perGrab) == "number" then perGrab else LoopConfig.GrabBundles
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	local money = 0
	local items = Economy.EmptyItems()
	local lift = liftOf(player) -- Economy v5: the Hand takes single items only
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
		if not parts[n] or not present[n] or slotLift(n) > lift then
			return false
		end
		local slide = slidesWith(n, grace)
		if not slide then
			return false
		end
		local spots = slotSpots(n)
		for _, a in slide do
			if slotLift(a) > lift then
				return false -- it would drag along a pack this tool can't lift
			end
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
		for _, n in collectBundles(id, count + #chosen, eye, left, range, lift) do
			if #chosen >= count then
				break
			end
			-- checked again: the slots chosen before it are gone now
			if not chosenSet[n] and slotSpots(n) <= left and slotLift(n) <= lift and isGrabbable(n) then
				choose(n)
			end
		end
	end
	for _, n in chosen do
		taken[#taken + 1] = slotCFrame[n]
		kinds[#kinds + 1] = slotKind[n]
		money += slotValue[n]
		items[kinds[#kinds]] += 1
	end
	refreshAroundAll(chosen)
	if #taken == 0 then
		LoopState.Notify(player, "Bag full: take it to a burn machine", "bad:bag")
		return nil
	end
	local cut: { number }
	left, cut = takeCutOff(player, withSlides(chosen), lift, left, items, taken, kinds) -- landslides, loose groups (2026-11-23)
	LoopState.TakeFromVault(player, items)
	payGems(player, chosen)
	if #cut > 0 then
		payGems(player, cut)
	end
	collected(player, #chosen, chosen[#chosen])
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
	if player:GetAttribute("Downed") == true then -- (Agent A, 2026-11-22) a downed player waits for a revive
		return {}, {}, 0
	end
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	if LoopState.IsCompleted() or building or maxCount < 1 then
		return taken, kinds, 0
	end
	local left = LoopState.GetBagFree(player)
	local items = Economy.EmptyItems()
	local lift = liftOf(player) -- Economy v5: the equipped tool's largest pack
	local removed: { number } = {}
	local grace = if predicted then graceFor(player) else 0
	local counted = 0 -- slots of `ids` taken (what slid along is not counted)
	local slidCF: { CFrame } = {}
	local slidKinds: { string } = {}
	local function take(id: number, cfs: { CFrame }, kds: { string })
		left -= slotSpots(id)
		local kind = slotKind[id]
		cfs[#cfs + 1] = slotCFrame[id]
		kds[#kds + 1] = kind
		items[kind] += 1
		markRemoved(id)
		table.insert(removed, id)
	end
	local function tryTake(id: number, isPredicted: boolean): boolean
		if not parts[id] or not present[id] or slotSpots(id) > left or slotLift(id) > lift then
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
				if slotLift(a) > lift then
					return false -- it would drag along a pack this tool can't lift
				end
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
	local cut: { number } = {}
	if #removed > 0 then
		left, cut = takeCutOff(player, withSlides(removed), lift, left, items, taken, kinds) -- landslides, loose groups (2026-11-23)
	end
	if #taken > 0 then
		LoopState.TakeFromVault(player, items)
		payGems(player, removed)
		if #cut > 0 then
			payGems(player, cut)
		end
		collected(player, #removed, removed[#removed])
		if LoopState.GetVault() <= 0 then
			LoopState.Notify(player, "The vault is empty")
		end
	end
	return taken, kinds, #slidCF
end

-- Talents (Agent B, 2026-11-18, record B-2026-11-18-gem-skill-tree): extra items for a player's talents (Raccolta
-- fortunata, Effetto domino, Mani d'oro, Adrenalina). Up to n grabbable items next to `nearId` (the last item that player
-- took) that the equipped tool lifts and that fit in the bag; the same accounting as any take (TakeFromVault), so the money
-- only moves from the vault to the bag. They do not call the collect hook (no talent on talent). Returns the CFrames and
-- kinds taken; the caller sends the pickup effect.
local BONUS_REACH = 6 -- studs around the last item taken
function VaultSystem.TakeBonus(player: Player, nearId: number, n: number): ({ CFrame }, { string })
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	if LoopState.IsCompleted() or building or n < 1 or typeof(nearId) ~= "number" or not slotCFrame[nearId] then
		return taken, kinds
	end
	local left = LoopState.GetBagFree(player)
	if left < 1 then
		return taken, kinds
	end
	local lift = liftOf(player)
	local items = Economy.EmptyItems()
	local removed: { number } = {}
	for _, id in collectBundles(nearId, n + 4, slotCFrame[nearId].Position, left, BONUS_REACH, lift) do
		if #removed >= n then
			break
		end
		-- checked again: the items taken before it are gone now
		if present[id] and parts[id] and slotSpots(id) <= left and slotLift(id) <= lift and isGrabbable(id) then
			left -= slotSpots(id)
			markRemoved(id)
			table.insert(removed, id)
			taken[#taken + 1] = slotCFrame[id]
			kinds[#kinds + 1] = slotKind[id]
			items[slotKind[id]] += 1
		end
	end
	if #removed > 0 then
		refreshAroundAll(removed)
		local cut: { number }
		left, cut = takeCutOff(player, withSlides(removed), lift, left, items, taken, kinds) -- landslides, loose groups (2026-11-23)
		LoopState.TakeFromVault(player, items)
		payGems(player, removed)
		if #cut > 0 then
			payGems(player, cut)
		end
	end
	return taken, kinds
end

-- (Agent A, 2026-12-13, record A-2026-12-13-throwable-slot) the PIGGY POP's burst (Systems/PiggyPopShop): every present item
-- within `radius` of `centre`, nearest first, up to maxCount, whatever the player's tool lifts and however full the bag is
-- (LoopState.TakeFromVault's overCapacity: the bag may go above its capacity, as with the MAX TOOL). What the burst leaves
-- hanging is shaken loose into the bag too (takeCutOff with no lift or room limit). Otherwise the same accounting as any
-- take: TakeFromVault, the gems, the collect hooks. Returns the CFrames and kinds taken.
local BURST_ROOM = 1000000
local function burstIds(centre: Vector3, radius: number): { { Id: number, D: number } }
	local near: { { Id: number, D: number } } = {}
	local ci, cj = columnOf(centre.X, centre.Z)
	local rings = math.ceil(radius / COL) + 1
	for di = -rings, rings do
		for dj = -rings, rings do
			local list = colSlots[key(ci + di, cj + dj)]
			if list then
				for _, id in list do
					if present[id] and parts[id] then
						local d = (slotCFrame[id].Position - centre).Magnitude
						if d <= radius then
							table.insert(near, { Id = id, D = d })
						end
					end
				end
			end
		end
	end
	table.sort(near, function(a, b)
		return a.D < b.D
	end)
	return near
end
-- (Studio tests) how many present items a burst at `centre` could reach
function VaultSystem.CountBurst(centre: Vector3, radius: number): number
	return #burstIds(centre, radius)
end
function VaultSystem.TakeBurst(player: Player, centre: Vector3, radius: number, maxCount: number): ({ CFrame }, { string })
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	if player:GetAttribute("Downed") == true or LoopState.IsCompleted() or building or maxCount < 1 then
		return taken, kinds
	end
	local items = Economy.EmptyItems()
	local removed: { number } = {}
	for _, n in burstIds(centre, radius) do
		if #removed >= maxCount then
			break
		end
		local id = n.Id
		local kind = slotKind[id]
		markRemoved(id)
		table.insert(removed, id)
		taken[#taken + 1] = slotCFrame[id]
		kinds[#kinds + 1] = kind
		items[kind] += 1
	end
	if #removed == 0 then
		return taken, kinds
	end
	refreshAroundAll(removed)
	local _, cut = takeCutOff(player, withSlides(removed), math.huge, BURST_ROOM, items, taken, kinds)
	LoopState.TakeFromVault(player, items, true)
	payGems(player, removed)
	if #cut > 0 then
		payGems(player, cut)
	end
	collected(player, #removed, removed[#removed])
	if LoopState.GetVault() <= 0 then
		LoopState.Notify(player, "The vault is empty")
	end
	return taken, kinds
end

-- Avalanches (Agent A, 2026-12-22, record A-2026-12-22-gameplay-feel-build; ServerScriptService/AvalancheService): items that
-- came loose and lie on the floor as heaps. They are off the mountain but still in the vault's money, items and spots
-- (floorPile is added wherever those are published), until TakeFloor puts them in a bag.
-- Loosen: up to maxCount items that the player's tool lifts, around `centre`, peeled from the surface inwards as grabs would.
function VaultSystem.Loosen(player: Player, centre: Vector3, maxCount: number): ({ CFrame }, { string })
	local taken: { CFrame } = {}
	local kinds: { string } = {}
	if LoopState.IsCompleted() or building or maxCount < 1 then
		return taken, kinds
	end
	local lift = liftOf(player)
	local items = Economy.EmptyItems()
	local removed: { number } = {}
	-- every item of the bowl, hidden ones too (burstIds lists only those with a part), nearest first
	local radius = math.clamp((maxCount * 0.66) ^ (1 / 3) * 1.25, 3, 11)
	local near: { { Id: number, D: number } } = {}
	local ci, cj = columnOf(centre.X, centre.Z)
	local rings = math.ceil(radius / COL) + 1
	for di = -rings, rings do
		for dj = -rings, rings do
			for _, id in colSlots[key(ci + di, cj + dj)] or {} do
				local d = (slotCFrame[id].Position - centre).Magnitude
				if present[id] and d <= radius and slotLift(id) <= lift then
					table.insert(near, { Id = id, D = d })
				end
			end
		end
	end
	table.sort(near, function(a, b)
		return a.D < b.D
	end)
	local progress = true
	while progress and #removed < maxCount do
		progress = false
		for _, n in near do
			local id = n.Id
			if present[id] and isGrabbable(id) then
				local kind = slotKind[id]
				floorPile.Items += 1
				floorPile.Spots += KINDS[kind].Spots
				markRemoved(id)
				table.insert(removed, id)
				taken[#taken + 1] = slotCFrame[id]
				kinds[#kinds + 1] = kind
				progress = true
				if #removed >= maxCount then
					break
				end
			end
		end
	end
	if #removed == 0 then
		return taken, kinds
	end
	refreshAroundAll(removed)
	local before = #taken
	local _, cut = takeCutOff(player, withSlides(removed), lift, BURST_ROOM, items, taken, kinds) -- what hangs falls too
	for i = before + 1, #taken do
		floorPile.Items += 1
		floorPile.Spots += KINDS[kinds[i]].Spots
	end
	LoopState.SetVaultItems(presentCount + floorPile.Items)
	LoopState.SetVaultSpots(presentSpots + floorPile.Spots)
	payGems(player, removed)
	if #cut > 0 then
		payGems(player, cut)
	end
	return taken, kinds
end

-- moves up to maxCount items of a heap (`heap`: its items by kind, changed here) into the player's bag, each kind in
-- proportion, within the bag's room and the tool's lift; returns what was taken and how many
-- nearId (user, 2026-12-24, "Si, valgono"): the talents, classes and GRAB boosts count these items as any take; their extra
-- items come from the mountain next to that slot
function VaultSystem.TakeFloor(player: Player, heap: { [string]: number }, maxCount: number, nearId: number?): ({ [string]: number }, number)
	local got = Economy.EmptyItems()
	if LoopState.IsCompleted() or building or maxCount < 1 then
		return got, 0
	end
	local lift = liftOf(player)
	local room = LoopState.GetBagFree(player)
	local names: { string } = {}
	local can = 0
	for kind, n in heap do
		if n > 0 and KINDS[kind].Lift <= lift then
			table.insert(names, kind)
			can += n
		end
	end
	if can == 0 or room < 1 then
		return got, 0
	end
	table.sort(names)
	local count, spots, left = 0, 0, math.min(maxCount, can)
	local share = left / can
	for pass = 1, 2 do -- first in proportion, then whatever still fits
		for _, kind in names do
			local avail = heap[kind] - got[kind]
			local n = math.min(avail, left - count, if pass == 1 then math.floor(heap[kind] * share) else avail)
			n = math.min(n, math.floor((room - spots) / KINDS[kind].Spots))
			if n > 0 then
				got[kind] += n
				count += n
				spots += n * KINDS[kind].Spots
			end
		end
	end
	if count == 0 or LoopState.TakeFromVault(player, got) <= 0 then
		return Economy.EmptyItems(), 0
	end
	for kind, n in got do
		if n > 0 then
			heap[kind] -= n
		end
	end
	floorPile.Items = math.max(0, floorPile.Items - count)
	floorPile.Spots = math.max(0, floorPile.Spots - spots)
	LoopState.SetVaultItems(presentCount + floorPile.Items)
	LoopState.SetVaultSpots(presentSpots + floorPile.Spots)
	task.spawn(collected, player, count, nearId) -- (an error in a listener must not lose the count of the heap)
	return got, count
end

function VaultSystem.SlotPosition(id: number): Vector3?
	local cf = slotCFrame[id]
	return if cf then cf.Position else nil
end
function VaultSystem.BuildSerial(): number
	return floorPile.Serial
end
function VaultSystem.FloorY(): number
	return mountainOrigin.Y
end
-- the top of the pile at (x, z); nil where there is none
function VaultSystem.SurfaceAt(x: number, z: number): Vector3?
	local ck = key(columnOf(x, z))
	local list = colSlots[ck]
	local id = if list then list[colTop[ck]] else nil
	return if id and present[id] then slotCFrame[id].Position else nil
end
-- the pile's top item nearest to a point, seen from above (within 16 studs); nil where there is none
function VaultSystem.PileNear(at: Vector3): number?
	local ci, cj = columnOf(at.X, at.Z)
	for ring = 0, math.ceil(16 / COL) do
		local best: number?, bestD = nil, math.huge
		for di = -ring, ring do
			for dj = -ring, ring do
				if math.max(math.abs(di), math.abs(dj)) == ring then
					local ck = key(ci + di, cj + dj)
					local list = colSlots[ck]
					local id = if list then list[colTop[ck]] else nil
					if id and present[id] and (slotCFrame[id].Position - at).Magnitude < bestD then
						best, bestD = id, (slotCFrame[id].Position - at).Magnitude
					end
				end
			end
		end
		if best then
			return best
		end
	end
	return nil
end
-- the clear floor below a point of the slope: outwards from the mountain's centre, the first 3 studs without a pile
function VaultSystem.FootBelow(from: Vector3): Vector3
	local out = Vector3.new(from.X - mountainOrigin.X, 0, from.Z - mountainOrigin.Z)
	local dir = if out.Magnitude > 1 then out.Unit else Vector3.zAxis
	local bare = 0
	for d = 0, 70 do
		local p = from + dir * d
		local top = VaultSystem.SurfaceAt(p.X, p.Z)
		bare = if top and top.Y - mountainOrigin.Y > 0.8 then 0 else bare + 1
		if bare >= 4 then
			return Vector3.new(p.X, mountainOrigin.Y, p.Z)
		end
	end
	return Vector3.new(from.X, mountainOrigin.Y, from.Z) + dir * 30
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
			local kind = slotKind[id]
			local fits = if want then (want[kind] or 0) > 0 else slotValue[id] <= remaining
			-- only where it rests on something real (Agent A, 2026-11-13: put-back items no longer hang in the air)
			if present[id] then
				table.remove(removedStack, index) -- refilled by a landslide (2026-11-23)
			elseif fits and isSupported(id, nil) then
				table.remove(removedStack, index)
				present[id] = true
				presentCount += 1
				presentSpots += KINDS[kind].Spots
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
	LoopState.SetVaultItems(presentCount + floorPile.Items)
	LoopState.SetVaultSpots(presentSpots + floorPile.Spots)
	if remaining > 0 then
		-- (A, 2026-12-16, record A-2026-12-16-fix-mechanics, CORE-4) money with no item left to stand for it could never be grabbed
		-- or burned, so the win (LoopState burned >= total) would never come: it leaves the vault as burned (no tokens: it left
		-- with the player)
		local gone = LoopState.SellFromVault(remaining)
		warn(string.format("[VaultSystem] could not put $%d back on the mountain (no matching grabbed slots): $%d counted as burned", remaining, gone))
	end
end

function VaultSystem.RemovePlayer(player: Player)
	grabCredit[player] = nil
end

-- (Studio tests) how many parts leave per frame (math.huge: all at once, as before 2026-12-24); returns how many wait
function VaultSystem.DebugLeavePace(n: number?): number
	if n and game:GetService("RunService"):IsStudio() then
		refreshQueue.AtOnce = n
	end
	return #refreshQueue.Leave - refreshQueue.LeaveHead + 1
end
-- Debug/test helper.
function VaultSystem.Stats(): { [string]: number }
	local instantiated, grabbable, goldParts = 0, 0, 0
	local partsByKind = Economy.EmptyItems()
	for id, part in parts do
		instantiated += 1
		if isGrabbable(id) then
			grabbable += 1
		end
		partsByKind[slotKind[id]] += 1
	end
	goldParts = partsByKind.Gold
	local gold, goldPresent, value, diamonds, diamondParts = 0, 0, 0, 0, partsByKind.Diamond
	local byKind = Economy.EmptyItems()
	for id = 1, slotCount do
		local kind = slotKind[id]
		byKind[kind] += 1
		if kind == "Diamond" then
			diamonds += 1
		end
		if kind == "Gold" then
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
		LooseGroups = looseStats.Groups,
		LooseBagged = looseStats.Bagged,
		LooseSold = looseStats.Sold,
		LooseMs = looseStats.Ms,
		LooseSwept = looseStats.Swept,
		SlideMoves = slideStats.Moves,
		SlideMs = slideStats.Ms,
		SlideMaxMs = slideStats.MaxMs,
		Pack5 = byKind.Pack5,
		Pack25 = byKind.Pack25,
		Pack100 = byKind.Pack100,
		Cash = byKind.Cash,
		Pack5Parts = partsByKind.Pack5,
		Pack25Parts = partsByKind.Pack25,
		Pack100Parts = partsByKind.Pack100,
		Height = height,
		Target = target,
		T_Spread = phase.Spread or 0,
		T_Candidates = phase.Candidates or 0,
		T_Place = phase.Place or 0,
		T_Neighbours = phase.Neighbours or 0,
		T_Kinds = phase.Kinds or 0,
		T_Parts = phase.Parts or 0,
		PoolParked = poolCount, -- (A, 2026-11-28) the part pool
		PoolReused = poolStats.Reused,
		PoolMade = poolStats.Made,
		PoolDestroyed = poolStats.Destroyed,
	}
end

-- (A, 2026-11-23, landslide tests) every spire column now (SLIDE_LOW lower neighbours) and why it has not slid: no spot
-- in a neighbour column, the spot not low enough, the top holds something up. Test use only.
function VaultSystem.DebugSpires(): { [string]: number }
	local out = { Spires = 0, NoSpot = 0, NotLowEnough = 0, HoldsUp = 0, WouldSlide = 0, Tall = 0 }
	for ck, list in colSlots do
		local top = list[colTop[ck]]
		if top and present[top] then
			local ci, cj = colIJ(ck)
			local low = 0
			for di = -1, 1 do
				for dj = -1, 1 do
					if di ~= 0 or dj ~= 0 then
						local nk = key(ci + di, cj + dj)
						local nl = colSlots[nk]
						local nt = nl and nl[colTop[nk]]
						local h = if nt then slotTop[nt] else mountainOrigin.Y
						if slotTop[top] - h > math.sqrt(di * di + dj * dj) * COL * SLIDE_TAN then
							low += 1
						end
					end
				end
			end
			if low >= SLIDE_LOW then
				out.Spires += 1
				if slotTop[top] - mountainOrigin.Y > 4 then
					out.Tall += 1
				end
				if hangerOf(top) == false then
					out.HoldsUp += 1
				else
					local p = slotCFrame[top].Position
					local anySpot, ok = false, false
					for di = -1, 1 do
						for dj = -1, 1 do
							if di ~= 0 or dj ~= 0 then
								local e = spotIn(key(ci + di, cj + dj))
								if e then
									anySpot = true
									local q = slotCFrame[e].Position
									local dx, dz = q.X - p.X, q.Z - p.Z
									if slotTop[top] - slotTop[e] - math.sqrt(dx * dx + dz * dz) * SLIDE_TAN > 0 then
										ok = true
									end
								end
							end
						end
					end
					if ok then
						out.WouldSlide += 1
					elseif anySpot then
						out.NotLowEnough += 1
					else
						out.NoSpot += 1
					end
				end
			end
		end
	end
	return out
end

-- (A, 2026-11-23, landslide demo; test use only, Studio) removes every item of the columns within `rings` of the column at
-- `pos` except that column, leaving a pillar (no money moves: the vault total is off afterwards); returns the items removed
function VaultSystem.DebugCarve(pos: Vector3, rings: number): number
	if not IS_STUDIO then
		return 0
	end
	local ci, cj = columnOf(pos.X, pos.Z)
	local removed: { number } = {}
	for di = -rings, rings do
		for dj = -rings, rings do
			if di ~= 0 or dj ~= 0 then
				local list = colSlots[key(ci + di, cj + dj)]
				if list then
					for _, id in list do
						if present[id] then
							markRemoved(id)
							table.insert(removed, id)
						end
					end
				end
			end
		end
	end
	refreshAroundAll(removed)
	drainRefresh(nil) -- (A, 2026-11-28) tests see the result at once
	return #removed
end
-- (test use only) queues the columns within `rings` of the column at `pos` and runs the slides (also on the next Heartbeats)
function VaultSystem.DebugSlideAt(pos: Vector3, rings: number): number
	local ci, cj = columnOf(pos.X, pos.Z)
	for di = -rings, rings do
		for dj = -rings, rings do
			slidePush(key(ci + di, cj + dj))
		end
	end
	return #runSlides(SLIDE_BUDGET, SLIDE_CHECKS_TAKE)
end

-- (A, 2026-11-23, loose group tests; test use only) every group of present items cut off from the rest (grid adjacency
-- side / above / below) up to `maxSize` items: how many of 1-9 items (LOOSE_MAX), how many bigger, and a few samples
function VaultSystem.DebugIsolated(maxSize: number): { any }
	local seen: { [number]: boolean } = {}
	local small, medium = 0, 0
	local samples: { string } = {}
	for id = 1, slotCount do
		if present[id] and not seen[id] then
			local comp = { id }
			seen[id] = true
			local i = 1
			local big = false
			while i <= #comp do
				local c = comp[i]
				i += 1
				for pass = 1, 3 do
					local list = if pass == 1 then side[c] elseif pass == 2 then above[c] else below[c]
					for _, n in list do
						if present[n] and not seen[n] then
							seen[n] = true
							comp[#comp + 1] = n
						end
					end
				end
				if #comp > maxSize then
					big = true
				end
			end
			if not big then
				if #comp <= LOOSE_MAX then
					small += 1
				else
					medium += 1
				end
				if #samples < 12 then
					local kinds: { [string]: number } = {}
					for _, s in comp do
						kinds[slotKind[s]] = (kinds[slotKind[s]] or 0) + 1
					end
					local ks = {}
					for k, n in kinds do
						table.insert(ks, k .. "x" .. n)
					end
					local p = slotCFrame[comp[1]].Position
					table.insert(samples, string.format("%d items (%s) at %.0f,%.0f,%.0f", #comp, table.concat(ks, " "), p.X, p.Y, p.Z))
				end
			end
		end
	end
	return { Small = small, Medium = medium, Samples = samples }
end

-- (A, 2026-11-26, test use only) the front swap's numbers: packs found at the front in FRONT_BANDS and how many swapped
function VaultSystem.DebugFrontStats(): { [string]: any }
	return table.clone(frontStats)
end
-- (A, 2026-11-26, test use only, Studio) removes the front's present items of depth bands 1 .. bandMax, to look at the
-- band under them; no money moves (the vault total is off afterwards). Returns the items removed.
function VaultSystem.DebugPeelFront(bandMax: number): number
	local origin = frontOrigin
	if not game:GetService("RunService"):IsStudio() or not origin then
		return 0
	end
	local cosMax = math.cos(math.rad(FRONT_ANGLE))
	local fdir = Vector3.new(FRONT_DIR.X, 0, FRONT_DIR.Z).Unit
	local removed: { number } = {}
	for id, isThere in present do
		if isThere and (slotBand[id] or 99) <= bandMax then
			local p = slotCFrame[id].Position
			local d = Vector3.new(p.X - origin.X, 0, p.Z - origin.Z)
			if d.Magnitude > 0.01 and d.Unit:Dot(fdir) >= cosMax then
				markRemoved(id)
				table.insert(removed, id)
			end
		end
	end
	refreshAroundAll(removed)
	drainRefresh(nil) -- (A, 2026-11-28) tests see the result at once
	return #removed
end

-- (A, 2026-11-22, fast server start) a fingerprint of all the slot data (placement, kinds, neighbours, support, columns,
-- drawn parts): the same mountain always gives the same string. Used to prove that faster build code builds the same pile.
-- (A, 2026-12-22, record A-2026-12-22-gameplay-feel-build) Studio: what each lift can reach on this mountain. Digs the slots in
-- a random order (no reach limit, the real support and slope rules), every item lifts[1] allows, then lifts[2] ...; the
-- items and money so far at each step, and at the first `marks` items. Rebuild afterwards: the slots are really gone.
function VaultSystem.DebugLiftProbe(lifts: { number }, marks: { number }, seed: number): { any }
	assert(game:GetService("RunService"):IsStudio(), "Studio only")
	local prng = Random.new(seed)
	local rows: { any } = {}
	local count, money, steps = 0, 0, 0
	for _, lift in lifts do
		local again = true
		while again do
			again = false
			local list: { number } = {}
			local listed: { [number]: boolean } = {}
			for id = 1, slotCount do
				if present[id] and slotLift(id) <= lift and isGrabbable(id) then
					table.insert(list, id)
					listed[id] = true
				end
			end
			while #list > 0 do
				local i = prng:NextInteger(1, #list)
				local id = list[i]
				list[i] = list[#list]
				list[#list] = nil
				listed[id] = nil
				if present[id] and isGrabbable(id) then
					again = true
					count += 1
					money += slotValue[id]
					markRemoved(id)
					if table.find(marks, count) then
						table.insert(rows, { First = count, Money = money })
					end
					for _, near in { above[id], below[id], side[id], supp[id], dep[id] } do
						for _, n in near do
							if present[n] and not listed[n] and slotLift(n) <= lift then
								listed[n] = true
								table.insert(list, n)
							end
						end
					end
				end
				steps += 1
				if steps % 6000 == 0 then
					task.wait()
				end
			end
		end
		table.insert(rows, { Lift = lift, Count = count, Money = money })
	end
	return rows
end

function VaultSystem.DebugFingerprint(): string
	local M31 = 2147483647
	local function mixList(h: number, list: { number }?): number
		if not list then
			return (h * 31 + 7) % M31
		end
		h = (h * 31 + #list) % M31
		for _, v in list do
			h = (h * 31 + v % M31) % M31
		end
		return h
	end
	local kindIndex: { [string]: number } = {}
	local names = {}
	for k in KINDS do
		table.insert(names, k)
	end
	table.sort(names)
	for i, k in names do
		kindIndex[k] = i
	end
	local hInt, sumA, sumB, sumC = 0, 0, 0, 0
	for id = 1, slotCount do
		local w = id % 97 + 1
		for i, v in { slotCFrame[id]:GetComponents() } do
			sumA += v * w * i
		end
		sumB += (slotTop[id] or 0) * w + (slotDepth[id] or 0) * (w + 1) + (slotValue[id] or 0)
		for _, v in { kindIndex[slotKind[id]] or 0, (slotLayer[id] or -1) + 1, (colOf[id] or 0) % M31, colPos[id] or 0,
			if loose[id] then 1 else 0, if present[id] then 1 else 0, if parts[id] then 1 else 0, if grabbableShown[id] then 1 else 0 } do
			hInt = (hInt * 31 + v) % M31
		end
		for _, list in { above[id], below[id], side[id], supp[id], suppMask[id], dep[id] } do
			hInt = mixList(hInt, list)
		end
		local part = parts[id]
		if part then
			sumC += part.Position.X * w + part.Position.Y + part.Position.Z * (w + 3)
		end
	end
	local hCol = 0
	for ck, list in colSlots do
		hCol = (hCol + mixList(ck % M31, list) + (colTop[ck] or 0)) % M31
	end
	local hRing = 0
	for _, r in colRing do
		hRing = (hRing * 31 + (r[1] + 50) * 101 + r[2] + 50) % M31
	end
	return string.format("n=%d present=%d spots=%d loose=%d int=%d col=%d ring=%d A=%.17g B=%.17g C=%.17g", slotCount, presentCount,
		presentSpots, initialLoose, hInt, hCol, hRing, sumA, sumB, sumC)
end

return VaultSystem
