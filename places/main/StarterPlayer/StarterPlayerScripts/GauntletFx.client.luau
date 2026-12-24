--!strict
-- GauntletFx (Agent B, 2026-11-20, records B-2026-11-20-black-market-gear and B-2026-11-20-gauntlet-polish): the Jackpot
-- Gauntlet's life on this client.
-- (A, 2026-12-08, record A-2026-12-08-gauntlet-restore) back to the reels after the 2026-12-07 vault dial: the user found
-- the slot look compliant. The dial version is in ServerStorage/Backups/GauntletRestore_2026-12-08.
--   * The own viewmodel (camera.WH_ToolView with ToolId JackpotGauntlet, built by ToolController from
--     ReplicatedStorage.Assets.Tools.JackpotGauntlet):
--       - idle: the bulbs around the reel box chase, the crystal and the palm core breathe, sparks drift off the crystal
--         and the fingertips, and a soft loop plays (an energy hum and a glassy shimmer, Pro Sound Effects);
--       - every grab: the fingers close and open, the reels spin and stop one by one, the lever dips, the palm core
--         flares, a burst of green sparks at the fingertips;
--       - the 777 JACKPOT (the server's Remotes.ToolFx "Pulse" with Jackpot = true): the reels stop on 7-7-7, the lever
--         is pulled all the way, the bulbs flash gold, the crystal flares, a "777 JACKPOT!" banner and a gold screen flash.
--   * Every player's grab: a green energy ring on the hit point. Every player's jackpot: a big energy hand closes on it,
--     gold light beams, gold sparks and a coin shower (smaller with Reduce effects), and the slot sound there.
--   * Other players holding the gauntlet carry the loop quietly in 3D.
-- Animated pieces carry attributes (Finger + Seg, Reel, Lever, Bulb); pivots are the Handle's Attachments
-- Piv_<Finger>_<Seg>, Piv_Reel<n>, Piv_Lever. Each frame they are placed from their rest offsets to the Handle, so
-- ToolController's PivotTo of the whole model keeps working.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- random pitch 0.92-1.08 on every play (Agent A, 2026-11-21, user: "never make the same action boring")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback"))
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local ToolConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Tools"):WaitForChild("ToolConfig"))
local MenuSettings = require(ReplicatedStorage.Shared:WaitForChild("Menu"):WaitForChild("MenuSettings"))
local toolFx = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("ToolFx")

local ID = "JackpotGauntlet"
-- (Agent A, 2026-11-27, tools quality pass) hot magenta instead of emerald: green vanished on the green pile
local EMERALD = Color3.fromRGB(255, 43, 214)
local GOLD = Color3.fromRGB(255, 196, 58)
local GOLD_L = Color3.fromRGB(255, 228, 130)
local WHITE = Color3.fromRGB(246, 240, 226)
local CURL = { 65, 55, 40 } -- degrees per segment, fully closed
local SPIN = 26 -- rad/s while a reel spins
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SND_JACKPOT = "rbxassetid://9119220620" -- Slot Machine 19 (Pro Sound Effects, Roblox-licensed; the casino pistol's 777)
local SND_TICK = "rbxassetid://9114551884" -- Gambling Chips 1 (Pro Sound Effects, Roblox-licensed)
-- the loop while it is held: Metallic Glow Constant Deep Ticking Bassy Hum 2 and Heavenly Tone Constant Glowing Glassy
-- Ringing 1 (Pro Sound Effects, Creator Store, Roblox-licensed)
local LOOPS = {
	{ Id = "rbxassetid://9125674114", Volume = 0.08, Speed = 1.0 }, -- (A, 2026-11-29 sound pass) hum 0.16 -> 0.08
	{ Id = "rbxassetid://9125605298", Volume = 0.05, Speed = 1.12 },
}

local function reduced(): boolean
	return MenuSettings.Get("ReduceEffects") == true
end

-- the strips (from the model: "a,b,c|..."), for the 7s and the random stops
local STRIPS: { { string } } = {}
do
	local m = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Tools"):WaitForChild(ID, 30)
	local text = m and m:GetAttribute("Strips")
	if typeof(text) == "string" then
		for strip in text:gmatch("[^|]+") do
			table.insert(STRIPS, string.split(strip, ","))
		end
	end
end

local function sound(id: string, volume: number, speed: number?, start: number?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = (speed or 1) * Feedback.pitch()
	s.TimePosition = start or 0
	s.SoundGroup = Feedback.groupFor(nil) -- (A, 2026-11-29 sound pass) SFX group
	s.Parent = SoundService
	s:Play()
	Debris:AddItem(s, 4)
end

local function emitter(parent: Instance, color: ColorSequence, size: number, speed: NumberRange, life: NumberRange, rate: number): ParticleEmitter
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = SPARK
	pe.Color = color
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new(0.1, 1)
	pe.Lifetime = life
	pe.Speed = speed
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Rate = rate
	pe.Drag = 3
	pe.Parent = parent
	return pe
end

----------------------------------------------------------------------------------------------------
-- the own viewmodel
----------------------------------------------------------------------------------------------------
type Piece = { Part: BasePart, Rest: CFrame, Finger: string?, Seg: number?, Reel: number?, Lever: boolean? }
type View = {
	Model: Model, Handle: BasePart, Pieces: { Piece }, Pivots: { [string]: Vector3 },
	Gem: BasePart?, GemSize: Vector3?, Light: PointLight?, Core: BasePart?, CoreLight: PointLight?,
	Bulbs: { BasePart }, Tips: ParticleEmitter?, CrystalFx: ParticleEmitter?,
}
local view: View? = nil
local grabAt = -10
local jackpotAt = -10
local reelAngle = { 0, 0, 0 }
local reelTarget = { 1, 1, 1 }
local reelStopAt = { 0, 0, 0 }
local reelFrom = { 0, 0, 0 }
-- (A, 2026-12-11, record A-2026-12-11-grab-feel-adjustments: the Gauntlet grabs every 0.6-0.72 s, it was 1.0-1.2) the
-- reels follow the grab pace: reelPace (0.5-1, from the time between grabs in a row, kept over a pause) shortens the
-- spin, the stops and the settle so reel 3 lands and rests a beat (0.85 of the gap) before the next grab. The 777 JACKPOT reveal keeps its full timing (7-7-7 settled at 0.96 s) and
-- is never cut: a grab within JACKPOT_HOLD s of it leaves the reels alone, so 7-7-7 stays in view a moment.
local reelPace = 1 -- this spin's pace (1 on the jackpot)
local holdPace = 1 -- the pace of the grabs in a row
local JACKPOT_HOLD = 1.35

local function makeView(model: Model): View?
	local handle = model.PrimaryPart
	if not handle then
		return nil
	end
	local h = handle.CFrame
	local v: View = { Model = model, Handle = handle, Pieces = {}, Pivots = {}, Bulbs = {} }
	for _, a in handle:GetChildren() do
		if a:IsA("Attachment") and a.Name:sub(1, 4) == "Piv_" then
			v.Pivots[a.Name] = a.Position
		end
	end
	local bulbs: { { n: number, p: BasePart } } = {}
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			local finger, seg, reel, lever = p:GetAttribute("Finger"), p:GetAttribute("Seg"), p:GetAttribute("Reel"), p:GetAttribute("Lever")
			if typeof(finger) == "string" or typeof(reel) == "number" or lever == true then
				table.insert(v.Pieces, {
					Part = p, Rest = h:ToObjectSpace(p.CFrame),
					Finger = if typeof(finger) == "string" then finger else nil,
					Seg = if typeof(seg) == "number" then seg else nil,
					Reel = if typeof(reel) == "number" then reel else nil,
					Lever = lever == true,
				})
			end
			local b = p:GetAttribute("Bulb")
			if typeof(b) == "number" then
				table.insert(bulbs, { n = b, p = p })
			end
			if p.Name == "Crystal_Gem" then
				v.Gem, v.GemSize = p, p.Size
				v.Light = p:FindFirstChildOfClass("PointLight")
			elseif p.Name == "PalmCore" then
				v.Core = p
				v.CoreLight = p:FindFirstChildOfClass("PointLight")
			end
		end
	end
	table.sort(bulbs, function(a, b) return a.n < b.n end)
	for _, b in bulbs do
		table.insert(v.Bulbs, b.p)
	end
	-- sparks: a few drifting off the crystal, a burst source at the fingertips (the model is scaled: sizes follow)
	local k = model:GetScale()
	local crystalAt, tipsAt = handle:FindFirstChild("FX_Crystal"), handle:FindFirstChild("FX_Tips")
	if crystalAt then
		v.CrystalFx = emitter(crystalAt, ColorSequence.new(EMERALD, GOLD_L), 0.08 * k, NumberRange.new(0.2 * k, 0.6 * k), NumberRange.new(0.4, 0.8), if reduced() then 0 else 4)
	end
	if tipsAt then
		local pe = emitter(tipsAt, ColorSequence.new(EMERALD, Color3.fromRGB(255, 190, 240)), 0.1 * k, NumberRange.new(1 * k, 3 * k), NumberRange.new(0.2, 0.45), 0)
		pe.Enabled = true
		v.Tips = pe
	end
	reelAngle = { 0, 0, 0 }
	return v
end

local function curlAt(t: number): number
	if t < 0 then
		return 0
	elseif t < 0.1 then
		return t / 0.1
	elseif t < 0.22 then
		return 1
	elseif t < 0.5 then
		return 1 - (t - 0.22) / 0.28
	end
	return 0
end

-- the lever: a small dip on every grab, all the way down on the jackpot
local function leverAt(now: number): number
	local tj = now - jackpotAt
	if tj >= 0 and tj < 0.9 then
		return if tj < 0.15 then tj / 0.15 elseif tj < 0.45 then 1 else 1 - (tj - 0.45) / 0.45
	end
	local t = now - grabAt
	if t >= 0 and t < 0.35 then
		return 0.25 * (if t < 0.08 then t / 0.08 else 1 - (t - 0.08) / 0.27)
	end
	return 0
end

local function pickStops(jackpot: boolean)
	for n = 1, 3 do
		local strip = STRIPS[n] or {}
		local sevens, others = {}, {}
		for i, s in strip do
			table.insert(if s == "7" then sevens else others, i)
		end
		if jackpot and #sevens > 0 then
			reelTarget[n] = sevens[math.random(1, #sevens)]
		elseif n == 3 and #others > 0 and STRIPS[1] and STRIPS[2] and STRIPS[1][reelTarget[1]] == "7" and STRIPS[2][reelTarget[2]] == "7" then
			reelTarget[n] = others[math.random(1, #others)] -- never a 7-7-7 that is not a jackpot
		else
			reelTarget[n] = math.random(1, math.max(1, #strip))
		end
	end
end

local function onGrab(jackpot: boolean)
	local now = os.clock()
	local gap = now - grabAt
	grabAt = now
	if jackpot or now - jackpotAt >= JACKPOT_HOLD then
		if gap < 2 then
			holdPace = math.clamp(gap * 0.85 / 0.72, 0.5, 1) -- 0.72 s: a normal reel 3 settled
		end
		reelPace = if jackpot then 1 else holdPace
		pickStops(jackpot)
		for n = 1, 3 do
			reelStopAt[n] = now + (if jackpot then 0.32 + (n - 1) * 0.26 else (0.32 + (n - 1) * 0.14) * reelPace)
		end
	end
	if jackpot then
		jackpotAt = now
	end
	local v = view
	if v and v.Tips then
		v.Tips:Emit(if reduced() then 6 else (if jackpot then 30 else 14))
	end
end

local function place(v: View, now: number)
	local h = v.Handle.CFrame
	local c = curlAt(now - grabAt)
	local chains: { [string]: { CFrame } } = {}
	for _, name in { "Index", "Middle", "Ring", "Pinky", "Thumb" } do
		local t = CFrame.identity
		local list = {}
		for seg = 1, 3 do
			local piv = v.Pivots["Piv_" .. name .. "_" .. seg]
			if piv then
				local turn = if name == "Thumb" then CFrame.Angles(0, math.rad(35 * c), 0) else CFrame.Angles(math.rad(-(CURL[seg] or 40) * c), 0, 0)
				t = t * CFrame.new(piv) * turn * CFrame.new(-piv)
			end
			list[seg] = t
		end
		chains[name] = list
	end
	local leverPiv = v.Pivots["Piv_Lever"] or Vector3.zero
	local lever = CFrame.new(leverPiv) * CFrame.Angles(math.rad(70 * leverAt(now)), 0, 0) * CFrame.new(-leverPiv)
	local parts, cfs = {}, {}
	for _, pc in v.Pieces do
		local cf: CFrame
		if pc.Finger then
			local list = chains[pc.Finger]
			cf = h * (if list then list[pc.Seg or 1] or CFrame.identity else CFrame.identity) * pc.Rest
		elseif pc.Reel then
			local n = pc.Reel :: number
			local piv = v.Pivots["Piv_Reel" .. n] or Vector3.zero
			cf = h * CFrame.new(piv) * CFrame.Angles(reelAngle[n], 0, 0) * CFrame.new(-piv) * pc.Rest
		else
			cf = h * lever * pc.Rest
		end
		table.insert(parts, pc.Part)
		table.insert(cfs, cf)
	end
	workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	-- light: the crystal breathes and flares on the jackpot; the palm core flares on each grab
	local j = math.clamp(1 - (now - jackpotAt) / 1.2, 0, 1)
	local g = math.clamp(1 - (now - grabAt) / 0.35, 0, 1)
	if v.Gem and v.GemSize then
		v.Gem.Size = v.GemSize * (1 + 0.06 * math.sin(now * 3) + 0.45 * j)
		if v.Light then
			v.Light.Brightness = 1.2 + 4 * j
			v.Light.Range = 6 + 6 * j
		end
	end
	if v.Core then
		v.Core.Transparency = 0.25 - 0.25 * g
		if v.CoreLight then
			v.CoreLight.Brightness = 0.6 + 2.4 * math.max(g, j)
		end
	end
	-- the bulbs: a slow chase; fast while the reels spin; all gold flashing on the jackpot
	local nb = #v.Bulbs
	if nb > 0 then
		local spinning = now - grabAt < 0.75 * reelPace
		local speed = if spinning then 22 else 6
		local head = math.floor(now * speed) % nb
		for i, b in v.Bulbs do
			if j > 0 then
				b.Color = if math.floor(now * 12) % 2 == 0 then GOLD else WHITE
			else
				local lit = ((i - 1 - head) % nb) < (if spinning then 4 else 3)
				b.Color = if lit then GOLD_L else Color3.fromRGB(110, 80, 40)
			end
		end
	end
end

local function stepReels(dt: number, now: number)
	for n = 1, 3 do
		local target = -(reelTarget[n] - 1) * math.rad(60)
		if now < reelStopAt[n] and now - grabAt < 1.5 then
			reelAngle[n] += SPIN * dt
			reelFrom[n] = reelAngle[n]
		elseif reelFrom[n] ~= target then
			-- settle onto the stop: the nearest turn of the target ahead of the spin, with a short ease
			local from = reelFrom[n]
			local goal = target + math.ceil((from - target) / (2 * math.pi)) * 2 * math.pi
			local f = math.clamp((now - reelStopAt[n]) / (0.12 * reelPace), 0, 1)
			reelAngle[n] = from + (goal - from) * (1 - (1 - f) ^ 3)
			if f >= 1 then
				reelAngle[n] = target
				reelFrom[n] = target
				if view then
					sound(SND_TICK, 0.22, 1.6 + n * 0.1)
				end
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- the loop sound while the gauntlet is held (own: 2D; others: quiet 3D on their character)
----------------------------------------------------------------------------------------------------
local ownLoops: { Sound } = {}
local function ownLoopsOn(on: boolean, dt: number)
	if on and #ownLoops == 0 then
		for _, l in LOOPS do
			local s = Instance.new("Sound")
			s.Name = "WH_GauntletLoop"
			s.SoundId = l.Id
			s.Looped = true
			s.Volume = 0
			s.PlaybackSpeed = l.Speed * Feedback.pitch()
			s.SoundGroup = Feedback.groupFor(nil) -- (A, 2026-11-29 sound pass) SFX group
			s:SetAttribute("Target", l.Volume)
			s.Parent = SoundService
			s:Play()
			table.insert(ownLoops, s)
		end
	end
	for i = #ownLoops, 1, -1 do
		local s = ownLoops[i]
		local target = (s:GetAttribute("Target") :: number) * (if on then 1 else 0)
		-- the jackpot lifts the shimmer for a moment
		if on and i == 2 then
			target *= 1 + 2 * math.clamp(1 - (os.clock() - jackpotAt) / 1.5, 0, 1)
		end
		s.Volume += (target - s.Volume) * math.min(1, dt * 4)
		if not on and s.Volume < 0.004 then
			s:Destroy()
			table.remove(ownLoops, i)
		end
	end
end

local otherLoops: { [Player]: Sound } = {}
local function stepOthers()
	for _, p in Players:GetPlayers() do
		if p ~= player then
			local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			local holding = root ~= nil and p:GetAttribute("Tool") == ID and p:GetAttribute("InGame") == true
			local s = otherLoops[p]
			if holding and not s then
				local snd = Instance.new("Sound")
				snd.Name = "WH_GauntletLoop"
				snd.SoundId = LOOPS[1].Id
				snd.Looped = true
				snd.Volume = 0.05 -- (A, 2026-11-29 sound pass) halved with the hum
				snd.SoundGroup = Feedback.groupFor(nil) -- (A, 2026-11-29 sound pass) SFX group
				snd.RollOffMaxDistance = 28
				snd.RollOffMinDistance = 4
				snd.Parent = root
				snd:Play()
				otherLoops[p] = snd
			elseif s and (not holding or s.Parent ~= root) then
				s:Destroy()
				otherLoops[p] = nil
			end
		end
	end
end
Players.PlayerRemoving:Connect(function(p)
	local s = otherLoops[p]
	if s then
		s:Destroy()
		otherLoops[p] = nil
	end
end)

----------------------------------------------------------------------------------------------------
-- world effects: the grab ring (anyone), the jackpot (banner for the own, hand + beams + gold for anyone)
----------------------------------------------------------------------------------------------------
local function fxPart(size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = transparency
	p.Size = size
	p.CFrame = cf
	if shape then
		p.Shape = shape
	end
	p.Parent = workspace
	return p
end

-- an emerald ring that widens and fades where the grab landed
local function grabRing(at: Vector3, big: boolean)
	if reduced() and not big then
		return
	end
	-- (Agent A, 2026-11-27 round 6: a pale pink ring vanished on the pale-yellow floor) a deep purple shock disc and a gold
	-- core that snaps out first; both read on the floor and on the green pile
	local r = if big then 22 else 9
	local flat = CFrame.new(at + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	local ring = fxPart(Vector3.new(0.12, 1, 1), flat, Color3.fromRGB(106, 0, 217), 0.1, Enum.PartType.Cylinder)
	TweenService:Create(ring, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.05, r, r), Transparency = 1 }):Play()
	local core = fxPart(Vector3.new(0.16, 1, 1), flat * CFrame.new(0.04, 0, 0), GOLD, 0, Enum.PartType.Cylinder)
	TweenService:Create(core, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.08, r * 0.45, r * 0.45), Transparency = 1 }):Play()
	Debris:AddItem(ring, 0.55)
	Debris:AddItem(core, 0.3)
end

local function banner()
	local gui = Instance.new("ScreenGui")
	gui.Name = "WH_JackpotBanner"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 8
	gui.Parent = player:WaitForChild("PlayerGui")
	-- a short gold flash at the screen's edges
	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = GOLD
	flash.BackgroundTransparency = if reduced() then 1 else 0.7
	flash.BorderSizePixel = 0
	flash.Parent = gui
	TweenService:Create(flash, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.3)
	label.Size = UDim2.fromScale(0.5, 0.12)
	label.BackgroundTransparency = 1
	label.Text = "777 JACKPOT!"
	label.TextScaled = true
	label.TextColor3 = GOLD
	label.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Parent = label
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, GOLD_L), ColorSequenceKeypoint.new(0.5, GOLD), ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 140, 20)) })
	grad.Rotation = 90
	grad.Parent = label
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = label
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(1.1, function()
		TweenService:Create(label, TweenInfo.new(0.35), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(0.35), { Transparency = 1 }):Play()
	end)
	Debris:AddItem(gui, 1.6)
end

local function block(model: Model, size: Vector3)
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Material = Enum.Material.Neon
	p.Color = EMERALD
	p.Transparency = 0.35
	p.Size = size
	p.Parent = model
	return p
end

-- the jackpot at a point: a voxel hand of light comes down and closes, gold beams rise, gold sparks and coins burst
local function jackpotAt3D(at: Vector3)
	local reduce = reduced()
	local model = Instance.new("Model")
	model.Name = "WH_JackpotHand"
	local s = if reduce then 0.6 else 1.1
	local look = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
	local base = CFrame.lookAt(at, at + (if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)))
	local palm = block(model, Vector3.new(3.6, 0.8, 3.2) * s)
	local fingers = {}
	for i = 1, 4 do
		local x = (-1.35 + (i - 1) * 0.9) * s
		table.insert(fingers, { block(model, Vector3.new(0.7, 0.7, 2.4) * s), x })
	end
	local thumb = block(model, Vector3.new(0.75, 0.7, 2) * s)
	model.Parent = workspace
	-- beams of gold light around the point
	local beams = {}
	if not reduce then
		for i = 1, 6 do
			local a = (i / 6) * math.pi * 2
			local b = fxPart(Vector3.new(0.35, 9, 0.35), CFrame.new(at + Vector3.new(math.cos(a) * 2.2, 4.5, math.sin(a) * 2.2)) * CFrame.Angles(math.sin(a) * 0.25, 0, math.cos(a) * 0.25), GOLD, 0.35)
			table.insert(beams, b)
		end
	end
	local spark = Instance.new("Attachment")
	spark.WorldPosition = at + Vector3.new(0, 1, 0)
	spark.Parent = workspace.Terrain
	local gold = emitter(spark, ColorSequence.new(GOLD, GOLD_L), 1.2, NumberRange.new(14, 30), NumberRange.new(0.6, 1.2), 0)
	gold.Acceleration = Vector3.new(0, -32, 0)
	gold.Drag = 0.5
	local green = emitter(spark, ColorSequence.new(EMERALD, Color3.fromRGB(255, 190, 240)), 0.8, NumberRange.new(8, 18), NumberRange.new(0.4, 0.8), 0)
	-- coins: little gold discs that pop up and fall
	local coins = {}
	for _ = 1, (if reduce then 0 else 14) do
		local c = fxPart(Vector3.new(0.12, 0.7, 0.7), CFrame.new(at + Vector3.new(0, 1, 0)), GOLD, 0, Enum.PartType.Cylinder)
		c.Material = Enum.Material.SmoothPlastic
		table.insert(coins, { Part = c, Vel = Vector3.new(math.random() - 0.5, 1.2 + math.random() * 0.6, math.random() - 0.5) * 16, Spin = (math.random() - 0.5) * 20 })
	end
	local start = os.clock()
	local last = start
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local dt = now - last
		last = now
		local t = now - start
		local drop = math.clamp(t / 0.3, 0, 1)
		local close = math.clamp((t - 0.25) / 0.2, 0, 1)
		local fade = math.clamp((t - 0.6) / 0.35, 0, 1)
		local root = base * CFrame.new(0, (7 - 5.5 * (1 - (1 - drop) ^ 2)) * s, 0)
		palm.CFrame = root
		for _, f in fingers do
			local piv = root * CFrame.new(f[2], 0, -1.6 * s)
			f[1].CFrame = piv * CFrame.Angles(math.rad(-80 * close), 0, 0) * CFrame.new(0, 0, -1.2 * s)
		end
		thumb.CFrame = root * CFrame.new(2.1 * s, 0, -0.6 * s) * CFrame.Angles(0, math.rad(50 * close), 0) * CFrame.new(0, 0, -1 * s)
		for _, p in model:GetChildren() do
			if p:IsA("BasePart") then
				p.Transparency = 0.35 + 0.65 * fade
			end
		end
		for i, b in beams do
			b.Transparency = 0.35 + 0.65 * math.clamp((t - 0.2) / 0.8, 0, 1)
			b.CFrame = CFrame.new(at) * CFrame.Angles(0, t * 1.5 + i, 0) * CFrame.new(2.2 + t * 1.5, 4.5, 0)
		end
		for _, c in coins do
			c.Vel += Vector3.new(0, -40 * dt, 0)
			c.Part.CFrame = (c.Part.CFrame + c.Vel * dt) * CFrame.Angles(c.Spin * dt, 0, 0)
			c.Part.Transparency = math.clamp((t - 0.7) / 0.4, 0, 1)
		end
		if close >= 1 and not model:GetAttribute("Burst") then
			model:SetAttribute("Burst", true)
			gold:Emit(if reduce then 25 else 80)
			green:Emit(if reduce then 10 else 30)
		end
		if t > 1.15 then
			conn:Disconnect()
			model:Destroy()
			for _, b in beams do
				b:Destroy()
			end
			for _, c in coins do
				c.Part:Destroy()
			end
		end
	end)
	Debris:AddItem(spark, 3)
