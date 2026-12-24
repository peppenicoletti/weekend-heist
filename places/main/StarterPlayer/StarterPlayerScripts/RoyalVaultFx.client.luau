--!strict
-- RoyalVaultFx (Agent B, 2026-11-20, record B-2026-11-20-black-market-gear): the Black Market's Royal Vault, worn.
--   * Other players whose bag is the Royal Vault (attribute BagId) carry it on their back, built here from
--     ReplicatedStorage.Assets.Bags.RoyalVault (local copies, anchored, placed every frame). The fill indicator lights
--     one segment per 20% of the bag, the side bands fill up through the reserve (the last 25%).
--   * The own player (first person: the back is out of view) got a short "COMPRESSION ACTIVATED!" line instead; off since
--     2026-11-25 (LINES below).
-- (Agent A, 2026-11-27, tools/bags quality pass, user: "Ricostruisci + animazioni") the Royal Vault was rebuilt from
-- blocks, so the baked GltfNodeAnim clips (Shared/GearData/RoyalVault, made for the old mesh nodes) no longer apply.
-- The same four states are now drawn in code, on the whole model: Idle (a slow breath), Compression when the bag
-- passes 75% (a squash and rebound, the energy waves show), MaxCapacity while full (a fast pulse, the waves flicker,
-- the fill segments blink) and Reset when it is emptied (a pop). Every part keeps its offset from the model's pivot; a
-- state scales those offsets (taller or squatter, volume kept), and one BulkMoveTo places them. It works with any
-- model that has the segment and wave parts by name (the 5 fill segments now sit on the front, under the dial).
-- The bag's capacity and the compression look are only visual: LoopState counts the bag (BagSpace / BagCapacity).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Feedback = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Feedback")) -- (Agent A, 2026-11-22)
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local template = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Bags"):WaitForChild("RoyalVault", 30) :: Model?

local ID = "RoyalVault"
local WORN_HEIGHT = 2.4 -- studs on the back
local RESERVE = 0.75
local ON, RESERVE_ON, OFF = Color3.fromHex("D86BFF"), Color3.fromHex("FFD2FF"), Color3.fromHex("2B1340")
-- the states' lengths (s); Idle and MaxCapacity loop
local CLIP_LENGTH: { [string]: number } = { Compression = 0.6, Reset = 0.5 }

type Worn = {
	Model: Model,
	Parts: { BasePart },
	Locals: { CFrame },
	CFs: { CFrame },
	Clip: string,
	T: number,
	Fill: number,
	Back: { BasePart },
	Side: { BasePart },
	Waves: { BasePart },
}
local worn: { [Player]: Worn } = {}

local function fillOf(p: Player): number
	local space, cap = p:GetAttribute("BagSpace"), p:GetAttribute("BagCapacity")
	if typeof(space) == "number" and typeof(cap) == "number" and cap > 0 then
		return math.clamp(space / cap, 0, 1)
	end
	return 0
end

local function build(): Worn?
	if not template then
		return nil
	end
	local m = template:Clone()
	local _, size = m:GetBoundingBox()
	if size.Y > 0 then
		m:ScaleTo(m:GetScale() * WORN_HEIGHT / size.Y)
	end
	m.Name = "WH_RoyalVaultWorn"
	local pivot = m:GetPivot()
	local w: Worn = { Model = m, Parts = {}, Locals = {}, CFs = {}, Clip = "Idle", T = 0, Fill = 0, Back = {}, Side = {}, Waves = {} }
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch = true, false, false, false
			table.insert(w.Parts, d)
			table.insert(w.Locals, pivot:ToObjectSpace(d.CFrame))
			table.insert(w.CFs, d.CFrame)
		end
	end
	m.Parent = workspace
	for i = 1, 5 do
		local s = m:FindFirstChild("BackIndicator_Segment_" .. i)
		if s and s:IsA("BasePart") then
			w.Back[i] = s
		end
	end
	for i = 1, 4 do
		for _, side in { "L", "R" } do
			local s = m:FindFirstChild("SideBand_" .. side .. "_Segment_" .. i)
			if s and s:IsA("BasePart") then
				table.insert(w.Side, s)
				s:SetAttribute("Step", i)
			end
		end
	end
	for _, n in { "VFX_EnergyWave_A", "VFX_EnergyWave_B" } do
		local s = m:FindFirstChild(n)
		if s and s:IsA("BasePart") then
			table.insert(w.Waves, s)
		end
	end
	return w
end

local function drop(p: Player)
	local w = worn[p]
	if w then
		w.Model:Destroy()
		worn[p] = nil
	end
end

local function play(w: Worn, clip: string)
	if w.Clip ~= clip then
		w.Clip, w.T = clip, 0
	end
end

local function backOut(x: number): number
	local c = 1.7
	return 1 + (c + 1) * (x - 1) ^ 3 + c * (x - 1) ^ 2
end

