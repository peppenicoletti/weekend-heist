--!strict
-- GrabFeel (Agent A, 2026-12-22, record A-2026-12-22-gameplay-feel-build; user: "parti pure le 3", idea 4 of the note
-- "Weekend Heist - Gameplay Feel Study 2026-12"): pickup feedback that grows. Client only.
--   * weight: when several notes land together, one soft thud under the pops. More notes and a fuller load make it deeper
--     and rounder, never higher (user 2026-12-11: no high pitch on big grabs). Each tool has its own.
--   * build-up: from 90% full a low roll grows louder (never higher) until the load is full, then stops dead (the existing FULL! cue answers).
--   * touch: the phone or the gamepad taps in the hand with each take, a little harder with gold, diamonds and a full load.
-- GrabFeel.landed(kind) is called by MountainGrab for every own item that lands. Off unless FeelFlags.GrabFeel.
-- Skipped with Reduce effects: the taps. Studio: ReplicatedStorage attribute DevGrabFeel = true, set before Play.
-- Sounds: Pro Sound Effects and APM Music (Creator Store, Roblox-licensed).

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Feedback = require(Shared:WaitForChild("Feedback")) :: any
local FeelFlags = require(Shared:WaitForChild("FeelFlags")) :: any

local player = Players.LocalPlayer

local GrabFeel = {}

type Voice = { Id: string, Start: number, Cut: number, Speed: number, Volume: number }
local SLAP = { Id = "rbxassetid://9114348888", Start = 0, Cut = 0.12 } -- Envelope Slam Down 16: a stuffed envelope
local BAG = { Id = "rbxassetid://9113246398", Start = 0.74, Cut = 0.21 } -- Bag Dull Sprinkling Impact 3: a full bag
local function voice(base: any, speed: number, volume: number): Voice
	return { Id = base.Id, Start = base.Start, Cut = base.Cut, Speed = speed, Volume = volume }
end
-- light at the start of the ladder, heavy at its end
local WEIGHT: { [string]: Voice } = {
	CashBucket = voice(SLAP, 0.95, 0.10),
	LuckyDie = voice(SLAP, 0.86, 0.11),
	BillRake = voice(SLAP, 0.78, 0.13),
	BandMagnet = voice(BAG, 0.96, 0.24),
	IndustrialVacuum = voice(BAG, 0.88, 0.24),
	DominoChip = voice(BAG, 0.78, 0.30),
	JackpotGauntlet = voice(BAG, 0.70, 0.34),
}

local WINDOW = 0.14 -- seconds: notes landing inside it share one thud
local THUD_GAP = 0.22 -- seconds between two thuds (a stream gets a steady, soft beat)
local THUD_MIN = 3 -- fewer notes than this keep only their pops
local TAP_GAP = 0.13 -- seconds between two taps
local NEAR = 0.9 -- the load share where the build-up starts
local ROLL_HOLD = 0.6 -- seconds without a note before the roll fades

local enabled = FeelFlags.GrabFeel == true
function GrabFeel.enabled(): boolean
	return enabled
end

-- 0 (empty) .. 1 (full); 0 without a limit
local function load(): number
	local space, cap = player:GetAttribute("BagSpace"), player:GetAttribute("BagCapacity")
	if typeof(space) ~= "number" or typeof(cap) ~= "number" or cap <= 0 or player:GetAttribute("BagUnlimited") == true then
		return 0
	end
	return math.clamp(space / cap, 0, 1)
end

-- touch ------------------------------------------------------------------------------------------
local haptic: HapticEffect? = nil
local lastTap = 0
local function tap(strength: number, ms: number)
	local now = os.clock()
	if now - lastTap < TAP_GAP or Feedback.reduced() then
		return
	end
	local input = UserInputService.PreferredInput
	if input ~= Enum.PreferredInput.Touch and input ~= Enum.PreferredInput.Gamepad then
		return
	end
	lastTap = now
	local h = haptic
	if not h then
		h = Instance.new("HapticEffect")
		h.Name = "WH_GrabTap"
		h.Type = Enum.HapticEffectType.Custom
		h.Parent = Workspace
		haptic = h
	end
	h:SetWaveformKeys({
		FloatCurveKey.new(0, strength, Enum.KeyInterpolationMode.Linear),
		FloatCurveKey.new(ms * 0.5, strength * 0.7, Enum.KeyInterpolationMode.Linear),
		FloatCurveKey.new(ms, 0, Enum.KeyInterpolationMode.Linear),
	})
	h:Play()
