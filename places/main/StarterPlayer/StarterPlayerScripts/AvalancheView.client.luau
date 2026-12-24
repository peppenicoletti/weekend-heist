--!strict
-- AvalancheView (Agent A, 2026-12-22, record A-2026-12-22-gameplay-feel-build): what a player sees and hears of
-- ServerScriptService/AvalancheService (the rules are written there). PROTOTYPE, off unless FeelFlags.Avalanches.
-- Redone 2026-12-24 (user: "la crepa ... veramente fuoriluogo", "un animazione alle banconote che cadono, magari non facendole
-- oro ma solo evidenziandole lievemente", "la quantita e l animazione sia esagerata piu sono le banconote che cadono"):
--   * getting loose: the bills on the slope above the dig turn a little lighter, tremble and slip, more of them and farther up
--     with every take; a take makes some jump and a few roll down to the dig. Just before the fall the whole patch swells up;
--   * the fall: the bills tumble down the slope like a wave, the lowest first, bounce, and land as the heap itself;
--   * the size: everything follows `might`, 0 (some 20 items: the Hand) .. 1 (900: the last tool): how many bills, how high
--     they leap, how long it lasts, dust, flying notes and sound;
--   * with its player near, the bills bounce off the slope and fly straight to them (user, 2026-12-24: "che la valanga voli
--     direttamente nell inventario"); only what the bag has no room for becomes the heap;
--   * the heap: a big mound; with every gulp its top bills lift off and fly to who takes them (user, 2026-12-24: "che viaggiano
--     verso il personaggio"), one after the other, over the items of the take itself (MountainGrab's flyers).
-- Their colours stay their own, only lighter (LIT). Only copies move here, never the mountain's own parts (see MountainSlide),
-- and nothing touches the camera, blocks anyone or is drawn close to the eyes.
-- Phones draw about half the copies, Reduce effects a third, without dust and notes; any device that runs below 40 frames a
-- second draws fewer still. Sounds: Pro Sound Effects (Creator
-- Store, Roblox-licensed), random pitch through Feedback.

local AssetService = game:GetService("AssetService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FeelFlags = require(Shared:WaitForChild("FeelFlags")) :: any
if FeelFlags.Avalanches ~= true then
	return
end
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local assets = ReplicatedStorage:WaitForChild("Assets")
local states = ReplicatedStorage:WaitForChild("WH_Avalanches") :: Folder
local fall = ReplicatedStorage:WaitForChild("WH_AvalancheFall") :: RemoteEvent
local mountain = Workspace:WaitForChild("Casino"):WaitForChild("Vault"):WaitForChild("Mountain")

type Cue = { Id: string, Volume: number, Speed: number, Start: number, Cut: number? }
local RUMBLE: Cue = { Id = "rbxassetid://9118661726", Volume = 1.9, Speed = 0.9, Start = 0, Cut = 2.2 } -- Rock Rolls
local DEEP: Cue = { Id = "rbxassetid://9118661726", Volume = 1.4, Speed = 0.6, Start = 0, Cut = 1.6 } -- the same, lower, under it
local THUMP: Cue = { Id = "rbxassetid://9113246398", Volume = 2, Speed = 0.72, Start = 0.74, Cut = 0.3 } -- Bag Dull Sprinkling Impact 3
local CRUMBLE: Cue = { Id = "rbxassetid://9113246398", Volume = 0.3, Speed = 1.05, Start = 0.74, Cut = 0.22 } -- the same, small: a slip
local HEAR = 90 -- studs: farther avalanches are silent
local function cue(c: Cue, at: Vector3, louder: number?)
	local camera = Workspace.CurrentCamera
	local d = if camera then (camera.CFrame.Position - at).Magnitude else 0
	if d < HEAR then
		Feedback.playId(c.Id, c.Volume * (louder or 1) * (1 - d / HEAR) ^ 0.7, c.Speed, c.Start, c.Cut)
	end
end
-- a sound asked for the first time starts late: both files are loaded now
task.spawn(function()
	local list: { Instance } = {}
	for _, c in { RUMBLE, THUMP } do
		local s = Instance.new("Sound")
		s.SoundId = c.Id
		table.insert(list, s)
	end
	pcall(ContentProvider.PreloadAsync, ContentProvider, list)
end)

local folder = Instance.new("Folder")
folder.Name = "WH_AvalancheView"
folder.Parent = Workspace

local rand = Random.new()
local lately = 1 / 60 -- seconds a frame takes, over the last second or so
local function share(): number -- of the copies drawn on this device
	local base = if Feedback.reduced() then 0.35 elseif UserInputService.PreferredInput == Enum.PreferredInput.Touch then 0.5 else 1
	return base * math.clamp(1 / 40 / lately, 0.4, 1)
end
local function mightOf(count: number): number -- (AvalancheService has the same line for how long it rolls)
	local m = math.clamp(math.log(math.max(count, 1) / 20) / math.log(45), 0, 1)
	return m - 0.25 * m ^ 3 -- (2026-12-24, user: a little too much with the last tools; the small falls stay the same)
end
local function mix(a: number, b: number, k: number): number
	return a + (b - a) * k
end

local onPile = RaycastParams.new()
onPile.FilterType = Enum.RaycastFilterType.Include
onPile.FilterDescendantsInstances = { mountain }
local function pileAt(p: Vector3): RaycastResult?
	return Workspace:Raycast(Vector3.new(p.X, p.Y + 14, p.Z), Vector3.new(0, -44, 0), onPile)
end
-- the height of the pile at p, or `bare` where there is none
local function groundY(p: Vector3, bare: number): number
	local hit = pileAt(p)
	return if hit then hit.Position.Y else bare
end

-- copies of the items, kept for the next time ------------------------------------------------------
-- (a Part with a mesh, not a MeshPart: only there can the picture be made lighter than it is, and one pool serves every kind)
local LIT = Vector3.new(1.7, 1.3, 1.7) -- the light highlight: times the picture's red, green and blue
local STORE = CFrame.new(0, -80, 0)
type Copy = { Part: BasePart, Mesh: SpecialMesh?, Kind: string, Many: boolean?, K: number? } -- Many: a clump (see below); K: its size now
local pool: { Copy } = {}
local plain: { [string]: { Copy } } = {} -- gold bars and diamonds have no picture (their colour is in the mesh): kept as they are
local function modelOf(kind: string): MeshPart
	local def = Economy.Kinds[kind]
	return ((def and assets:FindFirstChild(def.Template)) or assets:WaitForChild("MoneyBundle")) :: MeshPart
end
local function dress(c: Copy, kind: string)
	local t, mesh = modelOf(kind), c.Mesh :: SpecialMesh
	c.Kind = kind
	c.Part.Size, c.Part.Color, c.Part.Material = t.Size, t.Color, t.Material
	mesh.MeshId, mesh.TextureId = t.MeshId, t.TextureID
	mesh.Scale = t.Size / t.MeshSize
end
local function onlyDrawn(p: BasePart)
	p.Name = "Bill"
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.CFrame = STORE
end
local function newCopy(): Copy
	local p = Instance.new("Part")
	onlyDrawn(p)
	p.Transparency = 1
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.FileMesh
	m.VertexColor = LIT
	m.Parent = p
	local c = { Part = p, Mesh = m, Kind = "" }
	dress(c, "Cash")
	p.Parent = folder
	return c
end
local function take(kind: string): Copy
	local model = modelOf(kind)
	if model.TextureID == "" then
		local c = plain[kind] and table.remove(plain[kind])
		if not c then
			local p = model:Clone()
			p:ClearAllChildren()
			onlyDrawn(p)
			p.Parent = folder
			c = { Part = p, Kind = kind }
		end
		c.Part.Transparency = 0
		return c
	end
	local c = table.remove(pool) or newCopy()
	if c.Kind ~= kind then
		dress(c, kind)
	end
	c.Part.Transparency = 0
	return c
end
-- clumps: one piece that shows CLUMP bills (2026-12-24, user: "renderle molto piu leggere"). Moving a piece costs the same with
-- one bill or eight in it (measured: about 4 ms per 1,000 pieces on the user's PC), so the body of a fall and of its heap is
-- clumps, with single bills over it.
-- PROTOTYPE: the clumps are put together here from the bill's own mesh and picture, which is for Studio only; before
-- publishing they become uploaded meshes. Where they are missing every bill is a single one, as before.
-- (Studio: ReplicatedStorage attribute DevAvalancheOld = true shows the old way, to compare)
local CLUMP = 8 -- bills
local BODY = 0.75 -- of the bills are in clumps
local clumpOf: { [string]: MeshPart } = {}
local clumps: { [string]: { Copy } } = {}
local function light(): boolean
	return clumpOf.Cash ~= nil and ReplicatedStorage:GetAttribute("DevAvalancheOld") ~= true
end
local function bind(kind: string)
	local t = modelOf(kind)
	if t.TextureID == "" then
		return
	end
	local one = AssetService:CreateEditableMeshAsync((Content :: any).fromUri(t.MeshId)) :: any
	local many = AssetService:CreateEditableMesh() :: any
	local rng = Random.new(#kind)
	local wide = 1.7 * (t.MeshSize.Y / 0.5) ^ (1 / 3) -- (packs are thicker)
	for _ = 1, CLUMP do
		local a, r = rng:NextNumber(0, 2 * math.pi), wide * math.sqrt(rng:NextNumber())
		local cf = CFrame.new(math.cos(a) * r, rng:NextNumber(-0.45, 0.45) * wide, math.sin(a) * r)
			* CFrame.Angles(rng:NextNumber(-0.7, 0.7), rng:NextNumber(0, 2 * math.pi), rng:NextNumber(-0.7, 0.7))
		local new: { [any]: any } = {} -- ids in `one` -> ids in `many`
		for _, face in one:GetFaces() do
			local v, u, n = one:GetFaceVertices(face), one:GetFaceUVs(face), one:GetFaceNormals(face)
			for i = 1, 3 do
				new[v[i]] = new[v[i]] or many:AddVertex(cf * one:GetPosition(v[i]))
				new[u[i]] = new[u[i]] or many:AddUV(one:GetUV(u[i]))
				new[n[i]] = new[n[i]] or many:AddNormal(cf:VectorToWorldSpace(one:GetNormal(n[i])))
				v[i], u[i], n[i] = new[v[i]], new[u[i]], new[n[i]]
			end
			local f = many:AddTriangle(v[1], v[2], v[3])
			many:SetFaceUVs(f, u)
			many:SetFaceNormals(f, n)
		end
	end
	one:Destroy()
	-- the same light highlight as the single bills': in the picture itself
	local image = AssetService:CreateEditableImageAsync((Content :: any).fromUri(t.TextureID)) :: any
	local px = image:ReadPixelsBuffer(Vector2.zero, image.Size)
	for i = 0, buffer.len(px) - 4, 4 do
		buffer.writeu8(px, i, math.min(255, buffer.readu8(px, i) * LIT.X))
		buffer.writeu8(px, i + 1, math.min(255, buffer.readu8(px, i + 1) * LIT.Y))
		buffer.writeu8(px, i + 2, math.min(255, buffer.readu8(px, i + 2) * LIT.Z))
	end
	image:WritePixelsBuffer(Vector2.zero, image.Size, px)
	local p = AssetService:CreateMeshPartAsync((Content :: any).fromObject(many), { CollisionFidelity = Enum.CollisionFidelity.Box }) :: any
	p.TextureContent = (Content :: any).fromObject(image)
	p.Color, p.Material = t.Color, t.Material
	onlyDrawn(p)
	clumpOf[kind] = p
end
if RunService:IsStudio() then
	task.spawn(function()
		for _, kind in { "Cash", "Pack5", "Pack25", "Pack100" } do
			local ok, why = pcall(bind, kind)
			if not ok then
				warn("AvalancheView: no clump of " .. kind .. ": " .. tostring(why))
			end
		end
	end)
end
local function takeClump(kind: string): Copy
	local model = clumpOf[kind] or clumpOf.Cash
	local c = clumps[kind] and table.remove(clumps[kind])
	if not c then
		local p = model:Clone()
		p.Parent = folder
		c = { Part = p, Kind = kind, Many = true }
	end
	c.Part.Transparency = 0
	return c
end
local function resize(c: Copy, k: number) -- k times its own size
	if (c.K or 1) == k then
		return
	end
	c.K = k
	local t = if c.Many then clumpOf[c.Kind] or clumpOf.Cash else modelOf(c.Kind)
	if c.Mesh then
		c.Mesh.Scale = t.Size / t.MeshSize * k
	else
		c.Part.Size = t.Size * k
	end
end
local function give(c: Copy)
	resize(c, 1)
	c.Part.Transparency = 1
	c.Part.CFrame = STORE
	if c.Many then
		clumps[c.Kind] = clumps[c.Kind] or {}
		table.insert(clumps[c.Kind], c)
	elseif c.Mesh then
		table.insert(pool, c)
	else
		plain[c.Kind] = plain[c.Kind] or {}
		table.insert(plain[c.Kind], c)
	end
end
-- made a few at a time while the bills get loose, so the fall itself makes none
local warming = false
local function warm(count: number)
	if warming then
		return
	end
	warming = true
	while #pool < count do
		for _ = 1, 4 do
			table.insert(pool, newCopy())
		end
		RunService.Heartbeat:Wait()
	end
	warming = false
end

-- dust and single notes in the air -----------------------------------------------------------------
local function puff(at: Vector3, spread: number, life: number, fill: (ParticleEmitter) -> (), count: number)
	if Feedback.reduced() then
		return
	end
	local part = Instance.new("Part")
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.Transparency = 1
	part.Size = Vector3.new(spread, 0.5, spread)
	part.Position = at
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	fill(e)
	e.Parent = part
	part.Parent = folder
	e:Emit(math.ceil(count * share()))
	task.delay(life, part.Destroy, part)
end
local function dust(at: Vector3, count: number, spread: number, size: number?)
	local big = size or 3.5
	puff(at, spread, 1.5, function(e)
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(Color3.fromRGB(255, 246, 220))
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, big * 0.3), NumberSequenceKeypoint.new(1, big) })
		e.Lifetime = NumberRange.new(0.6, 1.2)
		e.Speed = NumberRange.new(1, 4)
		e.SpreadAngle = Vector2.new(75, 75)
	end, count)
end
local NOTE = { Color3.fromRGB(96, 214, 96), Color3.fromRGB(170, 240, 160) }
local function notes(at: Vector3, count: number, spread: number, speed: number) -- single notes thrown up, fluttering down
	puff(at, spread, 2.8, function(e)
		e.Texture = "rbxasset://textures/particles/SquareParticle.png"
		e.Color = ColorSequence.new(NOTE[1], NOTE[2])
		e.LightInfluence = 0.6
		e.Size = NumberSequence.new(0.24, 0.2)
		e.Squash = NumberSequence.new(-0.9)
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.8, 0), NumberSequenceKeypoint.new(1, 1) })
		e.Lifetime = NumberRange.new(1.4, 2.6)
		e.Speed = NumberRange.new(speed * 0.5, speed)
		e.SpreadAngle = Vector2.new(40, 40)
		e.Acceleration = Vector3.new(0, -9, 0)
		e.Drag = 1.2
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-420, 420)
	end, count)
