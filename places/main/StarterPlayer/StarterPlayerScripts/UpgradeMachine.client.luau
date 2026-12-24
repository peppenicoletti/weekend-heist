--!strict
-- UpgradeMachine (Agent A, 2026-11-14): the UPGRADE machine on this client (Workspace.Casino.UpgradeMachine, modelled in
-- Blender: assets/props/UpgradeMachine). Everything is driven here, on the imported parts:
--   Idle (3.6 s loop): the base strips breathe, the sign letters brighten a little (always readable), the display and
--     the gem breathe, the two lights follow. Nothing moves.
--   Confirmation (server "Confirm", 2.3 s): the lever comes down towards the player (eased), UPGRADE lights up letter by
--     letter from left to right and stays lit for a moment, the strips, the display and the lights give 3 short pulses,
--     the screen frame glows, the arrow rises a little and grows, a few square sparks rise from the sign once; then the
--     lever goes back up and every light settles back into the idle (the confirmation is blended over the idle).
--   This client also tells the server when its Upgrade window opens and closes (UpgradeMachineService decides when a
--   confirmation plays: a purchase confirmed by the server and the window closed, once per window session).
-- Only CFrame, Size, Color, a glow overlay's transparency and two lights' brightness change, always back to the rest
-- values noted when the machine streams in. It always plays in the background (user 2026-11-14): every frame, whether
-- or not the player looks at the machine, so turning towards it never shows a jump. A confirmation never starts while
-- one is playing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local casino = workspace:WaitForChild("Casino")
local remote = ReplicatedStorage:WaitForChild("Remotes", math.huge):WaitForChild("UpgradeMachine") :: RemoteEvent

local IDLE_PERIOD = 3.6
local LENGTH = 2.3
local PULL = math.rad(110) -- lever travel (knob forward and down)
local BRIGHT = Color3.fromRGB(70, 255, 95) -- letters and peaks when lit: brighter, still green (Neon turns bluish greens cyan)
local FRAME_GLOW = Color3.fromRGB(215, 240, 110) -- the screen frame's yellow-green glow
local SPARK_COLOURS = { Color3.fromRGB(60, 255, 130), Color3.fromRGB(255, 205, 60) }

type Rest = { Part: BasePart, CFrame: CFrame, Size: Vector3, Color: Color3, Material: Enum.Material }
type Machine = {
	Model: Model,
	Lever: Rest?,
	Arrow: Rest?,
	Letters: { Rest },
	Strips: Rest?,
	Screen: Rest?,
	Bezel: Rest?,
	BezelGlow: BasePart?,
	Gem: Rest?,
	Button: Rest?,
	Pivot: Attachment?,
	SignLight: PointLight?,
	BaseLight: PointLight?,
	SignLightRest: number,
	BaseLightRest: number,
}
local machine: Machine? = nil

local function rest(part: Instance?): Rest?
	if part and part:IsA("BasePart") then
		return { Part = part, CFrame = part.CFrame, Size = part.Size, Color = part.Color, Material = part.Material }
	end
	return nil
end

local function light(parent: Instance?, attName: string): PointLight?
	local att = parent and parent:FindFirstChild(attName)
	local l = att and att:FindFirstChildOfClass("PointLight")
	return l
end

local function bind(m: Model)
	local letters: { Rest } = {}
	for i = 1, 7 do
		for _, c in m:GetChildren() do
			if string.match(c.Name, "^Glow_Letter" .. i .. "_") then
				local r = rest(c)
				if r then
					table.insert(letters, r)
				end
			end
		end
	end
	local mount = m:FindFirstChild("Lever_Mount")
	local pivot = mount and mount:FindFirstChild("LeverPivot")
	-- the screen frame's glow: a Neon copy of the frame on this client, a touch bigger, faded in and out (no material
	-- switch on the frame itself, so it never pops)
	local bezel = m:FindFirstChild("Screen_Bezel")
	local glow: BasePart? = nil
	if bezel and bezel:IsA("BasePart") then
		local old = m:FindFirstChild("Screen_BezelGlow")
		if old then
			old:Destroy()
		end
		local g = bezel:Clone()
		g:ClearAllChildren()
		g.Name = "Screen_BezelGlow"
		g.Material = Enum.Material.Neon
		g.Color = FRAME_GLOW
		g.Transparency = 1
		g.CastShadow = false
		g.CanCollide = false
		g.CanQuery = false
		g.CanTouch = false
		g.Size = bezel.Size * 1.02
		g.CFrame = bezel.CFrame
		g.Parent = m
		glow = g
	end
	local signLight = light(m:FindFirstChild("Sign_Frame"), "FxSign")
	local baseLight = light(m:FindFirstChild("Body_Base"), "FxBase")
	machine = {
		Model = m,
		Lever = rest(m:FindFirstChild("Lever")),
		Arrow = rest(m:FindFirstChild("Glow_Arrow")),
		Letters = letters,
		Strips = rest(m:FindFirstChild("Glow_BaseStrips")),
		Screen = rest(m:FindFirstChild("Screen_Panel")),
		Bezel = rest(bezel),
		BezelGlow = glow,
		Gem = rest(m:FindFirstChild("Glow_Gem")),
		Button = rest(m:FindFirstChild("Button_Center")),
		Pivot = if pivot and pivot:IsA("Attachment") then pivot else nil,
		SignLight = signLight,
		BaseLight = baseLight,
		SignLightRest = if signLight then signLight.Brightness else 0,
		BaseLightRest = if baseLight then baseLight.Brightness else 0,
	}
