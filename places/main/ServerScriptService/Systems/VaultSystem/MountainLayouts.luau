--!strict
-- MountainLayouts (Agent A, 2026-12-22, record A-2026-12-22-gameplay-feel-build; user: "parti pure le 3", idea 3 of the note
-- "Weekend Heist - Gameplay Feel Study 2026-12"): a different mountain every match.
--   * pick(): one layout per server, from LAYOUTS (each one checked before it is listed here), kept for every build of that
--     server (server start and a crew's rebuild).
--   * place(ctx): the mountain's OUTLINE (2026-12-23: with the veins alone, and with ridges on the slope, every mountain looked
--     the same from the door; the light is flat, so only the outline tells them apart): two or three peaks,
--     steps, a long wall. The bell's own profile, read at a bent distance from the centre
--     (warpOf), so the foot, the height and the number of items stay the same; the spread is solved again.
--   * arrange(ctx): called by VaultSystem.buildSlots once the kinds are placed. It moves gold bars INSIDE their own depth
--     band: the deep ones onto veins, a few shallow ones into golden bundles. Same bands, same counts, same money: only
--     where the items lie changes (like the front swap). The first bands keep their gold scattered: a vein of bars on the
--     surface would pay the Hand many full loads at once (a bar is $50, a note $2), so the surface only glints above it.
--   * It returns where to glint: { X, Z, Kind = "Vein" | "Bundle" } (StarterPlayerScripts/MountainGlints draws them).
-- Off unless FeelFlags.MountainLayouts; with it off VaultSystem builds the mountain it always did (Mountain.Seed).
-- Studio: ReplicatedStorage attribute DevMountainLayout = 1..#LAYOUTS picks a layout, 0 = none.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MountainLayouts = {}

export type Glint = { X: number, Z: number, Kind: string }
export type Layout = {
	Seed: number, Pattern: string, Veins: number, Swirl: number, Bundles: number,
	Peaks: { { X: number, Z: number, Drop: number } }?, -- studs from the centre (+Z = the door); Drop = how much lower (studs of distance)
	Terrace: number?, -- 0..1: how flat the steps are, one step per vein of "Rings"
}
export type Cell = { I: number, J: number, X: number, Z: number, R: number, GX: number, GZ: number }
export type PlaceContext = {
	Size: Vector3, Height: number, LayerHeight: number, Radius: number, Target: number,
	Grid: (number, Vector3) -> (number, number, number), -- VaultSystem.layerGrid
	RadiusAt: (number, number) -> number, -- VaultSystem.radiusAt
}
export type Context = {
	Count: number,
	Kind: { string },
	Value: { number },
	Band: { number },
	CFrame: { CFrame },
	Origin: Vector3,
	Radius: number,
	PackBands: { [number]: boolean }, -- the bands of the front swap: only single notes trade places there
	Breathe: () -> (),
}

-- Pattern: "Rays" (straight up the slope), "Spiral" (they turn around the mountain), "Rings" (level lines), "Wave"
-- Steepest slope, computed: 43-51 degrees solo (the plain bell: 32), 50-60 for crews.
-- No single peak to one side (dropped 2026-12-23, user: "toglile"): it looked like the plain bell moved over.
-- No table top (dropped 2026-12-23): once its face was dug, a Lucky Die could lift about 55% of what it showed, against about 80%
-- on the others and on the plain bell (Play, record A-2026-12-22-gameplay-feel-build). Count that before adding a shape.
local LAYOUTS: { Layout } = {
	-- two peaks
	{ Seed = 2026, Pattern = "Spiral", Veins = 6, Swirl = -1.3, Bundles = 3, Peaks = { { X = -24, Z = 0, Drop = 0 }, { X = 24, Z = -2, Drop = 0 } } },
	-- a big one and a small one
	{ Seed = 3107, Pattern = "Rays", Veins = 5, Swirl = 0, Bundles = 3, Peaks = { { X = -13, Z = -4, Drop = 0 }, { X = 30, Z = 8, Drop = 14 } } },
	-- three peaks
	{ Seed = 4211, Pattern = "Wave", Veins = 5, Swirl = 0.35, Bundles = 3,
		Peaks = { { X = -31, Z = 4, Drop = 4 }, { X = 0, Z = -10, Drop = 0 }, { X = 31, Z = 4, Drop = 4 } } },
	-- two broad steps
	{ Seed = 8641, Pattern = "Rings", Veins = 2, Swirl = 0, Bundles = 3, Terrace = 0.95 },
	-- a long wall
	{ Seed = 9733, Pattern = "Rays", Veins = 7, Swirl = 0.2, Bundles = 3, Peaks = { { X = -31, Z = 0, Drop = 0 }, { X = -15.5, Z = 0, Drop = 0 },
		{ X = 0, Z = 0, Drop = 0 }, { X = 15.5, Z = 0, Drop = 0 }, { X = 31, Z = 0, Drop = 0 } } },
}
MountainLayouts.Layouts = LAYOUTS