end

-- heaps: the falling bills land as their pieces ------------------------------------------------------
type Piece = { Kind: string, At: CFrame, Copy: Copy?, Here: boolean, Many: boolean }
type Heap = { Info: Instance, Pos: Vector3, Radius: number, Pieces: { Piece }, Want: number, Sunk: number, Alive: boolean, Met: boolean }
local heaps: { Heap } = {}

-- bills on their way to who takes them: up off the heap, out to one side, then in faster and faster (as in MountainGrab: full
-- size until late, never big on the screen nor high in the view)
type Flier = {
	Copy: Copy, From: CFrame, Who: Player, Wait: number, Time: number, T: number,
	Out: Vector3, Axis: Vector3, Turns: number, End: Vector3, -- (where it goes to: kept if they are gone meanwhile)
}
local STREAM = 0.3 -- seconds in which the bills of one gulp let go (AvalancheService's gulps are 0.32 apart)
local fliers: { Flier } = {}
local function flyTo(copy: Copy, who: Player, wait: number, speed: Vector3?) -- speed: it comes down the slope and bounces off
	local from = copy.Part.CFrame
	local a = rand:NextNumber(0, 2 * math.pi)
	local out = rand:NextNumber(0.6, 2.4)
	local on = if speed then Vector3.new(speed.X, 0, speed.Z) * 0.3 else Vector3.zero
	if on.Magnitude > 4 then
		on = on.Unit * 4
	end
	table.insert(fliers, {
		Copy = copy, From = from, Who = who, Wait = wait, Time = rand:NextNumber(0.68, 0.88), T = 0,
		Out = Vector3.new(math.cos(a) * out, rand:NextNumber(1.8, 3.8), math.sin(a) * out) + on,
		Axis = Vector3.new(rand:NextNumber(-1, 1), rand:NextNumber(-0.4, 0.4), rand:NextNumber(-1, 1) + 0.01).Unit,
		Turns = rand:NextNumber(0.6, 1.4), End = from.Position,
	})
end
local function place(h: Heap, i: number, who: Player?, wait: number?) -- shows or hides piece i as things are now (who: takes it)
	local p = h.Pieces[i]
	local on = h.Alive and p.Here and i <= h.Want
	if on and not p.Copy then
		local copy = if p.Many then takeClump(p.Kind) else take(p.Kind)
		p.Copy = copy
		copy.Part.CFrame = p.At - Vector3.new(0, h.Sunk, 0)
	elseif not on and p.Copy then
		if who then
			flyTo(p.Copy, who, wait or 0)
		else
			give(p.Copy)
		end
		p.Copy = nil
	end
end

-- items on their way down ---------------------------------------------------------------------------
type Roller = {
	Copy: Copy, From: CFrame, To: Vector3, Wait: number, Time: number, T: number, Pull: number,
	Path: { number }, Lift: number, -- heights of the slope along the way, and how far above its end it comes to lie
	Axis: Vector3, Roll: number, -- it rolls forward about Axis (a little askew), Roll radians in all
	Hop: number, Hops: number,
	Home: Heap?, Index: number, -- the piece of the heap it becomes; without one it sinks in at the end
	Hid: boolean,
	Who: Player?, Off: number?, -- it leaves the slope at this T (a bounce) and flies to Who
}
local FACE = 4 -- studs from the eyes: nothing on its way down is drawn nearer
local rollers: { Roller } = {}

type Slide = { At: Vector3, Foot: Vector3, Down: Vector3, Side: Vector3, Wide: number, Long: number, Paths: { [number]: { number } }, Seconds: number, Might: number, Began: number }
local KNOTS, LANES = 6, 2 -- heights of the slope sampled along the way of a fall, in 5 lanes side by side
local slide: Slide? = nil
local waiting: { Copy } = {} -- the loose bills, until the fall's message comes

local function rolling(down: Vector3, from: Vector3, to: Vector3, slow: number, fast: number): (Vector3, number)
	local askew = Vector3.new(rand:NextNumber(-0.25, 0.25), rand:NextNumber(-0.35, 0.35), rand:NextNumber(-0.25, 0.25))
	local way = Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
	return (Vector3.yAxis:Cross(down) + askew).Unit, way * rand:NextNumber(slow, fast)
end

-- one bill goes: to its place in the heap, or (spilt) past it to the sides, where it sinks in
local function letDown(copy: Copy, from: CFrame, s: Slide, home: Heap?, index: number, who: Player?)
	local p = from.Position
	local across = (p - s.At):Dot(s.Side)
	local ahead = (p - s.At):Dot(s.Down) -- (lower on the slope: it goes first)
	local late = math.clamp(0.5 - ahead / s.Long * 0.5, 0, 1)
	local path = s.Paths[math.clamp(math.round(across / s.Wide * LANES), -LANES, LANES)]
	local to: Vector3
	local final = path[#path]
	if home then
		to = home.Pieces[index].At.Position
	elseif who then
		local a, r = rand:NextNumber(0, 2 * math.pi), mix(2.2, 5.6, s.Might) * math.sqrt(rand:NextNumber())
		to = Vector3.new(s.Foot.X + math.cos(a) * r, final, s.Foot.Z + math.sin(a) * r)
	else
		local far = if across == 0 then 1 else math.sign(across)
		to = s.Foot + s.Side * far * rand:NextNumber(0.3, 1) * (3 + 7 * s.Might) + s.Down * rand:NextNumber(-3, 0.8)
		to = Vector3.new(to.X, groundY(to, s.Foot.Y) + 0.2, to.Z)
	end
	local start = s.Seconds * (0.02 + 0.3 * late + rand:NextNumber(0, 0.06))
	-- (the lowest pieces of the heap land first, the top ones last)
	local stop = if home then s.Seconds * (0.72 + 0.26 * index / #home.Pieces) else s.Seconds * rand:NextNumber(0.7, 1)
	local leaps = rand:NextNumber() < 0.16 + 0.16 * s.Might -- some are thrown high
	local axis, angle = rolling(s.Down, from.Position, to, 0.5, 1.1)
	if copy.Many then
		angle *= 0.6
	end
	local hops = if leaps then rand:NextInteger(1, 2) else rand:NextInteger(2, 4)
	table.insert(rollers, {
		Copy = copy, From = from, To = to, Wait = start, Time = math.max(0.35, stop - start), T = 0, Pull = rand:NextNumber(1.35, 1.7),
		Path = path, Lift = to.Y - final,
		Axis = axis, Roll = angle,
		Hop = if leaps then mix(1.8, 9, s.Might) * rand:NextNumber(0.7, 1) else mix(0.5, 2.4, s.Might) * rand:NextNumber(0.5, 1),
		Hops = hops,
		Home = home, Index = index, Hid = false, Who = who, Off = if not who then nil elseif hops == 3 then 0.667 else 0.5,
	})
end

-- getting loose --------------------------------------------------------------------------------------
type Loose = {
	Copy: Copy, Base: CFrame, -- the bill's own place in the pile, of which this is the lighter copy
	Under: number, -- its height over the pile's surface there
	Y: number, -- that surface, as last seen
	Order: number, -- it lets go when the digging has come this far (0..1)
	Slip: number, Phase: number, Middle: number, -- 1 in the middle of the patch, 0 at its rim
	Hop: number, HopT: number, Fallen: number, -- a jump: its height, its time (0..1), the studs jumps have brought it down
}
type Patch = {
	Info: Instance, Down: Vector3, Side: Vector3, Wide: number, Way: number, Pos: Vector3, Might: number, Bills: { Loose },
	Dug: number, Stage: number, Hot: number, Shed: number, Next: number,
}
local patches: { Patch } = {}
local SLIP = 1.6 -- studs the loose bills come down in all

local function shed(c: Patch, count: number) -- a few roll down to where the player digs
	for _ = 1, math.ceil(count * share()) do
		local l = c.Bills[rand:NextInteger(1, math.max(1, #c.Bills))]
		if not l then
			return
		end
		local p = Vector3.new(l.Base.X, l.Y + 0.2, l.Base.Z)
		local gone = (p - c.Pos):Dot(c.Down)
		local to = p + c.Down * math.max(3, (c.Way - gone) * rand:NextNumber(0.7, 1.1)) + c.Side * rand:NextNumber(-1, 1)
		local path = {}
		for k = 0, 5 do
			path[k + 1] = groundY(p:Lerp(to, k / 5), path[k] or p.Y) + 0.25
		end
		local axis, angle = rolling(c.Down, p, to, 0.7, 1.2)
		table.insert(rollers, {
			Copy = take(l.Copy.Kind), From = CFrame.new(p) * l.Base.Rotation, To = to, Wait = rand:NextNumber(0, 0.12), Time = rand:NextNumber(0.6, 1), T = 0,
			Pull = 1.3, Path = path, Lift = 0, Axis = axis, Roll = angle,
			Hop = rand:NextNumber(0.6, 1.4 + c.Might), Hops = rand:NextInteger(2, 3), Home = nil, Index = 0, Hid = false,
		})
	end
end

local function shake(c: Patch, part: number, height: number) -- some of the loose bills jump
	for _, l in c.Bills do
		if l.Order <= c.Dug and l.HopT >= 1 and rand:NextNumber() < part then
			l.Hop, l.HopT = height * rand:NextNumber(0.5, 1), 0
		end
	end
end

local function showLoose(info: Instance)
	local pos = info:GetAttribute("Pos") :: Vector3
	local dig = (info:GetAttribute("Dig") :: Vector3?) or pos
	local might = mightOf((info:GetAttribute("Size") :: number?) or 60)
	local flat = Vector3.new(dig.X - pos.X, 0, dig.Z - pos.Z)
	local down = if flat.Magnitude > 0.2 then flat.Unit else Vector3.xAxis
	local c: Patch = {
		Info = info, Down = down, Side = Vector3.new(-down.Z, 0, down.X), Wide = mix(6, 13, might), Way = math.clamp(flat.Magnitude, 5, 14), Pos = pos, Might = might,
		Bills = {}, Dug = (info:GetAttribute("Dug") :: number?) or 0, Stage = (info:GetAttribute("Stage") :: number?) or 0, Hot = 0, Shed = 0, Next = 0,
	}
	-- the pile's own bills on the slope between the dig and the top of the piece: each gets a lighter copy in its place
	local rng = Random.new(math.floor(pos.X * 31 + pos.Z * 17))
	local want = math.floor(mix(45, 150, might) * share())
	local seen: { [Instance]: boolean } = {}
	for _ = 1, want * 2 do
		if #c.Bills >= want then
			break
		end
		local low = rng:NextNumber(-0.12, 0.92) -- 0: the top, 1: the dig
		local out = rng:NextNumber(-1, 1)
		local round = math.sqrt(math.max(0, 1 - (low * 2 - 0.8) ^ 2 * 0.8)) -- (narrower at both ends)
		local hit = pileAt(pos + down * (low * c.Way) + c.Side * (out * round * c.Wide / 2))
		local part = if hit then hit.Instance else nil
		if hit and part and part:IsA("BasePart") and not seen[part] then
			seen[part] = true
			local copy = take(Economy.KindOfPart[part.Name] or "Cash")
			copy.Part.Transparency = 1
			table.insert(c.Bills, {
				Copy = copy, Base = part.CFrame, Under = part.Position.Y - hit.Position.Y + 0.06, Y = hit.Position.Y,
				Order = math.clamp((0.95 - low) * 0.8 + rng:NextNumber(-0.12, 0.12), 0, 0.95), Slip = rng:NextNumber(0.5, 1.3), Phase = rng:NextNumber(0, 6.28),
				Middle = (1 - math.abs(out)) * round, Hop = 0, HopT = 1, Fallen = 0,
			})
		end
	end
	table.insert(patches, c)
	task.spawn(warm, math.floor(mix(120, 480, might) * share()))
	if c.Dug == 0 then
		cue(CRUMBLE, pos, 2)
		shed(c, mix(3, 9, might)) -- the first sign
	end

	info:GetAttributeChangedSignal("Dug"):Connect(function()
		c.Dug = (info:GetAttribute("Dug") :: number?) or 0
		local now = os.clock()
		if now - c.Shed > 0.18 then
			c.Shed = now
			cue(CRUMBLE, c.Pos, 0.9 + 1.2 * c.Dug)
			shake(c, 0.15 + 0.3 * c.Dug, mix(0.5, 1.3, might))
			shed(c, mix(1, 3, might) + mix(2, 7, might) * c.Dug)
		end
	end)
	info:GetAttributeChangedSignal("Stage"):Connect(function()
		c.Stage = (info:GetAttribute("Stage") :: number?) or 0
		local middle = c.Pos + down * (c.Way * 0.4) + Vector3.new(0, 0.5, 0)
		middle = Vector3.new(middle.X, groundY(middle, middle.Y) + 0.5, middle.Z)
		if c.Stage < 3 then
			cue(CRUMBLE, middle, 3)
			dust(middle, 5 + 6 * might * c.Stage, c.Wide * 0.7)
		else -- it is about to go
			cue(DEEP, middle, 0.55 + 0.45 * might)
			shake(c, 0.6, mix(0.7, 1.8, might))
			shed(c, mix(4, 14, might))
			dust(middle, mix(10, 30, might), c.Wide)
		end
	end)
	info.Destroying:Connect(function()
		local i = table.find(patches, c)
		if i then
			table.remove(patches, i)
		end
		local s = slide
		for _, l in c.Bills do
			if c.Stage < 3 or l.Copy.Part.Transparency >= 1 then
				give(l.Copy)
			elseif s and os.clock() - s.Began < 0.3 then
				letDown(l.Copy, l.Copy.Part.CFrame, s, nil, 0)
			else
				table.insert(waiting, l.Copy)
			end
		end
		task.delay(0.4, function()
			for _, w in waiting do
				give(w)
			end
			table.clear(waiting)
		end)
	end)
end

local moved: { BasePart } = {}
local frames: { CFrame } = {}
local function tremble(c: Patch, now: number, dt: number)
	c.Hot += ((if c.Stage >= 3 then 1 else 0) - c.Hot) * math.min(1, dt * 4)
	-- the pile under them is dug away meanwhile: a few of them look again in every frame
	for _ = 1, math.min(#c.Bills, 8) do
		c.Next = c.Next % #c.Bills + 1
		local l = c.Bills[c.Next]
		l.Y = groundY(Vector3.new(l.Base.X, l.Y, l.Base.Z) + c.Down * (l.Fallen + SLIP * l.Slip * c.Dug), l.Y - 1)
	end
	local swell = c.Hot * mix(0.5, 1.7, c.Might)
	for _, l in c.Bills do
		local on = l.Order <= c.Dug
		local seen = l.Copy.Part.Transparency < 1
		if on ~= seen then
			l.Copy.Part.Transparency = if on then 0 else 1
		end
		if not on then
			continue
		end
		local jump = 0
		if l.HopT < 1 then
			l.HopT = math.min(1, l.HopT + dt / (0.22 + 0.16 * l.Hop))
			l.Fallen += dt * 1.2
			jump = 4 * l.HopT * (1 - l.HopT) * l.Hop
		end
		local live = math.clamp((c.Dug - l.Order) * 4, 0.25, 1) -- it starts gently
		local amp = (0.03 + 0.05 * c.Dug + 0.1 * c.Hot) * live
		local a, b = math.sin(now * 31 + l.Phase * 7), math.sin(now * 37 + l.Phase * 11)
		local p = l.Base.Position + c.Down * (l.Fallen + SLIP * l.Slip * c.Dug + a * amp)
		local y = l.Y + l.Under + math.abs(b) * amp * 1.6 + jump + swell * (0.25 + l.Middle) * (0.8 + 0.2 * b)
		local tilt = (0.05 + 0.1 * c.Dug + 0.16 * c.Hot) * live
		table.insert(moved, l.Copy.Part)
		table.insert(frames, CFrame.new(p.X, y, p.Z) * CFrame.Angles(a * tilt + jump * 0.5, 0, b * tilt) * l.Base.Rotation)
	end
end

-- a heap ---------------------------------------------------------------------------------------------
local function showHeap(info: Instance)
	local pos = info:GetAttribute("Pos") :: Vector3
	local full = (info:GetAttribute("Full") :: number?) or 1
	local might = mightOf(full)
	local n = math.ceil(math.min(mix(36, 230, might), full * 2.5) * share()) -- bills; from here on: pieces
	local many = if light() then math.floor(n * BODY / CLUMP) else 0
	n -= many * (CLUMP - 1)
	local radius = mix(2.2, 5.6, might)
	local tall = mix(0.62, 0.95, might)
	local rng = Random.new(full)
	-- its kinds, in the shares they fell in: "Cash=0.9;Pack5=0.1"
	local kinds: { string }, upTo: { number }, sum = {}, {}, 0
	for kind, part in string.gmatch((info:GetAttribute("Mix") :: string?) or "Cash=1", "(%w+)=([%d%.]+)") do
		sum += tonumber(part) or 0
		table.insert(kinds, kind)
		table.insert(upTo, sum)
	end
	local h: Heap = { Info = info, Pos = pos, Radius = radius, Pieces = {}, Want = n, Sunk = 0, Alive = true, Met = false }
	for i = 1, n do
		local r = radius * math.sqrt(rng:NextNumber())
		local a = rng:NextNumber(0, 2 * math.pi)
		local p = pos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local up = (1 - r / radius) * radius * tall * rng:NextNumber(0.35, 1) + 0.25
		local pick, kind = rng:NextNumber() * sum, kinds[1] or "Cash"
		for k, edge in upTo do
			if pick <= edge then
				kind = kinds[k]
				break
			end
		end
		if i <= many then -- the clumps: its body, under the single bills
			kind = if clumpOf[kind] then kind else "Cash"
			p = pos:Lerp(p, math.max(0, radius - 1.2) / radius)
			up = 0.4 + (1 - r / radius) * radius * tall * rng:NextNumber(0.3, 0.7)
		end
		h.Pieces[i] = {
			Kind = kind, Copy = nil, Here = false, Many = i <= many,
			At = CFrame.new(p.X, math.min(groundY(p, pos.Y), pos.Y + 4) + up, p.Z)
				* CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6.28), rng:NextNumber(-0.4, 0.4)),
		}
	end
	table.sort(h.Pieces, function(a, b)
		return a.At.Position.Y < b.At.Position.Y
	end)
	table.insert(heaps, h)
	-- a few glints over it, so it is found again when it is left behind
	local spot = Instance.new("Part")
	spot.Name = "HeapGlints"
	spot.Anchored, spot.CanCollide, spot.CanQuery, spot.CanTouch = true, false, false, false
	spot.Transparency = 1
	spot.Size = Vector3.new(radius * 1.4, radius * 0.6, radius * 1.4)
	spot.Position = pos + Vector3.new(0, radius * 0.4, 0)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(235, 255, 225))
	e.LightEmission = 0.6
	e.Lifetime = NumberRange.new(0.5, 0.9)
	e.Speed = NumberRange.new(0.4, 1.2)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.4, 0.7), NumberSequenceKeypoint.new(1, 0) })
	e.Rate = 7
	e.Enabled = false
	e.Parent = spot
	spot.Parent = folder

	local function draw()
		local left = (info:GetAttribute("Left") :: number?) or 0
		local before = h.Want
		h.Want = math.ceil(n * math.min(left / full, 1))
		local by = info:GetAttribute("By")
		local who = if typeof(by) == "number" then Players:GetPlayerByUserId(by) else nil
		local gone = math.max(before - h.Want, 1)
		for i = 1, n do
			place(h, i, who, (before - i) / gone * STREAM) -- (the top ones first)
		end
		e.Enabled = left > 0 and h.Pieces[1].Here and not Feedback.reduced()
	end
	-- every bill has landed by then; for who comes later, or missed the fall, it simply lies there
	task.delay((info:GetAttribute("ReadyIn") :: number?) or 0, function()
		if h.Alive then
			for _, p in h.Pieces do
				p.Here = true
			end
			draw()
		end
	end)
	info:GetAttributeChangedSignal("Left"):Connect(draw)
	info:GetAttributeChangedSignal("Pos"):Connect(function() -- the pile under it was dug away
		h.Sunk = pos.Y - (info:GetAttribute("Pos") :: Vector3).Y
		spot.Position = pos + Vector3.new(0, radius * 0.4 - h.Sunk, 0)
		for _, p in h.Pieces do
			if p.Copy then
				p.Copy.Part.CFrame = p.At - Vector3.new(0, h.Sunk, 0)
			end
		end
	end)
	info.Destroying:Connect(function()
		if ((info:GetAttribute("Left") :: number?) or 0) <= 0 then
			draw() -- the last gulp: the heap goes with it
		end
		h.Alive = false
		spot:Destroy()
		for i = 1, n do
			place(h, i)
		end
		local i = table.find(heaps, h)
		if i then
			table.remove(heaps, i)
		end
	end)
end

local function show(info: Instance)
	if info.Name == "Patch" then
		showLoose(info)
	elseif info.Name == "Heap" then
		showHeap(info)
	end
end
states.ChildAdded:Connect(show)
for _, c in states:GetChildren() do
	task.spawn(show, c)
end

-- the fall -------------------------------------------------------------------------------------------
fall.OnClientEvent:Connect(function(at: Vector3, foot: Vector3, cfs: { CFrame }, kinds: { string }, count: number, seconds: number, air: number?, by: number?)
	if #cfs == 0 then
		return
	end
	local might = mightOf(count)
	local who = if air and air > 0 and by then Players:GetPlayerByUserId(by) else nil
	local flat = Vector3.new(foot.X - at.X, 0, foot.Z - at.Z)
	local down = if flat.Magnitude > 0.5 then flat.Unit else Vector3.xAxis
	local side = Vector3.new(-down.Z, 0, down.X)
	local wide, long = 1, 1
	for _, cf in cfs do
		wide = math.max(wide, math.abs((cf.Position - at):Dot(side)))
		long = math.max(long, math.abs((cf.Position - at):Dot(down)))
	end
	local paths: { [number]: { number } } = {}
	for lane = -LANES, LANES do
		local a = at + side * (lane / LANES * wide)
		local b = foot + side * (lane / LANES * wide * 0.6)
		local path = table.create(KNOTS + 1)
		for k = 0, KNOTS do
			path[k + 1] = groundY(a:Lerp(b, k / KNOTS), foot.Y) + 0.4
		end
		paths[lane] = path
	end
	local s: Slide = { At = at, Foot = foot, Down = down, Side = side, Wide = wide, Long = long, Paths = paths, Seconds = seconds, Might = might, Began = os.clock() }
	slide = s

	-- sound, dust and notes: they run down the slope with the wave, more waves of them the bigger it is
	cue(RUMBLE, at, 0.45 + 0.65 * might)
	cue(DEEP, at, 0.3 + 0.8 * might)
	dust(at, mix(14, 60, might), wide * 1.6, mix(3, 6, might))
	notes(at + Vector3.new(0, 1, 0), mix(4, 90, might), wide, mix(8, 24, might))
	local steps = math.round(mix(2, 6, might))
	for k = 1, steps do
		task.delay(seconds * (0.2 + 0.62 * k / steps), function()
			local p = at:Lerp(foot, k / (steps + 0.6))
			local on = Vector3.new(p.X, groundY(p, foot.Y) + 0.6, p.Z)
			cue(THUMP, on, mix(0.25, 0.55, might) * rand:NextNumber(0.7, 1))
			dust(on, mix(8, 22, might), math.min(wide * 1.3, 11), mix(3, 5.5, might))
			notes(on, mix(1, 16, might), math.min(wide, 8), mix(6, 16, might))
		end)
	end
	if might > 0.6 then
		task.delay(seconds * 0.42, cue, RUMBLE, foot, might)
	end
	task.delay(seconds * 0.84, function()
		cue(THUMP, foot, 0.6 + 0.6 * might)
		dust(foot + Vector3.new(0, 0.5, 0), mix(10, 36, might), math.min(wide * 1.2, 7), mix(3, 4.5, might)) -- (it must not reach the eyes)
		notes(foot + Vector3.new(0, 1.5, 0), mix(3, 16, might), 5, mix(7, 17, might))
	end)

	-- the bills: those that become the heap, the loose ones that waited, and the ones that spill past it
	local home: Heap? = nil
	for _, h in heaps do
		if not h.Met and (h.Pos - foot).Magnitude < 0.5 then
			home = h
		end
	end
	local function start(i: number): CFrame -- somewhere in the piece that comes loose, near its surface
		local cf = cfs[(i - 1) % #cfs + 1]
		local p = cf.Position + side * rand:NextNumber(-1, 1) * (1 + 3 * might) + down * rand:NextNumber(-1, 1) * (1 + might)
		return CFrame.new(p.X, math.max(p.Y, groundY(p, p.Y)) + rand:NextNumber(0.1, 0.5 + 1.6 * might), p.Z) * cf.Rotation
	end
	for i, copy in waiting do
		letDown(copy, copy.Part.CFrame, s, nil, 0, if i % 2 == 0 then who else nil)
	end
	table.clear(waiting)
	task.spawn(function() -- (a big one is set up over a few frames)
		local spill = math.ceil((if who then mix(10, 110, might) elseif home then mix(14, 190, might) else mix(50, 300, might)) * share()) -- bills; then pieces
		local flying = if who then math.ceil(math.min(mix(36, 230, might), count * 2.5) * share() * (air :: number) / count) else 0
		local many = if light() then math.floor(spill * BODY / CLUMP) else 0
		spill -= many * (CLUMP - 1)
		local pieces = if home then #home.Pieces else 0
		if home then
			home.Met = true
		end
		for i = 1, math.max(spill, pieces, flying) do
			if i <= flying then
				local from = start(i * 3)
				local copy = take(kinds[(i * 3 - 1) % #kinds + 1])
				copy.Part.CFrame = from
				letDown(copy, from, s, nil, 0, who)
			end
			if home and i <= pieces then
				local from = start(i)
				local piece = home.Pieces[i]
				local copy = if piece.Many then takeClump(piece.Kind) else take(piece.Kind)
				copy.Part.CFrame = from
				letDown(copy, from, s, home, i)
			end
			if i <= spill then
				local from = start(i * 7)
				local kind = kinds[(i * 7 - 1) % #kinds + 1]
				local copy = if i <= many then takeClump(if clumpOf[kind] then kind else "Cash") else take(kind)
				copy.Part.CFrame = from
				letDown(copy, from, s, nil, 0)
			end
			if i % 30 == 0 then
				RunService.Heartbeat:Wait()
			end
		end
	end)
end)

local function roll(r: Roller, eye: Vector3): CFrame
	local p0, to = r.From.Position, r.To
	local s = r.T ^ r.Pull
	local knots = #r.Path - 1
	local k = s * knots
	local k0 = math.min(math.floor(k), knots - 1)
	local slope = r.Path[k0 + 1] + (r.Path[k0 + 2] - r.Path[k0 + 1]) * (k - k0)
	local hop = math.abs(math.sin(r.T * r.Hops * math.pi)) * r.Hop * (1 - 0.7 * r.T)
	local y = slope + (p0.Y - r.Path[1]) * (1 - s) + r.Lift * s ^ 3 + hop
	if not r.Home and r.T > 0.8 then
		y -= (r.T - 0.8) * (if r.Copy.Many then 14 else 6)
	end
	local at = Vector3.new(p0.X + (to.X - p0.X) * s, y, p0.Z + (to.Z - p0.Z) * s)
	local turn = CFrame.fromAxisAngle(r.Axis, r.Roll * s) * (r.From - p0)
	local home = r.Home
	if home and r.T > 0.75 then
		turn = turn:Lerp(home.Pieces[r.Index].At.Rotation, (r.T - 0.75) / 0.25)
	end
	local close = (at - eye).Magnitude < (if r.Copy.Many then FACE + 2.5 else FACE)
	if close ~= r.Hid then
		r.Hid = close
		r.Copy.Part.Transparency = if close then 1 else 0
	end
	return turn + at
end

local me = Players.LocalPlayer
local function fly(f: Flier, camera: Camera?): CFrame
	local view = if camera then camera.CFrame else CFrame.identity
	local character = f.Who.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local own = f.Who == me and root ~= nil and root:IsA("BasePart") and (view.Position - root.Position).Magnitude < 5 -- (seen from their own eyes)
	if own then
		local intake = me:GetAttribute("WH_ToolIntake") -- the tool in hand; without one just under the view, as in MountainGrab
		f.End = view * (if typeof(intake) == "Vector3" then intake else Vector3.new(0, -1.15, -1.8))
	elseif root and root:IsA("BasePart") then
		f.End = root.Position + Vector3.new(0, 0.5, 0)
	end
	local p0, to = f.From.Position, f.End
	local e = (math.exp(2.6 * f.T) - 1) / (math.exp(2.6) - 1)
	local u = 1 - e
	local p = p0 * (u * u * u) + (p0 + f.Out) * (3 * u * u * e) + (to + (p0 - to) * 0.3 + Vector3.new(0, 0.5, 0)) * (3 * u * e * e) + to * (e * e * e)
	local size = 1 - 0.55 * math.clamp((f.T - 0.8) / 0.2, 0, 1) ^ 2
	if own then
		local a, b = view:PointToObjectSpace(p), view:PointToObjectSpace(p0)
		local top = math.max(0, if b.Z < -0.1 then b.Y / -b.Z else 0) * (1 - f.T) -- (not over the crosshair, unless it lay higher)
		if a.Z < -0.1 and a.Y > -a.Z * top then
			p = view * Vector3.new(a.X, -a.Z * top, a.Z)
		end
		size = math.min(size, 0.34 * math.max(-a.Z, 0.3) / modelOf(f.Copy.Kind).Size.Magnitude)
	end
	resize(f.Copy, size)
	return CFrame.new(p) * CFrame.fromAxisAngle(f.Axis, f.Turns * 2 * math.pi * f.T) * f.From.Rotation
end

RunService.RenderStepped:Connect(function(dt)
	lately += (math.min(dt, 0.1) - lately) * 0.03
	if #rollers == 0 and #patches == 0 and #fliers == 0 then
		return
	end
	table.clear(moved)
	table.clear(frames)
	local now = os.clock()
	for _, c in patches do
		if #c.Bills > 0 then
			tremble(c, now, dt)
		end
	end
	local eye = if Workspace.CurrentCamera then Workspace.CurrentCamera.CFrame.Position else Vector3.zero
	for i = #rollers, 1, -1 do
		local r = rollers[i]
		if r.Wait > 0 then
			r.Wait -= dt
			continue
		end
		r.T += dt / r.Time
		if r.Who and r.Off and r.T >= r.Off then
			local part = r.Copy.Part
			flyTo(r.Copy, r.Who, 0, (roll(r, eye).Position - part.Position) / dt)
			part.Transparency = 0
			rollers[i] = rollers[#rollers]
			rollers[#rollers] = nil
			continue
		end
		if r.T >= 1 then
			give(r.Copy)
			if r.Home then
				r.Home.Pieces[r.Index].Here = true
				place(r.Home, r.Index)
			end
			rollers[i] = rollers[#rollers]
			rollers[#rollers] = nil
			continue
		end
		table.insert(moved, r.Copy.Part)
		table.insert(frames, roll(r, eye))
	end
	for i = #fliers, 1, -1 do
		local f = fliers[i]
		if f.Wait > 0 then
			f.Wait -= dt
			continue
		end
		f.T += dt / f.Time
		if f.T >= 1 then
			give(f.Copy)
			fliers[i] = fliers[#fliers]
			fliers[#fliers] = nil
			continue
		end
		table.insert(moved, f.Copy.Part)
		table.insert(frames, fly(f, Workspace.CurrentCamera))
	end
	if #moved > 0 then
		Workspace:BulkMoveTo(moved, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)