end

----------------------------------------------------------------------------------------------------
-- Curves
----------------------------------------------------------------------------------------------------

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end
-- quadratic ease in and out: a short acceleration and a soft stop
local function easeInOut(x: number): number
	x = math.clamp(x, 0, 1)
	return if x < 0.5 then 2 * x * x else 1 - (-2 * x + 2) ^ 2 / 2
end
-- a raised-cosine pulse: 1 at centre, 0 beyond centre +- half
local function bump(t: number, centre: number, half: number): number
	local d = math.abs(t - centre) / half
	if d >= 1 then
		return 0
	end
	return 0.5 + 0.5 * math.cos(d * math.pi)
end
local function scaled(c: Color3, k: number): Color3
	return Color3.new(math.min(1, c.R * k), math.min(1, c.G * k), math.min(1, c.B * k))
end

local function leverAngle(t: number): number
	if t < 0.55 then
		return PULL * easeInOut(t / 0.55)
	elseif t < 1.35 then
		return PULL
	elseif t < 2.05 then
		return PULL * (1 - easeInOut((t - 1.35) / 0.7))
	end
	return 0
end
local function letterLit(i: number, t: number): number
	return smooth((t - (0.12 + (i - 1) * 0.085)) / 0.12) * (1 - smooth((t - 1.4) / 0.5))
end
local function pulses(t: number): number
	return math.max(bump(t, 0.38, 0.17), bump(t, 0.78, 0.17), bump(t, 1.18, 0.17))
end
local function arrowLift(t: number): number
	return smooth((t - 0.5) / 0.35) * (1 - smooth((t - 1.25) / 0.45))
end
local function frameGlow(t: number): number
	return math.max(pulses(t), 0.7 * smooth((t - 0.45) / 0.2) * (1 - smooth((t - 1.25) / 0.3)))
end

----------------------------------------------------------------------------------------------------
-- Sparks: a few square ones rising from the sign, once per confirmation
----------------------------------------------------------------------------------------------------

type Spark = { Part: BasePart, From: CFrame, Vel: Vector3, Spin: Vector3, Life: number, Age: number }
local sparks: { Spark } = {}

local function clearSparks()
	for _, s in sparks do
		s.Part:Destroy()
	end
	table.clear(sparks)
end

local function emitSparks(m: Model)
	local frame = m:GetPivot() -- the machine's own axes: x across, y up, z towards the room
	for i = 1, 10 do
		local p = Instance.new("Part")
		p.Name = "UpgradeSpark"
		local s = 0.18 + math.random() * 0.1
		p.Size = Vector3.new(s, s, s)
		p.Material = Enum.Material.Neon
		p.Color = SPARK_COLOURS[(i % 2) + 1]
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		local x = (math.random() * 2 - 1) * 2.6
		local from = frame * CFrame.new(x, 9.1 + math.random() * 0.4, 1.0 + math.random() * 0.4)
		p.CFrame = from
		p.Parent = workspace
		local vel = frame:VectorToWorldSpace(Vector3.new(x * 0.18, 2.3 + math.random() * 1.0, 0.5 + math.random() * 0.4))
		table.insert(sparks, {
			Part = p, From = from, Vel = vel,
			Spin = Vector3.new(math.random() * 4 - 2, math.random() * 4 - 2, math.random() * 4 - 2),
			Life = 0.75 + math.random() * 0.25, Age = 0,
		})
	end
end

local function stepSparks(dt: number)
	for i = #sparks, 1, -1 do
		local s = sparks[i]
		s.Age += dt
		local k = s.Age / s.Life
		if k >= 1 then
			s.Part:Destroy()
			table.remove(sparks, i)
		else
			local a = s.Age
			s.Part.CFrame = (s.From + s.Vel * a - Vector3.new(0, 1.2 * a * a, 0))
				* CFrame.Angles(s.Spin.X * a, s.Spin.Y * a, s.Spin.Z * a)
			s.Part.Transparency = smooth((k - 0.35) / 0.65)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Frame loop: idle, with the confirmation blended over it
----------------------------------------------------------------------------------------------------

local idleClock = 0
local playing = false
local playT = 0
local sparked = false
local plays = 0

