--!strict
-- ToolShapes (Agent A, 2026-11-13): which mountain items a collection tool's shape covers, best first.
-- One copy of the math for both sides (user 2026-11-13: tool pickups must start flying at the click, like the Hand's):
--   * the client (Agent B's ToolController) predicts the items with it and sends their slot ids;
--   * the server (Agent B's ToolSystem) chooses with it too, and takes the client's ids that its own selection covers.
-- The math is Agent B's ToolSystem.selectArea, moved here unchanged. It returns the parts instead of their slot ids,
-- and ties in the score are broken by slot id, so both sides order them the same way.

local Economy = require(script.Parent.Parent:WaitForChild("Economy"))

local ToolShapes = {}

-- grabbable items (attribute Grabbable, a numeric Slot) whose bounds touch the ball; anyState: every item with a Slot,
-- grabbable or not (the server checks a client's predicted picks against the whole shape, Agent A 2026-11-13)
-- lift (Economy v5, 2026-11-16): the largest cash pack the tool takes (the stat Lift); bigger packs are left out, so the
-- client never shows them flying (the server's VaultSystem checks it again). Not applied with anyState.
function ToolShapes.GrabbableIn(centre: Vector3, radius: number, overlap: OverlapParams, anyState: boolean?, lift: number?): { BasePart }
	local list = {}
	for _, p in workspace:GetPartBoundsInRadius(centre, radius, overlap) do
		if (anyState or (p:GetAttribute("Grabbable") == true and (not lift or Economy.LiftOfPart(p) <= lift)))
			and typeof(p:GetAttribute("Slot")) == "number"
		then
			table.insert(list, p)
		end
	end
	return list
end

type Pick = { Part: BasePart, Slot: number, Score: number }

local function pick(p: BasePart, score: number): Pick
	return { Part = p, Slot = p:GetAttribute("Slot") :: number, Score = score }
end

local function ordered(picks: { Pick }): { BasePart }
	table.sort(picks, function(a, b)
		if a.Score ~= b.Score then
			return a.Score < b.Score
		end
		return a.Slot < b.Slot
	end)
	local parts = table.create(#picks)
	for i, p in picks do
		parts[i] = p.Part
	end
	return parts
end

-- (B, 2026-12-05) the rake's strip, looking up: how much its band rises per stud ahead (tan of the aim's pitch, from 0
-- looking level or down to STRIP_TILT); ToolController draws the rake marks on the same slope
local STRIP_TILT = math.rad(35)
function ToolShapes.StripRise(aim: Vector3): number
	return math.tan(math.clamp(math.asin(math.clamp(aim.Y, -1, 1)), 0, STRIP_TILT))
end

-- The parts a shape covers (best first) and, for aimed shapes, the point on the pile.
-- shape: ToolDef.Shape; s: the tool's stats (ToolConfig.StatsFor); eye: the head position; aim: the unit look
-- direction; rootCF: the character root's CFrame; overlap / pileRay: queries that include only the mountain.
-- point: for "Scoop", the point on the pile to centre on instead of casting the aim (the server passes the client's,
-- Agent A 2026-11-13: while takes are on their way the two sides' piles differ under the aim).
function ToolShapes.Select(shape: string, s: { [string]: number }, eye: Vector3, aim: Vector3, rootCF: CFrame, overlap: OverlapParams, pileRay: RaycastParams, anyState: boolean?, point: Vector3?): ({ BasePart }, Vector3?)
	local picks: { Pick } = {}
	if shape == "Box" then
		local frame = CFrame.lookAt(eye, eye + aim)
		local reach, halfW, halfH = s.Reach, s.Width / 2, s.Height / 2
		for _, p in ToolShapes.GrabbableIn(eye + aim * (reach / 2), math.sqrt((reach / 2) ^ 2 + halfW ^ 2 + halfH ^ 2), overlap, anyState) do
			local l = frame:PointToObjectSpace(p.Position)
			local f = -l.Z
			if f >= 0 and f <= reach and math.abs(l.X) <= halfW and math.abs(l.Y) <= halfH then
				table.insert(picks, pick(p, f + math.abs(l.X) * 0.3))
			end
		end
		return ordered(picks), nil
	elseif shape == "Scoop" then
		local at = point
		if not at then
			local hit = workspace:Raycast(eye, aim * s.Reach, pileRay)
			if not hit then
				return {}, nil
			end
			at = hit.Position
		end
		local centre = at :: Vector3
		for _, p in ToolShapes.GrabbableIn(centre, s.Radius, overlap, anyState) do
			local d = (p.Position - centre).Magnitude
			if d <= s.Radius then
				table.insert(picks, pick(p, d))
			end
		end
		return ordered(picks), centre
	elseif shape == "Strip" then
		local flat = Vector3.new(aim.X, 0, aim.Z)
		if flat.Magnitude < 0.2 then
			flat = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
		end
		flat = flat.Unit
		local frame = CFrame.lookAt(eye, eye + flat)
		local len, halfW, down, up = s.Reach, s.Width / 2, s.Down, s.Up
		-- (B, 2026-12-05, record B-2026-12-05-five-item-list; user: the rake looks right raking down the pile, wrong looking up
		-- it) the items nearest the aim line come first, so the cash leaves the pile where the rake's tines go (was: the
		-- nearest to the feet, which looking up 25 degrees were 32 of 33 under the view); and looking up, the band rises
		-- with the aim (StripRise, up to STRIP_TILT) over the slope the rake reaches for. Looking level or down: the same band.
		local rise = ToolShapes.StripRise(aim)
		local centre = eye + flat * (len / 2) + Vector3.new(0, (up - down) / 2 + rise * len / 2, 0)
		local radius = math.sqrt((len / 2) ^ 2 + halfW ^ 2 + ((up + down) / 2 + rise * len / 2) ^ 2)
		for _, p in ToolShapes.GrabbableIn(centre, radius, overlap, anyState) do
			local l = frame:PointToObjectSpace(p.Position)
			local f = -l.Z
			local y = l.Y - rise * f
			if f >= 0 and f <= len and math.abs(l.X) <= halfW and y >= -down and y <= up then
				local v = p.Position - eye
				table.insert(picks, pick(p, (v - aim * math.max(0, v:Dot(aim))).Magnitude))
			end
		end
		return ordered(picks), nil
	elseif shape == "Cone" then
		local cosA = math.cos(math.rad(s.Angle))
		-- the smallest simple sphere that holds the whole cone (Agent A, 2026-11-13, performance audit): centred half way
		-- along the aim, reaching the apex and the far rim
		local queryRadius = s.Reach * math.sqrt(math.max(0.25, 1.25 - cosA)) + 0.01
		for _, p in ToolShapes.GrabbableIn(eye + aim * (s.Reach / 2), queryRadius, overlap, anyState) do
			local v = p.Position - eye
			local d = v.Magnitude
			if d > 0.01 and d <= s.Reach and aim:Dot(v / d) >= cosA then
				table.insert(picks, pick(p, d))
			end
		end
		return ordered(picks), nil
	elseif shape == "Around" then
		local c = rootCF.Position
		for _, p in ToolShapes.GrabbableIn(c, s.Radius, overlap, anyState) do
			local d = (p.Position - c).Magnitude
			if d <= s.Radius then
				table.insert(picks, pick(p, d))
			end
		end
		return ordered(picks), nil
	end
	return {}, nil
end

-- The Domino Chip's first wave (Agent B's ToolSystem.runChain, wave 1): the per nearest items within radius of the
-- landing point
function ToolShapes.ChainSeed(landing: Vector3, radius: number, per: number, overlap: OverlapParams): { BasePart }
	local picks: { Pick } = {}
	for _, p in ToolShapes.GrabbableIn(landing, radius, overlap) do
		local d = (p.Position - landing).Magnitude
		if d <= radius then
			table.insert(picks, pick(p, d))
		end
	end
	local parts = ordered(picks)
	local out = table.create(math.min(#parts, per))
	for i = 1, math.min(#parts, per) do
		out[i] = parts[i]
	end
	return out
end

return ToolShapes