end

toolFx.OnClientEvent:Connect(function(kind: unknown, who: unknown, id: unknown, data: unknown)
	if kind ~= "Pulse" or id ~= ID or typeof(data) ~= "table" then
		return
	end
	local d = data :: any
	local jackpot = d.Jackpot == true
	if who == player then
		onGrab(jackpot)
		if jackpot then
			banner()
			sound(SND_JACKPOT, 0.5, 1, 0.12)
		end
	end
	if typeof(d.Hit) == "Vector3" then
		grabRing(d.Hit, jackpot)
		if jackpot then
			jackpotAt3D(d.Hit)
			if who ~= player then
				local s = Instance.new("Sound")
				s.SoundId = SND_JACKPOT
				s.Volume = 0.35
				s.TimePosition = 0.12
				s.SoundGroup = Feedback.groupFor(nil) -- (A, 2026-11-29 sound pass) SFX group
				local a = Instance.new("Attachment")
				a.WorldPosition = d.Hit
				a.Parent = workspace.Terrain
				s.Parent = a
				s:Play()
				Debris:AddItem(a, 4)
			end
		end
	end
end)

RunService.RenderStepped:Connect(function(dt)
	local m = camera:FindFirstChild("WH_ToolView")
	if m and m:IsA("Model") and m:GetAttribute("ToolId") == ID then
		if not view or view.Model ~= m then
			view = makeView(m)
		end
	else
		view = nil
	end
	local v = view
	-- the loop plays while the viewmodel is in front of the camera (ToolController parks a hidden one far below)
	local shown = false
	if v and v.Handle.Parent then
		shown = camera.CFrame:PointToObjectSpace(v.Handle.Position).Y > -10
	end
	ownLoopsOn(shown, dt)
	stepOthers()
	-- the own held copy (Character.WH_HeldTool): its labels stay hidden here (first person hides only the parts)
	local held = player.Character and player.Character:FindFirstChild("WH_HeldTool")
	if held and held:GetAttribute("ToolId") == ID and not held:GetAttribute("WH_LabelsHidden") then
		held:SetAttribute("WH_LabelsHidden", true) -- set on this client only
		for _, g in held:GetDescendants() do
			if g:IsA("SurfaceGui") then
				g.Enabled = false
			end
		end
	end
	if not v or not v.Handle.Parent then
		return
	end
	local now = os.clock()
	if v.CrystalFx then
		v.CrystalFx.Enabled = shown and not reduced()
	end
	stepReels(dt, now)
	place(v, now)
end)

-- the definition is looked up so a rename shows here first
assert(ToolConfig.ById[ID], "GauntletFx: no " .. ID .. " in ToolConfig")