-- the height factor of a state at time t (1 = rest); the width follows so the volume stays about the same
local function stretchOf(clip: string, t: number): number
	if clip == "Compression" then
		if t < 0.18 then
			local x = t / 0.18
			return 1 - 0.18 * x * x -- squashed down
		end
		return 0.82 + 0.18 * backOut(math.clamp((t - 0.18) / 0.42, 0, 1)) -- rebounds past rest and settles
	elseif clip == "Reset" then
		return 1 + 0.12 * math.sin(math.clamp(t / 0.5, 0, 1) * math.pi) -- a pop up as it empties
	elseif clip == "MaxCapacity" then
		return 1 + 0.035 * math.sin(t * 9) -- straining, fast
	end
	return 1 + 0.015 * math.sin(t * 2.2) -- breathing
end

-- (Agent A, 2026-11-25, user: "zaino royal vault togliere le scritte") the own Royal Vault's on-screen lines (ROYAL VAULT:
-- COMPRESSION ACTIVATED! / FULL! / COMPRESSION RESET) are off; true brings them back. The model itself has no lettering.
local LINES = false

local function toast(text: string)
	if not LINES then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "WH_VaultToast"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 8
	gui.Parent = player:WaitForChild("PlayerGui")
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.78)
	label.Size = UDim2.fromScale(0.42, 0.06)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.TextColor3 = ON
	label.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Parent = label
	-- (Agent A, 2026-11-22) the line pops in with a sound, like the other notices
	local sc = Instance.new("UIScale")
	sc.Parent = label
	if not Feedback.reduced() then
		sc.Scale = 0.7
		TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	Feedback.play("Good")
	task.delay(1.4, function()
		TweenService:Create(label, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(0.4), { Transparency = 1 }):Play()
	end)
	Debris:AddItem(gui, 2)
end

local ownFill = 0
RunService.RenderStepped:Connect(function(dt)
	-- the own bag: a line when the compression starts
	if player:GetAttribute("BagId") == ID then
		local f = fillOf(player)
		if ownFill < RESERVE and f >= RESERVE then
			toast("ROYAL VAULT: COMPRESSION ACTIVATED!")
		elseif ownFill < 0.999 and f >= 0.999 then
			toast("ROYAL VAULT: FULL!") -- (Agent A, 2026-11-22)
		elseif ownFill >= RESERVE and f < 0.05 then
			toast("ROYAL VAULT: COMPRESSION RESET")
		end
		ownFill = f
	else
		ownFill = 0
	end
	-- the others' worn vaults
	for _, p in Players:GetPlayers() do
		local char = p.Character
		local torso = char and (char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso"))
		local selfTest = RunService:IsStudio() and ReplicatedStorage:GetAttribute("DevRoyalVaultSelf") == true -- Studio test: show the own one
		local wants = (p ~= player or selfTest) and p:GetAttribute("BagId") == ID and torso ~= nil and p:GetAttribute("InGame") == true
		if not wants then
			if worn[p] then
				drop(p)
			end
			continue
		end
		local w = worn[p]
		if not w then
			w = build()
			if not w then
				continue
			end
			worn[p] = w
		end
		-- the state follows the bag's fill
		local f = fillOf(p)
		if w.Fill < RESERVE and f >= RESERVE then
			play(w, "Compression")
		elseif f >= 0.999 and w.Clip ~= "Compression" then
			play(w, "MaxCapacity")
		elseif w.Fill >= RESERVE and f < 0.05 then
			play(w, "Reset")
		end
		w.Fill = f
		w.T += dt
		local length = CLIP_LENGTH[w.Clip]
		if length and w.T >= length then
			w.Clip, w.T = if w.Clip == "Compression" and f >= 0.999 then "MaxCapacity" else "Idle", 0
		elseif w.Clip == "MaxCapacity" and f < 0.999 then
			w.Clip, w.T = "Idle", 0
		end
		-- on the back, the door facing backwards; the bag's bottom near the waist
		local t = torso :: BasePart
		local depth = 1.1
		local base = t.CFrame * CFrame.new(0, -1.15, t.Size.Z / 2 + depth / 2) * CFrame.Angles(0, math.pi, 0)
		local sy = stretchOf(w.Clip, w.T)
		local sx = 1 / math.sqrt(sy)
		for i, l in w.Locals do
			local p0 = l.Position
			w.CFs[i] = base * CFrame.new(p0.X * sx, p0.Y * sy, p0.Z * sx) * l.Rotation
		end
		workspace:BulkMoveTo(w.Parts, w.CFs, Enum.BulkMoveMode.FireCFrameChanged)
		-- segments: one per 20%; the side bands fill through the reserve
		local full = f >= 0.999
		local blink = full and math.sin(w.T * 12) > 0
		for i, s in w.Back do
			local lit = f >= (i - 0.5) / 5
			s.Color = if not lit then OFF elseif (f >= RESERVE and i == 5) or blink then RESERVE_ON else ON
			s.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
		local r = math.clamp((f - RESERVE) / (1 - RESERVE), 0, 1)
		for _, s in w.Side do
			local step = s:GetAttribute("Step") :: number
			local lit = r >= (step - 0.5) / 4
			s.Color = if lit then RESERVE_ON else OFF
			s.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
		local wave = w.Clip == "Compression" or (w.Clip == "MaxCapacity" and math.sin(w.T * 6) > -0.3)
		for _, s in w.Waves do
			s.Transparency = if wave then 0.45 else 1
		end
	end
end)
Players.PlayerRemoving:Connect(drop)