-- the confirmation's end: lever, arrow and frame exactly at rest
local function settle(m: Machine)
	if m.Lever then
		m.Lever.Part.CFrame = m.Lever.CFrame
	end
	if m.Arrow then
		m.Arrow.Part.CFrame = m.Arrow.CFrame
		m.Arrow.Part.Size = m.Arrow.Size
	end
	if m.BezelGlow then
		m.BezelGlow.Transparency = 1
	end
end

local function apply(m: Machine, t: number?)
	local tau = idleClock / IDLE_PERIOD * math.pi * 2
	local s1 = 0.5 - 0.5 * math.cos(tau)
	local s2 = 0.5 - 0.5 * math.cos(tau - 1.9)
	local p = if t then pulses(t) else 0
	-- strips, gem, button, display
	if m.Strips then
		m.Strips.Part.Color = scaled(m.Strips.Color, 0.72 + 0.38 * s1):Lerp(BRIGHT, p)
	end
	if m.Gem then
		m.Gem.Part.Color = scaled(m.Gem.Color, 0.85 + 0.25 * s2):Lerp(BRIGHT, p)
	end
	if m.Button then
		m.Button.Part.Color = m.Button.Color:Lerp(BRIGHT, p)
	end
	if m.Screen then
		local g = 0.84 + 0.16 * s2
		g += (1 - g) * p
		m.Screen.Part.Color = Color3.new(g, g, g)
	end
	-- letters: a gentle idle swell; lit one by one in the confirmation
	for i, r in m.Letters do
		local idle = scaled(r.Color, 0.92 + 0.12 * s2)
		r.Part.Color = if t then idle:Lerp(BRIGHT, letterLit(i, t)) else idle
	end
	-- lights
	if m.SignLight then
		local lit = if t then math.max(p, letterLit(7, t)) else 0
		m.SignLight.Brightness = m.SignLightRest * (0.85 + 0.3 * s2) + 1.1 * lit
	end
	if m.BaseLight then
		m.BaseLight.Brightness = m.BaseLightRest * (0.7 + 0.5 * s1) + 1.2 * p
	end
	if not t then
		return
	end
	-- the confirmation's moving parts
	local lever, pivot = m.Lever, m.Pivot
	if lever and pivot then
		local pcf = pivot.WorldCFrame
		lever.Part.CFrame = pcf * CFrame.Angles(leverAngle(t), 0, 0) * pcf:Inverse() * lever.CFrame
	end
	local arrow = m.Arrow
	if arrow then
		local lift = arrowLift(t)
		arrow.Part.CFrame = arrow.CFrame + Vector3.new(0, 0.2 * lift, 0)
		arrow.Part.Size = arrow.Size * (1 + 0.08 * lift)
	end
	if m.BezelGlow then
		m.BezelGlow.Transparency = 1 - 0.7 * frameGlow(t)
	end
end

RunService.RenderStepped:Connect(function(dt)
	idleClock = (idleClock + dt) % IDLE_PERIOD
	local m = machine
	if playing then
		playT += dt
		if playT >= LENGTH then
			playing = false
			if m and m.Model.Parent then
				settle(m)
			end
		elseif not sparked and playT >= 0.9 then
			sparked = true
			if m and m.Model.Parent then
				emitSparks(m.Model)
			end
		end
	end
	if #sparks > 0 then
		stepSparks(dt)
	end
	if not (m and m.Model.Parent) then
		return
	end
	-- every frame, seen or not: the machine is always where its animation is
	apply(m, if playing then playT else nil)
end)

----------------------------------------------------------------------------------------------------
-- Streaming, the server's confirmations, this player's window
----------------------------------------------------------------------------------------------------

local function find()
	local m = casino:FindFirstChild("UpgradeMachine")
	if m and m:IsA("Model") then
		if not machine or machine.Model ~= m then
			bind(m)
		end
	else
		machine = nil
	end
end
casino.ChildAdded:Connect(function(c)
	if c.Name == "UpgradeMachine" then
		task.defer(find)
	end
end)
casino.ChildRemoved:Connect(function(c)
	if machine and c == machine.Model then
		machine = nil
		clearSparks()
	end
end)
find()

remote.OnClientEvent:Connect(function(kind: unknown, _userId: unknown)
	if kind ~= "Confirm" or playing then
		return -- never two on the lever at once
	end
	playing, playT, sparked = true, 0, false
	plays += 1
	local m = machine
	if m then
		m.Model:SetAttribute("ConfirmPlays", plays) -- this client only (tests)
	end
end)

task.spawn(function()
	local gui = player:WaitForChild("PlayerGui"):WaitForChild("FolkUpgrade", 60)
	if not (gui and gui:IsA("ScreenGui")) then
		return
	end
	local shown = gui.Enabled
	if shown then
		remote:FireServer("Window", true)
	end
	gui:GetPropertyChangedSignal("Enabled"):Connect(function()
		if gui.Enabled ~= shown then
			shown = gui.Enabled
			remote:FireServer("Window", shown)
		end
	end)
end)
