--!strict
-- ToolShapes (Agent A, 2026-11-13): which mountain items a collection tool's shape covers, best first.
-- One copy of the math for both sides (user 2026-11-13: tool pickups must start flying at the click, like the Hand's):
--   * the client (Agent B's ToolController) predicts the items with it and sends their slot ids;
--   * the server (Agent B's ToolSystem) chooses with it too, and takes the client's ids that its own selection covers.
-- The math is Agent B's ToolSystem.selectArea, moved here unchanged. It returns the parts instead of their slot ids,
-- and ties in the score are broken by slot id, so both sides order them the same way.

local ToolShapes = {}

-- grabbable items (attribute Grabbable, a numeric Slot) whose bounds touch the ball; anyState: every item with a Slot,
-- grabbable or not (the server checks a client's predicted picks against the whole shape, Agent A 2026-11-13)
function ToolShapes.GrabbableIn(centre: Vector3, radius: number, overlap: OverlapParams, anyState: boolean?): { BasePart }
	local list = {}
	for _, p in workspace:GetPartBoundsInRadius(centre, radius, overlap) do
		if (anyState or p:GetAttribute("Grabbable") == true) and typeof(p:GetAttribute("Slot")) == "number" then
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
		local centre = eye + flat * (len / 2) + Vector3.new(0, (up - down) / 2, 0)
		for _, p in ToolShapes.GrabbableIn(centre, math.sqrt((len / 2) ^ 2 + halfW ^ 2 + ((up + down) / 2) ^ 2), overlap, anyState) do
			local l = frame:PointToObjectSpace(p.Position)
			local f = -l.Z
			if f >= 0 and f <= len and math.abs(l.X) <= halfW and l.Y >= -down and l.Y <= up then
				table.insert(picks, pick(p, f))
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