end

-- the roll under the last tenth ------------------------------------------------------------------
local ROLL_ID = "rbxassetid://1848358941" -- APM Music (Creator Store, Roblox-licensed): Snare Drum Roll (b), sustained
local roll: Sound? = nil
local rollLevel = 0
local lastLanded = -math.huge
local function stepRoll(dt: number)
	local l = load()
	local want = if l >= NEAR and l < 1 and os.clock() - lastLanded < ROLL_HOLD then (l - NEAR) / (1 - NEAR) else 0
	if l >= 1 then
		rollLevel = 0 -- full: it stops dead
	else
		rollLevel += (want - rollLevel) * (1 - math.exp(-dt / 0.12))
	end
	local r = roll
	if not r then
		return
	end
	if rollLevel < 0.01 then
		if r.IsPlaying then
			r:Stop()
		end
		return
	end
	if not r.IsPlaying then
		r:SetAttribute("Root", Feedback.pitch())
		r:Play()
	end
	r.Volume = 0.05 + 0.2 * rollLevel
	r.PlaybackSpeed = 0.9 * ((r:GetAttribute("Root") :: number?) or 1) -- louder, never higher in pitch
end

-- one item landed --------------------------------------------------------------------------------
local pending = 0
local pendingRare = 0 -- 1 gold, 2 diamond
local windowEnd = 0
local lastThud = 0
local function flush(now: number)
	local n, rare = pending, pendingRare
	pending, pendingRare = 0, 0
	local l = load()
	local size = math.clamp(math.log(n, 2) / 6, 0, 1) -- 1 note 0, 8 notes 0.5, 64 notes 1
	local tool = player:GetAttribute("Tool")
	local v = if typeof(tool) == "string" then WEIGHT[tool] else nil
	if v and n >= THUD_MIN and now - lastThud >= THUD_GAP then
		lastThud = now
		-- (Feedback.playId adds the house random pitch, 0.92-1.08)
		Feedback.playId(v.Id, v.Volume * (0.6 + 0.6 * size + 0.3 * l), v.Speed * (1 - 0.1 * size - 0.1 * l), v.Start, v.Cut)
	end
	if rare == 2 then
		tap(0.9, 70)
	elseif rare == 1 then
		tap(0.7, 50)
	else
		tap(0.2 + 0.3 * size + 0.2 * l, 18 + 16 * size)
	end
end
function GrabFeel.landed(kind: string)
	if not enabled then
		return
	end
	local now = os.clock()
	if pending == 0 then
		windowEnd = now + WINDOW
	end
	pending += 1
	pendingRare = math.max(pendingRare, if kind == "Diamond" then 2 elseif kind == "Gold" then 1 else 0)
	lastLanded = now
end

if enabled then
	local r = Instance.new("Sound")
	r.Name = "WH_GrabRoll"
	r.SoundId = ROLL_ID
	r.Looped = true
	r.SoundGroup = SoundService:FindFirstChild("SFX") :: SoundGroup?
	r.Parent = SoundService
	roll = r
	-- a sound asked for the first time starts late: all of them are loaded now
	task.spawn(function()
		local list: { Instance } = { r }
		for _, base in { SLAP, BAG } do
			local s = Instance.new("Sound")
			s.SoundId = base.Id
			table.insert(list, s)
		end
		pcall(ContentProvider.PreloadAsync, ContentProvider, list)
	end)
	local wasFull = false
	RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		if pending > 0 and now >= windowEnd then
			flush(now)
		end
		stepRoll(dt)
		local full = load() >= 1
		if full and not wasFull then
			lastTap = 0
			tap(1, 110)
		end
		wasFull = full
	end)
end

return GrabFeel