local VEIN_SHARE = 0.75 -- of a deep band's gold bars, moved onto the veins; the rest stays scattered
local VEIN_HALF = 1.5 -- studs: half a vein's width
local VEIN_FROM = 5 -- the first depth band whose gold follows the veins (packs of 5 fill it: past the Hand)
local GLINT_STEP = 9 -- studs between two glints of a vein
local BUNDLE_BANDS = { [2] = true, [3] = true } -- the golden bundles lie here, just under the first notes
local BUNDLE_SIZE = 3 -- gold bars in one golden bundle
local BUNDLE_AWAY = math.cos(math.rad(35)) -- not in front of the door, where the tutorial digs: a reward for looking around
local BUNDLE_REACH = 2.2 -- studs around its centre

local picked: number? = nil
function MountainLayouts.pick(): (Layout?, number)
	local index = picked
	if not index then
		index = Random.new():NextInteger(1, #LAYOUTS)
		picked = index
	end
	if RunService:IsStudio() then
		local dev = ReplicatedStorage:GetAttribute("DevMountainLayout")
		if dev == 0 then
			return nil, 0 -- the mountain without layouts, to compare
		elseif typeof(dev) == "number" and LAYOUTS[dev] then
			index = dev
		end
	end
	return LAYOUTS[index :: number], index :: number
end

local WAVE_BEND = 0.28 -- radians: how far the "Wave" veins swing
local PEAK_BLEND = 3 -- studs: how softly two peaks join
local SHAPE_HEIGHT = 26 -- the solo mountain's height: the taller crew mountains get softer steps, so no wall is steeper

-- the distance from the centre to use in the bell's profile at (x, z): the true one at the foot, bent in between
local function warpOf(layout: Layout, radius: number, height: number): (number, number) -> number
	local terrace = (layout.Terrace or 0) * math.min(1, SHAPE_HEIGHT / height)
	local gap = radius / (layout.Veins + 1)
	local peaks = layout.Peaks or { { X = 0, Z = 0, Drop = 0 } }
	-- the blended distance to the nearest peak; its lowest value, at the highest peak, counts as 0
	local function nearest(x: number, z: number, share: number): number
		local sum = 0
		for _, p in peaks do
			local dx, dz = x - p.X * share, z - p.Z * share
			sum += math.exp(-(math.sqrt(dx * dx + dz * dz) + p.Drop) / PEAK_BLEND)
		end
		return -PEAK_BLEND * math.log(sum)
	end
	local base = math.huge
	for _, p in peaks do
		base = math.min(base, nearest(p.X, p.Z, 1))
	end
	return function(x: number, z: number): number
		local r = math.sqrt(x * x + z * z)
		if r >= radius then
			return r
		end
		local t = r / radius
		local left = 1 - t -- every shape fades out towards the foot
		local e: number
		if #peaks > 1 then
			local foot = t * t * t
			e = math.max(0, nearest(x, z, 1 - t ^ 1.6) - base) * (1 - foot) + r * foot
		else
			local px, pz = x - peaks[1].X * left, z - peaks[1].Z * left
			e = math.sqrt(px * px + pz * pz)
		end
		if terrace > 0 then
			e -= terrace * gap / (2 * math.pi) * math.sin(2 * math.pi * e / gap)
		end
		return math.min(e, radius)
	end
end

-- the slots of the shaped mountain, like VaultSystem's solveSpread and collectCandidates: the narrowest spread that holds
-- Target items, and its cells. R = the bent distance, GX/GZ = which way it grows (the items lean down the real slope).
function MountainLayouts.place(layout: Layout, ctx: PlaceContext): (number, { any })
	local warp = warpOf(layout, ctx.Radius, ctx.Height)
	local cells: { [number]: { Cell } } = {}
	for v = 0, 3 do -- layerGrid repeats every four layers
		local cellX, cellZ, offset = ctx.Grid(v, ctx.Size)
		local ni, nj = math.ceil(ctx.Radius / cellX) + 1, math.ceil(ctx.Radius / cellZ) + 1
		local list: { Cell } = {}
		for i = -ni, ni do
			for j = -nj, nj do
				local x, z = (i + offset) * cellX, (j + offset) * cellZ
				if x * x + z * z < ctx.Radius * ctx.Radius then
					table.insert(list, {
						I = i, J = j, X = x, Z = z, R = warp(x, z),
						GX = warp(x + 0.5, z) - warp(x - 0.5, z), GZ = warp(x, z + 0.5) - warp(x, z - 0.5),
					})
				end
			end
		end
		table.sort(list, function(a, b)
			if a.R ~= b.R then
				return a.R < b.R
			elseif a.I ~= b.I then
				return a.I < b.I
			end
			return a.J < b.J
		end)
		cells[v] = list
	end
	local layerCount = math.floor(ctx.Height / ctx.LayerHeight)
	local function within(k: number, spread: number): number -- how many cells of layer k lie inside
		local list, edge = cells[k % 4], ctx.RadiusAt((k + 0.5) * ctx.LayerHeight, spread)
		if edge <= 0 then
			return 0
		end
		local lo, hi = 0, #list
		while lo < hi do
			local mid = (lo + hi + 1) // 2
			if list[mid].R <= edge then
				lo = mid
			else
				hi = mid - 1
			end
		end
		return lo
	end
	local lo, hi = 1, ctx.Radius * 10
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		local count = 0
		for k = 0, layerCount - 1 do
			count += within(k, mid)
		end
		if count >= ctx.Target then
			hi = mid
		else
			lo = mid
		end
	end
	local out: { any } = {}
	for k = 0, layerCount - 1 do
		local list = cells[k % 4]
		for n = 1, within(k, hi) do
			local c = list[n]
			table.insert(out, { K = k, I = c.I, J = c.J, X = c.X, Z = c.Z, R = c.R, GX = c.GX, GZ = c.GZ })
		end
	end
	return hi, out
end

-- studs from (x, z) to the nearest vein, measured along the ground
local function veinDistance(layout: Layout, phase: number, x: number, z: number, radius: number): number
	local r = math.sqrt(x * x + z * z)
	local share = r / radius
	if layout.Pattern == "Rings" then
		local gap = radius / (layout.Veins + 1) -- each ring lies on a step (warpOf)
		local nearest = math.clamp(math.floor(r / gap + 0.5), 1, layout.Veins)
		return math.abs(r - nearest * gap)
	end
	if r < 3 then
		return math.huge -- every ray would meet at the peak
	end
	local angle = math.atan2(z, x) - phase - layout.Swirl * share
	if layout.Pattern == "Wave" then
		angle -= math.sin(share * math.pi * 3) * WAVE_BEND
	end
	local step = 2 * math.pi / layout.Veins
	local off = (angle + step / 2) % step - step / 2
	return math.abs(off) * r
end

local function shuffle(rng: Random, list: { number })
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

-- moves gold inside its bands; returns where the surface glints (world X and Z)
function MountainLayouts.arrange(layout: Layout, ctx: Context): { Glint }
	local rng = Random.new(layout.Seed + 41)
	local phase = rng:NextNumber(0, 2 * math.pi)
	local kind, value, band = ctx.Kind, ctx.Value, ctx.Band
	local function swap(a: number, b: number)
		kind[a], kind[b] = kind[b], kind[a]
		value[a], value[b] = value[b], value[a]
	end
	local bandCount = 0
	for id = 1, ctx.Count do
		bandCount = math.max(bandCount, band[id] or 0)
	end
	local gold: { { number } } = {} -- per band: gold bars off the veins
	local open: { { number } } = {} -- per band: notes on the veins, free to trade
	for b = 1, math.max(bandCount, 3) do
		gold[b], open[b] = {}, {}
	end
	for id = 1, ctx.Count do
		local b = band[id]
		if b then
			local p = ctx.CFrame[id].Position
			local onVein = veinDistance(layout, phase, p.X - ctx.Origin.X, p.Z - ctx.Origin.Z, ctx.Radius) <= VEIN_HALF
			local k = kind[id]
			if k == "Gold" then
				if not onVein then
					table.insert(gold[b], id)
				end
			elseif onVein and k ~= "Diamond" and (k == "Cash" or not ctx.PackBands[b]) then
				table.insert(open[b], id)
			end
		end
		if id % 4000 == 0 then
			ctx.Breathe()
		end
	end

	-- the golden bundles first: a centre among the notes of their bands, its nearest notes trade places with gold bars
	local centres: { Vector3 } = {}
	local pool: { number } = {}
	local notes: { number } = {}
	for id = 1, ctx.Count do
		if BUNDLE_BANDS[band[id]] and kind[id] == "Cash" then
			table.insert(notes, id)
		end
	end
	for b in BUNDLE_BANDS do
		for _, id in gold[b] do
			table.insert(pool, id)
		end
	end
	table.sort(pool)
	shuffle(rng, pool)
	local used: { [number]: boolean } = {}
	local tries = 0
	while #centres < layout.Bundles and tries < 60 and #notes > 0 do
		tries += 1
		local c = ctx.CFrame[notes[rng:NextInteger(1, #notes)]].Position
		local flat = Vector3.new(c.X - ctx.Origin.X, 0, c.Z - ctx.Origin.Z)
		local clear = flat.Magnitude > 6 and flat.Unit.Z < BUNDLE_AWAY -- (+Z faces the door)
		for _, other in centres do
			if (other - c).Magnitude < 16 then
				clear = false
				break
			end
		end
		if clear then
			-- a gold bar only trades with a note of its own band, so a bundle is filled band by band
			local near: { { Id: number, D: number } } = {}
			for _, id in notes do
				local d = (ctx.CFrame[id].Position - c).Magnitude
				if d <= BUNDLE_REACH and kind[id] == "Cash" then
					table.insert(near, { Id = id, D = d })
				end
			end
			table.sort(near, function(a, b)
				return a.D < b.D
			end)
			local moved = 0
			for _, n in near do
				if moved >= BUNDLE_SIZE then
					break
				end
				for _, g in pool do
					if not used[g] and band[g] == band[n.Id] then
						used[g] = true
						swap(g, n.Id)
						moved += 1
						break
					end
				end
			end
			if moved > 0 then
				table.insert(centres, c)
			end
		end
		ctx.Breathe()
	end

	-- the veins: in each deep band, VEIN_SHARE of the bars still off them trade places with notes on them
	for b = VEIN_FROM, bandCount do
		local bars, spots = gold[b], open[b]
		shuffle(rng, bars)
		shuffle(rng, spots)
		for i = 1, math.min(math.floor(#bars * VEIN_SHARE + 0.5), #spots) do
			swap(bars[i], spots[i])
		end
		ctx.Breathe()
	end

	local glints: { Glint } = {}
	for _, c in centres do
		table.insert(glints, { X = c.X, Z = c.Z, Kind = "Bundle" })
	end
	local function vein(angle: number, r: number)
		table.insert(glints, { X = ctx.Origin.X + math.cos(angle) * r, Z = ctx.Origin.Z + math.sin(angle) * r, Kind = "Vein" })
	end
	if layout.Pattern == "Rings" then
		local gap = ctx.Radius / (layout.Veins + 1)
		for v = 1, layout.Veins do
			local r = v * gap
			local n = math.max(1, math.floor(2 * math.pi * r / (GLINT_STEP * 1.6)))
			for i = 1, n do
				vein(phase + i / n * 2 * math.pi, r)
			end
		end
	else
		for v = 1, layout.Veins do
			for r = 12, ctx.Radius - 6, GLINT_STEP do
				local share = r / ctx.Radius
				local bend = if layout.Pattern == "Wave" then math.sin(share * math.pi * 3) * WAVE_BEND else 0
				vein(phase + layout.Swirl * share + bend + v * 2 * math.pi / layout.Veins, r)
			end
		end
	end
	return glints
end

return MountainLayouts
